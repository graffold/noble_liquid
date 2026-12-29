# hose_drag.gd - Manages the hose-dragging workflow
# When a player starts a hose drag (from a vessel menu or brew_hose auto-start):
#   1. Enters drag mode (player speed -> 25%)
#   2. Draws a trailing hose line from the source valve to the player
#   3. Records waypoints as the player walks (the hose lays on the ground)
#   4. A floating "Attach / Drop" button appears at the bottom of the screen:
#      - Shows "Attach to [FV #4]" when the player is near a connectable target
#      - Shows "Drop Hose" when no target is nearby (cancels the drag)
#   5. On Attach: connects to the target (opens valve picker for FMT/BBT,
#      connects directly for vessel outlets and part ports)
#   6. Spawns a HoseGround node, registers in HoseSystem, restores player speed
#
# Usage:
#   var drag = HoseDrag.new()
#   get_tree().current_scene.add_child(drag)
#   drag.start_drag(source_valve_node, source_owner_node)
#
# The player can press ESC or right-click to cancel the drag.
extends Node2D
class_name HoseDrag

signal drag_completed(source_valve, target_valve)
signal drag_cancelled()

## The valve node where the hose starts (TankValve or PartPortProxy)
var source_valve: Node = null
## The equipment node that owns the source valve
var source_owner: Node = null

## If true, this connection will be flagged as a bad idea on the ground hose
var mark_as_bad_idea: bool = false

## Waypoints the hose follows on the ground (world positions)
var waypoints: PackedVector2Array = PackedVector2Array()

## How often to record a new waypoint (in pixels of player movement)
const WAYPOINT_DISTANCE: float = 20.0

## Hose visual settings
const HOSE_COLOR := Color(0.35, 0.35, 0.38, 0.9)        # dark rubber grey
const HOSE_DRAG_COLOR := Color(0.45, 0.40, 0.30, 0.9)    # slightly warm while dragging
const HOSE_WIDTH: float = 5.0

## Proximity thresholds (pixels)
const VESSEL_ATTACH_DIST: float = 110.0
const PART_ATTACH_DIST: float = 70.0

var _is_dragging: bool = false
var _is_walking_to_valve: bool = false   # true while tweening player to valve
var _walk_tween: Tween = null            # the walk-to-valve tween (so we can kill it)
var _player: CharacterBody2D = null
var _last_waypoint_pos: Vector2 = Vector2.ZERO

## HUD label telling the player what to do
var _hint_label: Label = null

## Floating Attach / Drop button
var _action_canvas: CanvasLayer = null
var _action_button: Button = null
var _nearby_target: Dictionary = {}  # {type, node, valve, label, port_index}

## World-space "Attach Hose" button that floats above the nearby target
var _world_attach_btn: Button = null

func _ready() -> void:
	# Draw on top of ground but below UI
	z_index = 2
	process_mode = Node.PROCESS_MODE_ALWAYS

## Cancel any other active HoseDrag in the scene before starting a new one.
## Prevents duplicate drags from leaving the player stuck.
static func cancel_all_active(scene_tree: SceneTree) -> void:
	var scene = scene_tree.current_scene
	if scene == null:
		return
	for child in scene.get_children():
		if child is HoseDrag and (child._is_dragging or child._is_walking_to_valve):
			child._cancel()

## Find the currently active HoseDrag (if any).
static func find_active(scene_tree: SceneTree) -> HoseDrag:
	var scene = scene_tree.current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and (child._is_dragging or child._is_walking_to_valve):
			return child
	return null

func start_drag(valve: Node, p_owner: Node) -> void:
	# Cancel any existing drag first - only one drag at a time
	cancel_all_active(get_tree())

	source_valve = valve
	source_owner = p_owner

	# Find the player
	_player = _find_player()
	if _player == null:
		push_warning("[HoseDrag] Could not find player - cancelling drag")
		_cancel()
		return

	# Mark valve as visually "in use"
	if source_valve:
		source_valve.attach_hose(self)

	# Walk the player to the valve before starting the drag.
	# This prevents the messy visual of the hose stretching up to wherever
	# the player happens to be standing.
	var valve_pos = source_valve.global_position if source_valve else source_owner.global_position
	var dist = _player.global_position.distance_to(valve_pos)

	if dist > 12.0:
		# Freeze player input during the walk-to-valve
		_player.speed_modifier = 0.0
		_player.is_dragging_hose = true  # blocks sprinting / normal input
		_is_walking_to_valve = true

		# Tween the player smoothly to the valve at normal walk speed (200 px/s)
		var walk_duration = clampf(dist / 200.0, 0.1, 2.0)
		_walk_tween = create_tween()
		_walk_tween.tween_property(_player, "global_position", valve_pos, walk_duration)
		_walk_tween.tween_callback(_begin_drag)
		print("[HoseDrag] Walking player to valve (%.0f px, %.2fs)" % [dist, walk_duration])
	else:
		# Already at the valve - start immediately
		_begin_drag()

