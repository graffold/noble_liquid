extends RefCounted
# Body of pipe_editor_test.gd (loaded at run time so game classes compile after
# the autoloads). PipeEditor: insert into a pipe, swap fittings, remove parts.
var tree: SceneTree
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

func _parts() -> Array:
	return tree.get_nodes_in_group("connectable_parts").filter(func(p): return not p.is_queued_for_deletion())

## Every linked port pair sits on the same spot; returns number of links.
func _links_line_up(label: String) -> int:
	var n := 0
	var worst := 0.0
	for p in _parts():
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			if c == null: continue
			n += 1
			var j: int = p.ports[i]["connected_to_port_index"]
			worst = maxf(worst, PipeEditor.gport(p, i).distance_to(PipeEditor.gport(c, j)))
	_ok(worst < 0.5, "%s: every link lines up (worst %.2f px)" % [label, worst])
	return n / 2

func _total_ft() -> float:
	var ft := 0.0
	for p in _parts():
		if PipeEditor.is_run_pipe(p): ft += p.length_ft_override
	return ft

func _run_between(a: ConnectablePart, b: ConnectablePart) -> ConnectablePart:
	for p in a.ports:
		var c = p.get("connected_to_part")
		if c != null and PipeEditor.is_run_pipe(c):
			for q in c.ports:
				if q.get("connected_to_part") == b: return c
	return null

func _drop_of(t: ConnectablePart) -> ConnectablePart:
	var c = t.ports[2].get("connected_to_part")
	return c

