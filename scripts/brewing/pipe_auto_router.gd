# pipe_auto_router.gd — auto-lay a default trunk connecting one tank onto
# another tank's pipe network ("pick two tanks, the game connects them").
#
# The default trunk is exactly the pattern the player described building by hand:
#
#   [Tank A cone] ──┐                                    ┌── [Tank B cone]
#                 T_A ── header valve ── header pipe ── T_B
#                (open end)                            (open end)  ← extend to more tanks
#
# Each tank sits ON the header via a T whose branch drops to that tank's CONE
# VALVE (the tank's own valve selects which tank is the destination — "open the
# cone valve, others closed"). Between the two tank-Ts sits a HEADER isolation
# butterfly valve: closing it keeps the run past it from filling, so the player
# doesn't lose that beer to a dead-leg. The header pipe's length_ft_override is
# set to the REAL floor distance between the tanks, so beer loss reflects how far
# apart they sit.
#
# Topology is built here; port wiring is DEFERRED one frame because a part's
# port_ids are registered in ConnectablePart._register_ports (call_deferred from
# _ready) — same reason ConnectablePart._add_part_to_port defers its wiring.
#
# After routing the player can select any segment and swap it (auto-route, then
# edit). Nothing here assumes a particular tank type — it works for any Node2D
# vessel in the fermentor_tanks / bright_tanks / foeders groups.
extends RefCounted
class_name PipeAutoRouter

## Pixels per foot for converting on-floor distance to a real pipe length.
## TODO calibrate against the brewery's true scale (a 60px-wide BBT ≈ 3.5 ft
## suggests ~17 px/ft); tune once seen in-game.
const PX_PER_FT := 18.0

## Downward offset (px) from a tank's origin to its cone-valve outlet point.
const OUTLET_DOWN_PX := 40.0

## Main-brewery equipment that can sit on the primary pipe network — not just
## tanks: fermentors / bright tanks, the brewhouse vessel that knocks out (boil
## kettle / whirlpool — any Vessel with an output valve), filters, and
## bottling/canning (packaging) lines.
## The SOUR WAREHOUSE (coolships + foeders + sour-aging vessels) is its own
## separate space with its own plumbing, so it is deliberately NOT scanned here.
## (Swing panels are Phase 4, not a real node yet.)
static func all_network_tanks(tree: SceneTree) -> Array:
	var out: Array = []
	# Cellar tanks — always join.
	for g in ["fermentor_tanks", "bright_tanks", "yeast_prop_tanks"]:
		for t in tree.get_nodes_in_group(g):
			if is_instance_valid(t) and t is Node2D and not out.has(t):
				out.append(t)
	# Brewhouse vessels: only the ones with an output valve (the KO source).
	for v in tree.get_nodes_in_group("vessels"):
		if is_instance_valid(v) and v is Node2D and not out.has(v):
			if v.get("has_output_valve") == true or v.get("_output_valve") != null:
				out.append(v)
	# Filters and packaging (bottling/canning) lines.
	for g in ["filters", "packaging_lines"]:
		for n in tree.get_nodes_in_group(g):
			if is_instance_valid(n) and n is Node2D and not out.has(n):
				out.append(n)
	return out

## World position of a tank's outlet (where its cone valve meets the parts).
static func tank_outlet_pos(tank) -> Vector2:
	if tank is Node2D:
		return tank.global_position + Vector2(0, OUTLET_DOWN_PX)
	return Vector2.ZERO

