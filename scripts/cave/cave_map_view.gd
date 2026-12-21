# cave_map_view.gd — rotatable 3D "cube" map of the cave volume.
#
# The cave is one shared 3D (col,row,depth) volume explored via two 2D
# slices (see cave_dig_controller.gd's Front/Side view). This overlay shows
# that whole volume as a translucent box, with the player's live position,
# facing, which slice they're currently looking at, and every pipe run
# they've built, so the two 2D views can be understood as cuts through one
# real cube instead of two disjoint screens. Mirrors
# scripts/ui/parts_builder_3d.gd's SubViewport + Camera3D + click-drag-orbit
# pattern — that script already proves this exact CanvasLayer-embeds-a-3D-
# scene approach works in this otherwise fully-2D game.
#
# A persistent bottom-left HUD widget, not a modal popup: created ONCE by
# cave_dig_controller.gd in _ready() and left in the tree for the whole cave
# visit — Tab just flips .visible (see CaveDigController._try_toggle_cave_map).
# This means camera orbit angle/zoom persist across show/hide, and the pipe
# network only needs rebuilding when CaveState.cell_changed actually fires,
# not every frame.
extends CanvasLayer
class_name CaveMapView

const WIDGET_SIZE := Vector2(240, 200)
const WIDGET_MARGIN := 16.0
const FULLSCREEN_MARGIN := 20.0
const PALETTE_WIDTH := 260.0

## "View switch focus" — a quick zoom-in-and-spin played on THIS widget
## whenever CaveDigController toggles Front/Side view (see
## begin_view_switch_focus()/end_view_switch_focus()), so the player sees the
## cube itself swing around to the new slice instead of the 2D world just
## instantly popping to a different axis. Grows from the same home corner
## (not re-centered) to keep the anchor math simple — see cave_dig_controller
## for the matching VIEW_TRANSITION_FADE_SEC that dims the world behind it.
const FOCUS_SIZE := Vector2(680, 540)
const FOCUS_ZOOM_SEC := 0.45
const FOCUS_SPIN_DEGREES := 150.0
## How much closer the camera pulls in during the focus beat — multiplies
## whatever _cam_distance the player was already at, clamped to the same
## 0.6 floor the scroll-zoom uses, so "zoom in" reads as an actual camera
## dolly-in, not just the widget's on-screen footprint growing.
const FOCUS_DISTANCE_FACTOR := 0.5
## Terrain (grey/cavern cube) opacity — full while just glancing at the
## small corner map, faded WAY down in the full-screen builder so the dug
## pathway doesn't hide the port markers/pipes/ghost preview inside it.
const TERRAIN_ALPHA_NORMAL := 1.0
const TERRAIN_ALPHA_BUILDER := 0.18

## Small shape-icon preview shown above the palette list, answering "what
## does this part actually look like" before a player spends materials on
## it, PLUS a rotatable preview (rotation_steps, 0-3 = 0/90/180/270 degrees)
## so a player can see how an Elbow/T-Junction would bend/branch before
## placing it. Purely cosmetic — CaveState's actual connectivity is still
## pure grid adjacency (a placed part always auto-connects to whichever
## neighbors are ALSO piped, regardless of what rotation was previewed here);
## this only removes the guesswork of picturing it ahead of time.
class PipePartPreview extends Control:
	var part: int = -1   # -1 = nothing picked yet
	var rotation_steps: int = 0   # 0-3, each step = 90 degrees
	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var cx: float = w / 2.0
		var cy: float = h / 2.0
		var pad: float = 10.0
		var col := Color(0.85, 0.85, 0.85)
		var thick := 4.0
		if part < 0:
			return
		draw_set_transform(Vector2(cx, cy), deg_to_rad(rotation_steps * 90.0), Vector2.ONE)
		var left := Vector2(pad - cx, 0)
		var right := Vector2(w - pad - cx, 0)
		var center := Vector2.ZERO
		var down := Vector2(0, h - pad - cy)
		var up := Vector2(0, pad - cy)
		match part:
			0, 5, 6:   # Straight (bulk runs are just N straights back-to-back)
				draw_line(left, right, col, thick)
			4:   # Elbow — bends from one side down to the bottom
				draw_line(left, center, col, thick)
				draw_line(center, down, col, thick)
			1:   # T-Junction — through run plus one branch
				draw_line(left, right, col, thick)
				draw_line(center, down, col, thick)
			2:   # Cross-Junction — through run plus branches both ways
				draw_line(left, right, col, thick)
				draw_line(up, down, col, thick)
			3:   # Valve — a through run with a gate symbol at the middle
				draw_line(left, right, col, thick)
				draw_rect(Rect2(-10, -10, 20, 20), Color(0.8, 0.25, 0.2), false, 2.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Set by cave_dig_controller.gd before add_child().
var controller: Node = null

var _scene_root: Node3D
var _camera: Camera3D
var _camera_pivot: Node3D
var _sub_viewport: SubViewport
var _sub_viewport_container: SubViewportContainer

# ─── Full-screen interactive pipe builder mode ────────────────────────────
# Triggered by CaveDigController._try_toggle_pipe_builder() (B key). Turns
# this SAME widget from a passive bottom-left reference into a full-screen,
# click-driven builder — "connect pipes like the brewery's tank parts mode,"
# but placement stays constrained to cells the player has actually dug and
# beamed (CaveCellIndicator3D markers only spawn on legal/piped cells).
var builder_mode_active: bool = false
var _panel: PanelContainer
var _title_label: Label
var _content_hbox: HBoxContainer
var _palette_panel: PanelContainer
var _palette_list_vbox: VBoxContainer
var _builder_status_label: Label
var _part_preview: PipePartPreview
var _part_preview_label: Label
var _cell_indicators: Dictionary = {}   # "cell|dir" String key -> CaveCellIndicator3D (several markers can share a cell)
## -1 = nothing picked; 0-4 = CaveState.PipePartType; 5/6 = bulk 3-run/5-run
## sentinels (never sent into CaveState directly — a bulk run always
## resolves to N ordinary STRAIGHT placements).
var _pending_builder_part: int = -1
## {} = no open end currently picked as the source for the next attachment;
## else {"cell": Vector3i, "dir": Vector3i} — the literal "end of a part"
## the player clicked, per the port-graph click flow (select -> pick part ->
## rotate -> Place).
var _selected_source: Dictionary = {}
## {} = not editing; else {"cell": Vector3i} — an already-placed non-valve
## part the player clicked to swap for a different one at the SAME cell.
## Mutually exclusive with _selected_source (picking one clears the other).
var _editing_cell: Dictionary = {}
var _ghost_visuals: Array = []   # translucent preview stubs for the pending placement

const BUILDER_PALETTE: Array = [
	{ "part": 0, "item": "pipe", "label": "Straight", "n": 0 },
	{ "part": 4, "item": "cave_elbow", "label": "Elbow", "n": 0 },
	{ "part": 1, "item": "cave_t_fitting", "label": "T-Junction", "n": 0 },
	{ "part": 2, "item": "cave_cross_fitting", "label": "Cross-Junction", "n": 0 },
	{ "part": 3, "item": "cave_valve", "label": "Valve", "n": 0 },
	{ "part": 5, "item": "cave_pipe_3", "label": "Straight Run (3)", "n": 3 },
	{ "part": 6, "item": "cave_pipe_5", "label": "Straight Run (5)", "n": 5 },
]

var _volume_box: MeshInstance3D
var _slice_plane: MeshInstance3D
var _level_sphere_visuals: Array = []   # translucent spheres at each CaveState.LEVEL_RADII threshold
var _player_marker: MeshInstance3D
var _facing_arrow: MeshInstance3D
var _pipe_visuals: Array = []   # MeshInstance3D segments, rebuilt on CaveState.cell_changed
var _flow_arrows: Array = []    # directional flow arrows along each pipe segment
var _loop_highlights: Array = []  # tanks + pipe segments of the selected cellar loop
var _legend_panel: PanelContainer
var _loop_panel: PanelContainer
var _loop_list_vbox: VBoxContainer
var _pending_pipe_role: String = ""
var _valve_panel: PanelContainer   # percent-valve slider (user 12-21), builder mode only
var _valve_cell: Vector3i = Vector3i(-99999, -99999, -99999)
var _valve_slider: HSlider
var _valve_title: Label
var _valve_readout: Label
# Yeast-vent route picker (user 12-21): a planned auto-pipe route to one cavern.
const _ROUTE_NONE := Vector3i(-99999, -99999, -99999)
var _route_cid: int = -1
var _route_waypoints: Array = []
var _route_branch: Vector3i = _ROUTE_NONE
var _route_plan: Dictionary = {}
var _route_panel: PanelContainer
var _route_title: Label
var _route_info: Label
var _route_mat_ok: StandardMaterial3D
var _route_mat_short: StandardMaterial3D
var _grey_visuals: Array = []    # cleared-rock cubes (player-dug, non-cavern)
var _cavern_visuals: Array = []  # discovered Wild Yeast Cavern cubes
var _beam_visuals: Array = []    # placed boards/beams — thin planks near the cell ceiling
var _hint_visuals: Array = []    # dim "something's here" markers for undiscovered caverns near pipe
var _entrance_hint_visuals: Array = []   # bright pinpoint markers at a hinted cavern's actual entrance cell
var _cavern_labels: Array = []   # Label3D flavor names over discovered caverns, builder mode only
var _path_visuals: Array = []    # suggested-route markers/segments to the active cavern, builder mode only
var _exit_path_visuals_3d: Array = []   # "way back to the exit" markers/segments, mirrors the controller's own toggle
var _spring_visuals: Array = []  # limestone spring + old iron pipe + back exit (once CaveState.spring_found())
var _spring_mat: StandardMaterial3D
var _old_pipe_mat: StandardMaterial3D
var _back_exit_mat: StandardMaterial3D
var _grey_mesh: BoxMesh
var _grey_mat: StandardMaterial3D
var _cavern_mesh: BoxMesh
var _cavern_mat: StandardMaterial3D
var _beam_mesh: BoxMesh
var _beam_mat: StandardMaterial3D
var _hint_mesh: BoxMesh
var _hint_mat: StandardMaterial3D
var _entrance_hint_mesh: SphereMesh
var _entrance_hint_mat: StandardMaterial3D
var _path_point_mesh: SphereMesh
var _path_mat: StandardMaterial3D
var _exit_path_mat: StandardMaterial3D

## Camera orbit state — same shape as PartsBuilder3D's, driven by left-click
## drag STARTED inside the widget's own rect (this is a corner HUD element
## now, not a full-screen modal, so a drag anywhere on screen must NOT
## hijack it).
var _is_orbiting: bool = false
var _cam_yaw: float = 0.0
var _cam_pitch: float = -25.0
var _cam_distance: float = 1.8
## Smooth zoom target — camera distance lerps toward this so scroll/bumper
## zoom eases instead of jumping. Builder mode uses the closer BUILDER bounds.
var _cam_distance_target: float = 1.8

## View-switch focus beat state (see FOCUS_* consts above).
var _view_switch_focus_active: bool = false
var _pre_focus_yaw: float = 0.0
var _pre_focus_distance: float = 0.0
var _focus_was_visible: bool = true

## Pan state — middle-mouse-drag translates the orbit target around the
## volume (both here and in builder mode; middle button is free in both
## since orbit already uses left/right respectively). Kept separate from
## orbit so a player can freely reposition the view instead of only ever
## spinning around the volume's center.
var _is_panning: bool = false
var _cam_target: Vector3 = Vector3.ZERO
const PAN_TARGET_BOUND := 0.8

func _ready() -> void:
	layer = 91
	# Builder mode pauses via MenuStack (get_tree().paused = true) — without
	# an override this whole widget (buttons, camera-orbit drag, the
	# CaveCellIndicator3D Area3D clicks) would freeze the instant it opens.
	# Must be ALWAYS, not WHEN_PAUSED: this widget also needs to keep
	# orbiting via left-click-drag during ordinary (unpaused) gameplay as
	# the small corner map, and WHEN_PAUSED only processes/receives input
	# while the tree IS paused — it would go dead the rest of the time.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	var cs = get_node_or_null("/root/CaveState")
	if cs and not cs.cell_changed.is_connected(_on_cell_changed):
		cs.cell_changed.connect(_on_cell_changed)
	_rebuild_pipe_visuals()
	_rebuild_terrain_visuals()
	_rebuild_beam_visuals()

func _on_cell_changed(_col: int, _row: int, _depth: int) -> void:
	_rebuild_pipe_visuals()
	_rebuild_terrain_visuals()
	_rebuild_beam_visuals()
	if builder_mode_active:
		_rebuild_cell_indicators()
		_populate_palette()

## Cavern discovery doesn't fire CaveState.cell_changed (it only flips an
## internal flag), so cave_dig_controller.gd calls this directly right after
## a new find instead.
func refresh_terrain() -> void:
	_rebuild_terrain_visuals()

## Called directly by cave_dig_controller.gd whenever its own "show me the
## way back to the exit" (M) toggle or cached route changes — this is
## player-UI state on the controller, not a CaveState mutation, so it
## doesn't come through cell_changed like everything else this widget
## reacts to. Works in BOTH the small corner widget and builder mode
## (unlike the pipe-route suggestion, this is a general navigation aid, not
## specifically about building pipes).
func refresh_exit_path() -> void:
	for m in _exit_path_visuals_3d:
		if is_instance_valid(m):
			m.queue_free()
	_exit_path_visuals_3d.clear()
	if controller == null or _scene_root == null:
		return
	if not bool(controller.get("_showing_exit_path")):
		return
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var path: Array = controller.get("_exit_path_cells")
	if path.size() < 2:
		return
	for i in range(path.size()):
		var cell: Vector3i = path[i]
		var mi := MeshInstance3D.new()
		mi.mesh = _path_point_mesh
		mi.material_override = _exit_path_mat
		mi.position = _normalized(cell, cs)
		_scene_root.add_child(mi)
		_exit_path_visuals_3d.append(mi)
		if i > 0:
			_exit_path_visuals_3d.append(_make_path_segment(_normalized(path[i - 1], cs), _normalized(cell, cs), _exit_path_mat))

## Called by CaveDigController._switch_view() right before flipping the
## actual view data. Zooms this widget up from its small corner and starts
## swinging the camera around the box — grown big enough, and far enough
## into the swing, that the player is looking at (and clearly reading) the
## cube spin rather than the small idle corner map. Returns once that first
## half is done, which is the caller's cue that it's safe to flip the view:
## the slice plane needs no extra handling here, it already re-reads
## controller.current_view_info() every frame in _process().
func begin_view_switch_focus() -> void:
	if _view_switch_focus_active:
		return
	_view_switch_focus_active = true
	_focus_was_visible = visible
	visible = true
	_pre_focus_yaw = _cam_yaw
	_pre_focus_distance = _cam_distance
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_panel, "offset_right", WIDGET_MARGIN + FOCUS_SIZE.x, FOCUS_ZOOM_SEC)
	tw.tween_property(_panel, "offset_top", -(FOCUS_SIZE.y + WIDGET_MARGIN + 20.0), FOCUS_ZOOM_SEC)
	tw.tween_property(self, "_cam_yaw", _pre_focus_yaw + FOCUS_SPIN_DEGREES * 0.5, FOCUS_ZOOM_SEC)
	tw.tween_property(self, "_cam_distance", maxf(_pre_focus_distance * FOCUS_DISTANCE_FACTOR, 0.6), FOCUS_ZOOM_SEC)
	await tw.finished

