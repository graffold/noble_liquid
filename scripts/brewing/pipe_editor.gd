# pipe_editor.gd — edit a laid header in place (step 2 of the 2026-11-25 redesign).
#
#   insert_on_pipe(pipe, point, key)  cut an exact-length pipe where you clicked
#                                     and put a part in; the pipe becomes two
#   swap_part(part, key)              T ⇄ Cross, valve ⇄ sight glass … same
#                                     spot, same links; the pipes next to it
#                                     stretch / shrink to meet the new ports
#   remove_part(part)                 take an inline part out, the pipe rejoins
#
# Rules (user): auto-laid header pipe is free; parts you put in come from the
# parts inventory (placed "on the floor"); parts you take out go back dirty.
# Welded pipe (HardPipe) is cut and welded up again: that takes rods and time, and what
# comes out is scrap. The pieces that go in are welded too, and as dirty as the pipe was.
# A T / Cross put into a run leaves its extra port(s) OPEN — beer drains there
# until you hang something on it.
extends RefCounted
class_name PipeEditor

const MIN_RUN_PX := 4.0
const INSERTABLE := ["butterfly_valve", "sight_glass_part", "t_fitting", "cross_fitting"]
## Orientations a part can take (first one that fits wins).
const ORIENTS := {
	"butterfly_valve": [0, 1], "sight_glass_part": [0, 1],
	"t_fitting": [0, 1, 2, 3], "cross_fitting": [0], "elbow_90": [0, 2, 4, 5],
}

static func label(key: String) -> String:
	match key:
		"butterfly_valve": return "Valve"
		"sight_glass_part": return "Sight Glass"
		"t_fitting": return "T"
		"cross_fitting": return "Cross"
		"elbow_90": return "Elbow"
		"pipe_3ft", "pipe_6ft", "pipe_9ft": return "Pipe"
	return key

static func owned(tree: SceneTree, key: String) -> int:
	var pi = tree.root.get_node_or_null("PartsInventory")
	return int(pi.get_count(key)) if pi != null else 0

static func is_run_pipe(part) -> bool:
	return part is PipePart and float(part.span_px) > 0.0

# ─── Geometry helpers ─────────────────────────────────────────────────────

static func gport(part: ConnectablePart, i: int) -> Vector2:
	return part.to_global(part._get_port_positions()[i])

static func _dir(v: Vector2) -> Vector2:
	if absf(v.x) >= absf(v.y):
		return Vector2.RIGHT if v.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if v.y >= 0.0 else Vector2.UP

## What sits on each port: {"part", "port"} | {"valve"} (a tank) | {}.
static func neighbors(part: ConnectablePart) -> Array:
	var out: Array = []
	var hs = HeaderRouter._hose_system(part.get_tree())
	for i in range(part.ports.size()):
		var c = part.ports[i].get("connected_to_part")
		if c != null and is_instance_valid(c):
			out.append({"part": c, "port": int(part.ports[i].get("connected_to_port_index", -1))})
			continue
		var v = _tank_valve_on(part, i, hs)
		out.append({"valve": v} if v != null else {})
	return out

static func _tank_valve_on(part: ConnectablePart, i: int, hs) -> TankValve:
	if hs == null or not part.ports[i].get("is_occupied", false):
		return null
	var pid: String = str(part.ports[i].get("port_id", ""))
	if pid == "" or not hs.ports.has(pid):
		return null
	var info = hs.ports[pid]
	if not info.is_occupied or not hs.ports.has(info.connected_to):
		return null
	var other = hs.ports[info.connected_to]
	var o = other.owner_node
	if o == null or not is_instance_valid(o) or o is ConnectablePart:
		return null
	for c in o.get_children():
		if c is TankValve and c.valve_id == str(other.valve_id):
			return c
	return null

## Orientation of `key` whose ports point along every direction in `need`
## (unit vectors). `prefer` first if it fits. -1 = none.
static func _orient_covering(key: String, need: Array, prefer: int = -1) -> int:
	var opts: Array = (ORIENTS.get(key, [0]) as Array).duplicate()
	if prefer >= 0 and opts.has(prefer):
		opts.erase(prefer)
		opts.push_front(prefer)
	for o in opts:
		var dirs: Array = []
		for p in HeaderRouter._ports_of(key, o):
			dirs.append(_dir(p))
		var ok := true
		for d in need:
			if not dirs.has(d):
				ok = false
				break
		if ok:
			return o
	return -1