## Auto-route a default trunk between two tanks.
##   consume: pull the parts from PartsInventory (best-effort; false for tests).
## Returns { "ok": bool, "msg": String, "parts": Array[ConnectablePart],
##           "length_ft": float }.
static func connect_tanks(tank_a, tank_b, consume: bool = true) -> Dictionary:
	var result := { "ok": false, "msg": "", "parts": [], "length_ft": 0.0 }

	if tank_a == null or tank_b == null or tank_a == tank_b:
		result["msg"] = "Pick two different tanks."
		return result
	if not (tank_a is Node) or tank_a.get_tree() == null:
		result["msg"] = "Tanks are not in the scene."
		return result

	var scene: Node = tank_a.get_tree().current_scene
	if scene == null:
		result["msg"] = "No active scene."
		return result

	var a_out: Vector2 = tank_outlet_pos(tank_a)
	var b_out: Vector2 = tank_outlet_pos(tank_b)
	var dist_px: float = a_out.distance_to(b_out)
	var length_ft: float = maxf(dist_px / PX_PER_FT, 1.0)
	result["length_ft"] = length_ft

	# Parts the trunk needs. One overridden pipe stands in for the whole run;
	# the player can swap in discrete 3/6/9 ft pipes later if they want.
	var needed := {
		"butterfly_valve": 1,
		"t_fitting": 2,
		"pipe_6ft": 1,
	}
	if consume:
		var pi = tank_a.get_node_or_null("/root/PartsInventory")
		if pi != null:
			var missing: Array = []
			for k in needed:
				if pi.get_count(k) < needed[k]:
					missing.append("%d× %s" % [needed[k] - pi.get_count(k), k])
			if not missing.is_empty():
				result["msg"] = "Need more parts: " + ", ".join(missing)
				return result

	# ── Build the part nodes ──
	var t_a := ConnectablePart.create_part("t_fitting")
	var hvalve := ConnectablePart.create_part("butterfly_valve")
	var header := ConnectablePart.create_part("pipe_6ft")
	var t_b := ConnectablePart.create_part("t_fitting")
	if t_a == null or hvalve == null or header == null or t_b == null:
		result["msg"] = "Failed to create trunk parts."
		return result

	# Header carries the real floor length → real dead-leg volume.
	header.length_ft_override = length_ft
	# Header valve defaults OPEN — beer flows across to B until the player closes
	# it to isolate the far run and stop the dead-leg past it from filling.
	hvalve.is_open = true

	var toward_b: Vector2 = (b_out - a_out)
	if toward_b.length() < 0.01:
		toward_b = Vector2.RIGHT
	toward_b = toward_b.normalized()
	var mid: Vector2 = (a_out + b_out) * 0.5

	# ── Position + add to scene (so _ready runs and ports initialize) ──
	# T at each tank; header valve just past T_A (so closing it cuts everything
	# beyond tank A); pipe spans the gap; T_B at tank B.
	t_a.global_position = a_out + toward_b * 22.0
	hvalve.global_position = a_out + toward_b * 60.0
	header.global_position = mid
	t_b.global_position = b_out - toward_b * 22.0
	for p in [t_a, hvalve, header, t_b]:
		scene.add_child(p)
	hvalve.is_open = true   # AFTER add_child — ConnectablePart._ready() closes valves

	# Attribute each tank-T to its tank so the game's part-discovery
	# (_find_all_parts_on_fmt / _find_parts_on_valve, which key off the
	# "attached_to" meta) includes the auto-routed trunk in Build Parts /
	# Manage Valves. Branch port 2 is the boundary to that tank's cone valve.
	t_a.set_meta("attached_to", tank_a)
	t_a.set_meta("network_tank_boundary", tank_a)
	t_a.set_meta("network_boundary_port", 2)
	t_b.set_meta("attached_to", tank_b)
	t_b.set_meta("network_tank_boundary", tank_b)
	t_b.set_meta("network_boundary_port", 2)

	# ── Wire ports next frame (port_ids register deferred from _ready) ──
	# T branch port (2) is left open on each tank side = the boundary to that
	# tank's cone valve. Straight ports form the header; port 0 of T_A and port 1
	# of T_B stay open as header ends to extend to more tanks.
	var plan: Array = [
		[t_a, 1, hvalve, 0],     # T_A straight ── header valve
		[hvalve, 1, header, 0],  # header valve ── header pipe
		[header, 1, t_b, 0],     # header pipe ── T_B straight
	]
	(tank_a.get_tree()).create_timer(0.0).timeout.connect(
		func(): _finalize_wiring(plan))

	if consume:
		var pi2 = tank_a.get_node_or_null("/root/PartsInventory")
		if pi2 != null:
			for k in needed:
				for _i in range(needed[k]):
					if pi2.has_method("place_on_floor"):
						pi2.place_on_floor(k)

	result["ok"] = true
	result["parts"] = [t_a, hvalve, header, t_b]
	result["msg"] = "Connected — %.0f ft trunk. Close the header valve before knockout to avoid losing beer in the dead-leg past it." % length_ft
	return result

