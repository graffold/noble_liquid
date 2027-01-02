# hard_pipe.gd — pipe the player has welded in place, next to the clamped parts and hoses.
#
#   weld()       joins parts that are already laid. It takes welding rods (made at the metal
#                shop, or bought) and time at every joint. Hoses, drains and couplers can't be welded
#   put_away()   a clamped part goes to the sink; a welded one had to be cut out, and is scrap
#   beer_through()  beer leaves welded pipe dirty. It never goes to the sink, so …
#   clean()      … it's washed where it stands (Pipe CIP, below), by itself or along with a
#                tank's CIP. Beer through a dirty line can pick up an infection
#   fit_auto()   an automatic valve. Only on welded pipe: nothing may move once it's wired up
#   open_way()   opens the valves from one tank to another and shuts those that lead off. The
#                automatic ones see to themselves; the player walks over to the others
#
# A line is everything joined part to part. It stops at the tanks. Each part carries its own
# state (ConnectablePart.welded, auto, soil, clean_at), so there's nothing to save here.
class_name HardPipe

const CAN_WELD := ["pipe_3ft", "pipe_6ft", "pipe_9ft", "t_fitting", "cross_fitting", "elbow_90",
		"manifold_4", "butterfly_valve", "sight_glass_part"]
const ROD := {"item": "welding_rod", "buy": 4}
const ROD_JOINTS := 2              # joints out of one rod
const JOINT_MINUTES := 3.0
const AUTO_VALVE := CipLines.AUTO_VALVE
const DIRTY_RISK := 0.15           # an infection, from beer through a dirty line
const CLEAN_MINUTES := 45.0        # caustic, a rinse, then sanitizer
const LEAST_CLEAN_GAL := 10.0
const LINE_ID := 1000000           # a line's key in CipSupplies.active_cips, far past any tank's

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

static func _now() -> float:
	return _root().get_node("CipSupplies").now_gm()

# ─── Lines ───────────────────────────────────────────────────────────────────

static func neighbours(part: ConnectablePart) -> Array[ConnectablePart]:
	var out: Array[ConnectablePart] = []
	for p: Dictionary in part.ports:
		var c: Variant = p.get("connected_to_part")
		if is_instance_valid(c) and c is ConnectablePart and not (c as Node).is_queued_for_deletion():
			out.append(c)
	return out

static func line_of(part: ConnectablePart) -> Array[ConnectablePart]:
	var line: Array[ConnectablePart] = [part]
	var i := 0
	while i < line.size():
		for n in neighbours(line[i]):
			if not line.has(n):
				line.append(n)
		i += 1
	return line

## The tank a part is plugged into, or null.
static func tank_on(part: ConnectablePart) -> Node:
	var t: Variant = part.get_meta("attached_to") if part.has_meta("attached_to") else null
	return t if is_instance_valid(t) else null

static func tanks_on(line: Array[ConnectablePart]) -> Array[Node]:
	var out: Array[Node] = []
	for p in line:
		var t := tank_on(p)
		if t != null and not out.has(t):
			out.append(t)
	return out

# ─── Welding ─────────────────────────────────────────────────────────────────

static func can_weld(part: ConnectablePart) -> bool:
	return CAN_WELD.has(part.part_key) and not part.welded

## The joints to weld if `parts` go in: each place one meets another weldable part that's in
## as well (or welded already), and each tank.
static func joints(parts: Array[ConnectablePart]) -> int:
	var n := 0
	for p in parts:
		if tank_on(p) != null:
			n += 1
		for o in neighbours(p):
			if o.welded or (parts.has(o) and p.get_instance_id() < o.get_instance_id()):
				n += 1
	return n

## {"joints", "rods", "short" (rods to buy), "cost", "minutes"}
static func bill(n_joints: int) -> Dictionary:
	var rods := ceili(n_joints / float(ROD_JOINTS))
	var short := maxi(rods - int(_root().get_node("CraftingInventory").get_count(ROD["item"])), 0)
	return {"joints": n_joints, "rods": rods, "short": short, "cost": float(short * int(ROD["buy"])), "minutes": n_joints * JOINT_MINUTES}

