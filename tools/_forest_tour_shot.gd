# _forest_tour_shot.gd — stills of the forest's places, for judging its art
# (the same spots every time, so before / after pictures line up).
# Run WINDOWED:  Godot --path . --resolution 1280x720 -s res://tools/_forest_tour_shot.gd -- --out=C:/path/dir [season=0..3] [flood=1|2] [ice=1] [only=name,name]
extends SceneTree

## name → [where the camera looks, zoom (1.6 = the walking view)]
const STOPS: Dictionary = {
	"entrance": [Vector2(420, 5450), 1.0],
	"charring_pit": [Vector2(600, 5050), 1.6],
	"home_woods": [Vector2(1900, 5200), 1.0],
	"range_south": [Vector2(1000, 5500), 0.8],
	"range_north": [Vector2(1080, 4600), 0.8],
	"range_all": [Vector2(1200, 5130), 0.42],
	"hollow": [Vector2(1900, 5250), 0.7],
	"crossroads": [Vector2(4800, 2900), 1.0],
	"old_growth": [Vector2(8000, 3050), 1.0],
	"crag": [Vector2(8700, 1500), 0.9],
	"boulders": [Vector2(3420, 4700), 1.0],
	"fern_hollow": [Vector2(5420, 1300), 1.0],
	"pond": [Vector2(7350, 5250), 0.8],
	"shallows": [Vector2(2400, 3330), 1.2],
	"meadow": [Vector2(3000, 2700), 1.0],
	"old_giant": [Vector2(7950, 2640), 1.1],
	"fire_tower": [Vector2(9250, 1500), 1.1],
	"ruin": [Vector2(2950, 2240), 1.4],
	"dock": [Vector2(7350, 5440), 1.2],
	"edge_nw": [Vector2(500, 400), 0.8],
	"edge_se": [Vector2(9300, 5500), 0.8],
	"brook_bridge": [Vector2(1176, 3850), 1.6],
	"old_ford": [Vector2(285, 3378), 1.4],
	"old_stones": [Vector2(4989, 3595), 1.6],
	"creek_bridge": [Vector2(3150, 3470), 1.6],    # (sample crossings: a player's own)
	"creek_log": [Vector2(4400, 3480), 1.6],
	"brook_stones": [Vector2(6520, 4350), 1.6],
	"brook_mouth": [Vector2(1250, 3480), 1.2],
	"river_fork": [Vector2(6400, 3640), 1.0],
	"brook_head": [Vector2(8740, 1480), 1.4],
	"river_long": [Vector2(5400, 3580), 0.8],
	"dam": [Vector2.ZERO, 1.2],                    # (wherever the beaver built)
	"whole": [Vector2(4880, 3000), 0.13],
}

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var dir := OS.get_user_data_dir()
	var season := 2
	var flood := -1
	var ice := false
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			dir = a.substr(6)
		elif a.begins_with("season="):
			season = int(a.substr(7))
		elif a.begins_with("flood="):
			flood = int(a.substr(6))
		elif a == "ice=1":
			ice = true
		elif a.begins_with("only="):
			only = a.substr(5).split(",")
	for i in 3:
		await process_frame
	paused = false
	var tm := root.get_node("/root/TimeManager")
	tm.current_season = season
	tm.hour = 12
	tm.minute_of_day = 720.0
	tm.hold_min = 720.0   # full daylight: we're judging the art
	root.get_node("/root/WeatherManager").condition = 1   # clear: no snow over it
	if flood >= 0:
		root.get_node("/root/WeatherManager").condition = 0
		root.get_node("/root/TrailState").grey_streak = 0 if flood < 2 else 3
	if ice:   # snow lying and the creeks frozen (with season=0)
		root.get_node("/root/WeatherManager").condition = 4
	if only.has("dam"):
		tm.day = maxi(tm.day, 20)
		root.get_node("/root/ForestLife").dam_start = 1
	for c in [["bridge", Vector2(3150, 3470)], ["log", Vector2(4400, 3480)], ["stones", Vector2(6520, 4350)]]:   # one of each a player can build
		ForestGround.ensure_built()
		var nc: Dictionary = ForestGround.nearest_creek(c[1])
		root.get_node("/root/ForestState").crossings.append({"kind": c[0], "x": nc.point.x, "y": nc.point.y,
				"tx": nc.tan.x, "ty": nc.tan.y, "hw": nc.hw, "creek": nc.name, "day": 0})
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	paused = false
	await create_timer(0.6).timeout
	var player := forest.get_node("World/Player") as Node2D
	var cam := Camera2D.new()
	forest.add_child(cam)
	await create_timer(0.6).timeout   # the game puts its own camera on the player first
	cam.make_current()
	for nm in STOPS:
		if not only.is_empty() and not only.has(nm):
			continue
		var at: Vector2 = STOPS[nm][0]
		if nm == "dam":
			at = load("res://scripts/forest/forest_life.gd").dam_site().pos
		player.global_position = at + Vector2(0, 90)
		cam.global_position = at
		cam.zoom = Vector2.ONE * float(STOPS[nm][1])
		cam.make_current()
		await create_timer(0.5).timeout   # long enough for the leaves over the player to fade
		for l in root.find_children("*", "CanvasLayer", true, false):   # no HUD or toasts over the picture
			(l as CanvasLayer).visible = false
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(dir.path_join("%s_s%d.png" % [nm, season]))
		print("[SHOT] ", nm)
	quit(0)
