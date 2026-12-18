# inspection_smoke.gd — brewery inspections (InspectionState + InspectionWalk).
# Checks: one surprise routine visit booked per year; a clean brewery passes;
# minor problems (dirty empty tank, keg left out, pallets 3 high) add up to a fail
# at 3 with a fine + 7-day follow-up; a major (gear in the walkway, wet floor on
# it) fails on its own; kegs in the cold room are fine; a due visit starts by
# itself in the brewery; the walk → report card plays; schedule_visit() for
# later systems (moonshine); save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/inspection_smoke.gd
extends SceneTree

var fail := 0
var st
var scene: Node2D
var world: Node2D

const FAKE_SRC := "extends Node2D\nvar is_clean := true\nvar state := 0\nvar is_on_tap := false\nvar pints_in_keg := 0.0\nvar nights_warm := 0\nvar stacked_on = null\nvar stacked_above = null\nvar kind := 0\nvar age_days := 0\nvar size := 1.0\nvar label := \"Spill\"\nvar last_cip_band := \"\"\nvar spent_grain_lbs := 0.0\nvar spent_grain_removed_lbs := 0.0\nvar spent_grain_day := -1\nvar is_being_carried := false\nvar damaged := false\nvar floor_min := 0.0\nvar path_points := PackedVector2Array()\nfunc needs_repair() -> bool:\n\treturn damaged\nfunc minutes_on_floor() -> float:\n\treturn floor_min\n"
var Fake: GDScript

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[INSPECT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _fake(group: String, pos: Vector2, props: Dictionary = {}) -> Node2D:
	var n: Node2D = Fake.new()
	for k in props:
		n.set(k, props[k])
	n.add_to_group(group)
	world.add_child(n)
	n.global_position = pos
	return n

func _clear_world() -> void:
	for c in world.get_children():
		if c.name != "DoorToOutside":
			c.free()

func _run() -> void:
	Fake = GDScript.new()
	Fake.source_code = FAKE_SRC
	Fake.reload()
	st = root.get_node("/root/InspectionState")
	var tm = root.get_node("/root/TimeManager")
	var em = root.get_node("/root/EconomyManager")
	var sg = root.get_node("/root/SiteGrid")
	root.get_node("/root/TapLineState").reset()
	st.reset()

	scene = Node2D.new()
	scene.name = "FakeBrewery"
	root.add_child(scene)
	current_scene = scene
	world = Node2D.new()
	world.name = "World"
	scene.add_child(world)
	var door := Node2D.new()
	door.name = "DoorToOutside"
	world.add_child(door)
	door.global_position = Vector2(1650, 700)
	await process_frame

	# ── once a year ───────────────────────────────────────────────────────────
	st.ensure_routine_booked()
	st.ensure_routine_booked()
	_check(st.visits.size() == 1 and str(st.visits[0].reason) == "routine", "one routine visit booked for the year")
	var v0: Dictionary = st.visits[0]
	var dpy: int = tm.TOTAL_DAYS_YEAR
	_check(int(v0.day) >= st.today() + 3 and int(v0.day) <= tm.year * dpy, "on a random day later this year (day %d)" % int(v0.day))
	_check(int(v0.hour) >= 9 and int(v0.hour) <= 16, "during the day (%d:00)" % int(v0.hour))
	st.visits.clear()

	# ── a clean brewery passes ────────────────────────────────────────────────
	_fake("fermentor_tanks", Vector2(300, 400), {"state": 1, "is_clean": false})   # fermenting = fine
	_fake("bright_tanks", Vector2(500, 400), {"state": 0, "is_clean": true})
	var cold: Rect2 = sg.cold_box_rect()
	_fake("beer_kegs", cold.get_center(), {"pints_in_keg": 60.0})                 # in the cold room
	var stops: Array = st.run_checks(scene, ["health", "safety"])
	var bad := stops.filter(func(s): return not s.ok)
	_check(stops.size() >= 3 and bad.is_empty(), "clean brewery: %d stops, nothing written up" % stops.size())
	st._active = {"kinds": ["health", "safety"], "reason": "routine", "stops": stops}
	var rep: Dictionary = st.finish_visit()
	_check(rep.passed and st.pass_streak == 1 and st.visits.is_empty(), "passes, streak 1, no follow-up")

	# ── minors add up ─────────────────────────────────────────────────────────
	_clear_world()
	_fake("bright_tanks", Vector2(500, 400), {"state": 0, "is_clean": false})     # empty + dirty
	_fake("beer_kegs", Vector2(400, 500), {"pints_in_keg": 60.0})                 # out of the cooler
	var a := _fake("pallets", Vector2(200, 600))
	var b := _fake("pallets", Vector2(200, 600), {"stacked_on": a})
	var c := _fake("pallets", Vector2(200, 600), {"stacked_on": b})
	a.stacked_above = b; b.stacked_above = c
	stops = st.run_checks(scene, ["health", "safety"])
	bad = stops.filter(func(s): return not s.ok)
	_check(bad.size() == 3, "3 minor findings (dirty tank, keg out, pallets 3 high)")
	var money0: float = em.money
	st._active = {"kinds": ["health", "safety"], "reason": "routine", "stops": stops}
	rep = st.finish_visit()
	_check(not rep.passed and rep.minors == 3 and rep.majors == 0, "3 minors = FAIL")
	_check(is_equal_approx(rep.fine, 3 * st.FINE_MINOR) and is_equal_approx(em.money, money0 - rep.fine), "fined $%d" % int(rep.fine))
	_check(st.visits.size() == 1 and str(st.visits[0].reason) == "follow_up" and int(st.visits[0].day) == st.today() + 7,
			"follow-up booked in 7 days")
	_check(st.pass_streak == 0, "streak reset")
	st.visits.clear()

	# two minors = pass
	c.free(); a.stacked_above = b
	stops = st.run_checks(scene, ["health", "safety"])
	st._active = {"kinds": ["health", "safety"], "reason": "routine", "stops": stops}
	rep = st.finish_visit()
	_check(rep.passed and rep.minors == 2, "2 minors still passes")

	# ── majors ────────────────────────────────────────────────────────────────
	_clear_world()
	var route: Array = st.walkway_route(scene)
	_fake("forklifts", (route[1] as Vector2).lerp(route[2], 0.5))
	stops = st.run_checks(scene, ["safety"])
	bad = stops.filter(func(s): return not s.ok)
	_check(bad.size() == 1 and str(bad[0].severity) == "major" and str(bad[0].note).find("forklift") >= 0, "forklift in the walkway = major")
	_clear_world()
	_fake("messes", (route[1] as Vector2).lerp(route[2], 0.3), {"kind": 0})
	stops = st.run_checks(scene, ["health", "safety"])
	var wet := stops.filter(func(s): return str(s.what) == "Wet floor")
	_check(wet.size() == 1 and str(wet[0].severity) == "major", "liquid spill on the walkway = wet floor (major)")
	_check(stops.filter(func(s): return not s.ok).size() == 1, "...written up once, not also as a spill")
	_clear_world()
	_fake("messes", Vector2(200, 300), {"kind": 1, "age_days": 3})
	stops = st.run_checks(scene, ["health"])
	var spill := stops.filter(func(s): return str(s.what) == "Spill")
	_check(spill.size() == 1 and str(spill[0].severity) == "major", "3-day-old spill = major (pests)")

	# ── the 9 extra checks ────────────────────────────────────────────────────
	var find := func(what: String) -> Array:
		return st.run_checks(scene, ["health", "safety"]).filter(func(s): return str(s.what) == what)
	_clear_world()
	var units0: int = sg.cold_units
	sg.cold_units = 0
	var cr: Array = find.call("Cold room")
	_check(cr.size() == 1 and not cr[0].ok and str(cr[0].severity) == "major", "1. cold room without enough cooling = major")
	sg.cold_units = 99
	_check((find.call("Cold room")[0]).ok, "   cooled cold room passes")
	sg.cold_units = units0
	var tun := _fake("vessels", Vector2(700, 300), {"spent_grain_lbs": 300.0, "spent_grain_removed_lbs": 100.0})
	tun.set("spent_grain_day", st.today())
	var mt: Array = find.call("Mash tun")
	_check(mt.size() == 1 and mt[0].ok, "2. spent grain from TODAY's brew is fine")
	tun.set("spent_grain_day", st.today() - 2)
	mt = find.call("Mash tun")
	_check(mt.size() == 1 and not mt[0].ok, "   from an earlier day = written up (%s)" % (mt[0].note if mt.size() > 0 else ""))
	tun.spent_grain_removed_lbs = 300.0
	_check(find.call("Mash tun").is_empty(), "   cleaned-out mash tun not listed")
	_fake("fermentor_tanks", Vector2(300, 400), {"state": 1, "is_clean": false, "last_cip_band": "skipped"})
	var fv: Array = find.call("Fermenter").filter(func(s): return not s.ok)
	_check(fv.size() == 1 and str(fv[0].note).find("skipped") >= 0, "3. beer in a tank after a skipped clean")
	var cs = root.get_node("/root/CipSupplies")
	var sani0: float = cs.sani_oz
	cs.sani_oz = 0.0
	var ch: Array = find.call("Cleaning chemicals")
	_check(ch.size() == 1 and not ch[0].ok and str(ch[0].note).find("sanitizer") >= 0, "4. no sanitizer on hand")
	cs.sani_oz = sani0
	_check((find.call("Cleaning chemicals")[0]).ok, "   stocked chemicals pass")
	var pk := _fake("pallets", Vector2(400, 600))
	pk.set_meta("packaged_beer_data", {"recipe_name": "Pils"})
	_check(find.call("Packaged beer").size() == 1, "5. case pallet outside the cooler")
	pk.global_position = cold.get_center()
	_check(find.call("Packaged beer").is_empty(), "   in the cooler is fine")
	var yk := _fake("yeast_kegs", Vector2(450, 600), {"state": 1})
	_check(find.call("Yeast keg").size() == 1, "6. yeast keg out of the cooler")
	yk.state = 0
	_check(find.call("Yeast keg").is_empty(), "   an empty yeast keg doesn't count")
	var fi = root.get_node("/root/FloorInventory")
	var lg0: Array = fi.loose_glasses.duplicate(true)
	fi.loose_glasses = []
	for i in 7:
		fi.loose_glasses.append({"id": 900 + i, "x": 1500.0, "y": 600.0, "age": 999.0, "frac": 0.0})
	var tb: Array = find.call("Tables")
	_check(tb.size() == 1 and not tb[0].ok, "7. 7 glasses left on tables")
	fi.loose_glasses = lg0
	var pst = root.get_node("/root/PumpState")
	var cart := _fake("pumps", Vector2(650, 350))
	var gs := GDScript.new()
	gs.source_code = "extends Node2D\nfunc pump_id() -> String:\n\treturn \"cip_pump\"\n"
	gs.reload()
	cart.set_script(gs)
	cart.add_to_group("pumps")
	pst.set_wear("cip_pump", 100.0, 10.0)
	var wp: Array = find.call("CIP pump")
	_check(wp.size() == 1 and not wp[0].ok, "8. failed CIP pump still in service")
	pst.set_wear("cip_pump", 75.0, 10.0)
	wp = find.call("CIP pump")
	_check(wp.size() == 1 and not wp[0].ok and str(wp[0].note).find("Leaking") >= 0, "   leaking seal written up")
	pst.set_wear("cip_pump", 10.0, 10.0)
	_check((find.call("CIP pump")[0]).ok, "   serviced pump passes")
	pst.reset()
	var hose := _fake("ground_hoses", Vector2.ZERO, {"floor_min": 23.0 * 60.0,
			"path_points": PackedVector2Array([Vector2(800, 500), Vector2(900, 500), Vector2(1000, 500)])})
	_check(find.call("Hose").is_empty(), "9. hose on the floor 23 h = fine")
	hose.floor_min = 25.0 * 60.0
	var hs: Array = find.call("Hose")
	_check(hs.size() == 1 and not hs[0].ok and (hs[0].pos as Vector2).is_equal_approx(Vector2(900, 500)), "   over 24 h = trip hazard, marked mid-hose")
	var real_hose = load("res://scripts/brewing/hose_ground.gd").new()
	world.add_child(real_hose)
	_check(real_hose.laid_gm >= 0.0 and real_hose.minutes_on_floor() < 1.0, "   real floor hoses record when they were laid")
	root.get_node("/root/TimeManager").spend_minutes(25.0 * 60.0)
	_check(real_hose.minutes_on_floor() >= 24.0 * 60.0, "   and age with the clock")
	real_hose.free()

	# ── the walk plays + report card ─────────────────────────────────────────
	_clear_world()
	_fake("bright_tanks", Vector2(1500, 500), {"state": 0, "is_clean": false})
	st.schedule_visit(["health", "safety"], st.today(), 0, "routine")
	await create_timer(1.5).timeout
	var walk = scene.get_node_or_null("InspectionWalk")
	_check(walk != null and st.is_running(), "a due visit starts by itself in the brewery")
	if walk:
		walk._skip()
		await process_frame
		_check(walk._report_layer != null and not st.is_running(), "skip → report card, visit graded")
		_check(walk._markers.size() >= 1, "markers popped at the stops (%d)" % walk._markers.size())
		walk._close()
		await process_frame
	_check(scene.get_node_or_null("InspectionWalk") == null, "report closed")
	_check(st.history.size() >= 1 and bool(st.history[st.history.size() - 1].passed), "1 minor → passed, in history")

	# ── hooks + save ──────────────────────────────────────────────────────────
	st.visits.clear()
	st.schedule_visit(["health", "safety"], st.today() + 30, 10, "strike")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(st.get_save_data()))
	st.reset()
	st.load_save_data(saved)
	_check(st.visits.size() == 1 and str(st.visits[0].reason) == "strike" and int(st.visits[0].day) == st.today() + 30,
			"schedule_visit() for other systems + save/load")
	_check(st.history.size() >= 1, "history saved")

	st.reset()
	print("[INSPECT] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
