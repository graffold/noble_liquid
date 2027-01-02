# panel_filter.gd — filtering by a control panel's program (ControlPanel), from a fermentor
# through a filter into a bright tank.
#
# The filters and their runs (DEFilterRun, CentrifugeRun, CrossFlowRun) do the filtering, as they
# do by hand. Here they go by the panel's clock, and the beer finds its own way: it comes from
# whatever fermentor the open valves join to the filter's inlet, and goes wherever they let it
# from the outlet. What stood in the pipe and the filter (water, mostly) comes out first, so
# a program sends that to the drain and turns to the tank when the beer gets there.
#
# It's all in the panel's run["filter"]: which filter, its set-up, and what went where.
class_name PanelFilter

const KINDS := {"de_filters": "DE filter", "centrifuges": "Centrifuge", "cross_flow_filters": "Cross flow filter"}
const SLUG_GAL := 0.2
const DOSE := 0.2
const WATER_TOLD := 1.0        # gallons of water in the beer worth a line in the log

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

# ─── Filters ─────────────────────────────────────────────────────────────────

static func _kind(filter: Node) -> String:
	for k: String in KINDS:
		if filter.is_in_group(k):
			return k
	return ""

static func ref(filter: Node) -> String:
	return "%s%d" % [_kind(filter), filter.filter_id]

static func all() -> Array[Node]:
	return _root().get_tree().get_nodes_in_group("filters").filter(func(f: Node) -> bool: return _kind(f) != "")

static func refs() -> Array[String]:
	var out: Array[String] = []
	for f in all():
		out.append(ref(f))
	return out

static func find(which: String) -> Node:
	for f in all():
		if ref(f) == which:
			return f
	return null

static func title(filter: Node) -> String:
	return "%s %d" % [KINDS[_kind(filter)], filter.filter_id]

## The pressure gauge on a DE filter, 0 … 1 of what it can take.
static func pressure(filter: Node) -> float:
	return filter.run.get_pressure_percent() if filter is DEFilter else NAN

static func _running(filter: Node) -> bool:
	return filter.state == filter.FilterState.RUNNING

static func _blown(filter: Node) -> bool:
	return filter is DEFilter and filter.state == DEFilter.FilterState.BLOWOUT

# ─── What the cards do ───────────────────────────────────────────────────────

static func _job(s: Dictionary) -> Dictionary:
	return (s["run"] as Dictionary).get_or_add("filter", {"ref": "", "on": false, "speed": -1, "part": 0.0, "ran": false, "tank": "",
			"hold": [], "acc": {}, "into": {}, "lost": 0.0, "through": [], "pushed": false})

static func start(s: Dictionary, which: String) -> void:
	var f := _job(s)
	if f["ref"] != which:
		settle(s)
		var speed: int = f["speed"]
		s["run"].erase("filter")
		f = _job(s)
		f["speed"] = speed
	f["ref"] = which
	f["on"] = true

static func set_speed(s: Dictionary, pct: int) -> void:
	var f := _job(s)
	f["speed"] = pct
	var filter := find(f["ref"])
	if filter != null and f["tank"] != "":
		_apply_speed(s, filter, pct)

static func _apply_speed(s: Dictionary, filter: Node, pct: int) -> void:
	if filter is DEFilter:
		filter.set_flow_speed(pct / 100.0)
	elif filter is Centrifuge:
		filter.set_rpm(roundi(lerpf(filter.filter_spec.min_rpm, filter.filter_spec.max_rpm, pct / 100.0)))
	else:
		ControlPanel.note(s, "A cross flow filter has only the one speed.")

static func dose(s: Dictionary) -> void:
	var filter := find(_job(s)["ref"])
	if filter is DEFilter and _running(filter):
		filter.add_de_dose(DOSE)
	else:
		ControlPanel.note(s, "No DE filter was running to dose.")

static func done(s: Dictionary) -> bool:
	var f := _job(s)
	var filter := find(f["ref"])
	return filter != null and f["ran"] and not _running(filter) and not _blown(filter)

# ─── The way in and the way out ──────────────────────────────────────────────