## Second half — finishes the swing (past the flip, so the player sees it
## settle onto the new slice) and shrinks the map back down to its normal
## corner size/visibility.
func end_view_switch_focus() -> void:
	if not _view_switch_focus_active:
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_panel, "offset_right", WIDGET_MARGIN + WIDGET_SIZE.x, FOCUS_ZOOM_SEC)
	tw.tween_property(_panel, "offset_top", -(WIDGET_SIZE.y + WIDGET_MARGIN + 20.0), FOCUS_ZOOM_SEC)
	tw.tween_property(self, "_cam_yaw", _pre_focus_yaw + FOCUS_SPIN_DEGREES, FOCUS_ZOOM_SEC)
	tw.tween_property(self, "_cam_distance", _pre_focus_distance, FOCUS_ZOOM_SEC)
	await tw.finished
	_cam_yaw = _pre_focus_yaw           # snap back exactly — avoid float drift over repeated switches
	_cam_distance = _pre_focus_distance
	_cam_distance_target = _pre_focus_distance
	_update_camera_position()
	visible = _focus_was_visible
	_view_switch_focus_active = false

# ─── UI shell — docked bottom-left ("southwest") by default, always in the
# tree while in the cave; enter_builder_mode()/exit_builder_mode() below
# re-anchor this SAME panel full-screen and toggle the palette instead of
# building a second widget ──────────────────────────────────────────────────
func _build_ui() -> void:
	_panel = PanelContainer.new()
	_dock_small()
	add_child(_panel)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 2)
	_panel.add_child(root_vbox)

	_title_label = Label.new()
	_title_label.text = "Cave Map"
	_title_label.add_theme_font_size_override("font_size", 12)
	_title_label.add_theme_color_override("font_color", Color(0.75, 0.8, 0.85))
	root_vbox.add_child(_title_label)

	_builder_status_label = Label.new()
	_builder_status_label.add_theme_font_size_override("font_size", 11)
	_builder_status_label.add_theme_color_override("font_color", Color(0.8, 0.75, 0.5))
	_builder_status_label.visible = false
	root_vbox.add_child(_builder_status_label)

	_content_hbox = HBoxContainer.new()
	_content_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(_content_hbox)

	_sub_viewport_container = SubViewportContainer.new()
	_sub_viewport_container.custom_minimum_size = WIDGET_SIZE
	_sub_viewport_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sub_viewport_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sub_viewport_container.stretch = true
	_sub_viewport_container.mouse_filter = Control.MOUSE_FILTER_PASS
	_content_hbox.add_child(_sub_viewport_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.size = Vector2i(int(WIDGET_SIZE.x), int(WIDGET_SIZE.y))
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sub_viewport.transparent_bg = false
	_sub_viewport.own_world_3d = true
	_sub_viewport.physics_object_picking = true   # required for CaveCellIndicator3D's Area3D clicks
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.05, 0.07)
	env.ambient_light_color = Color(0.3, 0.3, 0.35)
	env.ambient_light_energy = 0.4
	var world := World3D.new()
	world.environment = env
	_sub_viewport.world_3d = world
	_sub_viewport_container.add_child(_sub_viewport)

	_build_builder_palette()
	_build_legend_panel()
	_build_loop_panel()

	_build_3d_scene()

## Small bottom-left ("southwest") dock — the default, non-builder anchor.
func _dock_small() -> void:
	_panel.anchor_left = 0.0; _panel.anchor_right = 0.0
	_panel.anchor_top = 1.0;  _panel.anchor_bottom = 1.0
	_panel.offset_left = WIDGET_MARGIN
	_panel.offset_right = WIDGET_MARGIN + WIDGET_SIZE.x
	_panel.offset_bottom = -WIDGET_MARGIN
	_panel.offset_top = -(WIDGET_SIZE.y + WIDGET_MARGIN + 20.0)

## Full-screen anchor, used only while builder_mode_active.
func _dock_fullscreen() -> void:
	_panel.anchor_left = 0.0; _panel.anchor_right = 1.0
	_panel.anchor_top = 0.0;  _panel.anchor_bottom = 1.0
	_panel.offset_left = FULLSCREEN_MARGIN
	_panel.offset_right = -FULLSCREEN_MARGIN
	_panel.offset_top = FULLSCREEN_MARGIN
	_panel.offset_bottom = -FULLSCREEN_MARGIN

# ─── Builder palette — mirrors PartsBuilder3D._populate_palette()'s exact
# button-list-with-counts pattern. Built once as a skeleton (hidden), the
# button list itself is rebuilt by _populate_palette() each time it's shown
# and after every pick/placement so item counts stay live. ─────────────────
func _build_builder_palette() -> void:
	_palette_panel = PanelContainer.new()
	_palette_panel.custom_minimum_size = Vector2(PALETTE_WIDTH, 0)
	_palette_panel.visible = false
	_content_hbox.add_child(_palette_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_palette_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Pipe Parts"
	title.add_theme_font_size_override("font_size", 15)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Click a glowing green END (the Cave Entrance Manifold counts as one) to select it — it turns white. Pick a part below, rotate if needed, then press Place. The new part's own unused ends light up green next, ready to continue. Right-drag to spin the view, middle-drag to pan it, scroll to zoom. Builder zoom goes way in so every valve and pipe role is readable."
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.6, 0.65, 0.7))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	_part_preview_label = Label.new()
	_part_preview_label.text = "Pick a part below to preview it here."
	_part_preview_label.add_theme_font_size_override("font_size", 11)
	_part_preview_label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	_part_preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_part_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_part_preview_label)

	_part_preview = PipePartPreview.new()
	_part_preview.custom_minimum_size = Vector2(0, 80)
	vbox.add_child(_part_preview)

	var rotate_hbox := HBoxContainer.new()
	rotate_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	rotate_hbox.add_theme_constant_override("separation", 8)
	vbox.add_child(rotate_hbox)
	var rotate_left_btn := Button.new()
	rotate_left_btn.text = "⟲ Rotate"
	rotate_left_btn.custom_minimum_size = Vector2(0, 30)
	rotate_left_btn.pressed.connect(func(): _rotate_part_preview(-1))
	rotate_hbox.add_child(rotate_left_btn)
	var rotate_right_btn := Button.new()
	rotate_right_btn.text = "Rotate ⟳"
	rotate_right_btn.custom_minimum_size = Vector2(0, 30)
	rotate_right_btn.pressed.connect(func(): _rotate_part_preview(1))
	rotate_hbox.add_child(rotate_right_btn)

	var orient_note := Label.new()
	orient_note.text = "Rotate sets exactly which direction the part connects — real, not just a preview."
	orient_note.add_theme_font_size_override("font_size", 9)
	orient_note.add_theme_color_override("font_color", Color(0.55, 0.6, 0.65))
	orient_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(orient_note)

	var confirm_hbox := HBoxContainer.new()
	confirm_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	confirm_hbox.add_theme_constant_override("separation", 8)
	vbox.add_child(confirm_hbox)
	var place_btn := Button.new()
	place_btn.text = "Place"
	place_btn.custom_minimum_size = Vector2(0, 34)
	place_btn.pressed.connect(func(): _on_place_pressed())
	confirm_hbox.add_child(place_btn)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 34)
	cancel_btn.pressed.connect(func(): _cancel_selection())
	confirm_hbox.add_child(cancel_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	_palette_list_vbox = VBoxContainer.new()
	_palette_list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(_palette_list_vbox)

	var recenter_btn := Button.new()
	recenter_btn.text = "Recenter View"
	recenter_btn.custom_minimum_size = Vector2(0, 32)
	recenter_btn.pressed.connect(func(): _recenter_camera())
	vbox.add_child(recenter_btn)

	var close_btn := Button.new()
	close_btn.text = "Close (B)"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func(): exit_builder_mode())
	vbox.add_child(close_btn)

func _populate_palette() -> void:
	for child in _palette_list_vbox.get_children():
		child.queue_free()
	var inv = get_node_or_null("/root/CraftingInventory")
	for entry in BUILDER_PALETTE:
		var count: int = inv.get_count(String(entry["item"])) if inv else 0
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 40)
		btn.text = "%s -- %d ready" % [String(entry["label"]), count]
		btn.disabled = count <= 0
		var is_current: bool = _pending_builder_part == int(entry["part"])
		btn.add_theme_color_override("font_color", Color(0.9, 0.85, 0.4) if is_current else Color(0.85, 0.85, 0.85))
		var captured_part: int = int(entry["part"])
		btn.pressed.connect(func(): _on_palette_button_pressed(captured_part))
		_palette_list_vbox.add_child(btn)
	_add_role_tag_buttons()

func _add_role_tag_buttons() -> void:
	var cap := Label.new()
	cap.text = "Pipe role tag"
	cap.add_theme_font_size_override("font_size", 12)
	_palette_list_vbox.add_child(cap)
	for role in CavePipeRoles.ROLES:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 28)
		btn.text = "%s  [%s]" % [CavePipeRoles.label_for_role(role), CavePipeRoles.badge_for_role(role)]
		btn.add_theme_color_override("font_color", CavePipeRoles.color_for_role(role))
		var captured: String = role
		btn.pressed.connect(func():
			_pending_pipe_role = captured
			if _builder_status_label:
				_builder_status_label.text = "Next pipe tagged %s." % CavePipeRoles.label_for_role(captured)
				_builder_status_label.visible = true)
		_palette_list_vbox.add_child(btn)