static func bill_text(b: Dictionary) -> String:
	var t := "%d joint%s, %d min, %d rod%s" % [b["joints"], "" if b["joints"] == 1 else "s", int(b["minutes"]), b["rods"], "" if b["rods"] == 1 else "s"]
	return t + (" (buy %d, $%d)" % [b["short"], int(b["cost"])] if b["short"] > 0 else "")

## Takes the rods and the time for `n_joints`. False = can't afford the rods.
static func pay(n_joints: int) -> bool:
	var b := bill(n_joints)
	var em := _root().get_node("EconomyManager")
	if b["cost"] > 0.0 and not em.can_afford(b["cost"]):
		return false
	if b["cost"] > 0.0:
		em.spend_money(b["cost"])
	_root().get_node("CraftingInventory").remove(ROD["item"], int(b["rods"]) - int(b["short"]))
	_root().get_node("TimeManager").spend_minutes(b["minutes"])
	return true

## Welds those of `parts` that can be.
static func weld(parts: Array[ConnectablePart]) -> Dictionary:
	var todo := parts.filter(can_weld)
	if todo.is_empty():
		return {"ok": false, "msg": "There's nothing here left to weld."}
	var n := maxi(joints(todo), 1)
	if not pay(n):
		return {"ok": false, "msg": "You can't afford the welding rods."}
	for p: ConnectablePart in todo:
		p.welded = true
		p.queue_redraw()
	return {"ok": true, "msg": "%d joint%s welded. That pipe stays where it is now." % [n, "" if n == 1 else "s"]}

## The stock takes a part back off the floor: dirty if it was clamped, gone if it was welded.
## An automatic valve's works come off in one piece. Laid pipe (free_part) never came out of
## the stock one by one, so it only goes back if `laid_too`.
static func put_away(part: ConnectablePart, laid_too := false) -> void:
	PipeMeters.take_all_off(part)
	if part.pump != "":
		PipePump.take_off(part)
	if part.auto:
		_root().get_node("CraftingInventory").add(AUTO_VALVE["item"])
	if part.free_part and (part.welded or not laid_too):
		return
	if part.welded:
		_root().get_node("PartsInventory").scrap_from_floor(part.part_key)
	else:
		_root().get_node("PartsInventory").return_from_floor(part.part_key)

# ─── Dirt ────────────────────────────────────────────────────────────────────

static func is_dirty(part: ConnectablePart) -> bool:
	return part.welded and part.soil and (part.clean_at <= 0.0 or _now() < part.clean_at)

static func being_cleaned(part: ConnectablePart) -> bool:
	return part.soil and part.clean_at > _now()

## Beer runs from the parts in `from` as far as the open valves let it. Returns whether any of
## the welded pipe was dirty (or had a clean going on in it). `gal` go past the flow meters.
static func beer_through(from: Array, what: Dictionary, gal: float) -> bool:
	var was_dirty := false
	var wet: Array[ConnectablePart] = []
	wet.assign(from.filter(func(p: Variant) -> bool: return is_instance_valid(p) and p is ConnectablePart))
	var i := 0
	while i < wet.size():
		var p := wet[i]
		i += 1
		if p.welded:
			was_dirty = was_dirty or is_dirty(p)
			p.soil = true
			p.clean_at = 0.0
		if p.allows_flow():
			for n in neighbours(p):
				if not wet.has(n):
					wet.append(n)
	PipeMeters.fill(wet, what)
	PipeMeters.flowed(washed_by(wet, null, false).filter(func(p: ConnectablePart) -> bool: return p.allows_flow()), gal)
	return was_dirty

## Beer leaves `tank` for `to` (null = wherever its pipe goes). Returns whether it picked up dirt.
static func beer_from(tank: Node, to: Node = null, gal := 0.0) -> bool:
	var parts := PipeAutoRouter.parts_on_tank(tank)
	if to != null and not parts.any(func(p: ConnectablePart) -> bool: return tank_on(p) == to):
		return false                           # it goes by hose
	var beer := PipeMeters.in_tank(tank)
	return beer_through(PipeAutoRouter._attached_parts(parts, tank),
			PipeMeters.fluid("beer", beer.get("temp", PipeMeters.BBT_F), beer.get("cloudy", -1.0)), gal)