## Tap-to-add header building. `start_header_at_tank` drops the first tank's T;
## `extend_header_to_tank` runs valve+pipe to a new T at the next tank, splicing
## it onto the SAME header. Each returns { ok, header_part, header_port, parts }
## where header_part/header_port is the open end to extend from next.
## ── TANK DROP KIT (2026-11-05) ──
## Every tank hangs off the header the same way, top to bottom:
##
##     [tank outlet]
##          │
##     branch valve   ← pathway selector: open = beer goes to/comes from this tank
##          │
##     sight glass    ← see beer (or yeast) arrive at THIS tank
##          │
##     (drop pipe)    ← only when the tank sits higher than the header line
##          │
##   ─── T ───────    ← on the straight header
##
## The header stays on ONE horizontal line (the first tank's T sets it); a tank
## that sits higher just gets a longer drop pipe, so the header never zig-zags.
const DROP_VALVE_PX := 8.0     # outlet → branch valve
const DROP_GLASS_PX := 22.0    # outlet → sight glass
const DROP_T_PX := 38.0        # outlet → header T (minimum drop)
const DROP_PIPE_MIN_PX := 12.0 # extra drop shorter than this → no pipe needed

## Build one tank's drop with its header T at height `header_y`.
## Returns { t, parts, plan } (plan = deferred wiring) or {} on failure.
static func _make_tank_drop(scene: Node, tank, header_y: float) -> Dictionary:
	var out: Vector2 = tank_outlet_pos(tank)
	var t_y: float = maxf(header_y, out.y + DROP_T_PX)
	var bv := ConnectablePart.create_part("butterfly_valve")
	var sg := ConnectablePart.create_part("sight_glass_part")
	var t := ConnectablePart.create_part("t_fitting")
	if bv == null or sg == null or t == null:
		return {}
	bv.is_open = true
	bv.global_position = out + Vector2(0, DROP_VALVE_PX)
	sg.global_position = out + Vector2(0, DROP_GLASS_PX)
	t.global_position = Vector2(out.x, t_y)
	# The branch valve is the tank boundary (port 1 = this tank's cone).
	bv.set_meta("attached_to", tank)
	bv.set_meta("network_tank_boundary", tank)
	bv.set_meta("network_boundary_port", 1)
	# Header ends are CAPPED: an unconnected straight port on a header T is not
	# an open pipe dumping beer (the solver skips it as an exit). Extending the
	# header connects the port, so the cap stops mattering.
	t.set_meta("capped_ports", [0, 1])
	# Only the branch valve is tagged attached_to: the solver seeds a transfer's
	# SOURCE from every attached part, and the glass / T are mid-line, not the
	# tank's outlet. Part discovery BFS's on from the valve, so they still list.
	var parts: Array = [bv, sg]
	var plan: Array = [[bv, 0, sg, 0]]   # branch valve ── sight glass
	var extra: float = t_y - (out.y + DROP_T_PX)
	if extra >= DROP_PIPE_MIN_PX:
		var dp := ConnectablePart.create_part("pipe_3ft")
		if dp != null:
			dp.global_position = Vector2(out.x, (out.y + DROP_GLASS_PX + t_y) * 0.5)
			dp.length_ft_override = maxf((t_y - out.y - DROP_GLASS_PX) / PX_PER_FT, 0.5)
			parts.append(dp)
			plan.append([sg, 1, dp, 0])
			plan.append([dp, 1, t, 2])          # drop pipe ── T branch
	if parts.size() == 2:
		plan.append([sg, 1, t, 2])              # sight glass ── T branch
	parts.append(t)
	for p in parts:
		scene.add_child(p)
	bv.is_open = true   # AFTER add_child — ConnectablePart._ready() closes valves
	return {"t": t, "parts": parts, "plan": plan}