func _on_palette_button_pressed(part: int) -> void:
	if not _has_pending_target():
		if _builder_status_label:
			_builder_status_label.text = "Click a green open end, or an amber part to edit it, first."
			_builder_status_label.visible = true
		return
	if _editing_cell.has("cell") and part >= 5:
		if _builder_status_label:
			_builder_status_label.text = "Bulk runs can't replace a single part — pick Straight/Elbow/T/Cross/Valve."
			_builder_status_label.visible = true
		return
	_pending_builder_part = part
	var label := "Straight"
	for entry in BUILDER_PALETTE:
		if int(entry["part"]) == part:
			label = String(entry["label"])
			break
	if _builder_status_label:
		var verb := "swap it in" if _editing_cell.has("cell") else "place it"
		_builder_status_label.text = "Pipe mode: %s — rotate if needed, then Place to %s." % [label, verb]
		_builder_status_label.visible = true
	if _part_preview:
		_part_preview.part = part
		_part_preview.rotation_steps = _default_rotation_for_pending(part)
		_part_preview.queue_redraw()
	if _part_preview_label:
		_part_preview_label.text = label
	_rebuild_ghost()
	_populate_palette()

## Which cell the pending part would actually occupy, given whichever
## context is active — an adjacent cell when attaching to an open end, or
## the same cell when editing an existing part in place.
func _target_cell_for_pending() -> Vector3i:
	if _editing_cell.has("cell"):
		return _editing_cell["cell"]
	if _selected_source.has("cell"):
		return _selected_source["cell"] + _selected_source["dir"]
	return Vector3i.ZERO

## Smart default for a freshly-picked part: since pipes can only ever go in
## already-dug cells, auto-orient Elbow/T/Cross to follow whichever
## direction is ACTUALLY tunneled out (CaveState.best_rotation_for) instead
## of always starting at option 0 — the player can still rotate to
## something else afterward (e.g. where two or more dug pathways meet and
## there's no single obviously-right guess). Straight/Valve/bulk runs have
## nothing to orient, so this is a no-op for them (always index 0).
func _default_rotation_for_pending(part: int) -> int:
	if part < 0 or part > 4:
		return 0
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return 0
	return cs.best_rotation_for(part, _mandatory_src_for_pending(), _target_cell_for_pending())

## True while either an open end (_selected_source) or an existing part
## (_editing_cell) is picked — the two contexts a part can be chosen for.
func _has_pending_target() -> bool:
	return _selected_source.has("cell") or _editing_cell.has("cell")

## The mandatory "src" direction fed into CaveState.port_options_for(),
## whichever context is active: attaching to an open end (src = back toward
## the source) or editing an existing part (src = one of its own CURRENT
## ports — arbitrarily but deterministically ports[0], so a same-shape swap
## like Straight<->Elbow<->Valve naturally keeps at least that one direction
## by default, and rotation still reaches every other valid orientation).
func _mandatory_src_for_pending() -> Vector3i:
	if _selected_source.has("cell"):
		return -_selected_source["dir"]
	if _editing_cell.has("cell"):
		var cs = get_node_or_null("/root/CaveState")
		if cs:
			var cell: Vector3i = _editing_cell["cell"]
			var ports: Array = cs.ports_at(cell.x, cell.y, cell.z)
			if not ports.is_empty():
				return ports[0]
	return Vector3i.ZERO

## Spins the palette's shape-icon preview AND the real 3D ghost by one
## option per step (wrapping within however many valid orientations that
## part/source combo actually has — 1 for Straight/Valve, 4 for Elbow/
## T-Junction, 2 for Cross-Junction; see CaveState.port_options_for). This
## is now FUNCTIONAL, not cosmetic — whichever option is showing when
## "Place" is pressed is exactly what gets wired.
func _rotate_part_preview(step: int) -> void:
	if _part_preview == null:
		return
	var max_options: int = _current_rotation_option_count()
	_part_preview.rotation_steps = posmod(_part_preview.rotation_steps + step, maxi(max_options, 1))
	_part_preview.queue_redraw()
	_rebuild_ghost()

func _current_rotation_option_count() -> int:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or not _has_pending_target() or _pending_builder_part < 0 or _pending_builder_part > 4:
		return 1
	return cs.port_options_for(_pending_builder_part, _mandatory_src_for_pending()).size()

# ─── Enter/exit builder mode ────────────────────────────────────────────────
func enter_builder_mode() -> void:
	if builder_mode_active:
		return
	builder_mode_active = true
	_dock_fullscreen()
	_palette_panel.visible = true
	_pending_builder_part = -1
	_selected_source = {}
	_editing_cell = {}
	if _builder_status_label:
		_builder_status_label.visible = false
	if _part_preview:
		_part_preview.part = -1
		_part_preview.rotation_steps = 0
		_part_preview.queue_redraw()
	if _part_preview_label:
		_part_preview_label.text = "Pick a part below to preview it here."
	_clear_ghost()
	_populate_palette()
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	visible = true
	_set_builder_visual_mode(true)
	_rebuild_cell_indicators()
	_rebuild_cavern_labels()
	_rebuild_path_highlight()
	_rebuild_pipe_visuals()
	_cam_distance_target = CavePipeRoles.clamp_builder_zoom(CavePipeRoles.BUILDER_ZOOM_DEFAULT)
	_cam_distance = CavePipeRoles.BUILDER_ZOOM_MIN + (CavePipeRoles.BUILDER_ZOOM_DEFAULT - CavePipeRoles.BUILDER_ZOOM_MIN)
	_update_camera_position()
	if _legend_panel:
		_legend_panel.visible = true
	if _loop_panel:
		_loop_panel.visible = true
		_refresh_loop_panel()

func exit_builder_mode() -> void:
	if not builder_mode_active:
		return
	builder_mode_active = false
	_dock_small()
	_palette_panel.visible = false
	if _builder_status_label:
		_builder_status_label.visible = false
	_is_orbiting = false
	_is_panning = false
	_selected_source = {}
	_editing_cell = {}
	close_valve_panel()
	_end_route_picker()
	_clear_ghost()
	_clear_cell_indicators()
	_set_builder_visual_mode(false)
	_rebuild_cavern_labels()
	_rebuild_path_highlight()
	_rebuild_pipe_visuals()
	_cam_distance_target = CavePipeRoles.clamp_map_zoom(_cam_distance)
	if _legend_panel:
		_legend_panel.visible = false
	if _loop_panel:
		_loop_panel.visible = false
	_clear_loop_highlights()
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

## Fades the opaque terrain cubes way down and hides the live player-position
## clutter (marker/facing-arrow/slice-plane) while the full-screen builder is
## open, so the dug pathway and its port markers/pipes/ghost preview are
## actually visible instead of buried under solid grey/green cubes. Restored
## on exit — the small corner map keeps its normal, fully-opaque look.
func _set_builder_visual_mode(active: bool) -> void:
	var alpha: float = TERRAIN_ALPHA_BUILDER if active else TERRAIN_ALPHA_NORMAL
	if _grey_mat:
		_grey_mat.albedo_color.a = alpha
	if _cavern_mat:
		_cavern_mat.albedo_color.a = alpha
	if _player_marker:
		_player_marker.visible = not active
	if _facing_arrow:
		_facing_arrow.visible = not active
	if _slice_plane:
		_slice_plane.visible = not active

# ─── 3D scene ────────────────────────────────────────────────────────────
func _build_3d_scene() -> void:
	_scene_root = Node3D.new()
	_sub_viewport.add_child(_scene_root)

	_camera_pivot = Node3D.new()
	_scene_root.add_child(_camera_pivot)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	_camera.near = 0.01
	_camera.far = 20.0
	_camera_pivot.add_child(_camera)
	_update_camera_position()

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-45, -30, 0)
	key_light.light_energy = 1.1
	key_light.shadow_enabled = false
	_scene_root.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(-20, 150, 0)
	fill_light.light_energy = 0.5
	fill_light.light_color = Color(0.8, 0.85, 1.0)
	fill_light.shadow_enabled = false
	_scene_root.add_child(fill_light)

	# Cave volume — a translucent box normalized per-axis into -0.5..0.5, NOT
	# true proportion (COLS=52 vs ROWS=14 vs DEPTH=16 would render an
	# unreadably thin slab otherwise) — this is a schematic map, not a
	# physical model.
	# PYRAMID (user 11-30): the mountain drawn as its real stepped-then-sloped
	# shape — the two small upper floors, then sloping out from Floor 1 to
	# the wide bottom floor (CaveState.floor_rect).
	_volume_box = MeshInstance3D.new()
	_volume_box.mesh = _build_pyramid_mesh()
	var box_mat := StandardMaterial3D.new()
	box_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box_mat.albedo_color = Color(0.35, 0.32, 0.30, 0.13)
	box_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_volume_box.material_override = box_mat
	_scene_root.add_child(_volume_box)

	# Slice plane — highlights where the currently-active 2D view sits inside
	# the whole volume; resized/repositioned every frame in _process().
	_slice_plane = MeshInstance3D.new()
	var plane_mesh := BoxMesh.new()
	_slice_plane.mesh = plane_mesh
	var plane_mat := StandardMaterial3D.new()
	plane_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plane_mat.albedo_color = Color(0.3, 0.6, 0.9, 0.35)
	plane_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_slice_plane.material_override = plane_mat
	_scene_root.add_child(_slice_plane)

	_rebuild_level_spheres()

	# Player marker — same blue as the player's 2D sprite.
	_player_marker = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.03
	sphere.height = 0.06
	_player_marker.mesh = sphere
	var marker_mat := StandardMaterial3D.new()
	marker_mat.albedo_color = Color(0.2, 0.6, 0.9)
	marker_mat.emission_enabled = true
	marker_mat.emission = Color(0.2, 0.6, 0.9)
	marker_mat.emission_energy_multiplier = 1.5
	_player_marker.material_override = marker_mat
	_scene_root.add_child(_player_marker)

	# Facing arrow — a small cone pointing at whichever cell E would dig
	# next (same offset cave_dig_controller's red triangle uses).
	_facing_arrow = MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.02
	cone.height = 0.06
	_facing_arrow.mesh = cone
	var arrow_mat := StandardMaterial3D.new()
	arrow_mat.albedo_color = Color(0.9, 0.15, 0.1)
	arrow_mat.emission_enabled = true
	arrow_mat.emission = Color(0.9, 0.15, 0.1)
	arrow_mat.emission_energy_multiplier = 1.2
	_facing_arrow.material_override = arrow_mat
	_scene_root.add_child(_facing_arrow)

	# Shared mesh/material per terrain color (grey = cleared rock, green =
	# discovered cavern) — one instance per revealed cell, cheap since
	# rebuilds only happen on an actual dig/discovery, not per-frame.
	var cs = get_node_or_null("/root/CaveState")
	var cell_size := Vector3(1.0 / 52.0, 1.0 / 14.0, 1.0 / 16.0)
	if cs:
		cell_size = Vector3(1.0 / float(cs.COLS), 1.0 / float(cs.ROWS), 1.0 / float(cs.DEPTH))
	cell_size *= 0.8

	_grey_mesh = BoxMesh.new()
	_grey_mesh.size = cell_size
	_grey_mat = StandardMaterial3D.new()
	_grey_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grey_mat.albedo_color = Color(0.55, 0.55, 0.55, TERRAIN_ALPHA_NORMAL)
	_grey_mat.emission_enabled = true
	_grey_mat.emission = Color(0.55, 0.55, 0.55)
	_grey_mat.emission_energy_multiplier = 0.3

	_cavern_mesh = BoxMesh.new()
	_cavern_mesh.size = cell_size
	_cavern_mat = StandardMaterial3D.new()
	_cavern_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cavern_mat.albedo_color = Color(0.25, 0.75, 0.45, TERRAIN_ALPHA_NORMAL)
	_cavern_mat.emission_enabled = true
	_cavern_mat.emission = Color(0.25, 0.75, 0.45)
	_cavern_mat.emission_energy_multiplier = 0.5

	# Beams (boards) — a thin, wide plank offset toward the top of the cell
	# (ceiling-hung, matching the 2D timber-frame visual's own fiction),
	# distinct from the grey/cavern cube it sits on top of rather than
	# fully overlapping it.
	_beam_mesh = BoxMesh.new()
	_beam_mesh.size = Vector3(cell_size.x * 0.95, cell_size.y * 0.18, cell_size.z * 0.95)
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.albedo_color = Color(0.55, 0.4, 0.25)
	_beam_mat.emission_enabled = true
	_beam_mat.emission = Color(0.55, 0.4, 0.25)
	_beam_mat.emission_energy_multiplier = 0.4

	# Dim "something's here" hint — an undiscovered cavern the player has
	# built pathway right up to the edge of. Deliberately dimmer/desaturated
	# vs. the bright discovered-cavern green, and translucent, so it reads
	# as a hint rather than the full reveal.
	_hint_mesh = BoxMesh.new()
	_hint_mesh.size = cell_size
	_hint_mat = StandardMaterial3D.new()
	_hint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hint_mat.albedo_color = Color(0.35, 0.45, 0.4, 0.5)
	_hint_mat.emission_enabled = true
	_hint_mat.emission = Color(0.3, 0.5, 0.42)
	_hint_mat.emission_energy_multiplier = 0.25

	# Bright pinpoint at the ONE actual breakable cell of a hinted cavern —
	# unlike the dim hint cubes above (which only say "something's here"),
	# this spotlights exactly where to dig once the player is close enough
	# for the hint to fire at all. A sphere (not a cube) so it reads as a
	# distinct "point of interest" rather than more terrain.
	_entrance_hint_mesh = SphereMesh.new()
	_entrance_hint_mesh.radius = cell_size.x * 0.9
	_entrance_hint_mesh.height = _entrance_hint_mesh.radius * 2.0
	_entrance_hint_mat = StandardMaterial3D.new()
	_entrance_hint_mat.albedo_color = Color(1.0, 0.85, 0.2)
	_entrance_hint_mat.emission_enabled = true
	_entrance_hint_mat.emission = Color(1.0, 0.85, 0.2)
	_entrance_hint_mat.emission_energy_multiplier = 1.4

	# Suggested-route markers — a bright, unambiguous cyan (not used by
	# anything else in this widget: gold is the exit glow/entrance
	# spotlight, green is discovered-cavern/hint, brown is beams, grey/red
	# is placed pipe) so a player can immediately tell "this is the route to
	# build," not an actual placed part.
	_path_point_mesh = SphereMesh.new()
	_path_point_mesh.radius = cell_size.x * 0.35
	_path_point_mesh.height = _path_point_mesh.radius * 2.0
	_path_mat = StandardMaterial3D.new()
	_path_mat.albedo_color = Color(0.2, 0.85, 1.0)
	_path_mat.emission_enabled = true
	_path_mat.emission = Color(0.2, 0.85, 1.0)
	_path_mat.emission_energy_multiplier = 1.2

	# "Way back to the exit" route — warm gold, matching the exit glow's own
	# color, so it visually reads as "leads to the exit" (distinct from the
	# cyan pipe-route above, an unrelated purpose).
	_exit_path_mat = StandardMaterial3D.new()
	_exit_path_mat.albedo_color = Color(1.0, 0.85, 0.35)
	_exit_path_mat.emission_enabled = true
	_exit_path_mat.emission = Color(1.0, 0.85, 0.35)
	_exit_path_mat.emission_energy_multiplier = 1.2

