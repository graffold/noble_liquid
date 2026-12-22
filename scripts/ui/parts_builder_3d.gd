# parts_builder_3d.gd — Full-screen 3D parts builder
# Opens from a vessel's "Build Parts" button. Shows a 3D viewport on the
# left with the growing assembly, and a UI panel on the right with the
# parts palette, inventory, and controls.
#
# Player flow:
#   1. Click a glowing green port in the 3D view
#   2. Parts palette lights up on the right — pick a part to attach
#   3. The new part snaps onto that port with a tri-clamp connection
#   4. New ports appear on the new part — click them to keep building
#   5. Rotate the whole assembly with click-drag on the 3D view
#   6. Hit "Confirm" to place everything in the 2D cellar world
#
# The 3D scene lives inside a SubViewport so it renders real 3D models
# while the rest of the game stays 2D.
extends CanvasLayer
class_name PartsBuilder3D

signal build_confirmed(assembly_data: Array)
signal build_cancelled()

## The vessel this builder was opened from (if any)
var source_vessel: Node = null
var source_vessel_label: String = ""

## Which valve on the vessel to build from ("bottom_cone", "racking_arm", etc.)
## Set by fermentor_interaction before adding to scene tree.
var source_valve_id: String = "bottom_cone"

## The 3D scene root inside the SubViewport
var _scene_root: Node3D = null
var _camera: Camera3D = null
var _camera_pivot: Node3D = null
var _sub_viewport: SubViewport = null
var _sub_viewport_container: SubViewportContainer = null

## All placed Part3DModel nodes in the assembly
var _placed_models: Array = []  # Array[Part3DModel]

## All port indicators
var _port_indicators: Array = []  # Array[PortIndicator3D]

## Currently selected port (the one the player clicked to attach something to)
var _selected_port: PortIndicator3D = null

## Part rotation around the connection axis, in radians. Driven by DRAGGING the
## ghost (left-drag) for a smooth, visual spin; Q/E nudge it by 90° as a fallback.
var _spin_rad: float = 0.0
var _rotation_label: Label = null
## True while the player is left-dragging to spin the ghost.
var _is_rotating_preview: bool = false

## Live placement preview ("ghost"). When a part is picked it shows a translucent
## green model on the selected port; the player spins it (Q/E) and cycles WHICH
## port mates (R) and sees the result before committing (Enter/Place). No reading.
var _preview_model: Part3DModel = null
var _preview_part_def: PartsDatabase.PartDef = null
var _preview_mate_index: int = 0

## Camera orbit state
var _is_orbiting: bool = false
var _orbit_start_pos: Vector2 = Vector2.ZERO
var _cam_yaw: float = 0.0
var _cam_pitch: float = -25.0
var _cam_distance: float = 1.8
## Orbit centre; glides toward _cam_focus_goal (the port the pad is working on).
var _cam_focus: Vector3 = Vector3.ZERO
var _cam_focus_goal: Vector3 = Vector3.ZERO
## Controller: last part picked (palette highlight returns here).
var _last_picked_key: String = ""

## UI elements
var _parts_palette: VBoxContainer = null
var _info_label: Label = null
var _status_label: Label = null
var _confirm_btn: Button = null
## "Place part / Turn / Cancel" row — visible only while a ghost preview is up.
var _place_row: HBoxContainer = null

## Assembly data for output
## Each entry: { "part_key": String, "connections": Array }
var _assembly: Array = []
## Models the player placed in THIS builder session (undoable; returned on leave).
var _session_added: Array = []
## The "Leave and lose all progress?" window while it's open.
var _leave_popup: Control = null

## Existing parts already on the valve (ConnectablePart nodes from the 2D world).
## If set before adding to scene, the builder reconstructs them as 3D models
## with occupied ports — only open (leaf) ports are available for new attachments.
var existing_parts: Array = []  # Array[ConnectablePart]

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	# Push menu stack so the game pauses / input is blocked behind us
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	# Build all visuals now — source_vessel / source_vessel_label are already
	# set by the caller before add_child(), so they're available here.
	_build_ui()
	# Controller: the RIGHT STICK is PadUI's pointer here (aim at a green port ring
	# in the 3D view, A clicks it); the D-PAD goes back to the parts list (the
	# pointer follows the highlight, so A then picks the highlighted part).
	print("[PartsBuilder3D] UI built, source_vessel_label='%s'" % source_vessel_label)

# ─── UI Construction ──────────────────────────────────────────────────

func _build_ui() -> void:
	# Dim background
	var bg := ColorRect.new()
	bg.name = "DimBG"
	bg.color = Color(0.02, 0.02, 0.04, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	# Main horizontal split
	var main_hbox := HBoxContainer.new()
	main_hbox.name = "MainHBox"
	main_hbox.anchor_right = 1.0
	main_hbox.anchor_bottom = 1.0
	main_hbox.offset_left = 10
	main_hbox.offset_top = 10
	main_hbox.offset_right = -10
	main_hbox.offset_bottom = -10
	main_hbox.add_theme_constant_override("separation", 10)
	add_child(main_hbox)

	# ── Left side: 3D Viewport ──
	var left_panel := PanelContainer.new()
	left_panel.name = "ViewportPanel"
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 2.0
	main_hbox.add_child(left_panel)

	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 4)
	left_panel.add_child(left_vbox)

	# Viewport title
	var vp_title := Label.new()
	vp_title.text = "3D Assembly View"
	vp_title.add_theme_font_size_override("font_size", 16)
	vp_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_vbox.add_child(vp_title)

	# Hint
	var hint := Label.new()
	if source_vessel_label != "":
		hint.text = "Building from: %s  |  Click green ports to attach parts  |  Drag to rotate  |  RT/LT zoom" % source_vessel_label
	else:
		hint.text = "Click green ports to attach parts  |  Drag to rotate  |  RT/LT zoom"
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.5, 0.7, 0.55))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_vbox.add_child(hint)

	# SubViewportContainer for the 3D scene
	_sub_viewport_container = SubViewportContainer.new()
	_sub_viewport_container.name = "SubViewportContainer"
	_sub_viewport_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sub_viewport_container.stretch = true
	_sub_viewport_container.mouse_filter = Control.MOUSE_FILTER_PASS
	left_vbox.add_child(_sub_viewport_container)

	# SubViewport
	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "SubViewport3D"
	_sub_viewport.size = Vector2i(800, 550)
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sub_viewport.transparent_bg = false
	_sub_viewport.own_world_3d = true
	_sub_viewport.physics_object_picking = true   # Required for Area3D click detection
	# Dark brewery background
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.06, 0.08)
	env.ambient_light_color = Color(0.3, 0.3, 0.35)
	env.ambient_light_energy = 0.4
	var world = World3D.new()
	world.environment = env
	_sub_viewport.world_3d = world
	_sub_viewport_container.add_child(_sub_viewport)

	# Build the 3D scene inside the SubViewport
	_build_3d_scene()

	# ── Right side: UI Panel ──
	var right_panel := PanelContainer.new()
	right_panel.name = "UIPanel"
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 1.0
	right_panel.custom_minimum_size = Vector2(300, 0)
	main_hbox.add_child(right_panel)

	var right_vbox := VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_vbox)

	# Title
	var title := Label.new()
	title.text = "Parts Palette"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_vbox.add_child(title)

	# Status / instructions
	_status_label = Label.new()
	_status_label.text = "Click a green port to start building"
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_vbox.add_child(_status_label)

	right_vbox.add_child(HSeparator.new())

	# Parts palette (scrollable list of parts to attach)
	var palette_title := Label.new()
	palette_title.text = "Available Parts"
	palette_title.add_theme_font_size_override("font_size", 14)
	right_vbox.add_child(palette_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 300)
	# Never scroll sideways — the list fits the panel width (vertical only).
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true   # D-pad down past the bottom scrolls the list
	right_vbox.add_child(scroll)

	_parts_palette = VBoxContainer.new()
	_parts_palette.add_theme_constant_override("separation", 4)
	_parts_palette.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_parts_palette)

	_populate_palette()

	# Shown only while a green ghost preview is up: one obvious click to place it.
	_place_row = HBoxContainer.new()
	_place_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_place_row.add_theme_constant_override("separation", 8)
	right_vbox.add_child(_place_row)
	var place_btn := Button.new()
	place_btn.text = "✔  Place part  (Enter)"
	place_btn.custom_minimum_size = Vector2(0, 48)
	place_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	place_btn.add_theme_font_size_override("font_size", 17)
	place_btn.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6))
	place_btn.pressed.connect(_confirm_preview)
	_place_row.add_child(place_btn)
	var spin_btn := Button.new()
	spin_btn.text = "⟳ Turn (R)"
	spin_btn.custom_minimum_size = Vector2(0, 48)
	spin_btn.tooltip_text = "Change which end of the part connects"
	spin_btn.pressed.connect(_cycle_preview_mate)
	_place_row.add_child(spin_btn)
	var cancel_prev := Button.new()
	cancel_prev.text = "✖"
	cancel_prev.tooltip_text = "Cancel this part (Esc)"
	cancel_prev.custom_minimum_size = Vector2(48, 48)
	cancel_prev.pressed.connect(_cancel_preview)
	_place_row.add_child(cancel_prev)
	_place_row.visible = false

	right_vbox.add_child(HSeparator.new())

	# Info label (shows details about selected part/port)
	_info_label = Label.new()
	_info_label.text = ""
	_info_label.add_theme_font_size_override("font_size", 11)
	_info_label.add_theme_color_override("font_color", Color(0.7, 0.68, 0.60))
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.custom_minimum_size = Vector2(0, 60)
	right_vbox.add_child(_info_label)

	# Rotation controls
	right_vbox.add_child(HSeparator.new())

	var rot_row := HBoxContainer.new()
	rot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rot_row.add_theme_constant_override("separation", 6)
	right_vbox.add_child(rot_row)

	var rot_label_static := Label.new()
	rot_label_static.text = "Rotation:"
	rot_label_static.add_theme_font_size_override("font_size", 12)
	rot_row.add_child(rot_label_static)

	var rot_left_btn := Button.new()
	rot_left_btn.text = "Q  ←  90°"
	rot_left_btn.custom_minimum_size = Vector2(80, 32)
	rot_left_btn.pressed.connect(_rotate_left)
	rot_row.add_child(rot_left_btn)

	_rotation_label = Label.new()
	_rotation_label.text = "0°"
	_rotation_label.add_theme_font_size_override("font_size", 14)
	_rotation_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.4))
	_rotation_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rotation_label.custom_minimum_size = Vector2(40, 0)
	rot_row.add_child(_rotation_label)

	var rot_right_btn := Button.new()
	rot_right_btn.text = "90°  →  E"
	rot_right_btn.custom_minimum_size = Vector2(80, 32)
	rot_right_btn.pressed.connect(_rotate_right)
	rot_row.add_child(rot_right_btn)

	# Bottom buttons
	right_vbox.add_child(HSeparator.new())

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 8)
	right_vbox.add_child(btn_row)

	# Undo button
	var undo_btn := Button.new()
	undo_btn.text = "Undo Last  (B)"
	undo_btn.custom_minimum_size = Vector2(90, 36)
	undo_btn.pressed.connect(_on_undo)
	btn_row.add_child(undo_btn)

	# Confirm button
	_confirm_btn = Button.new()
	_confirm_btn.text = "✔ Done — Build It"
	_confirm_btn.tooltip_text = "Put everything you've placed into the brewery (a part still showing as a green ghost gets placed too)."
	_confirm_btn.custom_minimum_size = Vector2(150, 40)
	_confirm_btn.pressed.connect(_on_confirm)
	btn_row.add_child(_confirm_btn)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Cancel"
	close_btn.custom_minimum_size = Vector2(80, 36)
	close_btn.pressed.connect(_ask_leave)   # always ask before leaving
	btn_row.add_child(close_btn)

	# Disable palette until a port is selected
	_set_palette_enabled(false)

