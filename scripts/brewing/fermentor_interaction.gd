# fermentor_interaction.gd
# Makes a FermentorTank clickable + E-key interactable.
# Spawns a visible valve square on the front of the tank footprint.
# Shows context menus based on tank state:
#   EMPTY  → 1) Clean  2) Move Tank
#   HAS BEER → 1) Tank Reads  2) Harvest Yeast  3) Dry Hop
#              4) Start Lager (if lager)  5) Filter
#
# "Clean" opens a head-on CIP popup showing all valve positions.
#
# Attach as a child Node of a FermentorTank StaticBody2D.
extends Node
class_name FermentorInteraction

var _tank = null            # FermentorTank parent (untyped to avoid parse-order issues)
var _valve = null            # TankValve (front valve square)
var _player_inside: bool = false
var _area: Area2D = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_tank = get_parent()
	# Verify parent has the FermentorTank script
	if _tank == null or not _tank.has_method("clean"):
		push_warning("[FermentorInteraction] Parent is not a FermentorTank — has_method check failed")
		_tank = null
		return

	# Create the front valve (visible small square on the tank footprint)
	_spawn_front_valve()

	# Create proximity area for E-key interaction
	_create_proximity_area()

	print("[FermentorInteraction] Ready on FMT #%d" % _tank.tank_id)

# ─── Live Label (updates every frame to show tank status) ────────────────

var _label_update_timer: float = 0.0
const LABEL_UPDATE_INTERVAL: float = 0.5  # update twice per second

func _process(delta: float) -> void:
	if _tank == null:
		return
	_label_update_timer += delta
	if _label_update_timer < LABEL_UPDATE_INTERVAL:
		return
	_label_update_timer = 0.0
	_update_tank_label()
	NextStepGlow.set_on(_tank, not _next_step_prefixes().is_empty())

# ─── Next step (12-13) ──────────────────────────────────────────────────
# User: when diacetyl is clean the cool button lights up; same for yeast harvest
# ready, cold crash and filter — those buttons move to the top, highlighted, and
# the tank glows until the step is done.

## Yeast already pulled from this batch (tank flag or the yeast inventory's record).
func _yeast_taken() -> bool:
	if _tank.yeast_already_harvested:
		return true
	var yi = _tank.get_node_or_null("/root/YeastInventory")
	return yi != null and yi.was_harvested_from_brew(_tank.brew_id)

## Label prefixes of the menu action that is the tank's next step right now, or []
## when nothing is due (still fermenting, conditioning, empty…).
func _next_step_prefixes() -> Array:
	if _tank.has_method("cip_is_running") and _tank.cip_is_running():
		return []
	match _tank.state:
		FermentorTank.FermentorState.D_REST:
			if _tank.diacetyl_level < FermentorTank.OFF_FLAVOR_CLEAN:
				return ["Cool for Yeast Harvest"]
		FermentorTank.FermentorState.COLD_CRASH:
			if _yeast_taken():
				return ["Start Cold Crash"]
			if _tank.cold_crash_days >= 2:   # harvest reads "Optimal" (or later)
				return ["Harvest Yeast ("]
		FermentorTank.FermentorState.READY:
			return ["Fill Barrels", "Transfer to", "Filter / Clarify"]
	return []

## Index of the enabled action that matches the next step, or -1.
func _next_step_index(actions: Array) -> int:
	var prefixes: Array = _next_step_prefixes()
	if prefixes.is_empty():
		return -1
	for i in actions.size():
		if not actions[i].get("enabled", true):
			continue
		var lbl: String = str(actions[i].get("label", ""))
		for p in prefixes:
			if lbl.begins_with(str(p)):
				return i
	return -1

## Pause-safe gold pulse on a menu button (same as the brewhouse NEXT button).
func _flash(c: CanvasItem) -> void:
	if not c.is_inside_tree():
		c.ready.connect(func(): _flash(c), CONNECT_ONE_SHOT)
		return
	var tw: Tween = c.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_loops()
	# a slow, soft breath (user 12-13: calm and cozy, not a fast flash)
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(c, "modulate", Color(1.2, 1.12, 0.85, 1.0), 2.0)
	tw.tween_property(c, "modulate", Color(1, 1, 1, 1), 2.0)

func _update_tank_label() -> void:
	var lbl = _tank.get_node_or_null("Label") as Label
	if lbl == null:
		return
	var display_name: String = _tank.get_display_name()
	# A background CIP shows its remaining time no matter the underlying state.
	if _tank.has_method("cip_is_running") and _tank.cip_is_running():
		var what: String = "Caustic" if _tank.cip_phase == "caustic_running" else "Sani"
		lbl.text = "%s\nCIP: %s %dm" % [display_name, what, _tank.cip_minutes_left()]
		return
	if _tank.get("cip_phase") == "caustic_done":
		lbl.text = "%s\nCIP: rinse & sani" % display_name
		return
	var fill_pct: float = 0.0
	match _tank.state:
		FermentorTank.FermentorState.EMPTY:
			lbl.text = "%s\n%s" % [display_name, "Empty" if _tank.is_clean else "Dirty"]
		FermentorTank.FermentorState.FERMENTING, FermentorTank.FermentorState.D_REST:
			fill_pct = 1.0
			lbl.text = "%s\n%s\nDay %d" % [display_name, _tank.recipe_name, _tank.days_fermenting]
		FermentorTank.FermentorState.COLD_CRASH:
			fill_pct = 1.0
			lbl.text = "%s\n%s\nCooling" % [display_name, _tank.recipe_name]
		FermentorTank.FermentorState.CONDITIONING:
			fill_pct = 1.0
			lbl.text = "%s\n%s\nConditioning" % [display_name, _tank.recipe_name]
		FermentorTank.FermentorState.READY:
			fill_pct = 1.0
			lbl.text = "%s\n%s\nReady" % [display_name, _tank.recipe_name]
		FermentorTank.FermentorState.FILTERING:
			fill_pct = _tank.current_bbl / maxf(_tank.capacity_bbl, 1.0)
			lbl.text = "%s\n%s\nFiltering — %.1f BBL left" % [display_name, _tank.recipe_name, _tank.current_bbl]
		FermentorTank.FermentorState.CLEANING:
			lbl.text = "%s\nCleaning" % display_name
		_:
			lbl.text = display_name
	_update_fill_bar(fill_pct)

## Visual fill bar inside the tank — beer color fills from bottom up.
func _update_fill_bar(fill_fraction: float) -> void:
	var visual = _tank.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return
	var pct_lbl = _tank.get_node_or_null("FillPctLabel") as Label
	# A painted (Blender-art) tank is solid metal: its beer shows THROUGH the tank,
	# at the real level in its SRM colour, when you walk behind it (user 12-13).
	if _tank.has_method("_uses_art") and _tank._uses_art():
		fill_fraction = 0.0
	if fill_fraction <= 0.0:
		var cyl0 = _tank.get_node_or_null("FillCylinder")
		if cyl0: cyl0.visible = false
		if pct_lbl: pct_lbl.visible = false
		return
	# Beer drawn as a cylinder (12-13), in the real beer colour (12-11).
	var vis_h: float = visual.size.y
	var vis_w: float = visual.size.x
	BeerFillCylinder.on(_tank).set_fill(Rect2(visual.position, visual.size), fill_fraction,
			KoPathwayOverlay.liquid_color(_tank.batch_data, _tank.beer_srm()))
	# % label inside the fill
	if pct_lbl == null:
		pct_lbl = Label.new()
		pct_lbl.name = "FillPctLabel"
		pct_lbl.add_theme_font_size_override("font_size", 10)
		pct_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
		pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pct_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		pct_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pct_lbl.z_index = 1
		_tank.add_child(pct_lbl)
	pct_lbl.visible = true
	pct_lbl.text = "%d%%" % int(fill_fraction * 100.0)
	pct_lbl.position = Vector2(visual.position.x, visual.position.y + vis_h - 14)
	pct_lbl.size = Vector2(vis_w, 14)

# ─── Valve Visual ───────────────────────────────────────────────────────

## Spawn the clickable valve square on the front of the tank
func _spawn_front_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "FrontValve"
	_valve.valve_id = "bottom_cone"
	_valve.valve_size = 14.0
	_valve.base_z = 0          # a tank standing in front covers it
	# FV Visual goes from (-25,-40) to (25,40). Valve sits at bottom edge.
	_valve.valve_offset = Vector2(0, 40)
	if _tank.has_method("_uses_art") and _tank._uses_art():
		_valve.valve_offset = _tank.art_valve_local()     # on the cone's dump valve
	_tank.add_child.call_deferred(_valve)
	# This runs before the tank's own _ready (children first), so its feet aren't
	# placed yet: seat the valve on the cone once it's actually added.
	if _tank.has_method("_seat_front_valve"):
		_tank._seat_front_valve.call_deferred()
	_valve.valve_clicked.connect(_on_valve_clicked)

# ─── Proximity Detection ────────────────────────────────────────────────

## Create proximity area for E-key interaction
func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "FermentorInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1  # detect player on layer 1
	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	# Make it bigger than the tank visual (50x80) so the player triggers
	# body_entered while standing next to the tank, not inside it.
	shape.size = Vector2(130, 160)
	col.shape = shape
	_area.add_child(col)
	_tank.add_child.call_deferred(_area)
	TankFloor.fit_reach.call_deferred(_tank, _area)      # once the tank has its real footprint
	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)
	_area.input_event.connect(_on_area_input_event)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = true
		# Register with VesselInteractionManager for centralised E-key handling
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim == null:
			return
		# Stacked horizontal tanks share one floor footprint. Register EVERY tank in
		# the stack (owner = the floor tank, so they all read as equally near) so the
		# existing "Which vessel?" picker lets the player choose which one to open.
		var members: Array = _tank.stack_members() if _tank.has_method("stack_members") else []
		if members.size() > 1:
			var base_owner = members[0]
			for i in range(members.size()):
				var inter = _interaction_of(members[i])
				if inter != null:
					vim.register(inter, base_owner, _stack_label(members[i], i, members.size()))
			return
		vim.register(self, _tank, _tank.get_display_name())

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim == null:
			return
		var members: Array = _tank.stack_members() if _tank.has_method("stack_members") else []
		if members.size() > 1:
			for m in members:
				var inter = _interaction_of(m)
				if inter != null:
					vim.unregister(inter)
			return
		vim.unregister(self)

## The FermentorInteraction child of a given tank (for stack registration).
func _interaction_of(tank) -> Node:
	if tank == null:
		return null
	for c in tank.get_children():
		if c is FermentorInteraction:
			return c
	return null

## Picker label for a tank at stack position `idx` of `count` (Bottom / Middle / Top).
func _stack_label(tank, idx: int, count: int) -> String:
	return HorizontalStackPicker.tank_status_label(tank, idx, count)

# ─── Input Handling (3 ways to interact) ─────────────────────────────────

## Way 1: Click directly on the valve square
func _on_valve_clicked(_valve_ref) -> void:
	if _any_menu_open():
		return
	# During a hose drag, DON'T open valve picker — the Attach/Drop button handles it
	if _find_active_hose_drag() != null:
		return
	print("[FermentorInteraction] Valve clicked on FMT #%d" % _tank.tank_id)
	_open_tank_menu()

## Way 2: Click anywhere on the proximity area (catches clicks on the tank body)
func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_menu_open():
			return
		# During a hose drag, DON'T consume area clicks — let them pass through
		# to ConnectableParts on the floor. The player can click the tank visual
		# directly (handled by _input) or use the valve square to connect.
		if _find_active_hose_drag() != null:
			return
		if TankFloor.nearest_on_floor(get_tree(), _tank.get_global_mouse_position()) != _tank:
			return      # aisle floor between two tanks: the nearer one answers
		print("[FermentorInteraction] Area click on FMT #%d" % _tank.tank_id)
		_open_tank_or_stack_picker()

## Way 3: Primary input handler — catches E-key and click on visual
## Uses _input (fires before _unhandled_input) so it doesn't get eaten.
func _input(event: InputEvent) -> void:
	if _tank == null:
		return
	# PERFORMANCE: skip the expensive menu scan on non-click events (mouse motion etc.)
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _any_menu_open() or MenuStack.pointer_over_ui():
		return

	# ── Mouse click on the tank visual ──
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _is_click_on_tank(event.position):
			# During a hose drag, don't consume clicks — the Attach/Drop button handles it
			if _find_active_hose_drag() != null:
				return
			print("[FermentorInteraction] _input() click on FMT #%d" % _tank.tank_id)
			_open_tank_or_stack_picker()
			get_viewport().set_input_as_handled()
			return

	# ── E key when player is near ──
	# NOTE: E-key is now handled centrally by VesselInteractionManager
	# to avoid wrong-tank selection when tanks are side by side.
	# See interact_from_manager() below.

## Called by VesselInteractionManager when this vessel wins the E-key contest.
## Replaces the old direct _input() / _unhandled_input() E-key handling.
func interact_from_manager() -> void:
	if _tank == null:
		return
	if _any_menu_open():
		return
	# Shortcut: if player is near built parts with valves, open valve manager directly
	if _find_active_hose_drag() == null and _try_open_valve_manager_shortcut():
		return
	print("[FermentorInteraction] interact_from_manager() on FMT #%d" % _tank.tank_id)
	_open_tank_or_stack_picker()

## Check if a viewport click position lands on this tank's Visual rect.
func _is_click_on_tank(viewport_pos: Vector2) -> bool:
	if _tank == null:
		return false
	var visual = _tank.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return false
	var world_pos: Vector2 = _tank.get_canvas_transform().affine_inverse() * viewport_pos
	var rect := Rect2(
		_tank.global_position + visual.position,
		visual.size
	)
	# Tanks in rows overlap on screen: the click belongs to the one in front.
	return rect.has_point(world_pos) and TankFloor.front_most_at(get_tree(), world_pos) == _tank

## Check if the player is close enough for E-key interaction.
func _is_player_near() -> bool:
	if _player_inside:
		return true
	var player = get_tree().current_scene.find_child("Player", true, false)
	if player == null or not (player is Node2D):
		return false
	var dist = _tank.global_position.distance_to((player as Node2D).global_position)
	return dist < 160.0

# ─── Tank Menu ──────────────────────────────────────────────────────────

## Clicking a stacked horizontal column opens Top / Middle / Bottom first.
func _open_tank_or_stack_picker() -> void:
	if _tank != null and _tank.has_method("is_horizontal") and _tank.is_horizontal() \
			and _tank.has_method("stack_members") and _tank.stack_members().size() > 1:
		if HorizontalStackPicker.open_for_tank(_tank):
			return
	_open_tank_menu()

func _open_tank_menu() -> void:
	if GameManager.block_brewing_if_taproom():
		return   # brewing equipment locked while the taproom is open
	if _any_menu_open():
		return

	var actions := _get_available_actions()
	if actions.is_empty():
		return

	var layer := CanvasLayer.new()
	layer.name = "FermentorMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	# Dim background — the floor stays visible, and a click outside closes.
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_close_menu(layer))
	layer.add_child(bg)

	# The next step (cool / harvest / cold crash / filter) goes on top, gold + flashing.
	var next_idx: int = _next_step_index(actions)
	if next_idx > 0:
		var na: Dictionary = actions[next_idx]
		actions.remove_at(next_idx)
		actions.insert(0, na)
		next_idx = 0

	get_tree().current_scene.add_child(layer)
	var chrome: Dictionary = TankMenuLayout.build(layer, _tank.get_display_name(), _get_status_text(), 380.0)
	var buttons: VBoxContainer = chrome["body"]
	var close_btn: Button = chrome["close_btn"]

	# Action buttons
	for ai in actions.size():
		var action: Dictionary = actions[ai]
		var btn := Button.new()
		btn.text = action["label"]
		btn.custom_minimum_size = Vector2(0, 38)
		btn.disabled = not action.get("enabled", true)
		if ai == next_idx:
			btn.text = "▶ NEXT: " + str(action["label"])
			btn.custom_minimum_size = Vector2(0, 48)
			btn.add_theme_font_size_override("font_size", 18)
			btn.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
			btn.add_theme_color_override("font_focus_color", Color(1.0, 0.92, 0.55))
			btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.55))
			_flash(btn)
		if action.has("tooltip"):
			btn.tooltip_text = action["tooltip"]
		if action.has("callback"):
			var callback: Callable = action["callback"]
			btn.pressed.connect(func():
				_close_menu(layer)
				callback.call()
			)
		else:
			btn.pressed.connect(func(): _close_menu(layer))
		buttons.add_child(btn)

	close_btn.pressed.connect(func(): _close_menu(layer))

func _close_menu(layer: CanvasLayer) -> void:
	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

func _open_rename_popup() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RenamePopup"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.85)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 160)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -170; panel.offset_right = 170
	panel.offset_top = -80; panel.offset_bottom = 80
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Rename Fermentor"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var line_edit := LineEdit.new()
	line_edit.placeholder_text = "FV %d" % _tank.tank_id
	line_edit.text = _tank.custom_name
	line_edit.max_length = 24
	line_edit.custom_minimum_size = Vector2(0, 36)
	vbox.add_child(line_edit)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var confirm_btn := Button.new()
	confirm_btn.text = "Confirm"
	confirm_btn.custom_minimum_size = Vector2(100, 34)
	confirm_btn.pressed.connect(func():
		var new_name = line_edit.text.strip_edges()
		_tank.custom_name = new_name
		# Update the label under the tank
		var lbl = _tank.get_node_or_null("Label")
		if lbl:
			lbl.text = _tank.get_display_name()
		_close_menu(layer)
	)
	btn_row.add_child(confirm_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 34)
	cancel_btn.pressed.connect(func(): _close_menu(layer))
	btn_row.add_child(cancel_btn)

	get_tree().current_scene.add_child(layer)
	line_edit.grab_focus()

func _get_status_text() -> String:
	match _tank.state:
		0:  # EMPTY
			if _tank.is_clean:
				return "Empty — Clean"
			else:
				return "Empty — Dirty"
		1:  # FERMENTING
			return "%s — Fermenting (Day %d/%d)" % [_tank.recipe_name, _tank.days_fermenting, _tank.ferment_days_total]
		2:  # D_REST
			return "%s — Diacetyl Rest" % _tank.recipe_name
		3:  # COLD_CRASH
			return "%s — Cooling for Harvest" % _tank.recipe_name
		4:  # CONDITIONING
			return "%s — Conditioning" % _tank.recipe_name
		5:  # READY
			return "%s — Ready to Transfer" % _tank.recipe_name
		7:  # FILTERING
			return "%s — Filtering" % _tank.recipe_name
		6:  # CLEANING
			return "Cleaning..."
	return "Unknown"

