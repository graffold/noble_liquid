# forest_ground_smoke.gd — the forest floor + creeks (ForestGround, user 12-02).
# Checks: every ground kind turns up, in the zones it belongs to; brambles
# never sit on a trail, a spot, a spring, the door or a bank; Mill Creek is too
# deep to wade, the shallows / old ford / stepping stones open or shut with the
# water level, trail bridges never shut, ice opens everything; ground changes
# speed, wear (rock + water leave no track), regrowth and how well a spot hides;
# building stepping stones / a footbridge from a bank; a tree felled by the
# creek drops across it as a log that rots; clearing brambles + their regrowth;
# save/load; the forest scene builds the ground node with water + bramble
# collision, keeps trees out of the water; and a walk from the brewery door
# still reaches every trailhead, spot, spring and the crossroads at normal
# water, while a flood cuts the north off until a bridge goes in.
# Run:  Godot --headless --path . -s res://scripts/tests/forest_ground_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[GROUND] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

const STEP := 40.0

## Flood-fill walk from the door (water, brambles, the range rock + the still's ridge block).
func _reachable_from(start: Vector2) -> Dictionary:
	var mtn = load("res://scripts/forest/forest_mountains.gd")
	var sv = load("res://scripts/forest/still_valley.gd")
	var seen := {}
	var q: Array = [Vector2i(floori(start.x / STEP), floori(start.y / STEP))]
	seen[q[0]] = true
	var i := 0
	while i < q.size():
		var c: Vector2i = q[i]
		i += 1
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + o
			if seen.has(n):
				continue
			var p := Vector2((n.x + 0.5) * STEP, (n.y + 0.5) * STEP)
			if p.x < 80.0 or p.y < 80.0 or p.x > 9700.0 or p.y > 5920.0:
				continue
			if not ForestGround.passable(p) or ForestGround.ground_at(p) == ForestGround.G.THICKET:
				continue
			if p.x > 700.0 and p.x < 1500.0 and p.y > 4300.0 and mtn.in_rock(p):
				continue
			if p.distance_to(Moonshine.STILL_POS) < 900.0 and (sv.in_mountain(p) or p.distance_to(Moonshine.STILL_POS) < Moonshine.VALLEY_RADIUS):
				continue
			seen[n] = true
			q.append(n)
	return seen

func _reaches(seen: Dictionary, p: Vector2) -> bool:
	var c := Vector2i(floori(p.x / STEP), floori(p.y / STEP))
	for dx in [-2, -1, 0, 1, 2]:
		for dy in [-2, -1, 0, 1, 2]:
			if seen.has(c + Vector2i(dx, dy)):
				return true
	return false