# ─── Building blocks ──────────────────────────────────────────────────────

static func _spawn(scene: Node, key: String, orient: int, pos: Vector2, span: float = 0.0,
		free: bool = true) -> ConnectablePart:
	var n: ConnectablePart = ConnectablePart.create_part(key)
	n.set("orientation", orient)
	if span > 0.0:
		n.set("span_px", span)
		n.length_ft_override = maxf(span / HeaderRouter.PX_PER_FT, 0.25)
	n.free_part = free
	n.global_position = pos
	scene.add_child(n)
	if not free:
		var pi = scene.get_tree().root.get_node_or_null("PartsInventory")
		if pi != null:
			pi.place_on_floor(key)
	var pdef = PartsDatabase.get_part_by_key(key)
	if pdef != null and pdef.can_open_close:
		n.is_open = true   # AFTER add_child (_ready shuts valves) — a new valve starts OPEN
	return n

## A straight run pipe between two points on one line (port 0 = left / top).
static func _spawn_run(scene: Node, a: Vector2, b: Vector2) -> ConnectablePart:
	var horiz: bool = absf(a.y - b.y) < 0.5
	var span: float = absf(b.x - a.x) if horiz else absf(b.y - a.y)
	return _spawn(scene, "pipe_3ft", 0 if horiz else 1, (a + b) * 0.5, span, true)

## Unplug a part from everything and remove it (inventory: back dirty unless free).
static func _take_out(part: ConnectablePart) -> void:
	var hs = HeaderRouter._hose_system(part.get_tree())
	for i in range(part.ports.size()):
		part.disconnect_port(i)
		var pid: String = str(part.ports[i].get("port_id", ""))
		if hs != null and pid != "":
			if hs.ports.has(pid) and hs.ports[pid].is_occupied:
				hs.disconnect_port(pid)      # a tank link (disconnect_port skips those once cleared)
			hs.unregister_port(pid)
	HardPipe.put_away(part)
	part.remove_from_group("connectable_parts")
	part.queue_free()

## Move one end of a run pipe to `to` (other end stays). False if it can't.
static func _can_move_end(pipe, port: int, to: Vector2) -> bool:
	if not is_run_pipe(pipe):
		return false
	var far: Vector2 = gport(pipe, 1 - port)
	var d: Vector2 = to - far
	var horiz: bool = pipe.orientation == 0
	if (horiz and absf(d.y) > 0.5) or (not horiz and absf(d.x) > 0.5):
		return false
	var span: float = absf(d.x) if horiz else absf(d.y)
	if span < MIN_RUN_PX:
		return false
	# the far end must stay on the same side (port 0 = left / top)
	return (d.x if horiz else d.y) * (1.0 if port == 1 else -1.0) > 0.0

static func _move_end(pipe, port: int, to: Vector2) -> void:
	var far: Vector2 = gport(pipe, 1 - port)
	var horiz: bool = pipe.orientation == 0
	var span: float = absf(to.x - far.x) if horiz else absf(to.y - far.y)
	pipe.span_px = span
	pipe.length_ft_override = maxf(span / HeaderRouter.PX_PER_FT, 0.25)
	pipe.global_position = (far + to) * 0.5
	var hs = HeaderRouter._hose_system(pipe.get_tree())
	if hs != null:
		for i in range(pipe.ports.size()):
			var pid: String = str(pipe.ports[i].get("port_id", ""))
			if pid != "" and hs.ports.has(pid):
				hs.update_port_position(pid, gport(pipe, i))
	pipe.queue_redraw()

## `p` hangs only off `from` (no other part, tank or hose on it) — it can slide.
static func _loose_end(p: ConnectablePart, from: ConnectablePart) -> bool:
	if is_run_pipe(p):
		return false
	for nb in neighbors(p):
		if nb.is_empty():
			continue
		if not (nb.has("part") and nb["part"] == from):
			return false
	for q in p.ports:
		if q.get("is_occupied", false) and q.get("connected_to_part") == null:
			return false          # a hose on it
	return true