## Build the list of actions based on tank state
func _get_available_actions() -> Array:
	var actions: Array = []
	var tank_state: int = _tank.state

	# "Attach Hose to Valve" — available in ANY state if a drag is in progress
	var active_drag = _find_active_hose_drag()
	if active_drag != null:
		actions.append({
			"label": "Attach Hose to Valve",
			"enabled": true,
			"tooltip": "Connect the hose you're dragging to a valve on this fermentor",
			"callback": func():
				_open_hose_valve_picker(active_drag)
		})

	# "Detach Hose" — available in ANY state, greyed out if no hose attached
	var has_hose = _fmt_has_outgoing_hose()
	actions.append({
		"label": "Detach Hose",
		"enabled": has_hose,
		"tooltip": "Disconnect the hose from this fermentor" if has_hose else "No hose attached",
		"callback": func():
			_detach_hose_from_fmt()
	})

	# Two plumbing entries (user, 2026-11-05): the simple one-tank builder for
	# everyday parts, and the whole-brewery view only when linking tanks.
	actions.append({
		"label": "Build Parts (This Tank)",
		"enabled": true,
		"tooltip": "Add valves, sight glasses, pipes and fittings to one of this tank's valves",
		"callback": func():
			_open_parts_menu()
	})
	actions.append({
		"label": "Connect Tanks (Plumbing)",
		"enabled": true,
		"tooltip": "Pick tanks on the brewery floor and the game joins them on one header (T per tank)",
		"callback": func():
			PlumbingMode.open(get_tree(), _tank)
	})

	# "Remove All Parts" — available when parts are connected to this FMT
	var connected_parts = _find_all_parts_on_fmt()
	if connected_parts.size() > 0:
		actions.append({
			"label": "Remove All Parts (%d)" % connected_parts.size(),
			"enabled": true,
			"tooltip": "Disconnect and remove all parts attached to this fermentor",
			"callback": func():
				_remove_all_parts_from_fmt(connected_parts)
		})
		# "Manage Valves" — opens a popup to open/close valves on parts pathways
		var valve_parts: Array = []
		for p in connected_parts:
			if is_instance_valid(p) and p is ConnectablePart:
				var pdef = PartsDatabase.get_part_by_key(p.part_key)
				if pdef and (pdef.can_open_close or pdef.is_drain):
					valve_parts.append(p)
		if valve_parts.size() > 0:
			actions.append({
				"label": "Manage Valves (%d)" % valve_parts.size(),
				"enabled": true,
				"tooltip": "Open or close butterfly valves and drains on the parts pathway",
				"callback": func():
					_open_valve_manager(connected_parts, valve_parts)
			})

	if tank_state == FermentorTank.FermentorState.EMPTY or tank_state == FermentorTank.FermentorState.CLEANING:
		# EMPTY TANK options
		actions.append({
			"label": "Clean (CIP)",
			"enabled": true,
			"tooltip": "Clean-in-Place — connect hoses and run cleaning cycle",
			"callback": func():
				_open_cip_popup()
		})
		var _vmm = get_node_or_null("/root/VesselMoveManager")
		var _can_move = tank_state == FermentorTank.FermentorState.EMPTY and _vmm != null
		actions.append({
			"label": "Move Tank",
			"enabled": _can_move,
			"tooltip": "Reposition this fermentor in the cellar" if _can_move else "Cannot move — tank has beer in it",
			"callback": func():
				if _vmm:
					_vmm.start_move(_tank)
		})
	else:
		# TANK HAS BEER — show cellar operations
		actions.append({
			"label": "Tank Reads",
			"enabled": true,
			"tooltip": "Check gravity, temperature, pH, and fermentation progress",
			"callback": func():
				_show_tank_reads()
		})

		# ── Add Enzymes (fermentor-stage: Filter-Eazy) ──
		actions.append({
			"label": "Add Enzymes",
			"enabled": true,
			"tooltip": "Dose fermentor-stage enzymes (e.g. Filter-Eazy) into this tank.",
			"callback": func():
				_open_enzyme_panel()
		})

		# ── Harvest Yeast — only available during COLD_CRASH (yeast cool) ──
		var already_harvested: bool = _tank.yeast_already_harvested
		var yi = _tank.get_node_or_null("/root/YeastInventory")
		if yi and yi.was_harvested_from_brew(_tank.brew_id):
			already_harvested = true

		if tank_state == FermentorTank.FermentorState.COLD_CRASH:
			# Yeast cool phase — harvest is available
			var harvest_info: Dictionary = _tank.get_harvest_readiness()
			var harvest_label: String = "Harvest Yeast"
			var harvest_tooltip: String = ""
			var harvest_enabled: bool = false
			if already_harvested:
				harvest_label = "Harvest Yeast (Done)"
				harvest_tooltip = "Yeast already harvested from this batch"
			else:
				harvest_label = "Harvest Yeast (%s)" % harvest_info["label"]
				harvest_tooltip = "Build a pathway from the bottom cone with a Keg Coupler → Yeast Keg, or hose to another FMT"
				harvest_enabled = true
			actions.append({
				"label": harvest_label,
				"enabled": harvest_enabled,
				"tooltip": harvest_tooltip,
				"callback": func():
					_harvest_yeast()
			})
			# "Waste Out Yeast" — dump yeast to drain or floor without saving it
			if not already_harvested:
				var has_drain_path: bool = _analyze_harvest_pathway().get("has_drain", false)
				var waste_tooltip: String = ""
				if has_drain_path:
					waste_tooltip = "Dump the yeast to the drain — won't be saved for repitching"
				else:
					waste_tooltip = "Dump the yeast to the floor — no drain hose connected, it'll make a mess but clear the cone"
				actions.append({
					"label": "Waste Out Yeast" + (" (to drain)" if has_drain_path else " (to floor)"),
					"enabled": true,
					"tooltip": waste_tooltip,
					"callback": func():
						_waste_out_yeast(has_drain_path)
				})
			# "Start Cold Crash" — transitions to CONDITIONING (cold mature)
			# Available after harvest or if player wants to skip harvest
			var crash_label: String = "Start Cold Crash"
			var crash_tooltip: String = "Cool to maturation temp"
			if not already_harvested:
				crash_tooltip = "Skip harvest and begin cold crash (yeast stays in tank)"
			actions.append({
				"label": crash_label,
				"enabled": true,
				"tooltip": crash_tooltip,
				"callback": func():
					_tank.complete_yeast_cool()
					print("[FermentorInteraction] Yeast cool complete on FMT #%d — cold crash started" % _tank.tank_id)
			})
		else:
			# Not in yeast cool — show greyed-out harvest with countdown
			var harvest_label: String = "Harvest Yeast"
			var harvest_tooltip: String = ""
			if already_harvested:
				harvest_label = "Harvest Yeast (Done)"
				harvest_tooltip = "Yeast already harvested from this batch"
			elif tank_state in [FermentorTank.FermentorState.CONDITIONING, FermentorTank.FermentorState.READY]:
				harvest_label = "Harvest Yeast (Missed)"
				harvest_tooltip = "Yeast cool phase has passed — harvest window closed"
			else:
				var _active_ferm: int = 5 if _tank.is_lager else 3
				var _harvest_day: int = _active_ferm + 2  # after d-rest
				var days_left: int = maxi(_harvest_day - _tank.days_fermenting, 0)
				if days_left == 1:
					harvest_label = "Harvest Yeast (Tomorrow)"
				elif days_left > 0:
					harvest_label = "Harvest Yeast (%dd)" % days_left
				harvest_tooltip = "Cool the tank first — yeast needs to flocculate before harvesting"
			actions.append({
				"label": harvest_label,
				"enabled": false,
				"tooltip": harvest_tooltip,
				"callback": func():
					_harvest_yeast()
			})

		# Cool for Harvest — when tank is in D_REST, player starts yeast cooling
		if tank_state == FermentorTank.FermentorState.D_REST:
			var _is_dh: bool = _tank.dry_hop_oz > 0.0
			var cool_target: String = "55°F" if _is_dh else "34°F"
			actions.append({
				"label": "Cool for Yeast Harvest",
				"enabled": true,
				"tooltip": "D-rest complete — begin cooling to %s for yeast flocculation" % cool_target,
				"callback": func():
					_tank.complete_d_rest()
					print("[FermentorInteraction] D-Rest confirmed on FMT #%d — cooling for harvest" % _tank.tank_id)
			})

		# ── Dry Hop: Two Windows ──
		# 1) Biotransformation Dry Hop — Day 2-3 ales, Day 3-4 lagers (during active fermentation)
		#    Higher flavor multiplier, fewer hops needed, BUT penalizes yeast viability.
		# 2) Post-Harvest Dry Hop — after yeast has been harvested from the tank.
		#    Standard dry hop multiplier, needs more hops, but no yeast penalty.
		var biotrans_available: bool = _tank.is_in_biotrans_window()
		var post_harvest_available: bool = _tank.can_post_harvest_dry_hop()

		if biotrans_available:
			var viab_warning: String = "Yeast viability will be reduced (scales with hop load)"
			actions.append({
				"label": "Biotrans Dry Hop (Day %d)" % _tank.days_fermenting,
				"enabled": true,
				"tooltip": "Dry hop during active fermentation — biotransformation gives 2.5× flavor, 30%% fewer hops needed.\n%s" % viab_warning,
				"callback": func():
					_dry_hop_biotrans()
			})

		if post_harvest_available:
			actions.append({
				"label": "Dry Hop (Post-Harvest)",
				"enabled": true,
				"tooltip": "Add hops after yeast harvest — standard 2× flavor multiplier, no yeast penalty.\nNeeds more hops than biotrans for same flavor.",
				"callback": func():
					_dry_hop_post_harvest()
			})

		# Show greyed-out dry hop button if neither window is available, so the player
		# knows the option exists and can see WHEN it becomes available.
		if not biotrans_available and not post_harvest_available:
			var dry_hop_tooltip: String = ""
			if tank_state == FermentorTank.FermentorState.FERMENTING:
				if _tank.is_lager:
					var days_until: int = maxi(3 - _tank.days_fermenting, 0)
					dry_hop_tooltip = "Biotrans window opens Day 3-4 (%dd away)" % days_until if days_until > 0 else "Biotrans window closed — harvest yeast first, then dry hop"
				else:
					var days_until: int = maxi(2 - _tank.days_fermenting, 0)
					dry_hop_tooltip = "Biotrans window opens Day 2-3 (%dd away)" % days_until if days_until > 0 else "Biotrans window closed — harvest yeast first, then dry hop"
			elif not _tank.yeast_already_harvested:
				dry_hop_tooltip = "Harvest yeast first to unlock post-harvest dry hopping"
			elif _tank.post_harvest_dry_hop_oz > 0.0:
				dry_hop_tooltip = "Already dry hopped this batch (%.1f oz added)" % _tank.post_harvest_dry_hop_oz
			else:
				dry_hop_tooltip = "Dry hopping not available in this state"
			actions.append({
				"label": "Dry Hop",
				"enabled": false,
				"tooltip": dry_hop_tooltip,
				"callback": func(): pass
			})
		# ── Honey (user 12-03): wild honey into a fermenting tank — raises OG + ABV ──
		var _ci_h = _tank.get_node_or_null("/root/CraftingInventory")
		var _honey_have: int = _ci_h.get_count(FermentorTank.HONEY_ITEM) if _ci_h else 0
		if _honey_have > 0 or float(_tank.batch_data.get("honey_lbs", 0.0)) > 0.0:
			var _hwhy: String = _tank.honey_block_reason()
			if _hwhy == "" and _honey_have <= 0:
				_hwhy = "No honey in storage — wild bee trees in the forest."
			actions.append({
				"label": "Add Honey (%d lb on hand)" % _honey_have,
				"enabled": _hwhy == "",
				"tooltip": _hwhy if _hwhy != "" else "82 °Bx wild honey — lifts the OG and ABV (the yeast eats ~95%, so it finishes dry) and adds a honey note. Fermenter honey keeps all its aroma.",
				"callback": func():
					_open_honey_popup()
			})
		# ── Fruit, cold side (SourBeer) ──
		var _fruit_have: Array = _fruit_on_hand()
		if not _fruit_have.is_empty() and _tank.fruit_block_reason() == "":
			actions.append({
				"label": "Add Fruit",
				"enabled": true,
				"tooltip": ("The yeast is still working: it'll eat the fruit's sugar, so the beer ends drier and stronger."
					if _tank.yeast_working() else "The yeast is done: the fruit's sugar and aroma stay in the beer.")
					+ ("\nIn a seltzer it adds color and calories too." if Seltzer.is_seltzer(_tank.batch_data)
						else "\nBest beer: a final gravity that matches the fruit's sugar (half of it for very sweet fruit)."),
				"callback": func():
					_open_fruit_popup()
			})
		# ── Flavoring for a hard seltzer (Seltzer) ──
		if Seltzer.is_seltzer(_tank.batch_data) and _tank.fruit_block_reason() == "":
			var _fs = _tank.get_node_or_null("/root/FlavorSupplyState")
			var _why := "Wait for the yeast to finish: it would scrub the flavor out." if _tank.yeast_working() else ""
			if _why == "" and (_fs == null or _fs.lots().is_empty()):
				_why = "No flavoring on the shelf. Buy some at the computer (Order tab), or make your own (Flavors)."
			actions.append({
				"label": "Add Flavoring",
				"enabled": _why == "",
				"tooltip": _why if _why != "" else "Stir in a flavoring, a little at a time. It adds no color and no calories.",
				"callback": func():
					FlavorDose.open(self, "FMT #%d" % _tank.tank_id, _tank.batch_data, _tank.current_bbl, func(): pass)
			})
		# Lager option — only if the beer is a lager
		if _tank.is_lager:
			actions.append({
				"label": "Start Lager",
				"enabled": tank_state == FermentorTank.FermentorState.CONDITIONING or tank_state == FermentorTank.FermentorState.FERMENTING,
				"tooltip": "Drop temperature for cold lagering phase",
				"callback": func():
					_start_lager()
			})

		# ── Barrels: a stout is racked straight off the fermenter once it's done (BeerBarrels) ──
		var cellar = get_node_or_null("/root/CaveCellarState")
		if cellar and BeerBarrels.can_age(_tank.target_style):
			var barrel_why := BeerBarrels.fill_block_reason(cellar, _tank)
			actions.append({
				"label": "Fill Barrels for Aging (%d)" % BeerBarrels.fill_count(cellar, _tank) if barrel_why == "" else "Fill Barrels",
				"enabled": barrel_why == "",
				"tooltip": barrel_why if barrel_why != "" else "Run a hose to your empty 53-gal barrels and fill them with a Bulldog, then put them in the cave (T) or on a barrel rack in here. What doesn't fit stays in the tank.\nNext barrels: %s." % BeerBarrels.next_text(cellar, BeerBarrels.fill_count(cellar, _tank))
					+ ("" if tank_state != FermentorTank.FermentorState.COLD_CRASH or _yeast_taken() else "\nHarvest the yeast first if you want to keep it."),
				"callback": func():
					_fill_barrels(cellar)
			})

		# ── Hose / Transfer / Filter actions ──
		var has_existing_hose = _fmt_has_outgoing_hose()
		var connected_bbt = _get_hose_connected_bright_tank()
		var connected_filter = _get_hose_connected_filter()

		if tank_state == FermentorTank.FermentorState.READY:
			# Beer is ready — show Filter/Clarify or Transfer options
			if connected_filter != null:
				# FV is hosed to a filter — show "Transfer to Filter" to push beer in
				var filter_name: String = connected_filter.name
				var filter_label = "Transfer to %s" % filter_name
				var filter_tooltip = ""
				var filter_enabled = false
				var filt_state: int = connected_filter.get("state") if connected_filter.get("state") != null else -1
				var filt_clean: bool = connected_filter.get("is_clean") if connected_filter.get("is_clean") != null else false
				if filt_state != 0:
					filter_tooltip = "%s is busy — wait until it's idle" % filter_name
				elif not filt_clean:
					filter_tooltip = "%s is dirty — clean it first" % filter_name
				else:
					filter_tooltip = "Transfer beer to %s for filtering" % filter_name
					filter_enabled = true
				actions.append({
					"label": filter_label,
					"enabled": filter_enabled,
					"tooltip": filter_tooltip,
					"callback": func():
						_transfer_to_filter(connected_filter)
				})
			elif connected_bbt != null:
				# FV is hosed directly to a BBT — show "Transfer to Bright Tank" (unfiltered)
				var transfer_label = "Transfer to BT #%d" % connected_bbt.tank_id
				var transfer_tooltip = ""
				var transfer_enabled = false
				var _vmm_bbt = get_node_or_null("/root/VesselMoveManager")
				if _vmm_bbt and _vmm_bbt.is_vessel_locked_today(connected_bbt):
					transfer_tooltip = "BT #%d was moved today — let it settle until tomorrow" % connected_bbt.tank_id
				elif connected_bbt.state != 0:
					transfer_tooltip = "BT #%d is not empty — clean it first" % connected_bbt.tank_id
				elif str(connected_bbt.get("cip_phase")) not in ["idle", "", "<null>"]:
					transfer_tooltip = "BT #%d is mid-CIP — finish the clean first" % connected_bbt.tank_id
				elif connected_bbt.get("is_clean") == false:
					transfer_tooltip = "BT #%d is dirty — run CIP first" % connected_bbt.tank_id
				else:
					transfer_tooltip = "Transfer beer (unfiltered) to Bright Tank #%d" % connected_bbt.tank_id
					transfer_enabled = true
				actions.append({
					"label": transfer_label,
					"enabled": transfer_enabled,
					"tooltip": transfer_tooltip,
					"callback": func():
						_transfer_to_bright_tank(connected_bbt)
				})
			else:
				# No hose connected — show "Filter / Clarify" to start hose drag
				actions.append({
					"label": "Filter / Clarify",
					"enabled": true,
					"tooltip": "Drag a hose to a DE Filter, Centrifuge, or Cross Flow to filter your beer",
					"callback": func():
						_start_hose_drag_from_fmt()
				})
		else:
			# Not READY yet — show generic Attach Hose (disabled if already connected)
			actions.append({
				"label": "Hose Connected" if has_existing_hose else "Attach Hose",
				"enabled": not has_existing_hose,
				"tooltip": "A hose is already connected" if has_existing_hose else "Connect a hose from this fermentor",
				"callback": func():
					_start_hose_drag_from_fmt()
			})

	# Rename — always available
	actions.append({
		"label": "Rename",
		"enabled": true,
		"tooltip": "Give this fermentor a custom name",
		"callback": func():
			_open_rename_popup()
	})
	# Paint — always available on a tank with the Blender art (user 12-13)
	if _tank.has_method("_uses_art") and _tank._uses_art():
		actions.append({
			"label": "Paint Tank",
			"enabled": true,
			"tooltip": "Colour + finish for the body, the dome & seams, and the pipes & manway",
			"callback": func():
				TankPaintPopup.open(_tank)
		})

	# (12-11) user: with beer in the tank, Tank Reads is the FIRST thing on the
	# menu (it's what you check every day) — ahead of parts/valve entries.
	for i in actions.size():
		if str(actions[i].get("label", "")) == "Tank Reads":
			if i > 0:
				var tr: Dictionary = actions[i]
				actions.remove_at(i)
				actions.insert(0, tr)
			break

	return actions

# ─── Action Callbacks ───────────────────────────────────────────────────

func _open_cip_popup() -> void:
	var popup = CipPopup.new()
	popup.name = "CipPopup"
	get_tree().current_scene.add_child(popup)
	popup.open_for_tank(_tank)
	popup.cip_complete.connect(func():
		# apply_cip() (called inside the popup) already emptied + reset the tank and
		# recorded the sanitation result — just refresh the interaction label.
		if has_method("_update_tank_label"):
			_update_tank_label()
		print("[FermentorInteraction] CIP complete — FMT #%d band=%s" % [_tank.tank_id, _tank.get("last_cip_band")])
	)

## Fermentation progress 0–1 for the evolving flavor read. Day-based so the
## flavor keeps emerging through conditioning even after gravity has stabilized.
func _ferment_flavor_progress() -> float:
	var total: float = float(max(_tank.ferment_days_total, 1))
	return clampf(float(_tank.days_fermenting) / total, 0.0, 1.0)

## Everything a tasting card needs to taste this tank's beer right now: the
## flavor as it has emerged so far, plus the off-flavors in the tank.
func tasting_sample() -> Dictionary:
	var bd: Dictionary = _tank.batch_data
	var fp_dict: Dictionary = bd.get("flavor_profile", {})
	var base_profile := FlavorProfile.from_dict(fp_dict)
	var day := 0
	var tm = _tank.get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("total_day_count"):
		day = int(tm.total_day_count())
	var brew_id: int = int(bd.get("brew_id", -1))
	var beer_name: String = str(bd.get("recipe_name", _tank.recipe_name))
	return {
		"title": "FMT #%d%s" % [_tank.tank_id, (" — " + beer_name) if beer_name != "" else ""],
		"profile": base_profile.tasted_during_fermentation(_ferment_flavor_progress()),
		"ctx": {
			"ibu": float(bd.get("flavor_ibu", -1.0)),
			"body_score": float(bd.get("flavor_body", -1.0)),
			"faults": {
				"diacetyl": _tank.diacetyl_level,
				"acetaldehyde": _tank.acetaldehyde_level,
				"dms": _tank.dms_level,
			},
			"seed_key": "brew%d_day%d" % [brew_id, day],
		},
		"sample_id": "brew%d" % brew_id if brew_id >= 0 else "tank%d" % _tank.tank_id,
	}

func _open_tasting_card() -> void:
	var s := tasting_sample()
	var card = preload("res://scripts/ui/tasting_card.gd").new()
	card.setup(str(s.title), s.profile, s.ctx, str(s.sample_id))
	get_tree().current_scene.add_child(card)

