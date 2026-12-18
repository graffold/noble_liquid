# tools/_taproom_perf.gd — frame-time benchmark for a busy taproom (vsync off).
# Adds load in stages and prints avg / p95 / max frame ms + process time per stage:
#   A  empty open taproom
#   B  + 10 pints waiting on the bar (BarPintRail)
#   C  + 14 seated customers drinking (PintGlassView draining + lace)
#   D  + 10 used glasses left out (LooseGlassesView glow)
#   E  + serve-feedback labels popping (the floating ★ ratings)
# Windowed:  godot --path . res://tools/_taproom_perf.tscn
extends Node

func _stage(name: String, frames: int = 240) -> void:
	var tree := get_tree()
	for i in 30:                      # settle
		await tree.process_frame
	var ts: Array = []
	var proc := 0.0
	var last := Time.get_ticks_usec()
	for i in frames:
		await tree.process_frame
		var now := Time.get_ticks_usec()
		ts.append(float(now - last) / 1000.0)
		last = now
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	ts.sort()
	var avg := 0.0
	for t in ts:
		avg += t
	avg /= ts.size()
	print("PERF %-34s avg %6.2f ms  p95 %6.2f  max %6.2f  process %5.2f ms  objs %d  draw %d" % [
		name, avg, ts[int(ts.size() * 0.95)], ts[ts.size() - 1], proc / frames,
		Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])

func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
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
	if sp:
		sp.set_process(false)
	var player := main.find_child("Player", true, false) as Node2D
	player.global_position = Vector2(1600, 400)
	await _stage("A empty open taproom")

	var look := {"glass_var": "shaker_pint", "real_key": "shaker_pint", "liquid_oz": 13.0, "foam_oz": 3.0,
		"capacity_oz": 16.0, "beer_color": Color(0.93, 0.62, 0.16), "glass_h": 300.0, "base_hw": 52.0, "top_hw": 66.0}
	var om = get_node("/root/OrderManager")
	for i in 10:
		om.stage_pint({"beer_name": "Haze Daze", "style": "new_england_ipa", "glass_id": "shaker_pint",
			"srm": 5.0, "label_color": "#3c9a3c", "look": look.duplicate()})
	await _stage("B +10 pints waiting on bar")

	var cust_scene: PackedScene = load("res://scenes/taproom/customer_base.tscn")
	var seats: Array = []
	for x in [1392.0, 1452.0, 1512.0, 1572.0, 1632.0, 1692.0]:
		seats.append(Vector2(x, 285.0))
	for c in [Vector2(1450, 340), Vector2(1650, 340)]:
		for off in [Vector2(-34, 0), Vector2(34, 0), Vector2(0, -34), Vector2(0, 34)]:
			seats.append(c + off)
	var custs: Array = []
	for i in seats.size():
		var c = cust_scene.instantiate()
		main.add_child(c)
		c.set_seat(seats[i], seats[i])
		c.global_position = seats[i]
		c._state = c.CustomerState.DRINKING
		c._show_drinking_glass({"glass_id": "shaker_pint", "srm": 5.0, "beer_quality": 90.0, "look": look.duplicate()}, 60.0, 0.0)
		custs.append(c)
	await _stage("C +14 customers drinking")

	var fi = get_node("/root/FloorInventory")
	for i in 10:
		fi.leave_glass({"glass_id": "shaker_pint", "look": look.duplicate(), "beer_quality": 80.0},
			Vector2(1450 + i * 30, 500 + (i % 2) * 20), 0.0)
	await _stage("D +10 used glasses out (glow)")

	for i in 6:
		for c in custs:
			c._show_serve_feedback("new_england_ipa", 80.0, 75.0)
		await _stage("E feedback labels burst %d" % i, 40)
	get_tree().quit()
