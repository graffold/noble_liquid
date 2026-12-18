# pipe_network_solver.gd — headless flow solver for the brewery pipe network.
#
# This is the reusable core extracted from VisualValveManager so the valve
# diagram, the knockout minigame, and (later) a top-down plumbing view all
# answer the same questions from ONE algorithm:
#
#   Given a parts graph (ConnectablePart.ports[i].connected_to_part links),
#   which tanks does wort actually flow into, where does it leave the
#   pipeline, and which pipe runs are DEAD-LEGS (reachable but leading to no
#   destination — the beer you lose to filling the line).
#
# The single-tank case the game uses today is just a SPECIAL CASE of the
# general multi-boundary solve: one SOURCE boundary (the vessel valve) and
# everything else stays an open stub / end-of-line exit — so the numbers are
# identical to the old VisualValveManager._compute_flow().
#
# A BOUNDARY is a (part, port_index) where the parts graph meets a vessel:
#   { "part": ConnectablePart, "port_index": int,
#     "role": ROLE_SOURCE | ROLE_DEST, "valve_open": bool,
#     "vessel": Node (optional, for callers to map exits back to tanks) }
#
# Nothing here touches the scene tree beyond reading part fields, so it is
# fully headless-testable.
extends RefCounted
class_name PipeNetworkSolver

const ROLE_SOURCE := 0
const ROLE_DEST := 1

## Dead-leg loss for ANY transfer through a shared network (knockout, FV→BBT,
## FV→filter, BBT→packaging, …): gallons lost filling pipe that gets reached from
## the SOURCE but does NOT lead to the destination. Closing the isolation valve
## past the target removes the dead-leg (that run stops being reached), so this
## returns less.
##   parts        : the whole network on the source side (ConnectableParts)
##   source_parts : parts directly fed by the source vessel (BFS seeds)
##   dest         : the vessel the beer is going into
## Tank boundaries are parts tagged meta "network_tank_boundary" (the T branch to
## a vessel); that DEST is "open" only for `dest`.
static func transfer_dead_leg_gal(parts: Array, source_parts: Array, dest) -> float:
	var idset: Dictionary = {}
	for p in parts:
		if is_instance_valid(p):
			idset[p.get_instance_id()] = p
	if source_parts.is_empty():
		return 0.0

	if dest == null or not is_instance_valid(dest):
		return 0.0

	var boundaries: Array = []
	for sp in source_parts:
		if not is_instance_valid(sp):
			continue
		boundaries.append({
			"part": sp,
			"port_index": _outside_port(sp, idset),
			"role": ROLE_SOURCE,
			"valve_open": true,
		})
	var dest_found: bool = false
	for p in parts:
		if not is_instance_valid(p) or not p.has_meta("network_tank_boundary"):
			continue
		# The source tank's own branch valve is where beer ENTERS — never also a
		# (closed) destination, or it blocks its own flow.
		if source_parts.has(p):
			continue
		var v = p.get_meta("network_tank_boundary")
		if v == dest:
			dest_found = true
		boundaries.append({
			"part": p,
			"port_index": int(p.get_meta("network_boundary_port", 2)),
			"role": ROLE_DEST,
			"valve_open": (v == dest),
		})

	# If the destination isn't a tagged boundary on this network, we can't tell a
	# real dead-leg from "no path" — don't claim a loss.
	if not dest_found:
		return 0.0

	var res: Dictionary = solve(parts, idset, boundaries)
	return dead_leg_volume_gal(res["dead_leg_parts"])

