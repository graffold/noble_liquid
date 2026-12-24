# forest_map_smoke.gd — the forest's zoomed-in camera + your hand-drawn map
# (ForestMapState / ForestMapView, user 12-15: "for the forest, lets have the view
# zoomed in, and if the player goes on the sight seeing spots or high up they can
# have a drawn map of what that area looks like, and mark water sources and where
# certain trees or plants grow").
# Checks: what counts as high (summits 3, overlook / stand / range 2, trail spots 1,
# the forest floor nothing); higher sees further; the forest camera starts zoomed in;
# walking puts the ground round you on the map (and on the forest loading screen);
# walking onto a lookout sketches the area round it (and only that), with the hint;
# the markers in it (water, trees with species + age, plants / fruit); the map opens
# from the lookout (not from the floor), filters, takes pad focus, B closes it and
# unpauses; the sketch survives a JSON save round trip and is registered with SaveSystem.
# Run:  Godot --headless --path . -s res://scripts/tests/forest_map_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[MAP] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _button(view, at: Vector2, b: int, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.position = at
	view._on_canvas_input(e)

func _wheel(view, at: Vector2, b: int) -> void:
	_button(view, at, b, true)
	_button(view, at, b, false)

func _drag(view, from: Vector2, to: Vector2) -> void:
	_button(view, from, MOUSE_BUTTON_LEFT, true)
	var m := InputEventMouseMotion.new()
	m.position = to
	m.relative = to - from
	view._on_canvas_input(m)
	_button(view, to, MOUSE_BUTTON_LEFT, false)

