# tools/_cust_route_test.gd — real walk-ins from the door (Taproom test save):
#   1 nobody's path enters the cold room (walls) on the way in or out
#   2 early game: most orders are beers actually ON TAP
#   3 a forklift parked on the walkway → the guest gripes + TaproomReputation logs it
#   4 customers draw in front of the 3D bar (z above the bar sprite)
# Saves a mid-walk screenshot. Read-only.  godot --path . res://tools/_cust_route_test.tscn -- <out.png>
extends Node

var _fails := 0
func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _ready() -> void:
	var out := "user://cust_route.png"
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 4
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in 90:
		await tree.process_frame
	var main := tree.current_scene
	main._apply_mode_lighting(true)
	main._open_taproom_systems()
	var sp = main.find_child("*Spawner*", true, false)
	sp.set_process(false)
	var fi = get_node("/root/FloorInventory")
	fi.loose_glasses.clear()
	var rep = get_node("/root/TaproomReputation")
	rep.reset_day()
	var cr: Array = get_node("/root/SiteGrid").cold_rect
	var cold := Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3]))
	print("  day ", CustomerBase.playthrough_day(), "  on-tap chance ", CustomerBase.on_tap_order_chance())
	var on_tap: Array = []
	for slot in tree.get_nodes_in_group("tap_slot"):
		if slot.connected_keg != null:
			on_tap.append(str(slot.get_parent()._current_beer_style()))
	print("  on tap: ", on_tap)

	# ── walk-ins ──
	Engine.time_scale = 8.0
	var custs: Array = []
	for i in 8:
		sp._spawn_specific(0)
		custs.append(sp._active_customers[sp._active_customers.size() - 1])
		for k in 20:
			await tree.process_frame
	var inside := 0
	var shot_done := false
	for f in 900:
		await tree.process_frame
		for c in custs:
			if is_instance_valid(c) and cold.has_point(c.global_position):
				inside += 1
		if not shot_done and f == 40:
			Engine.time_scale = 0.0
			for cam0 in main.find_children("*", "Camera2D", true, false):
				(cam0 as Camera2D).enabled = false
			var cam := Camera2D.new()
			cam.global_position = Vector2(1300, 650)
			cam.zoom = Vector2(0.9, 0.9)
			main.add_child(cam)
			cam.make_current()
			for k in 3:
				await tree.process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out)
			shot_done = true
			Engine.time_scale = 8.0
		var all_seated := true
		for c in custs:
			if is_instance_valid(c) and c._state == c.CustomerState.WALKING_IN:
				all_seated = false
		if all_seated:
			break
	_ok(inside == 0, "no customer stepped inside the cold room on the way in (%d frames inside)" % inside)
	var hits := 0
	var styles: Array = []
	for c in custs:
		if is_instance_valid(c):
			styles.append(c._order_style)
			if on_tap.has(c._order_style):
				hits += 1
			_ok(c.z_index > 1, "customer draws in front of the bar sprite (z %d)" % c.z_index)
			break
	for c in custs:
		if is_instance_valid(c) and on_tap.has(c._order_style) and not styles.has(c._order_style):
			pass
	hits = 0
	styles.clear()
	for c in custs:
		if is_instance_valid(c):
			styles.append(c._order_style)
			if on_tap.has(c._order_style):
				hits += 1
	print("  orders: ", styles)
	for c in custs:
		if is_instance_valid(c):
			print("  says: ", c.speech_bubble.text if c.speech_bubble else "?", "   (wish ", c._wish_style, ")")
	var settled := custs.filter(func(c): return is_instance_valid(c) and c._settled_for != "")
	_ok(settled.size() >= 1 and settled.all(func(c): return "really want" in str(c.speech_bubble.text)), "settlers say \"I really want X… but I'll take a Y\" (%d)" % settled.size())
	var req_line: String = rep._requests_line()
	print("  report line: ", req_line)
	_ok(req_line.begins_with("📋 Most requested today:"), "day report lists the most requested styles")
	_ok(hits >= int(custs.size() * 0.5), "early game: most orders are on tap (%d / %d)" % [hits, custs.size()])
	_ok(rep._walkway_total() == 0, "clear walkway → no walkway complaints (%d)" % rep._walkway_total())

	# ── leaving: send them out, still never through the cold room ──
	inside = 0
	for c in custs:
		if is_instance_valid(c):
			c._leave("satisfied")
	for f in 900:
		await tree.process_frame
		var any := false
		for c in custs:
			if is_instance_valid(c):
				any = true
				if cold.has_point(c.global_position):
					inside += 1
		if not any:
			break
	_ok(inside == 0, "no customer cut through the cold room on the way out (%d frames inside)" % inside)

	# ── forklift parked in the walkway ──
	var fk := main.find_child("Forklift1", true, false) as Node2D
	var door := main.get_node("World/DoorToOutside") as Node2D
	fk.global_position = door.global_position + Vector2(40, -120)
	sp._release_seat(Vector2.ZERO)
	sp._spawn_specific(0)
	var c2 = sp._active_customers[sp._active_customers.size() - 1]
	for f in 900:
		await tree.process_frame
		if not is_instance_valid(c2) or c2._state != c2.CustomerState.WALKING_IN:
			break
	print("  walkway hits: ", c2._walkway_hits if is_instance_valid(c2) else "?")
	_ok(rep._walkway_total() >= 1, "forklift in the walkway → logged (%d)" % rep._walkway_total())
	rep.record_serve({"sat": 70.0, "served": "pale_ale", "wanted": "pale_ale", "pour": "perfect", "glass": 1.0})
	var fb: Array = rep.generate_day_feedback().map(func(e): return str(e.get("text", "")))
	print("  feedback: ", fb)
	_ok(fb.any(func(t): return t.begins_with("⭐ Review") and "forklift" in t), "day report: walkway review mentions the forklift (wording varies)")
	Engine.time_scale = 1.0
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	tree.quit()