func _show_tank_reads() -> void:
	# ── Try to record a tank read (1 per game hour limit) ──
	var read_result: Dictionary = _tank.take_tank_read()
	var read_was_recorded: bool = not read_result.is_empty()

	# ── Grant yeast knowledge if a read was recorded ──
	if read_was_recorded:
		var yk = _tank.get_node_or_null("/root/YeastKnowledge")
		if yk:
			var yeast_name: String = _tank.batch_data.get("yeast_name", "")
			var yeast_family: int = _tank.batch_data.get("yeast_family", 0)
			var ferm_hour: int = _tank.batch_data.get("fermentation_hour", 0)
			var primary_end: int = _tank.batch_data.get("primary_end_day", 2)
			# Use primary_end * 3 as "days_to_final" for XP bonus calculation
			# (reads during active fermentation are worth more)
			yk.record_read(yeast_name, yeast_family, ferm_hour, primary_end * 3)
	var lr = _tank.get_node_or_null("/root/LessonRunner")
	if lr:
		lr.notify("tank_read_taken", {"state": _tank.state, "days": _tank.days_fermenting})

	var layer := CanvasLayer.new()
	layer.name = "TankReadsPopup"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 540)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -220
	panel.offset_top = -270
	panel.offset_right = 220
	panel.offset_bottom = 270
	layer.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	# ── Title + brand color swatch ──
	var lc_str: String  = _tank.batch_data.get("label_color", "")
	var brand_col: Color = Color(lc_str) if lc_str != "" else Color(0.83, 0.66, 0.20)

	var recipe_name: String = _tank.batch_data.get("recipe_name", "")

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 8)
	vbox.add_child(title_row)

	var sw1 := ColorRect.new()
	sw1.color               = brand_col
	sw1.custom_minimum_size = Vector2(16, 16)
	title_row.add_child(sw1)

	var title := Label.new()
	title.text = "FMT #%d%s" % [_tank.tank_id,
		(" — " + recipe_name) if recipe_name != "" else ""]
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", brand_col.lightened(0.35))
	title_row.add_child(title)

	var sw2 := ColorRect.new()
	sw2.color               = brand_col
	sw2.custom_minimum_size = Vector2(16, 16)
	title_row.add_child(sw2)

	# ── Read recorded badge ──
	if read_was_recorded:
		var badge := Label.new()
		badge.text = "Read recorded!"
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(badge)
	else:
		var cooldown := Label.new()
		cooldown.text = "(already read this hour — next read available next hour)"
		cooldown.add_theme_font_size_override("font_size", 10)
		cooldown.add_theme_color_override("font_color", Color(0.7, 0.55, 0.35))
		cooldown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(cooldown)

	# ── Phase badge ──
	var phase_label := Label.new()
	var phase_text: String = _tank.batch_data.get("fermentation_phase", "Unknown")
	phase_label.text = phase_text
	phase_label.add_theme_font_size_override("font_size", 14)
	phase_label.add_theme_color_override("font_color", Color(0.95, 0.7, 0.2))
	phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(phase_label)

	# ── Separator ──
	var sep := HSeparator.new()
	vbox.add_child(sep)

	# ── Taste a sample — what YOUR palate picks out (taster-judging-system).
	# The exact chart is gone from here on purpose: the recipe preview stays
	# exact, but tasting the real beer is filtered by the player's palate.
	var fp_dict: Dictionary = _tank.batch_data.get("flavor_profile", {})
	if fp_dict is Dictionary and not fp_dict.is_empty():
		var taste_btn := Button.new()
		taste_btn.text = "👅  Taste a sample  (%d min)" % int(Tasting.TASTE_MINUTES)
		taste_btn.custom_minimum_size = Vector2(0, 34)
		taste_btn.pressed.connect(_open_tasting_card)
		vbox.add_child(taste_btn)
		vbox.add_child(HSeparator.new())

	if _tank.batch_data.size() > 0:
		var bd: Dictionary = _tank.batch_data

		# Brew ID + Beer Name
		_add_tank_read_row(vbox, "Brew ID", "#%d" % bd.get("brew_id", -1))
		_add_tank_read_row(vbox, "Beer", "%s" % bd.get("recipe_name", _tank.recipe_name))
		_add_tank_read_row(vbox, "Style", "%s" % bd.get("style", _tank.target_style))

		# ── Yeast Type (always visible) ──
		var yeast_display: String = bd.get("yeast_name", "")
		if yeast_display == "":
			yeast_display = "Unknown"
		var yeast_gen: int = bd.get("yeast_generation", 1)
		if yeast_gen > 1:
			yeast_display += " (Gen %d)" % yeast_gen
		_add_tank_read_row(vbox, "Yeast", yeast_display)

		# ── Yeast Knowledge (if autoload is present) ──
		var yk_reads = _tank.get_node_or_null("/root/YeastKnowledge")
		var yk_yeast_name: String = bd.get("yeast_name", "")
		if yk_reads and yk_yeast_name != "":
			var knowledge_level: float = yk_reads.get_brand_level(yk_yeast_name)
			var knowledge_label_str: String = yk_reads.get_knowledge_label(yk_yeast_name)
			var read_count: int = yk_reads.get_brand_reads(yk_yeast_name)
			var knowledge_color: Color = Color(0.4, 0.85, 0.95) if knowledge_level >= 50.0 else Color(0.7, 0.65, 0.55)
			_add_tank_read_row_colored(vbox, "Yeast Knowledge", "%s (%.0f/100)" % [knowledge_label_str, knowledge_level], knowledge_color)
			_add_tank_read_row(vbox, "Yeast Reads (all time)", "%d" % read_count)

			# Show flavor note if knowledge is high enough
			var flavor_note: String = yk_reads.get_flavor_note(yk_yeast_name, bd.get("yeast_family", 0))
			if flavor_note != "":
				var note_label := Label.new()
				note_label.text = flavor_note
				note_label.add_theme_font_size_override("font_size", 11)
				note_label.add_theme_color_override("font_color", Color(0.65, 0.8, 0.65))
				note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				vbox.add_child(note_label)

		# ── Separator ──
		vbox.add_child(HSeparator.new())

		# True to Brand
		var ttb: float = bd.get("true_to_brand", 0.0)
		_add_tank_read_row(vbox, "True to Brand", "%.0f / 100" % ttb)

		# ── Primary: Gravity in Plato ──
		var current_plato_val: float = _tank.current_plato
		var og_p: float = _tank.og_plato
		var fg_p: float = _tank.fg_plato
		var plato_arrow: String = "  ↓" if current_plato_val > fg_p * 1.02 else ""
		_add_tank_read_row(vbox, "Gravity", "%.1f°P%s" % [current_plato_val, plato_arrow])
		_add_tank_read_row(vbox, "OG / FG", "%.1f / %.1f°P" % [og_p, fg_p])
		if SourBeer.is_soured(bd):
			_add_tank_read_row(vbox, "pH", "%.1f (%s)" % [float(bd["beer_ph"]), SourBeer.method_text(bd)])
		elif bd.has("beer_ph"):
			_add_tank_read_row(vbox, "pH", "%.1f" % float(bd["beer_ph"]))
		var fruit_p: float = SourBeer.fruit_aim(bd)
		if fruit_p >= 0.0:
			_add_tank_read_row(vbox, "Fruit", "%.0f lb, aim for %.1f°P" % [float(bd["fruit_lbs"]), fruit_p])
			_add_tank_read_row_colored(vbox, "FG vs fruit", SourBeer.match_text(fg_p, fruit_p), SourBeer.match_color(fg_p, fruit_p))

		# ── Secondary: ABV (derived from gravity drop) ──
		var current_abv: float = bd.get("current_abv", 0.0)
		var target_abv: float = bd.get("target_abv", _tank.actual_abv)
		_add_tank_read_row(vbox, "ABV", "%.2f%% (est. %.1f%%)" % [current_abv, target_abv])

		# Temperature — show target during yeast cool / conditioning
		if _tank.state == FermentorTank.FermentorState.COLD_CRASH:
			var _is_dh: bool = _tank.dry_hop_oz > 0.0
			var cool_target: float = 55.0 if _is_dh else (32.0 if _tank.is_lager else 34.0)
			var temp_color: Color = Color(0.4, 0.75, 1.0) if _tank.current_temp_f > cool_target + 5.0 else Color(0.4, 0.85, 0.4)
			_add_tank_read_row_colored(vbox, "Temp", "%.1f°F → %.0f°F" % [_tank.current_temp_f, cool_target], temp_color)
			var yeast_cool_text: String = "Ready" if _tank.cold_crash_days >= 2 else "Day %d — cooling" % _tank.cold_crash_days
			var yeast_cool_color: Color = Color(0.4, 0.85, 0.4) if _tank.cold_crash_days >= 2 else Color(0.95, 0.85, 0.3)
			_add_tank_read_row_colored(vbox, "Yeast Cool", yeast_cool_text, yeast_cool_color)
			# Harvest readiness
			var h_info: Dictionary = _tank.get_harvest_readiness()
			var h_color: Color = Color(0.4, 0.85, 0.4) if h_info["cell_mult"] >= 0.9 else Color(0.95, 0.85, 0.3) if h_info["cell_mult"] >= 0.7 else Color(0.95, 0.5, 0.2)
			if _tank.yeast_already_harvested:
				_add_tank_read_row_colored(vbox, "Harvest", "Done", Color(0.4, 0.85, 0.4))
			else:
				_add_tank_read_row_colored(vbox, "Harvest", h_info["label"], h_color)
		elif _tank.state == FermentorTank.FermentorState.CONDITIONING:
			_add_tank_read_row_colored(vbox, "Temp", "%.1f°F (holding)" % _tank.current_temp_f, Color(0.4, 0.75, 1.0))
			_add_tank_read_row(vbox, "Cold Mature", "Day %d / %d" % [_tank.conditioning_days, 3 if not _tank.is_lager else 5])
		else:
			_add_tank_read_row(vbox, "Temp", "%.1f°F" % _tank.current_temp_f)

		# ── Separator ──
		vbox.add_child(HSeparator.new())

		# ── Off-Flavor Status ──
		var diacetyl: float = _tank.diacetyl_level
		var acetaldehyde: float = _tank.acetaldehyde_level
		var diacetyl_text: String = _off_flavor_label(diacetyl)
		var acet_text: String = _off_flavor_label(acetaldehyde)
		var diacetyl_color: Color = _off_flavor_color(diacetyl)
		var acet_color: Color = _off_flavor_color(acetaldehyde)
		_add_tank_read_row_colored(vbox, "Diacetyl", diacetyl_text, diacetyl_color)
		_add_tank_read_row_colored(vbox, "Acetaldehyde", acet_text, acet_color)

		# ── Separator ──
		vbox.add_child(HSeparator.new())

		# SRM + IBUs + Volume + Hop Load
		if Seltzer.is_seltzer(bd):
			_add_tank_read_row_colored(vbox, "Color", Seltzer.color_text(bd), Seltzer.color_of(bd))
			_add_tank_read_row(vbox, "Flavor added", "%s (%s)" % [Seltzer.flavor_names(bd), Seltzer.dose_text(bd)])
			_add_tank_read_row(vbox, "Calories", "%d per 12 oz when it's done" % Seltzer.calories_of(bd, og_p, fg_p))
		else:
			_add_tank_read_row(vbox, "SRM", "%.1f" % bd.get("srm", _tank.actual_srm))
		_add_tank_read_row(vbox, "IBUs", "%.0f" % bd.get("ibus", _tank.actual_ibu))
		_add_tank_read_row(vbox, "Volume", "%.2f BBL" % _tank.current_bbl)
		var hop_load_val := HopYield.calculate_hop_load_lb_per_bbl(_tank.total_hop_oz, _tank.current_bbl)
		var yk_hop = get_node_or_null("/root/YeastKnowledge")
		if yk_hop and yk_hop.has_yield_knowledge():
			var est_yield := HopYield.calculate_yield(hop_load_val, false)
			_add_tank_read_row(vbox, "Hop Load", "%.2f lb/bbl  (yield est. %.0f%%)" % [hop_load_val, est_yield * 100.0])
		else:
			_add_tank_read_row(vbox, "Hop Load", "%.2f lb/bbl" % hop_load_val)

		# ── Dry Hop & Yeast Health Section ──
		var has_dry_hop_data: bool = _tank.biotrans_dry_hop_oz > 0.0 or _tank.post_harvest_dry_hop_oz > 0.0
		if has_dry_hop_data:
			vbox.add_child(HSeparator.new())
			var dh_header := Label.new()
			dh_header.text = "Dry Hopping"
			dh_header.add_theme_font_size_override("font_size", 15)
			dh_header.add_theme_color_override("font_color", Color(0.95, 0.75, 0.3))
			dh_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vbox.add_child(dh_header)

		if _tank.biotrans_dry_hop_oz > 0.0:
			var bio_lbs: float = _tank.biotrans_dry_hop_oz / 16.0
			_add_tank_read_row_colored(vbox, "Biotrans DH", "%.1f lbs (2.5x flavor)" % bio_lbs, Color(0.95, 0.75, 0.3))
		if _tank.post_harvest_dry_hop_oz > 0.0:
			var ph_lbs: float = _tank.post_harvest_dry_hop_oz / 16.0
			_add_tank_read_row(vbox, "Post-Harvest DH", "%.1f lbs" % ph_lbs)

		# ── Yeast Health (shows when biotrans has affected viability) ──
		if _tank.biotrans_viability_penalty > 0.0:
			# Color: green if light penalty, yellow if moderate, red if heavy
			var viab_now: float = _tank.yeast_viability
			var yeast_health_color: Color
			var yeast_health_label: String
			var yeast_health_note: String
			if _tank.biotrans_viability_penalty < 0.10:
				yeast_health_color = Color(0.4, 0.85, 0.4)
				yeast_health_label = "Healthy"
				yeast_health_note = "Light biotrans load — yeast barely noticed the hops. Safe to repitch."
			elif _tank.biotrans_viability_penalty < 0.25:
				yeast_health_color = Color(0.95, 0.85, 0.3)
				yeast_health_label = "Stressed"
				yeast_health_note = "Moderate biotrans load — yeast is working through hop stress. Still repitchable, but expect lower viability at harvest."
			else:
				yeast_health_color = Color(0.95, 0.4, 0.3)
				yeast_health_label = "Strained"
				yeast_health_note = "Heavy biotrans load — hop oils hit the yeast hard. Harvested yeast will have significantly reduced viability. Consider using a fresh pitch for the next batch."

			_add_tank_read_row_colored(vbox, "Yeast Health", "%s (viab. %.0f%%)" % [yeast_health_label, viab_now * 100.0], yeast_health_color)
			_add_tank_read_row_colored(vbox, "Biotrans Impact", "-%.0f%% viability" % (_tank.biotrans_viability_penalty * 100.0), yeast_health_color)

			# Contextual note — explains this is NORMAL for the type of dry hop they did
			var note := Label.new()
			note.text = yeast_health_note
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			note.add_theme_font_size_override("font_size", 11)
			note.add_theme_color_override("font_color", yeast_health_color.lerp(Color(0.7, 0.68, 0.6), 0.3))
			note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vbox.add_child(note)

		# Day counter (now shows hours too)
		var tm = _tank.get_node_or_null("/root/TimeManager")
		var time_str: String = "Day %d / %d" % [_tank.days_fermenting, _tank.ferment_days_total]
		if tm:
			time_str += "  (%d:00)" % tm.hour
		_add_tank_read_row(vbox, "Day", time_str)

		# ── Additives used on this batch (what they did + how to verify) ──
		_add_additives_section(vbox, bd)

		# Harvest status — only available during Yeast Cool (COLD_CRASH) phase
		var harvest_text: String = ""
		var harvest_color: Color = Color(0.6, 0.58, 0.5)
		if _tank.yeast_already_harvested:
			harvest_text = "Done"
			harvest_color = Color(0.4, 0.85, 0.4)
		elif _tank.state == FermentorTank.FermentorState.COLD_CRASH:
			var h_info: Dictionary = _tank.get_harvest_readiness()
			harvest_text = h_info["label"]
			harvest_color = Color(0.4, 0.85, 0.4) if h_info["cell_mult"] >= 0.9 else Color(0.95, 0.85, 0.3) if h_info["cell_mult"] >= 0.7 else Color(0.95, 0.5, 0.2)
		elif _tank.state in [FermentorTank.FermentorState.CONDITIONING, FermentorTank.FermentorState.READY]:
			harvest_text = "Window closed"
			harvest_color = Color(0.6, 0.55, 0.45)
		else:
			harvest_text = "Cool tank first"
		_add_tank_read_row_colored(vbox, "Harvest", harvest_text, harvest_color)

		# ── Attenuation progress bar (gravity-based) ──
		var progress_row := HBoxContainer.new()
		vbox.add_child(progress_row)
		var prog_label := Label.new()
		prog_label.text = "Attenuation"
		prog_label.add_theme_font_size_override("font_size", 13)
		prog_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		prog_label.custom_minimum_size = Vector2(130, 0)
		progress_row.add_child(prog_label)

		var progress_bar := ProgressBar.new()
		var total_drop: float = og_p - fg_p
		var ferm_progress: float = 0.0
		if total_drop > 0.0:
			ferm_progress = clampf((og_p - current_plato_val) / total_drop, 0.0, 1.0) * 100.0
		progress_bar.value = ferm_progress
		progress_bar.max_value = 100.0
		progress_bar.custom_minimum_size = Vector2(180, 18)
		progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		progress_row.add_child(progress_bar)

		var pct_label := Label.new()
		pct_label.text = "%.0f%%" % ferm_progress
		pct_label.add_theme_font_size_override("font_size", 13)
		pct_label.custom_minimum_size = Vector2(50, 0)
		pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		progress_row.add_child(pct_label)

		# ── Reads collected counter ──
		var reads: Array = bd.get("tank_reads", [])
		_add_tank_read_row(vbox, "Reads (this batch)", "%d" % reads.size())

		# ── "View Fermentation Curve" + "View Diacetyl Trend" buttons ──
		if reads.size() >= 2:
			var graph_btns := HBoxContainer.new()
			graph_btns.add_theme_constant_override("separation", 8)
			vbox.add_child(graph_btns)

			var curve_btn := Button.new()
			curve_btn.text = "Fermentation Curve"
			curve_btn.custom_minimum_size = Vector2(0, 34)
			curve_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			curve_btn.pressed.connect(func():
				_show_fermentation_curve(bd, layer)
			)
			graph_btns.add_child(curve_btn)

			var dia_btn := Button.new()
			dia_btn.text = "Diacetyl Trend"
			dia_btn.custom_minimum_size = Vector2(0, 34)
			dia_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			dia_btn.pressed.connect(func():
				_show_diacetyl_trend(bd, layer)
			)
			graph_btns.add_child(dia_btn)
			# (12-11) pad: D-pad left/right between the two graphs (the auto
			# neighbour search skipped Diacetyl Trend and jumped to Close).
			curve_btn.focus_neighbor_right = curve_btn.get_path_to(dia_btn)
			dia_btn.focus_neighbor_left = dia_btn.get_path_to(curve_btn)
			_tank_reads_graph_btns = [curve_btn, dia_btn]
		elif reads.size() == 1:
			var hint := Label.new()
			hint.text = "(take at least 2 reads to plot the fermentation curve)"
			hint.add_theme_font_size_override("font_size", 10)
			hint.add_theme_color_override("font_color", Color(0.55, 0.5, 0.4))
			hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vbox.add_child(hint)

	else:
		var empty_label := Label.new()
		empty_label.text = "\nNo batch data available.\nThis tank may have been filled before\nthe Brew Log was installed."
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
		vbox.add_child(empty_label)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()
		layer.queue_free()
	)
	vbox.add_child(close_btn)
	if _tank_reads_graph_btns.size() == 2:
		for gb in _tank_reads_graph_btns:
			(gb as Control).focus_neighbor_bottom = (gb as Control).get_path_to(close_btn)
		close_btn.focus_neighbor_top = close_btn.get_path_to(_tank_reads_graph_btns[1])
		_tank_reads_graph_btns = []

	get_tree().current_scene.add_child(layer)


var _tank_reads_graph_btns: Array = []

## Show the fermentation curve graph built from ONLY the player's collected reads.
func _show_fermentation_curve(bd: Dictionary, parent_layer: CanvasLayer) -> void:
	var reads: Array = bd.get("tank_reads", [])
	if reads.size() < 2:
		return

	var curve_layer := CanvasLayer.new()
	curve_layer.name = "FermCurvePopup"
	curve_layer.layer = 92
	curve_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	curve_layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(580, 420)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -290
	panel.offset_top = -210
	panel.offset_right = 290
	panel.offset_bottom = 210
	curve_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Fermentation Curve — %s (#%d)" % [
		bd.get("recipe_name", "Unknown"), bd.get("brew_id", -1)]
	title.add_theme_font_size_override("font_size", 16)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "%d reads collected" % reads.size()
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# ── The graph ──
	var graph := _FermentationGraph.new()
	graph.custom_minimum_size = Vector2(520, 260)
	graph.reads = reads
	graph.target_abv = bd.get("target_abv", 0.0)
	graph.og_plato = bd.get("og_plato", 12.0)
	graph.fg_plato = bd.get("fg_plato", 2.5)
	vbox.add_child(graph)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()
		curve_layer.queue_free()
	)
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(curve_layer)


