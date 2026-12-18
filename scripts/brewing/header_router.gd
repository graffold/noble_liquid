# header_router.gd — lay ONE shared header between picked tanks / equipment.
#
# Redesign 2026-11-25 (user): pick 2+ tanks → the game joins them all:
#
#     [FV 1]        [FV 2]        [FV 3]
#       ⊗             ⊗             ⊗        ← butterfly valve right on the cone
#  ⊗══ T ═══════════ T ═══════════ T ══⊗    ← header right under it; ⊗ = valve
#                                       ║    ← riser (elbows) when tanks sit
#  ⊗══ T ═══════════ T ═══════════════ ╝      on another row (snakes L↔R)
#       ⊗             ⊗
#     [BBT 1]       [BBT 2]
#
# • Per tank (user 11-25, "closer to the tanks"): cone valve → upright butterfly
#   valve (open) → T, touching; the player cuts runs and inserts parts afterwards.
# • Order comes from where things sit on the floor, never from click order.
# • Rows = valves within ROW_TOL_PX of each other in height. Each row's header
#   sits a valve + T under its lowest valve (higher tanks get a short pipe
#   between their valve and T); rows are chained with a
#   riser off to the side (right, then left, then right…).
# • Every straight is ONE pipe of exactly the gap (PipePart.span_px) with its
#   real length in length_ft_override (dead-leg volume).
# • NOT free (user 11-26): Ts, valves, elbows, a T→Cross come out of the
#   PartsInventory; pipe runs use stocked pipe by length (3-ft sections; 6/9-ft
#   pieces get cut). Connect is refused with "Need …" when stock is short.
# • Each line ends in a BUTTERFLY VALVE at both ends (user 11-25), shut, so a
#   hose can hook on there and use the header as a pathway.
# • A tank already on a header can join ANOTHER one: its header T becomes a
#   Cross (free) and a new drop runs from the Cross down to the new line.
#
# Two phases so plumbing mode can preview before building:
#   plan(valves)        → { ok, msg, items, links, tank_links }   (no nodes)
#   build(plan, scene)  → real ConnectableParts, wired next frame
extends RefCounted
class_name HeaderRouter

const PX_PER_FT := 18.0        # same floor scale as PipeAutoRouter
const ROW_TOL_PX := 48.0       # valves closer than this in height = one row
const DROP_MIN_PX := 56.0      # (old drop-pipe gap — unused since the drop became valve + T)
const RISER_GAP_PX := 60.0     # riser sits this far past the row ends
const MIN_RUN_PX := 4.0        # shortest pipe the router will lay

## Valve ids a header prefers on a piece of equipment, best first.
const VALVE_PREF := ["bottom_cone", "filter_inlet", "bottom_drain"]

# ─── What can be picked ───────────────────────────────────────────────────

## Equipment that can join a header: everything on the main network scan that
## has a TankValve to plug into (fermentors, brites, the KO kettle/whirlpool,
## filters, packaging lines).
static func pickable_equipment(tree: SceneTree) -> Array:
	var out: Array = []
	for e in PipeAutoRouter.all_network_tanks(tree):
		if not valves_of(e).is_empty():
			out.append(e)
	return out

static func valves_of(equip: Node) -> Array:
	var out: Array = []
	if equip == null or not is_instance_valid(equip):
		return out
	for c in equip.get_children():
		if c is TankValve and c.valve_id in VALVE_PREF + ["filter_outlet", "racking_arm"]:
			out.append(c)
	return out

## The valve a header plugs into when the player clicks the equipment body.
static func default_valve(equip: Node) -> TankValve:
	var vs: Array = valves_of(equip)
	for want in VALVE_PREF:
		for v in vs:
			if v.valve_id == want:
				return v
	return vs[0] if not vs.is_empty() else null

static func display_name(equip: Node) -> String:
	if equip != null and equip.has_method("get_display_name"):
		return str(equip.get_display_name())
	return str(equip.name) if equip != null else "?"

## HoseSystem owner type — MUST match HoseDrag._get_owner_type so a valve has
## one port id no matter who plugs into it.
static func owner_type(o: Node) -> String:
	if o is Vessel:
		return "vessel"
	if o.has_method("can_receive"):
		return "yeast_keg"
	if o.has_method("clean"):
		return "fermentor"
	if o.has_method("receive_batch"):
		return "bright_tank"
	return "equipment"

static func _hose_system(tree: SceneTree) -> Node:
	var hs = tree.get_nodes_in_group("hose_system")
	if not hs.is_empty():
		return hs[0]
	return tree.root.get_node_or_null("HoseSystem")