## Actually begins the hose drag after the player has reached the valve.
func _begin_drag() -> void:
	_is_walking_to_valve = false
	_walk_tween = null

	# Slow the player down to 25% drag speed
	_player.speed_modifier = 0.25
	_player.is_dragging_hose = true

	# Start waypoints from the valve's world position
	var start_pos = source_valve.global_position if source_valve else source_owner.global_position
	waypoints.append(start_pos)
	_last_waypoint_pos = start_pos

	_is_dragging = true

	# Show hint and action button
	_show_hint("Dragging hose - walk near a tank or part. [E] to attach, [ESC] to cancel.")
	_create_action_button()

	print("[HoseDrag] Started drag from %s" % source_owner.name)

func _process(_delta: float) -> void:
	if not _is_dragging or _player == null:
		return

	# Record waypoints as the player moves
	var player_pos = _player.global_position
	if player_pos.distance_to(_last_waypoint_pos) >= WAYPOINT_DISTANCE:
		waypoints.append(player_pos)
		_last_waypoint_pos = player_pos

	# Scan for nearby connection targets and update button
	_update_nearby_target()

	# Redraw the trailing hose
	queue_redraw()

func _input(event: InputEvent) -> void:
	if not _is_dragging and not _is_walking_to_valve:
		return

	# ESC or right-click cancels the drag (even during walk-to-valve)
	if event.is_action_pressed("ui_cancel"):
		_cancel()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_cancel()
		get_viewport().set_input_as_handled()
		return

	# E key (interact) attaches to the nearby target, same as clicking the button
	if _is_dragging and event.is_action_pressed("interact"):
		if not _nearby_target.is_empty():
			_on_action_pressed()
			get_viewport().set_input_as_handled()
			return

func _draw() -> void:
	if not _is_dragging or waypoints.size() == 0:
		return

	# Build the full point list: all waypoints + current player position
	var points = PackedVector2Array()
	for wp in waypoints:
		points.append(to_local(wp))

	# Add current player position as the "live" end
	if _player:
		points.append(to_local(_player.global_position))

	if points.size() < 2:
		return

	# Draw the hose as a polyline (orange in the sour warehouse).
	var in_sour: bool = get_tree().current_scene != null and get_tree().current_scene.name == "SourWarehouse"
	var drag_col: Color = Color(0.95, 0.5, 0.15, 0.9) if in_sour else HOSE_DRAG_COLOR
	draw_polyline(points, drag_col, HOSE_WIDTH, true)

	# Draw a small circle at the source end (valve connection point)
	draw_circle(points[0], 4.0, Color(0.6, 0.55, 0.40))

	# Draw a small circle at the player end (dangling hose end)
	draw_circle(points[points.size() - 1], 3.0, Color(0.7, 0.60, 0.40))

## Called by the target vessel/FMT interaction when the player picks a valve.
## Finalizes the connection.
func complete_drag(target_valve: Node, target_owner: Node) -> void:
	if not _is_dragging:
		return

	# -- CRITICAL: End the drag state FIRST so the player is never stuck --
	_is_dragging = false
	_restore_player()
	_hide_hint()
	_destroy_action_button()
	print("[HoseDrag] Completing drag: %s -> %s" % [source_owner.name, target_owner.name])

	# -- Now do the optional registration / spawning --
	# Add the final waypoint at the target valve
	var end_pos = target_valve.global_position if target_valve else target_owner.global_position
	waypoints.append(end_pos)

	# Mark target valve as connected
	if target_valve and target_valve.has_method("attach_hose"):
		target_valve.attach_hose(self)

	# Register connection in HoseSystem
	_register_hose_connection(target_valve, target_owner)

	# Spawn the persistent ground hose
	_spawn_ground_hose(target_valve, target_owner)

	drag_completed.emit(source_valve, target_valve)

	# Remove ourselves (the ground hose node persists independently)
	queue_free()

