# panel_yeast.gd — dumping and harvesting yeast by a control panel's program (ControlPanel).
#
# The hands-on harvest is WasteOutMinigame, and the cone here is the same one: trub at the
# bottom, then a mix, good yeast, a thin tail, and after that it's beer. While a card runs a
# tank's cone, its layers go down the pipe wherever the open valves let them: to a drain, a yeast
# keg on a coupler, an empty fermentor, or out of an open end. Meters see a layer when it gets to
# them (ConnectablePart.holds), so the program has to switch at the right moment.
#
# What has come out of a cone is kept with its batch ("cone" in the tank's batch_data), so a
# tank can be dumped a little today and harvested later, by a program or by hand.
class_name PanelYeast

const EMPTY_MIN := 20.0        # minutes for a whole cone
const SLUG_GAL := 0.1
const LEAST_GOOD := 1.0        # pints of good yeast that make a harvest
## How cloudy each layer looks to a meter. Beer after settled yeast reads BEER_MOST at the most.
const CLOUDY := {"trub": 1.0, "mix": 0.88, "good": 0.72, "tail": 0.6}
const BEER_MOST := 0.5
const NOT_SETTLED := [FermentorTank.FermentorState.FERMENTING, FermentorTank.FermentorState.D_REST]
const NO_BEER := [FermentorTank.FermentorState.EMPTY, FermentorTank.FermentorState.CLEANING]

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

static func settled(tank: FermentorTank) -> bool:
	return not NOT_SETTLED.has(tank.state)

## The cone of this batch: how much has come out of it, and what this run sent where.
static func cone(tank: FermentorTank) -> Dictionary:
	if not tank.batch_data.has("cone"):
		var c := {"bbl": tank.current_bbl, "out": 0.0}
		if tank.yeast_already_harvested:
			c["out"] = WasteOutMinigame.cone_pints(tank.current_bbl) / 8.0
		tank.batch_data["cone"] = c
	var now: Dictionary = tank.batch_data["cone"]
	now.merge({"into": {}, "acc": {}, "through": [], "dirty": false, "lost": 0.0, "beer": 0.0})
	return now

## 0 … 1 of the cone gone: where a harvest by hand goes on from.
static func progress(tank: FermentorTank) -> float:
	if not tank.batch_data.has("cone"):
		return 0.0
	var c: Dictionary = tank.batch_data["cone"]
	return clampf(float(c["out"]) * 8.0 / WasteOutMinigame.cone_pints(float(c["bbl"])), 0.0, 1.0)

## The hands-on harvest's layers and sums for this tank. The caller frees it.
static func _rules(tank: FermentorTank) -> WasteOutMinigame:
	var m := WasteOutMinigame.new()
	m.generation = tank.yeast_generation + 1
	m.tank_volume_bbl = float(cone(tank)["bbl"])
	m._total_cone_pints = WasteOutMinigame.cone_pints(m.tank_volume_bbl)
	m._calculate_zones()
	return m

## What comes out of the cone next. "good" and "trub" are the share of each in it.
static func _layer(tank: FermentorTank, m: WasteOutMinigame) -> Dictionary:
	m._drain_progress = progress(tank)
	var zone := m._get_zone()
	var what := "beer"
	var cloudy := tank.cloudiness()
	var good := 0.0
	var trub := 0.0
	if zone == WasteOutMinigame.Zone.TRUB:
		what = "trub"
		cloudy = CLOUDY["trub"]
		trub = 1.0
	elif settled(tank):
		cloudy = minf(cloudy, BEER_MOST)
		match zone:
			WasteOutMinigame.Zone.TRANSITION:
				what = "trub"
				cloudy = CLOUDY["mix"]
				good = 0.5
				trub = 0.5
			WasteOutMinigame.Zone.GOOD:
				what = "yeast"
				cloudy = CLOUDY["good"]
				good = 1.0
			WasteOutMinigame.Zone.TAIL:
				what = "yeast"
				cloudy = CLOUDY["tail"]
				good = 0.3
	var f := PipeMeters.fluid(what, tank.current_temp_f, cloudy)
	f["good"] = good
	f["trub"] = trub
	return f

