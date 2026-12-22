extends SceneTree
# Where you host: the lot shrinks as you build, the taproom takes over, and old saves with
# the misspelt "Kölsh FEST" still load.
#   godot --headless --path . -s scripts/tests/fest_venues_test.gd

var _fails := 0
var _ok := 0
func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if cond:
		_ok += 1
	else:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _build_out(rows: int) -> void:
	var grid = root.get_node("SiteGrid")
	grid.room_squares.clear()
	for r in rows:
		for cx in range(12, 23):
			grid.claim_square("brewery", Vector2i(cx, 4 + r))

func _ids() -> Array:
	return FestVenues.spots().filter(func(s): return s["ok"]).map(func(s): return s["id"])

## Go to your FEST at `spot` and check that people can use everything there.
func _visit(spot: String, tents: int) -> void:
	var fd = root.get_node("FestDay")
	var fm = root.get_node("FestMorning")
	fd.hosting_log = {"key": "", "done": []}
	fd._clear_today()
	_check(fd.choose_spot(spot), "%s: picked" % spot)
	fm.go_home_fest()
	await _frames(12)
	var sc = current_scene
	var g: FestGrounds = sc.grounds
	_check(sc.spot_kind == spot.get_slice("/", 1) and fd.attendees.size() == tents and g.brewers.size() == tents, "%s: %d breweries, each with a tent (%d)" % [spot, tents, g.brewers.size()])
	_check(not fd.choose_spot("brewery/lot"), "%s: it's set up, no moving it now" % spot)
	if sc.fest_ui:
		sc.fest_ui._close()
	var rects: Array = []
	for cs in g._solid.get_children():
		rects.append(Rect2(cs.position - cs.shape.size * 0.5, cs.shape.size))
	var ground := Rect2(-g.half_w, 0, g.half_w * 2.0, g.depth)
	var bad: Array = []
	for k in fd.CHORES:
		for i in 8:
			var at: Vector2 = g._chore(k)["at"]
			if not ground.has_point(at) or rects.any(func(r): return r.grow(10.0).has_point(at)):
				bad.append([k, at])
	for s in g.stations:
		if not ground.has_point(s["at"]) or rects.any(func(r): return r.grow(-4.0).has_point(s["at"])):
			bad.append([s["kind"], s["at"]])
	for s in g.spots:
		if not ground.has_point(s["at"]):
			bad.append(["spot", s["at"]])
	_check(bad.is_empty(), "%s: every job, tent and table can be reached %s" % [spot, bad])
	var far := g.guests.filter(func(p): return not ground.grow(30.0).has_point(p.position))
	_check(far.is_empty(), "%s: the crowd is on the grounds (%d outside)" % [spot, far.size()])
	var pl: Vector2 = g.to_local(sc._player().global_position)
	_check(ground.has_point(pl) and not rects.any(func(r): return r.has_point(pl)), "%s: you start inside, by the way out" % spot)