func _cancel() -> void:
	_is_dragging = false

	# Kill walk-to-valve tween if still running
	if _walk_tween and _walk_tween.is_valid():
		_walk_tween.kill()
	_walk_tween = null
	_is_walking_to_valve = false

	# Restore player speed
	_restore_player()

	# Detach from source valve
	if source_valve:
		source_valve.detach_hose()

	_hide_hint()
	_destroy_action_button()
	drag_cancelled.emit()
	print("[HoseDrag] Drag cancelled")
	queue_free()

func _restore_player() -> void:
	if _player:
		_player.speed_modifier = 1.0
		_player.is_dragging_hose = false

func _find_player() -> CharacterBody2D:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	var player = scene.find_child("Player", true, false)
	if player is CharacterBody2D:
		return player as CharacterBody2D
	return null

func _register_hose_connection(target_valve: Node, target_owner: Node) -> void:
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		print("[HoseDrag] No HoseSystem found - connection not registered")
		return
	var hs = hs_nodes[0]

	# Register ports if not already registered
	var source_type = _get_owner_type(source_owner)
	var target_type = _get_owner_type(target_owner)

	var source_valve_id = source_valve.valve_id if source_valve else "output"
	var target_valve_id = target_valve.valve_id if target_valve else "input"

	var source_port_id = hs.register_port(
		source_owner, source_type, source_valve_id,
		source_valve.global_position if source_valve else source_owner.global_position
	)
	var target_port_id = hs.register_port(
		target_owner, target_type, target_valve_id,
		target_valve.global_position if target_valve else target_owner.global_position
	)

	hs.connect_hose(source_port_id, target_port_id)

func _get_owner_type(p_owner: Node) -> String:
	if p_owner is SwingPanel:
		return "swing_panel"
	if p_owner is ConnectablePart:
		return "part_%s" % (p_owner as ConnectablePart).part_key
	if p_owner is Vessel:
		return "vessel"
	if p_owner is BeerKeg:
		return "beer_keg"
	if p_owner.has_method("can_receive"):
		# YeastKeg has a can_receive() method
		return "yeast_keg"
	if p_owner.has_method("clean"):
		# FermentorTank has a clean() method
		return "fermentor"
	if p_owner.has_method("receive_batch"):
		# BrightTank has a receive_batch() method
		return "bright_tank"
	return "equipment"

func _spawn_ground_hose(target_valve: Node, target_owner: Node) -> void:
	var ground_hose_script = load("res://scripts/brewing/hose_ground.gd")
	if ground_hose_script == null:
		push_warning("[HoseDrag] Could not load hose_ground.gd")
		return
	var ground_hose = ground_hose_script.new()
	ground_hose.name = "Hose_%s_to_%s" % [source_owner.name, target_owner.name]
	ground_hose.setup(waypoints, source_valve, target_valve, source_owner, target_owner)
	ground_hose.is_bad_idea = mark_as_bad_idea
	get_tree().current_scene.add_child(ground_hose)

# --- Action Button (Attach / Drop) --------------------------------------

func _create_action_button() -> void:
	_action_canvas = CanvasLayer.new()
	_action_canvas.name = "HoseDragAction"
	_action_canvas.layer = 85
	_action_canvas.process_mode = Node.PROCESS_MODE_ALWAYS

	_action_button = Button.new()
	_action_button.text = "Drop Hose"
	_action_button.custom_minimum_size = Vector2(220, 48)
	_action_button.anchor_left = 0.5
	_action_button.anchor_right = 0.5
	_action_button.anchor_top = 1.0
	_action_button.anchor_bottom = 1.0
	_action_button.offset_left = -110
	_action_button.offset_right = 110
	_action_button.offset_top = -75
	_action_button.offset_bottom = -27
	_action_button.add_theme_font_size_override("font_size", 16)
	_action_button.pressed.connect(_on_action_pressed)
	_action_canvas.add_child(_action_button)
	get_tree().current_scene.add_child(_action_canvas)

func _destroy_action_button() -> void:
	if _action_canvas and is_instance_valid(_action_canvas):
		_action_canvas.queue_free()
	_action_canvas = null
	_action_button = null
	_nearby_target = {}
	_destroy_world_attach_label()