## Something (hose, part, another header) already plugged into this valve?
static func valve_in_use(valve: TankValve) -> bool:
	if valve == null or not valve.is_inside_tree():
		return false
	if valve.port_connected:
		return true
	var hs = _hose_system(valve.get_tree())
	if hs == null:
		return false
	var o: Node = valve.get_parent()
	for pid in hs.ports:
		var info = hs.ports[pid]
		if info.owner_node == o and str(info.valve_id) == valve.valve_id and info.is_occupied:
			return true
	return false

## A tank valve that already feeds a header: walk down its drop to the header
## fitting and say how a 2nd header can hang off it.
## {} = not on a header (a hose / hand-built parts) or no way down.
## { fitting, swap (T → Cross first), down (world point of the Cross's down port) }
static func header_branch(valve: TankValve) -> Dictionary:
	if valve == null or not valve.is_inside_tree():
		return {}
	var tree: SceneTree = valve.get_tree()
	var hs = _hose_system(tree)
	var cur: ConnectablePart = null
	var came := -1
	for p in tree.get_nodes_in_group("connectable_parts"):
		if not (p is ConnectablePart) or p.is_queued_for_deletion():
			continue
		for i in range(p.ports.size()):
			if PipeEditor._tank_valve_on(p, i, hs) == valve:
				cur = p
				came = i
				break
		if cur != null:
			break
	var xp: Array = _ports_of("cross_fitting", 0)       # N, E, S, W
	for guard in range(40):
		if cur == null or came < 0:
			return {}
		var pp: Array = cur._get_port_positions()
		var dirs: Array = pp.map(func(q): return PipeEditor._dir(q))
		var nxt := -1                                     # port to leave by
		if cur.part_key in ["t_fitting", "cross_fitting"]:
			var down: int = dirs.find(Vector2.DOWN)
			var down_used: bool = down >= 0 and cur.ports[down].get("connected_to_part") != null
			if dirs[came] == Vector2.UP and dirs.has(Vector2.LEFT) and dirs.has(Vector2.RIGHT) and not down_used:
				return {"fitting": cur, "swap": cur.part_key != "cross_fitting",
					"down": cur.global_position + xp[2]}
			nxt = down if down_used else -1
		elif pp.size() == 2:
			nxt = 1 - came
		if nxt < 0:
			return {}
		var n = cur.ports[nxt].get("connected_to_part")
		if n == null or not is_instance_valid(n):
			return {}
		came = int(cur.ports[nxt].get("connected_to_port_index", -1))
		cur = n
	return {}

## Unplug every part hooked to `equip`'s valves (a moved tank — user rule: moving
## a connected tank disconnects it; its drop / T stay where they were and the
## open end drains until reconnected). Returns how many links were cut.
static func disconnect_equipment(equip: Node) -> int:
	if equip == null or not is_instance_valid(equip) or not equip.is_inside_tree():
		return 0
	var tree: SceneTree = equip.get_tree()
	var hs = _hose_system(tree)
	if hs == null:
		return 0
	var cut := 0
	for p in tree.get_nodes_in_group("connectable_parts"):
		if not (p is ConnectablePart) or p.is_queued_for_deletion():
			continue
		for i in range(p.ports.size()):
			var v: TankValve = PipeEditor._tank_valve_on(p, i, hs)
			if v == null or v.get_parent() != equip:
				continue
			hs.disconnect_port(str(p.ports[i].get("port_id", "")))
			p.ports[i]["is_occupied"] = false
			for m in ["attached_to", "network_tank_boundary"]:
				if p.has_meta(m) and p.get_meta(m) == equip:
					p.remove_meta(m)
			if int(p.get_meta("network_boundary_port", -1)) == i:
				p.remove_meta("network_boundary_port")
			p.queue_redraw()
			cut += 1
	return cut

## "" = this valve can go on a new header (free, or already on one we can
## branch off); else why not.
static func join_blocker(valve: TankValve) -> String:
	if not valve_in_use(valve):
		return ""
	if not header_branch(valve).is_empty():
		return ""
	return "%s's valve already has a hose or parts on it." % display_name(valve.get_parent())

# ─── Planning ─────────────────────────────────────────────────────────────

## Port offsets of a part shape, without putting a node in the tree.
static func _ports_of(key: String, orientation: int, span: float = 0.0) -> Array:
	var n: ConnectablePart = ConnectablePart.create_part(key)
	n.part_key = key            # Ts / elbows only set it in _ready (PORT_SCALE)
	n.set("orientation", orientation)
	if span > 0.0:
		n.set("span_px", span)
	var pp: Array = n._get_port_positions()
	n.free()
	return pp

