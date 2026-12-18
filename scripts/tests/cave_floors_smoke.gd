# cave_floors_smoke.gd — the top-down cave (user 11-30): 50 floors in 5 bands +
# 2 upper floors, a pyramid (deeper = wider), yeast caverns on EVERY floor
# (better deeper), rock that needs an Iron / Steel Pickaxe, band gates when
# digging down (intake pipes / sump pump / lamps / air kegs), mine lifts per
# band, the fresh-cave reset for old saves, and the real scene: dig down +
# climb up, and how long the biggest floor takes to paint.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_floors_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CAVEFLOORS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

## A rock cell on `row` the given picks can break, away from caverns/rooms.
func _diggable(cs, row: int, start: Vector2i) -> Vector3i:
	var r: Rect2i = cs.floor_rect(row)
	for dx in range(0, r.size.x - 2):
		for dz in range(0, r.size.y - 2):
			var c := Vector3i(r.position.x + 1 + (start.x + dx) % (r.size.x - 2), row, r.position.y + 1 + (start.y + dz) % (r.size.y - 2))
			var cell: Dictionary = cs.get_cell(c.x, c.y, c.z)
			if int(cell.get("state", 0)) == cs.CellState.ROCK and int(cell.get("hardness", 0)) != cs.RockHardness.UNBREAKABLE \
					and not cs.is_cavern_cell(c.x, c.y, c.z):
				var above: Dictionary = cs.get_cell(c.x, c.y - 1, c.z)
				if int(above.get("hardness", 0)) != cs.RockHardness.UNBREAKABLE:
					return c
	return Vector3i(-1, -1, -1)

func _dig_through(cs, c: Vector3i, from: Vector3i) -> Dictionary:
	var r: Dictionary = {}
	for i in 12:
		r = cs.dig(c.x, c.y, c.z, from)
		if not bool(r.get("ok", false)) or bool(r.get("done", false)):
			break
	return r