static func start_header_at_tank(tank) -> Dictionary:
	var result := {"ok": false, "header_part": null, "header_port": 1, "parts": []}
	if tank == null or not (tank is Node) or tank.get_tree() == null:
		return result
	var scene: Node = tank.get_tree().current_scene
	if scene == null:
		return result
	var out: Vector2 = tank_outlet_pos(tank)
	var drop := _make_tank_drop(scene, tank, out.y + DROP_T_PX)
	if drop.is_empty():
		return result
	var plan: Array = drop["plan"]
	tank.get_tree().create_timer(0.0).timeout.connect(func(): _finalize_wiring(plan))
	result["ok"] = true
	result["header_part"] = drop["t"]
	result["header_port"] = 1
	result["parts"] = drop["parts"]
	return result

static func extend_header_to_tank(from_part, from_port: int, tank) -> Dictionary:
	var result := {"ok": false, "header_part": null, "header_port": 1, "parts": []}
	if from_part == null or not is_instance_valid(from_part):
		return result
	if tank == null or not (tank is Node) or tank.get_tree() == null:
		return result
	var scene: Node = tank.get_tree().current_scene
	if scene == null:
		return result

	# The header is one straight horizontal line at the existing end's height.
	var from_pos: Vector2 = from_part.global_position
	var drop := _make_tank_drop(scene, tank, from_pos.y)
	if drop.is_empty():
		return result
	var t: ConnectablePart = drop["t"]
	var t_pos: Vector2 = t.global_position
	var dx: float = t_pos.x - from_pos.x
	var dir := Vector2(signf(dx) if absf(dx) > 0.5 else 1.0, 0.0)
	var dist: float = from_pos.distance_to(t_pos)

	# Isolation valve right after the previous tank's T — close it to stop the
	# header past that tank filling (dead-leg beer loss).
	var valve := ConnectablePart.create_part("butterfly_valve")
	var pipe := ConnectablePart.create_part("pipe_6ft")
	if valve == null or pipe == null:
		return result
	valve.is_open = true
	valve.global_position = from_pos + dir * 24.0
	pipe.global_position = (from_pos + dir * 24.0 + t_pos) * 0.5
	pipe.length_ft_override = maxf(dist / PX_PER_FT, 0.5)
	scene.add_child(valve)
	scene.add_child(pipe)
	valve.is_open = true   # AFTER add_child — ConnectablePart._ready() closes valves

	var plan: Array = [
		[from_part, from_port, valve, 0],   # header end ── isolation valve
		[valve, 1, pipe, 0],                # valve ── header pipe
		[pipe, 1, t, 0],                    # header pipe ── new tank's T
	]
	plan.append_array(drop["plan"])
	tank.get_tree().create_timer(0.0).timeout.connect(func(): _finalize_wiring(plan))
	result["ok"] = true
	result["header_part"] = t
	result["header_port"] = 1
	result["parts"] = [valve, pipe] + drop["parts"]
	return result

## Snap-connect: wire together any two OPEN ports that are physically touching
## (within threshold_px in 2D). Fixes adjacent parts that ended up side-by-side
## but never linked (e.g. a T and a valve built next to each other). Returns the
## number of new connections made.
static func autoconnect_adjacent_ports(tree: SceneTree, threshold_px: float = 16.0) -> int:
	var open_list: Array = []   # { "part", "idx", "pos" }
	for p in tree.get_nodes_in_group("connectable_parts"):
		if not is_instance_valid(p) or not (p is ConnectablePart):
			continue
		var locals: Array = []
		if p.has_method("_get_port_positions"):
			locals = p._get_port_positions()
		for i in range(p.ports.size()):
			if p.ports[i].get("is_occupied", false):
				continue
			var off: Vector2 = locals[i] if i < locals.size() else Vector2.ZERO
			open_list.append({"part": p, "idx": i, "pos": p.to_global(off)})

	var count: int = 0
	var used: Dictionary = {}
	for a in range(open_list.size()):
		if used.has(a):
			continue
		var oa = open_list[a]
		var best_b: int = -1
		var best_d: float = threshold_px
		for b in range(open_list.size()):
			if b == a or used.has(b):
				continue
			var ob = open_list[b]
			if ob["part"] == oa["part"]:
				continue
			var d: float = oa["pos"].distance_to(ob["pos"])
			if d <= best_d:
				best_d = d
				best_b = b
		if best_b >= 0:
			var ob = open_list[best_b]
			if oa["part"].connect_port(oa["idx"], ob["part"], ob["idx"]):
				used[a] = true
				used[best_b] = true
				count += 1
	return count