func _run() -> void:
	for i in 3:
		await process_frame
	paused = false
	var st = root.get_node("/root/ForestMapState")
	var fl = root.get_node("/root/ForestLife")
	var ts = root.get_node("/root/TrailState")
	var fs = root.get_node("/root/ForestState")
	var ms = root.get_node("/root/MenuStack")
	var FM = load("res://scripts/forest/forest_map_state.gd")
	var MTN = load("res://scripts/forest/forest_mountains.gd")
	fl.reset()
	ts.reset()
	fs._felled = {}
	st.reset()
	ForestGround.ensure_built()

	# ── what's high ─────────────────────────────────────────────────────────
	var north: Vector2 = MTN.LOOKOUTS["north"]["pos"]
	var overlook: Vector2 = Trails.SPOTS["nat_overlook"].pos
	var creek_bend: Vector2 = Trails.SPOTS["farm_creek"].pos
	var stand: Vector2 = fl.find_pos("stand")
	_check(int(FM.height_at(north).get("height", 0)) == 3, "the north summit is the top (height 3)")
	_check(int(FM.height_at(overlook).get("height", 0)) == 2, "the Pine overlook on the ridge is high ground (2)")
	_check(int(FM.height_at(stand).get("height", 0)) == 2, "up the hunting stand is high (2)")
	_check(int(FM.height_at(creek_bend).get("height", 0)) == 1, "a trail spot is a rise (1)")
	_check(str(FM.height_at(Vector2(1060, 4520)).get("id", "")) == "range", "anywhere on the mountain trails counts as high (the pass)")
	_check(FM.height_at(Vector2(160, 5600)).is_empty() and FM.height_at(Vector2(4800, 2900)).is_empty(), "the forest floor (spawn, crossroads) is not")
	var low: int = st.reveal_from(FM.height_at(creek_bend))
	st.reset()
	var high: int = st.reveal_from(FM.height_at(north))
	_check(high > low * 3 and low > 0, "higher sees further: summit sketches %d cells, a trail spot %d" % [high, low])
	st.reset()

	# ── the forest scene ────────────────────────────────────────────────────
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	paused = false
	for i in 6:
		await physics_frame
	await create_timer(0.4).timeout
	var world: Node = forest.find_child("World", false, false)
	var player := world.get_node("Player") as Node2D
	var cam: Camera2D = null
	for c in player.get_children():
		if c is Camera2D:
			cam = c
	_check(cam != null and is_equal_approx(cam.zoom.x, forest.FOREST_ZOOM) and forest.FOREST_ZOOM > 1.0,
			"the forest camera starts zoomed in (%.2f)" % (cam.zoom.x if cam else 0.0))
	var spawn: Vector2 = player.global_position
	_check(st.is_revealed(spawn) and st.seen.is_empty() and st.revealed_count() < 40,
			"walking in puts just the ground around you on the map (%d cells)" % st.revealed_count())
	var floor_spot := Vector2(4800, 2900)
	_check(not st.is_revealed(floor_spot), "... and not places you haven't been")
	player.global_position = floor_spot
	await create_timer(0.35).timeout
	_check(st.is_revealed(floor_spot) and st.is_revealed(spawn) and st.seen.is_empty(), "walking the forest floor fills the map in, no lookout needed")
	player.global_position = spawn
	await create_timer(0.35).timeout
	var hint: Label = world.get_node_or_null("MapHint")
	_check(hint != null and hint.visible and hint.text.contains("[M]"), "the forest floor still offers [M] for the map")
	var floor_view = forest.open_map()
	await process_frame
	_check(floor_view != null and forest.find_child("ForestMapView", false, false) != null and ms.is_open(), "the map opens from the forest floor")
	if floor_view and is_instance_valid(floor_view):
		floor_view.close()
		await process_frame
	_check(forest.find_child("ForestMapView", false, false) == null and not ms.is_open(), "closing the floor map returns to the woods")

	# walk up to the Pine overlook
	player.global_position = overlook
	await create_timer(0.35).timeout
	_check(st.seen.has("spot_nat_overlook") and st.is_revealed(overlook), "standing on the Pine overlook sketches it into the map")
	_check(not st.is_revealed(Vector2(9000, 5500)) and not st.is_revealed(north), "… but not the far side of the forest")
	hint = world.get_node_or_null("MapHint")
	_check(hint != null and hint.visible and hint.text.contains("[M]") and hint.text.contains("Pine overlook"), "the hint says [M] opens it (%s)" % (hint.text if hint else "none"))
	var after_overlook: int = st.revealed_count()
	var mk: Array = st.markers_in(world)
	var all_in := true
	var kinds: Dictionary = {}
	var tree_ok := false
	for m in mk:
		kinds[str(m.kind)] = int(kinds.get(str(m.kind), 0)) + 1
		if str(m.kind) != "creek" and not st.is_revealed(m.pos):
			all_in = false
		if str(m.kind) == "tree" and str(m.species) in ["Oak", "Cherry", "Cork", "Rubber"] and int(m.stage) >= 0 and int(m.stage) <= 3:
			tree_ok = true
	print("[MAP]   from the overlook: %d cells, markers %s" % [after_overlook, str(kinds)])
	_check(all_in, "every marker is inside what you've sketched")
	_check(tree_ok and int(kinds.get("tree", 0)) >= 10, "trees are marked by species + age (%d)" % int(kinds.get("tree", 0)))
	var well := false
	for m in mk:
		if str(m.kind) == "spring" and str(m.name) == "Old sandstone well":
			well = true
	_check(well, "the Old sandstone well is marked as a water source")

	# up the north summit: a much bigger view (water + plants down there)
	player.global_position = north
	await create_timer(0.35).timeout
	_check(st.seen.has("mtn_north") and st.revealed_count() > after_overlook + 400, "the summit adds a big sweep (%d → %d cells)" % [after_overlook, st.revealed_count()])
	mk = st.markers_in(world)
	kinds = {}
	var falls := false
	var creek := false
	for m in mk:
		kinds[str(m.kind)] = int(kinds.get(str(m.kind), 0)) + 1
		if str(m.kind) == "spring" and str(m.name) == "Haze Hollow falls":
			falls = true
		if str(m.kind) == "creek" and str(m.name) == "Mill Creek":
			creek = true
	print("[MAP]   with the summit: markers %s" % str(kinds))
	_check(falls and creek, "Haze Hollow falls and Mill Creek are on the map")
	_check(int(kinds.get("plant", 0)) + int(kinds.get("fruit", 0)) + int(kinds.get("herb", 0)) > 0, "wild plants / fruit / herbs are marked")

	# open it (from the summit)
	var view = forest.open_map()
	for i in 3:
		await process_frame
	_check(view != null and is_instance_valid(view) and ms.is_open(), "the map opens from up here (and pauses like any menu)")
	if view and is_instance_valid(view):
		var drew := [false]
		view._canvas.draw.connect(func(): drew[0] = true)
		view._canvas.queue_redraw()
		await process_frame
		await process_frame
		print("[MAP]   canvas drew: %s (headless may skip drawing)" % str(drew[0]))
		var fo: Control = view.get_viewport().gui_get_focus_owner()
		_check(fo != null and str(fo.name).begins_with("Filter_"), "a filter button has pad focus (%s)" % (fo.name if fo else "none"))
		view.set_filter("water")
		var only_water := true
		var water_n := 0
		for m in view.markers:
			if view.matches(m):
				water_n += 1
				if not (str(m.kind) in ["spring", "pond", "shallows", "creek", "dam"]):
					only_water = false
		_check(only_water and water_n >= 2 and view._info.text.contains("Haze Hollow falls"), "Water filter: %d water marks, listed" % water_n)
		view.set_filter("Oak")
		_check(view._info.text.contains("Oak:"), "Oak filter shows where oaks grow (%s)" % view._info.text.replace("\n", " | "))
		view.set_close_up(true)
		_check(view.view_rect().size.x < 9800.0 and view.view_rect().has_point(north), "close-up centres on you")
		view.set_close_up(false)
		# zoom where you point: the spot under the pointer stays put, step after step
		var at := Vector2(600, 260)
		var spot: Vector2 = view._m2w(at)
		var held := true
		for i in 5:
			_wheel(view, at, MOUSE_BUTTON_WHEEL_UP)
			held = held and view._w2m(spot).distance_to(at) < 1.0
		_check(held and view.zoom > view.CLOSE_UP, "the wheel zooms in on the spot under the pointer (x%.1f)" % view.zoom)
		var c0: Vector2 = view.view_rect().get_center()
		_drag(view, at, at + Vector2(-120, -40))
		var c1: Vector2 = view.view_rect().get_center()
		_check(view.close_up and c1.x > c0.x and c1.y > c0.y, "dragging moves the map and is not taken for a click")
		view._edge_pan(Vector2(5, 300), Vector2(-1, 0), 0.1)
		_check(view.view_rect().get_center().x < c1.x, "pad: pushing the pointer against the edge moves the map")
		view.pan(Vector2(99999, 99999))
		_check(view.view_rect().position.is_equal_approx(view.VIEW.position), "the map stops at the forest's edge")
		for i in 30:
			_wheel(view, at, MOUSE_BUTTON_WHEEL_UP)
		_check(is_equal_approx(view.zoom, view.MAX_ZOOM), "zoom stops at x%.0f" % view.MAX_ZOOM)
		for i in 30:
			_wheel(view, at, MOUSE_BUTTON_WHEEL_DOWN)
		_check(not view.close_up and view.view_rect() == view.VIEW, "zooming out ends on the whole forest")
		var ev := InputEventAction.new()
		ev.action = "ui_cancel"
		ev.pressed = true
		Input.parse_input_event(ev)
		for i in 3:
			await process_frame
		_check(not is_instance_valid(view) and not ms.is_open() and not paused, "B / Esc closes it and the forest carries on")

	# walk off: the lookout sketch hint becomes the floor map hint
	player.global_position = Vector2(4800, 2900)
	await create_timer(0.3).timeout
	_check(hint.visible and hint.text.contains("[M]"), "off the lookout the map hint stays available")

	# ── save / load ─────────────────────────────────────────────────────────
	var n_before: int = st.revealed_count()
	var seen_before: Array = st.seen.keys()
	var data = JSON.parse_string(JSON.stringify(st.get_save_data()))
	st.reset()
	_check(not st.has_any(), "reset wipes the sketch")
	st.load_save_data(data)
	_check(st.revealed_count() == n_before and st.is_revealed(overlook) and st.is_revealed(north) and not st.is_revealed(Vector2(9500, 5800)),
			"the sketch comes back from a save exactly (%d cells)" % st.revealed_count())
	var same_seen: bool = st.seen.size() == seen_before.size()
	for k in seen_before:
		same_seen = same_seen and st.seen.has(k)
	_check(same_seen, "the lookouts you've drawn from come back too (%s)" % str(st.seen.keys()))
	_check(st.is_revealed(spawn) and st.is_revealed(floor_spot), "where you walked comes back from the save")
	# the forest loading screen reads the loaded map
	var art = load("res://scripts/ui/nl_place_art.gd").new()
	art.place = "forest"
	root.add_child(art)
	var at_floor: Vector2 = art._map_pt(floor_spot)
	var on_art := false
	for r in art._map_cells:
		on_art = on_art or (r as Rect2).has_point(at_floor)
	_check(art._map_any and on_art, "the loading screen's map shows where you walked, after a load")
	art.queue_free()
	# a save from before walking counted: the footprints in it fill the map in
	var wear_was: Dictionary = ts.wear.duplicate()
	ts.wear = {Trails.cell_key(Trails.cell_of(floor_spot)): 20.0}
	st.load_save_data({"v": 1, "bits": "", "seen": {}})
	_check(st.is_revealed(floor_spot) and not st.is_revealed(spawn), "an older save's footprints fill in its map")
	ts.wear = wear_was
	var src := FileAccess.get_file_as_string("res://scripts/core/save_system.gd")
	_check(src.count("\"forest_map\":             \"/root/ForestMapState\"") == 2 and src.contains("[\"forest_map\", \"/root/ForestMapState\"]"),
			"SaveSystem saves + loads + resets key forest_map")

	forest.queue_free()
	await process_frame
	st.reset()
	fl.reset()
	print("[MAP] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