# ─── 3D Scene ─────────────────────────────────────────────────────────

func _build_3d_scene() -> void:
	_scene_root = Node3D.new()
	_scene_root.name = "SceneRoot"
	_sub_viewport.add_child(_scene_root)

	# Camera pivot (orbits around origin)
	_camera_pivot = Node3D.new()
	_camera_pivot.name = "CameraPivot"
	_scene_root.add_child(_camera_pivot)

	# Camera
	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.fov = 40.0
	_camera.near = 0.01
	_camera.far = 150.0   # zoom reaches 40 — a 20 far plane clipped the brewery
	_camera_pivot.add_child(_camera)
	_update_camera_position()

	# Lighting
	var dir_light := DirectionalLight3D.new()
	dir_light.name = "KeyLight"
	dir_light.rotation_degrees = Vector3(-45, -30, 0)
	dir_light.light_energy = 1.2
	dir_light.light_color = Color(1.0, 0.98, 0.95)
	dir_light.shadow_enabled = false
	_scene_root.add_child(dir_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.name = "FillLight"
	fill_light.rotation_degrees = Vector3(-20, 150, 0)
	fill_light.light_energy = 0.5
	fill_light.light_color = Color(0.8, 0.85, 1.0)
	fill_light.shadow_enabled = false
	_scene_root.add_child(fill_light)

	# Place the initial starting piece
	# If opened from a vessel, show a vessel stub; otherwise show a starting port
	_place_starting_assembly()

func _place_starting_assembly() -> void:
	if existing_parts.size() > 0:
		_place_existing_parts()
		return

	# Place a vessel model so the player can see what tank they're building from.
	# The vessel model has a single port at the bottom where parts chain connects.
	var vessel_key := _get_vessel_model_key()
	var vessel_model = Part3DModel.create_model(vessel_key)
	vessel_model.name = "VesselModel"
	_scene_root.add_child(vessel_model)
	_placed_models.append(vessel_model)

	# Mark vessel port 0 as occupied (it's the tank itself, not connectable)
	# and add a connection stub below it for the first part to attach to.
	# The vessel's single port faces DOWN, so we place a short stub going down
	# from it and expose the stub's far end for parts.
	var stub = Part3DModel.create_model("brew_hose")
	stub.name = "VesselStub"
	stub.scale = Vector3(0.6, 1.0, 1.0)

	# Position stub so its port 0 aligns with the vessel's port
	var vessel_port = vessel_model.port_positions[0] if vessel_model.port_positions.size() > 0 else Vector3.ZERO
	var vessel_dir = vessel_model.port_directions[0] if vessel_model.port_directions.size() > 0 else Vector3(0, -1, 0)
	var stub_port0 = stub.port_positions[0] if stub.port_positions.size() > 0 else Vector3.ZERO
	var stub_dir0 = stub.port_directions[0] if stub.port_directions.size() > 0 else Vector3(-1, 0, 0)

	# Rotate stub so its port 0 faces opposite to vessel port direction
	var target_dir = -vessel_dir
	stub.basis = _rotation_from_to(stub_dir0, target_dir)
	var rotated_offset = stub.basis * stub_port0
	stub.position = vessel_port - rotated_offset

	_scene_root.add_child(stub)
	_placed_models.append(stub)

	# Add port indicators to the stub (port 0 occupied by vessel, port 1 open)
	for i in range(stub.port_positions.size()):
		var indicator = PortIndicator3D.new()
		indicator.name = "Port_%d" % i
		indicator.port_index = i
		# World-space dir (stub is rotated) — the pose math reads it as world.
		indicator.port_direction = (stub.basis * stub.port_directions[i]).normalized()
		indicator.position = stub.port_positions[i]
		if i == 0:
			indicator.set_state(PortIndicator3D.PortState.OCCUPIED)
			indicator.connected_part_key = "_vessel"
		else:
			indicator.set_state(PortIndicator3D.PortState.AVAILABLE)
			indicator.port_clicked.connect(_on_port_clicked)
			indicator.port_hovered.connect(_on_port_hovered)
			indicator.port_unhovered.connect(_on_port_unhovered)
		stub.add_child(indicator)
		_port_indicators.append(indicator)

	# Record in assembly (vessel model is decorative, stub is the functional root)
	_assembly.append({
		"part_key": "_vessel_stub",
		"model": stub,
		"connections": [],
	})

## Get the right vessel 3D model key based on the source vessel type.
func _get_vessel_model_key() -> String:
	if source_vessel_label.begins_with("BT") or source_vessel_label.begins_with("BBT"):
		return "_bright_tank_vessel"
	if source_vessel is Foeder or source_vessel_label.begins_with("Foeder"):
		return "_foeder_vessel"
	return "_fermentor_vessel"

## Reconstruct existing parts from the 2D world as 3D models in the builder.
## Walks the existing ConnectablePart chain via BFS, creates 3D models for each,
## marks occupied ports, and only exposes open leaf ports for new attachments.
func _place_existing_parts() -> void:
	if existing_parts.is_empty():
		return

	# -- Step 1: Build a graph from the existing 2D parts --
	# Find the root part (the one connected to the vessel valve, i.e. the first in the chain)
	var root_part: ConnectablePart = existing_parts[0]

	# BFS from root to build ordered graph
	var visited: Dictionary = {}
	var bfs_queue: Array = []
	var graph: Array = []  # [{part: ConnectablePart, parent_idx: int, parent_port: int}]

	visited[root_part.get_instance_id()] = true
	bfs_queue.append({"part": root_part, "parent_idx": -1, "parent_port": -1})

	while bfs_queue.size() > 0:
		var current = bfs_queue.pop_front()
		var part: ConnectablePart = current["part"]
		var my_idx = graph.size()

		graph.append({
			"part": part,
			"part_key": part.part_key,
			"parent_idx": current["parent_idx"],
			"parent_port": current["parent_port"],
		})

		# Walk this part's ports to find connected children
		for port_i in range(part.ports.size()):
			var port_data = part.ports[port_i]
			var connected = port_data.get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				continue
			if not (connected is ConnectablePart):
				continue
			if visited.has(connected.get_instance_id()):
				continue
			visited[connected.get_instance_id()] = true
			bfs_queue.append({
				"part": connected,
				"parent_idx": my_idx,
				"parent_port": port_i,
			})

	# -- Step 2: Place vessel model + connection stub (origin point) --
	var vessel_key := _get_vessel_model_key()
	var vessel_model = Part3DModel.create_model(vessel_key)
	vessel_model.name = "VesselModel"
	_scene_root.add_child(vessel_model)
	_placed_models.append(vessel_model)

	var stub = Part3DModel.create_model("brew_hose")
	stub.name = "VesselStub"
	stub.scale = Vector3(0.6, 1.0, 1.0)

	# Position stub below vessel's port
	var vessel_port = vessel_model.port_positions[0] if vessel_model.port_positions.size() > 0 else Vector3.ZERO
	var vessel_dir = vessel_model.port_directions[0] if vessel_model.port_directions.size() > 0 else Vector3(0, -1, 0)
	var stub_port0 = stub.port_positions[0] if stub.port_positions.size() > 0 else Vector3.ZERO
	var stub_dir0 = stub.port_directions[0] if stub.port_directions.size() > 0 else Vector3(-1, 0, 0)
	var target_dir = -vessel_dir
	stub.basis = _rotation_from_to(stub_dir0, target_dir)
	var rotated_offset = stub.basis * stub_port0
	stub.position = vessel_port - rotated_offset

	_scene_root.add_child(stub)
	_placed_models.append(stub)

	_assembly.append({
		"part_key": "_vessel_stub",
		"model": stub,
		"connections": [],
	})

	# Mark stub port 0 as occupied (connected to vessel)
	# Port 1 will connect to the first existing part
	var stub_port_0 = PortIndicator3D.new()
	stub_port_0.name = "Port_0"
	stub_port_0.port_index = 0
	stub_port_0.port_direction = (stub.basis * stub.port_directions[0]).normalized()
	stub_port_0.position = stub.port_positions[0]
	stub_port_0.set_state(PortIndicator3D.PortState.OCCUPIED)
	stub_port_0.connected_part_key = "_vessel"
	stub.add_child(stub_port_0)
	_port_indicators.append(stub_port_0)

	# -- Step 3: Create 3D models for each existing part --
	var model_map: Array = []  # Parallel to graph - Part3DModel for each

	for i in range(graph.size()):
		var data = graph[i]
		var part_key: String = data["part_key"]
		var parent_idx: int = data["parent_idx"]
		var parent_port: int = data["parent_port"]

		var model_3d = Part3DModel.create_model(part_key)

		if parent_idx < 0:
			# First part - attach to stub's port 1
			# Stub is rotated + offset: use its WORLD port point and direction.
			var attach_port = stub.transform * (stub.port_positions[1] if stub.port_positions.size() > 1 else Vector3.ZERO)
			var attach_dir = (stub.basis * (stub.port_directions[1] if stub.port_directions.size() > 1 else Vector3(1, 0, 0))).normalized()

			var new_port_dir = model_3d.port_directions[0] if model_3d.port_directions.size() > 0 else Vector3.LEFT
			var new_port_pos = model_3d.port_positions[0] if model_3d.port_positions.size() > 0 else Vector3.ZERO
			var td = -attach_dir
			model_3d.basis = _rotation_from_to(new_port_dir, td)
			var ro = model_3d.basis * new_port_pos
			model_3d.position = attach_port - ro

			# Mark stub port 1 as occupied
			var stub_port_1 = PortIndicator3D.new()
			stub_port_1.name = "Port_1"
			stub_port_1.port_index = 1
			stub_port_1.port_direction = (stub.basis * (stub.port_directions[1] if stub.port_directions.size() > 1 else Vector3(1, 0, 0))).normalized()
			stub_port_1.position = stub.port_positions[1] if stub.port_positions.size() > 1 else Vector3.ZERO
			stub_port_1.set_state(PortIndicator3D.PortState.OCCUPIED)
			stub_port_1.connected_part_key = part_key
			stub_port_1.connected_model = model_3d
			stub.add_child(stub_port_1)
			_port_indicators.append(stub_port_1)
		else:
			# Attach to parent model's port
			var parent_model = model_map[parent_idx]
			var attach_pos = parent_model.port_positions[parent_port] if parent_port < parent_model.port_positions.size() else Vector3.ZERO
			var attach_dir = parent_model.port_directions[parent_port] if parent_port < parent_model.port_directions.size() else Vector3(1, 0, 0)

			var new_port_dir = model_3d.port_directions[0] if model_3d.port_directions.size() > 0 else Vector3.LEFT
			var new_port_pos = model_3d.port_positions[0] if model_3d.port_positions.size() > 0 else Vector3.ZERO
			var td2 = -attach_dir
			model_3d.basis = _rotation_from_to(new_port_dir, td2)
			var ro2 = model_3d.basis * new_port_pos
			model_3d.position = parent_model.global_position + attach_pos - ro2

		_scene_root.add_child(model_3d)
		_placed_models.append(model_3d)
		model_map.append(model_3d)

		_assembly.append({
			"part_key": part_key,
			"model": model_3d,
			"connections": [],
		})

		# -- Step 4: Add port indicators - mark connected ports as OCCUPIED --
		var part_2d: ConnectablePart = data["part"]
		for port_i in range(model_3d.port_positions.size()):
			var indicator = PortIndicator3D.new()
			indicator.name = "Port_%d" % port_i
			indicator.port_index = port_i
			# World-space direction (model is rotated) — see _attach_part_to_port.
			indicator.port_direction = (model_3d.basis * model_3d.port_directions[port_i]).normalized()
			indicator.position = model_3d.port_positions[port_i]

			# Check if this port is occupied in the 2D world
			var is_occupied = false
			if port_i < part_2d.ports.size():
				is_occupied = part_2d.ports[port_i].get("is_occupied", false)

			if port_i == 0:
				# Port 0 is always the connection back to parent - occupied
				indicator.set_state(PortIndicator3D.PortState.OCCUPIED)
				indicator.connected_part_key = "_parent"
			elif is_occupied:
				# This port has a part connected in the 2D world - find it
				var connected_2d = part_2d.ports[port_i].get("connected_to_part")
				if connected_2d and is_instance_valid(connected_2d):
					indicator.set_state(PortIndicator3D.PortState.OCCUPIED)
					indicator.connected_part_key = connected_2d.part_key
					# Find the corresponding 3D model
					for j in range(graph.size()):
						if graph[j]["part"] == connected_2d and j < model_map.size():
							indicator.connected_model = model_map[j]
							break
				else:
					indicator.set_state(PortIndicator3D.PortState.OCCUPIED)
			else:
				# Open port - available for new attachments
				indicator.set_state(PortIndicator3D.PortState.AVAILABLE)
				indicator.port_clicked.connect(_on_port_clicked)
				indicator.port_hovered.connect(_on_port_hovered)
				indicator.port_unhovered.connect(_on_port_unhovered)

			model_3d.add_child(indicator)
			_port_indicators.append(indicator)

	print("[PartsBuilder3D] Loaded %d existing parts from valve" % graph.size())

func _add_port_indicators(model: Part3DModel) -> void:
	for i in range(model.port_positions.size()):
		var indicator = PortIndicator3D.new()
		indicator.name = "Port_%d" % i
		indicator.port_index = i
		# World-space direction (model is rotated) — see _attach_part_to_port.
		indicator.port_direction = (model.basis * model.port_directions[i]).normalized()
		indicator.position = model.port_positions[i]
		indicator.set_state(PortIndicator3D.PortState.AVAILABLE)

		# Connect signals
		indicator.port_clicked.connect(_on_port_clicked)
		indicator.port_hovered.connect(_on_port_hovered)
		indicator.port_unhovered.connect(_on_port_unhovered)

		model.add_child(indicator)
		_port_indicators.append(indicator)

# --- Port Interaction ----

func _on_port_clicked(indicator: PortIndicator3D) -> void:
	# JOIN: if a port is already selected and you click a DIFFERENT open port,
	# connect the two ends — this is how a run CLOSES onto a tank anchor or onto
	# another part ("connect two parts to one part"), instead of only extending.
	if _selected_port != null and _selected_port != indicator \
			and _selected_port.state == PortIndicator3D.PortState.SELECTED \
			and indicator.state == PortIndicator3D.PortState.AVAILABLE:
		_join_ports(_selected_port, indicator)
		return

	# Deselect previous
	if _selected_port != null and _selected_port != indicator:
		if _selected_port.state == PortIndicator3D.PortState.SELECTED:
			_selected_port.set_state(PortIndicator3D.PortState.AVAILABLE)

	if indicator.state == PortIndicator3D.PortState.OCCUPIED:
		_status_label.text = "That port already has a part connected."
		return

	# Select this port
	_selected_port = indicator
	indicator.set_state(PortIndicator3D.PortState.SELECTED)

	_status_label.text = "Port selected! Pick a part from the palette to attach."
	_set_palette_enabled(true)

	# Update info
	var parent_model = indicator.get_parent() as Part3DModel
	if parent_model:
		var part_def = PartsDatabase.get_part_by_key(parent_model.part_key)
		var port_name = ""
		if part_def and indicator.port_index < part_def.port_labels.size():
			port_name = part_def.port_labels[indicator.port_index]
		else:
			port_name = "Port %d" % indicator.port_index
		_info_label.text = "Selected: %s on %s\nPick a part to connect here." % [
			port_name, parent_model.part_key.replace("_", " ").capitalize()
		]

## Join two open ports: close a run onto a tank anchor or another part.
## Cross-links the two port indicators (connected_model), which the spawn step
## reads to create the real 2D connection, and draws a connector so it reads as
## snapped together.
func _join_ports(a: PortIndicator3D, b: PortIndicator3D) -> void:
	var a_model = a.get_parent() as Part3DModel
	var b_model = b.get_parent() as Part3DModel
	if a_model == null or b_model == null:
		return
	a.set_state(PortIndicator3D.PortState.OCCUPIED)
	b.set_state(PortIndicator3D.PortState.OCCUPIED)
	a.connected_model = b_model
	b.connected_model = a_model
	a.connected_part_key = b_model.part_key
	b.connected_part_key = a_model.part_key
	_draw_connector(a.global_position, b.global_position)
	_selected_port = null
	_set_palette_enabled(false)
	_status_label.text = "Connected! The two ends are now joined."

## Thin green cylinder bridging two joined ports (shows the closed connection).
func _draw_connector(a: Vector3, b: Vector3, col: Color = Color(0.30, 0.80, 0.40)) -> void:
	var dir: Vector3 = b - a
	var length: float = dir.length()
	if length < 0.0001:
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.02
	mesh.bottom_radius = 0.02
	mesh.height = length
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if col.a < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	# Orient the cylinder's +Y axis along dir.
	var y_axis: Vector3 = dir.normalized()
	var up: Vector3 = Vector3.UP if abs(y_axis.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var x_axis: Vector3 = y_axis.cross(up).normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis).normalized()
	mi.basis = Basis(x_axis, y_axis, z_axis)
	mi.position = (a + b) * 0.5
	_scene_root.add_child(mi)

func _on_port_hovered(indicator: PortIndicator3D) -> void:
	if indicator.state == PortIndicator3D.PortState.AVAILABLE:
		indicator.set_state(PortIndicator3D.PortState.HOVERED)

func _on_port_unhovered(indicator: PortIndicator3D) -> void:
	if indicator.state == PortIndicator3D.PortState.HOVERED:
		indicator.set_state(PortIndicator3D.PortState.AVAILABLE)

# --- Parts Palette ---

func _populate_palette() -> void:
	# Detach before freeing: a queued-but-still-present "Btn_x" would force the
	# new button to be auto-renamed, breaking name lookups (controller focus).
	for child in _parts_palette.get_children():
		_parts_palette.remove_child(child)
		child.queue_free()

	var pi = get_node_or_null("/root/PartsInventory")

	for part in PartsDatabase.all_parts():
		var count: int = 0
		if pi:
			count = pi.get_count(part.inventory_key)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 44)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

		# Icon based on type
		var type_icon: String
		match part.part_type:
			PartsDatabase.PartType.T_FITTING:       type_icon = "T"
			PartsDatabase.PartType.CROSS_FITTING:    type_icon = "+"
			PartsDatabase.PartType.SIGHT_GLASS:      type_icon = "SG"
			PartsDatabase.PartType.ELBOW_90:          type_icon = "90"
			PartsDatabase.PartType.KEG_COUPLER:       type_icon = "KC"
			PartsDatabase.PartType.BUTTERFLY_VALVE:   type_icon = "BV"
			PartsDatabase.PartType.BREW_HOSE:         type_icon = "BH"
			PartsDatabase.PartType.DRAIN_HOSE:        type_icon = "DH"
			PartsDatabase.PartType.PIPE_3FT:          type_icon = "P3"
			PartsDatabase.PartType.PIPE_6FT:          type_icon = "P6"
			PartsDatabase.PartType.PIPE_9FT:          type_icon = "P9"
			PartsDatabase.PartType.MANIFOLD_4:        type_icon = "M4"
			_: type_icon = "?"

		var floor_count: int = 0
		var dirty_count: int = 0
		if pi:
			floor_count = pi.get_floor_count(part.inventory_key)
			dirty_count = pi.get_dirty_count(part.inventory_key)

		var dirty_str := ""
		if dirty_count > 0:
			dirty_str = "  ·  %d dirty" % dirty_count
		# Picture of the part FIRST (same toon art as in the brewery), then the
		# short name, then the counts. Letter tag only if the art can't bake.
		var pic: Texture2D = PartArtBaker.icon(part.inventory_key, func():
			if is_instance_valid(btn):
				btn.icon = PartArtBaker.icon(part.inventory_key))
		btn.icon = pic
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", 52)
		btn.add_theme_constant_override("h_separation", 10)
		btn.text = "%s\n%d ready  ·  %d on floor%s" % [part.display_name, count, floor_count, dirty_str]
		if DisplayServer.get_name() == "headless":
			btn.text = "[%s]  %s" % [type_icon, btn.text]
		btn.custom_minimum_size = Vector2(0, 56)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.clip_text = true
		btn.name = "Btn_%s" % part.inventory_key

		if count > 0:
			btn.add_theme_color_override("font_color", Color(0.9, 0.88, 0.80))
		else:
			btn.add_theme_color_override("font_color", Color(0.55, 0.50, 0.45))

		var captured_part = part
		btn.pressed.connect(func(): _on_palette_part_picked(captured_part))
		_parts_palette.add_child(btn)

	# "Connect to Vessel" option (if we have a source vessel)
	if source_vessel != null:
		var sep = HSeparator.new()
		_parts_palette.add_child(sep)

		var vessel_btn := Button.new()
		vessel_btn.text = "Connect to: %s" % source_vessel_label
		vessel_btn.custom_minimum_size = Vector2(0, 44)
		vessel_btn.add_theme_color_override("font_color", Color(0.5, 0.8, 0.55))
		vessel_btn.pressed.connect(_on_connect_to_vessel)
		_parts_palette.add_child(vessel_btn)