## Follows the open valves from one side of the filter. {"from": part → the part before it (null =
## the filter), "order": those parts, nearest first, "ends": [[what it's joined to, by which
## part]], "open": parts with an open end}
static func _trace(filter: Node, valve_name: String) -> Dictionary:
	var out := {"from": {}, "order": [], "ends": [], "open": []}
	var valve := filter.get_node_or_null(valve_name)
	var other := filter.get_node_or_null("OutletValve" if valve_name == "InletValve" else "InletValve")
	if valve == null or other == null:
		return out
	var add := func(p: ConnectablePart, before: ConnectablePart) -> void:
		if not out["from"].has(p) and p.allows_flow() and not HardPipe.being_cleaned(p):
			out["from"][p] = before
			out["order"].append(p)
	for h: Node in _root().get_tree().get_nodes_in_group("ground_hoses"):
		if h.is_queued_for_deletion():
			continue
		for side: Array in [["source_valve", "target_owner", "target_valve"], ["target_valve", "source_owner", "source_valve"]]:
			var far: Variant = h.get(side[1])
			if h.get(side[0]) == valve and is_instance_valid(far):
				var tv: Variant = h.get(side[2])
				var end := SwingPanel.resolve_endpoint(far, tv.valve_id if is_instance_valid(tv) else "")
				if end is ConnectablePart:
					add.call(end, null)
				else:
					out["ends"].append([end, null])
	for p in ControlPanel.parts():
		if HardPipe.tank_on(p) == filter and p.global_position.distance_to(valve.global_position) < p.global_position.distance_to(other.global_position):
			add.call(p, null)
	follow(out, filter)
	return out

## Goes on from the parts in out["order"] as far as the open valves let it. `skip` is where it
## came from.
static func follow(out: Dictionary, skip: Node) -> void:
	var add := func(p: ConnectablePart, before: ConnectablePart) -> void:
		if not out["from"].has(p) and p.allows_flow() and not HardPipe.being_cleaned(p):
			out["from"][p] = before
			out["order"].append(p)
	var i := 0
	while i < out["order"].size():
		var p: ConnectablePart = out["order"][i]
		i += 1
		for n in HardPipe.neighbours(p):
			add.call(n, p)
		var ends := PanelYeast._hose_ends(p)
		if HardPipe.tank_on(p) != null:
			ends.append(HardPipe.tank_on(p))
		for e in ends:
			if e is ConnectablePart:
				add.call(e, p)
			elif e != skip:
				out["ends"].append([e, p])
		if ends.is_empty() and not p is KegCoupler and HardPipe._ways_out(p) > 0:
			out["open"].append(p)

## The fermentors with beer that the inlet is open to: [[tank, by which part]].
static func sources(way: Dictionary) -> Array:
	return way["ends"].filter(func(e: Array) -> bool:
		return e[0] is FermentorTank and e[0].beer_fill_fraction() > 0.0 and own_valve_open(e[0]))

static func own_valve_open(tank: Node) -> bool:
	var v := HeaderRouter.default_valve(tank)
	return v == null or v.is_open

## The ways out of the filter: [[bright tank, or null for the drain or the floor, by which part]].
static func _exits(s: Dictionary, f: Dictionary, way: Dictionary, data: Dictionary) -> Array:
	var out: Array = way["open"].map(func(p: ConnectablePart) -> Array: return [null, p])
	for e: Array in way["ends"]:
		if not e[0] is BrightTank:
			if e[0].has_method("beer_fill_fraction") and e[0].beer_fill_fraction() <= 0.0:
				out.append([null, e[1]])       # an empty fermentor: it's no use to anyone there
			continue
		if f["into"].has(str(e[0].tank_id)) or e[0].can_take_filter_run(data):
			out.append(e)
		else:
			ControlPanel.note(s, "%s holds other beer or is being cleaned, so nothing went in." % HeaderRouter.display_name(e[0]))
	return out

# ─── Running ─────────────────────────────────────────────────────────────────

static func flow(s: Dictionary, minutes: float) -> void:
	if not s["run"].has("filter") or not s["run"]["filter"]["on"]:
		return
	var f: Dictionary = s["run"]["filter"]
	f["part"] = float(f["part"]) + minutes
	while float(f["part"]) >= 1.0:
		f["part"] = float(f["part"]) - 1.0
		_minute(s, f)

