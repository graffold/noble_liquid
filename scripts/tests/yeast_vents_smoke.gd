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

	_section_a_airline_math()
	_section_a_valves_and_flow()
	_section_a_save_migration()
	if has_method("_section_b_auto_layer"):
		call("_section_b_auto_layer")

	print("[VENTS] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)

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
