# fest_day_test.gd — FEST DAY at an NPC host (user design 12-15): car menu
# offer, tour questions, no action limit, buzz bands (0–8 clear / 9–16 tipsy /
# 17+ drunk), next-year prep, awards ceremony (judged once — the night pass
# skips it), save round trip, and the host brewery scene in fest mode.
# Run: godot --headless --path <project> --script scripts/tests/fest_day_test.gd
# Without --headless it also saves user://npc_brewery_shots/fest_day_*.png
extends SceneTree

const FH := preload("res://scripts/brewtown/fest_hosts.gd")
const FD := preload("res://scripts/brewtown/fest_day.gd")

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

func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await _frames(3)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://npc_brewery_shots"))
	root.get_viewport().get_texture().get_image().save_png("user://npc_brewery_shots/%s.png" % name)

func _run() -> void:
	root.get_node("BreweryOpenings").open_all()   # the full 19-brewery field (they open over time in a real game)
	var tm = root.get_node("TimeManager")
	var fh = root.get_node("FestHosts")
	var fd = root.get_node("FestDay")
	var ft = root.get_node("FlagshipTracker")
	var em = root.get_node("EconomyManager")
	fh.reset()
	fd.reset()
	em.add_money(5000.0)

	print("— which day —")
	var pale = null
	for f in CupsFestsDatabase.all_fests():
		if f.event_name == "Pale FEST":
			pale = f
	_check(pale != null, "Pale FEST exists")
	tm.year = 2
	tm.month = pale.month
	tm.day = pale.day + 1 if pale.day < 28 else pale.day - 1
	_check(fd.todays_fest().is_empty(), "no fest offered the day after")
	tm.month = pale.month
	tm.day = pale.day
	var tf: Dictionary = fd.todays_fest()
	_check(tf.get("host", "") == "Neon Bee Brewing", "fest day offers Pale FEST at Neon Bee (%s)" % tf.get("host", ""))
	fh.host["Pale FEST"] = FH.PLAYER
	_check(fd.todays_fest().is_empty(), "no visit when YOU host it (hosting is its own design)")
	fh.host["Pale FEST"] = "Neon Bee Brewing"

	print("— arrive + tour —")
	_check(fd.start_visit(), "start_visit")
	_check(fd.attendees.size() == FD.ATTENDEES + 1 and fd.attendees[0] == "Neon Bee Brewing", "host + %d other brewers at the fest" % FD.ATTENDEES)
	_check(fd.can_do("sample") == "Finish the tour first.", "no actions before the tour")
	_check(fd.tour_lines().size() == 3, "three tour lines")
	var allow: int = fd.question_allowance("Neon Bee Brewing")
	_check(allow >= 1 and allow <= 3 and fd.questions_left == allow, "council host takes %d question(s) by standing" % allow)
	_check(fd.question_allowance("Mostly Water Brewing Co") == 2 or not NpcBreweryCatalog.is_council("Mostly Water Brewing Co"), "non-council host: 2")
	var r: Dictionary = fd.ask("style")
	_check(r["ok"] and str(r["text"]).contains("IBU"), "style question → judges' ranges")
	_check(not fd.ask("style")["ok"], "can't ask the same thing twice")
	while fd.questions_left > 0:
		fd.ask("technical" if not "technical" in fd.asked else "other")
	_check(not fd.ask("other")["ok"] or fd.asked.size() == 3, "questions run out")
	_check(fd.notes_for("Pale FEST").size() >= 1, "notes saved to the Fest Notebook")
	fd.finish_tour()

	print("— buzz bands —")
	var host_rows: Array = fh.forecast("Pale FEST")
	for i in 8:
		fd.sample(str(host_rows[i % host_rows.size()]["brewery"]))
	_check(fd.buzz == 8 and fd.buzz_state() == "clear", "8 tasters = clear (buzz %d)" % fd.buzz)
	_check(fd.did.size() == 8 and fd.notes_for("Pale FEST").filter(func(n): return n["kind"] == "taste").size() == 8, "each brewery tasted and noted once")
	fd.sample("Neon Bee Brewing")
	var t9: Dictionary = fd.sample("Neon Bee Brewing")
	_check(fd.buzz_state() == "tipsy" and str(t9["text"]).contains("–"), "9th taster tips you over; the 10th reads as a range")
	fd.buzz = 16
	_check(fd.buzz_state() == "tipsy" and fd.can_drive(), "16 still tipsy, can drive")
	fd.buzz = 17
	_check(fd.is_drunk() and not fd.can_drive(), "17 = drunk, no driving")
	fd.eat_water()
	_check(fd.buzz == 15 and not fd.is_drunk(), "eat + water −2 (buzz %d)" % fd.buzz)

	print("— actions —")
	_check(fd.watch_judges()["ok"], "watch the judges")
	_check(fd.can_do("watch_judges") != "", "judges once per fest")
	var rd: Dictionary = fd.buy_round()
	_check(rd["ok"] and fd.times("round") == 1, "a round for the brewers")
	var q: Dictionary = fd.quiz_question()
	_check(q["choices"].size() == 4 and q["answer"] in q["choices"], "blind challenge: 4 choices incl. the answer")
	_check(fd.prep_for("Pale FEST") > 0.0 and fd.prep_for("Pale FEST") <= FD.PREP_CAP, "prep banked for next year (+%.1f)" % fd.prep_for("Pale FEST"))
	var noted: int = fd.notebook.size()
	fd.talk("Neon Bee Brewing")
	var prep_was: float = fd.prep_for("Pale FEST")
	for i in 40:
		fd.buzz = 0
		fd.talk("Neon Bee Brewing")
		fd.sample("Neon Bee Brewing")
	_check(fd.can_do("talk") == "" and fd.can_do("sample") == "" and fd.ceremony.is_empty(), "80 more things done: the fest goes on, the awards still wait")
	_check(fd.notebook.size() <= noted + 1 and fd.prep_for("Pale FEST") == prep_was, "doing the same thing again teaches nothing new")
	for i in 9:
		fd.trade("bottles")
	_check(fd.times("trade:bottles") == 3, "bottle swaps run out, so there's no endless supply of gifts")

	print("— awards —")
	_check(fd.take_prep("Pale FEST", 2) == 0.0, "this year's homework never touches this year's medal")
	ft.entry_cache = [{"brand": "Test Pale", "style": str(FH.fest_styles("Pale FEST")[0]), "quality": 88.0}]
	var c: Dictionary = fd.run_ceremony()
	_check(c.get("medals", []).size() == 3, "3 medals handed out")
	_check(int(c.get("field_n", 0)) == 20 and int(c.get("place", 0)) >= 1, "you placed %s of %d (%.1f)" % [FH.ordinal(int(c.get("place", 0))), int(c.get("field_n", 0)), float(c.get("you_score", -1))])
	_check(absf(float(c.get("you_score", 0)) - 88.0) < 6.0, "your entry came from the zone snapshot (%.1f)" % float(c.get("you_score", 0)))
	var lr: Dictionary = fh.last_result["Pale FEST"].duplicate()
	var notes: Array = []
	ft._check_fests_today(notes)
	var replaced := false
	for n in notes:
		if str(n).contains("You placed"):
			replaced = true
	_check(not replaced and fh.last_result["Pale FEST"]["score"] == lr["score"], "night pass doesn't judge it twice")
	_check(fd.can_do("sample").contains("awards are done"), "no actions after the awards")

	print("— next year —")
	var pts: float = fd.prep_for("Pale FEST")
	_check(fd.take_prep("Pale FEST", 3) == pts and fd.prep_for("Pale FEST") == 0.0, "next year's entry gets +%.1f, used once" % pts)

	print("— save —")
	var data: Dictionary = fd.get_save_data()
	var nb := (data["notebook"] as Array).size()
	fd.reset()
	fd.load_save_data(data)
	_check(fd.notebook.size() == nb and nb > 0, "notebook survives save/load (%d notes)" % nb)

	print("— host brewery in fest mode —")
	fd._clear_today()
	_check(fd.start_visit(), "visit again (new state)")
	fh.visiting = "Neon Bee Brewing"
	var ps: PackedScene = load("res://scenes/npc_brewery.tscn")
	var sc = ps.instantiate()
	root.add_child(sc)
	await _frames(6)
	_check(sc.fest_mode, "scene is in fest mode")
	_check(sc.attendee_npcs.size() == FD.ATTENDEES, "%d other brewers at tables" % sc.attendee_npcs.size())
	_check(sc.fest_ui != null and sc.fest_ui.mode == "tour", "tour opens on arrival")
	await _shot("fest_day_tour")
	fd.finish_tour()
	sc.fest_ui.open_mode("menu")
	await _shot("fest_day_menu")
	sc.fest_ui.queue_free()
	await _frames(2)
	var press := func(what: String) -> void:
		for b in sc.fest_ui._body.get_children():
			if b is Button and b.text.contains(what):
				b.pressed.emit()
				return
		_check(false, "there's a button '%s'" % what)
	fd.buzz = 18
	sc._on_exit_body(sc._player())
	await _frames(2)
	_check(sc.fest_ui != null and sc.fest_ui.mode == "leave", "leaving before the awards → the menu asks")
	press.call("Leave without")
	await _frames(2)
	_check(sc.fest_ui != null and sc.fest_ui.mode == "drunk", "drunk at the door → ride / sober up")
	await _shot("fest_day_drunk")
	sc.fest_ui.queue_free()
	await _frames(2)

	print("— awards at 5 PM: sooner if you're done, later if you're not —")
	fd.buzz = 0
	fd.called = false
	var set_clock := func(h: float) -> void:
		tm._day_timer = h / 24.0 * tm.REAL_SECONDS_PER_DAY
		tm.minute_of_day = h * 60.0
		tm._running = true
		tm._process(0.0001)
	var day0: int = tm.day
	set_clock.call(16.0)
	await _frames(3)
	_check(sc.fest_ui == null and fd.awards_ahead(), "4 PM: the fest is on")
	await _shot("fest_day_hud")
	for i in 200:
		tm._process(10.0)                       # over half an hour of real time
	_check(tm.day == day0 and tm.hour == 17, "the clock waits at 5 PM, no midnight (%d:00)" % tm.hour)
	await _frames(3)
	_check(sc.fest_ui != null and sc.fest_ui.mode == "ready", "5 PM: they call you for the awards")
	await _shot("fest_day_five")
	press.call("A little longer")
	await _frames(5)
	_check(sc.fest_ui == null and fd.ceremony.is_empty() and fd.can_do("talk") == "", "a little longer = the fest goes on, and they don't nag")
	# leaving before the awards
	var left := [0]
	var door := func() -> void:
		sc._on_exit_body(sc._player())
		sc.fest_ui.leave_requested.disconnect(sc.fest_ui.leave_requested.get_connections()[0]["callable"])      # (don't really change scene)
		sc.fest_ui.leave_requested.connect(func(_p): left[0] += 1)
	door.call()
	await _frames(2)
	await _shot("fest_day_leave_late")
	_check(sc.fest_ui._body.get_children().any(func(c): return c is Button and c.text == "🏅 Start the awards"), "after 5 PM the door menu starts the awards on the spot")
	press.call("Stay at the FEST")
	await _frames(3)
	_check(sc.fest_ui == null and left[0] == 0 and fd.ceremony.is_empty(), "stay = back to the fest")
	door.call()
	await _frames(2)
	press.call("Leave without")
	await _frames(3)
	_check(left[0] == 1 and sc.fest_ui == null and fd.ceremony.is_empty(), "leave = you go, no awards")
	# done early
	fd.called = false
	set_clock.call(9.0)
	sc.use_place(sc.grounds.stations.filter(func(s): return s["kind"] == "food")[0])
	await _frames(2)
	await _shot("fest_day_food")
	press.call("skip to the awards")
	await _frames(2)
	await _shot("fest_day_ready")
	_check(fd.ceremony.is_empty(), "it asks first")
	press.call("Not yet")
	await _frames(3)
	door.call()
	await _frames(2)
	await _shot("fest_day_leave")
	press.call("Start the awards now")
	await _frames(3)
	sc._on_exit_body(sc._player())
	_check(sc.fest_ui == null and left[0] == 1, "the door waits while time flies")
	_check(sc.skipping and tm.skip_rate > 1.0 and fd.ceremony.is_empty(), "the clock races (x%.0f)" % tm.skip_rate)
	await _shot("fest_day_skip")
	for i in 45:
		tm._process(0.1)
	_check(tm.hour == 17 and tm.minute_of_day < 1021.0, "9 AM to 5 PM in about 4 seconds, and not a minute past (%.1f)" % tm.minute_of_day)
	await _frames(4)
	_check(not fd.ceremony.is_empty() and sc.grounds.gathered and sc.fest_ui.mode == "ceremony", "straight to the awards")
	_check(tm.skip_rate == 0.0 and not sc.skipping, "time is back to normal")
	sc.fest_ui.queue_free()
	await _frames(3)
	fd.buzz = 18
	sc._on_exit_body(sc._player())
	await _frames(2)
	_check(sc.fest_ui != null and sc.fest_ui.mode == "drunk", "after the awards the door doesn't ask again (only: can you drive?)")
	sc.queue_free()
	await _frames(3)
	tm._process(1.0)
	var m0: float = tm.minute_of_day
	tm._process(5.0)
	_check(tm.minute_of_day > m0, "back outside, time moves again")
	tm._running = false

	print("\nFEST DAY TEST: %s (%d failure%s)" % ["PASS" if _fails == 0 else "FAIL", _fails, "" if _fails == 1 else "s"])
	quit(1 if _fails > 0 else 0)
