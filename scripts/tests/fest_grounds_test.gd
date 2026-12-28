# fest_grounds_test.gd — the walk-around FEST: tents, stations, the crowd (they queue,
# order, drink, never walk through a tent), talking to guests, awards on the stage,
# medals by place, and entries that use up real beer (taken along or sent).
# Run: godot --headless --path <project> --script scripts/tests/fest_grounds_test.gd
extends SceneTree

const FI := preload("res://scripts/brewtown/fest_inventory.gd")
var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	root.get_node("BreweryOpenings").open_all()
	var tm = root.get_node("TimeManager")
	var fd = root.get_node("FestDay")
	var fh = root.get_node("FestHosts")
	var fm = root.get_node("FestMorning")
	var ft = root.get_node("FlagshipTracker")
	var ss = root.get_node("SaveSystem")
	fh.reset()
	fd.reset()
	for f in CupsFestsDatabase.all_fests():
		if f.event_name == "Pale FEST":
			tm.year = 2
			tm.month = f.month
			tm.day = f.day
	var style := str(fd.FH.fest_styles("Pale FEST")[0])

	print("— entering a beer uses it up —")
	ss._pending_scene_data = {"pallets": [{"cargo_qty": 3, "packaged_beer_data": {"recipe_name": "Hop Boat", "style": style, "beer_quality": 86.0}}],
		"beer_kegs": [{"state": 2, "pints_in_keg": 124.0, "batch_data": {"recipe_name": "Keg Only"}}]}
	_check(FI.use_up(self, "Hop Boat") == "case" and int(ss._pending_scene_data["pallets"][0]["cargo_qty"]) == 2, "one case leaves the saved brewery")
	_check(FI.use_up(self, "Keg Only") == "keg" and float(ss._pending_scene_data["beer_kegs"][0]["pints_in_keg"]) == 100.0, "or 24 pints from a keg")
	_check(FI.use_up(self, "Nope") == "", "a beer you don't have uses nothing")

	print("— stay home / skip —")
	var beer := {"brand": "Hop Boat", "style": style, "quality": 86.0}
	fm.confirm_go([beer], false)
	_check(not fm.attending and ft.fest_entry([style]).get("brand", "") == "Hop Boat", "beer sent, you stay home: still judged")
	_check(int(ss._pending_scene_data["pallets"][0]["cargo_qty"]) == 1, "sending took a case")
	fm.skip()
	_check(ft.fest_entry([style]).is_empty(), "skip = no entry")
	_check(ft.medal_for_place(1) == "Gold" and ft.medal_for_place(3) == "Bronze" and ft.medal_for_place(4) == "", "medals go by place")

	print("— the grounds —")
	fm.answered_key = fm.today_key()
	fm.selected_entries = [beer]
	fd.start_visit()
	fh.visiting = fd.host
	var sc = (load("res://scenes/npc_brewery.tscn") as PackedScene).instantiate()
	root.add_child(sc)
	await _frames(6)
	fd.finish_tour()
	sc.fest_ui._close()
	await _frames(2)
	var g: FestGrounds = sc.grounds
	_check(g != null and g.tents.size() == fd.ATTENDEES + 2, "%d tents pouring (host + rivals + yours)" % g.tents.size())
	_check(fd.my_entry()["brand"] == "Hop Boat", "your tent pours what you entered")
	var kinds: Array = g.stations.map(func(s): return s["kind"])
	_check(["host", "booth", "mine", "judges", "stage", "food", "buyer", "board", "bar"].all(func(k): return k in kinds), "every place is there")
	for s in g.stations:
		var f: Dictionary = g.focus(g.to_global(s["at"]))
		sc.use_place(s)
		await _frames(1)
		if f.is_empty() or sc.fest_ui == null:
			_check(false, "station %s opens" % s["kind"])
		sc.fest_ui._close()
		await _frames(1)

	_walks(g)

	print("— the crowd drinks —")
	Engine.time_scale = 12.0
	var most := 0
	for i in 60000:
		await process_frame
		most = maxi(most, g.guests.filter(func(q): return q.is_talking()).size())
		if fd.booth["poured"] >= 12:
			break
	Engine.time_scale = 1.0
	_check(fd.booth["poured"] >= 12, "your tent poured %d, %d liked it" % [fd.booth["poured"], fd.booth["liked"]])
	_check(most >= 2, "people talk (up to %d at once)" % most)
	var held: Array = g.spots.filter(func(s): return s["by"] != null).map(func(s): return s["by"])
	_check(held.all(func(q): return held.count(q) == 1), "nobody holds two spots")

	print("— talking to them —")
	var drinkers := g.guests.filter(func(q): return q.tried.has("You"))
	_check(drinkers.size() >= 5, "%d guests have tried yours" % drinkers.size())
	var before: float = fd.prep_for("Pale FEST")
	for q in drinkers.slice(0, 5):
		sc.use_place({"kind": "guest", "guest": q, "label": "x"})
		await _frames(1)
		sc.fest_ui._close()
		await _frames(1)
		var said: String = fd.ask_guest(q.info, "beer")
		_check(said.contains("out of 10"), said.get_slice("\n", 0))
	print("       ", fd.ask_guest(drinkers[0].info, "change"), " ", fd.ask_guest(drinkers[0].info, "best"))
	_check(fd.prep_for("Pale FEST") > before, "asking 5 drinkers teaches you something")
	_check(FestTalk.advice(drinkers[0].info, {"style": style, "brand": "x", "ibu": 120.0, "quality": 80.0}).contains("more bitter than"), "too bitter → they say so")
	var hater := {"seed": 1, "likes": "roast", "rank": 0, "picky": 0.0}
	_check(FestTalk.rate(hater, {"quality": 95.0, "brand": "a"}) > FestTalk.rate(hater, {"quality": 50.0, "brand": "a"}), "better beer, happier drinkers")
	var other = g.guests.filter(func(q): return not q.tried.has("You") and q.booth != "You")
	if not other.is_empty():
		g.invite(other[0])
		_check(other[0].booth == "You" and other[0] in g.tents["You"]["line"], "invited guests join your line")

	print("— awards —")
	sc.use_place(g.stations.filter(func(s): return s["kind"] == "stage")[0])
	sc.fest_ui._awards()
	await _frames(3)
	var place := int(fd.ceremony["place"])
	_check(str(fd.ceremony["your_medal"]) == ft.medal_for_place(place), "place %d → '%s'" % [place, fd.ceremony["your_medal"]])
	_check(g.gathered and g.guests.all(func(q): return q.booth == ""), "everyone heads for the stage")
	print("— every host is itself —")
	sc.queue_free()
	await _frames(3)
	for e in NpcBreweryCatalog.open_breweries():
		if not ResourceLoader.exists("res://assets/fest/emblem_%s.png" % e["id"]):
			_check(false, "%s has an emblem" % e["name"])
	_check(FestGrounds.venue_for(NpcBreweryCatalog.by_name("Neon Bee Brewing"), 6) == "lot", "summer: out in the lot")
	for v in [["Neon Bee Brewing", "hall"], ["Single Cell Sharks", "hall"], ["Moon Lit Path Brewery", "hall"], ["Some Last Name Brewing", "tent"]]:
		for f in CupsFestsDatabase.all_fests():
			if f.event_name == "Big FEST":
				tm.month = f.month
				tm.day = f.day
		fd._clear_today()
		fh.host["Big FEST"] = v[0]
		fd.start_visit()
		fh.visiting = v[0]
		var s2 = (load("res://scenes/npc_brewery.tscn") as PackedScene).instantiate()
		root.add_child(s2)
		await _frames(5)
		_check(s2.grounds.venue == v[1] and fd.host == v[0], "winter at %s: %s, %d tents" % [v[0], v[1], s2.grounds.tents.size()])
		_check(s2.grounds.brewers.size() == fd.attendees.size() - 1, "every visiting brewer has a tent")
		_walks(s2.grounds)
		s2.free()
		await _frames(2)

	print("— beer gardens —")
	fd._clear_today()
	tm.day = 2
	tm.month = 7
	var folk := 0
	for e in NpcBreweryCatalog.open_breweries():
		fh.visiting = e["name"]
		var s3 = (load("res://scenes/npc_brewery.tscn") as PackedScene).instantiate()
		root.add_child(s3)
		await _frames(5)     # it's still placing the player for the first few
		if s3.garden == null or s3.fest_mode:
			_check(false, "%s has a garden" % e["name"])
		else:
			folk += s3.garden.guests.size()
			var at: Vector2 = s3.player_spawn() - s3.door_pos
			for c in s3.garden._solid.get_children():
				if Rect2(c.position - c.shape.size * 0.5, c.shape.size).grow(12).intersects(Rect2(-30, 10, 60, at.y)):
					_check(false, "%s: clear path from the gate to the door (%s)" % [e["name"], c.position])
		s3.free()
	_check(folk > 40, "all gardens open, %d people out in them" % folk)
	print("DONE fails=%d" % _fails)
	quit(1 if _fails else 0)

func _walks(g: FestGrounds) -> void:
	var solids: Array = []
	for c in g._solid.get_children():
		solids.append(Rect2(c.position - c.shape.size * 0.5, c.shape.size).grow(-4))
	var ends: Array = g.spots.map(func(s): return s["at"])
	for b in g.tents:
		for i in 5:
			ends.append(g._line_pos(b, i))
	var inside := ends.filter(func(p): return solids.any(func(r): return r.has_point(p)))
	_check(inside.is_empty(), "standing spots are clear of the props %s" % [inside])
	var big := solids.filter(func(r): return r.size.x > 100.0 and r.size.y > 35.0)     # tents, stage, judges, picnic tables
	var bad: Dictionary = {}
	for i in 2500:
		var a: Vector2 = ends[randi() % ends.size()]
		var z: Vector2 = ends[randi() % ends.size()]
		var at := a
		for q in g.route(a, z):
			for k in int(at.distance_to(q) / 6.0):
				var p := at.move_toward(q, k * 6.0)
				for r in big:
					if r.has_point(p):
						bad[r] = "%s → %s at %s" % [a, z, p]
			at = q
	_check(bad.is_empty(), "nobody walks through a tent or the stage %s" % [bad])
