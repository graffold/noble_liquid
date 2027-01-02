# cip_lines.gd — what joins a cleaning pathway to the vessels it cleans. It takes two lines:
#
#   out    the supply: from the skid's outlet up to the vessel's CIP arm and spray ball
#   back   the return: from the bottom of the cone back to the skid
#
# Each line is made of hoses or hard pipe, whichever the player likes:
#
#   hose       the brewery's own, so it costs nothing. On one vessel at a time; the player
#              carries it over (CipHoseDrag), or has it done for a few minutes.
#   hard pipe  dear, but always joined. It runs from the skid or from a vessel to another
#              vessel, so vessels piped to each other are a loop (a supply loop or a return
#              loop): a hose on any one of them reaches them all.
#
# Every vessel has a valve on each line, or a clean would push caustic into its neighbours'
# beer. Only the vessel being cleaned may have its two open. Automatic valves see to that by
# themselves; hand valves stay as the player left them. The player can start with some wrong,
# and lose whatever beer that lets the caustic into (spill()).
#
# A clean needs a supply. Without a return it runs once through the vessel and down the floor
# drain ("one way"): that takes a lot more, and nothing comes back. A loop carries one clean at a time, whichever pathway it's from.
# Ends are "p1" (pathway 1) and "t3" (the vessel whose CipSupplies.reg_id() is 3). Pipes are
# [end, end, price paid, line] in FixtureMover.cip_loops; the pathway's "hose_on" is line →
# the vessel that hose is on.
class_name CipLines

const LINES := {"out": "supply", "back": "return"}
const HOSE_MINUTES := 5.0
const PIPE_CONNECT := 75.0         # valves and clamps at the vessel
const PIPE_PER_FT := 15.0
const AUTO_VALVE := {"item": "auto_valve", "buy": 130}     # as LevelControl.PARTS
const VALVE_MINUTES := 1.0         # to walk over and turn one by hand
const PX_PER_FT := 54.7 / 3.28

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

static func pipes() -> Array:
	return _root().get_node("FixtureMover").cip_loops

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
	return "t%d" % _root().get_node("CipSupplies").reg_id(tank)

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

## Where a line leaves the skid, or meets the vessel: the CIP arm, or the bottom of the cone.
static func port_spot(end: String, line: String) -> Vector2:
	if end.begins_with("p"):
		var piece := CellarGear.pathway_piece(_root().get_tree(), int(end.substr(1)))
		if piece == null:
			return Vector2.INF
		return piece.outlet_global() if line == "out" else piece.inlet_global()
	var t := vessel(end)
	if t == null:
		return Vector2.INF
	var g := CipArm.geometry(t)
	var at: Vector2 = g["outlet"]
	if line == "out":
		at = g["port"] if g["valid"] else at + Vector2(-20, -30)
	return t.to_global(at)

## Where that port's pipe meets the floor. The supply loop runs in front of the return loop.
static func floor_spot(end: String, line: String) -> Vector2:
	var port := port_spot(end, line)
	if port == Vector2.INF:
		return port
	var lane := 18.0 if line == "out" else 6.0
	if end.begins_with("p"):
		var piece := CellarGear.pathway_piece(_root().get_tree(), int(end.substr(1)))
		return Vector2(port.x + (lane - 12.0) * (-1.0 if piece.flipped else 1.0), piece.global_position.y + lane)
	var t := vessel(end)
	var v := t.get_node_or_null("Visual") as Control
	var half := v.size.x * 0.5 if v else 20.0
	var feet: float = t.get("_feet_local_y") if t.get("_feet_local_y") != null else half
	return Vector2(port.x, t.to_global(Vector2(0, feet + half * VesselSilhouette.VIEW_DEPTH)).y + lane)