# ─── Where it can go ─────────────────────────────────────────────────────────

static func _hoses() -> Array[Node]:
	return _root().get_tree().get_nodes_in_group("ground_hoses")

static func _hose_ends(on: Node) -> Array[Node]:
	var out: Array[Node] = []
	for h in _hoses():
		var a: Variant = h.get("source_owner")
		var b: Variant = h.get("target_owner")
		if is_instance_valid(a) and is_instance_valid(b) and not h.is_queued_for_deletion():
			if a == on:
				out.append(b)
			elif b == on:
				out.append(a)
	return out

## The parts that come straight off the tank.
static func _starts(tank: Node) -> Array[ConnectablePart]:
	var out: Array[ConnectablePart] = []
	out.assign(PipeAutoRouter._attached_parts(PipeAutoRouter.parts_on_tank(tank), tank))
	for end in _hose_ends(tank):
		if end is ConnectablePart and not out.has(end):
			out.append(end)
	return out

static func _key(to: Node) -> String:
	return "k%d" % to.keg_id if to is YeastKeg else "f%d" % to.tank_id

static func _cap(to: Node) -> float:
	return to.capacity_gallons if to is YeastKeg else INF

## Whether `to` (a yeast keg or a tank) lets anything in: [it does, why not].
static func _takes(to: Node, c: Dictionary) -> Array:
	if to is YeastKeg:
		var got: Dictionary = c["into"].get(_key(to), {})
		if not got.is_empty():
			return [float(got["gal"]) < _cap(to), "Yeast keg %d is full." % to.keg_id]
		return [to.can_receive(), "Yeast keg %d isn't empty and clean, so nothing went in." % to.keg_id]
	return [to.beer_fill_fraction() <= 0.0, "%s holds beer, which pushed back." % HeaderRouter.display_name(to)]