## The "spheres inside the square" the cave-levels design is built around —
## one translucent, unshaded-looking sphere per LEVEL_RADII interior
## threshold (skips the 0.0 and open-ended sentinels), centered on
## CaveState.LEVEL_ORIGIN. CaveState._level_radius() reuses this same
## _normalized()/_axis_norm() mapping, so a sphere of radius R here lines up
## exactly with the real level boundary — no extra scale-factor math needed.
## Built once (thresholds/origin never change), unlike the other per-cell
## visuals which rebuild on cell_changed.
func _rebuild_level_spheres() -> void:
	for m in _level_sphere_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_level_sphere_visuals.clear()
	# Band boundaries: a faint plate under the last floor of each band.
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null:
		return
	for band in range(1, cs.BANDS.size()):
		var row: int = cs.band_last_row(band)
		var r: Rect2i = cs.floor_rect(row)
		var mi := MeshInstance3D.new()
		var plate := BoxMesh.new()
		plate.size = Vector3(float(r.size.x) / cs.COLS, 0.003, float(r.size.y) / cs.DEPTH)
		mi.mesh = plate
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.95, 0.8, 0.45, 0.22)
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = mat
		var fb0 := _floor_bounds(cs, row)
		mi.position = Vector3(fb0.get_center().x, 0.5 - float(row + 1) / float(cs.ROWS), fb0.get_center().y)
		_scene_root.add_child(mi)
		_level_sphere_visuals.append(mi)
	# What's above (user 12-02): the farm, the brewery, the cave hill and the
	# still drawn flat on top, so the slabs read as "under the land".
	var marks: Array = [
		[cs.FARM_AREA, Color(0.35, 0.6, 0.3, 0.25)],
		[Rect2(300, -800, 2000, 1200), Color(0.75, 0.6, 0.4, 0.45)],         # the brewery
		[Rect2(4160, -900, 2100, 2300), Color(0.55, 0.5, 0.42, 0.2)],        # the cave hill
		[Rect2(2700, -1320, 180, 180), Color(0.4, 0.65, 1.0, 0.7)],          # the still
	]
	for m in marks:
		var wr: Rect2 = m[0]
		var cr: Rect2i = cs._cells_under(wr)
		var nb := Rect2(float(cr.position.x) / cs.COLS - 0.5, float(cr.position.y) / cs.DEPTH - 0.5,
				float(cr.size.x) / cs.COLS, float(cr.size.y) / cs.DEPTH)
		var smi := MeshInstance3D.new()
		var sp := BoxMesh.new()
		sp.size = Vector3(nb.size.x, 0.004, nb.size.y)
		smi.mesh = sp
		var smat := StandardMaterial3D.new()
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.albedo_color = m[1]
		smat.cull_mode = BaseMaterial3D.CULL_DISABLED
		smi.material_override = smat
		smi.position = Vector3(nb.get_center().x, 0.53, nb.get_center().y)
		_scene_root.add_child(smi)
		_level_sphere_visuals.append(smi)

# ─── Pipe network — every run the player has actually built, rebuilt only
# when CaveState.cell_changed fires (pipe placed/removed/valve toggled), not
# per-frame ──────────────────────────────────────────────────────────────
func _rebuild_pipe_visuals() -> void:
	for m in _pipe_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_pipe_visuals.clear()
	for m in _flow_arrows:
		if is_instance_valid(m):
			m.queue_free()
	_flow_arrows.clear()
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null:
		return

	var cells: Array = cs.piped_cells()
	var cell_set: Dictionary = {}
	for c in cells:
		cell_set[c] = true

	# The entrance pocket is never itself "piped" (no part is ever placed
	# there — it's the free BFS origin per is_cavern_piped), so without this,
	# the very first pipe segment a player ever lays (adjacent to the
	# manifold) had no neighbor in cell_set and drew NO connecting line at
	# all — it just sat there as an unconnected dot with nothing visually
	# tying it back to the manifold. Treat pocket cells as an implicit
	# endpoint here too, same as the builder's own frontier/anchor logic.
	var pocket_set: Dictionary = {}
	for c in cs.entrance_pocket_cells():
		pocket_set[c] = true

	var drawn: Dictionary = {}
	for c in cells:
		for off in cs.NEIGHBOR_OFFSETS:
			var n: Vector3i = c + off
			if not cell_set.has(n) and not pocket_set.has(n):
				continue
			var key := _edge_key(c, n)
			if drawn.has(key):
				continue
			drawn[key] = true
			var blocked: bool = not cs.is_valve_open(c.x, c.y, c.z) or not cs.is_valve_open(n.x, n.y, n.z)
			var role: String = CavePipeRoles.role_for_cell(cs, c)
			var a3 := _normalized(c, cs)
			var b3 := _normalized(n, cs)
			_pipe_visuals.append(_make_pipe_segment(a3, b3, blocked, role))
			if builder_mode_active and not blocked:
				_flow_arrows.append(_make_flow_arrow(a3, b3, role))
	_rebuild_loop_highlight()

func _edge_key(a: Vector3i, b: Vector3i) -> String:
	var lo := a
	var hi := b
	if b.x < a.x or (b.x == a.x and (b.y < a.y or (b.y == a.y and b.z < a.z))):
		lo = b
		hi = a
	return "%s|%s" % [lo, hi]

func _make_pipe_segment(a: Vector3, b: Vector3, blocked: bool, role: String = "") -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	var thick: float = 0.007 if builder_mode_active else 0.004
	cyl.top_radius = thick
	cyl.bottom_radius = thick
	cyl.height = maxf(a.distance_to(b), 0.001)
	mesh_inst.mesh = cyl
	var mat := StandardMaterial3D.new()
	var role_color: Color = CavePipeRoles.color_for_role(role) if role != "" else Color(0.6, 0.63, 0.66)
	mat.albedo_color = CavePipeRoles.COLOR_BLOCKED if blocked else role_color
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.85 if builder_mode_active else 0.6
	mesh_inst.material_override = mat
	mesh_inst.position = (a + b) / 2.0
	var dir: Vector3 = (b - a)
	if dir.length() > 0.0001:
		mesh_inst.basis = _rotation_from_to(Vector3.UP, dir.normalized())
	_scene_root.add_child(mesh_inst)
	return mesh_inst

## Directional flow arrow sitting on a pipe segment so the player can see
## which way yeast / air / CIP / transfer is meant to run.
func _make_flow_arrow(a: Vector3, b: Vector3, role: String) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.012
	cone.height = 0.028
	mesh_inst.mesh = cone
	var mat := StandardMaterial3D.new()
	mat.albedo_color = CavePipeRoles.color_for_role(role)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 1.1
	mesh_inst.material_override = mat
	var dir: Vector3 = (b - a)
	mesh_inst.position = a.lerp(b, 0.62)
	if dir.length() > 0.0001:
		mesh_inst.basis = _rotation_from_to(Vector3.UP, dir.normalized())
	_scene_root.add_child(mesh_inst)
	return mesh_inst

# ─── Terrain — cleared rock (grey) + discovered Wild Yeast Caverns (green) ─
func _rebuild_terrain_visuals() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null:
		return

	for m in _grey_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_grey_visuals.clear()
	for c in cs.revealed_grey_cells():
		var mi := MeshInstance3D.new()
		mi.mesh = _grey_mesh
		mi.material_override = _grey_mat
		mi.position = _normalized(c, cs)
		_scene_root.add_child(mi)
		_grey_visuals.append(mi)

	for m in _cavern_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_cavern_visuals.clear()
	for c in cs.discovered_cavern_cells():
		var mi2 := MeshInstance3D.new()
		mi2.mesh = _cavern_mesh
		mi2.material_override = _cavern_mat
		mi2.position = _normalized(c, cs)
		_scene_root.add_child(mi2)
		_cavern_visuals.append(mi2)

	for m in _hint_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_hint_visuals.clear()
	for c in cs.pathway_hinted_cavern_cells():
		var mi3 := MeshInstance3D.new()
		mi3.mesh = _hint_mesh
		mi3.material_override = _hint_mat
		mi3.position = _normalized(c, cs)
		_scene_root.add_child(mi3)
		_hint_visuals.append(mi3)

	for m in _entrance_hint_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_entrance_hint_visuals.clear()
	for c in cs.hinted_cavern_entrances():
		var mi4 := MeshInstance3D.new()
		mi4.mesh = _entrance_hint_mesh
		mi4.material_override = _entrance_hint_mat
		mi4.position = _normalized(c, cs)
		_scene_root.add_child(mi4)
		_entrance_hint_visuals.append(mi4)
	# Level doors reuse the exact same gold "spotlight" marker — a player
	# who's dug close enough to sense a level door deserves the same
	# unmistakable "dig here" pointer as a hinted cavern entrance.
	for c in cs.hinted_level_doors():
		var mi5 := MeshInstance3D.new()
		mi5.mesh = _entrance_hint_mesh
		mi5.material_override = _entrance_hint_mat
		mi5.position = _normalized(c, cs)
		_scene_root.add_child(mi5)
		_entrance_hint_visuals.append(mi5)

	_rebuild_spring_visuals(cs)
	_rebuild_cavern_labels()
	_rebuild_path_highlight()

## Flavor-name labels over every DISCOVERED cavern — builder-mode only (the
## small corner map is too cramped for text, and this is specifically about
## helping a player choose which cavern to route a pipe run to). Shown
## whether or not a pipe already reaches that cavern — a piped cavern is
## otherwise visually indistinguishable from any other piped cell, so the
## label is the only thing left telling a player which flavor lives there.
func _rebuild_cavern_labels() -> void:
	for l in _cavern_labels:
		if is_instance_valid(l):
			l.queue_free()
	_cavern_labels.clear()
	if not builder_mode_active:
		return
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null:
		return
	for entry in cs.discovered_cavern_labels():
		var note_key: String = entry["note_key"]
		var note = FlavorDatabase.get_note(note_key)
		var display_name: String = note.display if note else note_key
		var lbl := Label3D.new()
		lbl.text = display_name
		lbl.font_size = 40
		lbl.modulate = Color(1.0, 0.95, 0.6)
		lbl.outline_modulate = Color(0, 0, 0, 0.85)
		lbl.outline_size = 10
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.fixed_size = true
		lbl.pixel_size = 0.0016
		lbl.position = _normalized(entry["center"], cs) + Vector3(0, 0.05, 0)
		_scene_root.add_child(lbl)
		_cavern_labels.append(lbl)