## Everything on the same loop of hard pipe as `end`, itself first. Another pathway on the
## loop is listed, but the loop doesn't go on through it.
static func run_of(end: String, line: String) -> Array[String]:
	var seen: Array[String] = [end]
	var i := 0
	while i < seen.size():
		if i == 0 or not seen[i].begins_with("p"):
			for p: Array in pipes():
				for k in 2:
					if p[3] == line and p[k] == seen[i] and not seen.has(p[1 - k]):
						seen.append(p[1 - k])
		i += 1
	return seen

static func hose_on(n: int, line: String) -> String:
	return _pathway(n).get("hose_on", {}).get(line, "")

## The vessels one line of pathway `n` is joined to.
static func line_reach(n: int, line: String) -> Array[String]:
	var ends := run_of("p%d" % n, line)
	if hose_on(n, line) != "":
		for e in run_of(hose_on(n, line), line):
			if not ends.has(e):
				ends.append(e)
	return ends.filter(func(e: String) -> bool: return e.begins_with("t"))

## The vessels pathway `n` can clean: those with a supply and a return.
static func reach(n: int) -> Array[String]:
	var back := line_reach(n, "back")
	return line_reach(n, "out").filter(func(e: String) -> bool: return back.has(e))

## The lines that vessel `end` still needs from pathway `n`.
static func missing(n: int, end: String) -> Array[String]:
	var need: Array[String] = []
	for line: String in LINES:
		if not line_reach(n, line).has(end):
			need.append(line)
	return need

static func reaches(n: int, end: String) -> bool:
	return end != "" and missing(n, end).is_empty()

## The vessel another pathway is cleaning on either loop `end` is on ("" = they're free).
static func in_use(end: String, by_other_than := 0) -> String:
	var cips: Dictionary = _root().get_node("CipSupplies").active_cips
	for id in cips:
		var path := int(cips[id].get("path", 0))
		if path > 0 and path != by_other_than:
			for line: String in LINES:
				if run_of(end, line).has("t%d" % int(id)):
					return str(cips[id].get("name", "a tank"))
	return ""

## Why the hoses of pathway `n` can't be moved ("" = they can).
static func hoses_stuck(n: int) -> String:
	var clean: String = _root().get_node("TankAutomation").clean_on(n)
	return "" if clean == "" else "Pathway %d is cleaning %s." % [n, clean]

static func move_hose(n: int, line: String, end: String, minutes := HOSE_MINUTES) -> void:
	if hoses_stuck(n) != "" or hose_on(n, line) == end:
		return
	_pathway(n)["hose_on"][line] = end
	_root().get_node("TimeManager").spend_minutes(minutes)

static func price(from: String, to: String, line: String) -> float:
	var gap := floor_spot(from, line) - floor_spot(to, line)
	return PIPE_CONNECT + roundf((absf(gap.x) + absf(gap.y)) / PX_PER_FT * PIPE_PER_FT / 5.0) * 5.0

## The vessel this line of pathway `n` already reaches that's nearest `end` ("" = none).
static func nearest(n: int, end: String, line: String) -> String:
	var best := ""
	for e in line_reach(n, line):
		if e != end and vessel(e) != null and (best == "" or price(e, end, line) < price(best, end, line)):
			best = e
	return best

static func lay(from: String, to: String, line: String) -> bool:
	var cost := price(from, to, line)
	var em := _root().get_node("EconomyManager")
	if from == to or run_of(from, line).has(to) or not em.can_afford(cost):
		return false
	em.spend_money(cost)
	pipes().append([from, to, cost, line])
	return true

static func is_piped(end: String, line: String) -> bool:
	return run_of(end, line).size() > 1

## Takes up the pipes into `end` ("" = both lines), for the full price.
static func take_up(end: String, line := "") -> void:
	_refund(func(p: Array) -> bool: return (p[0] == end or p[1] == end) and (line == "" or p[3] == line))