## Dim the list until a port is picked — but keep it browsable (never disabled),
## so the D-pad can always move through it. Picking a part with no port selected
## just says "select a port first" (_on_palette_part_picked).
func _set_palette_enabled(enabled: bool) -> void:
	for child in _parts_palette.get_children():
		if child is Button:
			child.disabled = false
			child.modulate = Color(1, 1, 1, 1.0 if enabled else 0.55)


## Is the highlight on a parts-list button for a DIFFERENT part than the one
## being previewed?
func _focused_other_part() -> bool:
	var f = get_viewport().gui_get_focus_owner()
	if not (f is Button) or f.get_parent() != _parts_palette or _preview_part_def == null:
		return false
	return String(f.name).begins_with("Btn_") and f.name != "Btn_%s" % _preview_part_def.inventory_key


## The parts-list buttons, top to bottom.
func _palette_buttons() -> Array:
	var out: Array = []
	for c in _parts_palette.get_children():
		if c is Button and not c.is_queued_for_deletion() and c.visible:
			out.append(c)
	return out


## D-pad up / down: move the highlight through the parts list (wrapping) and
## scroll so the highlighted part is always on screen.
func _palette_step(dir: int) -> void:
	var btns := _palette_buttons()
	if btns.is_empty():
		return
	# We handle the D-pad before PadUI sees it — so WE take it out of right-stick
	# pointer mode; otherwise A would still click at the 3D pointer, not the part.
	var pu = get_node_or_null("/root/PadUI")
	if pu != null and bool(pu.get("_cursor_mode")) and pu.has_method("_leave_cursor_mode"):
		pu._leave_cursor_mode(false)
	var f = get_viewport().gui_get_focus_owner()
	var idx: int = btns.find(f)
	var next: int = (0 if dir > 0 else btns.size() - 1) if idx == -1 else posmod(idx + dir, btns.size())
	var b: Button = btns[next]
	b.grab_focus()
	var sc := _parts_palette.get_parent() as ScrollContainer
	if sc:
		sc.ensure_control_visible(b)

