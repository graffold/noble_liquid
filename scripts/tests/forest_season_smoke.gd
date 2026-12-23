# forest_season_smoke.gd — the forest in winter: on a snow day Mill Creek and the pond
# freeze but the brooks from the brewery's springs keep running, snow lies on the ground
# and your boots leave prints in it. Each season has its own light and air.
# Run:  Godot --headless --path . -s res://scripts/tests/forest_season_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[SEASON] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _forest(season: int, condition: int) -> Node:
	root.get_node("TimeManager").current_season = season
	root.get_node("WeatherManager").condition = condition
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	paused = false
	for i in 10:
		await physics_frame
	return forest

func _leave(forest: Node) -> void:
	current_scene = null
	forest.queue_free()
	await process_frame
	await process_frame

## Walk the player east from `from`; how many prints did it leave?
func _prints(forest: Node, from: Vector2) -> int:
	var ts = root.get_node("TrailState")
	ts.snow_prints.clear()
	var player := forest.get_node("World/Player") as Node2D
	player.global_position = from
	forest._last_walk_pos = Vector2.INF
	for i in 20:
		forest._walk_the_ground(player, from + Vector2(i * 10.0, 0))
	return ts.snow_prints.size()

func _run() -> void:
	for i in 3:
		await process_frame
	var FG = load("res://scripts/forest/forest_ground.gd")
	var TS = load("res://scripts/forest/trail_state.gd")
	FG.ensure_built()
	var meadow := Vector2(1700, 3650)
	var river := Vector2(4400, 3480)

	# ── a snow day ──
	var forest: Node = await _forest(0, 4)
	_check(FG.ice_at(river) and FG.passable(river), "Mill Creek is ice: walk across")
	_check(FG.ice_at(FG.POND.c), "the Reed pond is ice")
	_check(FG.is_spring_fed("Falls brook") and FG.is_spring_fed("Crag brook") and not FG.is_spring_fed("Mill Creek") and not FG.is_spring_fed("Pond run"),
			"the falls + crag brooks are the ones from brewery springs")
	for l in FG.lines():
		if not bool(l.spring):
			continue
		var mid: Vector2 = l.pts[l.pts.size() / 2]
		_check(FG.water_code(mid) != 0 and not FG.ice_at(mid) and FG.passable(mid) and FG.water_speed(mid) == FG.BROOK_SPEED,
				"%s still runs, and you can wade it" % l.name)
		_check(FG.hint_at(mid).contains("never freezes"), "%s says why" % l.name)
	for w in TS.SPRINGS:
		_check(not FG.ice_at(TS.SPRINGS[w].pos), "%s isn't frozen" % TS.SPRINGS[w].name)
	var floor_mat: ShaderMaterial = forest._ground._floor_mat
	if floor_mat:
		_check(float(floor_mat.get_shader_parameter("snow")) == 1.0, "snow lies on the ground")
	var n: int = _prints(forest, meadow)
	_check(n >= 5, "boots leave prints in it (%d)" % n)
	_check(forest.get_node_or_null("World/ForestSeason/Air") != null, "it's snowing")
	await _leave(forest)

	# ── every season its own light ──
	var lights: Dictionary = {}
	for season in 4:
		forest = await _forest(season, 1)
		lights[(forest.get_node("World") as Node2D).modulate] = true
		_check(_prints(forest, meadow) == 0, "season %d, no snow: no snow prints" % season)
		_check((forest.get_node_or_null("World/ForestSeason/Air") != null) == (season != 0), "season %d: what's in the air" % season)
		await _leave(forest)
	_check(lights.size() == 4, "four seasons, four lights")
	root.get_node("TrailState").snow_prints.clear()
	print("[SEASON] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