## Show the diacetyl + acetaldehyde trend graph from collected tank reads.
func _show_diacetyl_trend(bd: Dictionary, parent_layer: CanvasLayer) -> void:
	var reads: Array = bd.get("tank_reads", [])
	if reads.size() < 2:
		return

	var trend_layer := CanvasLayer.new()
	trend_layer.name = "DiacetylTrendPopup"
	trend_layer.layer = 92
	trend_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	trend_layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(580, 420)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -290
	panel.offset_top = -210
	panel.offset_right = 290
	panel.offset_bottom = 210
	trend_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Diacetyl Trend — %s (#%d)" % [
		bd.get("recipe_name", "Unknown"), bd.get("brew_id", -1)]
	title.add_theme_font_size_override("font_size", 16)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "%d reads collected" % reads.size()
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	var graph := _DiacetylGraph.new()
	graph.custom_minimum_size = Vector2(520, 260)
	graph.reads = reads
	vbox.add_child(graph)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()
		trend_layer.queue_free()
	)
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(trend_layer)


## Convert an off-flavor level (0-1) to a human-readable label.
func _off_flavor_label(level: float) -> String:
	if level < 0.05:
		return "Clean"
	elif level < 0.15:
		return "Trace"
	elif level < 0.30:
		return "Low"
	elif level < 0.50:
		return "Moderate"
	elif level < 0.70:
		return "Noticeable"
	else:
		return "Strong"

## Get color for off-flavor level (green = clean, yellow = moderate, red = strong).
func _off_flavor_color(level: float) -> Color:
	if level < 0.05:
		return Color(0.4, 0.85, 0.4)   # green — clean
	elif level < 0.15:
		return Color(0.6, 0.8, 0.4)    # yellow-green — trace
	elif level < 0.30:
		return Color(0.85, 0.8, 0.3)   # yellow — low
	elif level < 0.50:
		return Color(0.95, 0.7, 0.2)   # orange — moderate
	else:
		return Color(0.95, 0.4, 0.3)   # red — noticeable/strong

## Helper: add a label-value row with a custom value color.
func _add_tank_read_row_colored(parent: VBoxContainer, label_text: String, value_text: String, value_color: Color) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(130, 0)
	row.add_child(lbl)

	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 14)
	val.add_theme_color_override("font_color", value_color)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

## Helper: add a label-value row to the tank reads panel
func _add_tank_read_row(parent: VBoxContainer, label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(130, 0)
	row.add_child(lbl)

	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 14)
	val.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

## Add an "Additives" block listing every enzyme/fining dosed on this batch, the
## concrete effect the game applied, and where the player can verify it. No-op if
## nothing was dosed. Shared shape used by fermentor + bright-tank Tank Reads.
func _add_additives_section(parent: VBoxContainer, bd: Dictionary) -> void:
	if not EnzymeReport.has_any(bd):
		return
	parent.add_child(HSeparator.new())
	var header := Label.new()
	header.text = "── Additives ──"
	header.add_theme_font_size_override("font_size", 13)
	header.add_theme_color_override("font_color", Color(0.7, 0.9, 0.55))
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(header)

	for entry in EnzymeReport.dosed_entries(bd):
		var name_lbl := Label.new()
		name_lbl.text = "%s — %.0f%% dose" % [entry["brand"], entry["strength"] * 100.0]
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", Color.html(entry["color"]))
		parent.add_child(name_lbl)

		var eff_lbl := Label.new()
		eff_lbl.text = "  " + entry["effect"]
		eff_lbl.add_theme_font_size_override("font_size", 11)
		eff_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.78))
		eff_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		parent.add_child(eff_lbl)

		if entry["check"] != "":
			var chk_lbl := Label.new()
			chk_lbl.text = "  " + entry["check"]
			chk_lbl.add_theme_font_size_override("font_size", 10)
			chk_lbl.add_theme_color_override("font_color", Color(0.6, 0.7, 0.55))
			chk_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			parent.add_child(chk_lbl)

func _harvest_yeast() -> void:
	# Check if yeast was already harvested from this brew
	var yi = _tank.get_node_or_null("/root/YeastInventory")
	if yi and yi.was_harvested_from_brew(_tank.brew_id):
		_show_simple_popup("Already Harvested",
			"Yeast has already been harvested from this batch (Brew #%d)." % _tank.brew_id)
		return

	# Trace the pathway from the bottom cone looking for a keg coupler
	# or a direct hose to a yeast keg / another FMT
	var harvest_info = _find_harvest_target()
	if harvest_info == null:
		var has_drain_path: bool = _analyze_harvest_pathway().get("has_drain", false)
		_show_no_harvest_target_popup(has_drain_path)
		return

	var target = harvest_info["target"]
	var method: int = harvest_info["method"]

	# Validate the target
	if method == YeastBatch.HarvestMethod.VESSEL:
		# Target is a YeastKeg (either via keg coupler pathway or direct hose)
		if target.has_method("can_receive") and not target.can_receive():
			var reason: String = "not empty" if target.state != 0 else "dirty — clean it first"
			_show_simple_popup("Keg Not Ready",
				"Yeast Keg #%d is %s." % [target.keg_id, reason])
			return
		_start_harvest_with_waste_out(YeastBatch.HarvestMethod.VESSEL, target)
	elif method == YeastBatch.HarvestMethod.CONE_TO_CONE:
		# Target is another FermentorTank
		if target.state != 0:  # not EMPTY
			_show_simple_popup("Fermentor Not Empty",
				"FMT #%d is not empty.\nCone to cone needs an empty fermentor that you're about to knock out into." % target.tank_id)
			return
		if not target.is_clean:
			_show_simple_popup("Fermentor Not Clean",
				"FMT #%d is dirty — run CIP first." % target.tank_id)
			return
		_start_harvest_with_waste_out(YeastBatch.HarvestMethod.CONE_TO_CONE, target)
	else:
		_show_simple_popup("Wrong Connection",
			"The pathway ends at something that can't receive yeast.\n" +
			"You need a Keg Coupler → Yeast Keg, or a hose to another Fermentor.")

## Find a valid harvest target by tracing the pathway from the FMT.
## Ignores valve open/close state — valves are managed inside the minigame.
## Checks:
##   1. ALL parts connected to this FMT (any valve_id) for keg couplers
##      with a YeastKeg snapped on or hosed.
##   2. Direct hose from this FMT to a YeastKeg or another FMT.
## Returns { "target": Node, "method": int } or null if nothing found.
func _find_harvest_target():
	# ── Method 1: Check ALL parts on this FMT for any keg coupler w/ YeastKeg ──
	var all_fmt_parts = _find_all_parts_on_fmt()
	print("[FermentorInteraction] _find_harvest_target: found %d parts on FMT #%d" % [
		all_fmt_parts.size(), _tank.tank_id])
	for _dbg_part in all_fmt_parts:
		if is_instance_valid(_dbg_part):
			var _pk = _dbg_part.part_key if _dbg_part is ConnectablePart else "???"
			print("  - Part: %s  part_key=%s  is_kc=%s" % [_dbg_part.name, _pk, str(_dbg_part is KegCoupler)])

	# First pass: look for keg couplers specifically
	for part in all_fmt_parts:
		if not is_instance_valid(part):
			continue
		if not (part is ConnectablePart):
			continue
		if part.part_key == "keg_coupler":
			var yeast_keg = _find_yeast_keg_on_coupler(part)
			if yeast_keg != null:
				print("[FermentorInteraction] Found YeastKeg on keg_coupler %s" % part.name)
				return { "target": yeast_keg, "method": YeastBatch.HarvestMethod.VESSEL }
			print("[FermentorInteraction] Keg coupler %s found but no YeastKeg on it" % part.name)

	# Second pass: check ANY part for attached yeast keg (via hose or snap)
	for part in all_fmt_parts:
		if not is_instance_valid(part):
			continue
		var yeast_keg = _find_yeast_keg_on_coupler(part)
		if yeast_keg != null:
			return { "target": yeast_keg, "method": YeastBatch.HarvestMethod.VESSEL }

	# ── Method 3: Direct hose from this FMT to a YeastKeg or another FMT ──
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		var other_end = null
		if hose.source_owner == _tank:
			other_end = hose.target_owner
		elif hose.target_owner == _tank:
			other_end = hose.source_owner
		else:
			continue

		if other_end == null:
			continue

		# YeastKeg — direct hose harvest
		if other_end.has_method("can_receive"):
			return { "target": other_end, "method": YeastBatch.HarvestMethod.VESSEL }
		# Another FermentorTank — cone to cone
		if other_end.has_method("start_fermentation") and other_end != _tank:
			return { "target": other_end, "method": YeastBatch.HarvestMethod.CONE_TO_CONE }

	# ── Method 4: Check hoses connected to parts that are on this FMT ──
	# (Catches cases where a hose goes FROM a part TO a YeastKeg/FMT)
	for part in all_fmt_parts:
		if not is_instance_valid(part):
			continue
		for hose in ground_hoses:
			if not is_instance_valid(hose):
				continue
			var other_end = null
			if hose.source_owner == part:
				other_end = hose.target_owner
			elif hose.target_owner == part:
				other_end = hose.source_owner
			else:
				continue
			if other_end == null or other_end == _tank:
				continue
			# Skip other ConnectableParts (those are part of the chain, not targets)
			if other_end is ConnectablePart:
				continue
			if other_end.has_method("can_receive"):
				return { "target": other_end, "method": YeastBatch.HarvestMethod.VESSEL }
			if other_end.has_method("start_fermentation") and other_end != _tank:
				return { "target": other_end, "method": YeastBatch.HarvestMethod.CONE_TO_CONE }

	# ── Method 5: Brute-force — scan ALL KegCouplers in scene for one ──
	# that has an attached YeastKeg AND traces back to this tank via
	# the parts chain or HoseSystem. This catches cases where the BFS
	# in _find_all_parts_on_fmt() misses the chain.
	print("[FermentorInteraction] Method 5: brute-force scan of all KegCouplers in scene")
	var all_couplers = get_tree().get_nodes_in_group("connectable_parts")
	for node in all_couplers:
		if not is_instance_valid(node) or not (node is KegCoupler):
			continue
		var kc := node as KegCoupler
		# Check if this coupler has a yeast keg attached
		var yk = kc.attached_keg
		if yk == null or not is_instance_valid(yk):
			continue
		if not yk.has_method("can_receive"):
			continue
		# Verify this coupler is connected to THIS tank by walking backwards
		# through the port chain looking for a part connected to _tank via HoseSystem
		if _coupler_traces_to_this_tank(kc):
			print("[FermentorInteraction] Method 5: KegCoupler %s with %s traces to FMT #%d!" % [
				kc.name, yk.name, _tank.tank_id])
			return { "target": yk, "method": YeastBatch.HarvestMethod.VESSEL }

	# ── Method 6: Last resort — any YeastKeg near any part on this tank ──
	# If the coupler somehow doesn't have attached_keg but a YeastKeg is nearby
	var yeast_kegs_in_scene = get_tree().get_nodes_in_group("yeast_kegs")
	if yeast_kegs_in_scene.is_empty():
		yeast_kegs_in_scene = get_tree().current_scene.find_children("*", "YeastKeg", true, false)
	for yk in yeast_kegs_in_scene:
		if not is_instance_valid(yk) or not yk.has_method("can_receive"):
			continue
		# Check proximity to ANY part on this FMT
		for part in all_fmt_parts:
			if not is_instance_valid(part) or not (part is Node2D):
				continue
			var dist = (part as Node2D).global_position.distance_to(yk.global_position)
			if dist < 80.0:
				print("[FermentorInteraction] Method 6: YeastKeg %s near part %s (dist=%.0f)" % [
					yk.name, part.name, dist])
				return { "target": yk, "method": YeastBatch.HarvestMethod.VESSEL }

	print("[FermentorInteraction] _find_harvest_target: no valid target found for FMT #%d" % _tank.tank_id)
	return null

## Check if a KegCoupler traces back to _tank through the parts chain.
func _coupler_traces_to_this_tank(coupler: KegCoupler) -> bool:
	# Walk backwards through connected_to_part links
	var visited: Dictionary = {}
	var queue: Array = [coupler]
	visited[coupler.get_instance_id()] = true

	while not queue.is_empty():
		var current = queue.pop_front()
		if not is_instance_valid(current) or not (current is ConnectablePart):
			continue
		for port_data in (current as ConnectablePart).ports:
			var connected = port_data.get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				continue
			# If we reach the tank itself, success!
			if connected == _tank:
				return true
			if connected is ConnectablePart and not visited.has(connected.get_instance_id()):
				visited[connected.get_instance_id()] = true
				queue.append(connected)

	# Also check HoseSystem — the first part in chain connects to tank via HoseSystem
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		for part_id in visited:
			# Find the actual node for this instance ID
			for node in queue:
				pass  # visited dict has instance IDs but we need nodes
		# Simpler: check tank's HoseSystem ports and see if any connect to visited parts
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if not port_info.is_occupied:
				continue
			var other_port_id = port_info.connected_to
			if hs.ports.has(other_port_id):
				var other_owner = hs.ports[other_port_id].owner_node
				if other_owner and is_instance_valid(other_owner) and visited.has(other_owner.get_instance_id()):
					return true

	return false

## Walk the ConnectablePart chain starting from a valve on this FMT.
## Follows part-to-part connections looking for a KegCoupler at the end.
## Returns the KegCoupler ConnectablePart, or null if the path doesn't
## end at one (or a closed valve blocks the way).
func _find_keg_coupler_on_pathway(valve_id: String) -> ConnectablePart:
	# Find all connectable parts in the scene
	var all_parts = get_tree().get_nodes_in_group("connectable_parts")
	if all_parts.is_empty():
		return null

	# Find parts that are connected to this tank's valve
	# (A part's first port connects to the tank valve position)
	var starting_parts: Array = []
	var tank_valve = _get_existing_valve(valve_id)

	# Check ground hoses for a hose from this tank to a ConnectablePart
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank and hose.target_owner is ConnectablePart:
			starting_parts.append(hose.target_owner)
		elif hose.target_owner == _tank and hose.source_owner is ConnectablePart:
			starting_parts.append(hose.source_owner)

	# Also check parts that registered a port to this tank in HoseSystem
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if not port_info.is_occupied:
				continue
			# Only follow ports that match the requested valve
			if valve_id != "" and port_info.valve_id != valve_id:
				continue
			var other_port_id = port_info.connected_to
			if hs.ports.has(other_port_id):
				var other_owner = hs.ports[other_port_id].owner_node
				if other_owner is ConnectablePart and other_owner not in starting_parts:
					starting_parts.append(other_owner)

	# Walk the chain from each starting part
	for start_part in starting_parts:
		var result = _walk_parts_chain_for_coupler(start_part)
		if result != null:
			return result

	return null

## Walk connected ConnectableParts looking for a keg_coupler.
## Ignores valve open/close state — we just need to know the physical path exists.
## Valve state is managed by the player inside the waste-out minigame.
func _walk_parts_chain_for_coupler(start: ConnectablePart) -> ConnectablePart:
	var visited: Dictionary = {}
	var queue: Array = [start]
	visited[start.get_instance_id()] = true

	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()

		# Check if this part IS a keg coupler
		if current.part_key == "keg_coupler":
			return current

		# Follow connections to other parts (ignore valve state)
		for port_data in current.ports:
			var connected = port_data.get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				continue
			if not (connected is ConnectablePart):
				continue
			if visited.has(connected.get_instance_id()):
				continue
			visited[connected.get_instance_id()] = true
			queue.append(connected)

	return null

## Auto-open all butterfly valves on the parts pathway from the bottom cone.
## Called when the player starts a harvest so yeast can actually flow.
func _auto_open_pathway_valves() -> void:
	var all_parts = _find_all_parts_on_fmt()
	var opened_count: int = 0
	for part in all_parts:
		if not is_instance_valid(part):
			continue
		if not (part is ConnectablePart):
			continue
		var part_def = PartsDatabase.get_part_by_key(part.part_key)
		if part_def and (part_def.can_open_close or part_def.is_drain):
			if not part.is_open:
				part.is_open = true
				part.valve_toggled.emit(part, true)
				part.queue_redraw()
				opened_count += 1
	if opened_count > 0:
		print("[FermentorInteraction] Auto-opened %d valve(s) on FMT #%d pathway" % [opened_count, _tank.tank_id])

## Check if a YeastKeg is connected to a KegCoupler via direct attach, hose,
## HoseSystem, or proximity (within snap range).
func _find_yeast_keg_on_coupler(coupler: ConnectablePart):
	# Method 0: Direct keg attachment (KegCoupler.attached_keg — snapped on, no hose)
	if coupler is KegCoupler:
		var kc := coupler as KegCoupler
		if kc.attached_keg != null and is_instance_valid(kc.attached_keg):
			print("[FermentorInteraction] Method 0: found attached_keg %s on coupler %s" % [
				kc.attached_keg.name, coupler.name])
			return kc.attached_keg
		else:
			print("[FermentorInteraction] Method 0: KegCoupler %s has no attached_keg" % coupler.name)

	# Method A: Check ground_hoses for a hose between the coupler and a YeastKeg
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		var other_end = null
		if hose.source_owner == coupler:
			other_end = hose.target_owner
		elif hose.target_owner == coupler:
			other_end = hose.source_owner
		else:
			continue
		if other_end and other_end.has_method("can_receive"):
			return other_end

	# Method B: Check HoseSystem ports on the coupler for a YeastKeg connection
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		var coupler_ports = hs.get_ports_for_owner(coupler)
		for port_info in coupler_ports:
			if not port_info.is_occupied:
				continue
			var other_port_id = port_info.connected_to
			if hs.ports.has(other_port_id):
				var other_owner = hs.ports[other_port_id].owner_node
				if other_owner and is_instance_valid(other_owner) and other_owner.has_method("can_receive"):
					return other_owner

	# Method C: Check ground_hoses from any port proxy on the coupler
	for child in coupler.get_children():
		if child.get_class() == "Node2D" or child.has_method("get_port_index"):
			for hose in ground_hoses:
				if not is_instance_valid(hose):
					continue
				if hose.source_owner == child or hose.target_owner == child:
					var other_end = hose.target_owner if hose.source_owner == child else hose.source_owner
					if other_end and other_end.has_method("can_receive"):
						return other_end

	# Method D: Proximity search — find any YeastKeg near this keg coupler
	# This catches kegs that are positioned near the coupler but didn't snap
	if coupler.part_key == "keg_coupler":
		var snap_dist: float = 80.0
		var yeast_kegs = get_tree().get_nodes_in_group("yeast_kegs")
		# Also do a recursive scene-tree search by class in case group is empty
		if yeast_kegs.is_empty():
			var all_nodes = get_tree().current_scene.find_children("*", "YeastKeg", true, false)
			for node in all_nodes:
				if node is YeastKeg:
					yeast_kegs.append(node)
			print("[FermentorInteraction] Method D: group empty, recursive search found %d YeastKegs" % yeast_kegs.size())
		for yk in yeast_kegs:
			if not is_instance_valid(yk):
				continue
			var dist = coupler.global_position.distance_to(yk.global_position)
			if dist < snap_dist:
				print("[FermentorInteraction] Method D: found YeastKeg %s near coupler %s (dist=%.0f)" % [
					yk.name, coupler.name, dist])
				# Also auto-snap for future reference
				if coupler is KegCoupler and (coupler as KegCoupler).attached_keg == null:
					(coupler as KegCoupler).attach_to_keg(yk)
				return yk
		# Also search for BeerKeg nearby (they can receive yeast... no, they can't)
		# But we should handle the case where a YeastKeg scene node isn't in a group
		for node in get_tree().get_nodes_in_group("beer_kegs"):
			pass  # beer kegs can't receive yeast, skip

		print("[FermentorInteraction] Method D: no YeastKeg within %.0f px of coupler %s at %s" % [
			snap_dist, coupler.name, coupler.global_position])

	return null

## Get an existing TankValve on this FMT (don't create one).
func _get_existing_valve(valve_id: String) -> TankValve:
	for child in _tank.get_children():
		if child is TankValve and child.valve_id == valve_id:
			return child
	return null

