extends SceneTree
# Controller-only checks, part 2: Start pause menu (save path), blocking pop-ups
# get focus, the colour dialog (Apply / sliders), valve-picker D-pad nav, the
# pallet packer counts as a menu (pad cursor on, B cancels), Y on-foot targets.
func _pad(btn: int, down := true) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = btn; e.pressed = down
	Input.parse_input_event(e)
func _tap(btn: int) -> void:
	_pad(btn, true); _pad(btn, false)
func _frames(n: int) -> void:
	for i in n: await process_frame

func _init() -> void:
	await process_frame
	var pad = root.get_node("/root/PadUI")
	var ms = root.get_node("/root/MenuStack")
	var gm = root.get_node("/root/GameManager")
	var hud = root.get_node("/root/EndDayHud")
	var s := Node2D.new(); root.add_child(s); current_scene = s
	gm.current_state = 1   # PLAYING
	pad.using_pad = true
	await _frames(3)

	# ── Start opens the pause menu; B closes it ──
	_tap(JOY_BUTTON_START); await _frames(3)
	var f = root.gui_get_focus_owner()
	print("pause open=", hud._pause_layer != null, " depth=", ms._depth, " focus=", f.text if f is Button else "none")
	_tap(JOY_BUTTON_B); await _frames(3)
	print("pause closed=", hud._pause_layer == null, " depth=", ms._depth)
	_tap(JOY_BUTTON_START); await _frames(3)   # Start right after closing must not reopen it... wait a beat first
	print("pause reopens later=", hud._pause_layer != null)
	_tap(JOY_BUTTON_START); await _frames(3)
	print("pause closed by Start=", hud._pause_layer == null)

	# ── a blocking pop-up that isn't a MenuStack menu gets focus ──
	var pop := CanvasLayer.new(); root.add_child(pop)
	var bg := ColorRect.new(); bg.color = Color(0, 0, 0, 1); bg.set_anchors_preset(Control.PRESET_FULL_RECT); pop.add_child(bg)
	var go_back := Button.new(); go_back.text = "Go Back"; pop.add_child(go_back)
	var closed := [false]
	go_back.pressed.connect(func(): closed[0] = true; pop.queue_free())
	await _frames(15)
	print("popup focused=", root.gui_get_focus_owner() == go_back)
	_tap(JOY_BUTTON_B); await _frames(2)
	print("popup closed by B=", closed[0])

	# ── colour swatch → dialog → slider → Start applies ──
	var sw = load("res://scripts/ui/color_swatch_button.gd").new()
	sw.color = Color(1, 0, 0)
	s.add_child(sw)
	var seen := []
	sw.color_changed.connect(func(c): seen.append(c))
	sw.pressed.emit(); await _frames(3)
	var dlg = sw._dialog
	f = root.gui_get_focus_owner()
	print("dialog open=", dlg != null, " depth=", ms._depth, " hue slider focused=", f == dlg._sliders[0])
	var ev := InputEventJoypadMotion.new(); ev.axis = JOY_AXIS_LEFT_X; ev.axis_value = 1.0
	Input.parse_input_event(ev)
	await _frames(30)
	ev = InputEventJoypadMotion.new(); ev.axis = JOY_AXIS_LEFT_X; ev.axis_value = 0.0
	Input.parse_input_event(ev)
	await _frames(2)
	var mid: Color = dlg.current()
	print("hue moved=%.2f (from 0.00)" % mid.h)
	_tap(JOY_BUTTON_START); await _frames(3)
	print("applied=", not is_instance_valid(dlg), " swatch=", sw.color.is_equal_approx(mid), " depth=", ms._depth, " live updates=", seen.size())
	sw.pressed.emit(); await _frames(3)
	dlg = sw._dialog
	dlg._sliders[2].value = 0.2; await _frames(1)
	_tap(JOY_BUTTON_B); await _frames(3)
	print("cancel reverted=", sw.color.is_equal_approx(mid), " depth=", ms._depth)
	sw.queue_free()

	# ── valve picker diagram: D-pad hops valves, A clicks ──
	var Diagram = load("res://scripts/brewing/hose_valve_picker.gd").ValvePickerDiagram
	var host_scr := GDScript.new()
	host_scr.source_code = "extends RefCounted\nvar picked := \"\"\nfunc _on_valve_selected(id):\n\tpicked = id\n"
	host_scr.reload()
	var host = host_scr.new()
	var dg = Diagram.new()
	dg.picker_popup = host
	dg.size = Vector2(300, 400)
	s.add_child(dg)
	await _frames(2)
	dg._valve_rects = {"top": Rect2(140, 10, 20, 20), "left": Rect2(20, 200, 20, 20), "right": Rect2(260, 200, 20, 20), "bottom": Rect2(140, 380, 20, 20)}
	print("diagram focused=", root.gui_get_focus_owner() == dg)
	_tap(JOY_BUTTON_DPAD_DOWN); await _frames(1)
	var first: String = dg._hovered_valve
	_tap(JOY_BUTTON_DPAD_DOWN); await _frames(1)
	var second: String = dg._hovered_valve
	_tap(JOY_BUTTON_DPAD_RIGHT); await _frames(1)
	var third: String = dg._hovered_valve
	_tap(JOY_BUTTON_A); await _frames(1)
	print("valves %s -> %s -> %s, A picked=%s" % [first, second, third, host.picked])
	dg.queue_free()

	# ── pallet packer: a menu (pad cursor on), B cancels ──
	var cam := Camera3D.new(); s.add_child(cam); cam.current = true   # a driving scene
	await _frames(1)
	print("cursor off in 3D w/o menu=", not pad._cursor_enabled())
	var ov = load("res://scripts/ui/pallet_pack_overlay.gd").new()
	s.add_child(ov)
	var cancelled := [false]
	ov.cancelled.connect(func(): cancelled[0] = true)
	ov.open([], {"Test Pale": {"can_case_full": 10}}, "Test Car", 1, "LOAD", "Done")
	await _frames(6)
	print("packer depth=", ms._depth, " cursor on=", pad._cursor_enabled())
	# pick a can case once, then drop two back to back without re-picking
	var v = ov._view
	v._select("can_case_full", "up")
	for spot in [Vector3(-0.25, 0, -0.2), Vector3(0.25, 0, 0.2)]:
		var sp: Vector2 = v._cam.unproject_position(spot)
		for down in [true, false]:
			var mb := InputEventMouseButton.new(); mb.button_index = MOUSE_BUTTON_LEFT; mb.pressed = down; mb.position = sp
			v._unhandled_input(mb)
		print("  after drop: items=%d armed=%s brand=%s avail=%d note=%s sp=%s" % [v.stack.items.size(), v._armed, v._cur_brand, v._avail(v._cur_brand, "can_case_full"), v._note, sp])
	_tap(JOY_BUTTON_B); await _frames(4)
	print("B with a pick: disarmed=", is_instance_valid(v) and not v._armed, " packer still open=", not cancelled[0])
	_tap(JOY_BUTTON_B); await _frames(4)
	print("packer cancelled by B=", cancelled[0], " depth=", ms._depth, " paused=", paused)
	cam.queue_free()
	await _frames(2)

	# ── Y uses the nearest click-only target in reach ──
	var player := Node2D.new(); player.add_to_group("player"); s.add_child(player)
	var tscr := GDScript.new()
	tscr.source_code = "extends Node2D\nvar used := 0\nfunc pad_y_range(): return 100.0\nfunc pad_y_use(): used += 1\n"
	tscr.reload()
	var near = tscr.new(); near.position = Vector2(40, 0); near.add_to_group("pad_y_target"); s.add_child(near)
	var far = tscr.new(); far.position = Vector2(300, 0); far.add_to_group("pad_y_target"); s.add_child(far)
	var closer = tscr.new(); closer.position = Vector2(20, 10); closer.add_to_group("pad_y_target"); s.add_child(closer)
	_tap(JOY_BUTTON_Y); await _frames(2)
	print("Y used closer=%d near=%d far=%d" % [closer.used, near.used, far.used])
	quit()
