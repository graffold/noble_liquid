# panel_knockout.gd — a knockout run by a control panel (ControlPanel), on the game clock.
#
# The hands-on knockout is KnockoutMinigame. This is the same job without a player: the kettle's
# pump pushes wort through the cooler (KnockoutSim's heat exchanger) and the hose into the pipe,
# and whatever stood in the pipe comes out at the far end first. Each part passes on what it holds
# (ConnectablePart.holds), so wort reaches the far tank later than the near one and a meter sees
# it when it gets there. Water that runs into the tank thins the beer, wort that runs down the
# drain is lost. Once the kettle is empty VesselInteraction.knockout_done() finishes the brew,
# the same way as a hands-on one.
#
# How far it got is kept in the brew ("panel_ko" in the brewhouse's recipe), not in the panel.
class_name PanelKnockout

const FULL_MIN := 31.0         # emptying the kettle at full speed, like 155 gal at 5 a minute
const COOLER_LAG := 0.6        # minutes for most of a change to come through the cooler
const LEAST_SLUG := 0.25
const LOOK_AGAIN := 5.0        # game minutes between looks at the plumbing

static var _path: Dictionary = {}          # VesselInteraction's look at the pipe, and when
static var _sim: KnockoutSim

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

## The brewhouse with wort ready to knock out, or null.
static func brewhouse() -> BrewhouseManager:
	for bm: Node in _root().get_tree().get_nodes_in_group("brewhouse_manager"):
		if bm is BrewhouseManager and bm.is_brewing and bm.current_step == BrewhouseManager.BrewStep.KNOCKOUT:
			return bm
	return null

static func _kettle(bm: BrewhouseManager) -> Vessel:
	var w := bm._find_vessel_node("whirlpool")
	return w if w != null and w.get_node_or_null("OutputValve") != null else bm._find_vessel_node("boil_kettle")

static func _hands(kettle: Vessel) -> VesselInteraction:
	for c in kettle.get_children():
		if c is VesselInteraction:
			return c
	return null

static func started(bm: BrewhouseManager) -> bool:
	return bm != null and bm.active_recipe.has("panel_ko")

## Wort still in the kettle (0 = none, or it isn't ready yet).
static func kettle_gal() -> float:
	var bm := brewhouse()
	if bm == null:
		return 0.0
	return float(bm.active_recipe["panel_ko"]["left"]) if started(bm) else _batch_gal(bm)

static func _batch_gal(bm: BrewhouseManager) -> float:
	return float(bm.active_recipe.get("bbl", float(bm.size_bbl))) * 31.0

static func _ko(bm: BrewhouseManager, path: Dictionary) -> Dictionary:
	if not started(bm):
		if bm.whirlpool_rest_active:
			bm.finalize_whirlpool_rest()
		var total := _batch_gal(bm)
		bm.active_recipe["panel_ko"] = {"total": total, "left": total, "hose": hose_gal(path), "out": KnockoutSim.WORT_IN_TEMP_F,
				"fv": {}, "sum": 0.0, "water": 0.0, "lost": 0.0, "pitched": -1.0, "acc": {}}
	return bm.active_recipe["panel_ko"]

## Water standing in the hose from the kettle.
static func hose_gal(path: Dictionary) -> float:
	var ft: float = path["hose_length_ft"] if path["hose_length_ft"] > 0.0 else 10.0
	return PI * 0.75 * 0.75 * ft * 12.0 / 231.0

static func _plumbing(bm: BrewhouseManager, kettle: Vessel) -> Dictionary:
	var now: float = _root().get_node("CipSupplies").now_gm()
	var fresh: bool = not _path.is_empty() and _path["bm"] == bm.get_instance_id() and absf(now - _path["at"]) < LOOK_AGAIN \
			and (_path["look"]["all_parts"] as Array).all(func(p: Variant) -> bool: return is_instance_valid(p) and not p.is_queued_for_deletion())
	if not fresh:
		var look: Dictionary = _hands(kettle)._analyze_ko_pathway(kettle)
		_path = {"bm": bm.get_instance_id(), "at": now, "look": look, "links": KoTargets.fv_links(kettle, look["all_parts"], _root().get_tree()) + _prop_links(look["all_parts"])}
	return _path

## The yeast prop tanks on the pipe. They can have some of the wort too.
static func _prop_links(pipe: Array) -> Array:
	var links := []
	for t: PropTank in PropTank.all():
		for p: ConnectablePart in pipe:
			if HardPipe.tank_on(p) == t or PanelYeast._hose_ends(p).has(t):
				links.append({"fmt": t, "part": p, "valve": t.get_node("FrontValve")})
	return links