func _run() -> void:
	for i in 3:
		await process_frame
	var fs = root.get_node("/root/ForestState")
	var ts = root.get_node("/root/TrailState")
	var wm = root.get_node("/root/WeatherManager")
	var tm = root.get_node("/root/TimeManager")
	var inv = root.get_node("/root/CraftingInventory")
	ts.reset()
	fs.crossings = []
	fs.cleared = {}
	wm.condition = 1
	ts.grey_streak = 0
	tm.current_season = 1
	ForestGround.ensure_built()
	ForestGround.refresh_crossings()

	# ── the ground mix ──────────────────────────────────────────────────────
	var counts := [0, 0, 0, 0, 0, 0]
	var by_zone := {}
	for cy in ForestGround.ROWS:
		for cx in ForestGround.COLS:
			var c := Vector2i(cx, cy)
			var p := ForestGround.cell_center(c)
			var z := ForestGround.zone_name(p)
			if z == "":
				continue
			var g := ForestGround.raw_ground_at_cell(c)
			counts[g] += 1
			if not by_zone.has(z):
				by_zone[z] = [0, 0, 0, 0, 0, 0]
			by_zone[z][g] += 1
	print("[GROUND] mix (litter, meadow, tall, brambles, rock, mud): ", counts)
	for z in by_zone:
		print("[GROUND]   %-18s %s" % [z, str(by_zone[z])])
	var all_kinds := true
	for k in counts:
		all_kinds = all_kinds and int(k) > 0
	_check(all_kinds, "every ground kind turns up")
	_check(int(by_zone["Lakeshore marsh"][ForestGround.G.MUD]) > int(by_zone["Home woods"][ForestGround.G.MUD]), "mud is a marsh thing")
	_check(int(by_zone["Bluff and crag"][ForestGround.G.ROCK]) * 3 > int(by_zone["Old growth"][ForestGround.G.ROCK]) * 3 + 20, "the crag is rocky, the old growth isn't")
	_check(int(by_zone["Meadow and creek"][ForestGround.G.MEADOW]) + int(by_zone["Meadow and creek"][ForestGround.G.TALL]) > int(by_zone["Meadow and creek"][ForestGround.G.LITTER]), "the meadow is mostly grass")
	var share: float = float(counts[ForestGround.G.THICKET]) / float(ForestGround.COLS * ForestGround.ROWS)
	_check(share > 0.01 and share < 0.08, "brambles are patches, not walls (%.1f%% of the floor)" % (share * 100.0))
	var bad_bramble := 0
	var keep_pts: Array = [Vector2(160, 5600), Trails.CROSSROADS]
	for s in Trails.SPOTS:
		keep_pts.append(Trails.SPOTS[s].pos)
	for w in Trails.SPRINGS:
		keep_pts.append(Trails.SPRINGS[w].pos)
	for cy in ForestGround.ROWS:
		for cx in ForestGround.COLS:
			var c := Vector2i(cx, cy)
			if ForestGround.raw_ground_at_cell(c) != ForestGround.G.THICKET:
				continue
			var p := ForestGround.cell_center(c)
			for r in ForestGround._routes():
				if ForestGround._dist_to_path(p, r) < 100.0:
					bad_bramble += 1
			for kp in keep_pts:
				if p.distance_to(kp) < 140.0:
					bad_bramble += 1
			if ForestGround.water_near(p, 60.0):
				bad_bramble += 1
	_check(bad_bramble == 0, "no brambles on a trail, spot, spring, the door or a bank (%d)" % bad_bramble)
	_check(ForestGround.ground_at(Trails.SPOTS["farm_creek"].pos) == ForestGround.G.MEADOW and ForestGround.ground_at(Trails.SPOTS["nat_overlook"].pos) == ForestGround.G.MEADOW, "creek bend + pine overlook sit in the open")
	_check(ForestGround.cover_adj(Trails.SPOTS["farm_boulders"].pos) < ForestGround.cover_adj(Trails.SPOTS["nat_overlook"].pos) - 0.1
			and ForestGround.cover_adj(Trails.SPOTS["nat_ferns"].pos) < 0.0, "behind the boulders / fern hollow hide a fridge better than the overlook (%.2f / %.2f vs %.2f)" % [
			ForestGround.cover_adj(Trails.SPOTS["farm_boulders"].pos), ForestGround.cover_adj(Trails.SPOTS["nat_ferns"].pos), ForestGround.cover_adj(Trails.SPOTS["nat_overlook"].pos)])

	# ── creeks + crossings ──────────────────────────────────────────────────
	var deep_p := Vector2(3900, 3560)
	_check(ForestGround.water_code(deep_p) == ForestGround.DEEP and not ForestGround.passable(deep_p), "Mill Creek is too deep to wade")
	var kinds := {}
	for c in ForestGround.crossings():
		kinds[str(c.kind)] = int(kinds.get(str(c.kind), 0)) + 1
	print("[GROUND] crossings: ", kinds)
	_check(int(kinds.get("bridge", 0)) >= 1 and int(kinds.get("ford", 0)) >= 1 and int(kinds.get("stones", 0)) >= 2, "trail bridge, the old ford, old stepping stones on the borough trails")
	var ford: Dictionary = {}
	var tbridge: Dictionary = {}
	var oasis_st: Dictionary = {}
	for c in ForestGround.crossings():
		if str(c.kind) == "ford":
			ford = c
		elif str(c.kind) == "bridge":
			tbridge = c
		elif str(c.kind) == "stones" and str(c.creek) == "Mill Creek":
			oasis_st = c
	var fp: Vector2 = ford.pos
	var brook_p: Vector2 = ForestGround.nearest_creek(Vector2(8850, 2400)).point
	var shal: Vector2 = ForestGround.shallows()[0].pos
	for lvl in [0, 1, 2]:
		ForestGround.visit_flood = lvl
		print("[GROUND]   flood %d: ford %s, shallows %s, oasis stones %s, brook %s" % [lvl, ForestGround.passable(fp), ForestGround.passable(shal),
				ForestGround.passable(oasis_st.pos), ForestGround.passable(brook_p)])
	ForestGround.visit_flood = 0
	_check(ForestGround.passable(fp) and ForestGround.passable(shal), "low water: wade the old ford and the shallows")
	ForestGround.visit_flood = 1
	_check(ForestGround.passable(fp) and not ForestGround.passable(shal) and ForestGround.passable(oasis_st.pos), "water up: shallows shut, the ford + stepping stones still go")
	ForestGround.visit_flood = 2
	_check(not ForestGround.passable(fp) and not ForestGround.passable(oasis_st.pos) and not ForestGround.passable(brook_p), "flood: ford, stones and brooks all shut")
	_check(ForestGround.passable(tbridge.pos), "a trail bridge never shuts")
	ForestGround.visit_frozen = true
	_check(ForestGround.passable(deep_p) and ForestGround.water_speed(deep_p) == ForestGround.ICE_SPEED, "frozen: walk across the ice")
	ForestGround.visit_frozen = false
	ForestGround.visit_flood = 2
	_check(ForestGround.hint_at(fp).find("Too deep") >= 0, "the hint says why the ford is shut")
	ForestGround.visit_flood = -1
	wm.condition = 0
	ts.grey_streak = 0
	_check(ForestGround.flood_level() == 1, "a rainy day: the water's up")
	ts.grey_streak = 2
	_check(ForestGround.flood_level() == 2, "days of rain: flood")
	tm.current_season = 0
	wm.condition = 4
	_check(ForestGround.flood_level() == 0 and ForestGround.is_frozen(), "winter + snow: low water, frozen over")
	tm.current_season = 1
	wm.condition = 1
	ts.grey_streak = 0
	ForestGround.visit_flood = 0

	# ── what the ground does ────────────────────────────────────────────────
	var find := func(g: int) -> Vector2:
		for cy in range(4, ForestGround.ROWS - 4):
			for cx in range(4, ForestGround.COLS - 4):
				var p := ForestGround.cell_center(Vector2i(cx, cy))
				if ForestGround.zone_name(p) != "" and ForestGround.ground_at(p) == g and not ForestGround.water_near(p, 120.0) and not ts.on_route(p, 120.0) \
						and ForestGround.ground_at(p + Vector2(40, 0)) == g and ForestGround.ground_at(p - Vector2(40, 0)) == g:
					return p
		return Vector2.INF
	var rock_p: Vector2 = find.call(ForestGround.G.ROCK)
	var tall_p: Vector2 = find.call(ForestGround.G.TALL)
	var mud_p: Vector2 = find.call(ForestGround.G.MUD)
	var meadow_p: Vector2 = find.call(ForestGround.G.MEADOW)
	_check(rock_p != Vector2.INF and tall_p != Vector2.INF and mud_p != Vector2.INF and meadow_p != Vector2.INF, "found rock, tall grass, mud + meadow to walk on")
	ForestGround.neutral = false
	_check(ts.speed_mult_at(tall_p) < 1.0 and ts.speed_mult_at(rock_p) < 1.0 and ts.speed_mult_at(mud_p) < ts.speed_mult_at(tall_p) and ts.speed_mult_at(meadow_p) >= 1.0,
			"tall grass + rock slow you, mud more, meadow's easy (%.2f %.2f %.2f %.2f)" % [ts.speed_mult_at(tall_p), ts.speed_mult_at(rock_p), ts.speed_mult_at(mud_p), ts.speed_mult_at(meadow_p)])
	wm.condition = 0
	_check(ts.speed_mult_at(mud_p) == ForestGround.MUD_WET_SPEED, "mud's worse after rain")
	wm.condition = 1
	for i in 6:
		ts.walk(rock_p, Vector2.UP)
		ts.walk(tall_p, Vector2.UP)
		ts.walk(meadow_p, Vector2.UP)
	_check(ts.stage_at(rock_p) == 0, "rock: no track at all")
	var w_tall: float = float(ts.wear.get(Trails.cell_key(Trails.cell_of(tall_p)), 0.0))
	var w_mead: float = float(ts.wear.get(Trails.cell_key(Trails.cell_of(meadow_p)), 0.0))
	_check(w_tall > w_mead, "tall grass bends more than short grass (%.0f vs %.0f)" % [w_tall, w_mead])
	ts._wear_day()
	var w_tall2: float = float(ts.wear.get(Trails.cell_key(Trails.cell_of(tall_p)), 0.0))
	var w_mead2: float = float(ts.wear.get(Trails.cell_key(Trails.cell_of(meadow_p)), 0.0))
	_check(w_tall2 > 0.0 and w_mead2 == 0.0, "a lane through tall grass lasts; short grass springs back (%.0f / %.0f)" % [w_tall2, w_mead2])
	_check(ts.speed_mult_at(fp) == ForestGround.CROSS_KINDS["ford"].speed and ts.speed_mult_at(tbridge.pos) == Trails.PATH_SPEED_MULT, "wading the ford is slow, a bridge is quick")
	var wear0: int = ts.wear.size()
	ts.walk(fp, Vector2.UP)
	_check(ts.wear.size() == wear0, "the water takes your tracks")

	# ── build a way across ──────────────────────────────────────────────────
	var bank_p := Vector2(5400, 3540 - 55 - 50)   # north bank of Mill Creek, mid-forest
	var nc: Dictionary = ForestGround.nearest_creek(bank_p)
	bank_p = (nc.point as Vector2) - Vector2(-(nc.tan as Vector2).y, (nc.tan as Vector2).x) * (float(nc.hw) + 40.0)
	if ForestGround.water_code(bank_p) != 0:
		bank_p = (nc.point as Vector2) + Vector2(-(nc.tan as Vector2).y, (nc.tan as Vector2).x) * (float(nc.hw) + 40.0)
	_check(not ForestGround.bank_info(bank_p).is_empty() and ForestGround.water_code(bank_p) == 0, "standing on the bank")
	_check(ForestGround.build_block_reason(Vector2(5400, 2000), "stones").find("bank") >= 0, "can't build away from the creek")
	inv.remove("large_stone", inv.get_count("large_stone"))
	_check(ForestGround.build_block_reason(bank_p, "stones").find("Need") >= 0, "stepping stones need stone")
	inv.add("large_stone", 6)
	var mid: Vector2 = nc.point
	_check(not ForestGround.passable(mid), "no way across here yet")
	_check(ForestGround.build_crossing(bank_p, "stones") == "" and inv.get_count("large_stone") == 0 and fs.crossings.size() == 1, "laid stepping stones")
	_check(ForestGround.passable(mid), "now you can cross here")
	ForestGround.visit_flood = 2
	_check(not ForestGround.passable(mid), "…until it floods")
	ForestGround.visit_flood = 0
	_check(ForestGround.build_block_reason(bank_p, "bridge").find("already") >= 0, "one crossing to a spot")
	var bank2: Vector2 = bank_p + (nc.tan as Vector2) * 600.0
	var nc2: Dictionary = ForestGround.nearest_creek(bank2)
	bank2 = (nc2.point as Vector2) - Vector2(-(nc2.tan as Vector2).y, (nc2.tan as Vector2).x) * (float(nc2.hw) + 40.0)
	if ForestGround.water_code(bank2) != 0:
		bank2 = (nc2.point as Vector2) + Vector2(-(nc2.tan as Vector2).y, (nc2.tan as Vector2).x) * (float(nc2.hw) + 40.0)
	inv.remove("plank", inv.get_count("plank"))
	inv.remove("beam", inv.get_count("beam"))
	inv.add("plank", 8)
	inv.add("beam", 2)
	print("[GROUND]   bridge: ", ForestGround.build_block_reason(bank2, "bridge"))
	_check(ForestGround.build_crossing(bank2, "bridge") == "" and inv.get_count("plank") == 0, "built a footbridge (planks + beams)")
	ForestGround.visit_flood = 2
	_check(ForestGround.passable(nc2.point), "a footbridge stays open in a flood")
	ForestGround.visit_flood = 0

	# ── a tree felled by the creek ──────────────────────────────────────────
	var tree_p: Vector2 = (nc.point as Vector2) + (nc.tan as Vector2) * -1200.0
	var nc3: Dictionary = ForestGround.nearest_creek(tree_p)
	tree_p = (nc3.point as Vector2) + Vector2(-(nc3.tan as Vector2).y, (nc3.tan as Vector2).x) * (float(nc3.hw) + 90.0)
	var msg: String = ForestGround.on_tree_felled(tree_p, "Oak")
	_check(msg.find("log") >= 0 and ForestGround.passable(nc3.point), "an oak felled by the creek drops across it: a log crossing")
	_check(ForestGround.on_tree_felled(Vector2(5000, 1500), "Oak") == "", "a tree felled far from water is just a tree")
	var logs_before: int = fs.crossings.size()
	for b in fs.crossings:
		if str(b.kind) == "log":
			b["day"] = tm.total_day_count() - ForestGround.LOG_LIFE_DAYS
	ForestGround.day_tick(fs)
	_check(fs.crossings.size() == logs_before - 1 and not ForestGround.passable(nc3.point), "the log rots through after %d days" % ForestGround.LOG_LIFE_DAYS)

	# ── brambles ────────────────────────────────────────────────────────────
	var br_c := Vector2i(-1, -1)
	for cy in ForestGround.ROWS:
		for cx in ForestGround.COLS:
			var c := Vector2i(cx, cy)
			if br_c == Vector2i(-1, -1) and ForestGround.ground_at_cell(c) == ForestGround.G.THICKET \
					and ForestGround.ground_at_cell(c + Vector2i(-1, 0)) != ForestGround.G.THICKET:
				br_c = c
	var stand: Vector2 = ForestGround.cell_center(br_c) + Vector2(-70, 0)
	_check(ForestGround.thicket_in_reach(stand) == br_c, "brambles in reach")
	_check(ForestGround.clear_thicket(stand) == "" and ForestGround.ground_at_cell(br_c) == ForestGround.G.LITTER, "cleared a way through")
	fs.cleared[ForestGround._ckey(br_c)] = tm.total_day_count() - ForestGround.THICKET_REGROW_DAYS
	ForestGround.day_tick(fs)
	_check(ForestGround.ground_at_cell(br_c) == ForestGround.G.THICKET, "left unwalked, the brambles grow back")

	# ── save / load ─────────────────────────────────────────────────────────
	ForestGround.clear_thicket(stand)
	var saved: Dictionary = fs.get_save_data()
	fs.crossings = []
	fs.cleared = {}
	fs.load_save_data(saved)
	_check(fs.crossings.size() == 2 and fs.cleared.size() >= 1 and ForestGround.passable(mid), "built crossings + cleared brambles survive save/load")

	# ── can you still get everywhere? ───────────────────────────────────────
	fs.crossings = []
	fs.cleared = {}
	ForestGround.refresh_crossings()
	ForestGround.visit_flood = 0
	var seen := _reachable_from(Vector2(240, 5600))
	var targets := {"crossroads": Trails.CROSSROADS}
	for t in Trails.TRAILS:
		targets["trailhead " + t] = Trails.TRAILS[t].trailhead
	for s in Trails.SPOTS:
		targets["spot " + s] = Trails.SPOTS[s].pos + Vector2(0, 60)
	for w in Trails.SPRINGS:
		targets["spring " + w] = Trails.SPRINGS[w].pos + Vector2(0, 90)
	targets["far east"] = Vector2(9400, 2200)
	targets["marsh"] = Vector2(8800, 5600)
	var missed: Array = []
	for k in targets:
		if not _reaches(seen, targets[k]):
			missed.append(k)
	_check(missed.is_empty(), "from the brewery door you can walk to every trailhead, spot, spring + the crossroads %s" % str(missed))
	ForestGround.visit_flood = 2
	var seen2 := _reachable_from(Vector2(240, 5600))
	_check(not _reaches(seen2, Trails.TRAILS["national"].trailhead), "in a flood the north is cut off (no bridge yet)")
	ts.connected["national"] = true
	ForestGround.refresh_crossings()
	var seen3 := _reachable_from(Vector2(240, 5600))
	_check(_reaches(seen3, Trails.TRAILS["national"].trailhead), "…the connector's footbridge gets you over")
	ts.connected.erase("national")
	ForestGround.visit_flood = -1
	ForestGround.refresh_crossings()

	# ── the scene ───────────────────────────────────────────────────────────
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	for i in 4:
		await physics_frame
	var g := forest.find_child("ForestGround", true, false)
	_check(g != null and g.get_node_or_null("CreekWater") != null and g.get_node("CreekWater").get_child_count() > 20
			and g.get_node("Brambles").get_child_count() > 5, "scene: ground node with creek + bramble collision (%d / %d shapes)" % [
			g.get_node("CreekWater").get_child_count() if g else 0, g.get_node("Brambles").get_child_count() if g else 0])
	_check(forest.find_child("GroundArt", true, false) != null, "scene: ground art")
	var wet_trees := 0
	var n_trees := 0
	for n in forest.find_child("World", false, false).get_children():
		if n is Node2D and not n.is_queued_for_deletion() and n.get_script() != null and str(n.get_script().resource_path).get_file() == "tree_node.gd":
			n_trees += 1
			if ForestGround.water_code((n as Node2D).position) != 0:
				wet_trees += 1
	print("[GROUND] trees standing: %d" % n_trees)
	_check(wet_trees == 0 and n_trees > 250, "no trees in the water; still a real forest (%d trees)" % n_trees)
	var player := forest.find_child("Player", true, false) as Node2D
	_check(player != null and ForestGround.passable(player.global_position) and ForestGround.ground_at(player.global_position) != ForestGround.G.THICKET, "the player starts on open ground")
	forest.queue_free()
	await process_frame
	print("[GROUND] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