## "Trapped" dead-leg volume for ONE vessel's own network: pipe reached from the
## vessel that leads only to closed valves / dead-ends (no exit). Used for the
## SOURCE-side and DEST-side losses when the two vessels are on separate pipe
## systems joined only at transfer time. Returns 0 if the network has no outlet
## at all (that's a deadhead, not a countable transfer dead-leg).
static func trapped_dead_leg_gal(parts: Array, source_parts: Array) -> float:
	var idset: Dictionary = {}
	for p in parts:
		if is_instance_valid(p):
			idset[p.get_instance_id()] = p
	if source_parts.is_empty():
		return 0.0
	var boundaries: Array = []
	for sp in source_parts:
		if not is_instance_valid(sp):
			continue
		boundaries.append({
			"part": sp,
			"port_index": _outside_port(sp, idset),
			"role": ROLE_SOURCE,
			"valve_open": true,
		})
	var res: Dictionary = solve(parts, idset, boundaries)
	if res["active_exits"] <= 0:
		return 0.0
	return dead_leg_volume_gal(res["dead_leg_parts"])

## The port on `part` that faces OUT of the parts set (toward the kettle/a vessel)
## — the first port with no in-set neighbor. Used as a source boundary's port.
static func _outside_port(part, idset: Dictionary) -> int:
	for pi in range(part.ports.size()):
		var c = part.ports[pi].get("connected_to_part")
		if c == null or not (is_instance_valid(c) and idset.has(c.get_instance_id())):
			return pi
	return 0

## Total gallons held in a list of parts (honors each part's length override).
## Pass a solve() result's "dead_leg_parts" to get the beer lost filling that
## line when the player knocks out without isolating the downstream header.
static func dead_leg_volume_gal(parts: Array) -> float:
	var total: float = 0.0
	for p in parts:
		if is_instance_valid(p) and p.has_method("flow_volume_gal"):
			total += p.flow_volume_gal()
	return total

## Faithful single-source solve — mirrors the old
## VisualValveManager._compute_flow() exactly.
##   parts:            Array[ConnectablePart]
##   root_part:        the part whose entry port meets the source vessel
##   root_entry_port:  that port's index (excluded from exit counting)
##   vessel_valve:     TankValve gating the source (null = treated as open)
static func solve_single_source(parts: Array, root_part, root_entry_port: int,
		vessel_valve) -> Dictionary:
	var part_id_set: Dictionary = {}
	for p in parts:
		if is_instance_valid(p):
			part_id_set[p.get_instance_id()] = p

	var boundaries: Array = []
	if root_part != null and is_instance_valid(root_part):
		boundaries.append({
			"part": root_part,
			"port_index": root_entry_port,
			"role": ROLE_SOURCE,
			"valve_open": (vessel_valve == null or vessel_valve.is_open),
		})
	return solve(parts, part_id_set, boundaries)

