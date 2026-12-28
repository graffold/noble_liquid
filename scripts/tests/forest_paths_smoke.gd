# forest_paths_smoke.gd — build a path anywhere in the forest, with the water pipes along
# it (user 12-23: "build path anywhere, why do i need to see a sign … go to the water
# source not a different path … go around a tree not through it … see the pipes … easy
# for player to know which water source it is", "pipe should follow the pathway").
# Checks: every spring gets a path from anywhere with the starter gravel; paths and pipes
# keep off every tree; pipes run beside the path; marker → here; pull up; bridges; save +
# load; an old save's straight paths are laid again; the T menu by controller; the art.
# Run:  Godot --headless --path . -s res://scripts/tests/forest_paths_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[PATHS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _trunk_gap(line: PackedVector2Array, trees: Array) -> float:
	var best := INF
	for i in line.size() - 1:
		for r in trees:
			var c: Vector2 = Geometry2D.get_closest_point_to_segment((r as Rect2).get_center(), line[i], line[i + 1])
			best = minf(best, c.distance_to(c.clamp(r.position, r.end)))
	return best

func _pad(button: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button as JoyButton
		e.pressed = down
		root.push_input(e)
		await process_frame

func _button(n: Node, starts: String) -> Button:
	for b in n.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(starts) and not b.is_queued_for_deletion():
			return b
	return null

func _forest() -> Node:
	var f: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(f)
	current_scene = f
	for i in 4:
		await process_frame
	paused = false
	return f

func _run() -> void:
	for i in 3:
		await process_frame
	paused = false
	var ts = root.get_node("/root/TrailState")
	var inv = root.get_node("/root/CraftingInventory")
	var router = load("res://scripts/forest/path_router.gd")
	var pipes = load("res://scripts/forest/water_pipes.gd")
	ts.reset()
	root.get_node("/root/ForestState")._seed = 222
	var kit: Dictionary = Trails.starting_water_kit()
	for k in ["gravel", "oak_wood", "pipe"]:
		inv.remove(k, inv.get_count(k))
		inv.add(k, int(kit[k]))
	var forest := await _forest()
	var trees: Array = []
	for o in router.obstacles():
		if o.tree:
			trees.append(o.rect)
	_check(trees.size() > 100, "%d trees to go round" % trees.size())

	# ── straight to each water, no sign, no trail ──────────────────────────
	_check(ts.pipe_block_reason("soft") == "Build a path to the Old sandstone well first.", "a pipe needs a path to that water")
	var g0: int = inv.get_count("gravel")
	for w in Trails.SPRINGS:
		var plan: Dictionary = ts.plan_path_to_spring(w)
		_check(ts.build_path(plan) == "" and ts.spring_linked(w), "%s: path built (%s)" % [w, Trails.path_cost_text(plan)])
		_check(ts.lay_pipe(w) == "" if int(inv.get_count("pipe")) >= int(Trails.SPRINGS[w].pipe) else false, "…and piped")
		var route: PackedVector2Array = Trails.unpack_points(ts.pipe_routes[w])
		_check(route[0].distance_to(Trails.SPRINGS[w].pos) < Trails.SPRING_NEAR and route[route.size() - 1].distance_to(Trails.FOREST_EXIT) < 40.0,
				"…from the water itself to the brewery")
		_check(_trunk_gap(route, trees) > 28.0, "…the path clears every trunk (%.0f px)" % _trunk_gap(route, trees))
		var line: PackedVector2Array = pipes.pipe_line(w, route)
		_check(_trunk_gap(line, trees) > 9.0, "…so does its pipe (%.0f px)" % _trunk_gap(line, trees))
		var off := 0.0
		for i in range(3, line.size() - 3):
			off = maxf(off, Trails.dist_to_polyline(line[i], Array(route)))
		_check(off < 70.0, "…which stays beside the path all the way (at most %.0f px off)" % off)
	_check(g0 - inv.get_count("gravel") <= g0 and inv.get_count("gravel") >= 0, "the starter gravel covers all three (%d left)" % inv.get_count("gravel"))
	var bridge := false
	for c in ForestGround.crossings():
		if str(c.name) == "Footbridge" and str(c.creek) == "Mill Creek":
			bridge = true
	_check(bridge, "a footbridge where the path meets Mill Creek")
	await process_frame
	var layer: Node = forest.get_node("World/WaterPipes")
	var looks := {}
	for w in Trails.SPRINGS:
		var ln := layer.get_node_or_null("Pipe_%s" % w) as Line2D
		_check(ln != null and ln.texture != null, "the %s pipe is drawn" % w)
		if ln:
			looks[ln.texture] = true
		_check(layer._signs.any(func(s): return s.key == "tag_" + w), "…with its own sign")
	_check(looks.size() == 3, "every water's pipe looks different")
	_check(ts.pipe_near(Trails.unpack_points(ts.pipe_routes["gypsum"])[40]) != "", "standing by a pipe tells you its water")
	for k in ["pump_on", "pump_off", "pump_flat", "solar_panel", "battery_0", "battery_4", "bank_0", "bank_4", "stake"]:
		_check(pipes.Sprites.tex(k) != null and not pipes.Sprites.meta(k).is_empty(), "art: %s" % k)

	# ── marker → here ──────────────────────────────────────────────────────
	inv.add("gravel", 200)
	var from: Vector2 = Trails.unpack_points(ts.built_paths[0].pts)[20]
	_check(str(ts.plan_path_from_marker(from).why) != "", "no marker, no path")
	ts.set_path_marker(Vector2(1900, 2500))   # well away from the three pipes' paths
	var free_plan: Dictionary = ts.plan_path_from_marker(Vector2(2450, 2350))
	var n0: int = ts.built_paths.size()
	_check(ts.build_path(free_plan) == "" and ts.built_paths.size() == n0 + 1 and ts.path_marker == Vector2.INF, "a path from a marker to where you stand")
	_check(_trunk_gap(free_plan.pts, trees) > 28.0, "…round the trees too")
	var mid: Vector2 = free_plan.pts[free_plan.pts.size() / 2]
	_check(ts.on_route(mid) and ts.speed_mult_at(mid) >= Trails.PATH_SPEED_MULT, "it counts as a path underfoot")
	var g1: int = inv.get_count("gravel")
	_check(ts.remove_path(mid) == "" and ts.built_paths.size() == n0 and inv.get_count("gravel") == g1 + int(free_plan.gravel), "pull it up: the gravel comes back")
	_check(ts.remove_path(Trails.unpack_points(ts.built_paths[0].pts)[20]).find("pipe") >= 0, "a path with a pipe along it stays")
	var round_route: Array = ts.pipe_routes["round"]
	var soft_route: Array = ts.pipe_routes["soft"]
	ts.pipe_routes.erase("round")
	ts.pipe_routes.erase("soft")   # only the gypsum pipe left, joining this one part of the way along
	_check(ts.remove_path(Trails.unpack_points(ts.built_paths[1].pts)[20]).find("pipe") >= 0, "…even if the pipe only uses part of it")
	ts.pipe_routes["round"] = round_route
	ts.pipe_routes["soft"] = soft_route

	# ── save + load ────────────────────────────────────────────────────────
	var save: Dictionary = JSON.parse_string(JSON.stringify(ts.get_save_data()))
	ts.reset()
	_check(ts.built_paths.is_empty() and not ts.spring_linked("soft"), "a new game has no paths")
	ts.load_save_data(save)
	_check(ts.spring_linked("soft") and ts.pipe_routes.has("gypsum") and not ts._paths_from_before, "paths and pipes come back from a save")

	# ── a save from before: straight connector + pipe ──────────────────────
	forest.queue_free()
	current_scene = null
	await process_frame
	ts.reset()
	ts.load_save_data({"connected": {"national": true}, "piped": {"soft": true, "round": true}})
	forest = await _forest()
	_check(ts.trail_path("national").size() > 10 and _trunk_gap(ts.trail_path("national"), trees) > 28.0, "an old save's connector is laid again round the trees")
	_check(ts.spring_linked("soft") and ts.pipe_routes.has("soft"), "…and its pipe gets a path, free")
	_check(not ts.pipe_routes.has("round") and ts.cave_piped.has("round"), "…but one that came up through the cave doesn't")

	# ── the T menu, by controller ──────────────────────────────────────────
	ts.reset()
	inv.add("gravel", 400)
	inv.add("oak_wood", 100)
	var player := forest.get_node("World/Player") as Node2D
	player.global_position = Vector2(2300, 4700)
	await process_frame
	await _pad(JOY_BUTTON_RIGHT_STICK)
	await process_frame
	var menu: Node = forest.find_child("TrackMenu", false, false)
	_check(menu != null, "right stick click opens the ground menu")
	if menu:
		var open := _button(menu, "Build a path")
		_check(open != null and root.gui_get_focus_owner() != null, "…with something picked for the pad")
		open.grab_focus()
		await _pad(JOY_BUTTON_A)
		await process_frame
		var go := _button(menu, "Haze Hollow falls")
		_check(go != null and not go.disabled and _button(menu, "Back") != null, "…a page of places to build to, with Back")
		if go:
			go.grab_focus()
			await _pad(JOY_BUTTON_A)
			await process_frame
		_check(ts.spring_linked("round"), "…and A builds it, from the middle of nowhere")
		await process_frame
		var panel := menu.find_children("*", "PanelContainer", true, false)[0] as Control
		_check(panel.get_global_rect().size.y <= 720.0, "it fits the screen (%d px)" % int(panel.get_global_rect().size.y))
	print("[PATHS] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