## Analyze the parts pathway from the bottom cone to detect drain, sight glass, etc.
## Returns { "has_drain": bool, "has_sight_glass": bool, "all_parts": Array,
##           "valve_parts": Array, "keg_coupler": ConnectablePart or null,
##           "drain_part": ConnectablePart or null }
func _analyze_harvest_pathway() -> Dictionary:
	var result: Dictionary = {
		"has_drain": false,
		"has_sight_glass": false,
		"all_parts": [],
		"valve_parts": [],
		"keg_coupler": null,
		"drain_part": null,
	}

	var all_parts = _find_all_parts_on_fmt()
	if all_parts.is_empty():
		return result

	result["all_parts"] = all_parts

	for part in all_parts:
		if not is_instance_valid(part):
			continue
		if not (part is ConnectablePart):
			continue

		var pdef = PartsDatabase.get_part_by_key(part.part_key)
		if pdef == null:
			continue

		# Check for valve/drain (toggleable)
		if pdef.can_open_close or pdef.is_drain:
			result["valve_parts"].append(part)

		# Check for specific part types
		if pdef.is_drain:
			result["has_drain"] = true
			result["drain_part"] = part
		elif pdef.part_type == PartsDatabase.PartType.SIGHT_GLASS:
			result["has_sight_glass"] = true
		elif part.part_key == "keg_coupler":
			result["keg_coupler"] = part

	print("[FermentorInteraction] Pathway analysis: drain=%s, sight_glass=%s, %d parts, %d valves" % [
		result["has_drain"], result["has_sight_glass"],
		result["all_parts"].size(), result["valve_parts"].size()])
	return result

## Launch the waste-out minigame, then finalize harvest on completion.
func _start_harvest_with_waste_out(method: int, target) -> void:
	var yeast_name_str: String = _tank.batch_data.get("yeast_name",
		_tank.batch_data.get("yeast", "Unknown"))
	var next_gen: int = _tank.yeast_generation + 1

	# Analyze the pathway to determine minigame mode
	var pathway_info: Dictionary = _analyze_harvest_pathway()
	var has_drain: bool = pathway_info["has_drain"]
	var use_pathway_mode: bool = has_drain and pathway_info["keg_coupler"] != null

	# In simple mode (no drain), auto-open valves so yeast flows
	# In pathway mode, player controls valves themselves
	if not use_pathway_mode:
		_auto_open_pathway_valves()

	var _WasteOutScript = load("res://scripts/brewing/waste_out_minigame.gd")
	var minigame = _WasteOutScript.new()
	minigame.generation = next_gen
	minigame._drain_progress = PanelYeast.progress(_tank)     # a program may have dumped some
	minigame.tank_volume_bbl = _tank.current_bbl
	minigame.yeast_name = yeast_name_str
	minigame.is_cone_to_cone = (method == YeastBatch.HarvestMethod.CONE_TO_CONE)

	# Configure pathway mode
	if use_pathway_mode:
		minigame.pathway_mode = true
		minigame.has_sight_glass = pathway_info["has_sight_glass"]
		minigame.pathway_parts = pathway_info["all_parts"]
		minigame.pathway_valve_parts = pathway_info["valve_parts"]
		minigame.vessel_valve_node = _valve
		minigame.keg_coupler_part = pathway_info["keg_coupler"]
		minigame.drain_part = pathway_info["drain_part"]
		# Keg capacity from the attached yeast keg
		if target and target.has_method("get_capacity_gallons"):
			minigame.keg_capacity_pints = target.get_capacity_gallons() * 8.0
		elif target and "capacity_gallons" in target:
			minigame.keg_capacity_pints = target.capacity_gallons * 8.0
		print("[FermentorInteraction] Launching PATHWAY waste-out (drain + keg coupler)")
	else:
		minigame.pathway_mode = false
		print("[FermentorInteraction] Launching SIMPLE waste-out (keg coupler only)")

	get_tree().current_scene.add_child(minigame)
	minigame.open()

	# When the minigame completes, create the yeast batch with results
	minigame.harvest_complete.connect(func(result: Dictionary):
		_finalize_harvest(method, target, result)
	)
	minigame.harvest_cancelled.connect(func():
		print("[FermentorInteraction] Harvest cancelled on FMT #%d" % _tank.tank_id)
	)

## Finalize the harvest after the waste-out minigame.
## Applies the minigame results to the yeast batch quality.
func _finalize_harvest(method: int, target, minigame_result: Dictionary) -> void:
	_show_harvest(method, store_harvest(method, target, minigame_result), minigame_result)

## The yeast is out of the tank and into `target`. Also how a control panel's harvest ends.
func store_harvest(method: int, target, minigame_result: Dictionary) -> YeastBatch:
	var batch: YeastBatch = YeastBatch.harvest_from_tank(_tank, method)

	# Apply the waste-out minigame + harvest timing + the player's Yeast
	# Handling (perfect harvest = 2 tanks; see YeastBatch.PERFECT_HARVEST_TANKS).
	var harvest_readiness: Dictionary = _tank.get_harvest_readiness()
	var floc_mult: float = harvest_readiness.get("cell_mult", 1.0)
	var handling: float = 0.0
	var ls = get_node_or_null("/root/LearningSystem")
	if ls and ls.has_method("skill"):
		handling = ls.skill("yeast_handling")
	YeastBatch.apply_harvest_result(batch, minigame_result, floc_mult, handling)

	# Mark tank as harvested
	_tank.yeast_already_harvested = true

	# Store the yeast
	if method == YeastBatch.HarvestMethod.VESSEL:
		# Store in the YeastKeg (use has_method instead of type cast)
		var keg = target
		if keg and keg.has_method("store_yeast"):
			keg.store_yeast(batch)
		# Also register with YeastInventory
		var yi = _tank.get_node_or_null("/root/YeastInventory")
		if yi:
			yi.add_batch(batch)
	else:
		# Cone-to-cone: register in inventory for tracking, pitch later
		var yi = _tank.get_node_or_null("/root/YeastInventory")
		if yi:
			yi.add_batch(batch)

	return batch

func _show_harvest(method: int, batch: YeastBatch, minigame_result: Dictionary) -> void:
	var method_name: String = "Vessel (Keg)" if method == YeastBatch.HarvestMethod.VESSEL else "Cone to Cone"
	var grade: String = minigame_result.get("grade", "Unknown")
	var viab_text: String = "%.0f%%" % (batch.viability * 100.0)
	var cell_text: String = "\nSlurry: %.0f pints" % batch.slurry_pints
	if batch.cell_count_known:
		cell_text += "\nCell Count: %.0f billion" % batch.cell_count_billions
	elif method == YeastBatch.HarvestMethod.VESSEL:
		cell_text += "\nCell Count: Unknown — count a sample at the QA lab microscope"
	else:
		cell_text += "\nCell Count: Unknown (cone to cone)"

	var health_text: String = YeastBatch.generation_health_label(batch.generation)
	var shelf_text: String = ""
	if method == YeastBatch.HarvestMethod.VESSEL:
		shelf_text = "\nFresh for: 48 hours"
	else:
		shelf_text = "\nMust pitch: Today"

	# Off-flavor harvest warning
	var off_flavor_warning: String = ""
	var dia_tier: String = FermentorTank.off_flavor_tier(_tank.diacetyl_level)
	var acet_tier: String = FermentorTank.off_flavor_tier(_tank.acetaldehyde_level)
	if _tank.diacetyl_level >= FermentorTank.OFF_FLAVOR_CLEAN or _tank.acetaldehyde_level >= FermentorTank.OFF_FLAVOR_CLEAN:
		off_flavor_warning = "\n\n⚠ Off-Flavors Still Present"
		if _tank.diacetyl_level >= FermentorTank.OFF_FLAVOR_CLEAN:
			off_flavor_warning += "\n  Diacetyl: %s (%.0f%%)" % [dia_tier, _tank.diacetyl_level * 100.0]
		if _tank.acetaldehyde_level >= FermentorTank.OFF_FLAVOR_CLEAN:
			off_flavor_warning += "\n  Acetaldehyde: %s (%.0f%%)" % [acet_tier, _tank.acetaldehyde_level * 100.0]
		off_flavor_warning += "\n\nThis yeast will take longer to clean"
		off_flavor_warning += "\nup off-flavors in the next batch."
		off_flavor_warning += "\nConsider giving the beer more time"
		off_flavor_warning += "\nbefore harvesting."

	_show_simple_popup("Yeast Harvested! (%s)" % grade,
		"%s — Gen %d\nMethod: %s\nWaste-Out: %s\nViability: %s%s\nHealth: %s%s%s" % [
			batch.yeast_name, batch.generation, method_name, grade,
			viab_text, cell_text, health_text, shelf_text, off_flavor_warning])

	print("[FermentorInteraction] Harvested yeast from FMT #%d: %s Gen %d (%.0f%% viable, %s waste-out)" % [
		_tank.tank_id, batch.yeast_name, batch.generation, batch.viability * 100.0, grade])

## Waste out yeast — dump it without saving. Marks tank as harvested so
## post-harvest dry hopping unlocks. Player can dump to drain (if pathway
## has a drain hose) or to the floor (messy but functional).
func _waste_out_yeast(has_drain: bool) -> void:
	var dest: String = "drain" if has_drain else "floor"
	var yeast_name: String = _tank.batch_data.get("yeast_name",
		_tank.batch_data.get("yeast", "Unknown"))
	var gen: int = _tank.yeast_generation + 1

	# Confirm popup
	var layer := CanvasLayer.new()
	layer.name = "WasteOutConfirm"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 240)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -260; panel.offset_right = 260
	panel.offset_top = -110; panel.offset_bottom = 110
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Waste Out Yeast"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if has_drain:
		info.text = "Dump %s (Gen %d) to the drain.\n\nThe yeast will NOT be saved — it's going down the drain. The cone will be cleared for post-harvest dry hopping." % [yeast_name, gen]
	else:
		info.text = "Dump %s (Gen %d) to the floor.\n\nNo drain hose connected — the yeast will go on the floor. Messy, but it clears the cone for post-harvest dry hopping.\n\nTip: connect a drain hose next time for a cleaner waste-out." % [yeast_name, gen]
	info.add_theme_font_size_override("font_size", 13)
	info.add_theme_color_override("font_color", Color(0.85, 0.8, 0.7))
	vbox.add_child(info)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var confirm_btn := Button.new()
	confirm_btn.text = "Waste Out to %s" % dest.capitalize()
	confirm_btn.custom_minimum_size = Vector2(160, 36)
	confirm_btn.pressed.connect(func():
		_tank.yeast_already_harvested = true
		print("[FermentorInteraction] Yeast wasted out to %s from FMT #%d — %s Gen %d dumped" % [
			dest, _tank.tank_id, yeast_name, gen])
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
		_show_simple_popup("Yeast Wasted Out",
			"%s (Gen %d) dumped to the %s.\n\nCone is clear — you can now do post-harvest dry hopping." % [
				yeast_name, gen, dest])
	)
	btn_row.add_child(confirm_btn)

	# (user 11-30) Spent yeast is good fertilizer — bucket it for the farm instead.
	var bucket_btn := Button.new()
	bucket_btn.text = "Bucket it for the farm"
	bucket_btn.tooltip_text = "Spent yeast makes free fertilizer: +15% yield worked into a farm cell before planting."
	bucket_btn.custom_minimum_size = Vector2(170, 36)
	bucket_btn.pressed.connect(func():
		_tank.yeast_already_harvested = true
		var ci = _tank.get_node_or_null("/root/CraftingInventory")
		if ci:
			ci.add(FarmPlot.SPENT_YEAST_ITEM, 1)
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
		_show_simple_popup("Spent Yeast Bucketed",
			"%s (Gen %d) bucketed for the farm (%d bucket%s now).

Work it into a tilled farm cell before planting — free fertilizer, +15%% yield.
Cone is clear for post-harvest dry hopping." % [
				yeast_name, gen, int(ci.get_count(FarmPlot.SPENT_YEAST_ITEM)) if ci else 1, "" if ci and int(ci.get_count(FarmPlot.SPENT_YEAST_ITEM)) == 1 else "s"])
	)
	btn_row.add_child(bucket_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 36)
	cancel_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
	)
	btn_row.add_child(cancel_btn)

	_tank.get_tree().current_scene.add_child(layer)


## Show popup when no harvest target is found — offers waste out as alternative.
func _show_no_harvest_target_popup(has_drain: bool) -> void:
	var layer := CanvasLayer.new()
	layer.name = "NoHarvestPopup"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 300)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -220; panel.offset_right = 220
	panel.offset_top = -150; panel.offset_bottom = 150
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "No Yeast Keg Connected"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "To harvest yeast for repitching, build a parts pathway " + \
		"from the Bottom Cone with a Keg Coupler and snap a Yeast Keg onto it.\n\n" + \
		"Or connect a hose directly to a Yeast Keg or another Fermentor (cone to cone).\n\n" + \
		"If you don't need the yeast, you can waste it out instead."
	info.add_theme_font_size_override("font_size", 13)
	info.add_theme_color_override("font_color", Color(0.85, 0.8, 0.7))
	vbox.add_child(info)

	var btn_row := VBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row)

	var waste_btn := Button.new()
	var waste_dest: String = "Drain" if has_drain else "Floor"
	waste_btn.text = "Waste Out Yeast (to %s)" % waste_dest
	waste_btn.custom_minimum_size = Vector2(0, 36)
	waste_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
		_waste_out_yeast(has_drain)
	)
	btn_row.add_child(waste_btn)

	var close_btn := Button.new()
	close_btn.text = "Cancel"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
	)
	btn_row.add_child(close_btn)

	_tank.get_tree().current_scene.add_child(layer)


## Show a simple information popup with a title and message.
func _show_simple_popup(title_text: String, message_text: String) -> void:
	var layer := CanvasLayer.new()
	layer.name = "YeastInfoPopup"
	layer.layer = 93
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 260)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -190
	panel.offset_top = -130
	panel.offset_right = 190
	panel.offset_bottom = 130
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = title_text
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var msg := Label.new()
	msg.text = message_text
	msg.add_theme_font_size_override("font_size", 13)
	msg.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(msg)

	var close_btn := Button.new()
	close_btn.text = "OK"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()
		layer.queue_free()
	)
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

## E-key shortcut: if the player is near connected parts that have valves,
## open the valve manager directly instead of the full tank menu.
## Returns true if the shortcut was triggered, false if not.
func _try_open_valve_manager_shortcut() -> bool:
	if _any_menu_open():
		return false
	if _find_active_hose_drag() != null:
		return false

	# Find the player
	var player = get_tree().current_scene.find_child("Player", true, false)
	if player == null or not (player is Node2D):
		return false

	var player_pos: Vector2 = (player as Node2D).global_position

	# If the player is within ~1.5 player widths of the tank center,
	# always open the regular tank menu instead of the valve shortcut.
	var dist_to_tank: float = player_pos.distance_to(_tank.global_position)
	if dist_to_tank < 70.0:
		return false

	var connected_parts = _find_all_parts_on_fmt()
	if connected_parts.is_empty():
		return false

	# Check if the player is within range of any connected part
	var near_part: bool = false
	for p in connected_parts:
		if is_instance_valid(p) and (p is Node2D):
			var dist = player_pos.distance_to((p as Node2D).global_position)
			if dist < 100.0:
				near_part = true
				break

	if not near_part:
		return false

	# Gather valve parts (same logic as the menu builder)
	var valve_parts: Array = []
	for p in connected_parts:
		if is_instance_valid(p) and p is ConnectablePart:
			var pdef = PartsDatabase.get_part_by_key(p.part_key)
			if pdef and (pdef.can_open_close or pdef.is_drain):
				valve_parts.append(p)

	if valve_parts.is_empty():
		return false

	print("[FermentorInteraction] E-key shortcut: opening valve manager on FMT #%d" % _tank.tank_id)
	_open_valve_manager(connected_parts, valve_parts)
	return true

## Valve Manager — visual pipeline diagram showing all parts on the pathway.
## Butterfly valves and drains are clickable to toggle open/closed.
## Uses VisualValveManager (scripts/ui/visual_valve_manager.gd) for the drawing.
func _open_valve_manager(all_parts: Array, valve_parts: Array, ko: Node = null) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.name = "ValveManagerPopup"
	layer.layer = 93
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	# Big: this is where the KO path gets set (user 12-08) — most of the screen.
	# As THE knockout screen it takes the whole screen under the brew-day bar.
	var panel := PanelContainer.new()
	panel.anchor_left = 0.02 if ko else 0.08
	panel.anchor_top = 0.11 if ko else 0.16     # below the brew-day bar + any banner
	panel.anchor_right = 0.98 if ko else 0.92
	panel.anchor_bottom = 0.995 if ko else 0.96
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6 if ko == null else 4)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = ("Knockout → FMT #%d" if ko else "Valve Control — FMT #%d") % _tank.tank_id
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Click a valve to toggle it open or closed."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

	var vis := VisualValveManager.new()
	vis.display_scale = 1.45
	# A kettle / whirlpool hose feeds these parts → draw it the way the beer
	# goes: kettle (left) → hose → parts → this tank (right).
	var feed: Dictionary = VisualValveManager.find_kettle_feed(all_parts, get_tree())
	if not feed.is_empty():
		var dest: Array = _tank_link_part_port(all_parts)
		vis.display_scale = 0.86 if ko else 0.98    # room for the KO bar + pump / HX controls
		vis.set_ko_source(feed["vessel"], feed["valve"], feed["part"], int(feed["port"]),
			"FMT #%d" % _tank.tank_id, _valve, dest[0], int(dest[1]))
	vis.setup(all_parts, valve_parts, "FMT", _valve)

	# KO: the big status bar (temp, what's in the line, phase, Start / Cancel)
	if ko != null:
		vbox.add_child(KnockoutMinigame.KoStatus.new(ko, vis, _tank))
	else:
		vbox.add_child(HSeparator.new())

	# Visual pipeline diagram — scrollable both directions for branches
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vbox.add_child(scroll)
	scroll.add_child(vis)
	# KO: pump, cold water and glycol on the SAME page as the valves
	if not feed.is_empty():
		vbox.add_child(HSeparator.new())
		vbox.add_child(KnockoutMinigame.HxControls.new(vis, ko == null))
		hint.text = "Beer comes from the %s on the left. Open the butterfly valves, then set the pump, cold water and glycol below." % \
			("whirlpool" if str(feed["vessel"].vessel_key) == "whirlpool" else "boil kettle")
		if ko != null:
			hint.text += "   Controller: D-pad Left/Right picks a valve or dial, A or Up/Down opens / shuts it, Up/Down turns a dial, Start starts."

	vbox.add_child(HSeparator.new())

	# Open All / Close All / Done buttons
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	var open_all_btn := Button.new()
	open_all_btn.text = "Open All"
	open_all_btn.custom_minimum_size = Vector2(0, 32)
	open_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open_all_btn.pressed.connect(func():
		vis.open_all()
		print("[ValveManager] Opened all valves on FMT #%d" % _tank.tank_id)
	)
	btn_row.add_child(open_all_btn)

	var close_all_btn := Button.new()
	close_all_btn.text = "Close All"
	close_all_btn.custom_minimum_size = Vector2(0, 32)
	close_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_all_btn.pressed.connect(func():
		vis.close_all()
		print("[ValveManager] Closed all valves on FMT #%d" % _tank.tank_id)
	)
	btn_row.add_child(close_all_btn)

	var close_popup := func():
		if not is_instance_valid(layer) or layer.is_queued_for_deletion():
			return
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()
		layer.queue_free()

	var done_btn := Button.new()
	done_btn.text = "Floor view" if ko else "Done"
	done_btn.custom_minimum_size = Vector2(0, 32)
	done_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done_btn.pressed.connect(func():
		close_popup.call()
		if ko != null and is_instance_valid(ko):
			ko.valve_view_closed()
	)
	btn_row.add_child(done_btn)

	if ko != null:
		# the knockout finished or was cancelled → this screen goes with it
		ko.tree_exiting.connect(func(): close_popup.call(), CONNECT_ONE_SHOT)
		# Controller: the D-pad picker + A work the valves here, so no button
		# holds focus (A used to press "Open All"). Mouse still clicks them.
		for b in layer.find_children("*", "Button", true, false):
			(b as Button).focus_mode = Control.FOCUS_NONE

	get_tree().current_scene.add_child(layer)
	return layer

## The knockout opens THIS tank's Valve Control as its screen (no floor view).
func open_ko_valve_view(ko: Node) -> CanvasLayer:
	var all_parts: Array = _find_all_parts_on_fmt()
	if all_parts.is_empty():
		return null
	var valve_parts: Array = []
	for p in all_parts:
		if is_instance_valid(p) and p is ConnectablePart:
			var pdef = PartsDatabase.get_part_by_key(p.part_key)
			if pdef and (pdef.can_open_close or pdef.is_drain):
				valve_parts.append(p)
	return _open_valve_manager(all_parts, valve_parts, ko)