## Look at the plumbing afresh next time (it was changed).
static func forget() -> void:
	_path = {}

## The coldest the cooler gets with the pump at `pump`, and what it gives when asked for `want` (°F).
static func cooled(pump: float, want: float) -> float:
	if want < 0.0:
		return KnockoutSim.WORT_IN_TEMP_F
	if _sim == null:
		_sim = KnockoutSim.new()
	var wm := _root().get_node_or_null("WeatherManager")
	_sim.cold_water_temp_f = wm.ground_water_temp_f() if wm != null else 55.0
	_sim.pump = pump
	_sim.water = 1.0
	_sim.glycol = 1.0
	return clampf(want, _sim.solve_now()["out_f"], KnockoutSim.WORT_IN_TEMP_F)

## Runs the pump for `minutes`.
static func flow(s: Dictionary, pump: float, want: float, minutes: float) -> void:
	if pump <= 0.0:
		return
	var bm := brewhouse()
	if bm == null:
		ControlPanel.note(s, "The pump ran with no wort ready in the kettle.")
		return
	var kettle := _kettle(bm)
	if kettle == null or _hands(kettle) == null or _root().get_node_or_null("KnockoutMinigame") != null:
		return
	if not started(bm):
		var no: String = bm.check_prereq(BrewhouseManager.BrewStep.KNOCKOUT)
		if no != "":
			ControlPanel.note(s, "The knockout can't start: %s" % no)
			return
	var seen := _plumbing(bm, kettle)
	var look: Dictionary = seen["look"]
	if (look["source_parts"] as Array).is_empty():
		ControlPanel.note(s, "No pipe is joined to the kettle.")
		return
	if look["vessel_valve"] != null and not look["vessel_valve"].is_open:
		ControlPanel.note(s, "The pump ran against the kettle's own valve. Open it by hand.")
		_wear(0.05 * minutes)
		return
	var root_part: ConnectablePart = look["source_parts"][0]
	var ids := {}
	for p: ConnectablePart in look["all_parts"]:
		ids[p.get_instance_id()] = p
	for l: Dictionary in seen["links"]:
		if l["fmt"] is PropTank:
			l["full"] = PropTank.room(l["fmt"].entry[4]) <= 0.01
	var res := KoTargets.solve(look["all_parts"], root_part, PipeNetworkSolver._outside_port(root_part, ids), look["vessel_valve"], seen["links"])
	var exits: int = res["active_exits"]
	if exits == 0:
		ControlPanel.note(s, "The pump ran with every way out shut.")
		_wear(0.05 * minutes)
		return
	var ko := _ko(bm, look)
	# the parts it runs through, from the kettle out
	var order: Array[ConnectablePart] = [root_part]
	var from := {root_part: null}
	var moves := func(p: ConnectablePart) -> bool: return res["passes"].has(p.get_instance_id()) and not res["dead_leg_parts"].has(p)
	var i := 0
	while i < order.size():
		for n in HardPipe.neighbours(order[i]):
			if not from.has(n) and moves.call(n):
				from[n] = order[i]
				order.append(n)
		i += 1
	var into: Array[Dictionary] = []           # the tanks it reaches: [tank, the part it comes out of]
	for l: Dictionary in seen["links"]:
		if l["part"] != null and from.has(l["part"]) and not l.get("full", false) and (l["valve"] == null or l["valve"].is_open) \
				and not into.any(func(t: Dictionary) -> bool: return t["fmt"] == l["fmt"]):
			into.append(l)
	var drains := order.filter(func(p: ConnectablePart) -> bool: return not into.any(func(t: Dictionary) -> bool: return t["part"] == p) and HardPipe._ways_out(p) > 0 and p != root_part)
	exits = maxi(exits, into.size())

	ko["out"] = float(ko["out"]) + (cooled(pump, want) - float(ko["out"])) * (1.0 - exp(-minutes / COOLER_LAG))
	var gal := minf(pump * float(ko["total"]) / FULL_MIN * minutes, ko["left"])
	var slug := maxf(LEAST_SLUG, gal / 40.0)
	var acc: Dictionary = ko["acc"]
	var todo := gal
	while todo > 0.0:
		var g := minf(slug, todo)
		todo -= g
		for t in into:
			_arrive(ko, t["part"].holds, g / exits, t["fmt"])
		for k: int in exits - into.size():
			_arrive(ko, drains[mini(k, drains.size() - 1)].holds if not drains.is_empty() else {}, g / exits, null)
		for j in range(order.size() - 1, -1, -1):
			var p := order[j]
			var id := str(p.part_id)
			acc[id] = float(acc.get(id, 0.0)) + g
			var room := maxf(p.flow_volume_gal(), 0.01)
			if acc[id] < room:
				continue
			acc[id] = fmod(acc[id], room)
			if from[p] != null:
				p.holds = (from[p] as ConnectablePart).holds.duplicate()
			elif float(ko["hose"]) > 0.0:
				p.holds = PipeMeters.fluid("water", PipeMeters.ROOM_F)
			else:
				p.holds = PipeMeters.fluid("wort", ko["out"])
		ko["hose"] = maxf(float(ko["hose"]) - g, 0.0)
	PipeMeters.flowed(order, gal)
	ko["left"] = float(ko["left"]) - gal
	if float(ko["left"]) <= 0.001:
		ko["left"] = 0.0
		finish(s)