func run(t: SceneTree) -> int:
	tree = t
	await tree.process_frame
	var s := Node2D.new(); tree.root.add_child(s); tree.current_scene = s
	var inv = tree.root.get_node("PartsInventory")
	inv.counts.clear(); inv.on_floor.clear(); inv.dirty.clear()
	inv.add("butterfly_valve", 3)
	inv.add("sight_glass_part", 1)
	inv.add("cross_fitting", 1)
	inv.add("t_fitting", 1)
	await _frames(2)
	var a := _tank(s, Vector2(0, 0), "FV1")
	var b := _tank(s, Vector2(200, 0), "FV2")
	var c := _tank(s, Vector2(400, 0), "FV3")
	await _frames(2)
	var plan: Dictionary = HeaderRouter.plan([HeaderRouter.default_valve(a), HeaderRouter.default_valve(b), HeaderRouter.default_valve(c)])
	# ── 0. Connect takes its parts out of the inventory (user 11-26) ──
	print("header cost: %s + %d pipe sections" % [str(plan["cost"]), plan["pipe_sections"]])
	_ok(plan["cost"].get("t_fitting", 0) == 3 and plan["cost"].get("butterfly_valve", 0) == 5, "plan costs 3 T + 5 valves (3 drop + 2 end)")
	var short: String = HeaderRouter.missing(tree, plan)
	_ok(short != "", "short on parts → " + short)
	_ok(HeaderRouter.build(plan, s).is_empty(), "…and Connect builds nothing")
	inv.add("t_fitting", 3)
	inv.add("butterfly_valve", 5)
	inv.add("pipe_6ft", 1)
	inv.add("pipe_3ft", plan["pipe_sections"])
	_ok(HeaderRouter.missing(tree, plan) == "", "stocked up → nothing missing")
	var built: Array = HeaderRouter.build(plan, s)
	await _frames(3)
	_ok(inv.get_count("t_fitting") == 1 and inv.get_floor_count("t_fitting") == 3, "3 Ts left the shelf (T %d, on floor %d)" % [inv.get_count("t_fitting"), inv.get_floor_count("t_fitting")])
	_ok(inv.get_count("butterfly_valve") == 3 and inv.get_floor_count("butterfly_valve") == 5, "5 valves left the shelf")
	var pipe_left: int = inv.get_count("pipe_6ft") * 2 + inv.get_count("pipe_3ft")
	_ok(pipe_left == 2 and inv.get_count("pipe_6ft") == 0, "pipe used by length, 6-ft piece first (%d sections left)" % pipe_left)
	_ok(built.filter(func(p): return not p.free_part).size() == 8, "Ts + valves are real inventory parts (not free)")
	var ts: Array = built.filter(func(p): return p is TFitting)
	ts.sort_custom(func(x, y): return x.global_position.x < y.global_position.x)
	var ft0: float = _total_ft()
	var links0: int = _links_line_up("built")

	# ── 1. valve into the header pipe between FV2 and FV3 ──
	var run23 := _run_between(ts[1], ts[2])
	_ok(run23 != null, "found the FV2–FV3 run")
	var mid: Vector2 = run23.global_position + Vector2(0, 3)
	var r1: Dictionary = PipeEditor.insert_on_pipe(run23, mid, "butterfly_valve")
	_ok(r1["ok"], "insert valve: " + r1["msg"])
	await _frames(3)
	var iso: ConnectablePart = r1["part"]
	_ok(iso.is_open and iso.orientation == 0, "new header valve is open and level")
	_ok(absf(iso.global_position.x - run23_x(mid)) < 1.0 and absf(iso.global_position.y - ts[1].global_position.y) < 0.5, "valve sits where you clicked, on the line")
	_ok(inv.get_count("butterfly_valve") == 2 and inv.get_floor_count("butterfly_valve") == 6, "valve came out of inventory")
	_ok(_links_line_up("after insert") == links0 + 2, "one pipe became two, joined through the valve")
	_ok(_run_between(ts[1], iso) != null and _run_between(iso, ts[2]) != null, "FV2 T ── pipe ── valve ── pipe ── FV3 T")
	_ok(_total_ft() < ft0 and _total_ft() > ft0 - 2.0, "pipe length shrank by the valve's length only (%.2f → %.2f ft)" % [ft0, _total_ft()])

	# Dead-leg: FV1 → FV2 with the valve past FV2 open vs shut.
	var loss_open: float = PipeAutoRouter.network_transfer_loss(a, b)
	iso.is_open = false
	var loss_shut: float = PipeAutoRouter.network_transfer_loss(a, b)
	iso.is_open = true
	print("FV1→FV2 dead leg: open %.2f gal, shut %.2f gal" % [loss_open, loss_shut])
	_ok(loss_open > loss_shut, "shutting the inserted valve saves the beer past FV2")

	# ── 2. FV1's drop is an upright, open, free valve plugged into the cone ──
	var dv1: ConnectablePart = _drop_of(ts[0])
	_ok(dv1 != null and dv1.part_key == "butterfly_valve" and dv1.orientation == 1 and dv1.is_open and not dv1.free_part,
		"FV1's drop = open upright valve from stock")
	_ok(dv1.has_meta("attached_to") and dv1.get_meta("attached_to") == a, "drop valve carries FV1's tank link")
	# a different-length part can't go there (the T below is on the header line)
	var rs: Dictionary = PipeEditor.swap_part(dv1, "sight_glass_part")
	_ok(not rs["ok"], "drop valve → sight glass refused: " + rs["msg"])
	_ok(HeaderRouter.valve_in_use(HeaderRouter.default_valve(a)) and is_instance_valid(dv1), "FV1 still plugged in, valve untouched")
	var r2: Dictionary = {"part": dv1}
	_links_line_up("after drop check")

	# ── 3. FV2's T → Cross: pipes stretch/shrink to meet it, spare port open ──
	var t2 = ts[1]
	var r3: Dictionary = PipeEditor.swap_part(t2, "cross_fitting")
	_ok(r3["ok"], "T → Cross: " + r3["msg"])
	await _frames(3)
	var cross: ConnectablePart = r3["part"]
	var open_ports := 0
	for p in cross.ports:
		if not p["is_occupied"]: open_ports += 1
	_ok(open_ports == 1, "cross keeps all 3 links, 1 spare port open (open %d)" % open_ports)
	_ok(HeaderRouter.valve_in_use(HeaderRouter.default_valve(b)), "FV2 still plugged in")
	_ok(inv.get_count("cross_fitting") == 0, "cross came out of inventory")
	_links_line_up("after T→Cross")

	# ── 4. header valve → sight glass, then remove it → one pipe again ──
	var r4: Dictionary = PipeEditor.swap_part(iso, "sight_glass_part")
	_ok(r4["ok"], "valve → sight glass: " + r4["msg"])
	await _frames(3)
	_ok(inv.get_dirty_count("butterfly_valve") == 1, "swapped-out valve went back dirty")
	_links_line_up("after swap")
	var ft_before_rm: float = _total_ft()
	var r5: Dictionary = PipeEditor.remove_part(r4["part"])
	_ok(r5["ok"], "remove sight glass: " + r5["msg"])
	await _frames(3)
	_ok(_run_between(cross, ts[2]) != null, "cross ── one pipe ── FV3 T again")
	_ok(_total_ft() > ft_before_rm, "pipe grew back over the gap")
	_links_line_up("after remove")

	# ── 5. blockers / refusals ──
	_ok(PipeEditor.remove_blocker(ts[2]) != "", "a tank's T can't be removed: " + PipeEditor.remove_blocker(ts[2]))
	inv.counts.clear()
	var run_any = _run_between(ts[0], cross)
	var r6: Dictionary = PipeEditor.insert_on_pipe(run_any, run_any.global_position, "butterfly_valve")
	_ok(not r6["ok"], "no valve in inventory refused: " + r6["msg"])
	inv.add("butterfly_valve", 1)
	var tiny: ConnectablePart = null
	for p in _parts():
		if PipeEditor.is_run_pipe(p) and (tiny == null or p.span_px < tiny.span_px): tiny = p
	print("shortest run %.1f px" % tiny.span_px)
	if tiny.span_px < 30.0:
		_ok(not PipeEditor.insert_on_pipe(tiny, tiny.global_position, "butterfly_valve")["ok"], "too-short pipe refused")

	# ── 6. upright valve survives save data ──
	var dv: ConnectablePart = r2["part"]
	var cp: ConnectablePart = ConnectablePart.create_part(dv.part_key)
	s.add_child(cp)
	cp.load_save_data(dv.get_save_data())
	_ok(cp.orientation == 1 and cp._get_port_positions() == dv._get_port_positions(), "upright valve keeps its shape through save data")

	print("RESULT: %s (%d fail)" % ["PASS" if fails == 0 else "FAIL", fails])
	return fails

func run23_x(p: Vector2) -> float:
	return roundf(p.x)
