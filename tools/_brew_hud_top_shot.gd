# _brew_hud_top_shot.gd — loads the KO-test slot (a brew mid-day, so the Brew Day
# bar is up), walks the player to the tap row at the top of the room and checks the
# top taps are no longer hidden under the bar (user 12-08). Doesn't save.
# Windowed: Godot --path . --resolution 1280x720 -s res://tools/_brew_hud_top_shot.gd -- <out.png>
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	var ss = root.get_node("SaveSystem")
	var gm = root.get_node("GameManager")
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	ss.load_game()
	gm.is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await process_frame
	var huds := get_nodes_in_group("brew_day_hud")
	_check(huds.size() > 0, "brew-day bar is up")
	var taps: Array = get_nodes_in_group("tap_slot")
	_check(taps.size() > 0, "taps found (%d)" % taps.size())
	var top_tap: Node2D = null
	for t in taps:
		if t is Node2D and (top_tap == null or t.global_position.y < top_tap.global_position.y):
			top_tap = t
	var player = current_scene.find_child("Player", true, false)
	if player and top_tap:
		player.global_position = top_tap.global_position + Vector2(-60, -60)   # by the glass sink, camera at its top
	for i in range(120):
		await process_frame
	var cover: float = 0.0
	for h in huds:
		cover = maxf(cover, h.offset.y + 52.0)
	if top_tap:
		var sy: float = top_tap.get_global_transform_with_canvas().origin.y
		print("  top tap screen y = %.1f, bar covers to %.1f" % [sy, cover])
		_check(sy > cover, "top tap is below the bar")
	# Nothing in the taproom (glass sink, glass shelves, taps…) half under the bar.
	var vs: Vector2 = root.get_visible_rect().size
	var clipped: Array = []
	var room := current_scene.get_node_or_null("World/Taproom")
	if room:
		for s in room.find_children("*", "Sprite2D", true, false):
			var sp := s as Sprite2D
			if sp.texture == null or not sp.is_visible_in_tree():
				continue
			var r: Rect2 = sp.get_global_transform_with_canvas() * sp.get_rect()
			if r.end.x < 0 or r.position.x > vs.x or r.size.y > 400:
				continue
			if r.position.y < cover - 1.0 and r.end.y > cover + 1.0:
				clipped.append("%s (top %.0f)" % [String(sp.get_parent().name) + "/" + String(sp.name), r.position.y])
	print("  clipped by the bar: ", clipped)
	_check(clipped.is_empty(), "no taproom art half-hidden under the bar")
	var bg = huds[0].get_node_or_null("HudBG") if huds.size() > 0 else null
	if bg:
		print("  bar alpha by the sink = %.2f" % bg.modulate.a)
	if out != "":
		var img := root.get_texture().get_image()
		print("SAVE %s -> %s" % [out, "OK" if img and img.save_png(out) == OK else "ERR"])
	# Walk away from the top → the bar goes solid again.
	if player and bg:
		player.global_position = top_tap.global_position + Vector2(-60, 350)
		for i in range(90):
			await process_frame
		var py: float = player.get_global_transform_with_canvas().origin.y
		print("  player screen y away from the top = %.1f" % py)
		_check(bg.modulate.a > 0.9, "bar solid with the player clear of it (%.2f)" % bg.modulate.a)
	print("brew_hud_top_shot: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