func _on_palette_part_picked(part: PartsDatabase.PartDef) -> void:
	# Pressing the SAME part again while its ghost is showing places it — so on a
	# controller it's just A (pick) then A (place).
	if _has_preview() and _preview_part_def == part:
		_confirm_preview()
		return
	_last_picked_key = part.inventory_key
	if _selected_port == null:
		# No port picked yet: use the first open one automatically, so choosing a
		# part ALWAYS does something (LB / RB or a click picks a different port).
		var ports: Array = _pad_ports()
		if ports.is_empty():
			_status_label.text = "No open ports left to attach to."
			return
		var ind: PortIndicator3D = ports[0]
		if ind.state == PortIndicator3D.PortState.HOVERED:
			ind.set_state(PortIndicator3D.PortState.AVAILABLE)
		_on_port_clicked(ind)
		_focus_camera_on(ind.global_position)
		if _selected_port == null:
			_status_label.text = "Select a port first (click a green ring)."
			return

	# Check inventory
	var pi = get_node_or_null("/root/PartsInventory")
	var count = pi.get_count(part.inventory_key) if pi else 0

	if count <= 0:
		_status_label.text = "No %s ready to use! All %d are on the floor." % [
			part.display_name, pi.get_floor_count(part.inventory_key) if pi else 0]
		return

	# Show a live green ghost on the selected port. The player spins (Q/E) and
	# cycles which port connects (R) and sees the result, then presses Enter to
	# place — no reading a menu. Inventory is consumed on confirm, not now.
	_begin_preview(part)

## Finish attaching `part` to the selected port, mating the given port index.
func _do_attach(part: PartsDatabase.PartDef, mate_port_index: int) -> void:
	if _selected_port == null:
		return
	var pi = get_node_or_null("/root/PartsInventory")
	# Move from "ready to use" to "on the floor"
	if pi:
		pi.place_on_floor(part.inventory_key)

	var parent_port: PortIndicator3D = _selected_port
	var run_dir: Vector3 = parent_port.port_direction
	_attach_part_to_port(part, parent_port, mate_port_index)

	# Refresh palette counts
	_populate_palette()
	_set_palette_enabled(false)

	_selected_port = null
	_spin_rad = 0.0
	_update_rotation_label()
	_status_label.text = "Part attached! Click another port to keep building, or Confirm when done."
	# Controller: don't make the player hunt for the next ring — carry on from
	# the new part's open end (mouse users keep click-to-pick, which can JOIN).
	if _pad_active():
		_pad_auto_advance(parent_port.connected_model, run_dir)


func _on_connect_to_vessel() -> void:
	if _selected_port == null:
		return
	# Mark this port as connected to the vessel
	_selected_port.set_state(PortIndicator3D.PortState.OCCUPIED)
	_selected_port.connected_part_key = "_vessel"

	_status_label.text = "Port connected to %s." % source_vessel_label
	_selected_port = null
	_set_palette_enabled(false)

# --- Part Attachment ---

