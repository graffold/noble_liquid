# tank_automation.gd — Autoload "TankAutomation".
#
# Keeps every self-filling tank running, and shares out the cleaning pathways, on the game clock, whichever room the player is in.
# The tanks live in FixtureMover.gear (their state is the fifth thing in the entry), so
# there is nothing to save here.
extends Node

## A longer jump than this (sleeping) counts as this many game minutes: plenty for any
## tank to settle.
const MAX_CATCH_UP := 180.0

## Tanks that share a pathway swap over no more often than this (game minutes) in a long jump.
const TURN := 10.0

var _last_min := -1.0

func _process(_delta: float) -> void:
	var tm := get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	var now: float = tm.total_day_count() * 1440.0 + tm.minute_of_day
	var passed := now - _last_min
	var first := _last_min < 0.0
	var from := _last_min
	_last_min = now
	if first or passed <= 0.0:                # just started, or another save was loaded
		return
	_count_cleans(from, now)
	HardPipe.finish_cleans()
	run_panels()
	grow_yeast(now)
	passed = minf(passed, MAX_CATCH_UP)
	while passed > 0.0:
		share_out()
		count_mixing(minf(passed, TURN))
		for g: Array in get_node("/root/FixtureMover").gear:
			if _is_tank(g):
				run(g, minf(passed, TURN))
		passed -= TURN

## The yeast prop tanks. Yeast grows at night too, so they get every minute of it.
func grow_yeast(now: float) -> void:
	for g: Array in get_node("/root/FixtureMover").gear:
		if g.size() > 4 and PropTank.is_prop(g[4]):
			PropTank.catch_up(g[4], now)

## A water or chemical tank, or a cleaning pathway.
static func _is_tank(g: Array) -> bool:
	return g.size() > 4 and not ControlPanel.is_panel(g[4]) and not PropTank.is_prop(g[4])

## The control panels work while the brewery is there. They catch up when the player is back.
func run_panels() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.get_node_or_null("World/Brewery") == null:
		return
	for g: Array in get_node("/root/FixtureMover").gear:
		if g.size() > 4 and ControlPanel.is_panel(g[4]):
			ControlPanel.catch_up(g[4])

## Runs one tank (its gear entry) for `minutes`, and leaves a puddle if it overflows.
func run(g: Array, minutes: float) -> void:
	var s: Dictionary = g[4]
	if CipPathway.is_path(s):
		return
	var spilled: bool
	if ChemTank.is_chem(s):
		var cs := get_node("/root/CipSupplies")
		var left: float = cs.stock_oz(s["chem"])
		var did := ChemTank.step(s, minutes, _source_for(s), left)
		spilled = did["spilled"]
		if s["chem"] == "caustic":
			cs.consume_caustic(did["used"])
		else:
			cs.consume_acid(did["used"])
	else:
		spilled = LevelControl.step(s, minutes)
	if spilled:
		_puddle(Vector2(float(g[1]), float(g[2])), ChemTank.tank_name(s))

## The water tank a caustic or acid tank fills from ({} = straight off the supply).
func _source_for(s: Dictionary) -> Dictionary:
	s["starved"] = false
	if s["source"] == "supply":
		return {}
	var from := {}
	if clean_on(s["path"]) == "":
		from = _fullest(func(w: Dictionary) -> bool: return not ChemTank.is_chem(w) and w.get("cold", false) == (s["source"] == "cold") and w.get("path", 1) == s["path"])
	s["starved"] = s["open"] and from.is_empty()
	return ChemTank.NO_TANK if from.is_empty() else from

# ─── Pathways ────────────────────────────────────────────────────────────────

func _states() -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	for g: Array in get_node("/root/FixtureMover").gear:
		if _is_tank(g):
			all.append(g[4])
	return all

## Pathway `n`'s state ({} = nobody has built it).
func pathway(n: int) -> Dictionary:
	for s in _states():
		if CipPathway.is_path(s) and s["pathway"] == n:
			return s
	return {}

## Every pathway number in use, by a pathway or by a tank waiting for one, lowest first.
func numbers() -> Array[int]:
	var all: Array[int] = []
	for s in _states():
		var n := int(s.get("pathway", s.get("path", 0)))
		if n > 0 and not all.has(n):
			all.append(n)
	all.sort()
	return all

## Every tank piped to pathway `n`.
func tanks_on(n: int) -> Array[Dictionary]:
	return _states().filter(func(s: Dictionary) -> bool: return s.get("path", 0) == n)

## The vessel being cleaned through pathway `n` ("" = none).
func clean_on(n: int) -> String:
	var cips: Dictionary = get_node("/root/CipSupplies").active_cips
	for id in cips:
		if int(cips[id].get("path", 0)) == n:
			return str(cips[id].get("name", "a tank"))
	return ""

## What pathway `n` is doing, in words ("" = nothing).
func job_on(n: int) -> String:
	var clean := clean_on(n)
	if clean != "":
		return "cleaning %s" % clean
	for s in tanks_on(n):
		if ChemTank.is_chem(s) and ChemTank.loop_runs(s) and ChemTank.wants_loop(s):
			return "mixing the %s" % ChemTank.tank_name(s)
	return ""

