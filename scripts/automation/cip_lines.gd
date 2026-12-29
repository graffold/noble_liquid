# cip_lines.gd — what joins a cleaning pathway to the vessels it cleans:
#
#   hoses      cheap. One set per pathway, on one vessel at a time; the player moves them,
#              which takes a few minutes.
#   hard pipe  dear, but always joined. It runs from the pathway or from a vessel to another
#              vessel, so vessels piped to each other are a loop: hoses on any one of them
#              reach them all.
#
# A run of pipe carries one clean at a time, whichever pathway it comes from.
# Ends are "p1" (pathway 1) and "t3" (the vessel whose CipSupplies.reg_id() is 3). Pipes are
# [end, end, price paid] in FixtureMover.cip_pipes; hoses are the pathway's "hoses" (bought)
# and "hose" (the vessel they're on).
class_name CipLines

const HOSE_MINUTES := 5.0
const PIPE_CONNECT := 150.0        # valves and clamps at the vessel
const PIPE_PER_FT := 30.0
const PX_PER_FT := 54.7 / 3.28

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

static func pipes() -> Array:
	return _root().get_node("FixtureMover").cip_pipes

static func _pathway(n: int) -> Dictionary:
	return _root().get_node("TankAutomation").pathway(n)

## The vessels that can be joined up.
static func vessels() -> Array[Node2D]:
	var all: Array[Node2D] = []
	for group in ["fermentor_tanks", "bright_tanks"]:
		for t: Node2D in _root().get_tree().get_nodes_in_group(group):
			if not t.is_queued_for_deletion():
				all.append(t)
	return all

## A vessel's end ("" = no pathway can reach it, as the foeders in the sour house).
static func end_of(tank: Node) -> String:
	if tank == null or not (tank.is_in_group("fermentor_tanks") or tank.is_in_group("bright_tanks")):
		return ""
	return "t%d" % CipSupplies.reg_id(tank)

static func vessel(end: String) -> Node2D:
	for t in vessels():
		if end_of(t) == end:
			return t
	return null

static func name_of(end: String) -> String:
	if end.begins_with("p"):
		return "the skid"
	var t := vessel(end)
	return t.get_display_name() if t else "a vessel that's gone"

## Where a run of pipe meets the floor at this end.
static func floor_spot(end: String) -> Vector2:
	if end.begins_with("p"):
		var piece := CellarGear.pathway_piece(_root().get_tree(), int(end.substr(1)))
		return piece.global_position + Vector2(-52.0 if piece.flipped else 52.0, 10.0) if piece else Vector2.INF
	var t := vessel(end)
	if t == null:
		return Vector2.INF
	var v := t.get_node_or_null("Visual") as Control
	var half := v.size.x * 0.5 if v else 20.0
	var feet: float = t.get("_feet_local_y") if t.get("_feet_local_y") != null else half
	return t.to_global(Vector2(CipArm.geometry(t)["outlet"].x, feet + half * VesselSilhouette.VIEW_DEPTH + 8.0))

## Everything on the same run of hard pipe as `end`, itself first. Another pathway on the
## run is listed, but the run doesn't go on through it.
static func run_of(end: String) -> Array[String]:
	var seen: Array[String] = [end]
	var i := 0
	while i < seen.size():
		if i == 0 or not seen[i].begins_with("p"):
			for p: Array in pipes():
				for k in 2:
					if p[k] == seen[i] and not seen.has(p[1 - k]):
						seen.append(p[1 - k])
		i += 1
	return seen

static func hose_on(n: int) -> String:
	var s := _pathway(n)
	return s.get("hose", "") if s.get("hoses", false) else ""

## The vessels pathway `n` is joined to right now.
static func reach(n: int) -> Array[String]:
	var ends := run_of("p%d" % n)
	if hose_on(n) != "":
		for e in run_of(hose_on(n)):
			if not ends.has(e):
				ends.append(e)
	return ends.filter(func(e: String) -> bool: return e.begins_with("t"))

static func reaches(n: int, end: String) -> bool:
	return end != "" and reach(n).has(end)

## The vessel another pathway is cleaning on the run `end` is on ("" = the run is free).
static func in_use(end: String, by_other_than := 0) -> String:
	var run := run_of(end)
	var cips: Dictionary = _root().get_node("CipSupplies").active_cips
	for id in cips:
		var path := int(cips[id].get("path", 0))
		if path > 0 and path != by_other_than and run.has("t%d" % int(id)):
			return str(cips[id].get("name", "a tank"))
	return ""

## Why the hoses of pathway `n` can't be moved ("" = they can).
static func hoses_stuck(n: int) -> String:
	if not _pathway(n).get("hoses", false):
		return "Pathway %d has no hoses." % n
	var clean: String = _root().get_node("TankAutomation").clean_on(n)
	return "" if clean == "" else "Pathway %d is cleaning %s." % [n, clean]

static func move_hoses(n: int, end: String) -> void:
	if hoses_stuck(n) != "" or hose_on(n) == end:
		return
	_pathway(n)["hose"] = end
	_root().get_node("TimeManager").spend_minutes(HOSE_MINUTES)

static func price(from: String, to: String) -> float:
	var gap := floor_spot(from) - floor_spot(to)
	return PIPE_CONNECT + roundf((absf(gap.x) + absf(gap.y)) / PX_PER_FT * PIPE_PER_FT / 10.0) * 10.0

## The vessel pathway `n` already reaches that's nearest `end` ("" = it reaches none).
static func nearest(n: int, end: String) -> String:
	var best := ""
	for e in reach(n):
		if e != end and vessel(e) != null and (best == "" or price(e, end) < price(best, end)):
			best = e
	return best

static func lay(from: String, to: String) -> bool:
	var cost := price(from, to)
	var em := _root().get_node("EconomyManager")
	if from == to or run_of(from).has(to) or not em.can_afford(cost):
		return false
	em.spend_money(cost)
	pipes().append([from, to, cost])
	return true

## Takes up the pipes into `end`, for the full price.
static func take_up(end: String) -> void:
	_refund(func(p: Array) -> bool: return p[0] == end or p[1] == end)

## Pipes to vessels that have been sold (only when the brewery and its vessels are loaded).
static func tidy() -> void:
	_refund(func(p: Array) -> bool:
		return [p[0], p[1]].any(func(e: String) -> bool: return floor_spot(e) == Vector2.INF))

static func _refund(which: Callable) -> void:
	var list := pipes()
	for i in range(list.size() - 1, -1, -1):
		if which.call(list[i]):
			_root().get_node("EconomyManager").refund(float(list[i][2]))
			list.remove_at(i)