func _attach_part_to_port(part_def: PartsDatabase.PartDef, port: PortIndicator3D,
		mate_port_index: int = 0) -> void:
	# Create the 3D model
	var new_model = Part3DModel.create_model(part_def.inventory_key)
	# Remember which of this part's ports mates to the parent, so the confirm →
	# spawn path connects the SAME port in the real world (T can mate by branch).
	new_model.set_meta("mate_port_index", mate_port_index)
	new_model.set_meta("spin_rad", _spin_rad)   # the Turn — picks which side a T's other ends go in the world
	new_model.set_meta("spin_default", _default_spin_for(part_def, mate_port_index))

	# Position: snap the new model's mate port to the selected port (shared with
	# the ghost preview so what you see is exactly what gets placed).
	var _mp: int = clampi(mate_port_index, 0, new_model.port_directions.size() - 1)
	_pose_model_on_port(new_model, port, _mp, _spin_rad)

	_scene_root.add_child(new_model)
	_placed_models.append(new_model)

	# Mark the selected port as occupied
	port.set_state(PortIndicator3D.PortState.OCCUPIED)
	port.connected_part_key = part_def.inventory_key
	port.connected_model = new_model

	# Add port indicators to the new model (skip the mate port, the connection
	# point). The model is ROTATED into place, so each indicator must store the
	# WORLD-space port direction — the pose math reads port_direction as a world
	# vector. Storing the raw local dir is what made a chain of parts fold back
	# on itself after a couple segments.
	for i in range(new_model.port_positions.size()):
		var world_dir: Vector3 = (new_model.basis * new_model.port_directions[i]).normalized()
		if i == _mp:
			var conn_indicator = PortIndicator3D.new()
			conn_indicator.name = "Port_%d" % i
			conn_indicator.port_index = i
			conn_indicator.port_direction = world_dir
			conn_indicator.position = new_model.port_positions[i]
			conn_indicator.set_state(PortIndicator3D.PortState.OCCUPIED)
			new_model.add_child(conn_indicator)
			_port_indicators.append(conn_indicator)
		else:
			var indicator = PortIndicator3D.new()
			indicator.name = "Port_%d" % i
			indicator.port_index = i
			indicator.port_direction = world_dir
			indicator.position = new_model.port_positions[i]
			indicator.set_state(PortIndicator3D.PortState.AVAILABLE)

			indicator.port_clicked.connect(_on_port_clicked)
			indicator.port_hovered.connect(_on_port_hovered)
			indicator.port_unhovered.connect(_on_port_unhovered)

			new_model.add_child(indicator)
			_port_indicators.append(indicator)

	# Record in assembly
	_assembly.append({
		"part_key": part_def.inventory_key,
		"model": new_model,
		"connections": [],
	})
	_session_added.append(new_model)   # placed THIS session → B / Undo may remove it

	_info_label.text = "%s attached!\n%d ports, %d open." % [
		part_def.display_name,
		part_def.port_count,
		part_def.port_count - 1,
	]

## Pose a model so its `mate_index` port snaps onto `port`, spun by `rot_steps`
## 90° steps around the connection axis. Used by both the ghost and the real
## placement, so the preview is exact.
func _pose_model_on_port(model: Part3DModel, port: PortIndicator3D,
		mate_index: int, spin_rad: float) -> void:
	var attach_pos: Vector3 = port.global_position
	var attach_dir: Vector3 = port.port_direction
	var mp: int = clampi(mate_index, 0, model.port_directions.size() - 1)
	var new_port_dir = model.port_directions[mp] if model.port_directions.size() > 0 else Vector3.LEFT
	var new_port_pos = model.port_positions[mp] if model.port_positions.size() > 0 else Vector3.ZERO
	var target_dir = -attach_dir
	var rot = _rotation_from_to(new_port_dir, target_dir)
	if abs(spin_rad) > 0.0001:
		var spin_basis = Basis(target_dir.normalized(), spin_rad)
		rot = spin_basis * rot
	model.basis = rot
	model.position = attach_pos - rot * new_port_pos

# ─── Placement Preview (green ghost) ─────────────────────────────────────

## Enter preview for a picked part: show a translucent ghost on the selected
## port. Inventory is NOT consumed until the player confirms.
func _begin_preview(part: PartsDatabase.PartDef) -> void:
	_cancel_preview()
	if _selected_port == null:
		return
	_preview_part_def = part
	# Default to the MOST COMMON orientation: a T/Cross hangs off the line by its
	# BRANCH (port 2 / "Port C") so the straight run stays open — e.g. branch up
	# into the tank, run horizontal. Player can still cycle with R.
	if part.part_type == PartsDatabase.PartType.T_FITTING or \
			part.part_type == PartsDatabase.PartType.CROSS_FITTING:
		_preview_mate_index = 2
	else:
		_preview_mate_index = 0
	_spin_rad = 0.0
	_update_rotation_label()
	_update_preview()
	if _place_row:
		_place_row.visible = true
		# Button hints match the input in use: controller A / X / B, keyboard Enter / R / Esc
		var pad: bool = _pad_active()
		(_place_row.get_child(0) as Button).text = "✔  Place part  (A)" if pad else "✔  Place part  (Enter)"
		(_place_row.get_child(1) as Button).text = "⟳ Turn (X)" if pad else "⟳ Turn (R)"
		(_place_row.get_child(2) as Button).tooltip_text = "Cancel this part (B)" if pad else "Cancel this part (Esc)"
	if _pad_active():
		_status_label.text = "A or Y = place · LB / RB spin · X change connection end · B cancel"
	else:
		_status_label.text = "Drag to spin it · R change connection point · Enter place · Esc cancel"

## Rebuild the ghost at the current rotation + mate port.
func _update_preview() -> void:
	if _preview_part_def == null or _selected_port == null:
		return
	if is_instance_valid(_preview_model):
		_preview_model.queue_free()
		_preview_model = null
	var ghost = Part3DModel.create_model(_preview_part_def.inventory_key)
	_scene_root.add_child(ghost)
	_pose_model_on_port(ghost, _selected_port, _preview_mate_index, _spin_rad)
	_apply_ghost_material(ghost)
	_preview_model = ghost
	var mate_label: String = "Port %d" % _preview_mate_index
	if _preview_mate_index < _preview_part_def.port_labels.size():
		mate_label = _preview_part_def.port_labels[_preview_mate_index]
	_info_label.text = "%s\nconnects by: %s" % [_preview_part_def.display_name, mate_label]

## Cycle which port of the previewed part mates to the selected port.
func _cycle_preview_mate() -> void:
	if _preview_part_def == null:
		return
	_preview_mate_index = (_preview_mate_index + 1) % max(1, _preview_part_def.port_count)
	# A T's two run ends are mirror images: hung by B with the same spin as A it
	# looked identical — "it only flips" (user 12-18). Start B with its branch on
	# the OTHER side so every press of Turn gives a different T.
	_spin_rad = _default_spin_for(_preview_part_def, _preview_mate_index)
	_update_rotation_label()
	_update_preview()

## The spin a part starts at when hung by `mate`. For a T by its B end: whatever
## puts the branch on the opposite side from hanging it by A.
func _default_spin_for(part: PartsDatabase.PartDef, mate: int) -> float:
	if part == null or part.part_type != PartsDatabase.PartType.T_FITTING or mate != 1 or _selected_port == null:
		return 0.0
	var m := Part3DModel.create_model(part.inventory_key)
	if m.port_directions.size() < 3:
		m.free()
		return 0.0
	_pose_model_on_port(m, _selected_port, 0, 0.0)
	var branch_a: Vector3 = m.basis * m.port_directions[2]
	_pose_model_on_port(m, _selected_port, 1, 0.0)
	var branch_b: Vector3 = m.basis * m.port_directions[2]
	m.free()
	return PI if branch_a.dot(branch_b) > 0.5 else 0.0

## Commit the previewed part: consume inventory and place it for real.
func _confirm_preview() -> void:
	if _preview_part_def == null:
		return
	var part = _preview_part_def
	var mate = _preview_mate_index
	_clear_preview_ghost()
	_do_attach(part, mate)

## Cancel the preview without placing anything.
func _cancel_preview() -> void:
	if _preview_part_def == null and _preview_model == null:
		return
	_clear_preview_ghost()
	_set_palette_enabled(_selected_port != null)
	_status_label.text = "Pick a part to preview it on the selected port."

func _clear_preview_ghost() -> void:
	if _place_row:
		_place_row.visible = false
	if is_instance_valid(_preview_model):
		_preview_model.queue_free()
	_preview_model = null
	_preview_part_def = null
	_preview_mate_index = 0

func _has_preview() -> bool:
	return _preview_part_def != null

## Tint every mesh in a model translucent green so it reads as a ghost.
func _apply_ghost_material(model: Node) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.30, 0.90, 0.40, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	for node in _all_mesh_instances(model):
		node.material_override = mat

func _all_mesh_instances(root: Node) -> Array:
	var out: Array = []
	for c in root.get_children():
		if c is MeshInstance3D:
			out.append(c)
		out.append_array(_all_mesh_instances(c))
	return out