func _run() -> void:
	await _frames(3)
	var fd = root.get_node("FestDay"); var tm = root.get_node("TimeManager"); var fh = root.get_node("FestHosts")
	var fm = root.get_node("FestMorning"); var gm = root.get_node("GameManager"); var ft = root.get_node("FlagshipTracker")
	root.get_node("BreweryOpenings").open_all()
	gm.is_new_game = false
	tm.year = 2; tm.month = 6
	var fest = null
	for f in CupsFestsDatabase.all_fests():
		if f.month == 6:
			fest = f
	tm.day = fest.day
	fh.host_of(fest.event_name)
	fh.host[fest.event_name] = "player"
	ft.host_year[fest.event_name] = 2
	fm.answered_key = fm.today_key()
	fm.selected_entries = [{"brand": "Hop Boat", "style": fd.FH.fest_styles(fest.event_name)[0], "quality": 86.0}]

	print("— how much land is left —")
	_build_out(0)
	_check(_ids() == ["brewery/lot", "brewery/taproom"], "nothing built: the big lot, or indoors")
	_build_out(1)
	_check(_ids()[0] == "brewery/lot", "one row built out front: the big lot still fits")
	_build_out(3)
	_check(_ids() == ["brewery/yard", "brewery/taproom"], "three rows: a small lot")
	_check(FestVenues.taproom_size().x == 1200.0 + 100.0 * (24 / FestVenues.SQUARES_PER_STEP), "and those rooms make the taproom wider (%d)" % FestVenues.taproom_size().x)
	_build_out(6)
	_check(_ids() == ["brewery/taproom"], "six rows: only the taproom has room")
	_check(FestVenues.spots().size() == 2 and not FestVenues.spots()[0]["ok"], "and the picker says why")
	fd.host_spot = "brewery/lot"
	_check(fd.hosting_spot()["kind"] == "taproom" and not fd.choose_spot("brewery/lot"), "your favourite spot is gone: it moves indoors")
	var ui = load("res://scripts/brewtown/fest_morning_ui.gd").new()
	root.add_child(ui)
	ui.open_mode("prompt")
	await _frames(3)
	var btns: Array = ui._body.get_children().filter(func(b): return b is Button and not b.is_queued_for_deletion())
	_check(btns[0].disabled and btns[1].text.begins_with("◉") and not btns[1].disabled, "the morning prompt offers both, one greyed out")
	ui.queue_free()

	print("— each place —")
	_build_out(0)
	await _visit("brewery/taproom", 4)
	_check(fd.in_your_taproom() and root.get_node("DayPlan").can_open_taproom() != "", "taproom closed to regulars")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fd.get_save_data()))
	fd.load_save_data(saved)
	_check(fd.hosting_spot()["id"] == "brewery/taproom" and fd.host_spot == "brewery/taproom", "a save remembers where it is")
	fd.hosting_log.erase("spot")
	_check(fd.hosting_spot()["kind"] == "lot", "a save from before: on the lot, as it was")
	_build_out(3)
	await _visit("brewery/yard", 6)
	_check(not fd.in_your_taproom() and root.get_node("DayPlan").can_open_taproom() == "", "out on the lot, the taproom can open as usual")
	_build_out(6)
	await _visit("brewery/taproom", FestVenues.rivals("taproom"))
	_build_out(0)
	await _visit("brewery/lot", 8)

	print("— tables away and back —")
	fd.hosting_log = {"key": "", "done": []}
	fd.host_spot = "brewery/taproom"
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	var room = current_scene.get_node("World/Taproom")
	var gate = current_scene.get_node("World/FestGateIndoors")
	_check(gate.is_open() and not room.get_node("Table1").visible, "FEST in the taproom: arch up, tables away")
	_check(room.get_node("Table1").find_children("*", "CollisionShape2D", false, false).all(func(c): return c.disabled), "nothing left to bump into")
	_check(room.get_node("TaproomBarArt")._table_sprites.all(func(s): return not s.visible), "chairs too")
	fd.host_spot = "brewery/lot"
	gate.refresh()
	await _frames(2)
	_check(not gate.is_open() and room.get_node("Table1").visible and room.get_node("TaproomBarArt")._table_sprites.all(func(s): return s.visible), "FEST outside: tables stay")

	print("— the spelling —")
	var SS = load("res://scripts/core/save_system.gd")
	var old := JSON.stringify({"host": {"Kölsh FEST": "player"}, "stamps": ["award_kolsh_fest", "award_kolsh_fest_gold"]})
	var now = JSON.parse_string(SS.update_old_names(old))
	_check(now["host"].has("Kölsch FEST") and now["stamps"] == ["award_kolsch_fest", "award_kolsch_fest_gold"], "old saves get the right name")
	_check(CupsFestsDatabase.all_fests().any(func(f): return f.event_name == "Kölsch FEST"), "it's on the calendar as Kölsch FEST")
	_check(ResourceLoader.exists("res://assets/awards/kolsch_fest.png"), "with its medal")
	print("%d ok, " % _ok, "ALL PASS" if _fails == 0 else "%d FAILED" % _fails)
	quit(1 if _fails > 0 else 0)