static func _minute(s: Dictionary, f: Dictionary) -> void:
	var filter := find(f["ref"])
	if filter == null:
		ControlPanel.note(s, "That filter isn't there any more.")
		return
	if f["tank"] != "" and not f["ran"] and not _running(filter) and not _blown(filter):
		f["tank"] = ""                         # the brewery was left while it ran: it starts again
	if _running(filter) and f["tank"] == "":
		ControlPanel.note(s, "%s is already being run by hand." % title(filter))
		return
	if f["ran"] or _blown(filter):
		return
	var into := _trace(filter, "InletValve")
	var away := _trace(filter, "OutletValve")
	var sources := sources(into)
	if f["tank"] == "" and not _begin(s, f, filter, sources):
		return
	filter.run.set_process(false)              # it goes by the panel's clock
	sources = sources.filter(func(e: Array) -> bool: return ControlPanel._tank_key(e[0]) == f["tank"])
	if sources.is_empty():
		ControlPanel.note(s, "%s pulled on a shut valve. Open the way from the fermentor." % title(filter))
		_wear(filter)
		return
	var tank: FermentorTank = sources[0][0]
	var exits := _exits(s, f, away, filter.source_batch_data)
	if exits.is_empty():
		ControlPanel.note(s, "%s pushed with every way out shut." % title(filter))
		_wear(filter)
		return
	for e in exits:
		if e[0] != null:
			if not f["into"].has(str(e[0].tank_id)):
				e[0].begin_filter_run(filter.source_batch_data.duplicate(true), filter.get_filter_type(), tank.current_bbl)
				f["into"][str(e[0].tank_id)] = {"beer": 0.0, "water": 0.0}
			filter._target_bbt = e[0]
	var line := _line(into, sources[0][1])
	var had := tank.current_bbl
	filter.run._on_minute_tick()
	var gal := (had - tank.current_bbl) * 31.0
	if not into["open"].is_empty():            # an open end on the way in lets as much run out
		f["lost"] = float(f["lost"]) + tank.drain_bbl(gal / 31.0) * 31.0
		ControlPanel.note(s, "The pipe into %s was open at another end, and beer ran out there." % title(filter))
	_push(f, filter, line, away, exits, gal, _beer(tank))
	_expect(f, line, away, exits, tank)
	if _blown(filter):
		var lost: float = tank.drain_bbl(filter.filter_spec.total_beer_loss_bbl) * 31.0
		f["lost"] = float(f["lost"]) + lost
		ControlPanel.note(s, "%s blew out, and %.0f gal was lost. Dose DE before the pressure gets there, or run it slower. Clean it out by hand, and the program goes on." % [title(filter), lost])
	elif not _running(filter):
		f["ran"] = true

static func _begin(s: Dictionary, f: Dictionary, filter: Node, sources: Array) -> bool:
	if sources.is_empty():
		ControlPanel.note(s, "No fermentor with beer was open to %s." % title(filter))
		return false
	var tank: FermentorTank = sources[0][0]
	if sources.any(func(e: Array) -> bool: return e[0] != tank):
		ControlPanel.note(s, "More than one fermentor was open to %s. It drew from %s." % [title(filter), HeaderRouter.display_name(tank)])
	if tank.state != FermentorTank.FermentorState.READY:
		ControlPanel.note(s, "%s isn't ready to filter. Let it finish conditioning." % HeaderRouter.display_name(tank))
		return false
	if filter.has_method("pump_failed") and filter.pump_failed():
		ControlPanel.note(s, "The pump on %s has failed. Service it at the filter." % title(filter))
		return false
	if filter.filter_spec == null:
		return false
	var again: bool = tank.batch_data.get("filter_begun", false)
	var clean: bool = filter.is_clean
	if not again and not clean:
		ControlPanel.note(s, "%s hadn't been cleaned. The beer may pick something up from it." % title(filter))
		tank._catch_from_pipe()
	var line := _line(_trace(filter, "InletValve"), sources[0][1])
	for p: ConnectablePart in line:
		if not again and HardPipe.is_dirty(p):
			ControlPanel.note(s, "The beer went through dirty pipe and may have picked something up.")
			tank._catch_from_pipe()
			break
	var beer := tank.transfer_to_filter(true)
	if beer.is_empty():
		return false
	filter.state = filter.FilterState.IDLE
	filter.start_filtering(beer["batch_data"], beer["turbidity_factors"], tank, null, 0.0)
	f["tank"] = ControlPanel._tank_key(tank)
	f["hold"] = [[PipeMeters.fluid("water", PipeMeters.ROOM_F) if clean else {}, _room(filter)]]
	if int(f["speed"]) >= 0:
		_apply_speed(s, filter, int(f["speed"]))
	return true

static func _beer(tank: FermentorTank) -> Dictionary:
	return PipeMeters.fluid("beer", tank.current_temp_f, tank.cloudiness())

## The parts from the tank to the filter, tank end first.
static func _line(into: Dictionary, last: ConnectablePart) -> Array[ConnectablePart]:
	var out: Array[ConnectablePart] = []
	while last != null:
		out.append(last)
		last = into["from"][last]
	return out

