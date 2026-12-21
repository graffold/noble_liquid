# tap_line_smoke.gd — tap line cleaning (TapLineState + TapLineMenu).
# Checks: 14-day window → overdue penalty from day 15, carryover by family
# (plain 1/10, flavored 1/4, sour 3/4, same family none), cleaning only while
# CLOSED, 1-line and 4-line cleaning on the 4-port keg, soak → rinse, opening the
# taproom before rinsing → cleaner taste, the menu opening on real back-bar taps,
# and save/load round-trip.
# Run:  Godot --headless --path . -s res://scripts/tests/tap_line_smoke.gd
extends SceneTree

var fail := 0
var tls
var tm
var gm

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TAPLINE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _days(n: int) -> void:
	tm.spend_minutes(1440.0 * n)

func _run() -> void:
	tls = root.get_node("/root/TapLineState")
	tm = root.get_node("/root/TimeManager")
	gm = root.get_node("/root/GameManager")
	var em = root.get_node("/root/EconomyManager")
	em.add_money(1000.0)
	tls.reset()

	# ── 14-day window ─────────────────────────────────────────────────────────
	var r: Dictionary = tls.on_pour("T1", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(float(r.penalty) == 0.0, "fresh line: no penalty")
	_days(14)
	r = tls.on_pour("T1", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(float(r.penalty) == 0.0 and not tls.is_overdue("T1"), "day 14: still fine")
	_days(1)
	r = tls.on_pour("T1", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(tls.is_overdue("T1") and float(r.penalty) == tls.OVERDUE_PENALTY, "day 15: overdue −5 per pint")
	_check(tls.lines_failing_inspection(["T1", "T2"]) == ["T1"], "inspector hook lists the overdue line")

	# ── carryover ─────────────────────────────────────────────────────────────
	tls.reset()
	tls.on_pour("T2", "Hop Moon", "American IPA", 16.0, 1984.0)
	r = tls.on_pour("T2", "Pale Rider", "American Pale Ale", 16.0, 1984.0)
	_check(float(r.penalty) == 0.0, "same family (IPA → Pale) = no carryover")
	r = tls.on_pour("T2", "Night Stout", "American Stout", 16.0, 1984.0)
	_check(float(r.penalty) == 5.0 and tls.carry_kind("T2") == "plain", "plain → different family: −5")
	# 1/10 of a 1984 oz keg = 198.4 oz ≈ 12.4 pints; pour 13 more and it's gone
	for i in 13:
		tls.on_pour("T2", "Night Stout", "American Stout", 16.0, 1984.0)
	_check(tls.carry_kind("T2") == "", "plain carryover gone after 1/10 keg")
	tls.on_pour("T3", "Tart Cherry", "Fruited Sour", 16.0, 1984.0)
	r = tls.on_pour("T3", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(float(r.penalty) == 15.0 and tls.carry_kind("T3") == "sour", "sour → IPA: −15")
	for i in 80:
		tls.on_pour("T3", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(tls.carry_kind("T3") == "sour", "sour still there after 80 pints (3/4 keg = 93)")
	tls.on_pour("T4", "Cake Day", "Pastry Stout", 16.0, 1984.0)
	r = tls.on_pour("T4", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(float(r.penalty) == 10.0 and tls.carry_kind("T4") == "flavored", "flavored → IPA: −10")

	# ── cleaning: closed only, 1 or 4 lines, soak → rinse ─────────────────────
	gm.current_state = gm.GameState.TAPROOM
	_check(tls.start_cleaning(["T3"]) != "", "can't clean while the taproom is open")
	gm.current_state = gm.GameState.PLAYING
	var cs = root.get_node("/root/CipSupplies")
	cs.line_oz = 0.0
	_check(tls.start_cleaning(["T3"]).find("line cleaner") >= 0, "no line cleaner → can't clean")
	cs.line_oz = 80.0
	var money0: float = em.money
	_check(tls.start_cleaning(["T3"]) == "", "clean one line while closed")
	_check(is_equal_approx(cs.line_oz, 70.0) and is_equal_approx(em.money, money0), "uses one fill of line cleaner (no cash)")
	_check(tls.is_offline("T3") and tls.stage("T3") == "soaking", "line is soaking + offline")
	_check(tls.start_cleaning(["T4"]) != "", "only one cleaning keg: second job refused")
	_check(tls.rinse("T3") != "", "can't rinse before the soak is done")
	tm.spend_minutes(61.0)
	_check(tls.stage("T3") == "rinse", "soak done → rinse")
	_check(tls.rinse("T3") == "", "rinse")
	_check(not tls.is_offline("T3") and tls.carry_kind("T3") == "" and tls.days_since_clean("T3") == 0, "rinsed line is clean")
	_check(tls.start_cleaning(["T1", "T2", "T3", "T4", "T5"]) != "", "5 lines won't fit 4 ports")
	_check(tls.start_cleaning(["T1", "T2", "T3", "T4"]) == "", "clean 4 lines at once")
	_check(tls.is_offline("T1") and tls.is_offline("T4"), "all 4 offline")
	# open the taproom mid-soak → counted clean but never rinsed
	# (not gm.enter_taproom(): that also writes a save)
	gm.current_state = gm.GameState.TAPROOM
	gm.taproom_mode_changed.emit(true)
	_check(not tls.is_offline("T1"), "opening cut the clean short")
	r = tls.on_pour("T1", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(float(r.penalty) == tls.CLEANER_TASTE_PENALTY and "cleaner" in r.notes, "unrinsed: tastes of cleaner")
	tls.on_pour("T1", "Hop Moon", "American IPA", 16.0, 1984.0)
	tls.on_pour("T1", "Hop Moon", "American IPA", 16.0, 1984.0)
	r = tls.on_pour("T1", "Hop Moon", "American IPA", 16.0, 1984.0)
	_check(float(r.penalty) == 0.0, "cleaner taste gone after 3 pints")
	gm.current_state = gm.GameState.PLAYING
	gm.taproom_mode_changed.emit(false)

	# ── save / load ───────────────────────────────────────────────────────────
	tls.start_cleaning(["T2"])
	var data: Dictionary = JSON.parse_string(JSON.stringify(tls.get_save_data()))
	tls.reset()
	tls.load_save_data(data)
	_check(tls.is_offline("T2") and tls.stage("T2") == "soaking", "cleaning job survives save/load")
	_check(tls.cleaning_kegs == 1, "cleaning keg count saved")

	# ── line cleaner is bought with the cleaning chemicals ────────────────────
	# (chemical orders are a cart of jugs / pails / drums / totes now)
	cs.line_oz = 20.0
	cs.cart_clear()
	cs.cart_add("line", "jug", 1)
	var jug_oz: float = float(cs.cart_oz()["line"])
	var quotes: Array = cs.get_chem_order_quotes()
	var asap_cost: float = 0.0
	for q in quotes:
		if q.key == "asap":
			asap_cost = float(q.cost)
	_check(jug_oz > 0.0 and cs.place_chem_order("asap") == "" and is_equal_approx(cs.line_oz, 20.0 + jug_oz),
			"ASAP chemical order adds a 1 gal jug of line cleaner (20 → %.0f oz)" % cs.line_oz)
	_check(asap_cost > 0.0, "the order costs money ($%.0f)" % asap_cost)

	# ── staff: bartenders who can clean lines, overnight ─────────────────────
	tls.reset()
	var sr = root.get_node("/root/StaffRoster")
	var wp = root.get_node("/root/WeeklyPlan")
	var plain = sr.generate_candidate(-1, 1234, ["front"])
	plain.can_clean_lines = false
	plain.daily_wage = sr._wage_for(plain)
	var cleaner = sr.generate_candidate(-1, 1234, ["front"])
	cleaner.can_clean_lines = true
	cleaner.daily_wage = sr._wage_for(cleaner)
	_check(cleaner.daily_wage > plain.daily_wage, "line-cleaning bartender costs more ($%d vs $%d)" % [int(cleaner.daily_wage), int(plain.daily_wage)])
	var rolled := 0
	for i in 200:
		if sr.generate_candidate(-1, 5000 + i, ["front"]).can_clean_lines:
			rolled += 1
	_check(rolled > 20 and rolled < 160, "only some bartender applicants can clean lines (%d of 200)" % rolled)
	_check(Employee.from_dict(cleaner.to_dict()).can_clean_lines, "can_clean_lines saves")
	sr.hire(plain)
	wp.set_worker_focus(plain.id, "front")
	for t in ["L1", "L2", "L3", "L4"]:
		tls._line(t)
	tls._lines["L1"]["clean_day"] = tls.today() - 20          # overdue
	tls._lines["L2"]["clean_day"] = tls.today() - 13          # due within 2 days
	tls._lines["L3"]["carry_kind"] = "sour"; tls._lines["L3"]["carry_oz"] = 300.0
	tls._lines["L4"]["clean_day"] = tls.today() - 3           # fine
	tls.run_staff_cleaning()
	_check(tls.last_night.is_empty() and tls.is_overdue("L1"), "a bartender who can't clean lines doesn't")
	sr.hire(cleaner)
	wp.set_worker_focus(cleaner.id, "front")
	# default rules: every night, 2 lines each, due within 2 days, sour = always
	var oz0: float = cs.line_oz
	tls.run_staff_cleaning()
	_check(tls.carry_kind("L3") == "", "default: sour line always cleaned")
	_check(not tls.is_overdue("L1") and tls.days_since_clean("L2") == 0, "default: + 2 lines from the queue (overdue, due in 1 day)")
	_check(tls.days_since_clean("L4") == 3, "default: a line 11 days from due is left alone")
	_check(is_equal_approx(cs.line_oz, oz0 - cs.LINE_CLEANER_PER_FILL), "3 lines on one keg = one fill of cleaner")
	print("[TAPLINE] report: ", tls.night_report())

	# ── player rules ──────────────────────────────────────────────────────────
	var setl := func(t: String, since: int, kind: String = "") -> void:
		tls._line(t)
		tls._lines[t]["clean_day"] = tls.today() - since
		tls._lines[t]["carry_kind"] = kind
		tls._lines[t]["carry_oz"] = 300.0 if kind != "" else 0.0
	for t in ["L1", "L2", "L3", "L4"]:
		setl.call(t, 0)
	tls.set_rule("lines_each", 1)
	setl.call("L1", 20); setl.call("L2", 13); setl.call("L3", 0, "sour")
	tls.run_staff_cleaning()
	_check(tls.carry_kind("L3") == "" and not tls.is_overdue("L1") and tls.days_since_clean("L2") == 13,
			"1 line each: always-sour goes past the limit, then only the overdue line")
	# priority over X
	tls.set_rule("due_within", 7)
	tls.set_carry_rule("sour", "priority", 3)
	setl.call("L2", 0); setl.call("L5", 0, "sour"); setl.call("L6", 12); setl.call("L7", 9)
	tls.run_staff_cleaning()
	_check(tls.days_since_clean("L6") == 0 and tls.carry_kind("L5") == "sour",
			"priority over 3 days: a tap due in 2 days still goes first")
	setl.call("L6", 0); setl.call("L5", 0, "sour"); setl.call("L7", 12)
	tls.set_carry_rule("sour", "priority", 1)
	tls.run_staff_cleaning()
	_check(tls.carry_kind("L5") == "" and tls.days_since_clean("L7") == 12,
			"priority over 1 day: the sour line beats a tap due in 2 days")
	# never
	setl.call("L7", 0)
	tls.set_rule("due_within", 2)
	tls.set_carry_rule("flavored", "never")
	setl.call("L8", 3, "flavored")
	tls.run_staff_cleaning()
	_check(tls.carry_kind("L8") == "flavored", "no cleaning after flavored: line left as is")
	tls.set_carry_rule("family", "always")
	setl.call("L9", 1, "plain")
	tls.run_staff_cleaning()
	_check(tls.carry_kind("L9") == "", "always after a different style family")
	# nights
	var none: Array = [false, false, false, false, false, false, false]
	tls.set_rule("days", none)
	setl.call("L9", 20)
	tls.run_staff_cleaning()
	_check(tls.last_night.is_empty() and tls.is_overdue("L9"), "night off: nobody cleans")
	var yesterday: int = posmod(tls.today() - 2, 7)
	tls.set_clean_day(yesterday, true)
	tls.run_staff_cleaning()
	_check(not tls.is_overdue("L9"), "turn that night on → cleaned")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(tls.get_save_data()))
	tls.staff_rules = tls.DEFAULT_RULES.duplicate(true)
	tls.load_save_data(saved)
	_check(int(tls.rule("lines_each")) == 1 and str(tls.rule("flavored").mode) == "never" \
			and bool((tls.rule("days") as Array)[yesterday]), "rules survive save/load")
	tls.staff_rules = tls.DEFAULT_RULES.duplicate(true)
	setl.call("L2", 13)
	cs.line_oz = 0.0
	tls._lines["L4"]["clean_day"] = tls.today() - 20
	tls.run_staff_cleaning()
	_check(tls.last_night.is_empty(), "no line cleaner → staff can't clean")
	cs.line_oz = 80.0
	tls.start_cleaning(["L4"])
	tm.spend_minutes(90.0)
	tls.run_staff_cleaning()
	_check(not tls.is_offline("L4") and tls.days_since_clean("L4") == 0, "staff rinse a soak you left waiting")
	wp.set_worker_focus(cleaner.id, "brewing")
	tls._lines["L1"]["clean_day"] = tls.today() - 20
	tls.run_staff_cleaning()
	_check(tls.last_night.is_empty(), "off the bar this week → no line cleaning")
	sr.depart(plain.id, "fired")
	sr.depart(cleaner.id, "fired")

	# ── real back-bar taps + menu ─────────────────────────────────────────────
	tls.reset()
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var row := Node2D.new()
	scene.add_child(row)
	var TH = load("res://scripts/taproom/tap_handle_taproom.gd")
	var taps: Array = []
	for i in 6:
		taps.append(TH.spawn_back_bar_tap(row, Vector2(100 + 50 * i, 100), "TapHandle%d" % (i + 1)))
	await process_frame
	var four: Array = TapLineMenu.four_from(taps[1])
	_check(four.size() == 4 and four[0] == taps[1] and four[3] == taps[4], "4 lines = this tap + next 3")
	four = TapLineMenu.four_from(taps[5])
	_check(four[0] == taps[2] and four[3] == taps[5], "near the end it shifts back (taps 3–6)")
	TapLineMenu.open(taps[0])
	await process_frame
	var menu = scene.get_node_or_null("TapLineMenu")
	_check(menu != null, "menu opens at a tap while closed")
	if menu:
		menu._close()
	await process_frame
	gm.current_state = gm.GameState.TAPROOM
	taps[0]._open_line_menu()
	await process_frame
	_check(scene.get_node_or_null("TapLineMenu") == null, "menu blocked while the taproom is open")
	gm.current_state = gm.GameState.PLAYING
	for t in taps:
		t.queue_redraw()
	await process_frame
	await process_frame

	print("[TAPLINE] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
