# _parts_builder_capture.gd — the single-tank 3D parts builder with REAL input:
#  * palette fits (no sideways scroll) and the big "Place part" row shows
#  * a real MOUSE CLICK on "Place part" places the previewed part
#  * a real controller A press places the previewed part
#  * left-drag over the 3D view still spins the ghost (doesn't place it)
#   Godot --path . -s res://tools/_parts_builder_capture.gd -- <out.png>
extends SceneTree

var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _click(pos: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = pos
		e.global_position = pos
		Input.parse_input_event(e)
		await process_frame

func _pad(btn: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = btn
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame

func _pick_valve(b) -> void:
	var ports: Array = b._pad_ports()
	if ports.size() > 0:
		b._on_port_clicked(ports[ports.size() - 1])
	await _frames(2)
	for c in b._parts_palette.get_children():
		if c is Button and c.name == "Btn_butterfly_valve":
			c.pressed.emit()
	await _frames(5)

func _init() -> void:
	await process_frame
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	var pi = root.get_node("/root/PartsInventory")
	pi.add("butterfly_valve", 6)
	pi.add("pipe_3ft", 4)
	var s := Node.new(); root.add_child(s); current_scene = s
	var b = load("res://scripts/ui/parts_builder_3d.gd").new()
	b.source_vessel_label = "FV 1 (Bottom Cone)"
	s.add_child(b)
	await _frames(8)

	# ── 1) mouse click on "Place part" ──
	await _pick_valve(b)
	var scroll: ScrollContainer = b._parts_palette.get_parent()
	_ok(scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "parts list never scrolls sideways")
	_ok(b._has_preview() and b._place_row.visible, "ghost preview + Place row showing")
	if out != "":
		var img := root.get_texture().get_image()
		print("SAVE %s -> %s" % [out, "OK" if img and img.save_png(out) == OK else "ERR"])
	var n0: int = b._placed_models.size()
	var place_btn: Button = b._place_row.get_child(0)
	await _click(place_btn.get_global_rect().get_center())
	await _frames(3)
	_ok(not b._has_preview() and b._placed_models.size() == n0 + 1, "REAL mouse click on 'Place part' places it (%d → %d)" % [n0, b._placed_models.size()])

	# ── 2) controller A ──
	root.get_node("/root/PadUI").using_pad = true
	await _pick_valve(b)
	_ok(b._has_preview(), "second ghost showing")
	_ok("(A)" in (b._place_row.get_child(0) as Button).text, "button says (A) on a controller: '%s'" % (b._place_row.get_child(0) as Button).text)
	var n1: int = b._placed_models.size()
	await _pad(JOY_BUTTON_A)
	await _frames(3)
	_ok(not b._has_preview() and b._placed_models.size() == n1 + 1, "REAL controller A places it (%d → %d)" % [n1, b._placed_models.size()])
	root.get_node("/root/PadUI").using_pad = false

	# ── 3) left-drag over the 3D view spins, doesn't place ──
	await _pick_valve(b)
	var n2: int = b._placed_models.size()
	var vc: Rect2 = b._sub_viewport_container.get_global_rect()
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = vc.get_center()
	e.global_position = vc.get_center()
	Input.parse_input_event(e)
	await process_frame
	_ok(b._is_rotating_preview and b._has_preview() and b._placed_models.size() == n2, "left-press on the 3D view starts spinning the ghost")
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	await _frames(2)
	_ok(not b._is_rotating_preview, "release stops spinning")
	b._cancel_preview()
	b._ask_leave()
	await _frames(4)
	if out != "":
		var img2 := root.get_texture().get_image()
		img2.save_png(out.replace(".png", "_leave.png"))
	print("parts_builder_capture: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
