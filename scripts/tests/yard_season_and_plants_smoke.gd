# yard_season_and_plants_smoke.gd — the brewery yard has the forest's seasons (light, snow,
# boot prints, roofs), rain leaves a fifth of the water it used to, and the plants you can
# pick in the forest have their own art, a gold edge only while there's something to take,
# and answer a mouse click.
# Run:  Godot --headless --path . -s res://scripts/tests/yard_season_and_plants_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[YARD] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _open(path: String, season: int, condition: int) -> Node:
	root.get_node("TimeManager").current_season = season
	root.get_node("WeatherManager").condition = condition
	var s: Node = load(path).instantiate()
	root.add_child(s)
	current_scene = s
	paused = false
	for i in 8:
		await physics_frame
	return s

func _close(s: Node) -> void:
	current_scene = null
	var pm = root.get_node("PlayerMover")
	pm.camera = null
	pm.player = null
	s.queue_free()
	await process_frame
	await process_frame

func _walk(yard: Node) -> int:
	var ts = root.get_node("TrailState")
	ts.yard_prints.clear()
	var p := yard.get_node("World/Player") as Node2D
	p.global_position = Vector2(1200, 760)
	await physics_frame
	for i in 30:
		p.global_position += Vector2(10, 0)
		await physics_frame
	return ts.yard_prints.size()

func _run() -> void:
	for i in 3:
		await process_frame
	var FS = load("res://scripts/forest/forest_season.gd")
	var FG = load("res://scripts/forest/forest_ground.gd")
	var ts = root.get_node("TrailState")

	# ── the yard ──
	for season in 4:
		var yard: Node = await _open("res://scenes/outside.tscn", season, 4 if season == 0 else 1)
		var world := yard.get_node("World") as Node2D
		var mat := (yard.get_node("World/Grass") as ColorRect).material as ShaderMaterial
		_check(world.modulate == FS.LIGHT[season] and world.get_node_or_null("ForestSeason") != null, "season %d: the forest's light and air" % season)
		_check(mat.get_shader_parameter("season_tint") == FG.FLOOR_TINT["meadow"][season], "season %d: the forest's grass colour" % season)
		_check(float(mat.get_shader_parameter("snow")) == (1.0 if season == 0 else 0.0), "season %d: snow only on the snow day" % season)
		var prints: int = await _walk(yard)
		_check(prints >= 8 if season == 0 else prints == 0, "season %d: %d boot prints" % [season, prints])
		if season == 0:
			var overlays := 0
			for mi in yard.find_children("*", "MeshInstance3D", true, false):
				overlays += int((mi as MeshInstance3D).material_overlay != null)
			_check(overlays > 0, "snow on the roofs (%d parts)" % overlays)
			var d: Dictionary = ts.get_save_data()
			ts.yard_prints.clear()
			ts.load_save_data(d)
			_check(ts.yard_prints.size() == prints, "the prints are saved")
		await _close(yard)

	# ── the rain ──
	var ws = root.get_node("WatershedManager")
	_check(is_equal_approx(ws.RAIN_ADD, 3.0 * 0.2), "a rainy day brings a fifth of the water it did")
	var flood: Array = []
	flood.resize(ws.water.size())
	flood.fill(60.0)
	ws.load_save_data({"elevation": ws.elevation, "water": flood, "trench": ws.trench})
	_check(ws.water.max() <= ws.HOLD_MAX, "a flooded old save drains")

	# ── plants you can pick ──
	var S = load("res://scripts/forest/forage_sprites.gd")
	var missing: Array = []
	for k in FruitDB.forest_keys():
		for look in ["ripe", "some", "leaf"]:
			if not S.has("%s_%s" % [k, look]):
				missing.append("%s_%s" % [k, look])
	for k in FruitDB.volunteer_keys():
		for look in ["ripe", "leaf", "dead"]:
			if not S.has("sapling_%s_%s" % [k, look]):
				missing.append("sapling_%s_%s" % [k, look])
	for k in ["wild_herbs", "potatoes", "wild_yeast_culture", "sapling_dug", "garden_plot", "icon_pick", "icon_dig"]:
		if not S.has(k + "_ripe"):
			missing.append(k)
	_check(missing.is_empty(), "every plant has its art %s" % str(missing))

	var fs = root.get_node("ForestState")
	fs.patches.clear()
	var forest: Node = await _open("res://scenes/forest.tscn", 3, 1)
	var apple: ForageNode = null
	var cherry: ForageNode = null
	var keys := {}
	for n in forest.find_children("Forage*", "Area2D", true, false):
		var f := n as ForageNode
		if f == null:
			continue
		var key: String = f._art().sprite_key()
		keys[key] = true
		if not S.has(key):
			_check(false, "no sprite '%s' for %s" % [key, f.display_name_label])
		if f.yield_var == "apples" and apple == null:
			apple = f
		if f.yield_var == "cherries" and cherry == null:
			cherry = f
	_check(keys.size() > 20, "%d different plants in the fall woods" % keys.size())
	_check(apple.can_pick() and apple._art().sprite_key() == "apple_ripe", "apples in fall: ripe, gold edge")
	_check(not cherry.can_pick() and cherry._art().sprite_key() == "cherry_fall", "cherries in fall: turning, no edge")
	_check(PlantReadability.edge_strength(true, 500.0, 0.0) > 0.5 and PlantReadability.edge_strength(false, 5.0, 0.0) == 0.0, "the edge only means 'you can'")

	var player := forest.get_node("World/Player") as Node2D
	var carry = root.get_node("CarryState")
	carry.reset()
	var full: float = apple.patch_left()
	player.global_position = apple.global_position + Vector2(180, 0)
	_check(apple._click(apple.global_position) and apple.patch_left() == full, "a click from too far off picks nothing")
	player.global_position = apple.global_position + Vector2(50, 0)
	_check(not apple._click(apple.global_position + Vector2(300, 0)), "a click beside the tree isn't a click on it")
	_check(apple._click(apple.global_position) and apple.patch_left() < full, "a click from close by picks (%.0f → %.0f lb)" % [full, apple.patch_left()])
	root.get_node("TimeManager").current_season = 0
	cherry._refresh_visual()
	_check(cherry._art().sprite_key() == "cherry_bare" and not cherry.in_blossom(), "cherries in winter: bare")
	await _close(forest)

	print("[YARD] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
