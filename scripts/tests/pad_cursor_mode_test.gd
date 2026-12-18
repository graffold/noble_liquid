extends SceneTree
# Pad cursor mode (livery editor): nudging the right stick puts the highlight
# away and makes A the mouse button — A + stick drags a vinyl shape, A clicks a
# button at the pointer — and the D-pad brings the highlight back.
var fails := 0

func _frames(n: int) -> void:
	for i in n: await process_frame
func _btn(b: int, down: bool) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = down
	Input.parse_input_event(e)
func _axis(ax: int, v: float) -> void:
	var e := InputEventJoypadMotion.new(); e.axis = ax; e.axis_value = v
	Input.parse_input_event(e)
func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1
## Park the pointer (headless can't warp the real mouse; a motion event moves the GUI's).
func _point(p: Vector2) -> void:
	var w: Vector2 = root.get_final_transform() * p   # canvas → window pixels, like a real mouse
	var m := InputEventMouseMotion.new(); m.position = w; m.global_position = w
	if Input.is_joy_button_pressed(0, JOY_BUTTON_A): m.button_mask = MOUSE_BUTTON_MASK_LEFT
	var pad = root.get_node("/root/PadUI")
	pad._warp_quiet = 0.2   # like PadUI's own warps: don't flip back to mouse mode
	Input.parse_input_event(m)
	await _frames(2)

func _init() -> void:
	await process_frame
	var pad = root.get_node("/root/PadUI")
	var s := Node.new(); root.add_child(s); current_scene = s
	var ed = load("res://scripts/ui/livery/livery_editor.gd").new()
	ed.setup(0, {})
	s.add_child(ed)
	await _frames(5)
	ed._add_shape(LiveryShapeLibrary.all_ids()[0])
	await _frames(3)
	pad.using_pad = true
	_btn(JOY_BUTTON_DPAD_DOWN, true); _btn(JOY_BUTTON_DPAD_DOWN, false)
	await _frames(4)
	_ok("highlight on a control before the stick", root.gui_get_focus_owner() != null)

	_axis(JOY_AXIS_RIGHT_X, 0.8); await _frames(3); _axis(JOY_AXIS_RIGHT_X, 0.0); await _frames(2)
	_ok("right stick enters cursor mode", pad._cursor_mode)
	_ok("highlight put away in cursor mode", root.gui_get_focus_owner() == null)
	await _frames(6)
	_ok("PadUI doesn't push the highlight back while pointing", root.gui_get_focus_owner() == null)

	# A + stick drags the shape on the can
	var cv: Control = ed.canvas
	var L = cv._layout()
	var el: Dictionary = ed.design.elements[0]
	var start := Vector2(cv._u_to_x(float(el["u"]), L), cv._v_to_y(float(el["v"]), L))
	var u0 := float(el["u"])
	await _point(cv.get_global_transform_with_canvas() * start)
	_btn(JOY_BUTTON_A, true); await _frames(2)
	_ok("A picks the shape under the pointer", cv._dragging and cv.selected_index == 0)
	await _point(cv.get_global_transform_with_canvas() * (start + Vector2(60, 0)))
	_btn(JOY_BUTTON_A, false); await _frames(2)
	_ok("A held + move drags it (u %.2f -> %.2f)" % [u0, float(el["u"])], float(el["u"]) > u0 + 0.02)
	_ok("releasing A drops it", not cv._dragging)

	# A clicks a button at the pointer
	var target: Button = null
	for c in ed.find_children("*", "Button", true, false):
		if c.is_visible_in_tree() and not c.disabled and not c.toggle_mode and c.text.length() > 2 \
				and not c.text.to_lower().contains("save") and not c.text.to_lower().contains("cancel"):
			target = c; break
	var hits := [0]
	target.pressed.connect(func(): hits[0] += 1)
	await _point(target.get_global_rect().get_center())
	_btn(JOY_BUTTON_A, true); await _frames(2); _btn(JOY_BUTTON_A, false); await _frames(3)
	_ok("A clicks '%s' at the pointer" % target.text, hits[0] == 1)
	_ok("still in cursor mode after a click", pad._cursor_mode)

	_btn(JOY_BUTTON_DPAD_DOWN, true); _btn(JOY_BUTTON_DPAD_DOWN, false); await _frames(3)
	_ok("D-pad leaves cursor mode", not pad._cursor_mode)
	_ok("D-pad brings the highlight back", root.gui_get_focus_owner() != null)
	_axis(JOY_AXIS_RIGHT_X, 0.8); await _frames(3); _axis(JOY_AXIS_RIGHT_X, 0.0); await _frames(2)
	_axis(JOY_AXIS_LEFT_Y, 0.9); await _frames(2); _axis(JOY_AXIS_LEFT_Y, 0.0); await _frames(3)
	_ok("left stick leaves cursor mode too", not pad._cursor_mode and root.gui_get_focus_owner() != null)

	ed.queue_free(); await _frames(3)
	_ok("closing the menu leaves cursor mode", not pad._cursor_mode)
	print("=== pad cursor mode: %d fail(s)" % fails)
	quit(fails)