func _on_action_pressed() -> void:
	if not _is_dragging:
		return

	if _nearby_target.is_empty():
		# Drop - cancel the drag (lay hose on ground)
		print("[HoseDrag] Player dropped hose (no target nearby)")
		_cancel()
		return

	var target_type: String = _nearby_target.get("type", "")
	var target_node: Node = _nearby_target.get("node")

	if not is_instance_valid(target_node):
		_cancel()
		return

	if target_type == "transfer_panel":
		_connect_to_transfer_panel(target_node)
		return

	match target_type:
		"fermentor":
			# Open FMT valve picker so the player can choose which valve
			_open_fmt_valve_picker(target_node)
		"bright_tank":
			# Open BBT valve picker
			_open_bbt_valve_picker(target_node)
		"filter":
			# Connect to the filter - auto-pick inlet or outlet valve
			_connect_to_filter(target_node)
		"vessel":
			# Connect to the vessel - use OutputValve if it exists, otherwise make one
			_connect_to_vessel(target_node)
		"packaging_line":
			# Connect to the packaging line's InputValve
			_connect_to_packaging_line(target_node)
		"swing_panel":
			if target_node is SwingPanel:
				_connect_to_swing_panel(target_node as SwingPanel)
		"part_port":
			# Connect to the open port on a ConnectablePart
			var port_idx: int = _nearby_target.get("port_index", -1)
			if target_node is ConnectablePart:
				(target_node as ConnectablePart)._connect_hose_to_port(self, port_idx)
		_:
			print("[HoseDrag] Unknown target type: %s" % target_type)

func _connect_to_transfer_panel(panel: Node) -> void:
	var valve = panel.get_node_or_null("InletValve") as TankValve
	if valve and not valve.port_connected:
		complete_drag(valve, panel)
		print("[HoseDrag] Connected hose to the Outside Transfer Panel")
	else:
		print("[HoseDrag] Transfer panel inlet already connected or missing")
		_cancel()

func _connect_to_packaging_line(pkg_line: Node) -> void:
	var valve = pkg_line.get_node_or_null("InputValve") as TankValve
	if valve and not valve.port_connected:
		complete_drag(valve, pkg_line)
		print("[HoseDrag] Connected to InputValve on '%s'" % pkg_line.get("line_name"))
	else:
		print("[HoseDrag] Packaging line '%s' InputValve already connected or missing" % pkg_line.name)
		_cancel()

func _connect_to_vessel(vessel: Node) -> void:
	# Try the OutputValve first
	var valve = vessel.get_node_or_null("OutputValve") as TankValve
	if valve and not valve.port_connected:
		complete_drag(valve, vessel)
		print("[HoseDrag] Connected to OutputValve on '%s'" % vessel.name)
		return

	# No OutputValve or it's already in use - create a connection valve
	var temp_valve = TankValve.new()
	temp_valve.name = "HoseValve_%d" % randi()
	temp_valve.valve_id = "hose_inlet"
	temp_valve.valve_size = 14.0
	temp_valve.valve_offset = Vector2(0, 0)
	vessel.add_child(temp_valve)
	complete_drag(temp_valve, vessel)
	print("[HoseDrag] Connected to '%s' (created inlet valve)" % vessel.name)

func _connect_to_filter(filter_node: Node) -> void:
	# Auto-pick the right valve: inlet if coming from outside, outlet if dragging from filter
	# Filters have InletValve and OutletValve as children
	var inlet = filter_node.get_node_or_null("InletValve") as TankValve
	var outlet = filter_node.get_node_or_null("OutletValve") as TankValve

	# If dragging FROM the filter itself, use the outlet
	if source_owner == filter_node:
		if outlet and not outlet.port_connected:
			complete_drag(outlet, filter_node)
			print("[HoseDrag] Connected to OutletValve on filter '%s'" % filter_node.name)
		else:
			print("[HoseDrag] Filter outlet already connected or missing")
			_cancel()
		return

	# Coming from outside (FV, etc.) - use the inlet
	if inlet and not inlet.port_connected:
		complete_drag(inlet, filter_node)
		print("[HoseDrag] Connected to InletValve on filter '%s'" % filter_node.name)
	elif outlet and not outlet.port_connected:
		# Inlet occupied, try outlet as fallback
		complete_drag(outlet, filter_node)
		print("[HoseDrag] Inlet occupied, connected to OutletValve on filter '%s'" % filter_node.name)
	else:
		print("[HoseDrag] No open valves on filter '%s'" % filter_node.name)
		_cancel()

