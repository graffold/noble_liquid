extends Control
## Phone stick + interact. Hidden on a mouse-only desktop until a finger is used.

signal interact_pressed
signal stick_changed(dir: Vector2)
signal tapped_world(screen_pos: Vector2)

const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const INK := Color("22303A")
const BOARD := Color("2F5F78")
const BOARD_DARK := Color("1B3342")

var force_visible := false
var ready_to_use := false
var ui_font: Font
var _stick_id := -1
var _stick_center := Vector2.ZERO
var _knob := Vector2.ZERO
var _radius := 78.0
var _interact := Rect2()
var _using_touch := false
var _pulse := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_refresh_visibility()
	get_viewport().size_changed.connect(_refresh_visibility)


func set_ready(value: bool) -> void:
	if ready_to_use == value:
		return
	ready_to_use = value
	queue_redraw()


func _refresh_visibility() -> void:
	var touch := DisplayServer.is_touchscreen_available() or _using_touch or force_visible
	var narrow := get_viewport_rect().size.x < 820.0
	visible = touch or narrow
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _process(delta: float) -> void:
	if visible and ready_to_use:
		_pulse += delta * 5.0
		queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_using_touch = true
		_refresh_visibility()
		_handle_touch(event.index, event.position, event.pressed)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _stick_id:
		_drag_stick(event.position)
		get_viewport().set_input_as_handled()
	elif visible and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_handle_touch(0, event.position, event.pressed)
		if _stick_id == 0 or _interact.has_point(event.position):
			get_viewport().set_input_as_handled()
	elif visible and event is InputEventMouseMotion and _stick_id == 0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_drag_stick(event.position)


func _handle_touch(index: int, pos: Vector2, pressed: bool) -> void:
	_layout_metrics()
	if pressed:
		if _interact.grow(10.0).has_point(pos):
			interact_pressed.emit()
			return
		if pos.distance_to(_stick_center) <= _radius * 1.35:
			_stick_id = index
			_drag_stick(pos)
			return
		tapped_world.emit(pos)
	elif index == _stick_id:
		_stick_id = -1
		_knob = Vector2.ZERO
		stick_changed.emit(Vector2.ZERO)
		queue_redraw()


func _drag_stick(pos: Vector2) -> void:
	var delta := pos - _stick_center
	if delta.length() > _radius:
		delta = delta.normalized() * _radius
	_knob = delta
	stick_changed.emit(delta / _radius)
	queue_redraw()


func _layout_metrics() -> void:
	var s := get_viewport_rect().size
	_radius = clampf(minf(s.x, s.y) * 0.09, 62.0, 92.0)
	_stick_center = Vector2(28.0 + _radius, s.y - 36.0 - _radius)
	_interact = Rect2(s.x - 36.0 - _radius * 1.7, s.y - 36.0 - _radius * 1.7, _radius * 1.7, _radius * 1.7)


func _draw() -> void:
	if not visible:
		return
	_layout_metrics()
	draw_circle(_stick_center, _radius, Color(BOARD, 0.55))
	draw_arc(_stick_center, _radius, 0.0, TAU, 28, GOLD, 3.0, true)
	draw_circle(_stick_center + _knob, _radius * 0.38, Color(GOLD, 0.9))
	var box := StyleBoxFlat.new()
	box.bg_color = GOLD if ready_to_use else PEACH
	box.border_color = Color("FFF4D2") if ready_to_use else Color(PEACH, 0.0)
	box.set_border_width_all(4 if ready_to_use else 0)
	box.set_corner_radius_all(22)
	if ready_to_use:
		var glow := 8.0 + sin(_pulse) * 3.0
		draw_rect(_interact.grow(glow), Color(GOLD, 0.22), false, 4.0)
	draw_style_box(box, _interact)
	var font := ui_font if ui_font else ThemeDB.fallback_font
	var label := "E"
	var fs := 34
	var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(font, _interact.position + Vector2((_interact.size.x - ts.x) * 0.5, (_interact.size.y + ts.y) * 0.42), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK)