# ─── Pipe CIP ────────────────────────────────────────────────────────────────
#
# The wash goes in at one opening of the line and has to come out at another: a tank whose
# valve is open, a drain, a line end. Whatever isn't on the way between two openings is a dead
# leg. Nothing moves in there, so it stays dirty until the player opens a valve, gives it
# a way out, or cuts it off. (A shut valve right beside the flow does get clean.)

## A valve with nothing on its far side: the end of a line, where a hose goes on.
static func is_line_end(part: ConnectablePart) -> bool:
	return part._is_valve_part() and tank_on(part) == null and _ways_out(part) > 0

## How many of this part's ends lead out of the line.
static func _ways_out(part: ConnectablePart) -> int:
	var def := PartsDatabase.get_part_by_key(part.part_key)
	var n := 1 if def != null and def.is_end_of_line else 0
	var caps: Array = part.get_meta("capped_ports", [])
	for i in part.ports.size():
		if not is_instance_valid(part.ports[i].get("connected_to_part")) and not caps.has(i):
			n += 1
	return n

## The parts of `line` a wash goes through: by itself, or out of `tank` with that tank's CIP.
## It opens the line ends (unless not `ends`), and the tank's own valve.
static func washed_by(line: Array[ConnectablePart], tank: Node = null, ends := true) -> Array[ConnectablePart]:
	var flows := {}                            # part → its ways out
	for p in line:
		if p.allows_flow() or (ends and is_line_end(p)) or (tank != null and tank_on(p) == tank):
			flows[p] = _ways_out(p)
	var in_flow := func(p: ConnectablePart) -> bool: return flows.has(p)
	var again := true
	while again:
		again = false
		for p: ConnectablePart in flows.keys():
			if neighbours(p).filter(in_flow).size() + int(flows[p]) < 2:
				flows.erase(p)
				again = true
	return line.filter(func(p: ConnectablePart) -> bool:
		return flows.has(p) or (p._is_valve_part() and neighbours(p).any(in_flow)))

static func dead_legs(line: Array[ConnectablePart], tank: Node = null) -> Array[ConnectablePart]:
	var washed := washed_by(line, tank)
	return line.filter(func(p: ConnectablePart) -> bool: return p.welded and not washed.has(p))

## Tanks of beer the wash would get into, through valves that were left open.
static func beer_in_the_way(washed: Array[ConnectablePart], tank: Node = null) -> Array[Node]:
	var through := washed.filter(func(p: ConnectablePart) -> bool: return p.allows_flow())
	return tanks_on(through).filter(func(t: Node) -> bool:
		return t != tank and (t.entry[4]["gal"] > 0.0 if t is PropTank else CipLines.has_beer(CipLines.end_of(t))))

static func names(tanks: Array[Node]) -> String:
	return " and ".join(tanks.map(func(t: Node) -> String: return HeaderRouter.display_name(t)))

## What washing those parts takes: {"gal", "caustic", "sani" (oz)}.
static func clean_needs(washed: Array[ConnectablePart]) -> Dictionary:
	var gal := maxf(PipeNetworkSolver.dead_leg_volume_gal(washed) * 3.0, LEAST_CLEAN_GAL)
	return {"gal": gal, "caustic": CipSession.target_caustic_oz(gal, CipSession.CAUSTIC_PCT_AMBIENT), "sani": CipSession.target_sani_oz(gal)}

## What could wash `line` now: a free pathway that reaches one of its tanks, 0 for the pump
## cart, -1 for nothing.
static func cleaner(line: Array[ConnectablePart]) -> int:
	var tanks := tanks_on(line)
	for n: int in _root().get_node("TankAutomation").free_pathways():
		var ends := CipLines.reach(n)
		if tanks.any(func(t: Node) -> bool: return ends.has(CipLines.end_of(t))):
			return n
	var cs := _root().get_node("CipSupplies")
	var cart_busy: bool = cs.active_cips.values().any(func(c: Dictionary) -> bool: return int(c.get("path", 0)) == 0)
	return 0 if cs.owns_pump and not cart_busy and not _root().get_node("PumpState").is_failed("cip_pump") else -1