## [part, port] of the part plugged straight into this tank (HoseSystem link),
## or [null, -1].
func _tank_link_part_port(parts: Array) -> Array:
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return [null, -1]
	var hs = hs_nodes[0]
	for port_info in hs.get_ports_for_owner(_tank):
		if not port_info.is_occupied or not hs.ports.has(port_info.connected_to):
			continue
		var other = hs.ports[port_info.connected_to]
		if other.owner_node is ConnectablePart and other.owner_node in parts:
			return [other.owner_node, int(str(other.valve_id).trim_prefix("port_"))]
	return [null, -1]

func _open_parts_menu() -> void:
	# Open the same head-on tank diagram used for hose attachment,
	# but clicking a valve launches the parts builder from that valve.
	_open_valve_picker_for_parts()

## Show the head-on fermentor diagram (same visual as "Attach Hose" picker).
## Player clicks a valve on the drawing to choose where parts connect.
func _open_valve_picker_for_parts() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ValveChoicePopup"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	# Dim background — click to close
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_valve_choice(layer)
	)
	layer.add_child(bg)

	# Main panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(500, 480)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -250
	panel.offset_top = -240
	panel.offset_right = 250
	panel.offset_bottom = 240
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Build Parts — %s" % _tank.get_display_name()
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Click a valve to build parts from that connection point"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# List of valve buttons the player can click to build parts on
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(460, 280)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.add_theme_constant_override("separation", 6)
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_vbox)

	var valve_ids := ["bottom_cone", "racking_arm", "blow_off", "cip_sprayball"]
	for vid in valve_ids:
		var btn := Button.new()
		btn.text = _valve_display_name(vid)
		btn.custom_minimum_size = Vector2(0, 44)
		btn.tooltip_text = "Build parts on the %s valve" % _valve_display_name(vid)
		var captured_vid = vid
		var captured_layer = layer
		btn.pressed.connect(func():
			_close_valve_choice(captured_layer)
			_launch_parts_builder(captured_vid)
		)
		list_vbox.add_child(btn)

	# Cancel button
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 36)
	cancel_btn.pressed.connect(func(): _close_valve_choice(layer))
	vbox.add_child(cancel_btn)

	get_tree().current_scene.add_child(layer)

func _close_valve_choice(layer: CanvasLayer) -> void:
	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

func _launch_parts_builder(valve_id: String) -> void:
	# Check if parts already exist on this valve — if so, open edit popup instead
	var existing_parts = _find_parts_on_valve(valve_id)
	if existing_parts.size() > 0:
		_open_parts_edit_popup(valve_id, existing_parts)
		return

	var builder = PartsBuilder3D.new()
	builder.name = "PartsBuilder3D"
	builder.source_vessel = _tank
	builder.source_vessel_label = "%s (%s)" % [_tank.get_display_name(), _valve_display_name(valve_id)]
	builder.source_valve_id = valve_id
	get_tree().current_scene.add_child(builder)
	print("[FermentorInteraction] Opened 3D Parts Builder from FMT #%d (%s)" % [_tank.tank_id, valve_id])

## Find all ConnectableParts connected to a specific valve on this FMT.
func _find_parts_on_valve(valve_id: String) -> Array:
	var result: Array = []
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return result
	var hs = hs_nodes[0]

	# Find the tank port matching this valve_id
	var starting_parts: Array = []
	var tank_ports = hs.get_ports_for_owner(_tank)
	for port_info in tank_ports:
		if port_info.valve_id != valve_id:
			continue
		if not port_info.is_occupied:
			continue
		var other_port_id = port_info.connected_to
		if hs.ports.has(other_port_id):
			var other_owner = hs.ports[other_port_id].owner_node
			if other_owner is ConnectablePart and other_owner not in starting_parts:
				starting_parts.append(other_owner)

	if starting_parts.is_empty():
		return result

	# BFS through connected parts chain
	var visited: Dictionary = {}
	var queue: Array = []
	for sp in starting_parts:
		queue.append(sp)
		visited[sp.get_instance_id()] = true
	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()
		result.append(current)
		for port_data in current.ports:
			var connected = port_data.get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				continue
			if not (connected is ConnectablePart):
				continue
			if visited.has(connected.get_instance_id()):
				continue
			visited[connected.get_instance_id()] = true
			queue.append(connected)
	return result

## Show an edit popup for existing parts on a valve.
func _open_parts_edit_popup(valve_id: String, parts: Array) -> void:
	var layer := CanvasLayer.new()
	layer.name = "PartsEditPopup"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	# Dim background — click to close
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_parts_edit(layer)
	)
	layer.add_child(bg)

	# Main panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 300)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -210
	panel.offset_top = -150
	panel.offset_right = 210
	panel.offset_bottom = 150
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Parts on %s — FMT #%d" % [_valve_display_name(valve_id), _tank.tank_id]
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Separator
	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Scrollable list of parts
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 140)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var parts_list := VBoxContainer.new()
	parts_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parts_list.add_theme_constant_override("separation", 4)
	scroll.add_child(parts_list)

	for i in range(parts.size()):
		var part: ConnectablePart = parts[i]
		if not is_instance_valid(part):
			continue
		var part_def = PartsDatabase.get_part_by_key(part.part_key)
		var part_name = part_def.display_name if part_def else part.part_key

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		parts_list.add_child(row)

		# Part number + name
		var lbl := Label.new()
		lbl.text = "%d. %s" % [i + 1, part_name]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 13)
		row.add_child(lbl)

		# Remove individual part button
		var remove_btn := Button.new()
		remove_btn.text = "Remove"
		remove_btn.custom_minimum_size = Vector2(70, 28)
		remove_btn.add_theme_font_size_override("font_size", 11)
		var captured_part = part
		remove_btn.pressed.connect(func():
			_remove_single_part(captured_part)
			_close_parts_edit(layer)
		)
		row.add_child(remove_btn)

	# Separator
	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# Action buttons
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	# Add More Parts
	var add_btn := Button.new()
	add_btn.text = "Add More Parts"
	add_btn.custom_minimum_size = Vector2(130, 36)
	var captured_parts = parts.duplicate()
	add_btn.pressed.connect(func():
		_close_parts_edit(layer)
		# Launch builder with existing parts loaded so player sees what's already built
		var builder = PartsBuilder3D.new()
		builder.name = "PartsBuilder3D"
		builder.source_vessel = _tank
		builder.source_vessel_label = "%s (%s)" % [_tank.get_display_name(), _valve_display_name(valve_id)]
		builder.source_valve_id = valve_id
		builder.existing_parts = captured_parts
		get_tree().current_scene.add_child(builder)
	)
	btn_row.add_child(add_btn)

	# Remove All Parts on this valve
	var remove_all_btn := Button.new()
	remove_all_btn.text = "Remove All (%d)" % parts.size()
	remove_all_btn.custom_minimum_size = Vector2(130, 36)
	remove_all_btn.pressed.connect(func():
		_close_parts_edit(layer)
		_remove_parts_on_valve(valve_id, parts)
	)
	btn_row.add_child(remove_all_btn)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(80, 36)
	close_btn.pressed.connect(func(): _close_parts_edit(layer))
	btn_row.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

func _close_parts_edit(layer: CanvasLayer) -> void:
	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

## Remove a single ConnectablePart and clean up its connections.
func _remove_single_part(part: ConnectablePart) -> void:
	if not is_instance_valid(part):
		return

	# Detach any ground hoses connected to this part
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == part or hose.target_owner == part:
			hose.disconnect_hose()

	# Unregister from HoseSystem
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		# Disconnect any tank ports connected to this part
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if port_info.is_occupied:
				var other_id = port_info.connected_to
				if hs.ports.has(other_id) and hs.ports[other_id].owner_node == part:
					hs.disconnect_port(port_info.port_id)
		# Unregister this part's own ports
		var part_ports = hs.get_ports_for_owner(part)
		for pp in part_ports:
			hs.unregister_port(pp.port_id)

	# Disconnect from neighboring parts via connected_to_part
	for port_data in part.ports:
		var neighbor = port_data.get("connected_to_part")
		if neighbor != null and is_instance_valid(neighbor) and neighbor is ConnectablePart:
			for np in neighbor.ports:
				if np.get("connected_to_part") == part:
					np["connected_to_part"] = null

	# Send part to dirty inventory (needs cleaning at Parts Sink); a welded one is scrap
	HardPipe.put_away(part, true)

	print("[FermentorInteraction] Removed part '%s' from FMT #%d → dirty inventory" % [part.part_key, _tank.tank_id])
	part.queue_free()

## Remove all parts connected to a specific valve on this FMT.
func _remove_parts_on_valve(valve_id: String, parts: Array) -> void:
	# Detach any ground hoses connected to these parts
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner in parts or hose.target_owner in parts:
			hose.disconnect_hose()

	# Unregister from HoseSystem
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if port_info.valve_id == valve_id and port_info.is_occupied:
				hs.disconnect_port(port_info.port_id)
		for part in parts:
			if not is_instance_valid(part):
				continue
			var part_ports = hs.get_ports_for_owner(part)
			for pp in part_ports:
				hs.unregister_port(pp.port_id)

	# Send all parts to dirty inventory (needs cleaning at Parts Sink)
	var count = 0
	for part in parts:
		if is_instance_valid(part):
			HardPipe.put_away(part, true)
			part.queue_free()
			count += 1
	print("[FermentorInteraction] Removed %d parts from %s on FMT #%d → dirty inventory" % [count, valve_id, _tank.tank_id])

func _valve_display_name(valve_id: String) -> String:
	match valve_id:
		"bottom_cone": return "Bottom Cone"
		"racking_arm": return "Racking Arm"
		"blow_off": return "Blow Off"
		"cip_sprayball": return "CIP Spray Ball"
	return valve_id

## What a weighed lot's line is called, and its grade and crop age, by source.
func _hop_line(l: Dictionary) -> Dictionary:
	var kind: String = str(l.get("kind", "purchased"))
	var star: int = int(l.get("star", 0))
	var hss = _tank.get_node_or_null("/root/HopSupplyState")
	var src := "Greenbine Hop Co."
	var q: float = MaltQuality.PURCHASED
	var age: int = hss.crop_age_for_star(3) if hss else 5
	if kind == "supplier":
		src = hss.supplier_name(hss.supplier_for_star(star)) if hss else "Bought"
		q = MaltQuality.quality_for_star(star)
		age = hss.crop_age_for_star(star) if hss else age
	elif kind == "home":
		var gm = _tank.get_node_or_null("/root/GameManager")
		src = gm.get_farm_name() if gm else "Farm"
		q = MaltQuality.quality_for_star(star)
		age = HopSupplyState.HOME_CROP_AGE_MONTHS
	if kind == "supplier" or kind == "home":
		src += " " + MaltQuality.stars(q)
	return { "src": src, "q": q, "age": age }

## A weighed lot goes into the tank, as far as it's in stock. Returns the ounces.
func put_in_hops(lot: Dictionary, is_biotrans: bool) -> float:
	var inv = _tank.get_node_or_null("/root/IngredientInventory")
	var total: float = 0.0
	var q_oz: float = 0.0
	var age_oz: float = 0.0
	var homegrown := false
	var hop_names: Array = []
	for l in lot.get("lines", []):
		var taken: float = inv.take_hop_source(str(l["var"]), str(l["kind"]), str(l["form"]),
			int(l["star"]), float(l["oz"])) if inv else 0.0
		if taken <= 0.0:
			continue
		var li := _hop_line(l)
		total += taken
		q_oz += taken * float(li["q"])
		age_oz += taken * float(li["age"])
		if str(l["kind"]) == "home":
			homegrown = true
		if not hop_names.has(l["hop"]):
			hop_names.append(l["hop"])
	if total > 0.0:
		_tank.note_dry_hop_grade(total, q_oz / total, int(round(age_oz / total)), homegrown)
		_tank.add_dry_hops(total, hop_names, is_biotrans)
	return total

## Shared dry hop popup builder. is_biotrans controls labeling and confirm behavior.
func _build_dry_hop_popup(is_biotrans: bool) -> void:
	var layer := CanvasLayer.new()
	layer.name = "DryHopPopup"
	layer.layer = 91
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var popup := PanelContainer.new()
	popup.custom_minimum_size = Vector2(440, 380)
	popup.anchor_left = 0.5; popup.anchor_right = 0.5
	popup.anchor_top = 0.5; popup.anchor_bottom = 0.5
	popup.offset_left = -220; popup.offset_right = 220
	popup.offset_top = -190; popup.offset_bottom = 190
	layer.add_child(popup)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	popup.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	var title := Label.new()
	if is_biotrans:
		title.text = "Biotrans Dry Hop — FMT #%d" % _tank.tank_id
	else:
		title.text = "Post-Harvest Dry Hop — FMT #%d" % _tank.tank_id
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	vbox.add_child(title)

	# Info banner
	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 12)
	if is_biotrans:
		info.text = "Biotransformation: yeast enzymes convert hop glycosides into more potent aromatics.\n" + \
			"2.5× flavor multiplier, 30%% fewer hops needed — but yeast viability will drop."
		info.add_theme_color_override("font_color", Color(0.95, 0.75, 0.3))
	else:
		info.text = "Yeast is out of the tank — standard 2× dry hop flavor.\n" + \
			"No yeast penalty, but you'll need more hops for the same flavor impact."
		info.add_theme_color_override("font_color", Color(0.5, 0.85, 0.6))
	vbox.add_child(info)

	vbox.add_child(HSeparator.new())

	# Show current hop load
	var current_load := HopYield.calculate_hop_load_lb_per_bbl(_tank.total_hop_oz, _tank.current_bbl)
	var load_label := Label.new()
	load_label.text = "Current hop load: %.2f lb/bbl" % current_load
	load_label.add_theme_font_size_override("font_size", 13)
	vbox.add_child(load_label)

	# Viability warning for biotrans (updates dynamically)
	var viab_label: Label = null
	if is_biotrans:
		viab_label = Label.new()
		viab_label.text = "Yeast viability: %.0f%% → (adjust hops to see impact)" % (_tank.yeast_viability * 100.0)
		viab_label.add_theme_font_size_override("font_size", 12)
		viab_label.add_theme_color_override("font_color", Color(0.95, 0.5, 0.3))
		vbox.add_child(viab_label)

	# Yield estimate
	var yield_label := Label.new()
	yield_label.text = ""
	yield_label.add_theme_font_size_override("font_size", 12)
	yield_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	vbox.add_child(yield_label)

	# Weighed dry-hop lots for this beer (hop scale / computer, Dry Hop mode). The
	# hops leave inventory HERE, from the exact sources picked at the scale.
	var wb = _tank.get_node_or_null("/root/WeighedBatches")
	var inv = _tank.get_node_or_null("/root/IngredientInventory")
	var rname: String = str(_tank.recipe_name)
	var lots: Array = wb.dry_hop_lots_for(rname) if wb else []
	var selected := { "i": 0 }

	# The recipe's plan, for reference while choosing.
	var planned: Array = _tank.batch_data.get("dry_hops", [])
	if not planned.is_empty():
		var plan_parts: Array = []
		for entry in planned:
			plan_parts.append("%s %.1f lb" % [entry.get("hop", "?"),
				float(entry.get("lbs", float(entry.get("oz", 16.0)) / 16.0))])
		var plan_lbl := Label.new()
		plan_lbl.text = "Recipe plan: " + ", ".join(plan_parts) + \
			("   (biotrans needs ~30% fewer)" if is_biotrans else "")
		plan_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		plan_lbl.add_theme_font_size_override("font_size", 12)
		plan_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		vbox.add_child(plan_lbl)

	var lot_list := VBoxContainer.new()
	vbox.add_child(lot_list)
	var stock_lbl := Label.new()
	stock_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stock_lbl.add_theme_font_size_override("font_size", 12)
	vbox.add_child(stock_lbl)

	# Preview for the selected lot: load, yield, viability, and any stock shortfall.
	var _update_preview := func():
		if lots.is_empty():
			return
		var lot: Dictionary = lots[selected["i"]]
		var total_oz: float = 0.0
		var short: Array = []
		for l in lot.get("lines", []):
			var want: float = float(l["oz"])
			var have: float = inv.hop_source_oz(str(l["var"]), str(l["kind"]), str(l["form"]), int(l["star"])) if inv else 0.0
			total_oz += minf(want, have)
			if have < want - 0.01:
				short.append("%s from %s: %.1f of %.1f lb in stock" % [l["hop"],
					_hop_line(l)["src"], have / 16.0, want / 16.0])
		var new_total_hop_oz: float = _tank.total_hop_oz + total_oz
		var new_load: float = HopYield.calculate_hop_load_lb_per_bbl(new_total_hop_oz, _tank.current_bbl)
		var est_yield: float = HopYield.calculate_yield(new_load, false)
		yield_label.text = "After dry hop: %.2f lb/bbl → est. yield %.0f%%" % [new_load, est_yield * 100.0]
		if short.is_empty():
			stock_lbl.text = "All in stock — pulled from inventory when you add them."
			stock_lbl.add_theme_color_override("font_color", Color(0.5, 0.85, 0.6))
		else:
			stock_lbl.text = "⚠ Short — only what's in stock goes in:\n" + "\n".join(short)
			stock_lbl.add_theme_color_override("font_color", Color(1.0, 0.6, 0.45))
		if is_biotrans and viab_label:
			var dry_hop_lb_bbl: float = ((_tank.biotrans_dry_hop_oz + total_oz) / 16.0) / maxf(_tank.current_bbl, 0.1)
			var penalty: float = HopDatabase.biotrans_viability_penalty(dry_hop_lb_bbl, _tank.yeast_generation)
			var new_viab: float = clampf(_tank.yeast_viability - penalty, 0.0, 1.0)
			viab_label.text = "Yeast viability: %.0f%% → %.0f%% (-%.0f%%)" % [
				_tank.yeast_viability * 100.0, new_viab * 100.0, penalty * 100.0]
			if penalty >= 0.20:
				viab_label.add_theme_color_override("font_color", Color(0.95, 0.3, 0.25))
			else:
				viab_label.add_theme_color_override("font_color", Color(0.95, 0.7, 0.3))

	if lots.is_empty():
		var none := Label.new()
		none.text = "No dry hops weighed for %s yet.\nWeigh them at the hop scale (or the computer) in Dry Hop mode — pick each hop and its supplier there, then come back to add them." % rname
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.add_theme_color_override("font_color", Color(1.0, 0.7, 0.45))
		lot_list.add_child(none)
	else:
		var group := ButtonGroup.new()
		for i in lots.size():
			var lot: Dictionary = lots[i]
			var parts: Array = []
			for l in lot.get("lines", []):
				parts.append("%s %.1f lb (%s)" % [l["hop"], float(l["oz"]) / 16.0, _hop_line(l)["src"]])
			var b := Button.new()
			b.toggle_mode = true
			b.button_group = group
			b.button_pressed = i == 0
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.custom_minimum_size = Vector2(400, 40)
			b.text = "Weighed lot %d — %.1f lb, weighed %.0f%%\n%s" % [i + 1,
				float(lot.get("total_oz", 0.0)) / 16.0, float(lot.get("accuracy", 0.0)) * 100.0, ", ".join(parts)]
			b.pressed.connect(func():
				selected["i"] = i
				_update_preview.call()
			)
			lot_list.add_child(b)
		_update_preview.call()

	# Buttons row
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)
	var confirm_btn := Button.new()
	confirm_btn.text = "Add Biotrans Hops" if is_biotrans else "Add Dry Hops"
	confirm_btn.custom_minimum_size = Vector2(140, 36)
	confirm_btn.disabled = lots.is_empty()
	btn_row.add_child(confirm_btn)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 36)
	btn_row.add_child(cancel_btn)

	confirm_btn.pressed.connect(func():
		var lot: Dictionary = wb.take_dry_hop_lot(rname, selected["i"]) if wb else {}
		var total_added_oz := put_in_hops(lot, is_biotrans)
		if total_added_oz > 0.0:
			# Opening the FV + dumping hops makes a mess around it (sticky hop
			# matter + foam, infectable). More hops → bigger mess.
			var mm = _tank.get_node_or_null("/root/MessManager")
			if mm and mm.has_method("spawn"):
				var dh_sz: float = clampf(0.6 + total_added_oz / 40.0, 0.6, 2.0)
				mm.spawn((_tank as Node2D).global_position + Vector2(randf_range(-26, 26), 42),
					Mess.Kind.SOLID, 0.4, dh_sz, "dry-hop spillage", true)
			if total_added_oz < float(lot.get("total_oz", 0.0)) - 0.01:
				var gm = _tank.get_node_or_null("/root/GameManager")
				if gm and gm.has_method("show_toast"):
					gm.show_toast("Only %.1f of %.1f lb was in stock — the rest didn't go in." % [
						total_added_oz / 16.0, float(lot.get("total_oz", 0.0)) / 16.0], 3.0)
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
	)
	cancel_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
	)

	_tank.get_tree().current_scene.add_child(layer)