func _open_fmt_valve_picker(tank) -> void:
	var picker = HoseValvePicker.new()
	picker.name = "HoseValvePicker"
	get_tree().current_scene.add_child(picker)
	picker.open_for_tank(tank, self)

func _open_bbt_valve_picker(tank) -> void:
	var picker = BbtHoseValvePicker.new()
	picker.name = "BbtHoseValvePicker"
	get_tree().current_scene.add_child(picker)
	picker.open_for_tank(tank, self)

# --- Proximity Scanning ------------------------------------------------

func _update_nearby_target() -> void:
	_nearby_target = {}
	if _player == null:
		return

	var player_pos: Vector2 = _player.global_position
	var best_dist: float = INF

	# -- Fermentor Tanks --
	for node in get_tree().get_nodes_in_group("fermentor_tanks"):
		if not is_instance_valid(node) or node == source_owner:
			continue
		var dist = player_pos.distance_to(node.global_position)
		if dist < VESSEL_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			_nearby_target = {
				"type": "fermentor",
				"node": node,
				"label": "FV #%d" % node.tank_id,
			}

	# -- Bright Tanks --
	for node in get_tree().get_nodes_in_group("bright_tanks"):
		if not is_instance_valid(node) or node == source_owner:
			continue
		var dist = player_pos.distance_to(node.global_position)
		if dist < VESSEL_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			_nearby_target = {
				"type": "bright_tank",
				"node": node,
				"label": "BT #%d" % node.tank_id,
			}

	# -- Vessels (brewhouse boil kettle, mash tun, whirlpool, etc.) --
	for node in get_tree().get_nodes_in_group("vessels"):
		if not is_instance_valid(node) or not (node is Vessel):
			continue
		if node == source_owner:
			continue
		var dist = player_pos.distance_to(node.global_position)
		if dist < VESSEL_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			_nearby_target = {
				"type": "vessel",
				"node": node,
				"label": node.vessel_key.capitalize(),
			}

	# Outside Transfer Panel - routes knockout to the Sour Warehouse coolship
	for node in get_tree().get_nodes_in_group("transfer_panels"):
		if not is_instance_valid(node) or node == source_owner:
			continue
		var dist = player_pos.distance_to(node.global_position)
		if dist < VESSEL_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			_nearby_target = {
				"type": "transfer_panel",
				"node": node,
				"label": "Outside Transfer Panel",
			}

	# -- Filters (DE Filter, Centrifuge, Cross Flow) --
	for node in get_tree().get_nodes_in_group("filters"):
		if not is_instance_valid(node) or node == source_owner:
			continue
		var dist = player_pos.distance_to(node.global_position)
		if dist < VESSEL_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			var filter_label: String = node.name
			if node.has_method("get_filter_type"):
				filter_label = "Filter #%d" % node.get("filter_id") if node.get("filter_id") else node.name
			_nearby_target = {
				"type": "filter",
				"node": node,
				"label": filter_label,
			}

	# -- Packaging Lines (Bottler, Can Line) --
	for node in get_tree().get_nodes_in_group("packaging_lines"):
		if not is_instance_valid(node) or node == source_owner:
			continue
		var dist = player_pos.distance_to(node.global_position)
		if dist < VESSEL_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			var pkg_label: String = node.get("line_name") if node.get("line_name") else node.name
			_nearby_target = {
				"type": "packaging_line",
				"node": node,
				"label": pkg_label,
			}

	# -- Swing Panels --
	for node in get_tree().get_nodes_in_group("swing_panels"):
		if not is_instance_valid(node) or node == source_owner:
			continue
		if not (node is SwingPanel):
			continue
		var panel := node as SwingPanel
		# Only show if there's at least one open (unoccupied) pathway
		var has_open := false
		for i in panel.pathway_count:
			var v := panel.get_valve_node(i)
			if v != null and not v.port_connected:
				has_open = true
				break
		if not has_open:
			continue
		var dist := player_pos.distance_to(panel.global_position)
		if dist < VESSEL_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			_nearby_target = {
				"type":  "swing_panel",
				"node":  panel,
				"label": panel.panel_name,
			}

	# -- Connectable Parts with open ports --
	for node in get_tree().get_nodes_in_group("connectable_parts"):
		if not is_instance_valid(node) or not (node is ConnectablePart):
			continue
		if node == source_owner:
			continue
		var part: ConnectablePart = node as ConnectablePart

		# A butterfly valve takes a hose on whichever side is open — e.g. the
		# valve on each END of a header line (user 11-25: hook a hose on and use
		# the header as a pathway). A valve with parts on both sides has no open
		# port, so it's skipped below anyway.

		# Find the first open port
		var open_idx: int = -1
		for p in range(part.ports.size()):
			if not part.ports[p]["is_occupied"]:
				open_idx = p
				break
		if open_idx < 0:
			continue  # No open ports
		var dist = player_pos.distance_to(part.global_position)
		if dist < PART_ATTACH_DIST and dist < best_dist:
			best_dist = dist
			var part_def = PartsDatabase.get_part_by_key(part.part_key)
			var display_name: String = part_def.display_name if part_def else part.part_key
			var port_label: String = "Port %d" % open_idx
			if part_def and open_idx < part_def.port_labels.size():
				port_label = part_def.port_labels[open_idx]
			_nearby_target = {
				"type": "part_port",
				"node": node,
				"label": "%s (%s)" % [display_name, port_label],
				"port_index": open_idx,
			}

	_show_nearby_target()