## Deferred port wiring. plan entries: [part_a, port_a, part_b, port_b].
static func _finalize_wiring(plan: Array) -> void:
	for step in plan:
		var pa = step[0]
		var pb = step[2]
		if not (is_instance_valid(pa) and is_instance_valid(pb)):
			continue
		pa.connect_port(step[1], pb, step[3])

# ─── Copy an entire plumbing layout from one tank to another ───────────────

## Every ConnectablePart belonging to a tank's network: parts tagged
## attached_to==tank, plus everything reachable from them through port links.
static func parts_on_tank(tank) -> Array:
	if tank == null or not (tank is Node) or tank.get_tree() == null:
		return []
	var out: Array = []
	var seen: Dictionary = {}
	var queue: Array = []
	for p in tank.get_tree().get_nodes_in_group("connectable_parts"):
		if not is_instance_valid(p):
			continue
		if p.has_meta("attached_to") and p.get_meta("attached_to") == tank:
			queue.append(p)
	while not queue.is_empty():
		var part = queue.pop_front()
		if not is_instance_valid(part):
			continue
		var pid: int = part.get_instance_id()
		if seen.has(pid):
			continue
		seen[pid] = true
		out.append(part)
		for port in part.ports:
			var c = port.get("connected_to_part")
			if c != null and is_instance_valid(c) and c is ConnectablePart and not seen.has(c.get_instance_id()):
				queue.append(c)
	return out

## Beer lost to dead-legs when transferring from `source_vessel` to `dest_vessel`.
## Handles BOTH cases and SUMS them:
##  • Same shared network → one solve captures dead-legs on both the source and
##    destination sides (any run that doesn't lead to the destination).
##  • Separate pipe systems → the source's trapped dead-leg PLUS the destination's
##    trapped dead-leg, added together (two pathways = two losses).
## Use at ANY transfer (KO, FV→BBT, FV→filter, BBT→packaging). 0 if no plumbing.
static func network_transfer_loss(source_vessel, dest_vessel) -> float:
	if source_vessel == null or not is_instance_valid(source_vessel):
		return 0.0
	var parts_s: Array = parts_on_tank(source_vessel)
	if parts_s.is_empty():
		return 0.0
	var src_parts: Array = _attached_parts(parts_s, source_vessel)
	if src_parts.is_empty():
		return 0.0

	# Is the destination a tagged stop on the SOURCE's network? Then one solve
	# already accounts for both sides.
	var dest_on_net: bool = false
	if dest_vessel != null and is_instance_valid(dest_vessel):
		for p in parts_s:
			if p.has_meta("network_tank_boundary") and p.get_meta("network_tank_boundary") == dest_vessel:
				dest_on_net = true
				break
	if dest_on_net:
		return PipeNetworkSolver.transfer_dead_leg_gal(parts_s, src_parts, dest_vessel)

	# Separate systems: source-side trapped dead-leg + destination-side trapped.
	var loss: float = PipeNetworkSolver.trapped_dead_leg_gal(parts_s, src_parts)
	if dest_vessel != null and is_instance_valid(dest_vessel):
		var parts_d: Array = parts_on_tank(dest_vessel)
		if not parts_d.is_empty():
			var dst_parts: Array = _attached_parts(parts_d, dest_vessel)
			if not dst_parts.is_empty():
				loss += PipeNetworkSolver.trapped_dead_leg_gal(parts_d, dst_parts)
	return loss

## Parts in `parts` that are directly attached to `vessel` (the BFS seeds).
static func _attached_parts(parts: Array, vessel) -> Array:
	var out: Array = []
	for p in parts:
		if p.has_meta("attached_to") and p.get_meta("attached_to") == vessel:
			out.append(p)
	return out