## Index of the port pointing most along `dir`.
static func _port_toward(pp: Array, dir: Vector2) -> int:
	var best := 0
	var best_d := -INF
	for i in range(pp.size()):
		var d: float = (pp[i] as Vector2).normalized().dot(dir)
		if d > best_d:
			best_d = d
			best = i
	return best

## Plan a header through `valves` (TankValves). Nothing is created.
## items[i] = { key, orientation, span, pos, ft, ports (global), caps }
## links[k] = [item_a, port_a, item_b, port_b]; tank_links[k] = [item, port, valve]
static func plan(valves: Array) -> Dictionary:
	var res := {"ok": false, "msg": "", "items": [], "links": [], "tank_links": [],
		"pipe_ft": 0.0, "tees": 0, "elbows": 0}
	var seen: Dictionary = {}
	var entries: Array = []
	for v in valves:
		if v == null or not is_instance_valid(v) or not (v is TankValve) or seen.has(v):
			continue
		seen[v] = true
		if valve_in_use(v):
			var br: Dictionary = header_branch(v)
			if br.is_empty():
				res["msg"] = "%s's valve already has a hose or parts on it." % display_name(v.get_parent())
				return res
			# rides its existing header fitting: x = that fitting, drop starts at the Cross
			entries.append({"valve": v, "pos": v.global_position, "x": br["fitting"].global_position.x,
				"low": br["down"].y, "anchor": br})
		else:
			entries.append({"valve": v, "pos": v.global_position, "x": v.global_position.x,
				"low": v.global_position.y})
	if entries.size() < 2:
		res["msg"] = "Pick at least two tanks."
		return res

	# ── rows: by height, then left → right ──
	entries.sort_custom(func(a, b): return a["pos"].y < b["pos"].y)
	var rows: Array = []
	for e in entries:
		if rows.is_empty() or e["pos"].y - rows[-1][0]["pos"].y > ROW_TOL_PX:
			rows.append([e])
		else:
			rows[-1].append(e)
	for row in rows:
		row.sort_custom(func(a, b): return a["x"] < b["x"])

	var items: Array = []
	var links: Array = []
	var tank_links: Array = []
	var tp: Array = _ports_of("t_fitting", 1)        # A left, B right, C up
	var t_a: Vector2 = tp[0]
	var t_b: Vector2 = tp[1]
	var t_c: Vector2 = tp[2]

	var add_item = func(key: String, orient: int, pos: Vector2, span: float) -> int:
		var pp: Array = _ports_of(key, orient, span)
		var g: Array = []
		for p in pp:
			g.append(pos + p)
		items.append({"key": key, "orientation": orient, "span": span, "pos": pos,
			"ft": maxf(span / PX_PER_FT, 0.25) if span > 0.0 else -1.0,
			"ports": g, "local": pp, "caps": []})
		return items.size() - 1
	# A straight pipe between two port points on one line.
	var add_pipe = func(a: Vector2, b: Vector2) -> int:
		var horiz: bool = absf(a.y - b.y) < 0.5
		var span: float = absf(b.x - a.x) if horiz else absf(b.y - a.y)
		return add_item.call("pipe_3ft", 0 if horiz else 1, (a + b) * 0.5, span)

	# Drop (user 11-25 "closer to the tanks"): tank valve ── upright butterfly
	# valve ── T, touching. A tank sitting higher in the row gets a short pipe
	# between its valve and its T so every T lands on the one header line.
	var vp1: Array = _ports_of("butterfly_valve", 1)  # A top, B bottom
	var drop_len: float = (vp1[1].y - vp1[0].y) - t_c.y

	var row_ts: Array = []        # per row: Array of T item indices (left → right)
	var row_y: Array = []
	for row in rows:
		var max_y: float = -INF
		for e in row:
			max_y = maxf(max_y, e["low"])
		var hy: float = max_y + drop_len
		for e in row:                 # no filler pipe shorter than MIN_RUN
			var gap: float = max_y - e["low"]
			if gap > 0.5 and gap < MIN_RUN_PX:
				hy += MIN_RUN_PX
				break
		var ts: Array = []
		for i in range(row.size()):
			var e: Dictionary = row[i]
			var v: Vector2 = Vector2(e["x"], e["low"])
			if i > 0:
				var prev_x: float = row[i - 1]["x"]
				if (v.x + t_a.x) - (prev_x + t_b.x) < MIN_RUN_PX:
					res["msg"] = "%s and %s sit too close side by side for a T each." % [
						display_name(row[i - 1]["valve"].get_parent()), display_name(e["valve"].get_parent())]
					return res
			var ti: int = add_item.call("t_fitting", 1, Vector2(v.x, hy), 0.0)
			# drop: tank valve (or Cross) ── butterfly valve (open) ── [pipe] ── T branch
			var di: int = add_item.call("butterfly_valve", 1, v - vp1[0], 0.0)
			items[di]["open"] = true
			if e.has("anchor"):
				var br: Dictionary = e["anchor"]
				var fit: Node2D = br["fitting"]
				var xi: int = add_item.call("cross_fitting", 0, fit.global_position, 0.0)
				items[xi]["existing"] = fit
				items[xi]["swap"] = br["swap"]
				links.append([xi, 2, di, 0])
			else:
				tank_links.append([di, 0, e["valve"]])
			var vbot: Vector2 = items[di]["ports"][1]
			var t_top := Vector2(v.x, hy + t_c.y)
			if t_top.y - vbot.y > 0.5:
				var fi: int = add_pipe.call(vbot, t_top)
				links.append([di, 1, fi, 0])
				links.append([fi, 1, ti, 2])
			else:
				links.append([di, 1, ti, 2])
			if not ts.is_empty():
				var pt: int = ts[-1]
				var pi: int = add_pipe.call(items[pt]["ports"][1], items[ti]["ports"][0])
				links.append([pt, 1, pi, 0])
				links.append([pi, 1, ti, 0])
			ts.append(ti)
		row_ts.append(ts)
		row_y.append(hy)

	# ── risers: row r → row r+1, right side first, then alternating ──
	for r in range(rows.size() - 1):
		var right: bool = r % 2 == 0
		var a_t: int = row_ts[r][-1] if right else row_ts[r][0]
		var b_t: int = row_ts[r + 1][-1] if right else row_ts[r + 1][0]
		var side_port: int = 1 if right else 0
		var pa: Vector2 = items[a_t]["ports"][side_port]
		var pb: Vector2 = items[b_t]["ports"][side_port]
		var x: float = (maxf(pa.x, pb.x) + RISER_GAP_PX) if right else (minf(pa.x, pb.x) - RISER_GAP_PX)
		var back: Vector2 = Vector2.LEFT if right else Vector2.RIGHT    # toward the rows
		var e1: int = add_item.call("elbow_90", ElbowPart.orientation_for(back, Vector2.DOWN), Vector2(x, row_y[r]), 0.0)
		var e2: int = add_item.call("elbow_90", ElbowPart.orientation_for(Vector2.UP, back), Vector2(x, row_y[r + 1]), 0.0)
		var e1_back: int = _port_toward(items[e1]["local"], back)
		var e1_down: int = _port_toward(items[e1]["local"], Vector2.DOWN)
		var e2_up: int = _port_toward(items[e2]["local"], Vector2.UP)
		var e2_back: int = _port_toward(items[e2]["local"], back)
		var h1: int = add_pipe.call(pa, items[e1]["ports"][e1_back])
		var vr: int = add_pipe.call(items[e1]["ports"][e1_down], items[e2]["ports"][e2_up])
		var h2: int = add_pipe.call(items[e2]["ports"][e2_back], pb)
		# pipe port 0 is always its left / top end
		links.append([a_t, side_port, h1, 0 if right else 1])
		links.append([h1, 1 if right else 0, e1, e1_back])
		links.append([e1, e1_down, vr, 0])
		links.append([vr, 1, e2, e2_up])
		links.append([e2, e2_back, h2, 1 if right else 0])
		links.append([h2, 0 if right else 1, b_t, side_port])

	# ── sanity: every pipe has a real length; a shut valve on each line end ──
	var used: Dictionary = {}
	for l in links:
		used["%d:%d" % [l[0], l[1]]] = true
		used["%d:%d" % [l[2], l[3]]] = true
	var ft := 0.0
	var end_ports: Array = []
	for i in range(items.size()):
		var it: Dictionary = items[i]
		if it["key"] == "pipe_3ft":
			if it["span"] < MIN_RUN_PX:
				res["msg"] = "Tanks are too close together to run pipe between them."
				return res
			ft += it["ft"]
		elif it["key"] == "t_fitting":
			res["tees"] += 1
			for p in [0, 1]:
				if not used.has("%d:%d" % [i, p]):
					end_ports.append([i, p])
		elif it["key"] == "elbow_90":
			res["elbows"] += 1
	# End valves: butterfly, level, its inner port on the T's open end.
	var vp: Array = _ports_of("butterfly_valve", 0)       # A left, B right
	for ep in end_ports:
		var tpos: Vector2 = items[ep[0]]["ports"][ep[1]]
		var out_dir: Vector2 = PipeEditor._dir(items[ep[0]]["local"][ep[1]])
		var inner: int = _port_toward(vp, -out_dir)
		var vi: int = add_item.call("butterfly_valve", 0, tpos - vp[inner], 0.0)
		items[vi]["closed"] = true
		links.append([ep[0], ep[1], vi, inner])
	res["end_valves"] = end_ports.size()
	res["ok"] = true
	res["items"] = items
	res["links"] = links
	res["tank_links"] = tank_links
	res["pipe_ft"] = ft
	var crosses: int = items.filter(func(it): return it.has("existing") and it.get("swap", false)).size()
	res["msg"] = "%d tanks · %d T · %d valve · %d elbow · %.0f ft of pipe" % [
		entries.size(), res["tees"], entries.size() + end_ports.size(), res["elbows"], ft]
	if items.any(func(it): return it.has("existing")):
		res["msg"] += " · 2nd header off a Cross"
	# What it takes out of the parts inventory (user 11-26: not free).
	var cost := {}
	var sections := 0
	for it in items:
		if it.has("existing"):
			continue
		if it["key"] == "pipe_3ft":
			sections += maxi(1, ceili(float(it["ft"]) / 3.0 - 0.001))
		else:
			cost[it["key"]] = int(cost.get(it["key"], 0)) + 1
	if crosses > 0:
		cost["cross_fitting"] = int(cost.get("cross_fitting", 0)) + crosses
	res["cost"] = cost
	res["pipe_sections"] = sections
	return res