## Whichever cavern is most relevant to route a pipe to right now: the one
## the player is physically standing in, or — if they're not currently
## inside any cavern — whichever they most recently discovered. -1 if
## neither applies (nothing discovered yet). Builder mode pauses the game
## (MenuStack.push()), so the player's position can't change while the
## builder is open — safe to compute this once per enter_builder_mode()
## rather than re-checking every frame.
func _active_cavern_id_for_path() -> int:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or controller == null:
		return -1
	var here: Vector3i = controller.current_true_cell()
	var here_cavern: int = cs.cavern_id_at(here.x, here.y, here.z)
	if here_cavern != -1:
		return here_cavern
	return cs.latest_discovered_cavern_id()

## Bright cyan route markers + connecting segments showing the shortest
## buildable path (CaveState.shortest_pathway_to_cavern) from the entrance
## pocket to whichever cavern is currently most relevant (see
## _active_cavern_id_for_path) — builder mode only, and only while that
## cavern isn't ALREADY fully piped (nothing left to suggest once it's
## built). A distinct color from everything else in this widget so it
## reads as "build this way," not an actual placed part.
func _rebuild_path_highlight() -> void:
	for m in _path_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_path_visuals.clear()
	if not builder_mode_active:
		return
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null:
		return
	_draw_pending_vent_routes(cs)
	if _route_cid >= 0:
		_draw_route_plan(cs)
		return
	var cid := _active_cavern_id_for_path()
	if cid < 0 or cs.is_cavern_piped(cid):
		return
	var path: Array = cs.shortest_pathway_to_cavern(cid)
	if path.size() < 2:
		return
	for i in range(path.size()):
		var cell: Vector3i = path[i]
		var mi := MeshInstance3D.new()
		mi.mesh = _path_point_mesh
		mi.material_override = _path_mat
		mi.position = _normalized(cell, cs)
		_scene_root.add_child(mi)
		_path_visuals.append(mi)
		if i > 0:
			_path_visuals.append(_make_path_segment(_normalized(path[i - 1], cs), _normalized(cell, cs)))

func _make_path_segment(a: Vector3, b: Vector3, mat: StandardMaterial3D = null) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.006
	cyl.bottom_radius = 0.006
	cyl.height = maxf(a.distance_to(b), 0.001)
	mesh_inst.mesh = cyl
	mesh_inst.material_override = mat if mat else _path_mat
	mesh_inst.position = (a + b) / 2.0
	var dir: Vector3 = (b - a)
	if dir.length() > 0.0001:
		mesh_inst.basis = _rotation_from_to(Vector3.UP, dir.normalized())
	_scene_root.add_child(mesh_inst)
	return mesh_inst

## Boards (beams) the player has placed — shown in BOTH the small corner map
## and the full-screen builder so a player can see where they've already
## built support even before a pipe goes in. Offset slightly toward the top
## of each cell (ceiling-hung) so it doesn't fully overlap the grey/cavern
## terrain cube sitting in the same cell.
func _rebuild_beam_visuals() -> void:
	for m in _beam_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_beam_visuals.clear()
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null:
		return
	var beam_lift := Vector3(0, (1.0 / float(maxi(cs.ROWS, 1))) * 0.35, 0)
	for c in cs.beamed_cells():
		var mi := MeshInstance3D.new()
		mi.mesh = _beam_mesh
		mi.material_override = _beam_mat
		mi.position = _normalized(c, cs) + beam_lift
		_scene_root.add_child(mi)
		_beam_visuals.append(mi)

# ─── Pipe builder — clickable legal-cell markers + the click-flow state
# machine (single-cell placement, bulk 2-click runs, valve toggling) ───────
func _clear_cell_indicators() -> void:
	for k in _cell_indicators.keys():
		if is_instance_valid(_cell_indicators[k]):
			_cell_indicators[k].queue_free()
	_cell_indicators.clear()

## Spawns one marker per OPEN END in the port graph — mirroring
## PartsBuilder3D's own "click a glowing fixed port, attach a part, its own
## new ports light up next" flow, now expressed over the cave's grid:
## - Every entrance-pocket boundary end always shows (green) — the Cave
##   Entrance Manifold's permanently-available ends, the literal "the
##   manifold counts as the end of a part."
## - Every Intake-anchor boundary end always shows too, so the separate
##   Ventilation network has somewhere to start from under the port model.
## - Every already-placed part's own UNUSED port direction shows (green) —
##   CaveState.open_ends_for() — nothing shows for directions it has no
##   physical stub for at all.
## - Every already-placed VALVE additionally gets one whole-cell marker
##   (dir=ZERO) purely for toggling, independent of open-end state (a fully-
##   wired valve has no open ends left but must stay clickable).
## - Whichever end is currently _selected_source renders SELECTED (white).
func _rebuild_cell_indicators() -> void:
	_clear_cell_indicators()
	if not builder_mode_active:
		return
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null:
		return
	if _route_cid >= 0:
		_rebuild_route_indicators(cs)
		return

	var end_list: Array = []
	end_list.append_array(cs.pocket_open_ends())
	end_list.append_array(cs.intake_anchor_open_ends())
	for c in cs.piped_cells():
		for off in cs.open_ends_for(c.x, c.y, c.z):
			end_list.append({"cell": c, "dir": off})

	for e in end_list:
		var cell: Vector3i = e["cell"]
		var d: Vector3i = e["dir"]
		if not cs.is_hollow(cell.x, cell.y, cell.z):
			continue
		var indicator := CaveCellIndicator3D.new()
		indicator.cell = cell
		indicator.dir = d
		indicator.position = _edge_position(cell, d, cs)
		var is_selected: bool = _selected_source.has("cell") and _selected_source["cell"] == cell and _selected_source["dir"] == d
		indicator.set_state(CaveCellIndicator3D.CellMarkerState.SELECTED if is_selected else CaveCellIndicator3D.CellMarkerState.OPEN_END)
		indicator.cell_clicked.connect(_on_cell_indicator_clicked)
		_scene_root.add_child(indicator)
		_cell_indicators["%s|%s" % [cell, d]] = indicator

	for c in cs.piped_cells():
		var part: int = cs.pipe_part_at(c.x, c.y, c.z)
		var vindicator := CaveCellIndicator3D.new()
		vindicator.cell = c
		vindicator.dir = Vector3i.ZERO
		vindicator.position = _normalized(c, cs)
		if part == 3:   # CaveState.PipePartType.VALVE — click always toggles, unchanged
			vindicator.set_state(CaveCellIndicator3D.CellMarkerState.VALVE_OPEN if cs.is_valve_open(c.x, c.y, c.z) else CaveCellIndicator3D.CellMarkerState.VALVE_CLOSED)
		else:
			# Every other placed part gets a whole-cell "edit this" marker —
			# clicking it lets a player swap in a different part at the same
			# cell (see _editing_cell). Shows SELECTED if it's the one
			# currently being edited.
			var is_editing: bool = _editing_cell.has("cell") and _editing_cell["cell"] == c
			vindicator.set_state(CaveCellIndicator3D.CellMarkerState.SELECTED if is_editing else CaveCellIndicator3D.CellMarkerState.PLACED_EDITABLE)
		vindicator.cell_clicked.connect(_on_cell_indicator_clicked)
		_scene_root.add_child(vindicator)
		_cell_indicators["%s|valve" % [c]] = vindicator

## Position for a marker at `cell`'s edge facing `dir` (dir == ZERO means a
## whole-cell marker, used only for VALVE toggling) — offset a small
## fraction of the per-axis cell pitch so several can sit legibly around one
## cell's boundary. The row (Y) axis is negated to match _normalized()'s own
## sign flip (row+1 is visually DOWN in the 2D view).
func _edge_position(cell: Vector3i, dir: Vector3i, cs) -> Vector3:
	var base := _normalized(cell, cs)
	if dir == Vector3i.ZERO:
		return base
	var cell_size := Vector3(1.0 / float(cs.COLS), 1.0 / float(cs.ROWS), 1.0 / float(cs.DEPTH))
	var offset := Vector3(float(dir.x), -float(dir.y), float(dir.z)) * cell_size * 0.35
	return base + offset

# ─── Yeast-vent route picker (user 12-21, Cave_Yeast_Pipework_Design.md §2) ──
# Opened from the cavern prompt's "Choose route". Shows the planned pipe as a
# gold line (grey past what your pipe covers). Every cleared square is a green
# marker: click one to make the pipe pass through it (a waypoint), click again
# to drop it. Existing yeast pipe shows orange: click one to branch from there
# (it becomes a T). The route redraws after every click.
func start_route_picker(cavern_id: int) -> void:
	if not builder_mode_active:
		enter_builder_mode()
	_route_cid = cavern_id
	_route_waypoints = []
	_route_branch = _ROUTE_NONE
	_palette_panel.visible = false
	close_valve_panel()
	_replan_route()
	_show_route_panel()
	_rebuild_cell_indicators()
	_rebuild_path_highlight()

func is_route_picker_open() -> bool:
	return _route_cid >= 0

func _end_route_picker() -> void:
	_route_cid = -1
	_route_waypoints = []
	_route_branch = _ROUTE_NONE
	_route_plan = {}
	if _route_panel and is_instance_valid(_route_panel):
		_route_panel.visible = false

func _replan_route() -> bool:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return false
	var plan: Dictionary = cs.plan_yeast_route(_route_cid, _route_waypoints, _route_branch)
	if bool(plan.get("ok", false)):
		_route_plan = plan
		_update_route_info("")
		return true
	_update_route_info(String(plan.get("reason", "")))
	return false

func _on_route_cell_clicked(cell: Vector3i) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var old_wp: Array = _route_waypoints.duplicate()
	var old_branch: Vector3i = _route_branch
	if cs.is_piped(cell.x, cell.y, cell.z):
		_route_branch = _ROUTE_NONE if _route_branch == cell else cell
	elif _route_waypoints.has(cell):
		_route_waypoints.erase(cell)
	else:
		_route_waypoints.append(cell)
	if not _replan_route():
		var why: String = _route_info.text if _route_info else ""
		_route_waypoints = old_wp
		_route_branch = old_branch
		_replan_route()
		_update_route_info(why)
	_rebuild_cell_indicators()
	_rebuild_path_highlight()

func _rebuild_route_indicators(cs) -> void:
	var on_route: Dictionary = {}
	for e in _route_plan.get("cells", []):
		on_route[e["cell"]] = true
	for c in cs.yeast_route_region():
		var ind := CaveCellIndicator3D.new()
		ind.cell = c
		ind.dir = Vector3i.ZERO
		ind.position = _normalized(c, cs)
		ind.set_state(CaveCellIndicator3D.CellMarkerState.SELECTED if _route_waypoints.has(c) else CaveCellIndicator3D.CellMarkerState.OPEN_END)
		# Small dots so the gold route reads through them; squares already on
		# the route smaller still. (Clicks use the marker's wider sphere.)
		ind.scale = Vector3.ONE * (0.25 if on_route.has(c) and not _route_waypoints.has(c) else 0.4)
		ind.cell_clicked.connect(_on_cell_indicator_clicked)
		_scene_root.add_child(ind)
		_cell_indicators["route|%s" % [c]] = ind
	for c in cs.yeast_attach_cells():
		if not cs.is_piped(c.x, c.y, c.z):
			continue
		var bi := CaveCellIndicator3D.new()
		bi.cell = c
		bi.dir = Vector3i.ZERO
		bi.position = _normalized(c, cs)
		var chosen: bool = _route_branch == c or (_route_branch == _ROUTE_NONE and _route_plan.get("attach", _ROUTE_NONE) == c)
		bi.set_state(CaveCellIndicator3D.CellMarkerState.SELECTED if chosen else CaveCellIndicator3D.CellMarkerState.PLACED_EDITABLE)
		bi.cell_clicked.connect(_on_cell_indicator_clicked)
		_scene_root.add_child(bi)
		_cell_indicators["branch|%s" % [c]] = bi

func _ensure_route_mats() -> void:
	if _route_mat_ok != null:
		return
	_route_mat_ok = StandardMaterial3D.new()
	_route_mat_ok.albedo_color = Color(CavePipeRoles.COLOR_YEAST, 0.85)
	_route_mat_ok.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_route_mat_ok.emission_enabled = true
	_route_mat_ok.emission = CavePipeRoles.COLOR_YEAST
	_route_mat_ok.emission_energy_multiplier = 1.2
	_route_mat_short = StandardMaterial3D.new()
	_route_mat_short.albedo_color = Color(0.75, 0.75, 0.8, 0.35)
	_route_mat_short.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