static func _shift(p: ConnectablePart, d: Vector2) -> void:
	p.global_position += d
	var hs = HeaderRouter._hose_system(p.get_tree())
	if hs != null:
		for i in range(p.ports.size()):
			var pid: String = str(p.ports[i].get("port_id", ""))
			if pid != "" and hs.ports.has(pid):
				hs.update_port_position(pid, gport(p, i))
	p.queue_redraw()

## Wire next frame (new parts register their ports deferred).
## joins: [part, port, nb] with nb = neighbors() entry.
static func _wire_later(tree: SceneTree, joins: Array) -> void:
	tree.create_timer(0.0).timeout.connect(func(): _do_wire(joins))

static func _do_wire(joins: Array) -> void:
	for j in joins:
		var p = j[0]
		var nb: Dictionary = j[2]
		if not is_instance_valid(p):
			continue
		if nb.has("part") and is_instance_valid(nb["part"]):
			p.connect_port(j[1], nb["part"], nb["port"])
		elif nb.has("valve") and is_instance_valid(nb["valve"]):
			HeaderRouter.link_part_to_valve(p, j[1], nb["valve"])

## The pieces that take a welded pipe's place are welded as well.
static func _as_was(was: ConnectablePart, pieces: Array) -> void:
	for p: ConnectablePart in pieces:
		p.welded = was.welded
		p.soil = was.soil
		p.clean_at = was.clean_at
		p.holds = was.holds.duplicate()

## The meters on `parts` move to the piece that takes their place (one of each kind fits there).
static func _lift_meters(parts: Array) -> Array:
	var up := []
	for p: ConnectablePart in parts:
		for m: Dictionary in p.meters.duplicate():
			if not up.any(func(u: Dictionary) -> bool: return u["type"] == m["type"]):
				up.append(m)
				p.meters.erase(m)
	return up

static func _set_meters(part: ConnectablePart, up: Array) -> void:
	part.meters = up
	PipeMeters.show_on(part)

# ─── Insert ───────────────────────────────────────────────────────────────

## Cut `pipe` at `point` (world) and put a `key` part in. `branch` = which way a
## T's branch points (default down on a level pipe, right on an upright one).
static func insert_on_pipe(pipe, point: Vector2, key: String, branch: Vector2 = Vector2.ZERO) -> Dictionary:
	if not is_run_pipe(pipe):
		return {"ok": false, "msg": "Parts go into the header's long pipes."}
	if not INSERTABLE.has(key):
		return {"ok": false, "msg": "%s can't go in the middle of a pipe." % label(key)}
	var tree: SceneTree = pipe.get_tree()
	if owned(tree, key) < 1:
		return {"ok": false, "msg": "You don't have a %s — craft or buy one first." % label(key)}
	var horiz: bool = pipe.orientation == 0
	var axis: Vector2 = Vector2.RIGHT if horiz else Vector2.DOWN
	var need: Array = [-axis, axis]
	if key == "t_fitting":
		need.append(branch if branch != Vector2.ZERO else (Vector2.DOWN if horiz else Vector2.RIGHT))
	var o: int = _orient_covering(key, need)
	if o < 0:
		return {"ok": false, "msg": "%s doesn't fit that way." % label(key)}
	var pp: Array = HeaderRouter._ports_of(key, o)
	var ia: int = HeaderRouter._port_toward(pp, -axis)
	var ib: int = HeaderRouter._port_toward(pp, axis)
	var la: float = (pp[ia] as Vector2).dot(axis)       # < 0
	var lb: float = (pp[ib] as Vector2).dot(axis)       # > 0
	var e0: Vector2 = gport(pipe, 0)
	var e1: Vector2 = gport(pipe, 1)
	var span: float = float(pipe.span_px)
	var lo: float = MIN_RUN_PX - la
	var hi: float = span - MIN_RUN_PX - lb
	if lo > hi:
		return {"ok": false, "msg": "That pipe is too short for a %s." % label(key)}
	var t: float = clampf(roundf((point - e0).dot(axis)), lo, hi)
	var c: Vector2 = e0 + axis * t
	var nb: Array = neighbors(pipe)
	var scene: Node = pipe.get_parent()
	if pipe.welded and not HardPipe.pay(2):
		return {"ok": false, "msg": "You can't afford the welding rods."}
	var up := _lift_meters([pipe])
	_take_out(pipe)
	var part := _spawn(scene, key, o, c, 0.0, false)
	var left := _spawn_run(scene, e0, c + pp[ia])
	var right := _spawn_run(scene, c + pp[ib], e1)
	_as_was(pipe, [part, left, right])
	_set_meters(left, up)
	_wire_later(tree, [
		[left, 0, nb[0]],
		[left, 1, {"part": part, "port": ia}],
		[part, ib, {"part": right, "port": 0}],
		[right, 1, nb[1]],
	])
	var note := ""
	if key in ["t_fitting", "cross_fitting"]:
		note = " Its open side drains until you hang something on it."
	return {"ok": true, "part": part, "msg": "%s added.%s" % [label(key), note]}