# ─── Inventory (user 11-26: Connect takes its parts out of the inventory) ──

## 3-ft pipe sections each stocked pipe covers. A run uses ceil(ft / 3)
## sections; longer pieces get cut to fit (no refunds for offcuts).
const PIPE_STOCK := {"pipe_9ft": 3, "pipe_6ft": 2, "pipe_3ft": 1}

static func _inv(tree: SceneTree) -> Node:
	return tree.root.get_node_or_null("PartsInventory") if tree != null else null

static func _pipe_sections_owned(inv: Node) -> int:
	var n := 0
	for k in PIPE_STOCK:
		n += int(inv.get_count(k)) * int(PIPE_STOCK[k])
	return n

## "" when everything the plan needs is in stock, else e.g.
## "Need 2 more T, 1 more Valve, 6 ft more pipe".
static func missing(tree: SceneTree, p: Dictionary) -> String:
	var inv: Node = _inv(tree)
	if inv == null or not p.get("ok", false):
		return ""
	var short: Array = []
	var cost: Dictionary = p.get("cost", {})
	for k in cost:
		var lack: int = int(cost[k]) - int(inv.get_count(k))
		if lack > 0:
			short.append("%d more %s" % [lack, PipeEditor.label(k)])
	var pipe_lack: int = int(p.get("pipe_sections", 0)) - _pipe_sections_owned(inv)
	if pipe_lack > 0:
		short.append("%d ft more pipe" % (pipe_lack * 3))
	return "" if short.is_empty() else "Need " + ", ".join(short) + " — craft or buy them first."