## Calculate a Basis that rotates vector 'from' to align with vector 'to'.
func _rotation_from_to(from: Vector3, to: Vector3) -> Basis:
	var f = from.normalized()
	var t = to.normalized()

	var dot = f.dot(t)
	if dot > 0.9999:
		return Basis.IDENTITY
	if dot < -0.9999:
		var perp = Vector3.UP if abs(f.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
		var axis = f.cross(perp).normalized()
		return Basis(axis, PI)

	var axis = f.cross(t).normalized()
	var angle = acos(clampf(dot, -1.0, 1.0))
	return Basis(axis, angle)

# --- Part Rotation ---

func _rotate_left() -> void:
	_spin_rad = fposmod(_spin_rad - PI / 2.0, TAU)
	_update_rotation_label()
	if _has_preview():
		_update_preview()

func _rotate_right() -> void:
	_spin_rad = fposmod(_spin_rad + PI / 2.0, TAU)
	_update_rotation_label()
	if _has_preview():
		_update_preview()

func _update_rotation_label() -> void:
	if _rotation_label:
		_rotation_label.text = "%d deg" % int(round(rad_to_deg(_spin_rad)))

# --- Camera Orbit ---

func _update_camera_position() -> void:
	if _camera == null or _camera_pivot == null:
		return
	_camera_pivot.position = _cam_focus
	_camera_pivot.rotation_degrees = Vector3(_cam_pitch, _cam_yaw, 0)
	_camera.position = Vector3(0, 0, _cam_distance)
	# Look slightly above the focus point so the tank + parts are centered
	_camera.look_at(_cam_focus + Vector3(0, 0.2, 0))

## Controller zoom: RT = zoom in, LT = zoom out. Analog — squeeze harder to
## zoom faster. Same 0.3–40 range as the mouse wheel. Triggers are free in
## this builder (bumpers rotate parts, right stick is the PadUI cursor).
const PAD_ZOOM_RATE := 1.6   # fraction of current distance per second at full pull
const PAD_TRIGGER_DEADZONE := 0.12

func _process(delta: float) -> void:
	if _camera == null or not is_inside_tree():
		return
	# Glide the orbit centre toward the port the controller is working on.
	if _cam_focus.distance_squared_to(_cam_focus_goal) > 0.000001:
		_cam_focus = _cam_focus.lerp(_cam_focus_goal, clampf(delta * 8.0, 0.0, 1.0))
		_update_camera_position()
	var pull := 0.0
	for dev in Input.get_connected_joypads():
		var rt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT)
		var lt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)
		if rt > PAD_TRIGGER_DEADZONE:
			pull += rt
		if lt > PAD_TRIGGER_DEADZONE:
			pull -= lt
	if absf(pull) < 0.001:
		return
	# Exponential so it feels the same zoomed in close or pulled way back.
	_cam_distance = clampf(_cam_distance * exp(-pull * PAD_ZOOM_RATE * delta), 0.3, 40.0)
	_update_camera_position()

func _input(event: InputEvent) -> void:
	# The "leave?" window owns input while it's up: B / Esc = keep building,
	# everything else goes to its buttons.
	if _leave_popup != null and is_instance_valid(_leave_popup):
		if event.is_action_pressed("ui_cancel"):
			_close_leave_popup()
			get_viewport().set_input_as_handled()
		return
	# Q / E to rotate parts
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_Q:
			_rotate_left()
			get_viewport().set_input_as_handled()
			return
		elif event.keycode == KEY_E:
			_rotate_right()
			get_viewport().set_input_as_handled()
			return
		# During a placement preview: R cycles the connection port, Enter places.
		elif _has_preview() and event.keycode == KEY_R:
			_cycle_preview_mate()
			get_viewport().set_input_as_handled()
			return
		elif _has_preview() and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
			_confirm_preview()
			get_viewport().set_input_as_handled()
			return
	# Controller:
	#   no part picked → LB / RB jump to the previous / next open port
	#   part previewing → LB / RB spin it, X changes which end connects,
	#                     A (on the same part) or Y places it
	#   Connect / Copy modes → LB / RB highlight a tank, Y picks it
	if event is InputEventJoypadButton and event.pressed:
		var b: int = event.button_index
		if b == JOY_BUTTON_LEFT_SHOULDER:
			if _has_preview():
				_rotate_left()
			else:
				_pad_step_port(-1)
		elif b == JOY_BUTTON_RIGHT_SHOULDER:
			if _has_preview():
				_rotate_right()
			else:
				_pad_step_port(1)
		elif _has_preview() and b == JOY_BUTTON_X:
			_cycle_preview_mate()
		elif b == JOY_BUTTON_DPAD_DOWN:
			_palette_step(1)
		elif b == JOY_BUTTON_DPAD_UP:
			_palette_step(-1)
		elif _has_preview() and b == JOY_BUTTON_A and _focused_other_part():
			b = -1   # D-padded to a different part: let A pick THAT one (new preview)
		elif _has_preview() and (b == JOY_BUTTON_Y or b == JOY_BUTTON_A):
			# A (or Y) places the previewed part.
			_confirm_preview()
		else:
			b = -1
		if b != -1:
			get_viewport().set_input_as_handled()
			return

	# Handle camera orbit (right-click drag or middle-click drag on the viewport)
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			_is_orbiting = event.pressed
			_orbit_start_pos = event.position
			if event.pressed:
				get_viewport().set_input_as_handled()

		# LEFT-drag while previewing = spin the ghost (the main way to orient a
		# part — dragging beats pressing buttons). Only active during a preview,
		# so plain left-clicks still select ports the rest of the time.
		# Only over the 3D view — a click on the panel buttons ("Place part",
		# palette, Done) must reach the button, not start a spin.
		if event.button_index == MOUSE_BUTTON_LEFT and _has_preview():
			if not event.pressed:
				_is_rotating_preview = false
			elif _mouse_over_3d_view(event.position):
				_is_rotating_preview = true
				get_viewport().set_input_as_handled()

		# Scroll to zoom — wide range so the whole (expandable) brewery fits.
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_distance = maxf(_cam_distance - _cam_distance * 0.12, 0.3)
			_update_camera_position()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_distance = minf(_cam_distance + _cam_distance * 0.12, 40.0)
			_update_camera_position()
			get_viewport().set_input_as_handled()

	if event is InputEventMouseMotion and _is_orbiting:
		var delta = event.relative
		_cam_yaw -= delta.x * 0.3
		_cam_pitch -= delta.y * 0.3
		_cam_pitch = clampf(_cam_pitch, -85.0, 85.0)
		_update_camera_position()
		get_viewport().set_input_as_handled()

	# Left-drag spins the previewed ghost around its connection axis (live).
	if event is InputEventMouseMotion and _is_rotating_preview and _has_preview():
		_spin_rad = fposmod(_spin_rad + event.relative.x * 0.01, TAU)
		_update_rotation_label()
		_update_preview()
		get_viewport().set_input_as_handled()

	# Escape / B: drop the green ghost → undo the last part you placed → (nothing
	# left to undo) ask "leave and lose all progress?". Never closes without a yes.
	if event.is_action_pressed("ui_cancel"):
		if _has_preview():
			_cancel_preview()
		elif _can_undo():
			_on_undo()
			_status_label.text = "Undid the last part. B again to undo more."
		else:
			_ask_leave()
		get_viewport().set_input_as_handled()

# ─── Controller build flow ────────────────────────────────────────────────

## Open ports a controller can jump between, in a stable left→right order.
func _pad_ports() -> Array:
	var out: Array = []
	for ind in _port_indicators:
		if not is_instance_valid(ind) or not ind.is_visible_in_tree():
			continue
		if ind.state == PortIndicator3D.PortState.OCCUPIED:
			continue
		out.append(ind)
	out.sort_custom(func(a, b):
		var pa: Vector3 = a.global_position
		var pb: Vector3 = b.global_position
		if absf(pa.x - pb.x) > 0.01:
			return pa.x < pb.x
		return pa.z < pb.z)
	return out

## LB / RB: move to the previous / next open port. In normal building this
## SELECTS it (palette ready, camera centres on it).
func _pad_step_port(dir: int) -> void:
	var ports := _pad_ports()
	if ports.is_empty():
		_status_label.text = "No open ports left."
		return
	var current = _selected_port
	var idx: int = ports.find(current)
	var next_idx: int
	if idx == -1:
		next_idx = 0 if dir > 0 else ports.size() - 1
	else:
		next_idx = posmod(idx + dir, ports.size())
	var ind: PortIndicator3D = ports[next_idx]
	_pad_select_port(ind)

## Select a port from the controller without ever triggering a JOIN (which is
## what clicking a second open port does).
func _pad_select_port(ind: PortIndicator3D) -> void:
	_cancel_preview()
	if _selected_port != null and _selected_port != ind and is_instance_valid(_selected_port):
		if _selected_port.state == PortIndicator3D.PortState.SELECTED:
			_selected_port.set_state(PortIndicator3D.PortState.AVAILABLE)
		_selected_port = null
	if ind.state == PortIndicator3D.PortState.HOVERED:
		ind.set_state(PortIndicator3D.PortState.AVAILABLE)
	_on_port_clicked(ind)
	_focus_camera_on(ind.global_position)
	_status_label.text = "A = pick a part   ·   LB / RB = other ports   ·   B = undo last part"
	_focus_palette()

func _focus_camera_on(p: Vector3) -> void:
	_cam_focus_goal = p

## Is this screen position over the 3D assembly view (not the side panel)?
func _mouse_over_3d_view(pos: Vector2) -> bool:
	if _sub_viewport_container == null or not is_instance_valid(_sub_viewport_container):
		return false
	return _sub_viewport_container.get_global_rect().has_point(pos)


func _pad_active() -> bool:
	var pu = get_node_or_null("/root/PadUI")
	return pu != null and pu.get("using_pad") == true

## Put the controller highlight on the last part used (so A, A, A builds a run
## of the same part), or the first part you have in stock.
func _focus_palette() -> void:
	if not _pad_active():
		return
	call_deferred("_focus_palette_now")

func _focus_palette_now() -> void:
	if _parts_palette == null:
		return
	var first: Button = null
	for c in _parts_palette.get_children():
		if not (c is Button) or c.disabled or c.is_queued_for_deletion():
			continue
		if _last_picked_key != "" and c.name == "Btn_%s" % _last_picked_key:
			c.grab_focus()
			return
		if first == null:
			first = c
	if first:
		first.grab_focus()

## After placing with the controller, carry straight on: select the new part's
## open port that points the same way the run was heading.
func _pad_auto_advance(new_model: Part3DModel, run_dir: Vector3) -> void:
	if new_model == null or not is_instance_valid(new_model):
		return
	var best: PortIndicator3D = null
	var best_dot := -INF
	for c in new_model.get_children():
		if c is PortIndicator3D and c.state == PortIndicator3D.PortState.AVAILABLE:
			var d: float = c.port_direction.dot(run_dir)
			if d > best_dot:
				best_dot = d
				best = c
	if best:
		_pad_select_port(best)
		_status_label.text = "Placed! Next port picked — A = add another part · LB / RB = other ports"
	else:
		_focus_camera_on(new_model.global_position)
		_status_label.text = "Placed! That part has no open ends — LB / RB to pick another port."

