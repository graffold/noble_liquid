# fest_home_test.gd — the FEST at YOUR brewery: your lot dressed in your colour and logo,
# the host's jobs and the bonus they pay, designing the tents and banners, the arch outside.
# Run: godot --headless --path <project> --script scripts/tests/fest_home_test.gd
extends SceneTree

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
	await _frames(3)
	var fd = root.get_node("FestDay"); var tm = root.get_node("TimeManager"); var fh = root.get_node("FestHosts")
	var fm = root.get_node("FestMorning"); var gm = root.get_node("GameManager"); var ft = root.get_node("FlagshipTracker")
	root.get_node("BreweryOpenings").open_all()
	gm.is_new_game = false
	gm.brewery_name = "The Copper Goose"
	gm.brand_color = Color("#7a2f8a")
	_check(not FestLook.unlocked(), "no FEST to host yet: tents can't be designed")
	var fest = null
	for f in CupsFestsDatabase.all_fests():
		if f.month == 6:
			fest = f
	tm.year = 2; tm.month = fest.month; tm.day = fest.day
	fh.host_of(fest.event_name)
	fh.host[fest.event_name] = "Neon Bee Brewing"
	_check(not fd.start_hosting() and fd.hosted_today().is_empty(), "someone else's FEST isn't yours to host")
	fh.host[fest.event_name] = "player"
	ft.host_year[fest.event_name] = 2
	fm.answered_key = fm.today_key()
	fm.selected_entries = [{"brand": "Hop Boat", "style": fd.FH.fest_styles(fest.event_name)[0], "quality": 86.0}]

	print("— your lot —")
	_check(fd.todays_fest().is_empty() and fd.hosted_today()["fest"] == fest.event_name, "the car menu offers no trip: it's at home")
	fm.travel_to_fest()
	await _frames(12)
	var sc = current_scene
	_check(sc.scene_file_path.ends_with("npc_brewery.tscn") and sc.home and fd.hosting(), "\"Go to Fest\" takes you to your own lot")
	var g: FestGrounds = sc.grounds
	_check(sc.find_children("*", "BreweryExterior", true, false).size() == 1, "your real building stands behind it")
	_check(g.entry["name"] == "The Copper Goose" and g._accent() == Color("#7a2f8a"), "your name and your exact colour")
	_check(HomeBrewery.initials() == "CG", "no logo yet: initials on the plaques (%s)" % HomeBrewery.initials())
	_check(fd.attendees.size() == fd.ATTENDEES and g.brewers.size() == fd.ATTENDEES and not "player" in g.tents, "%d breweries come to you" % fd.ATTENDEES)
	var kinds: Array = g.stations.map(func(s): return s["kind"])
	_check("desk" in kinds and "mine" in kinds and "stage" in kinds and not "bar" in kinds and not "host" in kinds, "host desk instead of a host's tent")
	_check(sc._player().global_position.distance_to(sc.player_spawn()) < 5.0, "you start at the gate")
	if sc.fest_ui:
		sc.fest_ui._close()
	await _frames(3)

	print("— little jobs —")
	var rects: Array = []
	for cs in g._solid.get_children():
		rects.append(Rect2(cs.position - cs.shape.size * 0.5, cs.shape.size))
	for v in ["lot", "tent"]:
		g.venue = v
		for k in fd.CHORES:
			for i in 6:
				var at: Vector2 = g._chore(k)["at"]
				if rects.any(func(r): return r.grow(10.0).has_point(at)):
					_check(false, "%s job is inside something solid at %s" % [k, at])
	g.venue = "lot"
	for i in 6:
		g._next_chore()
	_check(g.chores.size() == g.MAX_CHORES, "never more than %d at once" % g.MAX_CHORES)
	var c: Dictionary = g.chores[0]
	_check(g.focus(g.to_global(c["at"])) == c, "standing at a mark, E does that job")
	sc.use_place(c)
	_check(fd.host_score() == 7 and g.chores.size() == 2, "job done: +7")
	g.finish_chore(c)
	_check(fd.host_score() == 7, "and it only counts once")
	for i in 40:
		if g.chores.is_empty():
			g._next_chore()
		else:
			sc.use_place(g.chores[0])
	_check(fd.host_score() == 56, "all 8 kinds come up (%d)" % fd.host_score())
	_check(fd.host_do("speech") and not fd.host_do("speech"), "one welcome speech")
	for b in fd.attendees:
		fd.host_do("welcome:" + str(b))
	_check(fd.work_tent()["ok"], "you pour at your own tent")
	_check(fd.host_score() == 100 and is_equal_approx(fd.host_bonus(), 0.25), "a perfect day is +25%")

	print("— every page of the panel —")
	sc._open_fest_ui("")
	for s in g.stations:
		sc.fest_ui.open_place(s)
	_check(sc.fest_ui._head.text != "" and not "player" in sc.fest_ui._head.text, "all stations open")
	sc.fest_ui._close()
	await _frames(2)

	print("— the money —")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fd.get_save_data()))
	fd.load_save_data(saved)
	_check(is_equal_approx(fd.host_bonus(), 0.25), "the bonus survives a save")
	# loading clears the day, but the crowd is still there until the scene changes
	var said: Array = []
	var guest: FestGuest = g.guests[0]
	g._send_to_tent(guest, "You")
	g.tents["You"]["line"] = [guest]
	guest.state = "line"
	g.tents["You"]["serve"] = 1.8
	g._serve(0.2)
	said.append(g._fd.my_entry().is_empty())
	g.tents["You"]["serve"] = 0.1
	g._serve(0.2)
	_check(said == [true] and guest.cup_from == "You" and guest.tried.has("You"), "a guest in your line still gets your beer")
	var base: float = ft.hosting_income()
	var notes: Array = []
	var paid: float = ft._check_fests_today(notes)
	_check(absf(paid - base * 1.25) <= 5.0, "%s + 25%% = %s" % [ft.dollars(base), ft.dollars(paid)])
	fd.hosting_log = {"key": "", "done": []}
	_check(ft._check_fests_today([]) == base, "doing nothing still pays the full %s" % ft.dollars(base))
	_check(str(fh.last_result[fest.event_name]["held_at"]) == "player" and not fd.hosted_today().is_empty(), "still your FEST tonight, whoever won")

	print("— the arch on your drive —")
	var gate := FestGate.new()
	root.add_child(gate)
	_check(gate.is_open(), "it's up today")
	tm.day += 1
	gate.refresh()
	_check(not gate.is_open(), "and gone tomorrow")
	gate.queue_free()

	print("— design your own —")
	_check(FestLook.unlocked(), "hosting unlocks the design buttons")
	for p in FestLook.PIECES:
		var d := FestLook.starter(p)
		_check(LiveryDesign.from_dict(d).base_color.is_equal_approx(gm.brand_color) and not (d["elements"] as Array).is_empty(), "%s: starts in your colour" % p)
		var tex: Texture2D = load("res://assets/fest/%s_tint.png" % FestLook.PIECES[p]["prop"])
		var a: Rect2 = FestLook.PIECES[p]["area"]
		var sz: Vector2 = FestLook.PIECES[p]["size"]
		_check(Rect2(Vector2.ZERO, tex.get_size()).encloses(a) and absf(a.size.aspect() - sz.aspect()) < 0.06 * sz.aspect(), "%s: fits the cloth without stretching" % p)
	var answers: Array = []
	var ed = FestLook.open_editor("tent", root, func(ok): answers.append(ok))
	await _frames(3)
	ed.design.base_color = Color.RED
	ed._on_save()
	await _frames(2)
	_check(answers == [true] and FestLook.has("tent") and LiveryDesign.from_dict(FestLook.design("tent")).base_color == Color.RED, "Save keeps the tent")
	ed = FestLook.open_editor("flag", root, func(ok): answers.append(ok))
	await _frames(3)
	ed._on_cancel()
	await _frames(2)
	_check(answers == [true, false] and not FestLook.has("flag"), "Cancel changes nothing")
	FestLook.reset("tent")
	_check(not FestLook.has("tent"), "back to plain")
	print("ALL PASS" if _fails == 0 else "%d FAILED" % _fails)
	quit(1 if _fails > 0 else 0)
