# trail_smoke.gd — forest trails (TrailState + forest scene).
# Checks: hikers by weather; building the connector path; hiding an off-grid
# fridge; carrying cans out (2 cases on foot); a day at the spot (cans taken,
# cash in the jar, empties → trash / litter, overflow, extra trash cans); the
# solar fridge running warm; the ranger (clean = lets it be + checks in, litter
# = reported, then fined); the Haze Hollow falls piped to the Water Station;
# save/load; the forest scene draws trails, signs, spots + the spring, keeps
# trees off the trails, and the still is far from the National Trail.
# Run:  Godot --headless --path . -s res://scripts/tests/trail_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TRAIL] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _seeded(n: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = n
	return r

func _run() -> void:
	var ts = root.get_node("/root/TrailState")
	var inv = root.get_node("/root/CraftingInventory")
	var econ = root.get_node("/root/EconomyManager")
	var wm = root.get_node("/root/WeatherManager")
	var ws = root.get_node("/root/WaterState")
	ts.reset()
	ws.reset()
	ForestGround.neutral = true   # wear / speed maths on plain grass (forest_ground_smoke.gd tests the ground)

	# ── hikers ──────────────────────────────────────────────────────────────
	wm.condition = 1   # CLEAR
	var clear: int = ts.hikers_today("farm")
	wm.condition = 0   # RAINY
	var rainy: int = ts.hikers_today("farm")
	wm.condition = 1
	_check(clear > 0 and rainy < clear, "hikers: %d on a clear day, %d in the rain" % [clear, rainy])

	# ── connector path ──────────────────────────────────────────────────────
	for k in ["oak_wood", "gravel", "large_stone", "pipe"]:
		inv.remove(k, inv.get_count(k))
	_check(ts.connect_trail("farm").find("Need") >= 0, "can't build the path without wood + gravel")
	inv.add("oak_wood", 12)
	inv.add("gravel", 10)
	_check(ts.connect_trail("farm") == "" and ts.is_connected_trail("farm"), "path built to the farm trail")
	_check(inv.get_count("oak_wood") == 0 and inv.get_count("gravel") == 0, "path used the materials")
	_check(ts.setup_block_reason("nat_overlook").find("path") >= 0, "no spots on a trail you can't reach yet")

	# ── off-grid fridge ─────────────────────────────────────────────────────
	_check(ts.setup_offgrid("farm_creek").find("oak") >= 0, "stump seats need oak logs")
	inv.add("oak_wood", 3)
	var m0: float = float(econ.money)
	_check(ts.setup_offgrid("farm_creek") == "" and ts.stops.has("farm_creek"), "solar fridge hidden at the creek bend")
	_check(is_equal_approx(float(econ.money), m0 - Trails.FRIDGE_PRICE), "fridge cost $%d" % int(Trails.FRIDGE_PRICE))

	# ── carrying cans ───────────────────────────────────────────────────────
	_check(ts.pack("Trail Pale", 2, 80.0) == "" and ts.carried_cans() == 48, "carry 2 cases (48 cans)")
	_check(ts.pack("Trail Pale", 1, 80.0).find("carry") >= 0, "only 2 cases on foot")
	var r: Dictionary = ts.do_rounds("farm_creek")
	_check(int(r.stocked) == 48 and ts.fridge_cans("farm_creek") == 48 and ts.carried_cans() == 0, "rounds: stocked the fridge")

	# ── a day at the spot ───────────────────────────────────────────────────
	ts.grey_streak = 0
	ts.simulate_spot_day("farm_creek", _seeded(1))
	var s: Dictionary = ts.stop("farm_creek")
	_check(int(s.last_served) > 0 and ts.fridge_cans("farm_creek") == 48 - int(s.last_served), "hikers took %d cans" % int(s.last_served))
	_check(float(s.cash) > 0.0, "cash left in the jar ($%.2f)" % float(s.cash))
	_check(int(s.litter) > 0 and int(s.trash) == 0, "no trash can → empties on the ground (%d)" % int(s.litter))
	var cash1: float = float(s.cash)
	var m1: float = float(econ.money)
	r = ts.do_rounds("farm_creek")
	_check(int(r.litter) > 0 and int(ts.stop("farm_creek").litter) == 0 and is_equal_approx(float(econ.money), m1 + cash1),
			"rounds: picked up litter + collected the jar")
	_check(ts.add_trash_can("farm_creek") == "", "set out a trash can")
	ts.simulate_spot_day("farm_creek", _seeded(2))
	s = ts.stop("farm_creek")
	_check(int(s.trash) > 0 and int(s.litter) == 0, "with a trash can, empties go in it (%d binned)" % int(s.trash))
	s["trash"] = Trails.TRASH_CAN_HOLDS
	ts.simulate_spot_day("farm_creek", _seeded(3))
	s = ts.stop("farm_creek")
	_check(int(s.litter) > 0 and int(s.trash) == Trails.TRASH_CAN_HOLDS, "a full trash can overflows onto the ground")
	ts.add_trash_can("farm_creek")
	_check(ts.trash_room("farm_creek") == Trails.TRASH_CAN_HOLDS, "an extra trash can adds room")
	s["fridge"] = {}
	ts.simulate_spot_day("farm_creek", _seeded(4))
	_check(int(ts.stop("farm_creek").last_missed) > 0, "an empty fridge disappoints hikers")

	# ── solar ───────────────────────────────────────────────────────────────
	ts.stops["farm_creek"]["fridge"] = {"Trail Pale": {"cans": 48, "q": 80.0}}
	ts.stops["farm_creek"]["cash"] = 0.0
	ts.grey_streak = 0
	ts.simulate_spot_day("farm_creek", _seeded(5))
	var cold_cash: float = float(ts.stop("farm_creek").cash)
	ts.stops["farm_creek"]["fridge"] = {"Trail Pale": {"cans": 48, "q": 80.0}}
	ts.stops["farm_creek"]["cash"] = 0.0
	ts.grey_streak = 2
	ts.simulate_spot_day("farm_creek", _seeded(5))
	_check(bool(ts.stop("farm_creek").warm) and float(ts.stop("farm_creek").cash) < cold_cash, "2 grey days → fridge runs warm, fewer tips")
	ts.grey_streak = 0

	# ── the ranger ──────────────────────────────────────────────────────────
	ts.stops["farm_creek"]["litter"] = 0
	ts.stops["farm_creek"]["ranger_known"] = false
	ts.ranger_arrives("farm_creek")
	_check(ts.stops.has("farm_creek") and bool(ts.stop("farm_creek").ranger_known) and ts.ranger_warnings == 0,
			"clean spot: the ranger lets it be, but knows it's there")
	ts.ranger_arrives("farm_creek")
	_check(ts.stops.has("farm_creek") and ts.ranger_warnings == 0, "check-in on a tidy spot: still fine")
	ts.stops["farm_creek"]["litter"] = Trails.LITTER_OK + 3
	var m2: float = float(econ.money)
	ts.ranger_arrives("farm_creek")
	_check(not ts.stops.has("farm_creek") and ts.ranger_warnings == 1 and is_equal_approx(float(econ.money), m2),
			"litter at a check-in: reported, fridge taken, warning (no fine)")
	inv.add("oak_wood", 3)
	ts.setup_offgrid("farm_boulders")
	ts.stops["farm_boulders"]["litter"] = 10
	var m3: float = float(econ.money)
	ts.ranger_arrives("farm_boulders")
	_check(not ts.stops.has("farm_boulders") and ts.ranger_warnings == 2 and is_equal_approx(float(econ.money), m3 - Trails.RANGER_FINE),
			"second report: fined $%d" % int(Trails.RANGER_FINE))
	_check(not ts.news.is_empty(), "trail news logged")

	# ── spring → Water Station ──────────────────────────────────────────────
	_check(ts.lay_pipe("round").find("Build a path to the Haze Hollow falls") >= 0, "a path to the trail isn't a path to the water")
	inv.add("gravel", 200)
	_check(ts.build_path(ts.plan_path_to_spring("round")) == "" and ts.spring_linked("round"), "path built to the falls")
	_check(ts.lay_pipe("round").find("pipe") >= 0, "need pipe to pipe the spring back")
	inv.add("pipe", 30)
	_check(ts.lay_pipe("round") == "" and ws.is_piped("round"), "Haze Hollow falls piped → Water Station inlet open")

	# ── pumps ───────────────────────────────────────────────────────────────
	var tm = root.get_node("/root/TimeManager")
	_check(ws.select_inlet("round") == "", "pick Haze Hollow on the manifold")
	_check(ws.fill("hlt").find("no pump") >= 0, "no pump at the spring → can't fill from it")
	# New games start with free battery-pump kits that go in already running
	# (starter kits, 12-11). Use them up so this checks the bought-pump path.
	inv.remove(Trails.PUMP_KIT_ITEM, inv.get_count(Trails.PUMP_KIT_ITEM))
	var m4: float = float(econ.money)
	_check(ts.install_pump("round", "battery") == "" and is_equal_approx(float(econ.money), m4 - 300.0), "battery pump installed ($300)")
	_check(ws.fill("hlt").find("switched off") >= 0, "pump off → can't fill")
	ts.set_pump_on("round", true)
	_check(ws.fill("hlt") == "" and str(ws.hlt.water) == "round", "pump on → HLT fills with Haze Hollow water")
	ts.pumps["round"]["charge"] = 100.0
	ts.pumps["round"]["last_min"] = ts._now_min() - 240.0
	_check(absf(ts.pump_charge("round") - 50.0) < 0.5, "4 hours switched on drains the battery to half")
	ts.set_pump_on("round", false)
	ts.pumps["round"]["last_min"] = ts._now_min() - 240.0
	_check(absf(ts.pump_charge("round") - 50.0) < 0.5, "switched off: no drain")
	ts.pumps["round"]["charge"] = 0.0
	_check(ts.set_pump_on("round", true).find("flat") >= 0 and not ts.is_flowing("round"), "flat battery won't run")
	var m5: float = float(econ.money)
	ts.swap_battery("round")
	_check(ts.pump_charge("round") >= 99.0 and is_equal_approx(float(econ.money), m5 - Trails.SWAP_PRICE), "swapped in a charged battery ($%d)" % int(Trails.SWAP_PRICE))
	_check(ts.set_schedule("round", 0, 24).find("Timer") >= 0, "no timer without the upgrade")
	_check(ts.buy_timer() == "" and ts.has_timer, "bought the Pump Timer")
	var hr: int = int(float(tm.minute_of_day) / 60.0)
	ts.set_schedule("round", hr, hr + 1)
	_check(ts.pump_running("round"), "timer window covers now → pump running")
	ts.set_schedule("round", (hr + 2) % 24, (hr + 3) % 24 if (hr + 3) % 24 > (hr + 2) % 24 else 24)
	_check(not ts.pump_running("round"), "outside the timer window → pump off")
	# solar on the sandstone well
	inv.add("oak_wood", 20)
	inv.add("large_stone", 6)
	ts.connect_trail("national")
	inv.add("gravel", 400)
	inv.add("oak_wood", 40)
	ts.build_path(ts.plan_path_to_spring("soft"))
	inv.add("pipe", 45)
	_check(ts.lay_pipe("soft") == "" and ts.install_pump("soft", "solar") == "", "sandstone well piped + solar pump ($900)")
	_check(ts.pump_running("soft") and ts.is_flowing("soft"), "solar pump is always ready")
	ws.select_inlet("soft")
	ws.drain("clt")
	ws.fill("clt")
	_check(absf(ts.pump_charge("soft") - (100.0 - Trails.FILL_DRAIN)) < 0.5, "a fill uses a little of the solar bank")
	ts.pumps["round"]["charge"] = 0.0
	var m6: float = float(econ.money)
	ts.swap_battery("round")
	_check(is_equal_approx(float(econ.money), m6) and ts.pump_charge("soft") < 50.0, "solar bank charges the battery pump's battery for free")
	ts.pumps["soft"]["charge"] = 10.0
	wm.condition = 1
	ts._charge_solar_day()
	_check(absf(ts.pump_charge("soft") - 90.0) < 0.5, "a sunny day charges the solar bank")
	_check(Trails.SPRINGS.has("gypsum") and Trails.SPRINGS.has("soft"), "sandstone well + gypsum spring placed")

	# ── walk-worn tracks ────────────────────────────────────────────────────
	wm.condition = 1   # clear
	var spot_b: Vector2 = Trails.SPOTS["farm_boulders"].pos
	var from_b: Vector2 = spot_b + Vector2(0, -450)   # north of the spot, well off the trail
	var walk_line := func(passes: int, carrying: bool):
		for n in passes:
			for i in 46:
				ts.walk(from_b.lerp(spot_b, i / 45.0), Vector2.DOWN, carrying)
	walk_line.call(1, false)
	var mid_b: Vector2 = from_b.lerp(spot_b, 0.5)
	_check(ts.stage_at(mid_b) == 1, "one walk-through: bent grass")
	walk_line.call(3, false)
	_check(ts.stage_at(mid_b) == 2, "a few more: trampled")
	walk_line.call(5, false)
	_check(ts.stage_at(mid_b) == 3, "keep walking it: a worn dirt track")
	_check(ts.speed_mult_at(mid_b) == Trails.DIRT_SPEED_MULT, "dirt track: a little faster")
	wm.condition = 0
	_check(ts.speed_mult_at(mid_b) == Trails.MUD_SPEED_MULT, "after rain the dirt track is muddy + slow")
	wm.condition = 1
	var e_b: float = ts.spot_exposure("farm_boulders")
	_check(e_b > float(Trails.SPOTS["farm_boulders"].exposure) + 0.2, "a worn track makes the spot easier to find (%.2f)" % e_b)
	inv.remove("gravel", inv.get_count("gravel"))
	_check(ts.surface_track(mid_b, "gravel").find("Need") >= 0, "gravelling needs gravel")
	inv.add("gravel", 200)
	var g0: int = inv.get_count("gravel")
	var n_cells: int = ts.track_cells(mid_b).size()
	_check(ts.surface_track(mid_b, "gravel") == "" and ts.stage_at(mid_b) == 4 and inv.get_count("gravel") == g0 - n_cells,
			"gravelled the track you walked (%d steps, %d gravel)" % [n_cells, n_cells])
	_check(ts.speed_mult_at(mid_b) == Trails.PATH_SPEED_MULT, "gravel: fast")
	_check(ts.spot_has_path("farm_boulders") and ts.spot_exposure("farm_boulders") >= e_b, "a laid path reaches the spot")
	inv.add("oak_wood", 3)
	ts.setup_offgrid("farm_boulders")
	var mA: float = float(tm.minute_of_day)
	ts.do_rounds("farm_boulders")
	_check(absf(fposmod(float(tm.minute_of_day) - mA, 1440.0) - Trails.ROUNDS_MINUTES * 0.5) < 0.6, "rounds take half the time with a path")
	# carrying wears faster; grass regrows; cover your tracks
	var side_p: Vector2 = spot_b + Vector2(0, 300)
	ts.walk(side_p, Vector2.UP, true)
	_check(absf(float(ts.wear.get(Trails.cell_key(Trails.cell_of(side_p)), 0.0)) - Trails.WEAR_STEP * 2.0) < 0.01, "carrying something wears the ground twice as fast")
	var g_p: Vector2 = spot_b + Vector2(0, 600)
	for i in 6:
		ts.walk(g_p, Vector2.UP)
	_check(ts.stage_at(g_p) == 1, "a bent patch")
	ts._wear_day()
	_check(ts.stage_at(g_p) == 0, "bent grass springs back overnight")
	# paths rest when nobody walks them
	var r_p: Vector2 = spot_b + Vector2(-500, 900)
	for i in 25:
		ts.walk(r_p, Vector2.UP)
	var rk: String = Trails.cell_key(Trails.cell_of(r_p))
	var w_before: float = float(ts.wear.get(rk, 0.0))
	ts._wear_day()
	_check(ts.stage_at(r_p) == 3 and float(ts.wear.get(rk, 0.0)) == w_before, "a track you walked today holds overnight")
	ts.last_walked[rk] = tm.total_day_count() - Trails.REST_DAYS - 1
	ts._wear_day()
	_check(float(ts.wear.get(rk, 0.0)) < w_before, "left alone %d+ days, it starts growing back (%.0f → %.0f)" % [Trails.REST_DAYS, w_before, float(ts.wear.get(rk, 0.0))])
	var a_p: Vector2 = spot_b + Vector2(500, 900)
	for i in 25:
		ts.walk(a_p, Vector2.UP)
	inv.add("gravel", 20)
	ts.surface_track(a_p, "gravel")
	var ak: String = Trails.cell_key(Trails.cell_of(a_p))
	ts.last_walked[ak] = tm.total_day_count() - Trails.SURFACE_WEEDY_DAYS
	_check(ts.surface_weedy(ak), "gravel nobody uses for %d days gets weedy" % Trails.SURFACE_WEEDY_DAYS)
	ts.last_walked[ak] = tm.total_day_count() - Trails.SURFACE_ABANDON_DAYS
	ts._wear_day()
	_check(not ts.surface.has(ak) and ts.stage_at(a_p) <= 3, "after %d days abandoned the gravel's reclaimed — back to dirt, then grass" % Trails.SURFACE_ABANDON_DAYS)
	var c_p: Vector2 = spot_b + Vector2(300, 400)
	for i in 25:
		ts.walk(c_p, Vector2.UP)
	_check(ts.stage_at(c_p) == 3 and ts.cover_tracks(c_p) == "" and ts.stage_at(c_p) == 1, "cover your tracks: dirt back to bent grass")
	# the still: worn ground + snow prints
	var msh = root.get_node("/root/MoonshineState")
	var still_p: Vector2 = Moonshine.STILL_POS + Vector2(0, 70)
	for i in 25:
		ts.walk(still_p, Vector2.UP)
	var s0: float = float(msh.suspicion)
	ts._wear_day()
	_check(float(msh.suspicion) > s0, "a worn track to the still raises suspicion (%.0f → %.0f)" % [s0, float(msh.suspicion)])
	ts.cover_tracks(still_p)
	wm.condition = 4   # snow
	for i in 5:
		ts.add_snow_print(Moonshine.STILL_POS + Vector2(i * 30, 120), Vector2.RIGHT)
	var s1: float = float(msh.suspicion)
	ts._wear_day()
	_check(float(msh.suspicion) >= s1 + Trails.SNOW_PRINT_SUSPICION, "footprints in the snow lead to the still: suspicion")
	wm.condition = 1
	ts._wear_day()
	_check(ts.snow_prints.is_empty(), "the snow melts — prints gone")
	# hikers wear their own track to a busy spot
	var hk: Vector2 = Trails.SPOTS["farm_creek"].pos
	var hk_from: Vector2 = Trails._closest_on(hk, Trails.TRAILS["farm"].path)
	var hk_mid: Vector2 = hk_from.lerp(hk, 0.6)
	ts.stops["farm_creek"] = ts._new_stop("farm_creek")
	ts.stops["farm_creek"]["last_served"] = 20
	ts._wear_day()
	_check(float(ts.wear.get(Trails.cell_key(Trails.cell_of(hk_mid)), 0.0)) > 0.0, "hikers start wearing a track from the trail to a busy fridge")
	ts.stops.erase("farm_creek")
	# boardwalk
	var bw_p: Vector2 = spot_b + Vector2(-200, 500)
	for i in 25:
		ts.walk(bw_p, Vector2.RIGHT)
	inv.add("oak_wood", 10)
	_check(ts.surface_track(bw_p, "boardwalk") == "" and str(ts.surface.get(Trails.cell_key(Trails.cell_of(bw_p)), "")) == "boardwalk", "or lay a boardwalk on it (oak)")
	_check(ts.remove_surface(bw_p) == "" and ts.stage_at(bw_p) == 3, "pull a path up — back to dirt")
	_check(Trails._closest_on(Vector2.ZERO, [Vector2(0, 10), Vector2(10, 10)]) == Vector2(0, 10), "helper sanity")

	# ── save ────────────────────────────────────────────────────────────────
	inv.add("oak_wood", 3)
	ts.setup_offgrid("farm_creek")
	ts.pack("Trail Pale", 1, 75.0)
	var d: Dictionary = JSON.parse_string(JSON.stringify(ts.get_save_data()))
	ts.reset()
	ts.load_save_data(d)
	_check(ts.is_connected_trail("farm") and ts.stops.has("farm_creek") and ts.carried_cans() == 24
			and bool(ts.piped.get("round", false)) and ts.ranger_warnings == 2 and ts.has_timer and str(ts.pump("soft").get("kind", "")) == "solar" and ts.stage_at(Trails.SPOTS["farm_boulders"].pos + Vector2(0, -225)) == 4, "trails, spots, carried cans, pipes, pumps, worn + gravel tracks survive save/load")

	# ── the forest scene ────────────────────────────────────────────────────
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	await process_frame
	await process_frame
	var world: Node = forest.get_node("World")
	_check(world.get_node_or_null("Trail_farm") != null and world.get_node_or_null("Trail_national") != null, "both trails drawn")
	_check(world.get_node_or_null("Trailhead_farm") != null and world.get_node_or_null("Trailhead_national") != null, "trailhead signs")
	_check(world.get_node_or_null("TrailSpot_farm_creek") != null and world.get_node_or_null("Spring_round") != null, "spots + spring placed")
	_check(world.get_node("Trailhead_farm").has_method("interact_from_manager"), "trailhead is walk-up")
	var on_trail := 0
	for n in world.get_children():
		if n is Node2D and not n.is_queued_for_deletion() and forest._is_generated(n):
			for t in Trails.TRAILS:
				if forest._dist_to_path((n as Node2D).position, Trails.TRAILS[t].path) < 30.0:
					on_trail += 1
	_check(on_trail == 0, "no trees / forage left standing on the trails")
	var still_gap: float = forest._dist_to_path(Moonshine.STILL_POS, Trails.TRAILS["national"].path)
	_check(still_gap > 1000.0, "the still is a good distance from the National Trail (%d px)" % int(still_gap))
	var conn := 0
	var pipes := 0
	for c in world.get_node("ConnectorPaths").get_children():
		if str(c.name).begins_with("Connector_"):
			conn += 1
	for c in world.get_node("WaterPipes").get_children():
		if str(c.name).begins_with("Pipe_"):
			pipes += 1
	_check(conn == 2 and pipes == 2, "connector paths (%d) + spring pipes (%d) drawn" % [conn, pipes])
	_check(world.get_node_or_null("WearLayer") is WearLayer, "worn ground is drawn in the forest")
	var ev := InputEventAction.new()
	ev.action = "track_menu"
	ev.pressed = true
	forest._unhandled_input(ev)
	await process_frame
	_check(forest.find_child("TrackMenu", false, false) != null, "T opens the track menu")
	var tf = world.get_node("Trail_farm")
	var fo = world.get_node("FutureTrail_oasis")
	_check(tf is TrailArt and tf.style == "dirt" and world.get_node("Trail_national").style == "singletrack", "farm trail = dirt, National Trail = single-track")
	_check(fo.style == "paved" and fo.overgrown and world.get_node("FutureTrail_clonewood").style == "rail" and world.get_node("FutureTrail_heights").style == "mtb" and world.get_node("FutureTrail_vista").style == "rocky", "borough trails: paved Oasis, rail Clonewood, bike Heights, rocky Vista")
	_check(world.get_node_or_null("Spring_soft") != null and world.get_node_or_null("Spring_gypsum") != null, "the sandstone well + gypsum spring are in the forest")
	var fl: ColorRect = world.get_node("Floor")
	_check(fl.size.x >= 9600.0 and fl.size.y >= 5800.0, "the forest is 3× bigger (%d × %d)" % [int(fl.size.x), int(fl.size.y)])
	_check(world.get_node_or_null("FutureTrail_vista") != null and world.get_node_or_null("FutureTrail_oasis") != null, "overgrown paths saved for the other borough trails")
	var n_trees := 0
	for n in world.get_children():
		if n is Node2D and not n.is_queued_for_deletion() and forest._is_generated(n):
			n_trees += 1
	_check(n_trees > 300, "the bigger forest is filled in (%d trees + forage spots)" % n_trees)
	# see-through trees
	var art: TreeArt = null
	for n in world.get_children():
		if n is TreeNode and not n.is_queued_for_deletion() and not n._is_stump():
			art = n.get_node_or_null("Art")
			break
	_check(art != null, "trees are drawn with real tree art")
	var pl: Node2D = world.get_node("Player")
	pl.global_position = art.global_position + art.canopy_center()
	forest._update_forest_view()
	_check(art.is_faded(), "standing behind a tree fades its canopy")
	var lbl: Label = art.get_parent().get_node("Label")
	_check(lbl.visible, "a tree's name shows when you're close")
	pl.global_position = art.global_position + Vector2(600, 600)
	forest._update_forest_view()
	_check(not art.is_faded() and not lbl.visible, "walk away: canopy solid again, name hidden")
	var hikers := 0
	for n in world.get_children():
		if str(n.name).begins_with("Hiker_"):
			hikers += 1
	_check(hikers >= 2, "hikers walking the trails (%d)" % hikers)

	ts.reset()
	ws.reset()
	print("[TRAIL] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
