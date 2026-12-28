# town_map_test.gd — the Town Map lists every borough's places where its picture shows them, and every Heights
# landmark with windows gets its own glass.
# Run: godot --headless --path <project> --script scripts/tests/town_map_test.gd
extends SceneTree

const NO_WINDOWS := ["The Lot", "Neon Bee Brewing", "Single Cell Sharks", "Hill Park Farmers' Market", "Campus Farmers' Market", "Student Union Dock"]
var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var town_map = load("res://scripts/ui/town_map_screen.gd")
	var catalog = load("res://scripts/brewtown/npc_brewery_catalog.gd")
	var accounts = load("res://scripts/sales/venue_accounts.gd")
	var screen = town_map.new()
	root.add_child(screen)
	await process_frame
	_check(paused, "the map pauses the game")
	_check(screen.boroughs.keys() == accounts.BOROUGHS, "all five boroughs, in the game's order")

	var listed := {}
	for id in screen.boroughs:
		screen.show_borough(id)
		var b: Dictionary = screen.boroughs[id]
		_check(screen._tabs.values().filter(func(t): return t.button_pressed) == [screen._tabs[id]], "only %s's tab is lit" % b["name"])
		_check(screen._map.texture.get_size() == town_map.PICTURE, "%s has its picture" % b["name"])
		var names := []
		for s in town_map.places(b):
			names.append(s["name"])
			var at: Vector2 = town_map.on_picture(b, s["at"])
			if not Rect2(Vector2.ZERO, town_map.PICTURE).has_point(at):
				_check(false, "%s is off the picture" % s["name"])
			screen.pick(s)
			if screen._about.text.strip_edges() == str(s["name"]):
				_check(false, "%s says nothing about itself" % s["name"])
			if s["kind"] == "brewery":
				listed[s["name"]] = b["name"]
		for kind in ["shortcut", "jump", "fun"]:
			_check(town_map.places(b).any(func(s): return s["kind"] == kind), "%s has a %s to find" % [b["name"], kind])
		for type in accounts.NAMED[id]:
			for nm in accounts.NAMED[id][type]:
				_check(nm in names, "%s is on the %s map" % [nm, b["name"]])
	for b in catalog.all():
		_check(listed.get(b["name"], "") == b["borough"], "%s is in %s" % [b["name"], b["borough"]])

	screen.show_borough("the_heights")
	var vault: Dictionary = town_map.places(screen.boroughs["the_heights"]).filter(func(s): return s["name"] == "The Vault")[0]
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = screen._fit() * (town_map.on_picture(screen.boroughs["the_heights"], vault["at"]) - Vector2(0, 20))
	screen._on_map_input(click)
	_check(screen._picked.get("name") == "The Vault", "clicking a landmark picks it")
	_check("gold" in screen._about.text, "it says which glass to look for")
	var ramps: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/heights2/heights2.json"))["ramps"]
	for j in screen.boroughs["the_heights"]["jumps"]:
		var real := ramps.any(func(r): return r["pos"] == j["from"]) and ramps.any(func(r): return r["pos"] == j["to"])
		_check(real == j.get("built", false), "%s: the map is right about its ramps" % j["name"])
	screen._close()
	await process_frame
	_check(not paused, "closing it unpauses")

	# the glass itself, on the real map
	var heights = load("res://scenes/heights2.tscn").instantiate()
	root.add_child(heights)
	await physics_frame
	var glass = load("res://scripts/logistics/landmark_glass.gd")
	var done: Dictionary = glass.dress(heights, heights.data["stops"] + heights.data["taprooms"])
	var seen := {}
	for look in glass.looks():
		_check(done[look["name"]] > 5.0, "%s: %d m2 of %s" % [look["name"], done[look["name"]], look["look"]])
		_check(not seen.has(look["look"]), "no other place has %s" % look["look"])
		seen[look["look"]] = true
	for s in heights.data["stops"] + heights.data["taprooms"]:
		_check(done.has(s["name"]) or s["name"] in NO_WINDOWS, "%s has its own glass, or no windows" % s["name"])
	print("town_map_test: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(_fails)