# --- Undo ---

func _on_undo() -> void:
	# Only parts placed in THIS builder session can be undone — never the tank
	# stub or plumbing that was already in the brewery when the builder opened.
	if not _can_undo():
		_status_label.text = "Nothing to undo — no parts placed yet."
		return

	var last = _assembly.pop_back()
	var model = last.get("model") as Part3DModel
	if model == null:
		return

	# Return the part from "on the floor" to "ready to use" (clean -- undo in builder)
	var pi = get_node_or_null("/root/PartsInventory")
	if pi and last["part_key"] != "_vessel_stub":
		pi.return_from_floor_clean(last["part_key"])

	# Remove port indicators from our tracking
	for child in model.get_children():
		if child is PortIndicator3D:
			_port_indicators.erase(child)

	# Find the port that was connected TO this model and free it up
	for ind in _port_indicators:
		if is_instance_valid(ind) and ind.connected_model == model:
			ind.set_state(PortIndicator3D.PortState.AVAILABLE)
			ind.connected_part_key = ""
			ind.connected_model = null

	_placed_models.erase(model)
	_session_added.erase(model)
	model.queue_free()

	_populate_palette()
	_set_palette_enabled(false)
	_selected_port = null
	_status_label.text = "Part removed and returned to inventory."


## Is the last thing in the assembly a part the player placed this session?
func _can_undo() -> bool:
	if _assembly.size() <= 1:
		return false
	return _assembly[_assembly.size() - 1].get("model") in _session_added


# ─── Leaving: always ask first ────────────────────────────────────────────

## B / Esc / Cancel: ask "leave and lose all progress?" before closing.
func _ask_leave() -> void:
	if _leave_popup != null and is_instance_valid(_leave_popup):
		return
	var dim := ColorRect.new()
	dim.name = "LeavePopup"
	dim.set_meta("pad_ui_own_cursor", true)   # A / D-pad drive its buttons, no pointer
	dim.color = Color(0, 0, 0, 0.6)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	_leave_popup = dim
	var center := CenterContainer.new()
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	dim.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	var t := Label.new()
	t.text = "Leave the parts builder?"
	t.add_theme_font_size_override("font_size", 20)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var msg := Label.new()
	var n: int = _session_added.size()
	msg.text = ("You'll lose all progress — the %d part%s you placed won't be built (they go back to your inventory)." % [n, "" if n == 1 else "s"]) \
		if n > 0 else "Nothing has been built yet."
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(msg)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var stay := Button.new()
	stay.name = "KeepBuilding"
	stay.text = "Keep building  (B)" if _pad_active() else "Keep building  (Esc)"
	stay.custom_minimum_size = Vector2(170, 44)
	stay.pressed.connect(_close_leave_popup)
	row.add_child(stay)
	var leave := Button.new()
	leave.name = "LeaveYes"
	leave.text = "Yes, leave  (A)" if _pad_active() else "Yes, leave"
	leave.custom_minimum_size = Vector2(170, 44)
	leave.add_theme_color_override("font_color", Color(1.0, 0.6, 0.5))
	leave.pressed.connect(_leave_confirmed)
	row.add_child(leave)
	stay.call_deferred("grab_focus")   # safe default: staying


func _close_leave_popup() -> void:
	if _leave_popup != null and is_instance_valid(_leave_popup):
		_leave_popup.queue_free()
	_leave_popup = null


## Player said yes: put every part placed this session back, then close.
func _leave_confirmed() -> void:
	_close_leave_popup()
	_cancel_preview()
	while _can_undo():
		_on_undo()
	_close()

# --- Confirm / Cancel ---

func _on_confirm() -> void:
	# A part still showing as a green ghost counts — place it rather than lose it.
	if _has_preview():
		_confirm_preview()

	# Build connection graph by walking the 3D assembly tree (BFS from vessel stub)
	var graph: Array = []  # Each: {part_key, parent_graph_idx, parent_port_idx}
	var vessel_stub_model = _assembly[0]["model"]

	# BFS traversal
	var bfs_queue: Array = [{"model": vessel_stub_model, "graph_idx": -1}]
	var visited: Dictionary = {vessel_stub_model.get_instance_id(): true}

	while bfs_queue.size() > 0:
		var current = bfs_queue.pop_front()
		var model = current["model"]
		var parent_graph_idx = current["graph_idx"]

		# Check each port indicator for connections to other models
		for child in model.get_children():
			if not (child is PortIndicator3D):
				continue
			if child.connected_model == null:
				continue
			var connected_model = child.connected_model
			if visited.has(connected_model.get_instance_id()):
				continue
			visited[connected_model.get_instance_id()] = true

			# Find the part_key for this connected model
			var part_key := ""
			for entry in _assembly:
				if entry["model"] == connected_model:
					part_key = entry["part_key"]
					break
			if part_key == "" or part_key == "_vessel_stub":
				continue

			var entry_idx = graph.size()
			graph.append({
				"part_key": part_key,
				"parent_graph_idx": parent_graph_idx,  # -1 = connects to vessel
				"parent_port_idx": child.port_index,   # which port on the parent
				"child_port_idx": int(connected_model.get_meta("mate_port_index", 0)),  # which port on the child mates
				"spin_rad": float(connected_model.get_meta("spin_rad", 0.0)),
				"spin_default": float(connected_model.get_meta("spin_default", 0.0)),
			})

			bfs_queue.append({"model": connected_model, "graph_idx": entry_idx})

	build_confirmed.emit(graph)

	# Spawn ConnectablePart nodes in the 2D world
	_spawn_in_world(graph)

	_close()

func _spawn_in_world(graph: Array) -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return

	# -- Find the anchor point: the source vessel's selected valve --
	var anchor_pos := Vector2(400, 300)
	var anchor_valve: TankValve = null
	if source_vessel and is_instance_valid(source_vessel):
		# Look for an existing valve matching source_valve_id
		anchor_valve = _find_or_create_vessel_valve(source_vessel, source_valve_id)
		if anchor_valve:
			anchor_pos = anchor_valve.global_position
		else:
			# Fallback: offset below tank center
			anchor_pos = source_vessel.global_position + Vector2(0, 40)

	# -- Create all part nodes first (but don't position yet) --
	var part_nodes: Array = []
	for data in graph:
		var part_def = PartsDatabase.get_part_by_key(data["part_key"])
		if part_def == null:
			part_nodes.append(null)
			continue
		var part_node: ConnectablePart = _create_connectable_part(part_def)
		part_nodes.append(part_node)

	# -- Position each part by chaining port-to-port --
	for i in range(graph.size()):
		var data = graph[i]
		var node: ConnectablePart = part_nodes[i]
		if node == null:
			continue

		# A T is laid out so the end you connected by FACES the tank / part it
		# mates (it used to always spawn branch-down, so it sat on the wrong side
		# and looked flipped — user 12-18). The Turn picks which way the other two
		# ends go. Set before add_child: ports are built in _ready.
		if node is TFitting:
			(node as TFitting).orientation = TFitting.orientation_facing(
				int(data.get("child_port_idx", 0)), -_outward_dir(data, part_nodes, anchor_pos),
				_turn_pick(data))

		# Add to scene first so _ready fires and ports array gets initialized
		scene.add_child(node)

		var port_positions = node._get_port_positions()
		if port_positions.is_empty():
			node.global_position = anchor_pos
			continue

		var parent_idx: int = data["parent_graph_idx"]
		var parent_port: int = data["parent_port_idx"]
		var child_port: int = int(data.get("child_port_idx", 0))
		var cp: int = clampi(child_port, 0, port_positions.size() - 1)

		if parent_idx < 0:
			# First part - connects to the vessel valve (via its mate port)
			node.global_position = anchor_pos - port_positions[cp]
		else:
			# Connect to a parent part
			var parent_node: ConnectablePart = part_nodes[parent_idx]
			if parent_node == null:
				node.global_position = anchor_pos
				continue

			var parent_ports = parent_node._get_port_positions()
			if parent_port >= 0 and parent_port < parent_ports.size():
				var parent_port_world = parent_node.global_position + parent_ports[parent_port]
				node.global_position = parent_port_world - port_positions[cp]
			else:
				node.global_position = anchor_pos

		print("[PartsBuilder3D] Spawned %s at %s" % [data["part_key"], str(node.global_position)])

	# -- Register part-to-part connections --
	# Deferred so all ports are initialized by _ready
	call_deferred("_connect_spawned_parts", graph, part_nodes)

## Which way the line LEAVES the thing a part mates to (2D world): away from the
## tank's middle through its valve, or out along the parent part's port.
func _outward_dir(data: Dictionary, part_nodes: Array, anchor_pos: Vector2) -> Vector2:
	var parent_idx: int = int(data.get("parent_graph_idx", -1))
	if parent_idx < 0:
		if source_vessel != null and is_instance_valid(source_vessel):
			var d: Vector2 = anchor_pos - (source_vessel as Node2D).global_position
			if d.length() > 0.5:
				return d
		return Vector2.DOWN                           # tank valves are on the bottom
	var parent = part_nodes[parent_idx] if parent_idx < part_nodes.size() else null
	if parent != null and is_instance_valid(parent):
		var pp: Array = parent._get_port_positions()
		var pi: int = int(data.get("parent_port_idx", 0))
		if pi >= 0 and pi < pp.size() and (pp[pi] as Vector2).length() > 0.01:
			return pp[pi]
	return Vector2.DOWN