# ─── Swap ─────────────────────────────────────────────────────────────────

## Replace `part` with a `key` part in the same spot, keeping every link.
## `free` = the header router's own swap (the new part isn't from inventory).
static func swap_part(part: ConnectablePart, key: String, free: bool = false) -> Dictionary:
	if is_run_pipe(part) or part is PipePart:
		return {"ok": false, "msg": "Click a pipe to put a part into it instead."}
	if part.part_key == key:
		return {"ok": false, "msg": "It's already a %s." % label(key)}
	var tree: SceneTree = part.get_tree()
	if not free and owned(tree, key) < 1:
		return {"ok": false, "msg": "You don't have a %s — craft or buy one first." % label(key)}
	var c: Vector2 = part.global_position
	var old_pp: Array = part._get_port_positions()
	var nb: Array = neighbors(part)
	var need: Array = []
	for i in range(nb.size()):
		if not (nb[i] as Dictionary).is_empty():
			need.append(_dir(old_pp[i]))
	var o: int = _orient_covering(key, need, int(part.get("orientation")) if part.get("orientation") != null else -1)
	if o < 0:
		return {"ok": false, "msg": "A %s has no port for everything plugged into this %s." % [label(key), label(part.part_key)]}
	var pp: Array = HeaderRouter._ports_of(key, o)
	# Map each linked old port to the new port facing the same way; the run pipe
	# beside it stretches / shrinks to meet the new port.
	var joins: Array = []
	var moves: Array = []
	var caps_old: Array = part.get_meta("capped_ports", [])
	var caps_new: Array = []
	var shifts: Array = []
	for i in range(old_pp.size()):
		var d: Vector2 = _dir(old_pp[i])
		var j: int = HeaderRouter._port_toward(pp, d)
		if _dir(pp[j]) != d:
			continue
		if caps_old.has(i):
			caps_new.append(j)
		var n: Dictionary = nb[i]
		if n.is_empty():
			continue
		var at: Vector2 = c + pp[j]
		if n.has("part"):
			if gport(n["part"], n["port"]).distance_to(at) > 0.01:
				if _can_move_end(n["part"], n["port"], at):
					moves.append([n["part"], n["port"], at])
				elif _loose_end(n["part"], part):
					# e.g. a line-end valve: nothing else on it — slide it along
					shifts.append([n["part"], at - gport(n["part"], n["port"])])
				elif gport(n["part"], n["port"]).distance_to(at) < 0.5:
					pass    # a hair off (T arm 7.15 vs Cross 7.0 under a drop valve) — fits
				else:
					return {"ok": false, "msg": "No room to fit a %s there." % label(key)}
		elif n.has("valve") and n["valve"].global_position.distance_to(at) > 0.5:
			return {"ok": false, "msg": "This %s sits right on the tank with the header under it — no room for a %s there." % [label(part.part_key), label(key)]}
		joins.append([j, n])
	var scene: Node = part.get_parent()
	var was_open: bool = part.is_open
	if part.welded and not HardPipe.pay(joins.size()):
		return {"ok": false, "msg": "You can't afford the welding rods."}
	var up := [] if key == "butterfly_valve" else _lift_meters([part])
	_take_out(part)
	var np := _spawn(scene, key, o, c, 0.0, free)
	_as_was(part, [np])
	_set_meters(np, up)
	if not caps_new.is_empty():
		np.set_meta("capped_ports", caps_new)
	if PartsDatabase.get_part_by_key(key).can_open_close and PartsDatabase.get_part_by_key(part.part_key).can_open_close:
		np.is_open = was_open
	for m in moves:
		_move_end(m[0], m[1], m[2])
	for sh in shifts:
		_shift(sh[0], sh[1])
	var wj: Array = []
	for jn in joins:
		wj.append([np, jn[0], jn[1]])
	_wire_later(tree, wj)
	return {"ok": true, "part": np, "msg": "Swapped to a %s." % label(key)}