## The ways out through the open valves: [{"part", "to" (null = the drain or the floor)}], and
## in `from` every part it reaches with the one before it.
static func _exits(s: Dictionary, tank: FermentorTank, c: Dictionary, from: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var order: Array[ConnectablePart] = []
	for p in _starts(tank):
		if p.allows_flow() and not HardPipe.being_cleaned(p):
			from[p] = null
			order.append(p)
	var i := 0
	while i < order.size():
		var p := order[i]
		i += 1
		for n in HardPipe.neighbours(p):
			if not from.has(n) and n.allows_flow() and not HardPipe.being_cleaned(n):
				from[n] = p
				order.append(n)
		var ends: Array[Node] = _hose_ends(p).filter(func(e: Node) -> bool: return e != tank)
		if HardPipe.tank_on(p) != null and HardPipe.tank_on(p) != tank:
			ends.append(HardPipe.tank_on(p))
		if p is KegCoupler:
			if is_instance_valid(p.attached_keg):
				ends.append(p.attached_keg)
			elif ends.is_empty():
				continue                       # a coupler with no keg on it stays shut
		for e in ends:
			if e is ConnectablePart:
				if not from.has(e) and e.allows_flow() and not HardPipe.being_cleaned(e):
					from[e] = p
					order.append(e)
			elif e is YeastKeg or e is FermentorTank:
				var takes := _takes(e, c)
				if takes[0]:
					out.append({"part": p, "to": e})
				else:
					ControlPanel.note(s, takes[1])
			elif e.has_method("beer_fill_fraction") and e.beer_fill_fraction() > 0.0:
				ControlPanel.note(s, "%s holds beer, which pushed back." % HeaderRouter.display_name(e))
			elif not e is BeerKeg:
				out.append({"part": p, "to": null})
		if ends.is_empty() and HardPipe._ways_out(p) > (1 if from[p] == null else 0):
			out.append({"part": p, "to": null})
	return out

# ─── Running ─────────────────────────────────────────────────────────────────

## Runs the cone of the tank a card named (`ref`) for `minutes`.
static func flow(s: Dictionary, ref: String, minutes: float) -> void:
	if ref == "":
		return
	var tank := ControlPanel.meter_on(ref) as FermentorTank
	if tank == null or NO_BEER.has(tank.state) or tank.batch_data.is_empty():
		ControlPanel.note(s, "There's nothing in that tank to run out.")
		return
	var v := HeaderRouter.default_valve(tank)
	if v != null and not v.is_open:
		ControlPanel.note(s, "%s's own valve is shut. Open it by hand." % HeaderRouter.display_name(tank))
		return
	var c := cone(tank)
	var from := {}
	var exits := _exits(s, tank, c, from)
	if exits.is_empty():
		ControlPanel.note(s, "%s's cone had no open way out." % HeaderRouter.display_name(tank))
		return
	if not settled(tank):
		ControlPanel.note(s, "The yeast in %s hasn't settled yet, so there's only trub in the cone. Cool it first." % HeaderRouter.display_name(tank))
	# the parts on the way to a way out, the far ones first
	var wet := {}
	for e in exits:
		var p: ConnectablePart = e["part"]
		while p != null:
			wet[p] = true
			p = from[p]
	var order: Array = from.keys().filter(func(p: ConnectablePart) -> bool: return wet.has(p))
	order.reverse()
	for p: ConnectablePart in order:
		if p.welded and not c["through"].any(func(id: Variant) -> bool: return int(id) == p.part_id):
			c["dirty"] = c["dirty"] or HardPipe.is_dirty(p)
			c["through"].append(p.part_id)
			p.soil = true
			p.clean_at = 0.0
	var m := _rules(tank)
	var full := m._total_cone_pints / 8.0
	var todo := full / EMPTY_MIN * minutes
	var gone := 0.0
	while todo > 0.0001 and not exits.is_empty():
		var g := minf(SLUG_GAL, todo)
		todo -= g
		gone += g
		for e in exits:
			_arrive(c, e, g / exits.size())
		exits = exits.filter(func(e: Dictionary) -> bool: return e["to"] == null or _takes(e["to"], c)[0])
		var next := _layer(tank, m)
		for p: ConnectablePart in order:
			var id := str(p.part_id)
			c["acc"][id] = float(c["acc"].get(id, 0.0)) + g
			var room := maxf(p.flow_volume_gal(), 0.01)
			if c["acc"][id] >= room:
				c["acc"][id] = fmod(c["acc"][id], room)
				p.holds = (from[p].holds as Dictionary).duplicate() if from[p] != null else next.duplicate()
		if next["what"] == "beer":
			c["beer"] = float(c["beer"]) + g
			tank.current_bbl = maxf(tank.current_bbl - g / 31.0, 0.0)
			tank.batch_data["current_bbl"] = tank.current_bbl
			if tank.current_bbl <= 0.0:
				break
		else:
			c["out"] = float(c["out"]) + g
	m.free()
	var pipe: Array[ConnectablePart] = []
	pipe.assign(order)
	PipeMeters.flowed(pipe, gone)
	if tank.current_bbl <= 0.0:
		ControlPanel.note(s, "%s ran empty. All its beer is gone." % HeaderRouter.display_name(tank))
		settle(s, ref)
		tank.state = FermentorTank.FermentorState.CLEANING
		tank.batch_data["fermentation_phase"] = "Transferred"

## `gal` of what stands in the last part come out of it.
static func _arrive(c: Dictionary, e: Dictionary, gal: float) -> void:
	var holds: Dictionary = e["part"].holds
	if holds.is_empty():
		return                                 # air
	var good := gal * float(holds.get("good", 0.0))
	var to: Node = e["to"]
	if to == null:
		c["lost"] = float(c["lost"]) + good
		return
	if to is YeastKeg and not c["into"].has(_key(to)):
		to.begin_receiving()
	var got: Dictionary = c["into"].get_or_add(_key(to), {"gal": 0.0, "good": 0.0, "trub": 0.0})
	got["gal"] = float(got["gal"]) + gal
	got["good"] = float(got["good"]) + good
	got["trub"] = float(got["trub"]) + gal * float(holds.get("trub", 0.0))

## Whether a keg this cone runs into is full.
static func keg_full(ref: String) -> bool:
	var tank := ControlPanel.meter_on(ref) as FermentorTank
	if tank == null or not tank.batch_data.has("cone"):
		return false
	var into: Dictionary = cone(tank)["into"]
	return into.keys().any(func(k: String) -> bool:
		var to := _receiver(k)
		return to is YeastKeg and float(into[k]["gal"]) >= _cap(to))

static func _receiver(key: String) -> Node:
	for to: Node in _root().get_tree().get_nodes_in_group("yeast_kegs" if key[0] == "k" else "fermentor_tanks"):
		if _key(to) == key:
			return to
	return null

## The cone is shut again: what went into kegs is a harvest, and the log says how it went.
static func settle(s: Dictionary, ref: String) -> void:
	var tank := ControlPanel.meter_on(ref) as FermentorTank if ref != "" else null
	if tank == null or not tank.batch_data.has("cone"):
		return
	var c := cone(tank)
	var name := HeaderRouter.display_name(tank)
	var m := _rules(tank)
	for key: String in c["into"]:
		var to := _receiver(key)
		if to != null:
			_harvest(s, tank, to, c["into"][key], m, c["dirty"])
	if float(c["lost"]) * 8.0 >= LEAST_GOOD:
		ControlPanel.note(s, "%.0f pints of good yeast from %s went down the drain." % [float(c["lost"]) * 8.0, name])
	if float(c["beer"]) >= 0.1:
		ControlPanel.note(s, "%.1f gal of beer left %s with it." % [c["beer"], name])
	if settled(tank) and progress(tank) >= m._good_end:
		tank.yeast_already_harvested = true    # the cone is clear
	m.free()
	tank.batch_data["cone"] = {"bbl": c["bbl"], "out": c["out"]}

static func _harvest(s: Dictionary, tank: FermentorTank, to: Node, got: Dictionary, m: WasteOutMinigame, dirty: bool) -> void:
	var where := "yeast keg %d" % to.keg_id if to is YeastKeg else HeaderRouter.display_name(to)
	var pints := float(got["gal"]) * 8.0
	var good := float(got["good"]) * 8.0
	if good < LEAST_GOOD:
		ControlPanel.note(s, "Nothing worth keeping went into %s. It was poured out." % where)
		if to is YeastKeg:
			to.clean()
			to.is_clean = false
			to._update_visual()
		return
	var trub := float(got["trub"]) * 8.0 / pints
	var capture := clampf(good / maxf(m._available_good_pints(), 0.001), 0.0, 1.0)
	var hands: FermentorInteraction = tank.find_children("*", "FermentorInteraction", false, false)[0]
	var batch: YeastBatch = hands.store_harvest(YeastBatch.HarvestMethod.VESSEL if to is YeastKeg else YeastBatch.HarvestMethod.CONE_TO_CONE, to, {
			"harvested_pints": pints, "contamination": trub, "capture_efficiency": good / pints, "good_capture": capture,
			"good_zone_scale": m._good_zone_scale(), "grade": m._grade_for(capture, trub), "mode": "panel"})
	batch.contaminated = dirty and randf() < HardPipe.DIRTY_RISK
	ControlPanel.note(s, "%.0f pints of %s went into %s (%s)." % [pints, batch.yeast_name, where, m._grade_for(capture, trub).to_lower()])
	if trub > 0.05:
		ControlPanel.note(s, "%d%% of that was trub. Send it to the drain until the good yeast comes." % roundi(trub * 100.0))
	if dirty:
		ControlPanel.note(s, "The yeast went through dirty pipe and may have picked something up.")
	if tank.get_harvest_readiness()["cell_mult"] < 0.6:
		ControlPanel.note(s, "There are few living cells in it. Two or three days into the yeast cool is best.")