## The parts on the way to the exits, the far ones first.
static func _wet(away: Dictionary, exits: Array) -> Array:
	var wet := {}
	for e in exits:
		var p: ConnectablePart = e[1]
		while p != null:
			wet[p] = true
			p = away["from"][p]
	var order: Array = away["order"].filter(func(p: ConnectablePart) -> bool: return wet.has(p))
	order.reverse()
	return order

static func _room(filter: Node) -> float:
	return maxf(filter.filter_spec.total_beer_loss_bbl * 31.0, 0.5)

## What the filter holds is a queue, [[what, gallons], …], the next to come out first. `g` of
## `what` goes in at the back.
static func _through(f: Dictionary, what: Dictionary, g: float) -> void:
	var hold: Array = f["hold"]
	if not hold.is_empty() and hold[-1][0] == what:
		hold[-1][1] = float(hold[-1][1]) + g
	else:
		hold.append([what, g])
	var out := g
	while out > 0.0 and hold.size() > 1 and float(hold[0][1]) <= out:
		out -= float(hold[0][1])
		hold.remove_at(0)
	hold[0][1] = float(hold[0][1]) - out

static func _next_out(f: Dictionary) -> Dictionary:
	return f["hold"][0][0] if not f["hold"].is_empty() else {}

## `gal` of `what` goes in at the tank's end, and as much comes out at the exits.
static func _push(f: Dictionary, filter: Node, line: Array[ConnectablePart], away: Dictionary, exits: Array, gal: float, what: Dictionary) -> void:
	var wet := _wet(away, exits)
	for p: ConnectablePart in line + wet:
		if p.welded:
			p.soil = true
			p.clean_at = 0.0
	var clear := 1.0 - FilteringSystem.get_effective_clarity(filter.get_filter_type(), filter.run._build_run_data())
	var moved := func(id: String, room: float, g: float) -> bool:
		f["acc"][id] = float(f["acc"].get(id, 0.0)) + g
		if f["acc"][id] < room:
			return false
		f["acc"][id] = fmod(f["acc"][id], room)
		return true
	var todo := gal
	while todo > 0.0001:
		var g := minf(SLUG_GAL, todo)
		todo -= g
		for e in exits:
			_arrive(f, e[0], e[1].holds if e[1] != null else _next_out(f), g / exits.size())
		for p: ConnectablePart in wet:
			if moved.call(str(p.part_id), maxf(p.flow_volume_gal(), 0.01), g):
				var before: ConnectablePart = away["from"][p]
				p.holds = (before.holds if before != null else _next_out(f)).duplicate()
		var enters: Dictionary = (line[-1].holds if not line.is_empty() else what).duplicate()
		if enters.get("what", "") == "beer":
			enters["cloudy"] = float(enters["cloudy"]) * clear
		_through(f, enters, g)
		for i in range(line.size() - 1, -1, -1):
			if moved.call(str(line[i].part_id), maxf(line[i].flow_volume_gal(), 0.01), g):
				line[i].holds = (line[i - 1].holds if i > 0 else what).duplicate()
	var all_parts: Array[ConnectablePart] = []
	all_parts.assign(line + wet)
	PipeMeters.flowed(all_parts, gal)

static func _arrive(f: Dictionary, to: BrightTank, holds: Dictionary, gal: float) -> void:
	if holds.is_empty():
		return                                 # air
	var beer: bool = holds["what"] == "beer"
	if to == null:
		if beer:
			f["lost"] = float(f["lost"]) + gal
		return
	var room := (to.capacity_bbl * to.PINTS_PER_BBL - to.pints_remaining) / 8.0
	var got: Dictionary = f["into"][str(to.tank_id)]
	var key := "beer" if beer else "water"
	got[key] = float(got[key]) + minf(gal, room)
	to.pints_remaining += minf(gal, room) * 8.0
	if beer and gal > room:
		f["lost"] = float(f["lost"]) + gal - room

## Beer still in the pipe and the filter.
static func _line_beer(f: Dictionary, parts: Array) -> float:
	var gal := 0.0
	for h: Array in f["hold"]:
		if h[0].get("what", "") == "beer":
			gal += float(h[1])
	for p: ConnectablePart in parts:
		if p.holds.get("what", "") == "beer":
			gal += p.flow_volume_gal()
	return gal

## A tank being filled shows how full it will be.
static func _expect(f: Dictionary, line: Array[ConnectablePart], away: Dictionary, exits: Array, tank: FermentorTank) -> void:
	var bbts := exits.filter(func(e: Array) -> bool: return e[0] != null)
	for e in bbts:
		var to: BrightTank = e[0]
		to.pints_total = minf(to.pints_remaining + (tank.current_bbl * 31.0 + _line_beer(f, line + _wet(away, exits))) * 8.0 / bbts.size(),
				to.capacity_bbl * to.PINTS_PER_BBL)

