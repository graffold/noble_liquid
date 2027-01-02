# ko_targets.gd — which fermentors can a knockout reach, and through which part?
#
# Reads the real plumbing: the KO pathway parts (from the kettle outward), the
# ground hoses, and HoseSystem ports. Every fermentor touched by that network is
# returned with the LINK that feeds it:
#   { "fmt": FermentorTank, "part": ConnectablePart }   — the part whose port /
#                                                         hose lands on the FV
#   { "fmt": FermentorTank, "part": null }              — hosed straight from the
#                                                         kettle (no parts)
# The KO then asks the flow solver, every frame, whether wort actually PASSES
# that link part with the current valve states → that's the tank being filled.
extends RefCounted
class_name KoTargets


static func fv_links(bk_vessel, pathway_parts: Array, tree: SceneTree) -> Array:
	var links: Array = []
	if tree == null:
		return links
	var seen: Dictionary = {}   # "fmt_id:part_id" → true
	var ground_hoses: Array = tree.get_nodes_in_group("ground_hoses")
	var hs = null
	var hs_nodes: Array = tree.get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		hs = hs_nodes[0]

	# Direct kettle → FV hose (no parts in between)
	if bk_vessel != null and is_instance_valid(bk_vessel):
		for hose in ground_hoses:
			if not is_instance_valid(hose):
				continue
			var other = _other_end(hose, bk_vessel)
			if other is FermentorTank:
				_add(links, seen, other, null, _far_valve(hose, bk_vessel))

	# Each pathway part: port links, ground hoses, HoseSystem ports
	for part in pathway_parts:
		if part == null or not is_instance_valid(part):
			continue
		for port_data in part.ports:
			var c = port_data.get("connected_to_part")
			if c is FermentorTank:
				_add(links, seen, c, part)
		for hose in ground_hoses:
			if not is_instance_valid(hose):
				continue
			var other = _other_end(hose, part)
			if other is FermentorTank:
				_add(links, seen, other, part, _far_valve(hose, part))
		if hs != null and hs.has_method("get_ports_for_owner"):
			for port_info in hs.get_ports_for_owner(part):
				if not port_info.is_occupied:
					continue
				var oid = port_info.connected_to
				if hs.ports.has(oid):
					var owner = hs.ports[oid].owner_node
					if owner is FermentorTank:
						_add(links, seen, owner, part)
					elif owner is TankValve and owner.get_parent() is FermentorTank:
						_add(links, seen, owner.get_parent(), part, owner)
	return links


## Solve the KO network with the fermentors as real DESTINATIONS: the port a
## fermentor hose clamps onto only counts as an exit while that fermentor's
## inlet valve is open. (Without this, a pipe end with a hose on it looks like an
## open stub and "flows" straight into a shut valve.) Returns the
## PipeNetworkSolver.solve() dictionary (reaches / passes / active_exits /
## multi_path / dead_leg_parts).
static func solve(parts: Array, root_part, root_port: int, vessel_valve, links: Array) -> Dictionary:
	var ids: Dictionary = {}
	for p in parts:
		if p != null and is_instance_valid(p):
			ids[p.get_instance_id()] = p
	var boundaries: Array = []
	if root_part != null and is_instance_valid(root_part):
		boundaries.append({
			"part": root_part, "port_index": root_port,
			"role": PipeNetworkSolver.ROLE_SOURCE,
			"valve_open": vessel_valve == null or not is_instance_valid(vessel_valve) or bool(vessel_valve.is_open),
		})
	for l in links:
		var part = l.get("part")
		if part == null or not is_instance_valid(part) or not ids.has(part.get_instance_id()):
			continue
		var pi: int = _fv_port(part, l.get("fmt"))
		if pi < 0 or (part == root_part and pi == root_port):
			continue
		var v = l.get("valve")
		boundaries.append({
			"part": part, "port_index": pi,
			"role": PipeNetworkSolver.ROLE_DEST,
			"valve_open": not l.get("full", false) and (v == null or not is_instance_valid(v) or bool(v.is_open)),
			"vessel": l.get("fmt"),
		})
	return PipeNetworkSolver.solve(parts, ids, boundaries)


## Which of `part`'s ports feeds the fermentor: one wired straight to it, else
## the free port the hose clamps onto.
static func _fv_port(part, fmt) -> int:
	for i in range(part.ports.size()):
		if part.ports[i].get("connected_to_part") == fmt:
			return i
	for i in range(part.ports.size()):
		if part.ports[i].get("connected_to_part") == null:
			return i
	return -1


## The TankValve at the FAR end of a hose from `node` (the fermentor's inlet
## valve the player opens/closes), or null.
static func _far_valve(hose, node):
	var v = hose.get("target_valve") if hose.get("source_owner") == node else hose.get("source_valve")
	return v if v is TankValve else null


## The node at the far end of a ground hose from `node` (resolved through
## swing panels), or null if the hose doesn't touch `node`.
static func _other_end(hose, node):
	var src = hose.get("source_owner")
	var tgt = hose.get("target_owner")
	if src == node and tgt != null:
		var tv = hose.get("target_valve")
		return SwingPanel.resolve_endpoint(tgt, tv.valve_id if tv != null else "")
	if tgt == node and src != null:
		var sv = hose.get("source_valve")
		return SwingPanel.resolve_endpoint(src, sv.valve_id if sv != null else "")
	return null


static func _add(links: Array, seen: Dictionary, fmt, part, valve = null) -> void:
	# Every tank has a valve on the bottom: with no hose valve in between, the
	# tank's own bottom valve (FrontValve) is what lets wort in or not.
	if valve == null and fmt != null and is_instance_valid(fmt):
		var bv = fmt.get_node_or_null("FrontValve")
		if bv is TankValve:
			valve = bv
	var key: String = "%d:%d:%d" % [fmt.get_instance_id(), part.get_instance_id() if part != null else 0,
		valve.get_instance_id() if valve != null else 0]
	if seen.has(key):
		return
	seen[key] = true
	links.append({"fmt": fmt, "part": part, "valve": valve})