## Pipes to vessels that have been sold (only when the brewery and its vessels are loaded).
static func tidy() -> void:
	_refund(func(p: Array) -> bool:
		return port_spot(p[0], p[3]) == Vector2.INF or port_spot(p[1], p[3]) == Vector2.INF)
	for key: String in _valves().keys():
		var end := key.get_slice(" ", 0)
		if vessel(end) == null:
			take_off_auto(end, key.get_slice(" ", 1))
			_valves().erase(key)

static func _refund(which: Callable) -> void:
	var list := pipes()
	for i in range(list.size() - 1, -1, -1):
		if which.call(list[i]):
			_root().get_node("EconomyManager").refund(float(list[i][2]))
			list.remove_at(i)

# ─── Valves ──────────────────────────────────────────────────────────────────

static func _valves() -> Dictionary:
	return _root().get_node("FixtureMover").cip_valves

static func _valve(end: String, line: String) -> Dictionary:
	return _valves().get("%s %s" % [end, line], {"auto": false, "open": false})

static func is_auto(end: String, line: String) -> bool:
	return _valve(end, line)["auto"]

static func is_open(end: String, line: String) -> bool:
	return _being_cleaned(end) if is_auto(end, line) else _valve(end, line)["open"]

static func _being_cleaned(end: String) -> bool:
	return int((_root().get_node("CipSupplies").active_cips.get(int(end.substr(1)), {}) as Dictionary).get("path", 0)) > 0

## Fits an automatic valve, out of the inventory or bought. False = can't afford it.
static func fit_auto(end: String, line: String) -> bool:
	var em := _root().get_node("EconomyManager")
	if not _root().get_node("CraftingInventory").remove(AUTO_VALVE["item"]):
		if not em.can_afford(float(AUTO_VALVE["buy"])):
			return false
		em.spend_money(float(AUTO_VALVE["buy"]))
	_valves()["%s %s" % [end, line]] = {"auto": true, "open": false}
	return true

static func take_off_auto(end: String, line: String) -> void:
	if is_auto(end, line):
		_valves().erase("%s %s" % [end, line])
		_root().get_node("CraftingInventory").add(AUTO_VALVE["item"])

## The hand valves that are wrong for cleaning `end` through pathway `n`: [vessel, line,
## should it be open]. A line with only one vessel on it has nobody to keep out.
static func valves_wrong(n: int, end: String) -> Array:
	var wrong := []
	for line: String in LINES:
		var on_it := line_reach(n, line)
		if on_it.size() < 2 or not on_it.has(end):
			continue
		for e in on_it:
			if not is_auto(e, line) and is_open(e, line) != (e == end):
				wrong.append([e, line, e == end])
	return wrong

static func set_by_hand(wrong: Array) -> void:
	for w: Array in wrong:
		_valves()["%s %s" % [w[0], w[1]]] = {"auto": false, "open": w[2]}
	_root().get_node("TimeManager").spend_minutes(VALVE_MINUTES * wrong.size())

## Caustic goes through the open valves of these other vessels ([vessel, line, …] as from
## valves_wrong()): the beer in them is lost, and the next batch runs that risk of an infection
## unless they're cleaned. Returns their names.
static func spill(wrong: Array, infection: float) -> Array[String]:
	var lost: Array[String] = []
	for w: Array in wrong:
		if not w[2] and has_beer(w[0]):
			lost.append(name_of(w[0]))
			var t := vessel(w[0])
			t.apply_cip({"band": "skipped", "cleanliness": 0.0, "infection_chance": infection})
			t.is_clean = false
	return lost

static func has_beer(end: String) -> bool:
	var t := vessel(end)
	return t != null and not (t.get("batch_data") as Dictionary).is_empty()

## A vessel with only one of its two lines, in words ("" = there's none).
static func hint(n: int) -> String:
	for line: String in LINES:
		for e in line_reach(n, line):
			var need := missing(n, e)
			if not need.is_empty():
				return "%s has a return but no supply, so nothing gets to it." % name_of(e) if need[0] == "out" else "%s has a supply but no return. It can be cleaned, but the wash goes down the drain and takes a lot more." % name_of(e)
	return ""