## A chain of cells as dots + joining segments (route ghosts).
func _draw_cell_chain(cs, start: Vector3i, cells: Array, mat_for: Callable) -> void:
	var prev: Vector3i = start
	for i in cells.size():
		var c: Vector3i = cells[i]
		var mat: StandardMaterial3D = mat_for.call(i)
		var mi := MeshInstance3D.new()
		mi.mesh = _path_point_mesh
		mi.material_override = mat
		mi.position = _normalized(c, cs)
		_scene_root.add_child(mi)
		_path_visuals.append(mi)
		if prev != _ROUTE_NONE:
			_path_visuals.append(_make_path_segment(_normalized(prev, cs), _normalized(c, cs), mat))
		prev = c

func _draw_route_plan(cs) -> void:
	_ensure_route_mats()
	var cells: Array = []
	for e in _route_plan.get("cells", []):
		cells.append(e["cell"])
	var pipes: int = controller._pipe_count() if controller and controller.has_method("_pipe_count") else 0
	_draw_cell_chain(cs, _route_plan.get("attach", _ROUTE_NONE), cells, func(i: int) -> StandardMaterial3D:
		return _route_mat_ok if i < pipes else _route_mat_short)

## Half-laid routes waiting for more pipe show as a faint ghost.
func _draw_pending_vent_routes(cs) -> void:
	if not cs.has_method("pending_yeast_routes"):
		return
	_ensure_route_mats()
	for r in cs.pending_yeast_routes():
		var cells: Array = []
		for e in r["cells"]:
			cells.append(e["cell"])
		_draw_cell_chain(cs, r["attach"], cells, func(_i: int) -> StandardMaterial3D: return _route_mat_short)

func _show_route_panel() -> void:
	if _route_panel == null or not is_instance_valid(_route_panel):
		_route_panel = PanelContainer.new()
		_route_panel.name = "RoutePanel"
		_route_panel.anchor_left = 0.5
		_route_panel.anchor_right = 0.5
		_route_panel.anchor_top = 1.0
		_route_panel.anchor_bottom = 1.0
		_route_panel.offset_left = -220
		_route_panel.offset_right = 220
		_route_panel.offset_bottom = -20
		_route_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		add_child(_route_panel)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 6)
		_route_panel.add_child(vb)
		_route_title = Label.new()
		_route_title.add_theme_font_size_override("font_size", 16)
		_route_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(_route_title)
		_route_info = Label.new()
		_route_info.add_theme_font_size_override("font_size", 11)
		_route_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_route_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_route_info.custom_minimum_size = Vector2(400, 0)
		vb.add_child(_route_info)
		var help := Label.new()
		help.text = "Click a green square to run the pipe through it (click again to remove). Click an orange pipe to branch off there."
		help.add_theme_font_size_override("font_size", 10)
		help.add_theme_color_override("font_color", Color(0.65, 0.7, 0.75))
		help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		help.custom_minimum_size = Vector2(400, 0)
		vb.add_child(help)
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 8)
		vb.add_child(row)
		for spec in [["Lay pipe", _on_route_lay], ["Reset", _on_route_reset], ["Cancel", _on_route_cancel]]:
			var b := Button.new()
			b.text = String(spec[0])
			b.custom_minimum_size = Vector2(100, 32)
			b.pressed.connect(spec[1])
			row.add_child(b)
	var cs = get_node_or_null("/root/CaveState")
	var nm := "Wild Yeast"
	if cs:
		for c in cs._cavern_defs():
			if int(c["id"]) == _route_cid:
				nm = YeastBlend.note_display(String(c["note_key"]))
	_route_title.text = "Yeast vents: pipe route to %s" % nm
	_route_panel.visible = true
	_update_route_info("")

func _update_route_info(problem: String) -> void:
	if _route_info == null:
		return
	var pipes: int = controller._pipe_count() if controller and controller.has_method("_pipe_count") else 0
	var cost: int = int(_route_plan.get("cost", 0))
	var t := "%d squares · you have %d pipe" % [cost, pipes]
	if cost > pipes:
		t += " (the grey part waits for more pipe)"
	if not _route_waypoints.is_empty():
		t += " · %d waypoint%s" % [_route_waypoints.size(), "" if _route_waypoints.size() == 1 else "s"]
	if problem != "":
		t = problem + "\n" + t
	_route_info.text = t
	_route_info.add_theme_color_override("font_color", Color(0.95, 0.6, 0.45) if problem != "" else Color(0.85, 0.9, 0.75))

func _on_route_lay() -> void:
	if _route_plan.is_empty() or controller == null or not is_instance_valid(controller):
		return
	controller.lay_yeast_plan(_route_plan)
	exit_builder_mode()

func _on_route_reset() -> void:
	_route_waypoints = []
	_route_branch = _ROUTE_NONE
	_replan_route()
	_rebuild_cell_indicators()
	_rebuild_path_highlight()

func _on_route_cancel() -> void:
	exit_builder_mode()

# ─── Percent valve panel (user 12-21) ─────────────────────────────────────
# Every cave valve is a 0–100% flow valve (CaveState.set_valve_percent). The
# slider commits as it moves, so the readout shows the yeast vents' real
# blend live, e.g. "Yeast vents get: 25% White Grape · 75% Citrus".
func open_valve_panel(cell: Vector3i) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	_valve_cell = cell
	if _valve_panel == null or not is_instance_valid(_valve_panel):
		_build_valve_panel()
	_valve_slider.set_value_no_signal(cs.valve_percent(cell.x, cell.y, cell.z))
	_update_valve_readout()
	_valve_panel.visible = true

func close_valve_panel() -> void:
	if _valve_panel and is_instance_valid(_valve_panel):
		_valve_panel.visible = false
	_valve_cell = Vector3i(-99999, -99999, -99999)

func _build_valve_panel() -> void:
	_valve_panel = PanelContainer.new()
	_valve_panel.name = "ValvePanel"
	_valve_panel.anchor_left = 0.5
	_valve_panel.anchor_right = 0.5
	_valve_panel.anchor_top = 1.0
	_valve_panel.anchor_bottom = 1.0
	_valve_panel.offset_left = -170
	_valve_panel.offset_right = 170
	_valve_panel.offset_bottom = -20
	_valve_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_valve_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_valve_panel.add_child(vb)
	_valve_title = Label.new()
	_valve_title.add_theme_font_size_override("font_size", 15)
	_valve_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_valve_title)
	_valve_slider = HSlider.new()
	_valve_slider.min_value = 0
	_valve_slider.max_value = 100
	_valve_slider.step = CaveState.VALVE_STEP
	_valve_slider.tick_count = 5
	_valve_slider.ticks_on_borders = true
	_valve_slider.custom_minimum_size = Vector2(300, 24)
	_valve_slider.value_changed.connect(_on_valve_slider_changed)
	vb.add_child(_valve_slider)
	_valve_readout = Label.new()
	_valve_readout.add_theme_font_size_override("font_size", 11)
	_valve_readout.add_theme_color_override("font_color", Color(0.85, 0.9, 0.75))
	_valve_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_valve_readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_valve_readout.custom_minimum_size = Vector2(300, 0)
	vb.add_child(_valve_readout)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	var swap := Button.new()
	swap.text = "Swap part"
	swap.pressed.connect(func():
		var c := _valve_cell
		close_valve_panel()
		_begin_edit_cell(c))
	row.add_child(swap)
	var done := Button.new()
	done.text = "Done"
	done.pressed.connect(close_valve_panel)
	row.add_child(done)

func _on_valve_slider_changed(v: float) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _valve_cell.x <= -99999:
		return
	cs.set_valve_percent(_valve_cell.x, _valve_cell.y, _valve_cell.z, int(v))
	_update_valve_readout()

func _update_valve_readout() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _valve_title == null:
		return
	var pct: int = cs.valve_percent(_valve_cell.x, _valve_cell.y, _valve_cell.z)
	_valve_title.text = "Valve — %d%%%s" % [pct, " (closed)" if pct == 0 else ""]
	var b: Dictionary = cs.current_blend()
	var mix: Dictionary = b.get("mix", {})
	if mix.is_empty():
		_valve_readout.text = "Yeast vents get: no cavern air."
	else:
		var t := "Yeast vents get: %s" % YeastBlend.blend_text(mix)
		if float(b.get("strength", 1.0)) < 0.995:
			t += "\nLine strength %d%%" % int(round(float(b.get("strength", 1.0)) * 100.0))
		_valve_readout.text = t

## Enter "edit this part" mode on an already-placed cell (pick a replacement
## from the palette) — shared by clicking a part and the valve panel's Swap.
func _begin_edit_cell(cell: Vector3i) -> void:
	_selected_source = {}
	_editing_cell = {"cell": cell}
	_pending_builder_part = -1
	if _builder_status_label:
		_builder_status_label.text = "Editing this part — pick a replacement below."
		_builder_status_label.visible = true
	if _part_preview:
		_part_preview.part = -1
		_part_preview.rotation_steps = 0
		_part_preview.queue_redraw()
	if _part_preview_label:
		_part_preview_label.text = "Pick a part below to preview it here."
	_clear_ghost()
	_rebuild_cell_indicators()
	_populate_palette()

func _on_cell_indicator_clicked(indicator: CaveCellIndicator3D) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or controller == null or not is_instance_valid(controller):
		return
	var cell: Vector3i = indicator.cell
	if _route_cid >= 0:
		_on_route_cell_clicked(cell)
		return

	if indicator.dir == Vector3i.ZERO:
		# A whole-cell VALVE marker opens its percent slider (user 12-21) —
		# no palette step needed; the panel's "Swap part" enters edit mode.
		if cs.pipe_part_at(cell.x, cell.y, cell.z) == 3:   # VALVE
			open_valve_panel(cell)
			return
		# Any other already-placed part: clicking it again while already
		# editing that same cell cancels; otherwise enter edit mode.
		if _editing_cell.has("cell") and _editing_cell["cell"] == cell:
			_cancel_selection()
			return
		_begin_edit_cell(cell)
		return

	if _selected_source.has("cell") and _selected_source["cell"] == cell and _selected_source["dir"] == indicator.dir:
		_cancel_selection()
		return

	_editing_cell = {}
	_selected_source = {"cell": cell, "dir": indicator.dir}
	_pending_builder_part = -1
	if _builder_status_label:
		_builder_status_label.text = "End selected — pick a part from the palette."
		_builder_status_label.visible = true
	if _part_preview:
		_part_preview.part = -1
		_part_preview.rotation_steps = 0
		_part_preview.queue_redraw()
	if _part_preview_label:
		_part_preview_label.text = "Pick a part below to preview it here."
	_clear_ghost()
	_rebuild_cell_indicators()
	_populate_palette()

## Commits whatever's currently selected+pending — the confirm step of
## either loop: select-end -> pick-part -> rotate -> Place (attaches a new
## part), or click-existing-part -> pick-part -> rotate -> Place (swaps it
## for a different one at the same cell). A bulk run skips rotation entirely
## (nothing to orient, it's just N Straights in a line) and isn't valid
## while editing (already blocked earlier, in _on_palette_button_pressed).
func _on_place_pressed() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or controller == null or not is_instance_valid(controller):
		return
	if not _has_pending_target() or _pending_builder_part < 0:
		if _builder_status_label:
			_builder_status_label.text = "Select an end (or a part to edit) and a new part first."
			_builder_status_label.visible = true
		return
	var ok := false
	if _editing_cell.has("cell"):
		var edit_cell: Vector3i = _editing_cell["cell"]
		var options: Array = cs.port_options_for(_pending_builder_part, _mandatory_src_for_pending())
		if not options.is_empty():
			var idx: int = clampi(_part_preview.rotation_steps if _part_preview else 0, 0, options.size() - 1)
			ok = controller._try_replace_pipe_part(edit_cell, _pending_builder_part, options[idx])
	elif _pending_builder_part >= 5:
		var source_cell: Vector3i = _selected_source["cell"]
		var d: Vector3i = _selected_source["dir"]
		var n := 3 if _pending_builder_part == 5 else 5
		ok = controller._try_place_bulk_pipe_run(source_cell, d, n)
	else:
		var source_cell2: Vector3i = _selected_source["cell"]
		var d2: Vector3i = _selected_source["dir"]
		var options2: Array = cs.port_options_for(_pending_builder_part, _mandatory_src_for_pending())
		if not options2.is_empty():
			var idx2: int = clampi(_part_preview.rotation_steps if _part_preview else 0, 0, options2.size() - 1)
			ok = controller._try_place_pipe_part(source_cell2 + d2, _pending_builder_part, options2[idx2])
	if ok:
		_tag_placed_role(cs)
		_cancel_selection()