func _dry_hop_biotrans() -> void:
	var notebook = _tank.get_node_or_null("/root/BrewersNotebook")
	if notebook and not notebook.is_tutorial_dismissed("biotrans_dry_hop"):
		_show_first_time_tutorial("biotrans_dry_hop",
			"Biotransformation Dry Hopping",
			"You're about to dry hop during active fermentation!\n\n" +
			"The yeast is still working hard right now. Its enzymes will " +
			"convert hop compounds into bigger, juicier aromatics — you'll " +
			"get 2.5x the flavor impact and need about 30%% fewer hops.\n\n" +
			"But the hop oils will stress the yeast. The more hops you add, " +
			"the harder it'll be to reuse this yeast for future batches.\n\n" +
			"Light loads (~2 lb/bbl) barely hurt viability.\n" +
			"Heavy loads (~5+ lb/bbl) can cut viability nearly in half.\n\n" +
			"You'll see the exact viability impact in the next screen " +
			"as you adjust your hop amounts.",
			func(): _build_dry_hop_popup(true)
		)
	else:
		_build_dry_hop_popup(true)


## Honey addition popup (user 12-03): pick lb in 5s, see the OG / ABV / honey note it'll give.
func _open_honey_popup() -> void:
	var t = _tank
	HoneyAddPopup.open(self, "Add Honey — FMT #%d" % t.tank_id,
		"Wild honey: %.0f °Bx, ~%d%% fermentable. In the fermenter it keeps all its aroma (like a dry hop)." % [FruitDB.brix("honey"), int(FermentorTank.HONEY_FERMENTABLE * 100.0)],
		func(lbs: int) -> String:
			var p: Dictionary = t.honey_preview(float(lbs))
			return "OG %.1f → %.1f °P (+%.2f)   ·   ABV %.1f%% → %.1f%%
Honey note +%.2f" % [
				t.og_plato, float(p.og), float(p.d_plato), t.actual_abv, float(p.abv),
				float(FermentorTank.honey_notes(float(p.share), "fermenter").honey)],
		func(lbs: int) -> void:
			t.add_honey(float(lbs)))


## Fruit in the brewery's cold storage: [{key, lbs}].
func _fruit_on_hand() -> Array:
	var ci = _tank.get_node_or_null("/root/CraftingInventory")
	var out: Array = []
	if ci:
		for k in SourBeer.fruit_keys():
			var lbs: int = ci.get_count(str(FruitDB.def(k).item))
			if lbs > 0:
				out.append({"key": k, "lbs": lbs})
	return out

## Fruit picker, 5 lb at a time: shows the FG it leaves next to the gravity to aim for.
func _open_fruit_popup() -> void:
	var t = _tank
	var have: Array = _fruit_on_hand()
	var choices: Array = have.map(func(f): return {"max": ceili(f.lbs / 5.0), "start": mini(2, ceili(f.lbs / 5.0)),
		"label": "%s: %.0f °P (%d lb on hand)%s" % [FruitDB.def(f.key).label, FruitDB.brix(f.key), f.lbs,
			"\nVery sweet: aim for half" if SourBeer.aim_for(f.key) < FruitDB.brix(f.key) else ""]})
	var lbs_of := func(i: int, n: int) -> int: return mini(n * 5, int(have[i].lbs))
	BrewAddPopup.open(self, "Add Fruit — FMT #%d" % t.tank_id,
		("The yeast will eat this fruit's sugar. Add it after the yeast is cooled to keep it." if t.yeast_working()
			else ("Real fruit colors a seltzer and adds calories." if Seltzer.is_seltzer(t.batch_data)
				else "Hit the fruit's perfect final gravity and the beer tastes like the fruit itself."))
			+ "\nFull flavor: %.0f lb in this tank." % (SourBeer.FRUIT_FULL_RATE * t.current_bbl)
			+ ("\n%s" % FruitDB.def(have[0].key).label if have.size() == 1 else ""),
		choices,
		func(i: int, n: int) -> String: return "%d lb" % lbs_of.call(i, n),
		func(i: int, n: int) -> String:
			var lbs: float = float(lbs_of.call(i, n))
			var p: Dictionary = t.fruit_preview(have[i].key, lbs)
			var aim: float = SourBeer.fruit_aim(t.batch_data.merged(t.fruit_totals(have[i].key, lbs), true))
			return "Final gravity %.1f → %.1f °P   ·   ABV %.1f%% → %.1f%%\n%s" % [t.fg_plato, float(p.fg), t.actual_abv, float(p.abv),
				("Calories %d → %d per 12 oz" % [Seltzer.calories_of(t.batch_data, t.og_plato, t.fg_plato),
					Seltzer.calories_of(t.batch_data, float(p.og), float(p.fg), t.fruit_totals(have[i].key, lbs))] if Seltzer.is_seltzer(t.batch_data) else "")
					if aim < 0.0 else "Aim for %.1f °P. %s" % [aim, SourBeer.match_text(float(p.fg), aim)]],
		func(i: int, n: int) -> void:
			var lbs: int = lbs_of.call(i, n)
			var ci = t.get_node_or_null("/root/CraftingInventory")
			if ci and ci.remove(str(FruitDB.def(have[i].key).item), lbs):
				t.add_fruit(have[i].key, float(lbs)))


func _dry_hop_post_harvest() -> void:
	var notebook = _tank.get_node_or_null("/root/BrewersNotebook")
	if notebook and not notebook.is_tutorial_dismissed("post_harvest_dry_hop"):
		_show_first_time_tutorial("post_harvest_dry_hop",
			"Post-Harvest Dry Hopping",
			"The yeast has been harvested — it's safe to add dry hops now " +
			"without any viability penalty.\n\n" +
			"Without active yeast enzymes, you won't get the biotransformation " +
			"flavor boost. You'll need more hops to achieve the same flavor " +
			"intensity (standard 2x multiplier vs 2.5x for biotrans).\n\n" +
			"Keep an eye on your total hop load — every pound of hops " +
			"absorbs beer and reduces your yield at transfer.",
			func(): _build_dry_hop_popup(false)
		)
	else:
		_build_dry_hop_popup(false)


## Reusable first-time tutorial popup with "Don't show again" option.
## tutorial_key: unique key stored in BrewersNotebook for dismissal tracking.
## popup_title: title shown at the top of the popup.
## popup_body: explanation text.
## on_continue: Callable to invoke when the player clicks Continue.
func _show_first_time_tutorial(tutorial_key: String, popup_title: String, popup_body: String, on_continue: Callable) -> void:
	var layer := CanvasLayer.new()
	layer.name = "TutorialPopup"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _tank.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 340)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -240; panel.offset_right = 240
	panel.offset_top = -170; panel.offset_bottom = 170
	layer.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	var title := Label.new()
	title.text = popup_title
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	var body := Label.new()
	body.text = popup_body
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 13)
	body.add_theme_color_override("font_color", Color(0.88, 0.85, 0.78))
	vbox.add_child(body)

	# "Don't show again" checkbox
	var checkbox := CheckBox.new()
	checkbox.text = "Don't show this again"
	checkbox.add_theme_font_size_override("font_size", 12)
	vbox.add_child(checkbox)

	# Buttons
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var continue_btn := Button.new()
	continue_btn.text = "Got it — Continue"
	continue_btn.custom_minimum_size = Vector2(160, 36)
	continue_btn.pressed.connect(func():
		if checkbox.button_pressed:
			var nb = _tank.get_node_or_null("/root/BrewersNotebook")
			if nb:
				nb.dismiss_tutorial(tutorial_key)
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
		on_continue.call()
	)
	btn_row.add_child(continue_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 36)
	cancel_btn.pressed.connect(func():
		var ms2 = _tank.get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
	)
	btn_row.add_child(cancel_btn)

	_tank.get_tree().current_scene.add_child(layer)

## Open the fermentor-stage enzyme dosing panel (Filter-Eazy et al.). Writes dose
## flags onto the tank's batch_data, which the filter run reads later.
func _open_enzyme_panel() -> void:
	if _tank.batch_data == null or not (_tank.batch_data is Dictionary):
		return
	var panel := EnzymeStagePanel.new()
	panel.name = "EnzymeStagePanel"
	panel.open(EnzymeDatabase.STAGE_FERMENTOR, maxf(_tank.current_bbl, 0.1), _tank.batch_data)
	_tank.get_tree().current_scene.add_child(panel)


func _start_lager() -> void:
	print("[FermentorInteraction] Start lager on FMT #%d — not yet implemented" % _tank.tank_id)

func _filter_beer() -> void:
	print("[FermentorInteraction] Filter beer from FMT #%d — not yet implemented" % _tank.tank_id)

func _find_active_hose_drag() -> HoseDrag:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null

func _open_hose_valve_picker(hose_drag: HoseDrag) -> void:
	var picker = HoseValvePicker.new()
	picker.name = "HoseValvePicker"
	get_tree().current_scene.add_child(picker)
	picker.open_for_tank(_tank, hose_drag)

func _detach_hose_from_fmt() -> void:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		# Direct hose to/from this FMT
		if hose.source_owner == _tank or hose.target_owner == _tank:
			hose.disconnect_hose()
			print("[FermentorInteraction] Detached direct hose from FMT #%d" % _tank.tank_id)
			return
		# Hose connected via parts chain
		if hose.source_owner is ConnectablePart and _is_part_connected_to_fmt(hose.source_owner):
			hose.disconnect_hose()
			print("[FermentorInteraction] Detached hose (via parts) from FMT #%d" % _tank.tank_id)
			return
		if hose.target_owner is ConnectablePart and _is_part_connected_to_fmt(hose.target_owner):
			hose.disconnect_hose()
			print("[FermentorInteraction] Detached hose (via parts) from FMT #%d" % _tank.tank_id)
			return
	print("[FermentorInteraction] No hose found to detach from FMT #%d" % _tank.tank_id)

func _fmt_has_outgoing_hose() -> bool:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		# Direct hose to/from this FMT
		if hose.source_owner == _tank or hose.target_owner == _tank:
			return true
		# Hose connected to a part that's connected to this FMT (via parts chain)
		if hose.source_owner is ConnectablePart:
			if _is_part_connected_to_fmt(hose.source_owner):
				return true
		if hose.target_owner is ConnectablePart:
			if _is_part_connected_to_fmt(hose.target_owner):
				return true
	if _valve and _valve.port_connected:
		return true
	return false

## Check if a ConnectablePart is connected (directly or through a chain) to this FMT.
func _is_part_connected_to_fmt(part: ConnectablePart) -> bool:
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return false
	var hs = hs_nodes[0]

	# Check if HoseSystem has a connection between this FMT and the part's chain
	var tank_ports = hs.get_ports_for_owner(_tank)
	for port_info in tank_ports:
		if not port_info.is_occupied:
			continue
		var other_port_id = port_info.connected_to
		if hs.ports.has(other_port_id):
			var other_owner = hs.ports[other_port_id].owner_node
			if other_owner == part:
				return true
			# Walk the parts chain from the connected part
			if other_owner is ConnectablePart:
				var visited: Dictionary = {other_owner.get_instance_id(): true}
				var queue: Array = [other_owner]
				while not queue.is_empty():
					var current = queue.pop_front()
					if current == part:
						return true
					for port_data in current.ports:
						var connected = port_data.get("connected_to_part")
						if connected == null or not is_instance_valid(connected):
							continue
						if not (connected is ConnectablePart):
							continue
						if visited.has(connected.get_instance_id()):
							continue
						visited[connected.get_instance_id()] = true
						queue.append(connected)
	return false

## Find all ConnectableParts connected to this FMT (via HoseSystem, ground hoses,
## or by checking all connectable_parts that reference this tank).
## Ignores valve state — just finds the physical connections.
func _find_all_parts_on_fmt() -> Array:
	var result: Array = []

	var starting_parts: Array = []

	# Method A: HoseSystem ports
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if not port_info.is_occupied:
				continue
			var other_port_id = port_info.connected_to
			if hs.ports.has(other_port_id):
				var other_owner = hs.ports[other_port_id].owner_node
				if other_owner is ConnectablePart and other_owner not in starting_parts:
					starting_parts.append(other_owner)

	# Method B: Ground hoses
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank and hose.target_owner is ConnectablePart:
			if hose.target_owner not in starting_parts:
				starting_parts.append(hose.target_owner)
		elif hose.target_owner == _tank and hose.source_owner is ConnectablePart:
			if hose.source_owner not in starting_parts:
				starting_parts.append(hose.source_owner)

	# Method C: Scan all connectable_parts for any that have a port referencing
	# this tank (catches parts placed directly on the FV via parts builder)
	var all_scene_parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in all_scene_parts:
		if not is_instance_valid(part) or not (part is ConnectablePart):
			continue
		if part in starting_parts:
			continue
		# Check if any port on this part connects back to our tank
		for port_data in part.ports:
			var connected = port_data.get("connected_to_part")
			if connected == _tank:
				starting_parts.append(part)
				break
			# Also check owner_node reference
			var port_owner = port_data.get("owner_node")
			if port_owner == _tank:
				starting_parts.append(part)
				break
		# Also check if the part itself references the tank as parent/owner
		if not (part in starting_parts):
			if part.has_meta("attached_to") and part.get_meta("attached_to") == _tank:
				starting_parts.append(part)
			elif part.get_parent() == _tank:
				starting_parts.append(part)

	# Method D: Proximity-based — find connectable parts near any TankValve on this FMT.
	# This is the fallback when HoseSystem registrations are lost (e.g. after save/load)
	# or when parts don't have the "attached_to" meta yet.
	if starting_parts.is_empty():
		print("[FermentorInteraction] _find_all_parts_on_fmt: Methods A-C found nothing, trying proximity (Method D)")
		var valve_positions: Array = []
		# Gather positions of all TankValves on this tank
		for child in _tank.get_children():
			if child is TankValve:
				valve_positions.append((child as Node2D).global_position)
		# Also check the tank's bottom cone area (default offset)
		valve_positions.append(_tank.global_position + Vector2(0, 44))

		var proximity_dist: float = 60.0
		for part in all_scene_parts:
			if not is_instance_valid(part) or not (part is ConnectablePart):
				continue
			if part in starting_parts:
				continue
			var part_pos: Vector2 = (part as Node2D).global_position
			for vpos in valve_positions:
				if part_pos.distance_to(vpos) < proximity_dist:
					starting_parts.append(part)
					# Also set the meta so future lookups find it immediately
					part.set_meta("attached_to", _tank)
					print("[FermentorInteraction] Method D: found %s (key=%s) near valve at %s (dist=%.0f)" % [
						part.name, part.part_key, vpos, part_pos.distance_to(vpos)])
					break

	if starting_parts.is_empty():
		print("[FermentorInteraction] _find_all_parts_on_fmt: no starting parts found for FMT #%d" % _tank.tank_id)
		return result

	# Resolve the HoseSystem once so the BFS can follow hose-linked neighbours.
	var hs_for_bfs = null
	var _hsn = get_tree().get_nodes_in_group("hose_system")
	if not _hsn.is_empty():
		hs_for_bfs = _hsn[0]

	# BFS through connected parts — follow direct port mates, HoseSystem links,
	# AND ground hoses, so inline parts joined by ANY of those (e.g. a trailing
	# sight glass linked only through the hose system) are all gathered & removed.
	var visited: Dictionary = {}
	var queue: Array = []
	for sp in starting_parts:
		queue.append(sp)
		visited[sp.get_instance_id()] = true

	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()
		result.append(current)
		# (a) direct part-to-part port mates
		for port_data in current.ports:
			_bfs_enqueue_part(port_data.get("connected_to_part"), visited, queue)
		# (b) HoseSystem port links
		if hs_for_bfs:
			for pp in hs_for_bfs.get_ports_for_owner(current):
				if pp.is_occupied and hs_for_bfs.ports.has(pp.connected_to):
					_bfs_enqueue_part(hs_for_bfs.ports[pp.connected_to].owner_node, visited, queue)
		# (c) ground hoses between parts
		for hose in ground_hoses:
			if not is_instance_valid(hose):
				continue
			if hose.source_owner == current:
				_bfs_enqueue_part(hose.target_owner, visited, queue)
			elif hose.target_owner == current:
				_bfs_enqueue_part(hose.source_owner, visited, queue)

	return result

## Enqueue a ConnectablePart for the parts-gathering BFS if not already visited.
func _bfs_enqueue_part(node, visited: Dictionary, queue: Array) -> void:
	if node == null or not is_instance_valid(node) or not (node is ConnectablePart):
		return
	if visited.has(node.get_instance_id()):
		return
	visited[node.get_instance_id()] = true
	queue.append(node)

## Remove all parts connected to this FMT and clean up their hose/HoseSystem connections.
func _remove_all_parts_from_fmt(parts: Array) -> void:
	# First detach any ground hoses connected to these parts
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner in parts or hose.target_owner in parts:
			hose.disconnect_hose()

	# Unregister all part ports from HoseSystem
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		var hs = hs_nodes[0]
		# Disconnect the FMT valve ports that connect to parts
		var tank_ports = hs.get_ports_for_owner(_tank)
		for port_info in tank_ports:
			if port_info.is_occupied:
				var other_port_id = port_info.connected_to
				if hs.ports.has(other_port_id) and hs.ports[other_port_id].owner_node in parts:
					hs.disconnect_port(port_info.port_id)
		# Unregister ports owned by the parts
		for part in parts:
			if not is_instance_valid(part):
				continue
			var part_ports = hs.get_ports_for_owner(part)
			for pp in part_ports:
				hs.unregister_port(pp.port_id)

	# Send all parts to dirty inventory and remove from scene
	var count = 0
	for part in parts:
		if is_instance_valid(part):
			HardPipe.put_away(part, true)
			part.queue_free()
			count += 1

	print("[FermentorInteraction] Removed %d parts from FMT #%d → dirty inventory" % [count, _tank.tank_id])

func _start_hose_drag_from_fmt() -> void:
	var valve = _get_or_create_fmt_valve("racking_arm")
	if valve.port_connected:
		print("[FermentorInteraction] Racking arm already connected on FMT #%d" % _tank.tank_id)
		return

	# If a drag is already active, complete it to this valve
	var existing = HoseDrag.find_active(get_tree())
	if existing != null:
		existing.complete_drag(valve, _tank)
		print("[FermentorInteraction] Completed existing drag to FMT #%d" % _tank.tank_id)
		return

	var drag = HoseDrag.new()
	get_tree().current_scene.add_child(drag)
	drag.start_drag(valve, _tank)
	print("[FermentorInteraction] Started hose drag from FMT #%d" % _tank.tank_id)

func _get_or_create_fmt_valve(valve_id: String) -> TankValve:
	for child in _tank.get_children():
		if child is TankValve and child.valve_id == valve_id:
			return child
	var valve = TankValve.new()
	valve.name = "Valve_%s" % valve_id
	valve.valve_id = valve_id
	valve.valve_size = 14.0
	match valve_id:
		"racking_arm":
			valve.valve_offset = Vector2(28, 10)
		"bottom_cone":
			valve.valve_offset = Vector2(0, 55)
		_:
			valve.valve_offset = Vector2(0, 50)
	_tank.add_child(valve)
	return valve

func _get_hose_connected_bright_tank():
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank:
			var tv = hose.get("target_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.target_owner,
				tv.valve_id if tv != null else "")
			if endpoint and endpoint.has_method("tap"):
				return endpoint
		if hose.target_owner == _tank:
			var sv = hose.get("source_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.source_owner,
				sv.valve_id if sv != null else "")
			if endpoint and endpoint.has_method("tap"):
				return endpoint
	return null

## Find a filter connected to this FV via a ground hose.
## Checks the "filters" group (DE filter, centrifuge, cross flow all belong to it).
func _get_hose_connected_filter():
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank:
			var tv = hose.get("target_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.target_owner,
				tv.valve_id if tv != null else "")
			if endpoint and endpoint.is_in_group("filters"):
				return endpoint
		if hose.target_owner == _tank:
			var sv = hose.get("source_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.source_owner,
				sv.valve_id if sv != null else "")
			if endpoint and endpoint.is_in_group("filters"):
				return endpoint
	return null

