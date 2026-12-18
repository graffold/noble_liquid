# cave_world_smoke.gd — the cave under the real map, round 2 (user 12-02):
# forest springs underground, band minerals + batteries/solar, paint pigments,
# the headlamp meter, blackout loot loss, landings every 5 floors (+ the band
# gate still holds), the OG's camps, finds that come back, bat guano on the farm.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_world_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CAVEWORLD] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _ore_count(cs, item: String, rows: Array) -> int:
	var n := 0
	for row in rows:
		var r: Rect2i = cs.floor_rect(row)
		for z in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if String(cs.cell_at(x, row, z).get("ore_var", "")) == item:
					n += 1
	return n

func _run() -> void:
	var cs = root.get_node("/root/CaveState")
	var ci = root.get_node("/root/CraftingInventory")
	var ts = root.get_node("/root/TrailState")
	var hl = root.get_node("/root/HeadlampState")
	var ps = root.get_node("/root/PaintState")
	var tm = root.get_node("/root/TimeManager")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	ps.reset()

	# ── forest springs underground ─────────────────────────────────────────
	var rs: Vector3i = cs.cave_spring_cell("round")
	var ss: Vector3i = cs.cave_spring_cell("soft")
	_check(rs.y >= 0 and cs.band_of_row(rs.y) == 2 and cs.in_floor(rs), "Haze Hollow water comes up on a Band 2 floor (%s)" % cs.floor_name(rs.y))
	_check(ss.y >= 0 and cs.band_of_row(ss.y) == 4 and cs.in_floor(ss), "the sandstone well's water comes up on a Band 4 floor (%s)" % cs.floor_name(ss.y))
	var under: Vector2 = cs.cell_world_center(rs.x, rs.z) - cs.FOREST_TO_MAP
	_check(under.distance_to(Vector2(1060, 4200)) < 60.0, "…right under Haze Hollow falls in the forest")
	_check(cs.cave_spring_cell("gypsum").y < 0, "the gypsum spring is out of the cave's reach")
	_check(not cs.cave_spring_found("round") and cs.near_cave_spring(rs + Vector3i(2, 0, 0)) == "round", "hidden at first — you hear it when you dig close")
	var r1: Dictionary = {}
	for i in 8:
		r1 = cs.dig(rs.x, rs.y, rs.z, rs + Vector3i(1, 0, 0))
		if bool(r1.get("done", false)):
			break
	_check(String(r1.get("cave_spring", "")) == "round" and cs.cave_spring_found("round"), "dig into it: found Haze Hollow water underground")
	ts.piped.erase("round")
	ci.remove("pipe", ci.get_count("pipe"))
	_check(ts.cave_pipe_block_reason("round").begins_with("Need"), "piping it up through the cave needs pipe")
	ci.add("pipe", 60)
	_check(ts.lay_cave_pipe("round") == "" and bool(ts.piped.get("round", false)), "…piped up through the cave — no forest path needed")
	ts.piped.erase("round")

	# ── band minerals ──────────────────────────────────────────────────────
	var b1: Array = [cs.row_of_floor(3), cs.row_of_floor(6)]
	_check(_ore_count(cs, "zinc_ore", b1) > 5 and _ore_count(cs, "malachite", b1) > 2, "Band 1 limestone has zinc veins + malachite (%d zinc)" % _ore_count(cs, "zinc_ore", b1))
	var b2: Array = [cs.row_of_floor(14)]
	_check(_ore_count(cs, "graphite", b2) > 3 and _ore_count(cs, "bat_guano", b2) > 3 and _ore_count(cs, "saltpeter", b2) > 2, "Band 2: graphite, bat guano, saltpeter")
	_check(_ore_count(cs, "rock_salt", [cs.row_of_floor(24)]) > 10, "Band 3: rock salt")
	_check(_ore_count(cs, "lithium_ore", [cs.row_of_floor(45)]) > 5 and _ore_count(cs, "lithium_ore", b1 + b2) == 0, "lithium only deep down (Band 5)")
	var outs: Array = CraftingRecipeDatabase.metal_recipes().map(func(r): return String(r.output))
	_check(outs.has("portable_battery") and outs.has("small_solar_panel") and outs.has("silicon") and outs.has("salt_battery") and outs.has("lithium_battery"),
			"batteries + solar panels are made at the metal shop")

	# ── paint from minerals ────────────────────────────────────────────────
	_check(not ps.is_unlocked("malachite_green") and ps.cost_block("malachite_green") != "", "malachite green is locked until you find malachite")
	ci.add("malachite", 2)
	_check(ps.is_unlocked("malachite_green"), "finding malachite unlocks malachite green")
	_check(ps.paint_pipes("malachite_green") == "" and ps.pipe_paint == "malachite_green" and ci.get_count("malachite") == 1, "painting the pipes uses one malachite")
	var psv: Dictionary = ps.get_save_data()
	ps.reset()
	ps.load_save_data(psv)
	_check(ps.pipe_paint == "malachite_green" and ps.is_unlocked("malachite_green"), "paint survives save/load")

	# ── headlamp meter ─────────────────────────────────────────────────────
	for item in ["portable_battery", "salt_battery", "lithium_battery", "flat_battery", "small_solar_panel"]:
		ci.remove(item, ci.get_count(item))
	hl.refill()
	_check(is_equal_approx(hl.max_min(), hl.OLD_CELL_MIN), "without a battery the OG's old cell gives %d h" % int(hl.OLD_CELL_MIN / 60.0))
	_check(not hl.is_dark(cs.row_of_floor(15)) and hl.is_dark(cs.row_of_floor(25)), "it's dark from Band 3 down (not in Band 2)")
	ci.add("portable_battery", 1)
	hl.refill()
	_check(hl.max_min() > hl.OLD_CELL_MIN, "a portable battery runs longer (%d h)" % int(hl.max_min() / 60.0))
	var res := ""
	var warned := false
	for i in 60:
		res = hl.drain(10.0)
		warned = warned or res == "warn"
		if res == "swapped" or res == "dead":
			break
	_check(warned and res == "swapped" and ci.get_count("flat_battery") == 1, "it warns when low, then swaps in your spare (the old one goes flat)")
	for i in 80:
		res = hl.drain(10.0)
		if res == "dead":
			break
	_check(res == "dead", "with no spare left, the lamp dies")
	ci.add("small_solar_panel", 1)
	hl._on_day_changed()
	_check(hl.charge_min >= hl.max_min() - 0.01 and ci.get_count("flat_battery") == 0 and ci.get_count("portable_battery") >= 1,
			"next morning: lamp full, and the solar panel recharged the flat battery")

	# ── blackout loss ──────────────────────────────────────────────────────
	cs.start_trip()
	var cell_ore := Vector3i(-1, -1, -1)
	var rr: Rect2i = cs.floor_rect(cs.ENTRY_ROW)
	for z in range(rr.position.y, rr.end.y):
		for x in range(rr.position.x, rr.end.x):
			var c: Dictionary = cs.get_cell(x, cs.ENTRY_ROW, z)
			if cell_ore.x < 0 and String(c.get("ore_var", "")) == "copper" and int(c.get("hardness", 0)) in [cs.RockHardness.SOFT, cs.RockHardness.MEDIUM]:
				cell_ore = Vector3i(x, cs.ENTRY_ROW, z)
	var before: int = ci.get_count("copper")
	for i in 8:
		if bool(cs.dig(cell_ore.x, cell_ore.y, cell_ore.z).get("done", false)):
			break
	_check(ci.get_count("copper") == before + 2 and int(cs.trip_loot().get("copper", 0)) == 2, "the trip's finds are tracked (2 copper)")
	var lost: Dictionary = cs.blackout_loss()
	_check(int(lost.get("copper", 0)) == 1 and ci.get_count("copper") == before + 1, "black out: half of this trip's finds stay in the dark")

	# ── landings every 5 floors ────────────────────────────────────────────
	_check(cs.is_landing_row(cs.row_of_floor(6)) and cs.is_landing_row(cs.row_of_floor(11)) and not cs.is_landing_row(cs.row_of_floor(8)),
			"landings on Lower Level 5, 10, 15 … (not 7)")
	var lr: int = cs.row_of_floor(6)
	_check(cs.is_hollow(cs.LIFT_COL + 2, lr, cs.LIFT_DEPTH + 2), "a landing is a big open chamber round the shaft")
	cs.note_floor_reached(cs.row_of_floor(9))
	for item in cs.lift_cost(1):
		ci.add(String(item), int(cs.lift_cost(1)[item]))
	cs.build_lift(1)
	var dests: Array = cs.lift_destinations()
	_check(dests.has(lr) and not dests.has(cs.row_of_floor(7)) and not dests.has(cs.row_of_floor(9)), "the band lift stops only at landings: %s" % str(dests))
	# the gate still holds when you climb down into an open landing
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	var from := Vector3i(cs.LIFT_COL + 1, cs.band_last_row(1), cs.LIFT_DEPTH)
	var to := from + Vector3i(0, 1, 0)
	_check(cs.is_hollow(to.x, to.y, to.z), "Lower Level 10's landing is open below the shaft")
	_check(cs.enter_band_check(from, to).contains("intake") and cs.current_unlocked_level() == 1, "…but stepping down into it still needs Band 2's gate")

	# ── the OG's camps ─────────────────────────────────────────────────────
	var cc: Vector3i = cs.camp_center(1)
	_check(cc.y == cs.band_last_row(1) and cs.in_floor(cc) and cs.is_hollow(cc.x, cc.y, cc.z), "the OG's first camp is on %s" % cs.floor_name(cc.y))
	var camps_ok := true
	for b in range(1, 6):
		var c5: Vector3i = cs.camp_center(b)
		camps_ok = camps_ok and cs.in_floor(c5) and c5.y == cs.band_last_row(b)
	_check(camps_ok, "a camp at the bottom of every band")
	var bat_before: int = ci.get_count("portable_battery")
	var camp: Dictionary = cs.check_camp(cc)
	_check(not camp.is_empty() and ci.get_count("portable_battery") == bat_before + 2 and cs.check_camp(cc).is_empty(), "his stash is yours — once")

	# ── finds that come back ───────────────────────────────────────────────
	var g := Vector3i(-1, -1, -1)
	var row2: int = cs.row_of_floor(14)
	var r2: Rect2i = cs.floor_rect(row2)
	for z in range(r2.position.y, r2.end.y):
		for x in range(r2.position.x, r2.end.x):
			var c2: Dictionary = cs.get_cell(x, row2, z)
			if g.x < 0 and String(c2.get("ore_var", "")) == "bat_guano" and int(c2.get("hardness", 0)) in [cs.RockHardness.SOFT, cs.RockHardness.MEDIUM]:
				g = Vector3i(x, row2, z)
	for i in 10:
		if bool(cs.dig(g.x, g.y, g.z).get("done", false)):
			break
	_check(cs.collect_renewable(g).is_empty(), "a dug-out guano pile is empty for now")
	var day0: int = cs._today_day()
	cs._renew[g]["ready"] = day0   # a week went by
	var got: Array = cs.collect_renewable(g)
	_check(got.size() == 2 and String(got[0]) == "bat_guano", "a week later it's built back up")
	var sv: Dictionary = JSON.parse_string(JSON.stringify(cs.get_save_data()))
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	cs.load_save_data(sv)
	_check(cs.camp_found(1) and cs._renew.has(g), "camps found + regrowing spots survive save/load")

	# ── bat guano on the farm ──────────────────────────────────────────────
	_check(FarmPlot.fertilizer_name(FarmPlot.Fertilizer.BAT_GUANO) == "Bat Guano" and FarmPlot.BAT_GUANO_YIELD_BOOST > FarmPlot.FERT_YIELD_BOOST,
			"bat guano is the richest fertilizer (+%d%%)" % int(FarmPlot.BAT_GUANO_YIELD_BOOST * 100.0))

	print("[CAVEWORLD] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