func _tag_placed_role(cs) -> void:
	if _pending_pipe_role == "" or cs == null or not cs.has_method("set_pipe_role"):
		return
	var cell := Vector3i.ZERO
	if _editing_cell.has("cell"):
		cell = _editing_cell["cell"]
	elif _selected_source.has("cell"):
		cell = _selected_source["cell"] + _selected_source["dir"]
	else:
		return
	cs.set_pipe_role(cell.x, cell.y, cell.z, _pending_pipe_role)
	var loops = get_node_or_null("/root/CellarLoops")
	if loops and String(loops.selected_loop_id) != "":
		loops.assign_pipe(String(loops.selected_loop_id), "%d,%d,%d" % [cell.x, cell.y, cell.z])

func _cancel_selection() -> void:
	_selected_source = {}
	_editing_cell = {}
	_pending_builder_part = -1
	if _builder_status_label:
		_builder_status_label.visible = false
	if _part_preview:
		_part_preview.part = -1
		_part_preview.rotation_steps = 0
		_part_preview.queue_redraw()
	if _part_preview_label:
		_part_preview_label.text = "Pick a part below to preview it here."
	_clear_ghost()
	_rebuild_cell_indicators()
	_populate_palette()

# ─── Ghost preview — a real, rotation-accurate 3D preview of the pending
# placement (translucent stub cylinders at the target cell), rebuilt every
# time the selected source, pending part, or rotation changes ─────────────
func _clear_ghost() -> void:
	for m in _ghost_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_ghost_visuals.clear()

func _rebuild_ghost() -> void:
	_clear_ghost()
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _scene_root == null or not _has_pending_target() or _pending_builder_part < 0:
		return

	var target_cell: Vector3i
	if _editing_cell.has("cell"):
		target_cell = _editing_cell["cell"]
	else:
		var source_cell: Vector3i = _selected_source["cell"]
		var d: Vector3i = _selected_source["dir"]
		target_cell = source_cell + d
		if _pending_builder_part >= 5:
			var n := 3 if _pending_builder_part == 5 else 5
			var cur := target_cell
			var prev_pos := _normalized(source_cell, cs)
			for i in range(n):
				var cur_pos := _normalized(cur, cs)
				_ghost_visuals.append(_make_ghost_segment(prev_pos, cur_pos))
				prev_pos = cur_pos
				cur += d
			return

	var options: Array = cs.port_options_for(_pending_builder_part, _mandatory_src_for_pending())
	if options.is_empty():
		return
	var idx: int = clampi(_part_preview.rotation_steps if _part_preview else 0, 0, options.size() - 1)
	var ports: Array = options[idx]
	var center := _normalized(target_cell, cs)
	for off in ports:
		_ghost_visuals.append(_make_ghost_segment(center, _edge_position(target_cell, off, cs)))

func _make_ghost_segment(a: Vector3, b: Vector3) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.005
	cyl.bottom_radius = 0.005
	cyl.height = maxf(a.distance_to(b), 0.001)
	mesh_inst.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.4, 0.8, 1.0, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(0.4, 0.8, 1.0)
	mat.emission_energy_multiplier = 0.8
	mesh_inst.material_override = mat
	mesh_inst.position = (a + b) / 2.0
	var dir3: Vector3 = (b - a)
	if dir3.length() > 0.0001:
		mesh_inst.basis = _rotation_from_to(Vector3.UP, dir3.normalized())
	_scene_root.add_child(mesh_inst)
	return mesh_inst

# ─── Live tracking ───────────────────────────────────────────────────────
func _process(delta: float) -> void:
	if not visible:
		return
	if builder_mode_active:
		_pad_orbit(delta)
	elif not _view_switch_focus_active:
		_pad_stick_orbit(delta)
		_pad_trigger_zoom(delta)
	# Smooth zoom: ease camera distance toward the target set by scroll / bumpers.
	# View-switch focus tweens _cam_distance directly, so leave that beat alone.
	if not _view_switch_focus_active:
		_cam_distance = lerpf(_cam_distance, _cam_distance_target, minf(1.0, delta * CavePipeRoles.ZOOM_SMOOTH))
	# Keeps the 3D camera transform in sync with _cam_yaw/_cam_pitch/_cam_distance
	# every frame, not just right after a drag/scroll input — needed so a Tween
	# animating _cam_yaw directly (see begin/end_view_switch_focus) actually
	# moves the camera, not just the underlying float.
	_update_camera_position()
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or controller == null or not is_instance_valid(controller):
		return

	var cell: Vector3i = controller.current_true_cell()
	var view_info: Dictionary = controller.current_view_info()
	var facing: Vector3i = controller.current_facing_cell_offset()

	var pos := _normalized(cell, cs)
	_player_marker.position = pos

	var dir := Vector3(
		float(facing.x) / float(maxi(cs.COLS, 1)),
		-float(facing.y) / float(maxi(cs.ROWS, 1)),
		float(facing.z) / float(maxi(cs.DEPTH, 1)),
	)
	if dir.length() > 0.0001:
		_facing_arrow.position = pos + dir.normalized() * 0.09
		_facing_arrow.basis = _rotation_from_to(Vector3.UP, dir.normalized())
	else:
		_facing_arrow.position = pos

	# The floor you're on: a flat plate the size of that floor.
	var row: int = int(view_info.get("floor", cell.y))
	var fb := _floor_bounds(cs, row)
	var plane_mesh: BoxMesh = _slice_plane.mesh
	plane_mesh.size = Vector3(fb.size.x + 0.01, 0.012, fb.size.y + 0.01)
	_slice_plane.position = Vector3(fb.get_center().x, -_axis_norm(row, cs.ROWS), fb.get_center().y)
	# The small corner map keeps the camera on your floor as you climb/dig.
	if not builder_mode_active:
		_cam_target.y = lerpf(_cam_target.y, _slice_plane.position.y, minf(1.0, delta * 4.0))

func _axis_norm(v: int, count: int) -> float:
	return ((float(v) + 0.5) / float(maxi(count, 1))) - 0.5

func _normalized(cell: Vector3i, cs) -> Vector3:
	return Vector3(
		_axis_norm(cell.x, cs.COLS),
		-_axis_norm(cell.y, cs.ROWS),
		_axis_norm(cell.z, cs.DEPTH),
	)

## Rotates vector 'from' to align with vector 'to' — same small utility
## parts_builder_3d.gd already uses for orienting attached parts.
func _rotation_from_to(from: Vector3, to: Vector3) -> Basis:
	var f := from.normalized()
	var t := to.normalized()
	var dot := f.dot(t)
	if dot > 0.9999:
		return Basis.IDENTITY
	if dot < -0.9999:
		var perp := Vector3.RIGHT if absf(f.dot(Vector3.UP)) > 0.9 else Vector3.UP
		var axis := f.cross(perp).normalized()
		return Basis(axis, PI)
	var axis2 := f.cross(t).normalized()
	var angle := acos(clampf(dot, -1.0, 1.0))
	return Basis(axis2, angle)

# ─── Camera orbit — left-click drag STARTED inside the widget's own rect,
# scroll to zoom. A drag/scroll anywhere else on screen must pass through
# untouched now that this is a small corner HUD element, not a full-screen
# modal. ─────────────────────────────────────────────────────────────────
func _update_camera_position() -> void:
	if _camera == null or _camera_pivot == null:
		return
	_camera_pivot.position = _cam_target
	_camera_pivot.rotation_degrees = Vector3(_cam_pitch, _cam_yaw, 0)
	_camera.position = Vector3(0, 0, _cam_distance)
	_camera.look_at(_cam_target, Vector3.UP)

## Middle-mouse-drag pan — moves the orbit target across the camera's own
## current right/up plane (not world axes), so panning feels consistent no
## matter which way the view is currently rotated. Scaled by _cam_distance
## so panning speed stays proportional whether zoomed in or out, and clamped
## so a player can't drag the target hopelessly far from the volume.
func _pan_camera(rel: Vector2) -> void:
	var cam_basis: Basis = _camera.global_transform.basis
	var pan_speed: float = 0.0015 * _cam_distance
	_cam_target -= cam_basis.x * rel.x * pan_speed
	_cam_target += cam_basis.y * rel.y * pan_speed
	_cam_target.x = clampf(_cam_target.x, -PAN_TARGET_BOUND, PAN_TARGET_BOUND)
	_cam_target.y = clampf(_cam_target.y, -PAN_TARGET_BOUND, PAN_TARGET_BOUND)
	_cam_target.z = clampf(_cam_target.z, -PAN_TARGET_BOUND, PAN_TARGET_BOUND)
	_update_camera_position()

func _recenter_camera() -> void:
	_cam_target = Vector3.ZERO
	_cam_distance_target = CavePipeRoles.BUILDER_ZOOM_DEFAULT if builder_mode_active else 1.8
	_update_camera_position()

func _nudge_zoom(delta_dist: float) -> void:
	if builder_mode_active:
		_cam_distance_target = CavePipeRoles.clamp_builder_zoom(_cam_distance_target + delta_dist)
	else:
		_cam_distance_target = CavePipeRoles.clamp_map_zoom(_cam_distance_target + delta_dist)

func _widget_rect_has_point(pos: Vector2) -> bool:
	return _sub_viewport_container != null and _sub_viewport_container.get_global_rect().has_point(pos)

## Where a drag (orbit/pan/zoom) is allowed to START. In builder mode this is
## deliberately looser than _widget_rect_has_point (which only matches the
## SubViewportContainer's own rect) — the container's rect can lag a frame
## behind _dock_fullscreen()'s anchor change, and in fullscreen almost the
## whole screen IS the 3D view anyway. Simplest robust rule: anywhere on
## screen EXCEPT literally over the palette panel on the right.
func _drag_start_allowed(pos: Vector2) -> bool:
	if builder_mode_active:
		if _palette_panel and _palette_panel.get_global_rect().has_point(pos):
			return false
		if _legend_panel and _legend_panel.visible and _legend_panel.get_global_rect().has_point(pos):
			return false
		if _loop_panel and _loop_panel.visible and _loop_panel.get_global_rect().has_point(pos):
			return false
		return true
	return _widget_rect_has_point(pos)

func _input(event: InputEvent) -> void:
	if not visible:
		return

	# CaveDigController's own _unhandled_input (which normally opens builder
	# mode) doesn't fire once MenuStack pauses the tree — this widget's
	# process_mode = ALWAYS override means we're the only thing still
	# receiving input while builder mode is open, so B needs handling here
	# too, specifically for the CLOSE case.
	if builder_mode_active and (event.is_action_pressed("toggle_pipe_builder") or event.is_action_pressed("ui_cancel")):
		exit_builder_mode()
		get_viewport().set_input_as_handled()
		return

	# Builder mode uses right-click-drag to orbit (matching PartsBuilder3D's
	# own convention) so left-click is free for CaveCellIndicator3D's Area3D
	# click detection; the small passive widget keeps left-click-drag.
	# Middle-click-drag pans in BOTH modes — the button is unused by either,
	# so the player can freely reposition the view, not just spin it.
	var orbit_button: int = MOUSE_BUTTON_RIGHT if builder_mode_active else MOUSE_BUTTON_LEFT

	if event is InputEventMouseButton:
		if event.button_index == orbit_button:
			if event.pressed:
				if _drag_start_allowed(event.position):
					_is_orbiting = true
					get_viewport().set_input_as_handled()
			else:
				_is_orbiting = false
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed:
				if _drag_start_allowed(event.position):
					_is_panning = true
					get_viewport().set_input_as_handled()
			else:
				_is_panning = false
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and _drag_start_allowed(event.position):
			_nudge_zoom(-0.08 if builder_mode_active else -0.1)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and _drag_start_allowed(event.position):
			_nudge_zoom(0.08 if builder_mode_active else 0.1)
			get_viewport().set_input_as_handled()

	if event is InputEventMouseMotion:
		if _is_orbiting:
			_cam_yaw -= event.relative.x * 0.3
			_cam_pitch = clampf(_cam_pitch - event.relative.y * 0.3, -85.0, 85.0)
			_update_camera_position()
			get_viewport().set_input_as_handled()
		elif _is_panning:
			_pan_camera(event.relative)
			get_viewport().set_input_as_handled()

