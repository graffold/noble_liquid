extends RefCounted
# Body of header_router_test.gd (loaded at run time so the game classes compile
# after the autoloads, like the other plumbing tests).
var tree: SceneTree
# HeaderRouter (2026-11-25): pick tanks → one shared header, a T per tank,
# elbows only between rows, exact-length pipes, real tank-valve links.
var fails := 0
func _ok(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond: fails += 1
func _frames(n: int) -> void:
	for i in n: await tree.process_frame

func _tank(scene: Node, pos: Vector2, nm: String) -> Node2D:
	var t := Node2D.new(); t.name = nm; t.global_position = pos
	t.add_to_group("fermentor_tanks")
	var v := TankValve.new(); v.name = "FrontValve"; v.valve_id = "bottom_cone"
	v.valve_offset = Vector2(0, 40)
	t.add_child(v)
	scene.add_child(t)
	return t

func _valve(t: Node) -> TankValve:
	return HeaderRouter.default_valve(t)

func _gport(p: ConnectablePart, i: int) -> Vector2:
	return p.to_global(p._get_port_positions()[i])

## Every planned link really joined, and the two ports sit on the same spot.
func _check_build(label: String, plan: Dictionary, parts: Array) -> void:
	var joined := 0
	var worst := 0.0
	for l in plan["links"]:
		var a: ConnectablePart = parts[l[0]]
		var b: ConnectablePart = parts[l[2]]
		if a.ports[l[1]].get("connected_to_part") == b:
			joined += 1
		worst = maxf(worst, _gport(a, l[1]).distance_to(_gport(b, l[3])))
	_ok(joined == plan["links"].size(), "%s: all %d links wired (got %d)" % [label, plan["links"].size(), joined])
	_ok(worst < 0.5, "%s: linked ports line up (worst gap %.2f px)" % [label, worst])
	var tanked := 0
	var tworst := 0.0
	for tl in plan["tank_links"]:
		var p: ConnectablePart = parts[tl[0]]
		if p.ports[tl[1]].get("is_occupied", false) and p.get_meta("attached_to", null) == tl[2].get_parent():
			tanked += 1
		tworst = maxf(tworst, _gport(p, tl[1]).distance_to(tl[2].global_position))
	_ok(tanked == plan["tank_links"].size(), "%s: every drop plugged into its tank valve (%d/%d)" % [label, tanked, plan["tank_links"].size()])
	_ok(tworst < 0.5, "%s: drops start right at the valve (worst %.2f px)" % [label, tworst])
	for p in parts:
		if p.free_part != (p.part_key == "pipe_3ft"):
			_ok(false, "%s: %s free_part=%s (only pipe runs are paid by length)" % [label, p.part_key, p.free_part]); break

func run(t: SceneTree) -> int:
	tree = t
	await tree.process_frame
	var s := Node2D.new(); tree.root.add_child(s); tree.current_scene = s
	# Connect takes parts out of the inventory — stock up for every header here.
	var inv = tree.root.get_node("PartsInventory")
	inv.counts.clear(); inv.on_floor.clear(); inv.dirty.clear()
	for k in ["t_fitting", "butterfly_valve", "elbow_90", "cross_fitting"]:
		inv.add(k, 40)
	inv.add("pipe_9ft", 200)
	await _frames(2)

	# ── 1. one row (one tank a little higher) ──
	var a := _tank(s, Vector2(0, 0), "FV1")
	var b := _tank(s, Vector2(200, -20), "FV2")
	var c := _tank(s, Vector2(400, 0), "FV3")
	await _frames(2)
	var p1: Dictionary = HeaderRouter.plan([_valve(c), _valve(a), _valve(b)])   # click order scrambled
	print(p1["msg"])
	_ok(p1["ok"], "row: plan ok")
	_ok(p1["tees"] == 3 and p1["elbows"] == 0, "row: 3 Ts, no elbows")
	var ts: Array = []
	for it in p1["items"]:
		if it["key"] == "t_fitting": ts.append(it)
	_ok(ts.size() == 3 and ts[0]["pos"].y == ts[1]["pos"].y and ts[1]["pos"].y == ts[2]["pos"].y, "row: Ts on one line")
	_ok(ts[0]["pos"].x < ts[1]["pos"].x and ts[1]["pos"].x < ts[2]["pos"].x, "row: Ts left→right whatever the click order")
	var evs: Array = p1["items"].filter(func(it): return it["key"] == "butterfly_valve" and it.get("closed", false))
	_ok(p1.get("end_valves", 0) == 2 and evs.size() == 2, "row: a shut butterfly valve on each end of the line")
	var dvs: Array = p1["items"].filter(func(it): return it["key"] == "butterfly_valve" and it.get("open", false))
	_ok(dvs.size() == 3 and dvs.all(func(it): return it["orientation"] == 1), "row: an open upright valve on each tank")
	# tight: valve right on the cone, T right under the valve (no gap except FV2's step up)
	var gap0: float = ts[0]["ports"][2].y - (_valve(a).global_position.y)
	print("FV1 cone → T top: %.1f px" % gap0)
	_ok(gap0 < 25.0, "row: header sits right under the tanks (cone → T %.1f px)" % gap0)
	var fillers: Array = p1["items"].filter(func(it): return it["key"] == "pipe_3ft" and it["orientation"] == 1)
	_ok(fillers.size() == 1, "row: only the higher FV2 needs a short pipe to reach the line (%d)" % fillers.size())
	_ok(evs[0]["pos"].x < ts[0]["pos"].x and evs[1]["pos"].x > ts[2]["pos"].x, "row: end valves sit past the outer Ts")
	var parts1: Array = HeaderRouter.build(p1, s)
	await _frames(3)
	_check_build("row", p1, parts1)
	var ft := 0.0
	for p in parts1:
		if p is PipePart: ft += p.length_ft_override
	_ok(absf(ft - p1["pipe_ft"]) < 0.01 and ft > 15.0, "row: pipe lengths carry real floor distance (%.1f ft)" % ft)
	_ok(HeaderRouter.valve_in_use(_valve(a)), "row: FV1 valve now in use")
	var ends: Array = parts1.filter(func(p): return p.part_key == "butterfly_valve")
	var open_outer := 0
	for ev in ends:
		if not ev.is_open and ev.ports.any(func(q): return not q["is_occupied"]): open_outer += 1
	_ok(open_outer == 2, "row: end valves built shut, outer side free for a hose")

	# Dead-leg: FV1 → FV2 fills the header out to FV3's T too.
	var loss: float = PipeAutoRouter.network_transfer_loss(a, b)
	print("FV1→FV2 dead-leg %.2f gal" % loss)
	_ok(loss > 0.0, "dead-leg loss toward FV3 counted")
	_ok(PipeAutoRouter.parts_on_tank(a).size() == parts1.size(), "whole header reachable from FV1")

	# ── 1b. FV1 + FV2 onto a 2nd header: their Ts become Crosses ──
	_ok(HeaderRouter.join_blocker(_valve(a)) == "", "FV1 (on a header) can join another")
	var p_again: Dictionary = HeaderRouter.plan([_valve(a), _valve(b)])
	print(p_again["msg"])
	_ok(p_again["ok"], "2nd header plan ok")
	var t_y: float = ts[0]["pos"].y
	var new_ts: Array = p_again["items"].filter(func(it): return it["key"] == "t_fitting")
	_ok(new_ts.size() == 2 and new_ts.all(func(it): return it["pos"].y > t_y + 15.0), "2nd header runs below the first")
	var parts_b: Array = HeaderRouter.build(p_again, s)
	await _frames(4)
	_check_build("2nd header", p_again, parts_b)
	var crosses: Array = tree.get_nodes_in_group("connectable_parts").filter(
		func(p): return p.part_key == "cross_fitting" and not p.is_queued_for_deletion())
	_ok(crosses.size() == 2 and crosses.all(func(x): return not x.free_part), "FV1's and FV2's Ts are now Crosses from stock")
	_ok(inv.get_count("cross_fitting") == 38 and inv.get_dirty_count("t_fitting") == 2, "2 Crosses taken, the 2 old Ts back dirty")
	_ok(crosses.all(func(x): return x.ports.all(func(q): return q.get("connected_to_part") != null)), "each Cross has all 4 sides linked")
	_ok(HeaderRouter.valve_in_use(_valve(a)) and HeaderRouter.valve_in_use(_valve(b)), "FV1 / FV2 still plugged in")
	_ok(PipeAutoRouter.parts_on_tank(a).size() > parts1.size(), "FV1 now reaches both headers")
	var loss2: float = PipeAutoRouter.network_transfer_loss(a, b)
	print("FV1→FV2 with 2 headers: %.2f gal" % loss2)

	# a valve with something else (not a header) on it is still refused
	var hz := _tank(s, Vector2(3000, 0), "HZ")
	var hz2 := _tank(s, Vector2(3200, 0), "HZ2")
	await _frames(2)
	var stub: ConnectablePart = ConnectablePart.create_part("pipe_3ft")
	stub.global_position = _valve(hz).global_position + Vector2(0, 20)
	s.add_child(stub)
	await _frames(2)
	HeaderRouter.link_part_to_valve(stub, 0, _valve(hz))
	var p_bad: Dictionary = HeaderRouter.plan([_valve(hz), _valve(hz2)])
	_ok(not p_bad["ok"] and HeaderRouter.join_blocker(_valve(hz)) != "", "valve with loose parts refused: " + p_bad["msg"])

	# ── 1c. moving a tank disconnects it ──
	var cut: int = HeaderRouter.disconnect_equipment(c)
	_ok(cut == 1 and not HeaderRouter.valve_in_use(_valve(c)), "FV3 disconnect: 1 link cut, valve free")
	var still := 0
	for p in tree.get_nodes_in_group("connectable_parts"):
		if p.has_meta("attached_to") and p.get_meta("attached_to") == c: still += 1
	_ok(still == 0, "no part still claims FV3")
	_ok(not PipeAutoRouter.parts_on_tank(a).is_empty(), "FV1's header still there")
	_ok(HeaderRouter.join_blocker(_valve(c)) == "", "FV3 can be connected again")

	# ── 2. two rows → elbows on the riser ──
	var d := _tank(s, Vector2(0, 300), "BBT1")
	var e := _tank(s, Vector2(220, 310), "BBT2")
	var f := _tank(s, Vector2(500, 600), "FV9")
	var g := _tank(s, Vector2(700, 580), "FV10")
	await _frames(2)
	var p2: Dictionary = HeaderRouter.plan([_valve(g), _valve(d), _valve(f), _valve(e)])
	print(p2["msg"])
	_ok(p2["ok"] and p2["tees"] == 4 and p2["elbows"] == 2, "two rows: 4 Ts + 2 elbows")
	var parts2: Array = HeaderRouter.build(p2, s)
	await _frames(3)
	_check_build("two rows", p2, parts2)

	# ── 3. three rows → riser right, then left ──
	var h := _tank(s, Vector2(0, 900), "FV11")
	var i := _tank(s, Vector2(150, 1200), "FV12")
	var j := _tank(s, Vector2(300, 1500), "FV13")
	await _frames(2)
	var p3: Dictionary = HeaderRouter.plan([_valve(h), _valve(i), _valve(j)])
	_ok(p3["ok"] and p3["elbows"] == 4, "three rows: 4 elbows (%s)" % p3["msg"])
	var parts3: Array = HeaderRouter.build(p3, s)
	await _frames(3)
	_check_build("three rows", p3, parts3)

	# ── 4. too close side by side ──
	var k := _tank(s, Vector2(2000, 0), "K1")
	var l := _tank(s, Vector2(2008, 0), "K2")
	await _frames(2)
	_ok(not HeaderRouter.plan([_valve(k), _valve(l)])["ok"], "tanks 8px apart refused")

	# ── 5. save round-trip keeps exact-length pipe + turned parts + caps ──
	var src_pipe: PipePart = null
	var src_t: TFitting = null
	var src_elbow: ElbowPart = null
	for p in parts2:
		if p is PipePart and p.orientation == 0 and src_pipe == null: src_pipe = p
		if p is TFitting: src_t = p
		if p is ElbowPart: src_elbow = p
	for src in [src_pipe, src_t, src_elbow]:
		var data: Dictionary = src.get_save_data()
		var cp: ConnectablePart = ConnectablePart.create_part(src.part_key)
		s.add_child(cp)
		cp.load_save_data(data)
		var same := true
		var a_pp: Array = src._get_port_positions()
		var b_pp: Array = cp._get_port_positions()
		for n in range(a_pp.size()):
			if a_pp[n].distance_to(b_pp[n]) > 0.01: same = false
		_ok(same and cp.free_part == src.free_part and cp.get_meta("capped_ports", []) == src.get_meta("capped_ports", []),
			"save round-trip: %s keeps shape/caps/free" % src.part_key)

	print("RESULT: %s (%d fail)" % ["PASS" if fails == 0 else "FAIL", fails])
	return fails