## The Attach / Drop button and the label over the target.
func _show_nearby_target() -> void:
	if _action_button and is_instance_valid(_action_button):
		if _nearby_target.is_empty():
			_action_button.text = "Drop Hose"
			_action_button.add_theme_color_override("font_color", Color(0.85, 0.75, 0.6))
			_destroy_world_attach_label()
		else:
			_action_button.text = "Attach to %s" % _nearby_target["label"]
			_action_button.add_theme_color_override("font_color", Color(0.5, 0.85, 0.5))
			_update_world_attach_label()

# --- World-Space Attach Label (floats above the target vessel) ---------

func _update_world_attach_label() -> void:
	var target_node: Node = _nearby_target.get("node")
	if not is_instance_valid(target_node):
		_destroy_world_attach_label()
		return

	var target_label: String = _nearby_target.get("label", "")

	if _world_attach_btn == null:
		_world_attach_btn = Button.new()
		_world_attach_btn.custom_minimum_size = Vector2(160, 44)
		_world_attach_btn.add_theme_font_size_override("font_size", 14)
		_world_attach_btn.add_theme_color_override("font_color", Color(0.95, 0.95, 0.85))
		# Style the button with a green brewery look
		var style_normal := StyleBoxFlat.new()
		style_normal.bg_color = Color(0.15, 0.28, 0.12, 0.9)
		style_normal.corner_radius_top_left = 6
		style_normal.corner_radius_top_right = 6
		style_normal.corner_radius_bottom_left = 6
		style_normal.corner_radius_bottom_right = 6
		style_normal.content_margin_left = 12
		style_normal.content_margin_right = 12
		style_normal.content_margin_top = 6
		style_normal.content_margin_bottom = 6
		style_normal.border_width_top = 2
		style_normal.border_width_bottom = 2
		style_normal.border_width_left = 2
		style_normal.border_width_right = 2
		style_normal.border_color = Color(0.45, 0.75, 0.35, 0.8)
		_world_attach_btn.add_theme_stylebox_override("normal", style_normal)
		# Hover style - brighter green
		var style_hover := style_normal.duplicate()
		style_hover.bg_color = Color(0.20, 0.36, 0.16, 0.95)
		style_hover.border_color = Color(0.55, 0.90, 0.40, 0.9)
		_world_attach_btn.add_theme_stylebox_override("hover", style_hover)
		# Pressed style
		var style_pressed := style_normal.duplicate()
		style_pressed.bg_color = Color(0.25, 0.42, 0.20, 0.95)
		_world_attach_btn.add_theme_stylebox_override("pressed", style_pressed)
		_world_attach_btn.pressed.connect(_on_action_pressed)
		_world_attach_btn.z_index = 10
		get_tree().current_scene.add_child(_world_attach_btn)

	_world_attach_btn.text = "Attach Hose [E]\n%s" % target_label

	# Position the button above the target vessel
	if is_instance_valid(target_node):
		var target_pos: Vector2 = target_node.global_position
		# Float above the vessel (offset upward), center the button
		_world_attach_btn.global_position = target_pos + Vector2(-80, -90)