static func _wear(filter: Node) -> void:
	if filter.has_method("pump_id"):
		_root().get_node("PumpState").add_use_wear(filter.pump_id(), 0.02, filter.global_position)

## Gas behind the last of the beer: what's left in the fermentor, the pipe and the filter goes out
## the way the valves stand now.
static func push_out(s: Dictionary) -> void:
	var f := _job(s)
	var filter := find(f["ref"])
	if filter == null or f["tank"] == "" or _blown(filter):
		ControlPanel.note(s, "There was nothing in a filter to push out.")
		return
	var tank: FermentorTank = ControlPanel.meter_on(f["tank"])
	var into := _trace(filter, "InletValve")
	var away := _trace(filter, "OutletValve")
	var exits := _exits(s, f, away, filter.source_batch_data).filter(func(e: Array) -> bool: return e[0] == null or f["into"].has(str(e[0].tank_id)))
	var sources := sources(into).filter(func(e: Array) -> bool: return e[0] == tank)
	if exits.is_empty():
		ControlPanel.note(s, "%s couldn't be pushed out: every way out was shut." % title(filter))
		return
	if _running(filter):
		filter.run._complete_run()
	f["ran"] = true
	var line: Array[ConnectablePart] = []
	if sources.is_empty():
		ControlPanel.note(s, "The way from the fermentor was shut, so what was left in it stayed there.")
	else:
		line = _line(into, sources[0][1])
		_push(f, filter, line, away, exits, tank.current_bbl * 31.0, _beer(tank))
		tank.drain_bbl(999.0)
	var wet := _wet(away, exits)
	var full := _room(filter)
	for p: ConnectablePart in line + wet:
		full += maxf(p.flow_volume_gal(), 0.01)
	_push(f, filter, line, away, exits, full, {})
	for p: ConnectablePart in line + wet:
		p.holds = {}
	f["hold"] = []
	f["pushed"] = true
	filter.state = filter.FilterState.IDLE
	filter.is_clean = false
	filter._source_fv = null
	filter._target_bbt = null

## The filter is off. The log says what went where.
static func settle(s: Dictionary) -> void:
	if not s["run"].has("filter"):
		return
	var f: Dictionary = s["run"]["filter"]
	s["run"].erase("filter")
	var filter := find(f["ref"])
	if f["tank"] == "" or filter == null:
		return
	var tank: FermentorTank = ControlPanel.meter_on(f["tank"])
	var left := 0.0
	if tank != null and tank.state == FermentorTank.FermentorState.FILTERING:
		left = tank.current_bbl * 31.0
	if _running(filter) or _blown(filter):     # shut off part way: the rest can be filtered later
		filter.run.state = 0
		filter.run.set_process(false)
		filter.state = filter.FilterState.IDLE
		if left > 0.0:
			tank.state = FermentorTank.FermentorState.READY
			tank.batch_data["status"] = "Ready"
			tank.batch_data["fermentation_phase"] = "Ready"
			ControlPanel.note(s, "It was shut off with %.0f gal still in %s." % [left, HeaderRouter.display_name(tank)])
	elif left > 0.5:
		ControlPanel.note(s, "%.0f gal is still in %s and the line. Push the filter out to get it." % [left, HeaderRouter.display_name(tank)])
	for to: Node in _root().get_tree().get_nodes_in_group("bright_tanks"):
		if not f["into"].has(str(to.tank_id)):
			continue
		var got: Dictionary = f["into"][str(to.tank_id)]
		var water := float(got["water"])
		var all_in := water + float(got["beer"])
		if all_in <= 0.0:
			continue
		if left <= 0.5 or f["pushed"] or filter.state == filter.FilterState.IDLE:
			to.pints_total = to.pints_remaining
		ControlPanel.note(s, "%.0f gal went into %s, %.0f%% cloudy." % [all_in, HeaderRouter.display_name(to), float(to.batch_data.get("post_filter_turbidity", 0.0)) * 100.0])
		to.batch_data["actual_abv"] = float(to.batch_data.get("actual_abv", 0.0)) * (1.0 - water / maxf(to.pints_remaining / 8.0, all_in))
		if water > WATER_TOLD:
			ControlPanel.note(s, "%.1f gal of that was water from the pipe and the filter, so the beer is thinner. Send it to the drain until the beer comes." % water)
	if float(f["lost"]) > 0.1:
		ControlPanel.note(s, "%.1f gal of beer was lost." % f["lost"])
