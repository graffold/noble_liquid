extends Control
## Phone stick + interact. Hidden on a mouse-only desktop until a finger is used.
## On the hosted page the HTML overlay owns the stick and E button.

signal interact_pressed
signal stick_changed(dir: Vector2)
signal tapped_world(screen_pos: Vector2)

const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const INK := Color("22303A")
const BOARD := Color("2F5F78")
const DEADZONE := 0.18

var force_visible := false
var ready_to_use := false
var ui_font: Font
var overlay_owns_touch := false
var _stick_id := -1
var _stick_center := Vector2.ZERO
var _knob := Vector2.ZERO
var _radius := 78.0
var _interact := Rect2()
var _using_touch := false
var _pulse := 0.0
var _ignore_mouse_until_msec := 0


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
	if overlay_owns_touch:
		visible = false
		return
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


func _to_local_pos(screen_pos: Vector2) -> Vector2:
	# Stretch mode can leave event positions in window pixels while this
	# control is laid out in viewport pixels. Map through the canvas transform.
	var canvas := get_viewport().get_canvas_transform()
	var as_viewport := canvas.affine_inverse() * screen_pos
	var view := get_viewport_rect().size
	if screen_pos.x <= view.x + 2.0 and screen_pos.y <= view.y + 2.0:
		return screen_pos
	if as_viewport.x >= -8.0 and as_viewport.y >= -8.0 and as_viewport.x <= view.x + 8.0 and as_viewport.y <= view.y + 8.0:
		return as_viewport
	return screen_pos


func _input(event: InputEvent) -> void:
	if overlay_owns_touch or not visible:
		return
	if event is InputEventScreenTouch:
		_using_touch = true
		_refresh_visibility()
		_ignore_mouse_until_msec = Time.get_ticks_msec() + 80
		_handle_pointer(event.index, _to_local_pos(event.position), event.pressed)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _stick_id:
		_drag_stick(_to_local_pos(event.position))
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() < _ignore_mouse_until_msec:
			if _interact.has_point(_to_local_pos(event.position)) or _stick_id == 0:
				get_viewport().set_input_as_handled()
			return
		_handle_pointer(0, _to_local_pos(event.position), event.pressed)
		if _stick_id == 0 or _interact.grow(18.0).has_point(_to_local_pos(event.position)):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _stick_id == 0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if Time.get_ticks_msec() < _ignore_mouse_until_msec:
			return
		_drag_stick(_to_local_pos(event.position))


func _handle_pointer(index: int, pos: Vector2, pressed: bool) -> void:
	_layout_metrics()
	if pressed:
		if _interact.grow(18.0).has_point(pos):
			interact_pressed.emit()
			return
		if pos.distance_to(_stick_center) <= _radius * 1.45:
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
	var raw := delta / _radius
	stick_changed.emit(_apply_deadzone(raw))
	queue_redraw()


func _apply_deadzone(raw: Vector2) -> Vector2:
	var mag := raw.length()
	if mag < DEADZONE:
		return Vector2.ZERO
	var scaled := (mag - DEADZONE) / (1.0 - DEADZONE)
	return raw.normalized() * clampf(scaled, 0.0, 1.0)


func _layout_metrics() -> void:
	var s := get_viewport_rect().size
	_radius = clampf(minf(s.x, s.y) * 0.11, 70.0, 104.0)
	_stick_center = Vector2(28.0 + _radius, s.y - 36.0 - _radius)
	var side := _radius * 1.85
	_interact = Rect2(s.x - 28.0 - side, s.y - 36.0 - side, side, side)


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
	var fs := 40
	var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(font, _interact.position + Vector2((_interact.size.x - ts.x) * 0.5, (_interact.size.y + ts.y) * 0.42), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK)