## Clone the whole plumbing layout on `src_tank` onto `dst_tank`, offset by the
## tank-to-tank position delta so the copy sits in the same relative spot.
## Returns { "ok": bool, "msg": String, "parts": Array }.
static func clone_plumbing(src_tank, dst_tank, consume: bool = true) -> Dictionary:
	var result := { "ok": false, "msg": "", "parts": [] }
	if src_tank == null or dst_tank == null or src_tank == dst_tank:
		result["msg"] = "Pick two different tanks."
		return result
	if not (src_tank is Node2D) or not (dst_tank is Node2D) or src_tank.get_tree() == null:
		result["msg"] = "Tanks not in the scene."
		return result

	var src_parts: Array = parts_on_tank(src_tank)
	if src_parts.is_empty():
		result["msg"] = "%s has no plumbing to copy." % (
			src_tank.get_display_name() if src_tank.has_method("get_display_name") else str(src_tank.name))
		return result

	var scene: Node = src_tank.get_tree().current_scene
	if scene == null:
		result["msg"] = "No active scene."
		return result

	# Optional inventory check: 1 of each part key being cloned.
	if consume:
		var need: Dictionary = {}
		for sp in src_parts:
			need[sp.part_key] = int(need.get(sp.part_key, 0)) + 1
		var pi = src_tank.get_node_or_null("/root/PartsInventory")
		if pi != null:
			var missing: Array = []
			for k in need:
				if pi.get_count(k) < need[k]:
					missing.append("%d× %s" % [need[k] - pi.get_count(k), k])
			if not missing.is_empty():
				result["msg"] = "Need more parts to copy: " + ", ".join(missing)
				return result

	var delta: Vector2 = dst_tank.global_position - src_tank.global_position
	var old_to_new: Dictionary = {}   # old instance_id -> new ConnectablePart
	var new_parts: Array = []

	# Create a matching part for each source part, offset to the target tank.
	for sp in src_parts:
		var np := ConnectablePart.create_part(sp.part_key)
		if np == null:
			continue
		np.length_ft_override = sp.length_ft_override
		np.global_position = sp.global_position + delta
		if sp.has_meta("attached_to"):
			np.set_meta("attached_to", dst_tank)
		if sp.has_meta("network_tank_boundary"):
			np.set_meta("network_tank_boundary", dst_tank)
			if sp.has_meta("network_boundary_port"):
				np.set_meta("network_boundary_port", sp.get_meta("network_boundary_port"))
		if sp.has_meta("capped_ports"):
			np.set_meta("capped_ports", sp.get_meta("capped_ports"))
		scene.add_child(np)
		np.is_open = sp.is_open   # AFTER add_child — _ready() starts valves closed
		new_parts.append(np)
		old_to_new[sp.get_instance_id()] = np

	# Re-create the same port-to-port connections between the new parts.
	var plan: Array = []
	var wired: Dictionary = {}
	for sp in src_parts:
		var np = old_to_new.get(sp.get_instance_id())
		if np == null:
			continue
		for pi_idx in range(sp.ports.size()):
			var other = sp.ports[pi_idx].get("connected_to_part")
			if other == null or not is_instance_valid(other):
				continue
			var other_new = old_to_new.get(other.get_instance_id())
			if other_new == null:
				continue
			var other_port: int = int(sp.ports[pi_idx].get("connected_to_port_index", -1))
			if other_port < 0:
				continue
			var key := "%d:%d" % [mini(sp.get_instance_id(), other.get_instance_id()), maxi(sp.get_instance_id(), other.get_instance_id())]
			if wired.has(key):
				continue
			wired[key] = true
			plan.append([np, pi_idx, other_new, other_port])

	src_tank.get_tree().create_timer(0.0).timeout.connect(func(): _finalize_wiring(plan))

	if consume:
		var pi2 = src_tank.get_node_or_null("/root/PartsInventory")
		if pi2 != null and pi2.has_method("place_on_floor"):
			for sp in src_parts:
				pi2.place_on_floor(sp.part_key)

	result["ok"] = true
	result["parts"] = new_parts
	result["msg"] = "Copied %d parts to %s." % [new_parts.size(),
		dst_tank.get_display_name() if dst_tank.has_method("get_display_name") else str(dst_tank.name)]
	return result