## `gal` of what a part holds come out of it, into `tank` or (null) down the drain.
static func _arrive(ko: Dictionary, holds: Dictionary, gal: float, tank: Node) -> void:
	var wort: bool = holds.get("what", "") == "wort"
	if tank == null:
		if wort:
			ko["lost"] = float(ko["lost"]) + gal
	elif tank is PropTank:
		var s: Dictionary = tank.entry[4]
		if wort:
			ko["fed"] = float(ko.get("fed", 0.0)) + minf(gal, PropTank.room(s))
			ko["lost"] = float(ko["lost"]) + maxf(gal - PropTank.room(s), 0.0)
		if not holds.is_empty():
			PropTank.pour_in(s, holds["what"], gal, holds["temp"])
	elif wort:
		var id := str(tank.tank_id)
		ko["fv"][id] = float(ko["fv"].get(id, 0.0)) + gal
		ko["sum"] = float(ko["sum"]) + gal * float(holds["temp"])
	elif not holds.is_empty():
		ko["water"] = float(ko["water"]) + gal

static func _wear(much: float) -> void:
	for e: Node in _root().get_tree().get_nodes_in_group("damageable_equipment"):
		if e is WortPump:
			e.add_use_wear(much)
			return

static func pitch(s: Dictionary) -> void:
	var bm := brewhouse()
	if not started(bm):
		ControlPanel.note(s, "There was no wort on its way to pitch the yeast into.")
		return
	bm.active_recipe["panel_ko"]["pitched"] = float(bm.active_recipe["panel_ko"]["out"])

## The knockout is over: what was in the kettle is out of it. Anything still in there when the
## player ends it early is lost.
static func finish(s: Dictionary) -> void:
	var bm := brewhouse()
	if not started(bm):
		return
	var ko: Dictionary = bm.active_recipe["panel_ko"]
	var kettle := _kettle(bm)
	var got := 0.0
	var most := 0.0
	var target: Node = null
	for t: Node in _root().get_tree().get_nodes_in_group("fermentor_tanks"):
		var g := float(ko["fv"].get(str(t.tank_id), 0.0))
		got += g
		if g > most:
			most = g
			target = t
	if target == null:
		ControlPanel.note(s, "No wort reached a tank. It's all gone.")
		target = bm.get_hose_connected_fermentor()
	var total := float(ko["total"])
	var temp := float(ko["sum"]) / got if got > 0.0 else float(ko["out"])
	var lost := float(ko["lost"]) + float(ko["left"]) + (got - most)
	var water := float(ko["water"])
	var pitched := float(ko["pitched"])
	bm.active_recipe.erase("panel_ko")
	ControlPanel.note(s, "%d gal went into %s at %.0f°F." % [int(most), HeaderRouter.display_name(target), temp])
	if water > 0.05:
		ControlPanel.note(s, "%.1f gal of water went in with it. Send it to the drain until the wort arrives." % water)
	if lost > 0.05:
		ControlPanel.note(s, "%.1f gal of wort was lost. A slower pump wastes less while it cools, and the drain should shut as soon as the wort is right." % lost if float(ko["left"]) <= 0.0 else "%.1f gal of wort was lost." % lost)
	var fed := float(ko.get("fed", 0.0))
	if fed > 0.05:
		ControlPanel.note(s, "%.1f gal of wort went to grow yeast." % fed)
	if pitched < 0.0:
		ControlPanel.note(s, "No card pitched the yeast.")
	_wear(1.0)
	var look: Dictionary = _plumbing(bm, kettle)["look"]
	forget()
	_hands(kettle).knockout_done(bm, kettle, look, {"actual_ko_temp": temp, "dilution_ratio": total / (total + water),
			"water_to_fv_gal": water, "yeast_pitched": pitched >= 0.0, "pitch_temp_actual": pitched if pitched >= 0.0 else temp,
			"target_fv": target, "lost_gal": minf(lost + fed, total), "fed_gal": fed, "by_panel": true})
