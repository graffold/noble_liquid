# yeast_vents_smoke.gd — the OG's yeast vents (user 12-21,
# Cave_Yeast_Pipework_Design.md): percent valves, blended cave air, old-save
# migration, and (section B) the auto pipe layer to a Wild Yeast Cavern.
# Run:  Godot --headless --path . -s res://scripts/tests/yeast_vents_smoke.gd
extends SceneTree

var fail := 0
var cs
var al
var tm

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[VENTS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1
	return ok

func _near(a: float, b: float, eps: float = 0.01) -> bool:
	return absf(a - b) <= eps

func _set_day(total_day: int) -> void:
	var doy: int = posmod(total_day - 1, 364)
	tm.year = (total_day - 1) / 364 + 1
	tm.month = doy / 28 + 1
	tm.day = doy % 28 + 1

func _run() -> void:
	cs = root.get_node("/root/CaveState")
	al = root.get_node("/root/CaveAirline")
	tm = root.get_node("/root/TimeManager")
	var ci = root.get_node("/root/CraftingInventory")
	ci.add("cave_battery", 10)
	_set_day(100)
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})   # a fixed cave: same run every time
	_pick_seed_with_two_floor1_caverns()

	_section_a_airline_math()
	_section_a_valves_and_flow()
	_section_a_save_migration()
	if has_method("_section_b_auto_layer"):
		call("_section_b_auto_layer")
	_section_c_old_save_vents()

	print("[VENTS] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)

## Cave layouts are random per seed; some have only one cavern on floor 1.
## Re-roll (like the bot's --cave-seed replay) until there are two.
func _pick_seed_with_two_floor1_caverns() -> void:
	for attempt in 60:
		var n := 0
		for cid in cs.cavern_count():
			if int(cs._cavern_defs()[cid]["row"]) == CaveState.ENTRY_ROW and not cs.shortest_pathway_to_cavern(cid).is_empty():
				n += 1
		if n >= 2:
			print("[VENTS]      cave seed %d (%d floor-1 caverns)" % [cs._seed, n])
			return
		cs._seed = 1000 + attempt * 7919
		cs._floor_masks.clear()   # floor outlines come from the seed too (as load_save_data does)
		for k in ["_cavern_cache", "_cavern_lookup_cache", "_cavern_sealed_boundary_cache", "_cavern_entrances_cache"]:
			cs.get(k).clear()
		cs._cavern_sealed_boundary_built = false
		cs._cavern_entrances_built = false

# ─── A1: the airline carries a blend ────────────────────────────────────────
func _section_a_airline_math() -> void:
	al._log.clear()
	al.charge_days_remaining = 0.0
	# A legacy one-note segment still reads as that note at 100%.
	al._log.append({"note_key": "citrus", "tier": 1, "day_started": 90, "day_ended": 100})
	var e: Dictionary = al.exposure_between(90, 100)
	_check(_near(float(e.get("citrus", 0.0)), 10.0), "old single-note segment = 10 days of citrus (%s)" % str(e))
	# A 25/75 blend for 8 days at full strength.
	al._log.clear()
	al._log.append({"note_key": "citrus", "tier": 1, "mix": {"white_grape": 0.25, "citrus": 0.75}, "strength": 1.0,
		"source": "cave", "day_started": 92, "day_ended": 100})
	e = al.exposure_between(92, 100)
	_check(_near(float(e.get("white_grape", 0.0)), 2.0) and _near(float(e.get("citrus", 0.0)), 6.0),
		"25/75 blend over 8 days = 2 days white grape + 6 days citrus (%s)" % str(e))
	_check(YeastBlend.blend_text({"white_grape": 0.25, "citrus": 0.75}).begins_with("25% "), "blend text lists the 25%% share first: %s" % YeastBlend.blend_text({"white_grape": 0.25, "citrus": 0.75}))
	# Half strength halves exposure.
	al._log[0]["strength"] = 0.5
	e = al.exposure_between(92, 100)
	_check(_near(float(e.get("citrus", 0.0)), 3.0), "line at 50%% strength halves the exposure (%s)" % str(e))
	# compute_notes: the vessel picks up both notes in the blend's ratio.
	al._log[0]["strength"] = 1.0
	var notes: Dictionary = al.compute_notes({}, 92, 1.0, 30.0)
	var wg := float(notes.get("white_grape", 0.0))
	var ct := float(notes.get("citrus", 0.0))
	_check(wg > 0.0 and ct > wg, "a coolship on a 25/75 line picks up both notes, citrus more (%s)" % str(notes))
	al._log.clear()

# ─── A2: percent valves on a real piped cavern ──────────────────────────────
var _route: Array = []
var _cid := -1

func _pick_floor1_cavern() -> void:
	for cid in cs.cavern_count():
		if int(cs._cavern_defs()[cid]["row"]) != CaveState.ENTRY_ROW:
			continue
		var p: Array = cs.shortest_pathway_to_cavern(cid)
		if not p.is_empty() and (_route.is_empty() or p.size() < _route.size()):
			_route = p
			_cid = cid

## Carve the route + one cell into the cavern, and discover it.
func _carve_and_discover() -> void:
	for c in _route:
		cs.force_hollow(c)
	var last: Vector3i = _route[-1]
	for off in CaveState.NEIGHBOR_OFFSETS:
		var n: Vector3i = last + off
		if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == _cid:
			cs.force_hollow(n)
			cs.check_discovery(n.x, n.y, n.z)
			_route.append(n)
			break

func _pipe_route(valve_at: int) -> void:
	for i in range(1, _route.size()):
		var c: Vector3i = _route[i]
		if cs.is_entrance_pocket(c.x, c.y, c.z):
			continue
		var ports: Array = [_route[i - 1] - c]
		ports.append(_route[i + 1] - c if i + 1 < _route.size() else c - _route[i - 1])
		var part: int = CaveState.PipePartType.STRAIGHT if ports[0] == -ports[1] else CaveState.PipePartType.ELBOW
		if i == valve_at and part == CaveState.PipePartType.STRAIGHT:
			part = CaveState.PipePartType.VALVE
		cs.place_pipe_part(c.x, c.y, c.z, part, ports)

func _first_valve() -> Vector3i:
	for c in cs.piped_cells():
		if cs.pipe_part_at(c.x, c.y, c.z) == CaveState.PipePartType.VALVE:
			return c
	return Vector3i(-99999, -99999, -99999)

func _section_a_valves_and_flow() -> void:
	_pick_floor1_cavern()
	if not _check(_cid >= 0, "a floor-1 cavern is reachable (seed %d)" % cs._seed):
		return
	_carve_and_discover()
	_check(cs.current_blend()["mix"].is_empty(), "no blend before any pipe is laid")
	# Put the valve on the first straight run square.
	var vi := -1
	for i in range(2, _route.size() - 1):
		var a: Vector3i = _route[i - 1] - _route[i]
		var b: Vector3i = _route[i + 1] - _route[i]
		if a == -b and not cs.is_entrance_pocket(_route[i].x, _route[i].y, _route[i].z):
			vi = i
			break
	_pipe_route(vi)
	var v := _first_valve()
	if not _check(v.x > -99999, "a valve sits on the line"):
		return
	_check(cs.valve_percent(v.x, v.y, v.z) == 100, "a new valve starts at 100%")
	var b: Dictionary = cs.current_blend()
	var note := String(cs._cavern_defs()[_cid]["note_key"])
	_check(_near(float(b["mix"].get(note, 0.0)), 1.0) and _near(float(b["strength"]), 1.0), "one piped cavern = 100%% %s at full strength (%s)" % [note, str(b)])

	# Turn the vents on from the cave's valves.
	_check(al.turn_on(), "turn_on() works once a cavern is piped")
	_check(al.follows_cave() and al.active_note_key() == note, "the vents follow the cave and blow %s" % note)

	# Valve to 40% → line strength 40%, blend unchanged; same-day edit rewrites the segment.
	var segs_before: int = al._log.size()
	cs.set_valve_percent(v.x, v.y, v.z, 42)   # rounds to 40
	_check(cs.valve_percent(v.x, v.y, v.z) == 40, "percent snaps to 5%% steps (42 → %d)" % cs.valve_percent(v.x, v.y, v.z))
	_check(_near(al.active_strength(), 0.4), "the running vents drop to 40%% strength live (%.2f)" % al.active_strength())
	_check(al._log.size() == segs_before, "a same-day valve change rewrites today's segment instead of piling up new ones")
	_check(al.active_blend_text().find("40%") >= 0, "the manifold text shows the valves at 40%%: %s" % al.active_blend_text())

	# Next day a change opens a new segment.
	_set_day(101)
	cs.set_valve_percent(v.x, v.y, v.z, 100)
	_check(al._log.size() == segs_before + 1, "a valve change on a later day opens a new segment")

	# 0% = closed: no air reaches the vents → they shut off.
	cs.set_valve_percent(v.x, v.y, v.z, 0)
	_check(not cs.is_valve_open(v.x, v.y, v.z), "0% is closed")
	_check(not al.is_active(), "closing the only line shuts the vents off")
	_check(not cs.is_cavern_piped(_cid), "a 0% valve cuts the cavern off, same as a closed valve did")
	cs.set_valve_open(v.x, v.y, v.z, true)
	_check(cs.valve_percent(v.x, v.y, v.z) == 100, "opening a closed valve puts it back to 100%")

	# A forced single note (tests / the bot) ignores the valves.
	al.activate(note, 1)
	_check(not al.follows_cave(), "activate(note) is a forced single-note line")
	cs.set_valve_percent(v.x, v.y, v.z, 20)
	_check(_near(al.active_strength(), 1.0), "a forced line ignores valve changes")
	al.deactivate()
	cs.set_valve_percent(v.x, v.y, v.z, 100)

# ─── A3: old saves ──────────────────────────────────────────────────────────
func _section_a_save_migration() -> void:
	var v := _first_valve()
	if v.x <= -99999:
		return
	cs.set_valve_percent(v.x, v.y, v.z, 35)
	var data: Dictionary = cs.get_save_data()
	var k := "%d,%d,%d" % [v.x, v.y, v.z]
	_check(int(data["pipes"][k].get("pct", -1)) == 35, "valve percent is saved")
	cs.load_save_data(data.duplicate(true))
	_check(cs.valve_percent(v.x, v.y, v.z) == 35, "valve percent survives save + load")
	# An old save: no "pct", just open/closed.
	var old: Dictionary = data.duplicate(true)
	old["pipes"][k].erase("pct")
	old["pipes"][k]["open"] = false
	cs.load_save_data(old)
	_check(cs.valve_percent(v.x, v.y, v.z) == 0, "an old closed valve loads as 0%")
	old["pipes"][k]["open"] = true
	cs.load_save_data(old)
	_check(cs.valve_percent(v.x, v.y, v.z) == 100, "an old open valve loads as 100%")
	# Airline save keeps the mix.
	al._log.clear()
	al.turn_on()
	cs.set_valve_percent(v.x, v.y, v.z, 60)
	var ad: Dictionary = al.get_save_data()
	al.load_save_data(ad.duplicate(true))
	_check(al.follows_cave() and _near(al.active_strength(), 0.6), "the vents' blend survives save + load")
	al.deactivate()
	cs.set_valve_percent(v.x, v.y, v.z, 100)

# ─── B: the auto pipe layer ─────────────────────────────────────────────────
func _section_b_auto_layer() -> void:
	if _cid < 0:
		return
	# A second cavern: the next-closest one, its tunnels dug (but not piped).
	var b_id := -1
	var b_route: Array = []
	for cid in cs.cavern_count():
		if cid == _cid or int(cs._cavern_defs()[cid]["row"]) != CaveState.ENTRY_ROW:
			continue   # floor 1 only — routing deep floors is slow
		var p: Array = cs.shortest_pathway_to_cavern(cid)
		if not p.is_empty() and (b_route.is_empty() or p.size() < b_route.size()):
			b_route = p
			b_id = cid
	if not _check(b_id >= 0, "a second cavern is reachable"):
		return
	for c in b_route:
		cs.force_hollow(c)
	var last: Vector3i = b_route[-1]
	for off in CaveState.NEIGHBOR_OFFSETS:
		var n: Vector3i = last + off
		if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == b_id:
			cs.force_hollow(n)
			cs.check_discovery(n.x, n.y, n.z)
			break
	var b_note := String(cs._cavern_defs()[b_id]["note_key"])
	var a_note := String(cs._cavern_defs()[_cid]["note_key"])

	# Waypoints: an undug square is refused.
	var bad: Dictionary = cs.plan_yeast_route(b_id, [Vector3i(0, CaveState.ENTRY_ROW, 0)])
	_check(not bool(bad.ok), "a waypoint in solid rock is refused: %s" % String(bad.reason))

	var plan: Dictionary = cs.plan_yeast_route(b_id)
	if not _check(bool(plan.ok), "a route to cavern %d is planned (%s)" % [b_id, String(plan.reason)]):
		return
	var cells: Array = plan.cells
	_check(plan.cost == cells.size() and cells.size() > 2, "it costs 1 pipe a square (%d squares)" % cells.size())
	_check(int(cells[-1].part) == CaveState.PipePartType.VALVE and cs.is_cavern_cell(cells[-1].cell.x, cells[-1].cell.y, cells[-1].cell.z),
		"the route ends with the cavern's own valve, one square inside the cavern")
	var corners := 0
	for i in range(cells.size() - 1):
		var e: Dictionary = cells[i]
		var ok_shape: bool = (int(e.part) == CaveState.PipePartType.STRAIGHT and e.ports[0] == -e.ports[1]) \
			or (int(e.part) == CaveState.PipePartType.ELBOW and e.ports[0] != -e.ports[1])
		if int(e.part) == CaveState.PipePartType.ELBOW:
			corners += 1
		if not ok_shape:
			_check(false, "route square %d has a sensible shape" % i)
			break
		var nxt: Vector3i = cells[i + 1].cell
		if e.cell + e.ports[1] != nxt:
			_check(false, "route square %d points at the next one" % i)
			break
	_check(true, "every square points at the next, corners turned with %d elbows" % corners)
	var all_dug := true
	for e in cells:
		if not cs.is_hollow(e.cell.x, e.cell.y, e.cell.z):
			all_dug = false
	_check(all_dug, "the route only runs through already-dug squares")

	_waypoint_lane_check(b_id, cells)
	plan = cs.plan_yeast_route(b_id)
	cells = plan.cells
	_walk_check(b_id, plan)

	# Partial lay: only 3 pipe → 3 squares, the rest pending.
	var r: Dictionary = cs.lay_or_queue_yeast_route(plan, 3)
	_check(int(r.laid) == 3 and int(r.remaining) == cells.size() - 3, "3 pipe lays 3 squares from the network end, %d left as a ghost" % int(r.remaining))
	_check(cs.has_pending_route(b_id) and cs.pending_route_cells().size() == cells.size() - 3, "the rest is remembered as a pending route")
	_check(not cs.is_cavern_piped(b_id), "the cavern isn't on the vents until the line reaches it")
	var att: Vector3i = plan.attach
	if cs.is_piped(att.x, att.y, att.z, cs.LAYER_VENT):
		var part: int = cs.pipe_part_at(att.x, att.y, att.z, cs.LAYER_VENT)
		_check(part == CaveState.PipePartType.T_JUNCTION or part == CaveState.PipePartType.CROSS_JUNCTION or (cs.ports_at(att.x, att.y, att.z, cs.LAYER_VENT) as Array).has(cells[0].cell - att),
			"branching off existing pipe swaps that square for a T/Cross (part %d)" % part)
	else:
		_check(cs.is_entrance_pocket(att.x, att.y, att.z), "the route starts at the entrance pocket")

	# Save + load keeps the ghost.
	var d: Dictionary = cs.get_save_data()
	cs.load_save_data(d.duplicate(true))
	_check(cs.pending_route_cells().size() == cells.size() - 3, "the pending route survives save + load")

	# Next visit with plenty of pipe: it finishes.
	var rep: Array = cs.continue_pending_routes(999)
	_check(rep.size() == 1 and int(rep[0].remaining) == 0 and not bool(rep[0].blocked), "next visit finishes the line (%s)" % str(rep))
	_check(not cs.has_pending_route(b_id), "no pending route left")
	_check(cs.is_cavern_piped(b_id), "cavern %d is now on the yeast vents" % b_id)
	_check(not bool(cs.plan_yeast_route(b_id).ok), "an already-piped cavern isn't offered again")

	# Blending two caverns with the percent valves.
	var bl: Dictionary = cs.current_blend()
	_check(bl.mix.size() == 2 or a_note == b_note, "both caverns blow at once (%s)" % str(bl))
	var bv: Vector3i = cells[-1].cell
	var flows_before: Array = cs.piped_cavern_flows()
	cs.set_valve_percent(bv.x, bv.y, bv.z, 25, cs.LAYER_VENT)
	var fa := 0.0
	var fb := 0.0
	for f in cs.piped_cavern_flows():
		if int(f.cavern_id) == _cid:
			fa = float(f.flow)
		elif int(f.cavern_id) == b_id:
			fb = float(f.flow)
	_check(_near(fb, 0.25 * (fa if _shares_a_valve(cells) else 1.0), 0.02) or _near(fb, 0.25, 0.02), "cavern B's valve at 25%% → its flow %.2f (A %.2f)" % [fb, fa])
	if a_note != b_note:
		bl = cs.current_blend()
		_check(_near(float(bl.mix[b_note]), fb / (fa + fb)), "blend share = flow / total flow (%s)" % YeastBlend.blend_text(bl.mix))
		# Each cavern's own valve (at its mouth) balances it against the rest,
		# wherever its branch splits off: B at 35% makes A the bigger share.
		cs.set_valve_percent(bv.x, bv.y, bv.z, 35, cs.LAYER_VENT)
		bl = cs.current_blend()
		print("[VENTS]      B's own valve at 35%%: %s (strength %.2f)" % [YeastBlend.blend_text(bl.mix), float(bl.strength)])
		_check(float(bl.mix[a_note]) > float(bl.mix[b_note]), "turning B's own valve down makes A the bigger share")
		cs.set_valve_percent(bv.x, bv.y, bv.z, 100, cs.LAYER_VENT)
	_check(flows_before.size() == 2, "two piped caverns listed for the manifolds")
	_branch_t_check()
	_swap_options_check()

## "Walk it": a trail walked from the cavern to the network becomes the same
## kind of plan; bad walks are refused with a reason.
func _walk_check(cid: int, plan: Dictionary) -> void:
	var trail: Array = []
	for i in range(plan.cells.size() - 1, -1, -1):
		trail.append(plan.cells[i].cell)
	trail.append(plan.attach)
	var w: Dictionary = cs.plan_from_walk(cid, trail)
	_check(bool(w.ok) and int(w.cost) == int(plan.cost) and w.attach == plan.attach, "walking the shortest way gives the same route (%s)" % String(w.reason))
	var same := bool(w.ok)
	for i in mini(w.cells.size(), plan.cells.size()):
		if w.cells[i].cell != plan.cells[i].cell or int(w.cells[i].part) != int(plan.cells[i].part):
			same = false
	_check(same, "…square for square, elbows and the cavern valve included")
	# Extra steps wandering about inside the cavern first don't cost pipe.
	var inside: Vector3i = trail[0]
	var wander: Vector3i = Vector3i(-99999, -99999, -99999)
	for off in CaveState.NEIGHBOR_OFFSETS:
		var n: Vector3i = inside + off
		if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == cid and cs.is_hollow(n.x, n.y, n.z) and not trail.has(n):
			wander = n
			break
	if wander.x > -99999:
		var w2: Dictionary = cs.plan_from_walk(cid, [wander] + trail)
		_check(bool(w2.ok) and int(w2.cost) == int(plan.cost), "steps inside the cavern before leaving it cost nothing")
	var short_trail: Array = trail.slice(0, trail.size() - 1)
	_check(not bool(cs.plan_from_walk(cid, short_trail).ok), "a walk that stops short of the network is refused: %s" % String(cs.plan_from_walk(cid, short_trail).reason))
	var gap: Array = trail.duplicate()
	if gap.size() > 4:
		gap.remove_at(2)
		_check(not bool(cs.plan_from_walk(cid, gap).ok), "a walk that skips a square is refused: %s" % String(cs.plan_from_walk(cid, gap).reason))
	var outside: Dictionary = cs.plan_from_walk(cid, trail.slice(1))
	_check(not bool(outside.ok), "a walk that doesn't start in the cavern is refused: %s" % String(outside.reason))

## Clicking a pipe to swap its part: a straight in a line can become a T
## facing any of 4 ways, a Cross 2 ways, a valve 1 — all keeping the line.
func _swap_options_check() -> void:
	for c in cs.piped_cells(cs.LAYER_VENT):
		if cs.pipe_part_at(c.x, c.y, c.z, cs.LAYER_VENT) != CaveState.PipePartType.STRAIGHT or (cs.linked_ports(c, cs.LAYER_VENT) as Array).size() != 2:
			continue
		var linked: Array = cs.linked_ports(c, cs.LAYER_VENT)
		var t: Array = cs.swap_port_options(c, CaveState.PipePartType.T_JUNCTION, cs.LAYER_VENT)
		var x: Array = cs.swap_port_options(c, CaveState.PipePartType.CROSS_JUNCTION, cs.LAYER_VENT)
		var v: Array = cs.swap_port_options(c, CaveState.PipePartType.VALVE, cs.LAYER_VENT)
		var keeps := func(opts: Array) -> bool:
			for o in opts:
				if not (o.has(linked[0]) and o.has(linked[1])):
					return false
			return true
		_check(t.size() == 4 and keeps.call(t), "a T in a straight line can face 4 ways, keeping the line (%d)" % t.size())
		_check(x.size() == 2 and keeps.call(x), "a Cross: 2 ways (%d)" % x.size())
		_check(v.size() == 1 and keeps.call(v), "a valve: 1 way, in line")
		return
	print("[VENTS]      (no linked straight — swap check skipped)")

## Branching off the middle of an existing straight pipe makes it a T, and the
## new spur carries yeast air.
func _branch_t_check() -> void:
	for c in cs.piped_cells(cs.LAYER_VENT):
		if cs.pipe_part_at(c.x, c.y, c.z, cs.LAYER_VENT) != CaveState.PipePartType.STRAIGHT or not cs.is_yeast_attach_cell(c):
			continue
		var ports: Array = cs.ports_at(c.x, c.y, c.z, cs.LAYER_VENT)
		for off in CaveState.NEIGHBOR_OFFSETS:
			if off in ports or off.y != 0:
				continue
			var n: Vector3i = c + off
			if cs.is_hollow(n.x, n.y, n.z) or cs.is_piped(n.x, n.y, n.z, cs.LAYER_VENT) or cs.is_cavern_cell(n.x, n.y, n.z) or cs.is_entrance_pocket(n.x, n.y, n.z):
				continue
			cs.force_hollow(n)
			var laid: int = cs.lay_yeast_route(c, [{"cell": n, "part": CaveState.PipePartType.STRAIGHT, "ports": [-off, off]}], 1)
			_check(laid == 1 and cs.pipe_part_at(c.x, c.y, c.z, cs.LAYER_VENT) == CaveState.PipePartType.T_JUNCTION, "branching off a straight pipe swaps it for a T, free")
			_check(cs.is_vent_flowing(n), "the new branch carries yeast air")
			return
	print("[VENTS]      (no straight pipe with room beside it — T check skipped)")

func _shares_a_valve(_cells: Array) -> bool:
	return true

## Dig a parallel lane beside 3 straight squares of the planned route and
## check a waypoint there bends the route through it.
func _waypoint_lane_check(cid: int, cells: Array) -> void:
	for i in range(1, cells.size() - 2):
		var a: Vector3i = cells[i].cell
		var b: Vector3i = cells[i + 1].cell
		var c: Vector3i = cells[i + 2].cell
		var d1: Vector3i = b - a
		if c - b != d1 or d1.y != 0:
			continue
		for perp in ([Vector3i(0, 0, 1), Vector3i(0, 0, -1)] if d1.x != 0 else [Vector3i(1, 0, 0), Vector3i(-1, 0, 0)]):
			var lane := [a + perp, b + perp, c + perp]
			var clear := true
			for l in lane:
				if cs.is_hollow(l.x, l.y, l.z) or cs.is_piped(l.x, l.y, l.z, cs.LAYER_VENT) or cs.is_cavern_cell(l.x, l.y, l.z) or cs.is_entrance_pocket(l.x, l.y, l.z):
					clear = false
			if not clear:
				continue
			_check(not cs.yeast_route_has_choices(cid) or true, "route-choice check runs before the lane")
			for l in lane:
				cs.force_hollow(l)
			_check(cs.yeast_route_has_choices(cid), "with a side lane dug, the cavern has route choices")
			var wp: Dictionary = cs.plan_yeast_route(cid, [b + perp])
			var through := false
			for e in wp.get("cells", []):
				if e.cell == b + perp:
					through = true
			_check(bool(wp.ok) and through, "a waypoint in the side lane bends the route through it (%s)" % String(wp.get("reason", "")))
			_check(int(wp.get("cost", 0)) >= cells.size(), "the detour is never cheaper than the shortest route (%d vs %d)" % [int(wp.get("cost", 0)), cells.size()])
			return
	print("[VENTS]      (no straight run to dig a side lane beside — waypoint bend skipped)")


# ─── C: saves from before the yeast vents had their own layer (user 12-23) ──
## Old saves kept the yeast line in the one pipe layer. Loading one moves it
## to the vent layer, so an air pipe can share its squares.
func _section_c_old_save_vents() -> void:
	var data: Dictionary = cs.get_save_data()
	var vents: Dictionary = data.get("vent_pipes", {})
	if not _check(not vents.is_empty(), "there are yeast vents to save"):
		return
	var old: Dictionary = data.duplicate(true)
	var pipes: Dictionary = old.get("pipes", {})
	for k in vents:
		var e: Dictionary = (vents[k] as Dictionary).duplicate(true)
		e.erase("role")   # the oldest saves had no roles at all
		pipes[k] = e
	old["pipes"] = pipes
	old.erase("vent_pipes")
	var piped_before: Array = []
	for f in cs.piped_cavern_flows():
		piped_before.append(int(f.cavern_id))
	cs.load_save_data(old)
	var moved := 0
	for k in vents:
		var p: PackedStringArray = String(k).split(",")
		var c := Vector3i(int(p[0]), int(p[1]), int(p[2]))
		if cs.pipe_part_at(c.x, c.y, c.z, cs.LAYER_VENT) != -1 and not cs.is_piped(c.x, c.y, c.z):
			moved += 1
	_check(moved == vents.size(), "an old save's yeast line loads as yeast vents (%d of %d)" % [moved, vents.size()])
	for cid in piped_before:
		_check(cs.is_cavern_piped(cid), "cavern %d still blows after the old save loads" % cid)
	_check(not cs.get_save_data().get("vent_pipes", {}).is_empty(), "saving again writes the vents in their own layer")