## The limestone spring (blue) is ALWAYS on the map so it is easy to find (user
## 11-26). The old iron pipe (rust) and the back exit up to the still
## (daylight green) only show once the spring is found, same as in the cave.
func _rebuild_spring_visuals(cs) -> void:
	for m in _spring_visuals:
		if is_instance_valid(m):
			m.queue_free()
	_spring_visuals.clear()
	if _spring_mat == null:
		_spring_mat = _glow_mat(Color(0.3, 0.7, 1.0), 1.6)
		_old_pipe_mat = _glow_mat(Color(0.72, 0.45, 0.28), 0.6)
		_back_exit_mat = _glow_mat(Color(0.6, 1.0, 0.45), 1.6)
	var found: bool = cs.has_method("spring_found") and cs.spring_found()
	var route: Array = cs.spring_pipe_route() if found else []
	for i in range(1, route.size()):
		var seg := _make_path_segment(_normalized(route[i - 1], cs), _normalized(route[i], cs), _old_pipe_mat)
		(seg.mesh as CylinderMesh).top_radius = 0.012      # chunkier than a route line: real old pipe
		(seg.mesh as CylinderMesh).bottom_radius = 0.012
		_spring_visuals.append(seg)
	var spring := MeshInstance3D.new()
	spring.set_meta("marker", "spring")   # (names collide with the queued-free old ones)
	spring.mesh = _big_marker_mesh()
	spring.material_override = _spring_mat
	spring.position = _normalized(cs.SPRING_CELL, cs)
	_scene_root.add_child(spring)
	_spring_visuals.append(spring)
	if not found:
		return   # the old pipe + back exit stay secret till you dig the spring out
	var ex := MeshInstance3D.new()
	ex.set_meta("marker", "back_exit")
	ex.mesh = _big_marker_mesh()
	ex.material_override = _back_exit_mat
	ex.position = _normalized(cs.BACK_EXIT_CELL, cs)
	_scene_root.add_child(ex)
	_spring_visuals.append(ex)

func _big_marker_mesh() -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = 0.028   # landmark-sized: easy to spot in the small corner map
	s.height = 0.056
	return s

func _glow_mat(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m

## Small corner map on a pad: the right stick swings the view round (x spins,
## y tilts). The cave controller joins group "pad_right_stick_camera" so PadUI leaves the
## stick alone while no menu is open. Not while the tree is paused (a menu or
## dialogue is up) — the stick belongs to that menu then.
func _pad_stick_orbit(delta: float) -> void:
	if get_tree().paused:
		return
	var pu = get_node_or_null("/root/PadUI")
	if pu == null:
		return
	var v: Vector2 = pu.stick(true)
	if v != Vector2.ZERO:
		_cam_yaw -= v.x * 140.0 * delta
		_cam_pitch = clampf(_cam_pitch - v.y * 90.0 * delta, -85.0, 85.0)

## Small corner map on a pad: RT zooms in, LT zooms out (analog — squeeze harder, faster).
func _pad_trigger_zoom(delta: float) -> void:
	if get_tree().paused:
		return
	var z := 0.0
	for pad in _pad_ids():
		z += Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) - Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT)
	if absf(z) > 0.1:
		_cam_distance_target = CavePipeRoles.clamp_map_zoom(_cam_distance_target + z * 1.6 * delta)

## Connected pads, plus device 0 when none report in (headless tests feed it).
func _pad_ids() -> Array:
	var ids: Array = Input.get_connected_joypads()
	if ids.is_empty():
		ids = [0]
	return ids

## Builder-mode orbit on a pad (the right stick is PadUI's cursor there): the
## triggers spin the view, the bumpers zoom.
func _pad_orbit(delta: float) -> void:
	var spin := 0.0
	var zoom := 0.0
	for pad in Input.get_connected_joypads():
		spin += Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER): zoom -= 1.0
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER):  zoom += 1.0
	if absf(spin) > 0.1:
		_cam_yaw -= spin * 120.0 * delta
	if zoom != 0.0:
		_nudge_zoom(signf(zoom) * 1.5 * delta)

# ─── Pyramid outline (user 11-30) ────────────────────────────────────────────
## Normalized (x0, z0, x1, z1) of a floor's rectangle.
func _floor_bounds(cs, row: int) -> Rect2:
	var r: Rect2i = cs.floor_rect(row)
	return Rect2(float(r.position.x) / cs.COLS - 0.5, float(r.position.y) / cs.DEPTH - 0.5,
			float(r.size.x) / cs.COLS, float(r.size.y) / cs.DEPTH)

## The cave under the land (user 12-02): one slab per floor, each where that
## floor really sits under the map — they wander, change size and don't stack
## neatly (Band 3 is the big one under the farm, Bands 4-5 run north).
func _build_pyramid_mesh() -> Mesh:
	var cs = get_node_or_null("/root/CaveState")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if cs == null:
		return BoxMesh.new()
	for row in cs.ROWS:
		var b := _floor_bounds(cs, row)
		var yt: float = 0.5 - float(row) / cs.ROWS
		_add_frustum(st, b, yt, b, yt - 0.85 / cs.ROWS)
	st.generate_normals()
	return st.commit()

func _add_frustum(st: SurfaceTool, top: Rect2, yt: float, bot: Rect2, yb: float) -> void:
	var t := [Vector3(top.position.x, yt, top.position.y), Vector3(top.end.x, yt, top.position.y),
			Vector3(top.end.x, yt, top.end.y), Vector3(top.position.x, yt, top.end.y)]
	var b := [Vector3(bot.position.x, yb, bot.position.y), Vector3(bot.end.x, yb, bot.position.y),
			Vector3(bot.end.x, yb, bot.end.y), Vector3(bot.position.x, yb, bot.end.y)]
	for i in 4:
		var j := (i + 1) % 4
		_quad(st, t[i], t[j], b[j], b[i])
	_quad(st, t[0], t[1], t[2], t[3])   # top cap
	_quad(st, b[3], b[2], b[1], b[0])   # bottom cap

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v in [a, b, c, a, c, d]:
		st.add_vertex(v)

# ─── Role legend + cellar loops (Phase 3B) ────────────────────────────────
func _build_legend_panel() -> void:
	_legend_panel = PanelContainer.new()
	_legend_panel.visible = false
	_legend_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_legend_panel.offset_left = 28
	_legend_panel.offset_top = 28
	_legend_panel.offset_right = 280
	_legend_panel.offset_bottom = 168
	add_child(_legend_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_legend_panel.add_child(vbox)
	var title := Label.new()
	title.text = "Pipe Legend"
	title.add_theme_font_size_override("font_size", 13)
	vbox.add_child(title)
	for entry in CavePipeRoles.LEGEND:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		vbox.add_child(row)
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(16, 16)
		swatch.color = CavePipeRoles.color_for_role(String(entry["role"]))
		row.add_child(swatch)
		var badge := Label.new()
		badge.text = "[%s]  %s" % [String(entry["badge"]), String(entry["label"])]
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_color", CavePipeRoles.color_for_role(String(entry["role"])))
		row.add_child(badge)

func _build_loop_panel() -> void:
	_loop_panel = PanelContainer.new()
	_loop_panel.visible = false
	_loop_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_loop_panel.offset_left = -300
	_loop_panel.offset_top = 28
	_loop_panel.offset_right = -28
	_loop_panel.offset_bottom = 420
	add_child(_loop_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_loop_panel.add_child(vbox)
	var title := Label.new()
	title.text = "Cellar Loops"
	title.add_theme_font_size_override("font_size", 14)
	vbox.add_child(title)
	var hint := Label.new()
	hint.text = "Name a loop, combine tanks onto it, then highlight every tank and pipe on that loop. 1 active operation per loop."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	vbox.add_child(hint)
	var new_btn := Button.new()
	new_btn.text = "New named loop"
	new_btn.pressed.connect(_on_new_loop_pressed)
	vbox.add_child(new_btn)
	var combine_btn := Button.new()
	combine_btn.text = "Combine tanks onto loop"
	combine_btn.pressed.connect(_on_combine_tanks_pressed)
	vbox.add_child(combine_btn)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 220)
	vbox.add_child(scroll)
	_loop_list_vbox = VBoxContainer.new()
	_loop_list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(_loop_list_vbox)
	var loops = get_node_or_null("/root/CellarLoops")
	if loops and not loops.changed.is_connected(_refresh_loop_panel):
		loops.changed.connect(_refresh_loop_panel)

func _refresh_loop_panel() -> void:
	if _loop_list_vbox == null:
		return
	for child in _loop_list_vbox.get_children():
		child.queue_free()
	var loops = get_node_or_null("/root/CellarLoops")
	if loops == null:
		return
	for loop_id in loops.loop_ids():
		var loop: Dictionary = loops.get_loop(String(loop_id))
		var btn := Button.new()
		var selected: bool = String(loops.selected_loop_id) == String(loop_id)
		btn.text = "%s%s  (%d tanks)" % ["▶ " if selected else "", String(loop.get("name", loop_id)), (loop.get("tanks", []) as Array).size()]
		var captured := String(loop_id)
		btn.pressed.connect(func():
			loops.select_loop(captured)
			_rebuild_loop_highlight())
		_loop_list_vbox.add_child(btn)
	if String(loops.selected_loop_id) != "":
		for upgrade in [CellarLoops.UPGRADE_DUAL, CellarLoops.UPGRADE_VALVES, CellarLoops.UPGRADE_CIP, CellarLoops.UPGRADE_YEAST]:
			var ub := Button.new()
			var installed: bool = loops.has_upgrade(String(loops.selected_loop_id), upgrade)
			ub.text = "%s%s" % [String(CellarLoops.UPGRADE_LABELS[upgrade]), " ✓" if installed else ""]
			ub.disabled = installed
			var captured_up: String = upgrade
			ub.pressed.connect(func():
				var why: String = loops.install_upgrade(String(loops.selected_loop_id), captured_up)
				if why != "" and _builder_status_label:
					_builder_status_label.text = why
					_builder_status_label.visible = true
				_refresh_loop_panel())
			_loop_list_vbox.add_child(ub)
		var start_btn := Button.new()
		start_btn.text = "Start transfer (1 op / loop)"
		start_btn.pressed.connect(func():
			var why: String = loops.start_operation(String(loops.selected_loop_id), "transfer")
			if _builder_status_label:
				_builder_status_label.text = why if why != "" else "Transfer running on this loop."
				_builder_status_label.visible = true)
		_loop_list_vbox.add_child(start_btn)
	_rebuild_loop_highlight()

func _on_new_loop_pressed() -> void:
	var loops = get_node_or_null("/root/CellarLoops")
	if loops == null:
		return
	loops.create_loop("Cellar Loop %d" % (loops.loop_ids().size() + 1))
	_refresh_loop_panel()

func _on_combine_tanks_pressed() -> void:
	var loops = get_node_or_null("/root/CellarLoops")
	if loops == null:
		return
	if String(loops.selected_loop_id) == "":
		loops.create_loop("Cellar Loop %d" % (loops.loop_ids().size() + 1))
	var tanks: Array = loops.known_tank_ids()
	if tanks.is_empty():
		tanks = ["FV-1", "FV-2", "BBT-1"]
	loops.combine_tanks(String(loops.selected_loop_id), tanks)
	_refresh_loop_panel()

func _clear_loop_highlights() -> void:
	for m in _loop_highlights:
		if is_instance_valid(m):
			m.queue_free()
	_loop_highlights.clear()

func _rebuild_loop_highlight() -> void:
	_clear_loop_highlights()
	if not builder_mode_active or _scene_root == null:
		return
	var loops = get_node_or_null("/root/CellarLoops")
	var cs = get_node_or_null("/root/CaveState")
	if loops == null or cs == null or String(loops.selected_loop_id) == "":
		return
	for key in loops.highlight_pipes(String(loops.selected_loop_id)):
		var parts := String(key).split(",")
		if parts.size() != 3:
			continue
		var cell := Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))
		_loop_highlights.append(_make_loop_marker(_normalized(cell, cs), Color(1.0, 0.92, 0.35)))
	# Tank markers sit along the entrance pocket so combined tanks stay visible
	# even when the brewery tanks themselves aren't in the cave volume.
	var tanks: Array = loops.highlight_tanks(String(loops.selected_loop_id))
	var pocket: Array = cs.entrance_pocket_cells()
	for i in tanks.size():
		var cell: Vector3i = pocket[i % maxi(pocket.size(), 1)] if not pocket.is_empty() else Vector3i.ZERO
		_loop_highlights.append(_make_loop_marker(_normalized(cell, cs) + Vector3(0, 0.04, 0), Color(0.95, 0.55, 0.2)))

func _make_loop_marker(pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.018
	sphere.height = 0.036
	mesh_inst.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.4
	mesh_inst.material_override = mat
	mesh_inst.position = pos
	_scene_root.add_child(mesh_inst)
	return mesh_inst