## Take `sections` 3-ft pipe sections out of stock: biggest pieces first, and a
## bigger piece gets cut when no small one is left.
static func _take_pipe(inv: Node, sections: int) -> void:
	var left: int = sections
	for k in ["pipe_9ft", "pipe_6ft", "pipe_3ft"]:
		var s: int = PIPE_STOCK[k]
		while left >= s and inv.get_count(k) > 0:
			inv.place_on_floor(k)
			left -= s
	while left > 0:
		var took := false
		for k in ["pipe_3ft", "pipe_6ft", "pipe_9ft"]:
			if inv.get_count(k) > 0:
				inv.place_on_floor(k)
				left -= int(PIPE_STOCK[k])
				took = true
				break
		if not took:
			break

# ─── Building ─────────────────────────────────────────────────────────────

## Create the planned parts in `scene` (wired one frame later — port ids
## register deferred from ConnectablePart._ready). Fittings + valves come out of
## the PartsInventory (placed "on the floor", back DIRTY if removed); pipe uses
## stocked pipe by length. Nothing is built if anything is short.
## Returns the new parts.
static func build(p: Dictionary, scene: Node) -> Array:
	var nodes: Array = []
	if not p.get("ok", false) or scene == null:
		return nodes
	var why: String = missing(scene.get_tree(), p)
	if why != "":
		push_warning("[HeaderRouter] not built — %s" % why)
		return nodes
	var inv: Node = _inv(scene.get_tree())
	# Existing header fittings first (T → Cross from stock); bail out if one can't.
	var existing: Dictionary = {}
	for k in range(p["items"].size()):
		var it: Dictionary = p["items"][k]
		if not it.has("existing"):
			continue
		var fit = it["existing"]
		if not is_instance_valid(fit):
			return []
		if it.get("swap", false):
			var r: Dictionary = PipeEditor.swap_part(fit, "cross_fitting", inv == null)
			if not r.get("ok", false):
				push_warning("[HeaderRouter] T -> Cross failed: %s" % r.get("msg", ""))
				return []
			fit = r["part"]
		var caps: Array = fit.get_meta("capped_ports", [])
		if caps.has(2):
			caps = caps.duplicate()
			caps.erase(2)
			fit.set_meta("capped_ports", caps)
		existing[k] = fit
	for k in range(p["items"].size()):
		var it: Dictionary = p["items"][k]
		if existing.has(k):
			nodes.append(existing[k])
			continue
		var n: ConnectablePart = ConnectablePart.create_part(it["key"])
		n.set("orientation", it["orientation"])
		if it["span"] > 0.0:
			n.set("span_px", it["span"])
			n.length_ft_override = it["ft"]
		# Pipe runs are paid for by length below (no 1:1 refund); every fitting /
		# valve is one inventory part, so it goes back dirty if taken out.
		n.free_part = inv == null or it["key"] == "pipe_3ft"
		if not n.free_part:
			inv.place_on_floor(it["key"])
		if not (it["caps"] as Array).is_empty():
			n.set_meta("capped_ports", (it["caps"] as Array).duplicate())
		n.global_position = it["pos"]
		scene.add_child(n)
		if it.get("closed", false):
			n.is_open = false          # line-end valve: shut until a hose goes on
		elif it.get("open", false):
			n.is_open = true           # tank drop valve (AFTER add_child — _ready shuts valves)
		nodes.append(n)
	if inv != null:
		_take_pipe(inv, int(p.get("pipe_sections", 0)))
	var links: Array = p["links"]
	var tank_links: Array = p["tank_links"]
	# Two timers deep: a T → Cross swap wires its own links on the first one.
	var tree: SceneTree = scene.get_tree()
	tree.create_timer(0.0).timeout.connect(func():
		tree.create_timer(0.0).timeout.connect(func(): _wire(nodes, links, tank_links)))
	return nodes

