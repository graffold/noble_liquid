# skill_tree_world_map.gd — the pannable, zoomable overview of EVERY skill
# tree at once (26 player trees + 11 employee job trees), laid out in a grid
# like a map. Scroll to zoom, drag empty space to pan. Each tree cluster is
# still a fully interactive SkillTreeCanvas underneath — zoom in on one to
# click its nodes; zoom out to see the whole shape of your progress.
extends Control

signal node_focused(id: String)

# Loaded by path rather than by class_name — see skill_tree_canvas.gd's header.
const SkillTreeCanvasScript := preload("res://scripts/ui/skill_tree_canvas.gd")

const PLAYER_COLUMNS := 6
const JOB_COLUMNS := 4
const CELL_GAP := 140.0          # gap between tree clusters
const TITLE_HEIGHT := 46.0       # room for each tree's title label above it
const GROUP_GAP := 260.0         # vertical gap between the player/job sections
const MIN_ZOOM := 0.10
const MAX_ZOOM := 1.5
const ZOOM_STEP := 1.15

var _world: Control
var _dragging := false
var _drag_last := Vector2.ZERO
var world_size: Vector2 = Vector2.ZERO   # total content size, for fit_all()
var _canvases: Array = []                # every SkillTreeCanvas instance, for refresh


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

	_world = Control.new()
	_world.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_world)

	_build_grid()
	call_deferred("fit_all")


func _build_grid() -> void:
	var groups: Dictionary = SkillTreeDatabase.tree_groups()
	var player_keys: Array = groups.get("player", [])
	var job_keys: Array = groups.get("employee_job", [])

	var cell_w := 0.0
	var cell_h := 0.0
	for key in player_keys + job_keys:
		var m := SkillTreeDatabase.tree_layout(key)
		cell_w = max(cell_w, float(m.get("canvas_w", 1200)))
		cell_h = max(cell_h, float(m.get("canvas_h", 700)))
	cell_w += CELL_GAP
	cell_h += CELL_GAP + TITLE_HEIGHT

	var y := 0.0
	y = _lay_out_section("PLAYER TREES", player_keys, PLAYER_COLUMNS, cell_w, cell_h, y)
	y += GROUP_GAP
	y = _lay_out_section("EMPLOYEE JOB TREES", job_keys, JOB_COLUMNS, cell_w, cell_h, y)

	var cols: int = max(PLAYER_COLUMNS, JOB_COLUMNS)
	world_size = Vector2(cols * cell_w, y)
	_world.custom_minimum_size = world_size
	_world.size = world_size


func _lay_out_section(label_text: String, keys: Array, columns: int, cell_w: float, cell_h: float, start_y: float) -> float:
	var header := Label.new()
	header.text = label_text
	header.position = Vector2(0, start_y)
	header.add_theme_font_size_override("font_size", 34)
	header.add_theme_color_override("font_color", Color(0.95, 0.75, 0.30))
	_world.add_child(header)

	var grid_top := start_y + 60.0
	var i := 0
	for key in keys:
		var col: int = i % columns
		var row: int = i / columns
		var cell_pos := Vector2(col * cell_w, grid_top + row * cell_h)
		_place_tree(key, cell_pos, cell_w - CELL_GAP)
		i += 1

	var rows: int = ceili(float(keys.size()) / float(columns)) if keys.size() > 0 else 0
	return grid_top + rows * cell_h


func _place_tree(key: String, cell_pos: Vector2, avail_w: float) -> void:
	var title := Label.new()
	title.text = SkillTreeDatabase.tree_title(key)
	title.position = cell_pos
	title.custom_minimum_size = Vector2(avail_w, TITLE_HEIGHT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.90, 0.87, 0.80))
	_world.add_child(title)

	var canvas = SkillTreeCanvasScript.new()
	canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	canvas.position = cell_pos + Vector2(0, TITLE_HEIGHT)
	canvas.node_focused.connect(func(id): node_focused.emit(id))
	_world.add_child(canvas)
	canvas.set_tree(key)
	_canvases.append(canvas)


## Frames the whole map inside the current viewport size. Safe to call anytime
## (e.g. from a "Fit All" button) to recenter after panning/zooming around.
func fit_all() -> void:
	if world_size.x <= 0 or world_size.y <= 0 or size.x <= 0 or size.y <= 0:
		return
	var s: float = clampf(min(size.x / world_size.x, size.y / world_size.y), MIN_ZOOM, MAX_ZOOM)
	_world.scale = Vector2(s, s)
	_world.position = (size - world_size * s) / 2.0


func refresh_states() -> void:
	for c in _canvases:
		c.refresh_states()


func zoom_by(factor: float, around: Vector2) -> void:
	var old_scale: float = _world.scale.x
	var new_scale: float = clampf(old_scale * factor, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(new_scale, old_scale):
		return
	var ratio: float = new_scale / old_scale
	_world.position = around - (around - _world.position) * ratio
	_world.scale = Vector2(new_scale, new_scale)


## Zoom in/out one step centered on the viewport's own middle — used by the
## screen's +/- buttons (scroll-wheel zoom uses the cursor position instead).
func zoom_step(factor: float) -> void:
	zoom_by(factor, size / 2.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			zoom_by(ZOOM_STEP, event.position)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			zoom_by(1.0 / ZOOM_STEP, event.position)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			_drag_last = event.position
	elif event is InputEventMouseMotion and _dragging:
		_world.position += event.position - _drag_last
		_drag_last = event.position