## Gallons a minute going past `what` ("round", "out" or "back") on pathway `n` right now.
func flow_rate(n: int, what: String) -> float:
	if what == "round":
		return loop_gpm(n) if tanks_on(n).any(func(s: Dictionary) -> bool: return ChemTank.is_chem(s) and ChemTank.loop_runs(s)) else 0.0
	var gpm := 0.0
	for c: Dictionary in _cleans_running(n):
		if what == "back" and c.get("one_way", false):
			continue
		gpm += float(c.get("gpm", 0.0))
	return gpm

## How fast pathway `n`'s pump sends a tank round its bypass.
func loop_gpm(n: int) -> float:
	return minf(ChemTank.LOOP_GPM, CipPump.of(pathway(n))["gpm"])

func _cleans_running(n: int) -> Array:
	return get_node("/root/CipSupplies").active_cips.values().filter(func(c: Dictionary) -> bool:
		return int(c.get("path", 0)) == n and str(c.get("phase", "")).ends_with("_running"))

## The flow meters count what went round / what the cleans pumped, however far the clock jumped.
func count_mixing(minutes: float) -> void:
	for n in numbers():
		CipPathway.flowed(pathway(n), "round", flow_rate(n, "round") * minutes)

func _count_cleans(from: float, to: float) -> void:
	for n in numbers():
		for c: Dictionary in _cleans_running(n):
			var minutes := maxf(minf(to, float(c["end_gm"])) - maxf(from, float(c["start_gm"])), 0.0)
			for pipe: String in CipPathway.PIPES:
				if pipe == "back" and c.get("one_way", false):
					continue
				CipPathway.flowed(pathway(n), pipe, float(c.get("gpm", 0.0)) * minutes)

## Gives each pathway's bypass to one tank: whoever has it until it's done, then the next
## one with something to mix. A clean comes before them all. `first` = the tank whose menu
## is open, which goes ahead of the others.
func share_out(first: Dictionary = {}) -> void:
	for n in numbers():
		var p := pathway(n)
		var tanks := tanks_on(n).filter(func(s: Dictionary) -> bool: return ChemTank.is_chem(s))
		var clean := clean_on(n)
		for s: Dictionary in tanks:
			s["can_read"] = p.get("bypass", false) and CipPathway.has_meter(p, "conductivity", "round")
			s["can_feel"] = p.get("bypass", false) and CipPathway.has_meter(p, "temperature", "round")
		var turn := {}
		if not p.is_empty() and p["bypass"] and clean == "":
			turn = _whose_turn(tanks, first)
		var job := "cleaning %s" % clean if clean != "" else ""
		if job == "" and not turn.is_empty() and ChemTank.wants_loop(turn):
			job = "mixing the %s" % ChemTank.tank_name(turn)
		for s: Dictionary in tanks:
			var mine := is_same(s, turn)
			s["loops"] = mine
			s["loop_gpm"] = loop_gpm(n)
			s["feels"] = mine and s["can_feel"]
			var reads: Dictionary = CipPathway.meter(p, "conductivity", "round") if mine else {}
			s["meters"] = reads.get("pipe", "")
			s["busy_with"] = "" if mine else job

func _whose_turn(tanks: Array, first: Dictionary) -> Dictionary:
	var has_it := {}
	var next := {}
	for s: Dictionary in tanks:
		if is_same(s, first):
			return s
		if s["loops"]:
			has_it = s
		elif next.is_empty() and ChemTank.wants_loop(s):
			next = s
	if has_it.is_empty() or (not next.is_empty() and not ChemTank.wants_loop(has_it)):
		return next if not next.is_empty() or tanks.is_empty() else tanks[0]
	return has_it

## The pathways a new clean could use right now.
func free_pathways() -> Array[int]:
	var free: Array[int] = []
	for n in numbers():
		if not pathway(n).is_empty() and clean_on(n) == "":
			free.append(n)
	return free

## Can a clean on pathway `via` draw from this tank? The pump cart (0) hooks its own hose to
## any tank whose pathway isn't cleaning something.
func _in_reach(s: Dictionary, via: int) -> bool:
	return int(s.get("path", 1)) == via if via > 0 else clean_on(s.get("path", 1)) == ""

## The caustic (or acid) tank with the most to give ({} = none has any chemical in it).
func chem_tank(kind: String, via := 0) -> Dictionary:
	return _fullest(func(s: Dictionary) -> bool: return s.get("chem", "") == kind and float(s["oz"]) > 0.0 and _in_reach(s, via))

## The hot (or cold) water tank with the most water to give ({} = none has any).
func water_tank(cold: bool, via := 0) -> Dictionary:
	return _fullest(func(s: Dictionary) -> bool: return not ChemTank.is_chem(s) and s.get("cold", false) == cold and _in_reach(s, via))

func _fullest(fits: Callable) -> Dictionary:
	var best := {}
	var most := 0.0
	for g: Array in get_node("/root/FixtureMover").gear:
		if _is_tank(g) and not CipPathway.is_path(g[4]) and fits.call(g[4]) and LevelControl.usable(g[4]) > most:
			best = g[4]
			most = LevelControl.usable(best)
	return best

func _puddle(at: Vector2, kind: String) -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.get_node_or_null("World/Brewery") == null:
		return
	get_node("/root/MessManager").spawn(at + Vector2(0, 40), 0, 0.1, 1.2, "Water", false)
	get_node("/root/GameManager").show_toast("The %s is overflowing!" % kind, 3.0)
