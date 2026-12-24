# order_tickets_side_test.gd — Waiting Orders starts on the right side of the screen,
# stays on it as the list fills, and drops below the Yeast Lab card when that's showing.
# Run:  Godot --headless --path . -s res://scripts/tests/order_tickets_side_test.gd
extends SceneTree

const CFG := "user://hud_layout.cfg"
var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TICKETS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	await process_frame
	var had := FileAccess.file_exists(CFG)      # the player's own layout goes back after
	var was := FileAccess.get_file_as_string(CFG) if had else ""
	var cf := ConfigFile.new()                  # a place saved back when it was on the left
	cf.set_value("order_tickets", "offset", Vector2(700, 0))
	cf.save(CFG)
	root.size = Vector2i(1280, 720)
	var room := Node2D.new()
	root.add_child(room)
	current_scene = room
	var hud = load("res://scripts/taproom/order_tickets_hud.gd").new()
	room.add_child(hud)
	await _frames(5)
	var vw := root.get_visible_rect().size.x
	var r: Rect2 = hud.get_final_transform() * hud._panel.get_global_rect()
	_check(absf(r.end.x - (vw - 12.0)) < 1.0 and r.position.x > vw * 0.5, "starts on the right (%s)" % r)
	var wide := Control.new()
	wide.custom_minimum_size = Vector2(320, 40)
	hud._list.add_child(wide)
	await _frames(3)
	r = hud.get_final_transform() * hud._panel.get_global_rect()
	_check(absf(r.end.x - (vw - 12.0)) < 1.0, "a wide ticket grows it inward (%s)" % r)

	var yh = root.get_node("/root/YeastHud")
	yh.set_process(false)
	yh._panel.visible = true
	await _frames(3)
	r = hud._panel.get_global_rect()
	_check(not r.intersects(yh._panel.get_global_rect()), "clear of the Yeast Lab card")
	yh._panel.visible = false
	await _frames(3)
	_check(hud._panel.position.y == hud.TOP, "back up when the card goes")
	room.queue_free()
	if had:
		FileAccess.open(CFG, FileAccess.WRITE).store_string(was)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	print("[TICKETS] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail else 0)