## General multi-boundary solve.
## Returns:
##   "reaches":        Dictionary  pid -> true  (flow arrives at this part)
##   "passes":         Dictionary  pid -> true  (flow continues through it)
##   "active_exits":   int   (places wort leaves: end-of-line, open stubs,
##                            open DEST boundaries)
##   "multi_path":     bool  (active_exits > 1 — flowing to >1 destination)
##   "dead_leg_parts": Array[ConnectablePart]  (reachable but on no path to any
##                            exit — the pipe that fills and is lost; Phase 3)
static func solve(parts: Array, part_id_set: Dictionary,
		boundaries: Array) -> Dictionary:
	var reaches: Dictionary = {}
	var passes: Dictionary = {}
	var result: Dictionary = {
		"reaches": reaches,
		"passes": passes,
		"active_exits": 0,
		"multi_path": false,
		"dead_leg_parts": [],
	}

	# Index boundaries by part id -> { port_index -> boundary }, and collect the
	# open SOURCE boundary parts that flow originates from.
	var boundary_ports: Dictionary = {}
	var source_parts: Array = []
	for b in boundaries:
		var bp = b.get("part")
		if bp == null or not is_instance_valid(bp):
			continue
		var bpid: int = bp.get_instance_id()
		if not boundary_ports.has(bpid):
			boundary_ports[bpid] = {}
		boundary_ports[bpid][b["port_index"]] = b
		if b["role"] == ROLE_SOURCE and b.get("valve_open", true):
			source_parts.append(bp)

	# No open source → nothing flows (matches: vessel valve closed = empty).
	if source_parts.is_empty():
		return result

	# ── Forward BFS from every open source, blocked by closed valves/drains ──
	# parent_of records the flow DIRECTION (each part's upstream discoverer) so
	# dead-legs can be found: a run is dead if it's downstream of flow but can't
	# reach any exit. Undirected reachability can't tell — every passing part is
	# connected back through the source.
	var queue: Array = source_parts.duplicate()
	var visited: Dictionary = {}
	var parent_of: Dictionary = {}   # child pid -> upstream parent pid (flow tree)
	var discovered: Dictionary = {}  # pid -> true once first seen
	for sp in source_parts:
		discovered[sp.get_instance_id()] = true
	while not queue.is_empty():
		var part = queue.pop_front()
		if not is_instance_valid(part):
			continue
		var pid: int = part.get_instance_id()
		if visited.has(pid):
			continue
		visited[pid] = true
		reaches[pid] = true

		var pdef = PartsDatabase.get_part_by_key(part.part_key)
		var blocks_flow: bool = false
		if pdef and pdef.can_open_close:   # a drain hose never blocks — the valve before it does
			if not part.is_open:
				blocks_flow = true
		if blocks_flow:
			continue
		passes[pid] = true

		for pi in range(part.ports.size()):
			var connected = part.ports[pi].get("connected_to_part")
			if connected != null and is_instance_valid(connected):
				var cid: int = connected.get_instance_id()
				if part_id_set.has(cid):
					if not discovered.has(cid):
						discovered[cid] = true
						parent_of[cid] = pid   # first discoverer = upstream
					if not visited.has(cid):
						queue.append(connected)

	# ── Count exits: every place wort actually leaves the pipeline ──
	# End-of-line parts (keg couplers, drains), open stubs (unconnected /
	# out-of-set ports), and open DEST boundaries. SOURCE boundary ports are
	# skipped (they connect back to the source vessel, not an exit).
	var exit_parts: Dictionary = {}   # pid -> true (parts that are/hold an exit)
	var active_exits: int = 0
	for pid in passes:
		var part = part_id_set.get(pid)
		if part == null:
			continue
		var pdef = PartsDatabase.get_part_by_key(part.part_key)
		if pdef and pdef.is_end_of_line:
			active_exits += 1
			exit_parts[pid] = true
			continue

		var ports_here: Dictionary = boundary_ports.get(pid, {})
		for pi in range(part.ports.size()):
			var b = ports_here.get(pi)
			if b != null:
				if b["role"] == ROLE_SOURCE:
					continue  # entry from the source vessel, not an exit
				if b["role"] == ROLE_DEST:
					if b.get("valve_open", true):
						active_exits += 1
						exit_parts[pid] = true
					continue
			var connected = part.ports[pi].get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				if part.has_meta("capped_ports") and (part.get_meta("capped_ports") as Array).has(pi):
					continue               # capped header end — not an exit
				active_exits += 1          # open stub — beer exits here
				exit_parts[pid] = true
			elif not part_id_set.has(connected.get_instance_id()):
				active_exits += 1          # leaves our set — also an exit
				exit_parts[pid] = true

	result["active_exits"] = active_exits
	result["multi_path"] = active_exits > 1

	# ── Dead-legs: reachable pipe that reaches NO exit (Phase 3 loss volume) ──
	# A part is PRODUCTIVE if it lies on the flow path from a source to an exit —
	# i.e. it is an exit or an upstream ancestor of one. Walk UP the flow tree
	# (parent_of) from every exit; whatever isn't marked is a downstream dead-end
	# that just fills with beer and is lost. Closing an isolation valve upstream
	# of such a run stops it being reached at all, so it stops being a dead-leg.
	var productive: Dictionary = {}
	for epid in exit_parts:
		var cur = epid
		while cur != null and not productive.has(cur):
			productive[cur] = true
			cur = parent_of.get(cur)  # null at a source (no parent) → stop
	var dead: Array = []
	for pid in passes:
		if not productive.has(pid):
			var dp = part_id_set.get(pid)
			if dp != null:
				dead.append(dp)
	result["dead_leg_parts"] = dead

	return result
