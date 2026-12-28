# tools/_hud_grip_shot.gd — the service HUDs can be moved + resized (user 12-08).
# Loads the "Taproom test" save READ-ONLY, opens the taproom, drives real mouse events
# at the order-tickets + pints-ready panels, prints CHECK lines + takes shots. Backs up
# and restores user://hud_layout.cfg so the player's own layout is untouched.
#   godot --path . res://tools/_hud_grip_shot.tscn -- <out_dir>
extends Node

const SLOT := 4
var _out := "user://"
var _fails := 0

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(nm))

func _mouse(btn: int, pressed: bool, at: Vector2, dbl := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = pressed
	e.double_click = dbl
	e.position = at
	e.global_position = at
	if pressed and btn == MOUSE_BUTTON_LEFT:
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)
	await _frames(2)

func _move(at: Vector2, held := true) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(e)
	await _frames(2)

## A panel's on-screen centre (through its layer's transform).
func _on_screen(g) -> Rect2:
	var r: Rect2 = g.panel.get_rect()
	var l: CanvasLayer = g.layer
	return Rect2(l.offset + r.position * l.scale.x, r.size * l.scale.x)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	var cfg_had := FileAccess.file_exists(HudGrip.CFG)
	var cfg_was := FileAccess.get_file_as_string(HudGrip.CFG) if cfg_had else ""
	if cfg_had:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(HudGrip.CFG))
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1          # never write the test save
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	tree.paused = false
	gm.enter_taproom()
	await _frames(120)
	tree.paused = false
	var main := tree.current_scene
	var tk = main.find_child("OrderTicketsHUD", true, false)
	var pr = main.find_child("PintsReadyHUD", true, false)
	var gt = tk.get_node_or_null("HudGrip") if tk else null
	var gp = pr.get_node_or_null("HudGrip") if pr else null
	_check("order tickets HUD has a grip", gt != null)
	_check("pints-ready HUD has a grip", gp != null)
	if gt == null or gp == null:
		_finish(cfg_had, cfg_was)
		return
	await _shot("hud_default.png")
	# drag the tickets panel 300 left, 120 down
	var a: Rect2 = _on_screen(gt)
	var p0 := a.get_center()
	await _move(p0, false)
	await _mouse(MOUSE_BUTTON_LEFT, true, p0)
	for i in 6:
		await _move(p0 + Vector2(-50, 20) * (i + 1))
	await _mouse(MOUSE_BUTTON_LEFT, false, p0 + Vector2(-300, 120))
	var b: Rect2 = _on_screen(gt)
	_check("drag moves the order tickets", b.position.distance_to(a.position + Vector2(-300, 120)) < 3.0, "%s → %s" % [a.position, b.position])
	# wheel over it: bigger, top-right stays put
	for i in 4:
		await _mouse(MOUSE_BUTTON_WHEEL_UP, true, b.get_center())
		await _mouse(MOUSE_BUTTON_WHEEL_UP, false, b.get_center())     # a real wheel sends both
	var c: Rect2 = _on_screen(gt)
	_check("wheel makes it bigger", gt.s > 1.3 and c.size.x > b.size.x * 1.3, "s=%.2f" % gt.s)
	var cr := Vector2(c.end.x, c.position.y)
	var br := Vector2(b.end.x, b.position.y)
	_check("growing keeps its top-right corner", cr.distance_to(br) < 3.0, "%s vs %s" % [cr, br])
	# pints panel: drag its corner out → bigger, bottom-centre stays put
	var d: Rect2 = _on_screen(gp)
	var corner := d.end - Vector2(4, 4)
	await _move(corner, false)
	await _mouse(MOUSE_BUTTON_LEFT, true, corner)
	var bc0 := Vector2(d.get_center().x, d.end.y)
	for i in 5:
		await _move(corner + (corner - bc0).normalized() * 30.0 * (i + 1))
	await _mouse(MOUSE_BUTTON_LEFT, false, corner + (corner - bc0).normalized() * 150.0)
	var e: Rect2 = _on_screen(gp)
	_check("corner drag sizes the pints panel", gp.s > 1.2, "s=%.2f" % gp.s)
	_check("its bottom-centre stays put", Vector2(e.get_center().x, e.end.y).distance_to(bc0) < 3.0)
	await _frames(5)
	await _shot("hud_moved_sized.png")
	# remembered between sessions
	var cf := ConfigFile.new()
	_check("layout saved", cf.load(HudGrip.CFG) == OK and absf(float(cf.get_value("order_tickets_right", "scale", 1.0)) - gt.s) < 0.01)
	# shrink limit + reset
	gt.set_scale_factor(0.1)
	_check("can't shrink past 60%", absf(gt.s - HudGrip.MIN_S) < 0.001)
	await _mouse(MOUSE_BUTTON_RIGHT, true, _on_screen(gt).get_center())
	await _mouse(MOUSE_BUTTON_RIGHT, false, _on_screen(gt).get_center())
	_check("right-click resets it", gt.s == 1.0 and gt.off == Vector2.ZERO and _on_screen(gt).position.distance_to(a.position) < 1.0)
	# can't be thrown off screen
	gp.off = Vector2(99999, 99999)
	gp._apply()
	var vs := get_viewport().get_visible_rect().size
	var f: Rect2 = _on_screen(gp)
	_check("can't be pushed off screen", f.position.x < vs.x and f.position.y < vs.y, str(f))
	gp.reset()
	_finish(cfg_had, cfg_was)

func _finish(had: bool, was: String) -> void:
	var p := ProjectSettings.globalize_path(HudGrip.CFG)
	if had:
		var fa := FileAccess.open(HudGrip.CFG, FileAccess.WRITE)
		fa.store_string(was)
		fa.close()
	elif FileAccess.file_exists(HudGrip.CFG):
		DirAccess.remove_absolute(p)
	print("CHECKS DONE fails=%d" % _fails)
	get_tree().quit()