static func _wire(nodes: Array, links: Array, tank_links: Array) -> void:
	for l in links:
		var a = nodes[l[0]]
		var b = nodes[l[2]]
		if is_instance_valid(a) and is_instance_valid(b):
			a.connect_port(l[1], b, l[3])
	for tl in tank_links:
		var part = nodes[tl[0]]
		if is_instance_valid(part) and is_instance_valid(tl[2]):
			link_part_to_valve(part, tl[1], tl[2])

## Plug part port `i` into a tank valve through HoseSystem (the way the parts
## builder / save relink do) and tag the part as that tank's network stop.
static func link_part_to_valve(part: ConnectablePart, i: int, valve: TankValve) -> bool:
	if i < 0 or i >= part.ports.size() or part.ports[i].get("is_occupied", false):
		return false
	var hs = _hose_system(part.get_tree())
	if hs == null:
		return false
	var part_port: String = str(part.ports[i].get("port_id", ""))
	if part_port == "" or not hs.ports.has(part_port):
		return false
	var tank: Node = valve.get_parent()
	var ot: String = owner_type(tank)
	var tank_port: String = "%s_%s_%d" % [ot, valve.valve_id, tank.get_instance_id()]
	if not hs.ports.has(tank_port):
		tank_port = hs.register_port(tank, ot, valve.valve_id, valve.global_position)
	if hs.ports[tank_port].is_occupied:
		return false
	if not hs.connect_hose(tank_port, part_port):
		return false
	part.ports[i]["is_occupied"] = true
	part.set_meta("attached_to", tank)
	part.set_meta("network_tank_boundary", tank)
	part.set_meta("network_boundary_port", i)
	part.queue_redraw()
	return true
