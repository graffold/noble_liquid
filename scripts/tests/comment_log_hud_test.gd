# comment_log_hud_test.gd — the taproom comment log is a slim see-through ticker along the
# top: comments slide past, hold still under the mouse, cross off for good with a click,
# and the strip drags by its title and remembers where it was put.
# Run:  Godot --headless --path . -s res://scripts/tests/comment_log_hud_test.gd
extends SceneTree

const CFG := "user://hud_layout.cfg"
var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CLOG] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _button(btn: int, down: bool, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = down
	e.position = at
	e.global_position = at
	root.push_input(e, true)      # already in screen coords (headless windows are tiny)
	await _frames(2)

func _move(at: Vector2, held := false) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	root.push_input(e, true)      # already in screen coords (headless windows are tiny)
	await _frames(2)

func _on_screen(c: Control, l: CanvasLayer) -> Rect2:
	return l.get_final_transform() * c.get_global_rect()

func _open() -> CanvasLayer:
	var l = load("res://scripts/taproom/taproom_comment_log.gd").new()
	root.add_child(l)
	await _frames(4)
	return l

func _run() -> void:
	await process_frame
	var had := FileAccess.file_exists(CFG)      # the player's own layout goes back after
	var was := FileAccess.get_file_as_string(CFG) if had else ""
	if had:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	root.size = Vector2i(1280, 720)
	Engine.max_fps = 60
	var log = await _open()
	var r := _on_screen(log._panel, log)
	_check(r.position == Vector2.ZERO and r.size.x > 1200.0, "along the top of the screen (%s)" % r)
	_check(r.size.y <= 30.0, "slim (%d px)" % int(r.size.y))
	_check((log._panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a < 0.6, "see-through")

	for i in 4:
		log.append_comment("B%d Regular" % i, "American Pale Ale · Q84 · ★★★★☆ — Loved it.")
	await _frames(4)
	_check(log._items.size() == 1, "comments come on one at a time")
	var x0: float = log._items[0].btn.position.x
	Engine.time_scale = 6.0
	await _frames(60)
	_check(log._items[0].btn.position.x < x0 - 100.0, "and slide to the left")
	_check(_on_screen(log._panel, log).size.y <= 30.0, "still slim with comments")

	Engine.time_scale = 1.0
	var at: Vector2 = _on_screen(log._items[0].btn, log).get_center()
	await _move(at)
	await _frames(3)
	x0 = log._items[0].btn.position.x
	await _frames(20)
	_check(log._items[0].btn.position.x == x0, "holds still under the mouse")
	var id: int = log._items[0].id
	await _button(MOUSE_BUTTON_LEFT, true, at)
	await _button(MOUSE_BUTTON_LEFT, false, at)
	_check(log.state.unread_count() == 3, "clicking a comment crosses it off")
	await _move(Vector2(600, 500))

	# All four go by, then come round again, except the crossed one. A late one jumps in.
	Engine.time_scale = 20.0
	var came := {}
	for i in 400:
		await process_frame
		if i == 200:
			came.clear()
			log.append_comment("T1 Whale", "New one")
		for it in log._items:
			came[it.id] = true
	_check(came.size() == 4 and not came.has(id), "the rest keep coming round, with the new one (%s)" % [came.keys()])
	var gaps := true
	for i in range(1, log._items.size()):
		gaps = gaps and log._items[i].btn.position.x >= log._items[i - 1].btn.position.x + log._items[i - 1].btn.size.x
	_check(gaps, "comments never overlap")
	Engine.time_scale = 1.0

	var p0 := Vector2(40, 12)          # on the title
	await _move(p0)
	await _button(MOUSE_BUTTON_LEFT, true, p0)
	await _move(p0 + Vector2(10, 100), true)
	await _move(p0 + Vector2(20, 200), true)
	await _button(MOUSE_BUTTON_LEFT, false, p0 + Vector2(20, 200))
	var moved := _on_screen(log._panel, log)
	_check(moved.position.distance_to(Vector2(20, 200)) < 3.0, "drags by its title (to %s)" % moved.position)

	log.queue_free()
	await _frames(2)
	log = await _open()
	_check(_on_screen(log._panel, log).position.distance_to(moved.position) < 3.0, "opens where it was left")
	log.queue_free()
	if had:
		FileAccess.open(CFG, FileAccess.WRITE).store_string(was)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	print("[CLOG] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail else 0)