## Why `line` can't be washed by itself now ("" = it can).
static func clean_blocker(line: Array[ConnectablePart]) -> String:
	if line.any(being_cleaned):
		return "it's being washed"
	if not line.any(is_dirty):
		return "it's clean"
	var washed := washed_by(line)
	if washed.is_empty():
		return "the wash needs a way in and a way out"
	if not washed.any(is_dirty):
		return "only dead legs are dirty"
	var cs := _root().get_node("CipSupplies")
	var need := clean_needs(washed)
	if cs.caustic_oz < need["caustic"] or cs.sani_oz < need["sani"]:
		return "takes %d oz caustic and %d oz sanitizer" % [ceili(need["caustic"]), ceili(need["sani"])]
	return "no cleaning pathway or pump cart is free" if cleaner(line) < 0 else ""

static func clean(line: Array[ConnectablePart]) -> Dictionary:
	var why := clean_blocker(line)
	if why != "":
		return {"ok": false, "msg": "That line can't be washed: %s." % why}
	var cs := _root().get_node("CipSupplies")
	var washed := washed_by(line)
	var need := clean_needs(washed)
	var by := cleaner(line)
	cs.consume_caustic(need["caustic"])
	cs.consume_sani(need["sani"])
	var done := _now() + CLEAN_MINUTES
	for p in washed:
		if p.soil:
			p.clean_at = done
	PipeMeters.fill(washed, PipeMeters.fluid("caustic", 140.0))
	PipeMeters.flowed(washed, need["gal"])
	cs.set_cip_status(LINE_ID + line[0].part_id, "Welded pipe", "caustic_running", _now(), done, by, need["gal"] / CLEAN_MINUTES)
	return {"ok": true, "msg": "%s is washing the line. It takes %d minutes.%s%s" % ["Pathway %d" % by if by > 0 else "The pump cart",
			int(CLEAN_MINUTES), _stays_dirty(line, washed), spill(washed)]}

static func _stays_dirty(line: Array[ConnectablePart], washed: Array[ConnectablePart]) -> String:
	var left := line.filter(func(p: ConnectablePart) -> bool: return is_dirty(p) and not washed.has(p)).size()
	return "" if left == 0 else " %d piece%s in a dead leg and stay%s dirty." % [left, " is" if left == 1 else "s are", "s" if left == 1 else ""]

## The wash ruins the beer it gets into. Says so ("" = there was none).
static func spill(washed: Array[ConnectablePart], tank: Node = null) -> String:
	var lost := beer_in_the_way(washed, tank)
	if lost.is_empty():
		return ""
	for t in lost:
		if t is PropTank:
			PropTank.empty(t.entry[4])
	CipLines.spill(lost.filter(func(t: Node) -> bool: return not t is PropTank).map(func(t: Node) -> Array: return [CipLines.end_of(t), "back", false]), 0.5)
	return " It got into %s. That %s is lost." % [names(lost), "yeast" if lost.all(func(t: Node) -> bool: return t is PropTank) else "beer"]

## The welded line on `tank`, when there's something dirty on it a wash with the tank's CIP
## would reach ([] = no).
static func with_tank(tank: Node) -> Array[ConnectablePart]:
	for p: ConnectablePart in PipeAutoRouter._attached_parts(PipeAutoRouter.parts_on_tank(tank), tank):
		var line := line_of(p)
		if washed_by(line, tank).any(is_dirty):
			return line
	return []

## Dirty parts as ids, to keep with a tank's CIP (cip_inputs["pipes"]) until washed().
static func ids(parts: Array[ConnectablePart]) -> Array:
	return parts.filter(func(p: ConnectablePart) -> bool: return p.soil).map(func(p: ConnectablePart) -> int: return p.part_id)

