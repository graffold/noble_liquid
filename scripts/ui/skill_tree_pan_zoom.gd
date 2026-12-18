# skill_tree_pan_zoom.gd — generic pan/zoom wrapper. Put one child Control
# under it via set_content() and the player can scroll to zoom (toward the
# cursor) and drag empty space to pan. Used to view a single skill tree up
# close without it swamping the screen.
#
# No class_name — instantiated via preload() by path, same reason as the
# other new UI scripts here (see skill_tree_canvas.gd's header).
extends Control

const MIN_ZOOM := 0.25
const MAX_ZOOM := 2.5
const ZOOM_STEP := 1.15

var _world: Control
var _dragging := false
var _drag_last := Vector2.ZERO
var _content_size: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

	_world = Control.new()
	_world.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_world)

	resized.connect(func():
		if _world.get_child_count() > 0:
			call_deferred("fit"))


## Replaces whatever was being shown with `content` and frames it to fit.
func set_content(content: Control) -> void:
	for c in _world.get_children():
		c.queue_free()
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.position = Vector2.ZERO
	_world.add_child(content)
	refresh_and_fit()


## Call after the current content's own size changes (e.g. switching which
## tree a shared canvas is showing) to re-measure it and frame it again.
func refresh_and_fit() -> void:
	if _world.get_child_count() == 0:
		return
	var c: Control = _world.get_child(0)
	_content_size = c.custom_minimum_size if c.custom_minimum_size != Vector2.ZERO else c.size
	call_deferred("fit")


func fit() -> void:
	if _content_size.x <= 0 or _content_size.y <= 0 or size.x <= 0 or size.y <= 0:
		return
	var s: float = clampf(min(size.x / _content_size.x, size.y / _content_size.y), MIN_ZOOM, MAX_ZOOM)
	_world.scale = Vector2(s, s)
	_world.position = (size - _content_size * s) / 2.0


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