# ─── Remove ───────────────────────────────────────────────────────────────

## Why `part` can't be taken out ("" = it can).
static func remove_blocker(part: ConnectablePart) -> String:
	if part is PipePart:
		return "Pipes stay — put parts into them instead."
	if part.part_key == "elbow_90":
		return "Elbows turn the header — they stay."
	var nb: Array = neighbors(part)
	var pp: Array = part._get_port_positions()
	var linked: Array = []
	for i in range(nb.size()):
		if not (nb[i] as Dictionary).is_empty():
			linked.append(i)
	if linked.size() > 2:
		return "This %s joins a tank (or a branch) to the header." % label(part.part_key)
	if linked.size() < 2:
		return ""
	if _dir(pp[linked[0]]) != -_dir(pp[linked[1]]):
		return "This %s joins a tank (or a branch) to the header." % label(part.part_key)
	for i in linked:
		var n: Dictionary = nb[i]
		if n.has("part") and is_run_pipe(n["part"]):
			return ""
	return "There's no pipe beside it to close the gap."

static func remove_part(part: ConnectablePart) -> Dictionary:
	var why: String = remove_blocker(part)
	if why != "":
		return {"ok": false, "msg": why}
	var tree: SceneTree = part.get_tree()
	var scene: Node = part.get_parent()
	var nb: Array = neighbors(part)
	var pp: Array = part._get_port_positions()
	var linked: Array = []
	for i in range(nb.size()):
		if not (nb[i] as Dictionary).is_empty():
			linked.append(i)
	var nm: String = label(part.part_key)
	if linked.is_empty():
		_take_out(part)
		return {"ok": true, "msg": "%s removed." % nm}
	if linked.size() == 1:
		_take_out(part)    # a loose end — just unplug it
		return {"ok": true, "msg": "%s removed — that pipe end is open now." % nm}
	var a: Dictionary = nb[linked[0]]
	var b: Dictionary = nb[linked[1]]
	var a_run: bool = a.has("part") and is_run_pipe(a["part"])
	var b_run: bool = b.has("part") and is_run_pipe(b["part"])
	if a_run and b_run and a["part"].orientation == b["part"].orientation:
		# Merge the two pipes into one, from far end to far end.
		var pa = a["part"]
		var pb = b["part"]
		var fa: int = 1 - int(a["port"])
		var fb: int = 1 - int(b["port"])
		var na: Dictionary = neighbors(pa)[fa]
		var nb2: Dictionary = neighbors(pb)[fb]
		var ea: Vector2 = gport(pa, fa)
		var eb: Vector2 = gport(pb, fb)
		if part.welded and not HardPipe.pay(1):
			return {"ok": false, "msg": "You can't afford the welding rods."}
		var up := _lift_meters([pa, pb, part])
		_take_out(part)
		_take_out(pa)
		_take_out(pb)
		var first: Vector2 = ea if (ea.x + ea.y) < (eb.x + eb.y) else eb
		var last: Vector2 = eb if first == ea else ea
		var run := _spawn_run(scene, first, last)
		_as_was(part, [run])
		_set_meters(run, up)
		_wire_later(tree, [
			[run, 0, na if first == ea else nb2],
			[run, 1, nb2 if first == ea else na],
		])
		return {"ok": true, "part": run, "msg": "%s removed — the pipe is one run again." % nm}
	# One side is a run pipe: stretch it across to the other side.
	var run_nb: Dictionary = a if a_run else b
	var other: Dictionary = b if a_run else a
	var to: Vector2 = gport(other["part"], other["port"]) if other.has("part") else other["valve"].global_position
	if not _can_move_end(run_nb["part"], run_nb["port"], to):
		return {"ok": false, "msg": "There's no pipe beside it to close the gap."}
	if part.welded and not HardPipe.pay(1):
		return {"ok": false, "msg": "You can't afford the welding rods."}
	_take_out(part)
	_move_end(run_nb["part"], run_nb["port"], to)
	_wire_later(tree, [[run_nb["part"], run_nb["port"], other]])
	return {"ok": true, "msg": "%s removed." % nm}