func _destroy_world_attach_label() -> void:
	if _world_attach_btn and is_instance_valid(_world_attach_btn):
		_world_attach_btn.queue_free()
	_world_attach_btn = null

# --- Swing Panel Connection ------------------------------------------------

func _connect_to_swing_panel(panel: SwingPanel) -> void:
	# Find pathways with no hose yet
	var available: Array = []
	for i in panel.pathway_count:
		var v := panel.get_valve_node(i)
		if v != null and not v.port_connected:
			available.append(i)

	if available.is_empty():
		print("[HoseDrag] '%s' has no open pathways" % panel.panel_name)
		_cancel()
		return

	if available.size() == 1:
		# Only one choice - connect directly
		var v := panel.get_valve_node(available[0])
		complete_drag(v, panel)
		return

	# Multiple choices - show a picker
	_show_swing_panel_picker(panel, available)


func _show_swing_panel_picker(panel: SwingPanel, available: Array) -> void:
	var layer := CanvasLayer.new()
	layer.name = "SwingPanelPicker"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color         = WorldPickHighlight.BACKDROP   # see-through (user 12-08)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter  = Control.MOUSE_FILTER_STOP
	bg.set_meta("pad_modal", true)   # still a pop-up for PadUI despite being see-through
	layer.add_child(bg)

	var pick_btns: Array = []
	var pick_valves: Array = []
	var pick_names: Array = []
	var pop_h := 90 + available.size() * 44
	var popup := PanelContainer.new()
	popup.custom_minimum_size = Vector2(340, pop_h)
	popup.anchor_left   = 0.5;  popup.anchor_top    = 0.5
	popup.anchor_right  = 0.5;  popup.anchor_bottom = 0.5
	popup.offset_left   = -170; popup.offset_top    = -pop_h / 2
	popup.offset_right  =  170; popup.offset_bottom =  pop_h / 2
	layer.add_child(popup)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	popup.add_child(vbox)

	var title := Label.new()
	title.text = "Connect hose to which pathway?\n%s" % panel.panel_name
	title.add_theme_font_size_override("font_size", 13)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	vbox.add_child(HSeparator.new())

	for idx in available:
		var capture_idx: int = idx
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var sw := ColorRect.new()
		sw.color = panel._pathway_color(idx)
		sw.custom_minimum_size = Vector2(12, 28)
		row.add_child(sw)

		var lbl := Label.new()
		lbl.text = "Pathway %d" % (idx + 1)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(lbl)

		var btn := Button.new()
		btn.text = "Connect"
		btn.custom_minimum_size = Vector2(90, 28)
		btn.pressed.connect(func():
			layer.queue_free()
			var v := panel.get_valve_node(capture_idx)
			if v != null:
				complete_drag(v, panel)
		)
		row.add_child(btn)
		vbox.add_child(row)
		pick_btns.append(btn)
		pick_valves.append(panel.get_valve_node(capture_idx))
		pick_names.append("Pathway %d" % (capture_idx + 1))

	vbox.add_child(HSeparator.new())
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.pressed.connect(func():
		layer.queue_free()
		_cancel()
	)
	vbox.add_child(cancel_btn)

	get_tree().current_scene.add_child(layer)
	# Menu moves off the panel; the highlighted pathway's valve glows.
	WorldPickHighlight.attach(layer, popup, pick_valves, pick_btns, pick_names)


func _show_hint(text: String) -> void:
	if _hint_label != null:
		_hint_label.text = text
		return
	_hint_label = Label.new()
	_hint_label.text = text
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # Don't block clicks
	_hint_label.add_theme_font_size_override("font_size", 14)
	_hint_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7, 0.9))
	_hint_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_hint_label.add_theme_constant_override("shadow_offset_x", 1)
	_hint_label.add_theme_constant_override("shadow_offset_y", 1)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Position at top of screen via a CanvasLayer so it stays put
	var canvas = CanvasLayer.new()
	canvas.name = "HoseDragHint"
	canvas.layer = 80
	canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	_hint_label.anchor_left = 0.0
	_hint_label.anchor_right = 1.0
	_hint_label.anchor_top = 0.0
	_hint_label.offset_top = 12.0
	_hint_label.offset_bottom = 40.0
	canvas.add_child(_hint_label)
	get_tree().current_scene.add_child(canvas)

func _hide_hint() -> void:
	if _hint_label and _hint_label.get_parent():
		var canvas = _hint_label.get_parent()
