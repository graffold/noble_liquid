# cip_dose_math_test.gd — headless: caustic dose math + the measuring vessel.
# • % is by volume of the WATER CHARGED (128 fl oz/gal): cold 2% = 2.56 oz/gal,
#   hot 1.5% = 1.92 oz/gal; pour → % round-trips.
# • every tank size: vessel = cylinder for small charges, pitcher for big ones,
#   standard dose fits, and the target line MOVES as the % is dialed.
# • the drawn vessel: numbers/line from one volume→height map; pitcher marks
#   bunch toward the (wider) top; pour can't overfill; big pours get wider
#   accuracy windows.
# Run: godot --headless --path <project> --script scripts/tests/cip_dose_math_test.gd
extends SceneTree

var _fails := 0
var CS
var EP

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _near(a: float, b: float, eps: float = 0.01) -> bool:
	return absf(a - b) <= eps

func _run() -> void:
	await process_frame
	CS = load("res://scripts/brewing/cip_session.gd")
	EP = load("res://scripts/brewing/enzyme_pour_minigame.gd")
	print("── dose math ──")
	_check(_near(CS.target_caustic_oz(10.0, 2.0), 25.6), "cold 2%% of 10 gal = 25.6 oz (got %.2f)" % CS.target_caustic_oz(10.0, 2.0))
	_check(_near(CS.target_caustic_oz(10.0, 1.5), 19.2), "hot 1.5%% of 10 gal = 19.2 oz (got %.2f)" % CS.target_caustic_oz(10.0, 1.5))
	_check(_near(CS.target_caustic_oz(1.0, 100.0), 128.0), "100% of 1 gal = 128 oz (a whole gallon)")
	_check(_near(CS.caustic_pct_from_oz(25.6, 10.0), 2.0), "25.6 oz into 10 gal reads back 2.00%")
	_check(_near(CS.caustic_pct_from_oz(CS.target_caustic_oz(37.3, 1.5), 37.3), 1.5), "round-trip 1.5% in 37.3 gal")
	_check(_near(CS.standard_pct_for_temp(70.0), 2.0), "cold/ambient water standard = 2%")
	_check(_near(CS.standard_pct_for_temp(150.0), 1.5), "hot water standard = 1.5%")
	print("── cone geometry: just enough water to keep the pump fed ──")
	var t5 := {"capacity_bbl": 5.0, "tank_form": "normal"}
	var t15 := {"capacity_bbl": 15.0, "tank_form": "normal"}
	var g5: Dictionary = CS.tank_geometry(t5)
	_check(String(g5["kind"]) == "cone" and _near(float(g5["dia_ft"]), 3.0) and _near(float(g5["bottom_ft"]), 3.0), "5 BBL FV = ø3 ft with a 3 ft cone")
	var cone5: float = CS.cone_full_for_tank(t5)
	_check(_near(cone5, PI * 1.5 * 1.5 * 3.0 / 3.0 * 7.48052, 0.05), "5 BBL cone holds π r² h / 3 = %.1f gal" % cone5)
	var prime5: float = CS.min_water_for_tank(t5)
	var aim5: float = CS.fill_target_for_tank(t5)
	_check(prime5 >= 9.5 and prime5 <= 12.0, "5 BBL prime (pump never runs dry) ≈ 10 gal (got %.1f)" % prime5)
	_check(aim5 >= 12.0 and aim5 <= 15.0, "5 BBL aim charge in the user's 10-15 gal band (got %.1f)" % aim5)
	_check(_near(CS.target_caustic_oz(10.0, 2.0), 25.6, 0.05), "2% of 10 gal = 25.6 oz (user: ~25 oz)")
	var lvl5: float = CS.level_for_gal(g5, aim5)
	_check(lvl5 < float(g5["bottom_ft"]), "5 BBL aim sits INSIDE the cone (%.2f ft up a 3 ft cone)" % lvl5)
	var mw5_side: float = CS.gal_at_level(g5, 3.5)
	_check(_near(mw5_side, cone5 + PI * 1.5 * 1.5 * 0.5 * 7.48052, 0.05), "6 in above the cone adds π r² × 0.5 ft (%.1f gal at a side manway)" % mw5_side)
	var t30 := {"capacity_bbl": 30.0, "tank_form": "normal"}
	var g30: Dictionary = CS.tank_geometry(t30)
	_check(_near(CS.level_for_gal(g30, CS.manway_max_for_tank(t30)), float(g30["bottom_ft"]) + 0.5, 0.01), "30 BBL manway lip = 6 in above the cone")
	_check(CS.fill_target_for_tank(t5, "gammajet") < CS.fill_target_for_tank(t5, "static"), "gamma jet needs less water than a static ball")
	for gk in [t5, {"capacity_bbl": 50.0, "tank_form": "stubby"}, {"capacity_bbl": 30.0, "tank_form": "horizontal"}]:
		var gg: Dictionary = CS.tank_geometry(gk)
		var hh: float = float(gg["dia_ft"]) * 0.3
		_check(_near(CS.level_for_gal(gg, CS.gal_at_level(gg, hh)), hh, 0.005), "%s level↔gallons round-trips" % String(gg["kind"]))
	var bbt := {"capacity_bbl": 15.0, "footprint_tiles": 3.95 / 3.0, "height_ft": 9.7, "cone_drop_ft": 3.95 * 0.193}
	_check(String(CS.tank_geometry(bbt)["kind"]) == "dish", "bright tank's shallow bottom is treated as a dish")
	var part: float = aim5 * 0.6
	_check(CS.target_caustic_oz(part, 2.0) < CS.target_caustic_oz(aim5, 2.0), "less water → less caustic")

	print("── every tank size (static ball) ──")
	print("  BBL  form        ø ft  cone ft  cone gal   prime   aim gal   2% oz  1.5% oz   vessel")
	var sizes: Array = [5.0, 15.0, 30.0, 50.0, 100.0, 250.0]
	var saw_cyl := false
	var saw_pitch := false
	for bbl in sizes:
		for form in ["normal", "stubby", "horizontal"]:
			var t := {"capacity_bbl": bbl, "tank_form": form}
			var g: Dictionary = CS.tank_geometry(t)
			for ball in ["static", "gammajet"]:
				var water: float = CS.fill_target_for_tank(t, ball)
				var cold: float = CS.target_caustic_oz(water, 2.0)
				var hot: float = CS.target_caustic_oz(water, 1.5)
				var v: Dictionary = _vessel_for(water, cold)
				if ball == "static":
					print("  %-4s %-11s %4.1f  %6.1f  %8.0f  %6.1f  %8.1f  %6.0f  %7.0f   %s %.0f oz" % [str(int(bbl)), form, float(g["dia_ft"]), float(g["bottom_ft"]),
						CS.cone_full_for_tank(t), CS.min_water_for_tank(t, ball), water, cold, hot, v["kind"], v["capacity_oz"]])
				_check(float(v["capacity_oz"]) >= cold, "%d BBL %s %s: 2%% dose fits the %s" % [int(bbl), form, ball, v["kind"]])
				_check(water < CS.cone_full_for_tank(t), "%d BBL %s %s: the aim charge stays inside the cone/sump" % [int(bbl), form, ball])
				_check(water > CS.min_water_for_tank(t, ball), "%d BBL %s %s: aim is above the prime line" % [int(bbl), form, ball])
				if v["kind"] == "cylinder": saw_cyl = true
				else: saw_pitch = true
	_check(saw_cyl and saw_pitch, "both cylinders and pitchers get used across tank sizes")
	var v5: Dictionary = _vessel_for(aim5, CS.target_caustic_oz(aim5, 2.0))
	_check(v5["kind"] == "cylinder", "5 BBL → graduated cylinder")
	var t250 := {"capacity_bbl": 250.0}
	var w250: float = CS.fill_target_for_tank(t250)
	var v250: Dictionary = _vessel_for(w250, CS.target_caustic_oz(w250, 2.0))
	_check(v250["kind"] == "pitcher", "250 BBL → measuring pitcher")

	print("── the target line moves with the dial ──")
	for case in [[5.0, 70.0], [15.0, 70.0], [15.0, 150.0], [100.0, 70.0]]:
		var water: float = CS.fill_target_for_tank({"capacity_bbl": case[0]})
		var std_pct: float = CS.standard_pct_for_temp(case[1])
		var std_oz: float = CS.target_caustic_oz(water, std_pct)
		var ys: Array = []
		for pct in [0.5, 1.0, std_pct, 2.5, 3.0]:
			var tgt: float = CS.target_caustic_oz(water, pct)
			var mg = _make_pour(tgt, water, std_pct)
			ys.append(mg._vessel.y_for_oz(tgt))
			_check(tgt <= mg._capacity_oz, "%d BBL @%d°F %.1f%%: %.0f oz target inside the %s (%.0f oz)" % [int(case[0]), int(case[1]), pct, tgt, mg._vessel_kind, mg._capacity_oz])
			mg.free()
		var moves := true
		for i in range(1, ys.size()):
			if not (float(ys[i]) < float(ys[i - 1]) - 4.0):
				moves = false
		_check(moves, "%d BBL @%d°F: line climbs as %% goes up (y %s)" % [int(case[0]), int(case[1]), str(ys.map(func(y): return int(y)))])

	print("── vessel drawing maths ──")
	var cyl = _make_pour(57.0, 22.3, 2.0)
	_check(cyl._vessel_kind == "cylinder", "5 BBL charge (22.3 gal): 57 oz pour uses a cylinder")
	var c: Vector2 = cyl._vessel.oz_steps()
	_check(cyl._capacity_oz / c.x <= 10.0 and cyl._capacity_oz / c.x >= 4.0, "cylinder has 4-10 numbered marks (every %s oz on %s oz)" % [c.x, cyl._capacity_oz])
	var d_low: float = cyl._vessel.y_for_oz(10.0) - cyl._vessel.y_for_oz(20.0)
	var d_high: float = cyl._vessel.y_for_oz(60.0) - cyl._vessel.y_for_oz(70.0)
	_check(_near(d_low, d_high, 0.05), "cylinder marks evenly spaced (%.2f vs %.2f px)" % [d_low, d_high])
	cyl.free()
	var pit = _make_pour(300.0, 117.0, 2.0)
	_check(pit._vessel_kind == "pitcher", "300 oz pour uses a pitcher (%.0f oz = %.0f gal)" % [pit._capacity_oz, pit._capacity_oz / 128.0])
	var cap: float = pit._capacity_oz
	var p_low: float = pit._vessel.y_for_oz(0.0) - pit._vessel.y_for_oz(cap * 0.1)
	var p_high: float = pit._vessel.y_for_oz(cap * 0.8) - pit._vessel.y_for_oz(cap * 0.9)
	_check(p_high < p_low, "pitcher marks bunch toward the wide top (%.1f px low vs %.1f px high)" % [p_low, p_high])
	_check(_near(pit._vessel.y_for_oz(cap), pit._vessel._rim_y() + pit._vessel.HEADROOM, 0.5), "full-capacity mark sits just under the rim")
	var rs: Array = pit._vessel.pitcher_right_step()
	_check(rs.size() == 2, "pitcher has a gallon/quart scale on the other side (%s per %s oz)" % [rs[1], rs[0]])
	# Tolerance scales: 2 oz off a 300 oz pour is still perfect.
	_check(pit.accuracy_for(302.0) >= 0.99, "2 oz off a 300 oz pitcher pour = perfect")
	# Can't overfill.
	pit._available_oz = 99999.0
	for i in 2000:
		pit._do_pour(1.0)
	_check(_near(pit._current_oz, cap), "pouring forever stops at the brim (%.0f oz)" % pit._current_oz)
	pit.free()
	# Enzyme default (no vessel config) still works and keeps 1-oz windows.
	var enz = EP.new()
	enz.start({"target_oz": 25.0, "available_oz": 100.0})
	root.add_child(enz)
	await process_frame
	_check(enz._capacity_oz >= 25.0 and enz._vessel_kind == "cylinder", "enzyme pour defaults to a cylinder (%s oz)" % enz._capacity_oz)
	_check(enz.accuracy_for(29.0) < 0.9, "enzyme windows unchanged (4 oz off 25 oz is not perfect)")
	enz.free()

	print("── chemical containers + bulk pricing ──")
	var cs = root.get_node("CipSupplies")
	for chem in ["caustic", "acid", "sani"]:
		var pail: float = cs.price_per_oz(chem, "pail")
		var drum: float = cs.price_per_oz(chem, "drum")
		var tote: float = cs.price_per_oz(chem, "tote")
		print("  %-8s pail $%.3f/oz · drum $%.3f/oz · tote $%.3f/oz" % [chem, pail, drum, tote])
		_check(tote < drum and drum < pail, "%s: bulk is cheaper per oz (tote < drum < pail)" % chem)
	_check(cs.price_per_oz("line", "pail") < cs.price_per_oz("line", "jug"), "line cleaner: pail cheaper per oz than a jug")
	var per_cip: float = CS.target_caustic_oz(aim5, 2.0)
	print("  5 BBL CIP at 2%%: %.0f oz caustic → $%.2f from a pail, $%.2f from a tote; a pail does %d CIPs" % [per_cip,
		per_cip * cs.price_per_oz("caustic", "pail"), per_cip * cs.price_per_oz("caustic", "tote"), int(640.0 / per_cip)])
	cs.cart_clear()
	cs.cart_add("caustic", "tote", 1)
	cs.cart_add("sani", "pail", 2)
	var coz: Dictionary = cs.cart_oz()
	_check(_near(float(coz["caustic"]), 275.0 * 128.0) and _near(float(coz["sani"]), 1280.0), "cart: 1 tote caustic + 2 pails sani = 35,200 + 1,280 oz")
	var quotes: Array = cs.get_chem_order_quotes()
	var slow: float = float(quotes[quotes.size() - 1]["cost"])
	_check(slow >= 3300.0 + 330.0, "2-day quote covers the goods + freight ($%.0f)" % slow)
	var em = root.get_node("EconomyManager")
	em.add_money(20000.0)
	var before: float = cs.caustic_oz
	_check(cs.place_chem_order("asap") == "", "ASAP order placed")
	_check(_near(cs.caustic_oz - before, 275.0 * 128.0 * (1.0 if cs.caustic_oz - before < 275.0 * 128.0 * 1.1 else 1.2), 1.0), "tote landed in stock (+%.0f oz)" % (cs.caustic_oz - before))
	_check(cs.cart_is_empty(), "cart cleared after ordering")
	_check(cs.place_chem_order("asap") != "", "can't order an empty cart")

	print("\n%s — %d failure(s)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)

func _vessel_for(water: float, target_oz: float) -> Dictionary:
	# mirrors cip_popup: vessel holds a 3% dose of the charge (never less than the aim)
	return EP.pick_vessel(maxf(target_oz, CS.target_caustic_oz(water, 3.0)))

func _make_pour(target_oz: float, water: float, std_pct: float) -> Node:
	var std_oz: float = CS.target_caustic_oz(water, std_pct)
	var v: Dictionary = _vessel_for(water, target_oz)
	var mg = EP.new()
	mg.start({
		"target_oz": target_oz, "available_oz": 10000.0,
		"vessel": v["kind"], "capacity_oz": v["capacity_oz"],
		"ref_oz": std_oz, "ref_label": "std %.1f%%" % std_pct,
		"tolerance_scale": maxf(1.0, target_oz / 20.0),
	})
	mg._ready()   # build the UI without entering the tree (no input/process needed)
	return mg