## Which of a T's two layouts (for the end it hangs by) to use in the world.
## Hung by A or by C: the default side. Hung by B: the OTHER side, so A and B
## don't come out identical. Spinning it a half turn in the builder (Q / E or
## drag) swaps the side.
static func _turn_pick(data: Dictionary) -> int:
	var spin: float = float(data.get("spin_rad", 0.0)) - float(data.get("spin_default", 0.0))
	var half: int = int(round(fposmod(spin, TAU) / PI)) % 2
	var by_b: int = 1 if int(data.get("child_port_idx", 0)) == 1 else 0
	return (half + by_b) % 2

## After all parts are in the scene and _ready has fired, register connections.
func _connect_spawned_parts(graph: Array, part_nodes: Array) -> void:
	for i in range(graph.size()):
		var data = graph[i]
		var node: ConnectablePart = part_nodes[i]
		if node == null or not is_instance_valid(node):
			continue

		var parent_idx: int = data["parent_graph_idx"]
		var parent_port: int = data["parent_port_idx"]

		if parent_idx < 0:
			# First part in chain - register its connection to the vessel valve
			if source_vessel and is_instance_valid(source_vessel):
				# The port that actually mates the tank — for a T / cross hung
				# by its branch that's NOT port 0 (using port 0 stole the port the
				# next part plugs into, silently breaking the pathway).
				_register_vessel_to_part_connection(node, int(data.get("child_port_idx", 0)))
				# Store a direct reference so pathway tracing works even if
				# HoseSystem registrations are lost (e.g. after save/load)
				node.set_meta("attached_to", source_vessel)
				node.set_meta("attached_valve_id", source_valve_id)
			continue

		var parent_node: ConnectablePart = part_nodes[parent_idx]
		if parent_node == null or not is_instance_valid(parent_node):
			continue

		# Connect this part's mate port to the parent's connecting port
		var child_port: int = int(data.get("child_port_idx", 0))
		node.connect_port(child_port, parent_node, parent_port)
		print("[PartsBuilder3D] Connected %s port %d -> %s port %d" % [
			node.part_key, child_port, parent_node.part_key, parent_port])

	# -- Auto-start hose drag if the last part is a brew_hose --
	_auto_start_brew_hose_drag(graph, part_nodes)

func _create_connectable_part(part_def: PartsDatabase.PartDef) -> ConnectablePart:
	match part_def.part_type:
		PartsDatabase.PartType.T_FITTING:
			var node = TFitting.new()
			node.name = "TFitting_%d" % randi()
			return node
		PartsDatabase.PartType.SIGHT_GLASS:
			var node = SightGlassPart.new()
			node.name = "SightGlass_%d" % randi()
			return node
		PartsDatabase.PartType.ELBOW_90:
			var node = ElbowPart.new()
			node.name = "Elbow_%d" % randi()
			return node
		PartsDatabase.PartType.KEG_COUPLER:
			var node = KegCoupler.new()
			node.name = "KegCoupler_%d" % randi()
			return node
		PartsDatabase.PartType.BARREL_BULLDOG:
			var node = BarrelBulldog.new()
			node.name = "BarrelBulldog_%d" % randi()
			return node
		PartsDatabase.PartType.BUTTERFLY_VALVE:
			var node = InlineValve.new()
			node.name = "InlineValve_%d" % randi()
			return node
		PartsDatabase.PartType.BREW_HOSE:
			var node = ConnectablePart.new()
			node.part_key = "brew_hose"
			node.name = "BrewHose_%d" % randi()
			return node
		PartsDatabase.PartType.DRAIN_HOSE:
			var node = DrainHosePart.new()
			node.name = "DrainHose_%d" % randi()
			return node
		PartsDatabase.PartType.CROSS_FITTING:
			var node = CrossFitting.new()
			node.name = "CrossFitting_%d" % randi()
			return node
		PartsDatabase.PartType.PIPE_3FT, PartsDatabase.PartType.PIPE_6FT, PartsDatabase.PartType.PIPE_9FT:
			var node = PipePart.new()
			node.part_key = part_def.inventory_key
			node.name = "Pipe_%s_%d" % [part_def.inventory_key, randi()]
			return node
		PartsDatabase.PartType.MANIFOLD_4:
			var node = ManifoldPart.new()
			node.part_key = part_def.inventory_key
			node.name = "Manifold_%s_%d" % [part_def.inventory_key, randi()]
			return node
	return null

## Register the first part in the chain with HoseSystem so it's linked
## to the vessel's valve port. This makes pathway tracing work for
## yeast harvest, flow visualization, etc.
func _register_vessel_to_part_connection(part_node: ConnectablePart, mate_port: int = 0) -> void:
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return
	var hs = hs_nodes[0]

	# Get or determine the vessel type
	var vessel_type: String = "fermentor"
	if source_vessel.has_method("tap"):
		vessel_type = "bright_tank"
	elif source_vessel is Vessel:
		vessel_type = "vessel"

	# Register a port for the vessel valve (if not already registered)
	var valve = _find_or_create_vessel_valve(source_vessel, source_valve_id)
	var valve_pos: Vector2 = valve.global_position if valve else source_vessel.global_position
	var vessel_port_id = hs.register_port(
		source_vessel, vessel_type, source_valve_id, valve_pos
	)

	# The part's OWN registered port for the end that mates the tank
	var mp: int = clampi(mate_port, 0, maxi(part_node.ports.size() - 1, 0))
	var part_port_id: String = str(part_node.ports[mp].get("port_id", "")) if mp < part_node.ports.size() else ""
	if part_port_id == "" or not hs.ports.has(part_port_id):
		var part_ports = part_node._get_port_positions()
		var part_port_pos: Vector2 = part_node.global_position
		if mp < part_ports.size():
			part_port_pos = part_node.global_position + part_ports[mp]
		part_port_id = hs.register_port(part_node, "part_%s" % part_node.part_key, "port_%d" % mp, part_port_pos)

	# Connect them
	if hs.connect_hose(vessel_port_id, part_port_id) and mp < part_node.ports.size():
		part_node.ports[mp]["is_occupied"] = true
	print("[PartsBuilder3D] Registered HoseSystem link: %s (%s) -> %s port %d" % [
		source_vessel.name, source_valve_id, part_node.part_key, mp])

## Find an existing TankValve for the given valve_id on the vessel,
## or create one at the correct position.
func _find_or_create_vessel_valve(vessel: Node, valve_id: String) -> TankValve:
	# Check for existing valve with this ID
	for child in vessel.get_children():
		if child is TankValve and child.valve_id == valve_id:
			return child

	# Also check common names
	var name_map := {
		"bottom_cone": "FrontValve",
		"racking_arm": "Valve_racking_arm",
	}
	if name_map.has(valve_id):
		var found = vessel.get_node_or_null(name_map[valve_id])
		if found and found is TankValve:
			return found

	# Create a new valve at the appropriate offset
	var new_valve = TankValve.new()
	new_valve.name = "Valve_%s" % valve_id
	new_valve.valve_id = valve_id
	new_valve.valve_size = 14.0
	match valve_id:
		"bottom_cone":
			new_valve.valve_offset = Vector2(0, 44)
		"racking_arm":
			new_valve.valve_offset = Vector2(28, 10)
		"blow_off":
			new_valve.valve_offset = Vector2(28, -10)
		"cip_sprayball":
			new_valve.valve_offset = Vector2(-28, -10)
		_:
			new_valve.valve_offset = Vector2(0, 40)
	vessel.add_child(new_valve)
	return new_valve

## If the last part in the chain is a brew_hose, auto-start a HoseDrag
## from its open (unconnected) port so the player can walk to a vessel.
func _auto_start_brew_hose_drag(graph: Array, part_nodes: Array) -> void:
	if part_nodes.is_empty():
		return

	# Find the last brew_hose in the chain that has an open port
	for i in range(graph.size() - 1, -1, -1):
		var data = graph[i]
		var node: ConnectablePart = part_nodes[i]
		if node == null or not is_instance_valid(node):
			continue
		if data["part_key"] != "brew_hose":
			continue

		# Find the first open (unoccupied) port on this brew_hose
		var open_port_idx: int = -1
		for p in range(node.ports.size()):
			if not node.ports[p]["is_occupied"]:
				open_port_idx = p
				break

		if open_port_idx < 0:
			continue  # All ports occupied, skip

		# Start a hose drag from this port using the ConnectablePart API.
		# HoseDrag is NOT an autoload — it's instantiated per-drag.
		# We use call_deferred so the drag starts AFTER the builder UI
		# has fully closed and the game is unpaused.
		print("[PartsBuilder3D] Auto-starting hose drag from brew_hose open port %d" % open_port_idx)
		node.call_deferred("start_hose_drag_from_port", open_port_idx)
		return  # Only start one drag

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	build_cancelled.emit()
	queue_free()

func _get_port_positions(part_def) -> Array:
	# Return an array of Vector3 positions for each port on this part type
	var positions: Array = []
	var port_count: int = part_def.port_count if part_def else 2
	var spacing := 0.15  # distance between ports

	if port_count == 1:
		positions.append(Vector3.ZERO)
	elif port_count == 2:
		positions.append(Vector3(-spacing, 0, 0))
		positions.append(Vector3(spacing, 0, 0))
	elif port_count == 3:
		# T-fitting layout
		positions.append(Vector3(-spacing, 0, 0))
		positions.append(Vector3(spacing, 0, 0))
		positions.append(Vector3(0, spacing, 0))
	elif port_count == 4:
		# Cross-fitting layout
		positions.append(Vector3(-spacing, 0, 0))
		positions.append(Vector3(spacing, 0, 0))
		positions.append(Vector3(0, 0, -spacing))
		positions.append(Vector3(0, 0, spacing))
	else:
		# Distribute evenly in a circle
		for i in range(port_count):
			var angle = (float(i) / port_count) * TAU
			positions.append(Vector3(cos(angle) * spacing, 0, sin(angle) * spacing))
	return positions