func _run() -> void:
	var cs = root.get_node("/root/CaveState")
	var ci = root.get_node("/root/CraftingInventory")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	for item in ["iron_pickaxe", "steel_pickaxe", "sump_pump", "mine_lamp", "air_keg"]:
		ci.remove(item, ci.get_count(item))

	# ── floors + pyramid ────────────────────────────────────────────────────
	_check(cs.ROWS == 52 and cs.ENTRY_ROW == 2 and cs.floor_name(0) == "Upper Level 2" and cs.floor_name(1) == "Upper Level 1" and cs.floor_name(2) == "Main Entrance Floor" and cs.floor_name(3) == "Lower Level 1" and cs.floor_name(51) == "Lower Level 49",
			"52 floors: Upper Level 2, Upper Level 1, Main Entrance Floor, Lower Level 1 … 49")
	_check(cs.band_range_text(1) == "Main Entrance Floor to Lower Level 9" and cs.band_range_text(3) == "Lower Levels 20-29", "band ranges read in those names (%s; %s)" % [cs.band_range_text(1), cs.band_range_text(3)])
	_check(cs.band_of_row(0) == 1 and cs.band_of_row(11) == 1 and cs.band_of_row(12) == 2 and cs.band_of_row(51) == 5,
			"bands of 10 (uppers count as band 1; Floor 11 starts band 2; Floor 50 is band 5)")
	# ── laid under the real map (user 12-02) ───────────────────────────────
	var r1: Rect2i = cs.floor_rect(2)
	_check(r1.position == Vector2i(cs.F1X, cs.F1Z) and r1.size == Vector2i(50, 48), "the Main Entrance Floor sits at F1X/F1Z, 50×48 (%s)" % str(r1))
	var mouth: Vector2i = cs.world_to_colz(Vector2(4190, 725))
	var near_mouth := false
	for c in cs.entrance_pocket_cells():
		near_mouth = near_mouth or (absi(c.x - mouth.x) <= 2 and absi(c.z - mouth.y) <= 3)
	_check(near_mouth, "the entrance pocket lies under the outside map's cave mouth (4190,725 → %s)" % str(mouth))
	var sizes := []
	for row in [0, 1, 2, 11, 16, 25, 36, 46]:
		sizes.append(cs.floor_size(row))
	_check(sizes[5].x >= 100 and sizes[7].x > sizes[2].x, "floors differ in size: Band 3 is huge (%s)" % str(sizes))
	var farm: Rect2i = cs._cells_under(cs.FARM_AREA)
	var b3_ok := true
	var others_off := true
	for row in cs.ROWS:
		for x in range(farm.position.x, farm.end.x, 3):
			for z in range(farm.position.y, farm.end.y, 3):
				var p := Vector3i(x, row, z)
				if cs.band_of_row(row) == 3 and row > cs.ENTRY_ROW:
					b3_ok = b3_ok and cs.in_floor(p)
				elif cs.in_floor(p):
					others_off = false
	_check(b3_ok, "every Band 3 floor reaches under the WHOLE farm (wherever the brewery can expand)")
	_check(others_off, "no other floor runs under the farm — Band 3 is the only one")
	var overlap_ok := true
	var min_overlap := 99999
	for row in range(0, cs.ROWS - 1):
		var ra0: Rect2i = cs.floor_rect(row)
		var n_ov := 0
		for z in ra0.size.y:
			for x in ra0.size.x:
				var p0 := Vector3i(ra0.position.x + x, row, ra0.position.y + z)
				if cs.in_floor(p0) and cs.in_floor(p0 + Vector3i(0, 1, 0)):
					n_ov += 1
		min_overlap = mini(min_overlap, n_ov)
	overlap_ok = min_overlap >= 30
	_check(overlap_ok, "each floor overlaps the next enough for shafts (at least %d shared squares)" % min_overlap)
	var lift_all := true
	for row in cs.ROWS:
		lift_all = lift_all and cs.in_floor(cs.lift_cell(row))
	_check(lift_all, "the lift shaft runs through every floor, top to bottom")
	_check(cs.surface_above(cs.world_to_colz(Vector2(1200, -100)).x, cs.world_to_colz(Vector2(1200, -100)).y) == "the brewery"
			and cs.surface_above(cs.LIFT_COL, cs.LIFT_DEPTH) == "the cave hill", "the cave knows what's above you (brewery / cave hill)")
	var r_out := Vector3i(r1.position.x - 1, 2, r1.position.y + 4)
	_check(int(cs.get_cell(r_out.x, r_out.y, r_out.z).get("hardness", 0)) == cs.RockHardness.UNBREAKABLE,
			"outside a floor's rectangle = the mountain's solid edge")
	for c in cs.entrance_pocket_cells():
		if not cs.is_hollow(c.x, c.y, c.z):
			_check(false, "entrance pocket cell %s open" % str(c))
	_check(cs.is_hollow(cs.LIFT_COL, cs.ENTRY_ROW, cs.LIFT_DEPTH), "the lift shaft on the Main Entrance Floor is open")

	# ── the OG's haulage way + lift (user 12-02) ───────────────────────────
	var ci_cell: Vector3i = Vector3i(cs.F1X + 1, cs.ENTRY_ROW, cs.HAULAGE_CAVE_INS[0])
	_check(cs.is_blocked(ci_cell.x, ci_cell.y, ci_cell.z) and cs.is_blocked(ci_cell.x + 1, ci_cell.y, ci_cell.z), "two cave-ins of rubble block the haulage way")
	var way_open := func(allow_rubble: bool) -> bool:
		var seen0 := {}
		var q0: Array = cs.entrance_pocket_cells()
		for s in q0:
			seen0[s] = true
		var k := 0
		while k < q0.size():
			var cur0: Vector3i = q0[k]
			k += 1
			if cur0 == cs.lift_cell(cs.ENTRY_ROW):
				return true
			for o in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				var n0: Vector3i = cur0 + o
				if seen0.has(n0):
					continue
				if cs.is_hollow(n0.x, n0.y, n0.z) or (allow_rubble and cs.is_blocked(n0.x, n0.y, n0.z)):
					seen0[n0] = true
					q0.append(n0)
		return false
	_check(not way_open.call(false) and way_open.call(true), "the haulage way runs from the mouth to the OG's lift — open once the cave-ins are cleared")
	_check(cs.is_hollow(cs.HAULAGE_DOWN.x, cs.ENTRY_ROW, cs.HAULAGE_DOWN.z) and cs.is_hollow(cs.HAULAGE_DOWN.x, cs.ENTRY_ROW + 1, cs.HAULAGE_DOWN.z),
			"a branch ends at a natural drop to Lower Level 1")
	_check(cs.is_hollow(cs.LIFT_COL, 1, cs.LIFT_DEPTH) and cs.is_hollow(cs.LIFT_COL, 0, cs.LIFT_DEPTH), "the OG's shaft is open up to the top floors (climbable while the lift is broken)")
	_check(not cs.og_lift_running() and not cs.lift_destinations().has(0) and not cs.barrels_reach_row(0), "the OG's lift starts broken: no rides up, no barrels up")
	cs.fix_og_lift()
	_check(cs.lift_destinations().has(0) and cs.lift_destinations().has(1), "fixed (Theo), it rides to Upper Level 1 + 2")
	for item in ["beam", "iron_hoop", "steel_sheet", "steel_frame", "iron_bar", "spring"]:
		ci.remove(item, ci.get_count(item))
	_check(cs.upgrade_og_lift(3) != "" and cs.upgrade_og_lift(2).begins_with("Need"), "upgrades go in order and need their parts")
	for item in cs.OG_LIFT_UPGRADES[2]["cost"]:
		ci.add(String(item), int(cs.OG_LIFT_UPGRADES[2]["cost"][item]))
	_check(cs.upgrade_og_lift(2) == "" and cs.barrels_reach_row(0), "the barrel cage: barrels can go up top")
	var up_route_ok := true
	for c in cs.spring_pipe_route():
		if c.y < cs.ENTRY_ROW:
			up_route_ok = up_route_ok and not farm.has_point(Vector2i(c.x, c.z)) and cs.in_floor(c)
	_check(up_route_ok and cs.spring_pipe_route().back() == cs.BACK_EXIT_CELL and cs.BACK_EXIT_CELL.y == 0,
			"the old pipe climbs to Upper Level 2 and runs (off the farm) to the back exit at the still")
	var exit_map: Vector2 = cs.cell_world_center(cs.BACK_EXIT_CELL.x, cs.BACK_EXIT_CELL.z) - cs.FOREST_TO_MAP
	_check(exit_map.distance_to(Moonshine.CAVE_EXIT_POS) < 80.0, "the back exit sits under the forest's cave exit by the still (%s vs %s)" % [str(exit_map), str(Moonshine.CAVE_EXIT_POS)])
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})

	# ── irregular outlines (user 11-30: "not symmetrical") ─────────────────
	var fills: Array = []
	var asym_ok := true
	for row in [cs.ENTRY_ROW, cs.row_of_floor(12), cs.row_of_floor(40)]:
		var rr0: Rect2i = cs.floor_rect(row)
		var inside := 0
		var mirror_diff := 0
		for z in rr0.size.y:
			for x in rr0.size.x:
				var a1: bool = cs.in_floor(Vector3i(rr0.position.x + x, row, rr0.position.y + z))
				var a2: bool = cs.in_floor(Vector3i(rr0.end.x - 1 - x, row, rr0.position.y + z))
				inside += 1 if a1 else 0
				mirror_diff += 1 if a1 != a2 else 0
		fills.append(float(inside) / float(rr0.size.x * rr0.size.y))
		if float(mirror_diff) < 0.04 * float(rr0.size.x * rr0.size.y):
			asym_ok = false
	_check(fills.all(func(v): return v > 0.3 and v < 0.97), "floors are blobs (some cut by the farm edge), not full rectangles (fill %s)" % str(fills.map(func(v): return snappedf(v, 0.01))))
	_check(asym_ok, "left and right edges differ — not mirror-symmetric (>= 4% of squares on each tested floor)")
	var diff_rows := 0
	var ra: Rect2i = cs.floor_rect(cs.row_of_floor(15))
	for z in ra.size.y:
		for x in ra.size.x:
			var p1 := Vector3i(ra.position.x + x, cs.row_of_floor(15), ra.position.y + z)
			if cs.in_floor(p1) != cs.in_floor(p1 + Vector3i(0, 10, 0)):
				diff_rows += 1
	_check(diff_rows > 40, "floors in different bands have different shapes (%d squares differ)" % diff_rows)
	var spots: Array = [cs.SPRING_CELL, cs.BACK_EXIT_CELL, cs.PANTRY_DOOR_CELL, cs.INTAKE_ANCHOR, cs.pool_room_center(), cs.cellar_room_center()]
	spots.append_array(cs.entrance_pocket_cells())
	spots.append_array(cs.spring_pipe_route())
	var all_in := true
	for s in spots:
		all_in = all_in and cs.in_floor(s)
	for row in range(cs.ENTRY_ROW, cs.ROWS):
		all_in = all_in and cs.in_floor(cs.lift_cell(row))
	_check(all_in, "every story spot + every floor's lift landing is inside the outline")
	var seen := {}
	var q: Array = cs.entrance_pocket_cells()
	for s in q:
		seen[s] = true
	var qi := 0
	while qi < q.size():
		var cur: Vector3i = q[qi]
		qi += 1
		for o in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var n: Vector3i = cur + o
			if not seen.has(n) and cs.in_floor(n):
				seen[n] = true
				q.append(n)
	_check(seen.has(cs.SPRING_CELL) and seen.has(cs.lift_cell(cs.ENTRY_ROW)) and seen.has(cs.pool_room_center()) and seen.has(cs.cellar_room_center()) and seen.has(cs.INTAKE_ANCHOR),
			"from the mouth you can reach the spring, the lift, pool, cellar + intake anchor inside the outline")

	# ── the bridge metal: Band 3 only ──────────────────────────────────────
	var mn := {}
	for row in [cs.ENTRY_ROW, cs.row_of_floor(15), cs.row_of_floor(25), cs.row_of_floor(28), cs.row_of_floor(35), cs.row_of_floor(45)]:
		var rr2: Rect2i = cs.floor_rect(row)
		var n := 0
		for z in rr2.size.y:
			for x in rr2.size.x:
				if String(cs.cell_at(rr2.position.x + x, row, rr2.position.y + z).get("ore_var", "")) == "manganese_ore":
					n += 1
		mn[cs.band_of_row(row)] = int(mn.get(cs.band_of_row(row), 0)) + n
	_check(int(mn.get(3, 0)) > 20 and int(mn.get(1, 0)) == 0 and int(mn.get(2, 0)) == 0 and int(mn.get(4, 0)) == 0 and int(mn.get(5, 0)) == 0,
			"Manganese Ore (the bridge metal) only in Band 3: %s" % str(mn))

	# ── caverns everywhere ──────────────────────────────────────────────────
	var defs: Array = cs._cavern_defs()
	var per_row := {}
	var tier_sum := {1: 0.0, 5: 0.0}
	var tier_n := {1: 0, 5: 0}
	var shapes_ok := true
	for c in defs:
		var row: int = int(c["row"])
		per_row[row] = int(per_row.get(row, 0)) + 1
		var band: int = cs.band_of_row(row)
		if tier_sum.has(band):
			tier_sum[band] += float(c["tier"])
			tier_n[band] += 1
		for cell in c["cells"]:
			if cell.y != row or not cs.in_floor(cell):
				shapes_ok = false
		if c["entrance"].y != row:
			shapes_ok = false
	var every := true
	for row in cs.ROWS:
		if int(per_row.get(row, 0)) < 1:
			every = false
			print("[CAVEFLOORS]   no cavern on row %d (%s)" % [row, str(cs.floor_size(row))])
	_check(every, "every floor has at least one yeast cavern (%d caverns in all)" % defs.size())
	_check(int(per_row.get(51, 0)) > int(per_row.get(2, 0)) or int(per_row.get(51, 0)) >= 2, "the big bottom floors hold more of them (%d on Floor 50)" % int(per_row.get(51, 0)))
	_check(shapes_ok, "each cavern is a pocket on ONE floor with its entrance on that floor")
	var min_cells := 999
	var sealed := true
	for c in defs:
		min_cells = mini(min_cells, (c["cells"] as Array).size())
		var open_ways := 0
		for b in c["boundary"]:
			if int(cs.get_cell(b.x, b.y, b.z).get("hardness", 0)) != cs.RockHardness.UNBREAKABLE:
				open_ways += 1
		if open_ways != 1:
			sealed = false
	_check(min_cells >= 13, "caverns are big pockets (smallest is %d squares)" % min_cells)
	_check(sealed, "every cavern is walled in unbreakable rock with exactly ONE way in")
	var avg1: float = tier_sum[1] / maxf(1.0, tier_n[1])
	var avg5: float = tier_sum[5] / maxf(1.0, tier_n[5])
	_check(avg5 > avg1 + 0.5, "deeper caverns are better (band 1 avg tier %.2f, band 5 avg tier %.2f)" % [avg1, avg5])
	var starter_ok := 0
	for s in 12:
		cs.load_save_data({"seed": 1000 + s * 77, "layout": cs.LAYOUT_VERSION})
		for c in cs._cavern_defs():
			var sr: Array = cs._starter_route(c, true) if int(c["row"]) == cs.ENTRY_ROW else []
			if not sr.is_empty() and sr.size() <= cs.STARTER_MAX_ROUTE:
				starter_ok += 1
				break
	_check(starter_ok == 12, "every seed has a yeast cavern a short dig from the mouth (≤ %d squares) with the starting pick (%d/12)" % [cs.STARTER_MAX_ROUTE, starter_ok] if false else "every seed has a yeast cavern near the mouth, reachable with the starting pick (%d/12)" % starter_ok)
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})

	# ── tools ───────────────────────────────────────────────────────────────
	var hard := Vector3i(-1, -1, -1)
	var tough := Vector3i(-1, -1, -1)
	var rr: Rect2i = cs.floor_rect(40)
	for x in range(rr.position.x + 1, rr.end.x - 1):
		for z in range(rr.position.y + 1, rr.end.y - 1):
			var h: int = int(cs.get_cell(x, 40, z).get("hardness", -1))
			if h == cs.RockHardness.HARD and hard.x < 0:
				hard = Vector3i(x, 40, z)
			if h == cs.RockHardness.TOUGH and tough.x < 0:
				tough = Vector3i(x, 40, z)
	_check(hard.x >= 0 and tough.x >= 0, "deep floors have both hard and tough rock")
	var rh: Dictionary = cs.dig(hard.x, hard.y, hard.z)
	_check(String(rh.get("reason", "")) == "needs_tool" and String(rh.get("tool", "")).contains("Iron"), "hard rock needs an Iron Pickaxe")
	var rt: Dictionary = cs.dig(tough.x, tough.y, tough.z)
	_check(String(rt.get("reason", "")) == "needs_tool" and String(rt.get("tool", "")).contains("Steel"), "tough rock needs a Steel Pickaxe")
	ci.add("iron_pickaxe", 1)
	_check(bool(cs.dig(hard.x, hard.y, hard.z).get("ok", false)), "with an iron pick, hard rock breaks")
	_check(String(cs.dig(tough.x, tough.y, tough.z).get("reason", "")) == "needs_tool", "…but tough rock still doesn't")
	ci.add("steel_pickaxe", 1)
	_check(bool(cs.dig(tough.x, tough.y, tough.z).get("ok", false)), "a steel pick breaks tough rock")
	var outs: Array = CraftingRecipeDatabase.metal_recipes().map(func(r): return String(r.output))
	_check(outs.has("iron_pickaxe") and outs.has("steel_pickaxe") and outs.has("sump_pump") and outs.has("mine_lamp"), "pickaxes, sump pump + mine lamp are craftable at the metal shop")

	# ── band gates (digging DOWN into a new band) ───────────────────────────
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	_check(cs.current_unlocked_level() == 1, "a fresh cave: only band 1 is open")
	# band 2 — intake air pipes must reach the spot you dig down from
	var a: Vector3i = cs.INTAKE_ANCHOR
	# shafts go down the lift corridor (kept inside every floor's outline)
	var sx: int = cs.LIFT_COL + 5
	var sz: int = cs.LIFT_DEPTH
	var shaft_from := Vector3i(sx, cs.band_last_row(1), sz)
	var shaft_to := shaft_from + Vector3i(0, 1, 0)
	# intake pipe route: anchor → east along its depth → north to the corridor → down the shaft
	var route: Array = [a]
	var cur := a
	while cur.x < sx:
		cur += Vector3i(1, 0, 0); route.append(cur)
	while cur.z < sz:
		cur += Vector3i(0, 0, 1); route.append(cur)
	while cur.y < shaft_from.y:
		cur += Vector3i(0, 1, 0); route.append(cur)
	for c in route:
		cs.force_hollow(c)
	var r2: Dictionary = _dig_through(cs, shaft_to, shaft_from)
	_check(String(r2.get("reason", "")) == "needs_band" and int(r2.get("band", 0)) == 2 and String(r2.get("need", "")).contains("intake"),
			"Lower Level 9 → 10 (Iron Seams): needs your intake air pipes there")
	for i in range(1, route.size()):
		var c: Vector3i = route[i]
		var ports: Array = [route[i - 1] - c]
		ports.append(route[i + 1] - c if i + 1 < route.size() else c - route[i - 1])
		cs.place_pipe_part(c.x, c.y, c.z, cs.PipePartType.STRAIGHT if ports[0] == -ports[1] else cs.PipePartType.ELBOW, ports)
	r2 = _dig_through(cs, shaft_to, shaft_from)
	_check(bool(r2.get("done", false)) and int(r2.get("level_unlocked", 0)) == 2 and cs.current_unlocked_level() == 2,
			"with the intake pipes run down the shaft, you break into band 2")
	var side := shaft_to + Vector3i(1, 0, 0)
	_check(String(cs.dig(side.x, side.y, side.z, shaft_to).get("reason", "")) != "needs_band", "inside the band, digging is free")
	# band 3 — a sump pump (used up)
	var from3 := _corridor(cs, cs.band_last_row(2), sx + 1)
	cs.force_hollow(from3)
	var to3 := from3 + Vector3i(0, 1, 0)
	var r3: Dictionary = _dig_through(cs, to3, from3)
	_check(String(r3.get("reason", "")) == "needs_band" and String(r3.get("need", "")).contains("Sump Pump"), "Lower Level 19 → 20 (Flooded Galleries): needs a Sump Pump")
	ci.add("sump_pump", 1)
	r3 = _dig_through(cs, to3, from3)
	_check(int(r3.get("level_unlocked", 0)) == 3 and ci.get_count("sump_pump") == 0, "the pump goes in the shaft for good: band 3 open")
	# band 4 — mine lamps, band 5 — air kegs
	var from4 := _corridor(cs, cs.band_last_row(3), sx + 2)
	cs.force_hollow(from4)
	_check(String(_dig_through(cs, from4 + Vector3i(0, 1, 0), from4).get("need", "")).contains("Mine Lamp"), "Lower Level 29 → 30 (Hot Vents): needs Mine Lamps")
	ci.add("mine_lamp", cs.LAMPS_FOR_HOT_VENTS)
	_check(int(_dig_through(cs, from4 + Vector3i(0, 1, 0), from4).get("level_unlocked", 0)) == 4 and ci.get_count("mine_lamp") == 0, "lamps hung: band 4 open")
	var from5 := _corridor(cs, cs.band_last_row(4), sx + 3)
	cs.force_hollow(from5)
	ci.add("air_keg", cs.AIR_KEGS_FOR_DEEP_DARK)
	_check(int(_dig_through(cs, from5 + Vector3i(0, 1, 0), from5).get("level_unlocked", 0)) == 5, "air kegs set: band 5 (Deep Dark) open")
	_check(cs.dig(0, 0, 0).get("reason", "") == "too hard", "the corner of the grid is solid mountain")

	# ── mine lifts ──────────────────────────────────────────────────────────
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	_check(cs.lift_block_reason(1).contains("Reach"), "a band's lift needs you to reach it on foot first")
	cs.note_floor_reached(cs.row_of_floor(6))
	for item in cs.lift_cost(1):
		ci.remove(String(item), ci.get_count(String(item)))
	_check(cs.lift_block_reason(1).contains("Need"), "…and its materials")
	for item in cs.lift_cost(1):
		ci.add(String(item), int(cs.lift_cost(1)[item]))
	_check(cs.build_lift(1) == "" and cs.lift_built(1), "built band 1's lift")
	var dests: Array = cs.lift_destinations()
	_check(dests.has(cs.ENTRY_ROW) and dests.has(cs.row_of_floor(6)) and not dests.has(cs.row_of_floor(7)),
			"the lift stops at Floor 1 and the landings reached (Lower Level 5, not 6): %s" % str(dests))
	var lc: Vector3i = cs.lift_cell(cs.row_of_floor(6))   # Lower Level 5 — a landing (12-02: lifts stop at landings)
	_check(cs.is_hollow(lc.x, lc.y, lc.z), "each stop has an open landing")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(cs.get_save_data()))
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	cs.load_save_data(saved)
	_check(cs.lift_built(1) and cs.deepest_row() == cs.row_of_floor(6), "lifts + deepest floor survive save/load")

	# ── old saves get a fresh cave ──────────────────────────────────────────
	cs.load_save_data({"seed": 777, "modified": {"5,5,5": {"state": 1}}, "pipes": {}, "spring_found": true, "level_unlocked": 3})
	_check(cs.get_save_data()["modified"].size() > 0 and not cs.get_save_data()["modified"].has("5,5,5"), "old dug cells are gone")
	_check(cs.spring_found() and cs.is_hollow(cs.SPRING_CELL.x, cs.SPRING_CELL.y, cs.SPRING_CELL.z) and cs.is_hollow(cs.BACK_EXIT_CELL.x, cs.BACK_EXIT_CELL.y, cs.BACK_EXIT_CELL.z),
			"…but a found spring stays found, its crawlway open on Floor 1")
	_check(cs.current_unlocked_level() == 1 and int(cs.get_save_data()["layout"]) == cs.LAYOUT_VERSION, "bands start over; the save is now the new layout")

	# ── the real scene: dig down, climb up, paint the biggest floor ─────────
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	ci.add("steel_pickaxe", 1)
	change_scene_to_file("res://scenes/cave.tscn")
	await _frames(20)
	var cave = get_first_node_in_group("pad_right_stick_camera")
	_check(cave != null and cave.current_floor() == cs.ENTRY_ROW, "you arrive on Floor 1")
	if cave:
		var start: Vector3i = cave.current_true_cell()
		_check(cs.is_entrance_pocket(start.x, start.y, start.z), "standing in the entrance pocket (%s)" % str(start))
		var mid := Vector3i(cs.F1X + 20, cs.ENTRY_ROW, cs.F1Z + 16)   # out in the middle of the floor
		var here: Vector3i = mid
		for dx in 10:
			var t: Vector3i = mid + Vector3i(dx, 0, 0)
			var b: Dictionary = cs.get_cell(t.x, t.y + 1, t.z)
			if cs.in_floor(t + Vector3i(0, 1, 0)) and int(b.get("hardness", 0)) != cs.RockHardness.UNBREAKABLE and not cs.is_cavern_cell(t.x, t.y, t.z):
				here = t
				break
		cs.force_hollow(here)
		var pl = current_scene.find_child("Player", true, false)
		pl.global_position = cave.uv_to_world_center(cave._uv_of(here))
		await _frames(3)
		var below := here + Vector3i(0, 1, 0)
		var hits := 0
		while cave.current_floor() == cs.ENTRY_ROW and hits < 12:
			cave._try_vertical(1)
			hits += 1
			await create_timer(0.7).timeout
		_check(cave.current_floor() == cs.ENTRY_ROW + 1 and cs.is_hollow(below.x, below.y, below.z),
				"Q digs a shaft down and climbs through (%d presses) — now on %s" % [hits, cs.floor_name(cave.current_floor())])
		_check(cave.current_true_cell() == below, "same square, one floor down")
		_check(cave._shaft_visuals.has(cave._uv_of(below)), "a ladder shows where the shaft comes down")
		cave._try_vertical(-1)
		await create_timer(0.7).timeout
		_check(cave.current_floor() == cs.ENTRY_ROW, "Z climbs back up the open shaft")
		var big_row: int = cs.ENTRY_ROW
		for row in cs.ROWS:
			if cs.floor_size(row).x * cs.floor_size(row).y > cs.floor_size(big_row).x * cs.floor_size(big_row).y:
				big_row = row
		var t0 := Time.get_ticks_msec()
		cave._set_floor(big_row)
		var ms_paint := Time.get_ticks_msec() - t0
		_check(ms_paint < 2500, "painting the biggest floor (%s, %s) takes %d ms" % [cs.floor_name(big_row), str(cs.floor_size(big_row)), ms_paint])
		_check(cave._ore_dots.size() > 500, "ore spots on the big floor are drawn in one pass (%d)" % cave._ore_dots.size())
		cave._set_floor(cs.ENTRY_ROW)

	print("[CAVEFLOORS] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)

## A square near the lift shaft on `row` (inside this floor and the one below)
## whose square BELOW is real, breakable rock (natural bedrock rolls ~5-8% of
## the time). `x0` just varies the pick between calls.
func _corridor(cs, row: int, x0: int) -> Vector3i:
	for rad in range(3, 14):
		for dx in range(-rad, rad + 1):
			for dz in [-rad, rad]:
				var p := Vector3i(cs.LIFT_COL + dx + (x0 - cs.LIFT_COL) % 2, row, cs.LIFT_DEPTH + dz)
				if not cs.in_floor(p) or not cs.in_floor(p + Vector3i(0, 1, 0)) or cs.is_cavern_cell(p.x, p.y + 1, p.z):
					continue
				var b: Dictionary = cs.get_cell(p.x, row + 1, p.z)
				if int(b.get("state", 0)) == cs.CellState.ROCK and int(b.get("hardness", 0)) != cs.RockHardness.UNBREAKABLE:
					return p
	return Vector3i(x0, row, cs.LIFT_DEPTH)
