# _builder_pad_real_check.gd — the parts builder opened the REAL way in the
# brewery (KO-test slot → FV 1 → parts builder from its bottom valve),
# driven like a controller player:
#   • RIGHT STICK pointer: aim at a green port ring in the 3D view, A clicks it
#   • D-PAD: leaves pointer mode AND moves the parts-list highlight in one press;
#     the pointer follows the highlight
#   • A on the highlighted part previews it (also when A arrives as a mouse
#     click at the pointer), A again places it
#   • A on a part with no port picked still works (auto-picks a port)
# Doesn't save.   Godot --path . -s res://tools/_builder_pad_real_check.gd
extends SceneTree

var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _pad(btn: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = btn
		e.pressed = down
		e.device = 0
		Input.parse_input_event(e)
		await process_frame
	await process_frame

## Put PadUI into pointer mode with the pointer at `pos` (canvas space) —
## what pushing the right stick does.
func _pointer_to(pad, pos: Vector2) -> void:
	if not pad._cursor_mode:
		pad._enter_cursor_mode()
	pad._pointer = pos
	var vp := root.get_viewport()
	var win: Vector2 = vp.get_final_transform() * pos
	pad._warp_quiet = 0.5          # as PadUI._move_cursor does: a stick move, not the mouse
	Input.warp_mouse(win)
	var m := InputEventMouseMotion.new()
	m.position = win
	m.global_position = win
	Input.parse_input_event(m)
	await _frames(2)

## Screen position (canvas space) of a 3D port ring inside the builder's view.
func _port_screen_pos(b, ind) -> Vector2:
	var cam: Camera3D = b._camera
	var p: Vector2 = cam.unproject_position(ind.global_position)
	var cont: SubViewportContainer = b._sub_viewport_container
	var scale: Vector2 = cont.size / Vector2(b._sub_viewport.size)
	return cont.get_global_rect().position + p * scale

func _run_builder(b, label: String) -> void:
	print("— %s —" % label)
	await _frames(10)
	var pad = root.get_node("/root/PadUI")
	pad.using_pad = true
	_ok(pad._cursor_enabled(), "%s: right stick works as a pointer here" % label)

	# 1) A with no port picked still does something
	var sg: Button = b._parts_palette.find_child("Btn_sight_glass_part", false, false)
	var g0 := 0
	while root.gui_get_focus_owner() != sg and g0 < 20:
		await _pad(JOY_BUTTON_DPAD_DOWN)
		g0 += 1
	await _pad(JOY_BUTTON_A)
	await _frames(3)
	_ok(b._selected_port != null and b._has_preview(), "%s: A with no port picked auto-picks one and previews" % label)
	b._cancel_preview()
	await _frames(2)

	# 2) Right-stick pointer onto a green port ring in the 3D view, A clicks it
	var view: Rect2 = b._sub_viewport_container.get_global_rect().grow(-20)
	var cands: Array = []
	for p in b._pad_ports():
		if view.has_point(_port_screen_pos(b, p)) and not b._camera.is_position_behind(p.global_position):
			cands.append(p)
	_ok(not cands.is_empty(), "%s: %d green port ring(s) on screen" % [label, cands.size()])
	var clicked = null
	var tries := 0
	for target in cands:
		if tries >= 6:
			break
		tries += 1
		if b._selected_port != null and is_instance_valid(b._selected_port) \
				and b._selected_port.state == PortIndicator3D.PortState.SELECTED:
			b._selected_port.set_state(PortIndicator3D.PortState.AVAILABLE)
		b._selected_port = null
		await _pointer_to(pad, _port_screen_pos(b, target))
		await _pad(JOY_BUTTON_A)
		await _frames(4)
		if b._selected_port == target:
			clicked = target
			break
	_ok(clicked != null, "%s: A in pointer mode clicks a green port ring in 3D (%d tried)" % [label, tries])

	# 3) One D-pad press leaves pointer mode AND moves the highlight
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_ok(not pad._cursor_mode, "%s: D-pad leaves pointer mode" % label)
	var f = root.gui_get_focus_owner()
	_ok(f != null and f.get_parent() == b._parts_palette, "%s: …and the parts list is highlighted in the same press" % label)

	# 4) D-pad to the valve: pointer follows; A (and A-as-mouse-click) picks it
	var vb: Button = b._parts_palette.find_child("Btn_butterfly_valve", false, false)
	var guard := 0
	while root.gui_get_focus_owner() != vb and guard < 20:
		await _pad(JOY_BUTTON_DPAD_DOWN)
		guard += 1
	_ok(root.gui_get_focus_owner() == vb, "%s: D-pad reaches the butterfly valve" % label)
	_ok(vb.get_global_rect().has_point(pad._pointer), "%s: pointer moved onto the highlighted part" % label)
	await _pad(JOY_BUTTON_A)
	await _frames(3)
	_ok(b._has_preview() and b._preview_part_def.inventory_key == "butterfly_valve", "%s: A previews the highlighted part" % label)
	var n0: int = b._placed_models.size()
	await _pad(JOY_BUTTON_A)
	await _frames(3)
	_ok(not b._has_preview() and b._placed_models.size() == n0 + 1, "%s: A again places it" % label)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	root.get_node("/root/PartsInventory").add("butterfly_valve", 4)
	root.get_node("/root/PartsInventory").add("sight_glass_part", 4)
	var fv = null
	for n in get_nodes_in_group("fermentor_tanks"):
		if int(n.get("tank_id")) == 1:
			fv = n
	var fi = null
	for c in fv.get_children():
		if c.has_method("_launch_parts_builder"):
			fi = c
	_ok(fi != null, "found FV 1's interaction")
	fi._launch_parts_builder("bottom_cone")
	var b = current_scene.find_child("PartsBuilder3D", true, false)
	_ok(b != null, "parts builder opened from FV 1")
	if b:
		await _run_builder(b, "FV builder")
		b._close()
		await _frames(5)
	# (The multi-tank "3D Plumbing" builder was removed 2026-11-25 — tanks are
	# connected in 2D PlumbingMode now; only the single-tank builder is 3D.)
	print("builder_pad_real_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