## Transfer beer from this FV to a connected filter.
## Pulls batch data + turbidity, then starts the filter run.
func _transfer_to_filter(filter_equip) -> void:
	if filter_equip == null:
		print("[FermentorInteraction] No filter connected — cannot transfer")
		return
	if not filter_equip.has_method("start_filtering"):
		print("[FermentorInteraction] Connected equipment doesn't support filtering")
		return
	if _tank.state != FermentorTank.FermentorState.READY:
		print("[FermentorInteraction] Beer not ready for transfer — state %d" % _tank.state)
		return
	# Find the BBT connected to the filter's outlet
	var outlet_link: Dictionary = _find_filter_outlet_link(filter_equip)
	var target_bbt = outlet_link.get("bbt")
	if target_bbt == null:
		print("[FermentorInteraction] No BBT connected to filter outlet — connect outlet hose first")
		var gm0 = get_node_or_null("/root/GameManager")
		if gm0 and gm0.has_method("show_toast"):
			gm0.show_toast("Hose the filter's outlet to a bright tank first.", 3.5)
		return
	# Check the bright tank BEFORE handing the beer over (else the FV is stranded
	# in FILTERING when the filter refuses).
	if target_bbt.has_method("can_take_filter_run") and not target_bbt.can_take_filter_run(_tank.batch_data):
		var gm1 = get_node_or_null("/root/GameManager")
		if gm1 and gm1.has_method("show_toast"):
			gm1.show_toast("BT #%d already holds other beer — empty and clean it first." % target_bbt.tank_id, 3.5)
		return
	if filter_equip.has_method("pump_failed") and filter_equip.pump_failed():
		var gm2 = get_node_or_null("/root/GameManager")
		if gm2 and gm2.has_method("show_toast"):
			gm2.show_toast("The filter pump has failed — service it at the filter.", 3.5)
		return
	# Prepare batch data (FV stays in FILTERING state, drains gradually)
	var transfer = _tank.transfer_to_filter()
	if transfer.is_empty():
		print("[FermentorInteraction] Fermentor returned empty transfer data")
		return
	var batch_data_dict: Dictionary = transfer["batch_data"]
	var turbidity_factors = transfer["turbidity_factors"]
	# Start flow-through: FV → filter → BBT. Outlet hose length sets line hold,
	# same as starting the run from the filter's own menu.
	var outlet_hose_len: float = _hose_path_length(outlet_link.get("hose"))
	filter_equip.start_filtering(batch_data_dict, turbidity_factors, _tank, target_bbt, outlet_hose_len)
	print("[FermentorInteraction] Started filtering FMT #%d → %s → BBT #%d" % [
		_tank.tank_id, filter_equip.name, target_bbt.tank_id])

	# Auto-open the filter's interaction menu so the minigame starts
	for child in filter_equip.get_children():
		if child.has_method("_open_filter_menu"):
			child.call_deferred("_open_filter_menu")
			break

## Find the BBT connected to a filter's outlet valve via ground hoses.
## Returns { "bbt": Node, "hose": the filter-side hose } or {} if none.
func _find_filter_outlet_link(filter_equip) -> Dictionary:
	var outlet_valve = filter_equip.get_node_or_null("OutletValve")
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		# Check if this hose connects the filter to a BBT (resolves through swing panels)
		if (hose.source_owner == filter_equip or hose.source_valve == outlet_valve):
			var tv = hose.get("target_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.target_owner,
				tv.valve_id if tv != null else "")
			if endpoint and endpoint.has_method("tap"):
				return { "bbt": endpoint, "hose": hose }
		if (hose.target_owner == filter_equip or hose.target_valve == outlet_valve):
			var sv = hose.get("source_valve")
			var endpoint = SwingPanel.resolve_endpoint(hose.source_owner,
				sv.valve_id if sv != null else "")
			if endpoint and endpoint.has_method("tap"):
				return { "bbt": endpoint, "hose": hose }
	return {}

## Total length of a ground hose's path in pixels (0 if no path).
func _hose_path_length(hose) -> float:
	if hose == null or not is_instance_valid(hose) or hose.path_points.size() < 2:
		return 0.0
	var total: float = 0.0
	for i in range(1, hose.path_points.size()):
		total += hose.path_points[i - 1].distance_to(hose.path_points[i])
	return total

func _transfer_to_bright_tank(bbt) -> void:
	if bbt == null:
		print("[FermentorInteraction] No bright tank connected — cannot transfer")
		return
	if not bbt.has_method("receive_batch"):
		print("[FermentorInteraction] Target does not have receive_batch()")
		return
	print("[FermentorInteraction] Transferring beer from FMT #%d to BT #%d" % [_tank.tank_id, bbt.tank_id])
	_tank.transfer_to_bright_tank(bbt)

## Fill barrels by hand (BarrelFillMinigame); nothing leaves the tank until the player is done.
func _fill_barrels(cellar) -> void:
	var mg := BarrelFillMinigame.new()
	mg.name = "BarrelFillMinigame"
	get_tree().current_scene.add_child(mg)
	var art := "res://assets/fermentors/%s_idle.png" % _tank.art_key()
	mg.finished.connect(func(gals: Array, lost: float):
		var n := BeerBarrels.fill_from(cellar, _tank, gals, lost)
		if n > 0:
			GameManager.show_toast("%d barrel%s filled. Put them on a barrel rack in here, or in the cave (stand where you want one and press T)." % [n, "" if n == 1 else "s"], 6.0))
	mg.start({"recipe_name": _tank.recipe_name, "srm": _tank.beer_srm(), "tank_gal": _tank.rackable_gal(),
		"barrels": BeerBarrels.fill_count(cellar, _tank), "tank_art": load(art) if ResourceLoader.exists(art) else null})

## Check if a viewport click position lands on any ConnectablePart's click area.
## Used during hose drag to decide if the click should pass through to a part.
func _is_click_on_connectable_part(viewport_pos: Vector2) -> bool:
	var world_pos: Vector2 = _tank.get_canvas_transform().affine_inverse() * viewport_pos
	var parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in parts:
		if not is_instance_valid(part) or not (part is ConnectablePart):
			continue
		var click_area = part.get_node_or_null("PartClickArea")
		if click_area == null or not click_area is Area2D:
			continue
		# Check if the world position is inside the part's click collision shape
		for child in click_area.get_children():
			if child is CollisionShape2D and child.shape is RectangleShape2D:
				var rect_shape = child.shape as RectangleShape2D
				var local_pos = part.to_local(world_pos)
				var half = rect_shape.size / 2.0
				if abs(local_pos.x) <= half.x and abs(local_pos.y) <= half.y:
					return true
	return false

func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	for mn in ["FermentorMenu", "BrightTankMenu", "CipPopup", "BbtCipPopup",
			   "TankReadsPopup", "VesselMenu", "BrewhouseMenu", "LauterFlowPanel",
			   "ComputerMenu", "GlassStorageMenu", "RecipeCreation",
			   "GrainOutMinigame", "PackagingLineMenu", "DEFilterMenu",
			   "CentrifugeMenu", "CrossFlowMenu",
			   "HoseValvePicker", "BbtHoseValvePicker", "BadConnectionWarning",
			   "YeastHarvestPopup", "YeastInfoPopup", "YeastPitchPopup",
			   "YeastKegMenu", "BeerKegMenu", "WasteOutMinigame",
			   "PartsConnectionMenu", "PartsBuilder3D", "ValveChoicePopup",
			   "PartsEditPopup", "ValveManagerPopup", "HorizontalStackPicker"]:
		var node = scene.find_child(mn, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false

# ─── Inner Classes ──────────────────────────────────────────────────────────

## Fermentation graph — Plato (left axis) and ABV (right axis) with target lines.
class _FermentationGraph extends Control:
	var reads: Array = []
	var target_abv: float = 0.0
	var og_plato: float = 12.0
	var fg_plato: float = 2.5

	var _plato_color := Color(1.0, 0.85, 0.4)       # warm gold
	var _abv_color := Color(0.4, 0.75, 1.0)          # sky blue

	func _draw() -> void:
		var rect = get_rect()
		var w = rect.size.x
		var h = rect.size.y
		var left_margin = 48.0   # Plato labels
		var right_margin = 44.0  # ABV labels
		var top_margin = 20.0
		var bottom_margin = 40.0 # legend + day labels
		var plot_w = w - left_margin - right_margin
		var plot_h = h - top_margin - bottom_margin

		# Background
		draw_rect(Rect2(0, 0, w, h), Color(0.08, 0.07, 0.06))
		draw_rect(Rect2(left_margin, top_margin, plot_w, plot_h), Color(0.12, 0.11, 0.10))

		if reads.is_empty():
			draw_string(ThemeDB.fallback_font, Vector2(w / 2 - 60, h / 2),
				"No reads yet", HORIZONTAL_ALIGNMENT_CENTER, -1, 14, Color(0.5, 0.5, 0.5))
			return

		# ── Left Y-Axis: Plato ──
		var plato_max = og_plato + 1.0
		var plato_min = max(0.0, fg_plato - 1.0)
		var plato_range = max(plato_max - plato_min, 1.0)

		# ── Right Y-Axis: ABV (0 to max_abv + 1) ──
		var max_abv_in_reads = target_abv
		for rd in reads:
			var a: float = rd.get("abv", 0.0)
			if a > max_abv_in_reads:
				max_abv_in_reads = a
		var abv_max = max(max_abv_in_reads + 1.0, 2.0)
		var abv_min = 0.0
		var abv_range = abv_max - abv_min

		var x_count = max(reads.size(), 2)

		# ── Helpers ──
		var plato_to_y = func(p: float) -> float:
			return top_margin + plot_h * (1.0 - (p - plato_min) / plato_range)
		var abv_to_y = func(a: float) -> float:
			return top_margin + plot_h * (1.0 - (a - abv_min) / abv_range)
		var idx_to_x = func(i: int) -> float:
			return left_margin + (float(i) / max(x_count - 1, 1)) * plot_w

		# ── Plato grid lines (left axis) ──
		var grid_step = 2.0 if plato_range > 8.0 else 1.0
		var grid_val = ceil(plato_min / grid_step) * grid_step
		while grid_val < plato_max:
			var gy = plato_to_y.call(grid_val)
			draw_line(Vector2(left_margin, gy), Vector2(left_margin + plot_w, gy),
				Color(0.2, 0.19, 0.17), 1.0, true)
			draw_string(ThemeDB.fallback_font, Vector2(2, gy + 4),
				"%.0f°P" % grid_val, HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(0.55, 0.50, 0.40))
			grid_val += grid_step

		# ── ABV labels (right axis) ──
		var abv_step = 1.0 if abv_max <= 8.0 else 2.0
		var abv_val = 0.0
		while abv_val <= abv_max:
			var ay = abv_to_y.call(abv_val)
			draw_string(ThemeDB.fallback_font,
				Vector2(left_margin + plot_w + 4, ay + 4),
				"%.0f%%" % abv_val, HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(0.45, 0.60, 0.80))
			abv_val += abv_step

		# ── Target Plato lines (OG + FG) ──
		var og_y = plato_to_y.call(og_plato)
		draw_line(Vector2(left_margin, og_y), Vector2(left_margin + plot_w, og_y),
			Color(0.6, 0.4, 0.2, 0.5), 1.0, true)
		draw_string(ThemeDB.fallback_font, Vector2(left_margin + 2, og_y - 3),
			"OG %.1f°P" % og_plato, HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
			Color(0.6, 0.4, 0.2))

		var fg_y = plato_to_y.call(fg_plato)
		draw_line(Vector2(left_margin, fg_y), Vector2(left_margin + plot_w, fg_y),
			Color(0.3, 0.6, 0.3, 0.5), 1.0, true)
		draw_string(ThemeDB.fallback_font, Vector2(left_margin + 2, fg_y - 3),
			"FG %.1f°P" % fg_plato, HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
			Color(0.3, 0.6, 0.3))

		# ── Target ABV dashed line ──
		if target_abv > 0.0:
			var tgt_y = abv_to_y.call(target_abv)
			var dash_len = 6.0
			var gap_len = 4.0
			var dx = left_margin
			while dx < left_margin + plot_w:
				var dash_end = min(dx + dash_len, left_margin + plot_w)
				draw_line(Vector2(dx, tgt_y), Vector2(dash_end, tgt_y),
					Color(0.4, 0.75, 1.0, 0.35), 1.0, true)
				dx += dash_len + gap_len
			draw_string(ThemeDB.fallback_font,
				Vector2(left_margin + 2, tgt_y - 3),
				"Target %.1f%%" % target_abv, HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
				Color(0.4, 0.65, 0.9))

		# ── Plot Plato + ABV ──
		var prev_plato := Vector2.ZERO
		var prev_abv := Vector2.ZERO

		for i in range(reads.size()):
			var rd = reads[i]
			var idx_t = float(i) / float(x_count - 1)
			var px = left_margin + idx_t * plot_w
			var plato_val: float = rd.get("plato", 0.0)
			var abv_val_pt: float = rd.get("abv", 0.0)

			var py = plato_to_y.call(plato_val)
			var ay = abv_to_y.call(abv_val_pt)

			# Plato line + dot
			if i > 0:
				draw_line(prev_plato, Vector2(px, py), _plato_color, 2.0, true)
			draw_circle(Vector2(px, py), 3.0, _plato_color)
			prev_plato = Vector2(px, py)

			# ABV line + dot
			if i > 0:
				draw_line(prev_abv, Vector2(px, ay), _abv_color, 2.0, true)
			draw_circle(Vector2(px, ay), 3.0, _abv_color)
			prev_abv = Vector2(px, ay)

			# Day labels on X axis
			var day_label = rd.get("day", i + 1)
			draw_string(ThemeDB.fallback_font,
				Vector2(px - 6, top_margin + plot_h + 14),
				str(day_label), HORIZONTAL_ALIGNMENT_CENTER, -1, 9,
				Color(0.5, 0.5, 0.5))

		# ── Legend ──
		var legend_y = top_margin + plot_h + 28
		draw_circle(Vector2(left_margin + 10, legend_y), 4.0, _plato_color)
		draw_string(ThemeDB.fallback_font,
			Vector2(left_margin + 18, legend_y + 4),
			"Plato", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, _plato_color)
		draw_circle(Vector2(left_margin + 80, legend_y), 4.0, _abv_color)
		draw_string(ThemeDB.fallback_font,
			Vector2(left_margin + 88, legend_y + 4),
			"ABV", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, _abv_color)


class _DiacetylGraph extends Control:
	## Plots diacetyl + acetaldehyde levels from tank reads over time.
	## Horizontal threshold bands for Clean / Trace / Noticeable / Strong.
	var reads: Array = []

	var _dia_color := Color(0.95, 0.7, 0.2)       # amber/orange
	var _acet_color := Color(0.5, 0.85, 0.4)       # green-apple green
	var _clean_color := Color(0.3, 0.7, 0.3, 0.25)
	var _trace_color := Color(0.85, 0.85, 0.3, 0.15)
	var _notice_color := Color(0.95, 0.65, 0.2, 0.12)
	var _strong_color := Color(0.95, 0.35, 0.25, 0.10)

	func _draw() -> void:
		var rect = get_rect()
		var w = rect.size.x
		var h = rect.size.y
		var left_margin = 48.0
		var right_margin = 12.0
		var top_margin = 20.0
		var bottom_margin = 40.0
		var plot_w = w - left_margin - right_margin
		var plot_h = h - top_margin - bottom_margin

		# Background
		draw_rect(Rect2(0, 0, w, h), Color(0.08, 0.07, 0.06))
		draw_rect(Rect2(left_margin, top_margin, plot_w, plot_h), Color(0.12, 0.11, 0.10))

		if reads.is_empty():
			draw_string(ThemeDB.fallback_font, Vector2(w / 2 - 40, h / 2),
				"No reads", HORIZONTAL_ALIGNMENT_CENTER, -1, 14, Color(0.5, 0.5, 0.5))
			return

		# Y-Axis: off-flavor level 0.0 to max(0.8, highest reading)
		var y_max: float = 0.4
		for rd in reads:
			y_max = maxf(y_max, rd.get("diacetyl", 0.0))
			y_max = maxf(y_max, rd.get("acetaldehyde", 0.0))
		y_max = ceilf(y_max * 10.0) / 10.0 + 0.05  # round up with padding
		y_max = maxf(y_max, 0.4)  # show at least up through noticeable zone

		var val_to_y = func(v: float) -> float:
			return top_margin + plot_h * (1.0 - v / y_max)
		var x_count = max(reads.size(), 2)
		var idx_to_x = func(i: int) -> float:
			return left_margin + (float(i) / max(x_count - 1, 1)) * plot_w

		# ── Threshold bands ──
		# Clean zone (0 to 0.05)
		var clean_top = val_to_y.call(minf(FermentorTank.OFF_FLAVOR_CLEAN, y_max))
		var clean_bot = val_to_y.call(0.0)
		draw_rect(Rect2(left_margin, clean_top, plot_w, clean_bot - clean_top), _clean_color)

		# Trace zone (0.05 to 0.15)
		var trace_top = val_to_y.call(minf(FermentorTank.OFF_FLAVOR_TRACE, y_max))
		draw_rect(Rect2(left_margin, trace_top, plot_w, clean_top - trace_top), _trace_color)

		# Noticeable zone (0.15 to 0.35)
		if y_max > FermentorTank.OFF_FLAVOR_TRACE:
			var notice_top = val_to_y.call(minf(FermentorTank.OFF_FLAVOR_NOTICEABLE, y_max))
			draw_rect(Rect2(left_margin, notice_top, plot_w, trace_top - notice_top), _notice_color)

			# Strong zone (0.35+)
			if y_max > FermentorTank.OFF_FLAVOR_NOTICEABLE:
				var strong_top = val_to_y.call(y_max)
				draw_rect(Rect2(left_margin, strong_top, plot_w, notice_top - strong_top), _strong_color)

		# ── Threshold lines with labels ──
		var thresholds = [
			[FermentorTank.OFF_FLAVOR_CLEAN, "Clean", Color(0.3, 0.7, 0.3, 0.7)],
			[FermentorTank.OFF_FLAVOR_TRACE, "Trace", Color(0.85, 0.85, 0.3, 0.7)],
			[FermentorTank.OFF_FLAVOR_NOTICEABLE, "Noticeable", Color(0.95, 0.5, 0.2, 0.7)],
		]
		for th in thresholds:
			if th[0] < y_max:
				var ty = val_to_y.call(th[0])
				# Dashed line
				var dx = left_margin
				while dx < left_margin + plot_w:
					var de = minf(dx + 5.0, left_margin + plot_w)
					draw_line(Vector2(dx, ty), Vector2(de, ty), th[2], 1.0, true)
					dx += 10.0
				draw_string(ThemeDB.fallback_font,
					Vector2(left_margin + 3, ty - 3),
					th[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, th[2])

		# ── Y-axis labels ──
		var grid_step = 0.1 if y_max <= 0.5 else 0.2
		var grid_val = 0.0
		while grid_val <= y_max:
			var gy = val_to_y.call(grid_val)
			draw_string(ThemeDB.fallback_font, Vector2(2, gy + 4),
				"%.0f%%" % (grid_val * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(0.55, 0.50, 0.40))
			grid_val += grid_step

		# ── Plot diacetyl + acetaldehyde ──
		var prev_dia := Vector2.ZERO
		var prev_acet := Vector2.ZERO

		for i in range(reads.size()):
			var rd = reads[i]
			var px = idx_to_x.call(i)
			var dia_val: float = rd.get("diacetyl", 0.0)
			var acet_val: float = rd.get("acetaldehyde", 0.0)
			var dia_y = val_to_y.call(dia_val)
			var acet_y = val_to_y.call(acet_val)

			# Diacetyl line + dot
			if i > 0:
				draw_line(prev_dia, Vector2(px, dia_y), _dia_color, 2.0, true)
			draw_circle(Vector2(px, dia_y), 3.0, _dia_color)
			prev_dia = Vector2(px, dia_y)

			# Acetaldehyde line + dot
			if i > 0:
				draw_line(prev_acet, Vector2(px, acet_y), _acet_color, 2.0, true)
			draw_circle(Vector2(px, acet_y), 3.0, _acet_color)
			prev_acet = Vector2(px, acet_y)

			# Day labels on X axis
			var day_label = rd.get("day", i + 1)
			draw_string(ThemeDB.fallback_font,
				Vector2(px - 6, top_margin + plot_h + 14),
				str(day_label), HORIZONTAL_ALIGNMENT_CENTER, -1, 9,
				Color(0.5, 0.5, 0.5))

		# ── Legend ──
		var legend_y = top_margin + plot_h + 28
		draw_circle(Vector2(left_margin + 10, legend_y), 4.0, _dia_color)
		draw_string(ThemeDB.fallback_font,
			Vector2(left_margin + 18, legend_y + 4),
			"Diacetyl", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, _dia_color)
		draw_circle(Vector2(left_margin + 100, legend_y), 4.0, _acet_color)
		draw_string(ThemeDB.fallback_font,
			Vector2(left_margin + 108, legend_y + 4),
			"Acetaldehyde", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, _acet_color)