## That CIP is over. A poor one leaves the pipe dirty too.
static func washed(part_ids: Array, result: Dictionary) -> void:
	if part_ids.is_empty() or float(result.get("cleanliness", 0.0)) < CipSession.CLEAN_MARGINAL or result.get("band", "") == "skipped":
		return
	for p: ConnectablePart in _root().get_tree().get_nodes_in_group("connectable_parts"):
		if part_ids.has(p.part_id) or part_ids.has(float(p.part_id)):      # a save turns them into floats
			p.soil = false
			p.clean_at = 0.0
			p.holds = PipeMeters.fluid("water", PipeMeters.ROOM_F)

## Lines whose wash is over let go of their pathway (TankAutomation, on the game clock).
static func finish_cleans() -> void:
	var cs := _root().get_node("CipSupplies")
	for id: int in cs.active_cips.keys():
		if id >= LINE_ID and _now() >= float(cs.active_cips[id]["end_gm"]):
			cs.clear_cip_status(id)

# ─── Valves ──────────────────────────────────────────────────────────────────

static func can_fit_auto(part: ConnectablePart) -> bool:
	return part.part_key == "butterfly_valve" and not part.auto

## Out of the inventory, or bought.
static func fit_auto(part: ConnectablePart) -> Dictionary:
	if not can_fit_auto(part) or not part.welded:
		return {"ok": false, "msg": "Weld the valve in first."}
	var em := _root().get_node("EconomyManager")
	if not _root().get_node("CraftingInventory").remove(AUTO_VALVE["item"]):
		if not em.can_afford(float(AUTO_VALVE["buy"])):
			return {"ok": false, "msg": "You can't afford an automatic valve."}
		em.spend_money(float(AUTO_VALVE["buy"]))
	part.auto = true
	part.queue_redraw()
	return {"ok": true, "msg": "It opens and shuts by itself now."}

static func take_off_auto(part: ConnectablePart) -> Dictionary:
	part.auto = false
	_root().get_node("CraftingInventory").add(AUTO_VALVE["item"])
	part.queue_redraw()
	return {"ok": true, "msg": "It's a hand valve again."}

static func set_open(part: ConnectablePart, open: bool) -> void:
	if part.is_open != open:
		part._toggle_valve()

## The shortest run of parts from one tank to the other, whatever the valves say ([] = none).
static func way(from: Node, to: Node) -> Array[ConnectablePart]:
	var came := {}
	var queue: Array[ConnectablePart] = []
	for p: ConnectablePart in PipeAutoRouter._attached_parts(PipeAutoRouter.parts_on_tank(from), from):
		came[p] = null
		queue.append(p)
	while not queue.is_empty():
		var p: ConnectablePart = queue.pop_front()
		if tank_on(p) == to:
			var run: Array[ConnectablePart] = []
			var at: Variant = p
			while at != null:
				run.push_front(at)
				at = came[at]
			return run
		for n in neighbours(p):
			if not came.has(n):
				came[n] = p
				queue.append(n)
	return []

## The valves that are wrong for sending beer along `run`: [part, should it be open].
static func valves_wrong(run: Array[ConnectablePart]) -> Array:
	var wrong := []
	if run.is_empty():
		return wrong
	for p in line_of(run[0]):
		if p._is_valve_part() and p.is_open != run.has(p):
			wrong.append([p, run.has(p)])
	return wrong

static func open_way(run: Array[ConnectablePart]) -> Dictionary:
	if run.any(being_cleaned):
		return {"ok": false, "msg": "That line is being washed."}
	var wrong := valves_wrong(run)
	var by_hand := 0
	for w: Array in wrong:
		by_hand += 0 if w[0].auto else 1
		set_open(w[0], w[1])
	_root().get_node("TimeManager").spend_minutes(by_hand * CipLines.VALVE_MINUTES)
	return {"ok": true, "msg": "The way is open. You turned %d valve%s by hand." % [by_hand, "" if by_hand == 1 else "s"] if by_hand > 0 else "The way is open."}
