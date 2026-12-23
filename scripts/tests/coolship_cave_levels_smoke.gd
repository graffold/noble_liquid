# coolship_cave_levels_smoke.gd — KO into the coolship while the yeast vents
# blow air from different cave levels (user 12-23: "KO into coolship while
# blowing different air from different levels to see the temp change").
#
# End to end, no made-up air segments: real yeast vents are piped to caverns
# on four floors (Upper Level 2, the Main Entrance Floor, Lower Level 5 and
# Lower Level 17). The valves pick which floor's air blows. Each warm summer
# night a fresh batch is knocked out into the real Sour Warehouse coolship, and
# the test reads the temperature over the pan. All the nights have the SAME
# outside temperature, so the only thing changing is the cave air:
#   · vents off: the pan sits in the warm night (two nights, some vinegar)
#   · each floor's air: the deeper the cavern, the colder the pan
#   · two floors blowing together: in between
# Run:  Godot --headless --path . -s res://scripts/tests/coolship_cave_levels_smoke.gd
extends SceneTree

const SCENE := "res://scenes/sour_warehouse.tscn"
var fail := 0
var tm
var al
var cs
var st
var cool

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[COOLLEVELS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1
	return ok

func _set_day(total_day: int) -> void:
	var doy: int = posmod(total_day - 1, 364)
	tm.year = (total_day - 1) / 364 + 1
	tm.month = doy / 28 + 1
	tm.day = doy % 28 + 1

func _find(method: String) -> Array:
	var out: Array = []
	var stack: Array = [current_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.has_method(method):
			out.append(n)
		stack.append_array(n.get_children())
	return out

func _wort(n: int) -> Dictionary:
	return {"name": "Level Test %d" % n, "style": "Lambic", "bbl": 3.0,
		"flavor_profile": {"bready": 0.3, "honey": 0.15}, "og": 1.048, "abv": 5.5, "ibu": 8}

# ─── the cave: one piped cavern per level ────────────────────────────────────
## The reachable cavern on `row` (the shortest dig), or -1.
func _cavern_on_row(row: int) -> int:
	var best := -1
	var best_len := 0
	for cid in cs.cavern_count():
		if int(cs._cavern_defs()[cid]["row"]) != row:
			continue
		var p: Array = cs.shortest_pathway_to_cavern(cid)
		if not p.is_empty() and (best < 0 or p.size() < best_len):
			best = cid
			best_len = p.size()
	return best

## Dig to the cavern, discover it, and pipe it to the yeast vents.
## Returns its own valve (one square inside its mouth), or none.
func _pipe_cavern(cid: int) -> Vector3i:
	var path: Array = cs.shortest_pathway_to_cavern(cid)
	for c in path:
		cs.force_hollow(c)
	var last: Vector3i = path[-1]
	for off in CaveState.NEIGHBOR_OFFSETS:
		var n: Vector3i = last + off
		if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == cid:
			cs.force_hollow(n)
			cs.check_discovery(n.x, n.y, n.z)
			break
	var plan: Dictionary = cs.plan_yeast_route(cid)
	if not bool(plan.ok):
		print("[COOLLEVELS]      cavern %d: no route (%s)" % [cid, String(plan.reason)])
		return Vector3i(-99999, 0, 0)
	cs.lay_or_queue_yeast_route(plan, 9999)
	var valve := Vector3i(-99999, 0, 0)
	for e in plan.cells:
		if int(e["part"]) == CaveState.PipePartType.VALVE:
			valve = e["cell"]
	return valve

## Open the listed caverns' valves (pct each), shut the rest. Opens first, so
## the vents never see every valve shut at once (that turns them off).
func _set_valves(valves: Dictionary, open: Dictionary) -> void:
	for cid in open:
		var v: Vector3i = valves[cid]
		cs.set_valve_percent(v.x, v.y, v.z, int(open[cid]), cs.LAYER_VENT)
	for cid in valves:
		if not open.has(cid):
			var v: Vector3i = valves[cid]
			cs.set_valve_percent(v.x, v.y, v.z, 0, cs.LAYER_VENT)

# ─── one KO night ────────────────────────────────────────────────────────────
## Knock a batch out into the coolship tonight; read the pan; then see it
## through its nights and empty the pan. Returns what it measured.
func _ko_night(label: String, day: int, n: int) -> Dictionary:
	_set_day(day)
	st.receive_batch(_wort(n))
	cool._pull(true)
	_check(not cool.current_batch.is_empty() and cool.cool_start_day == day, "%s: KO landed in the coolship" % label)
	var r := {
		"label": label,
		"outside": cool.outside_night_f(day),
		"air": al.air_f_on_day(day) if al.strength_on_day(day) > 0.0 else -1.0,
		"pan": cool.night_temp_f(day),
		"nights": cool.nights_needed(),
		"text": cool.tonight_text(),
	}
	_set_day(day + int(r.nights))
	r["cooled"] = cool.is_cooled()
	r["vinegar"] = cool.coolship_vinegar()
	cool.current_batch = {}
	cool.cool_start_day = 0
	return r

func _run() -> void:
	tm = root.get_node("/root/TimeManager")
	al = root.get_node("/root/CaveAirline")
	cs = root.get_node("/root/CaveState")
	st = root.get_node("/root/SourTransfer")
	var ci = root.get_node("/root/CraftingInventory")
	ci.add("cave_battery", 50)
	ci.add("pipe", 2000)
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})
	al.load_save_data({})

	# ── each floor is clearly different (user 12-23: "bigger level gaps") ──
	_check(absf(cs.floor_air_f(cs.ENTRY_ROW) - cs.floor_air_f(cs.ENTRY_ROW + 1) - 1.0) < 0.001, "one floor down is 1°F colder")
	_check(absf(cs.floor_air_f(cs.ENTRY_ROW - 1) - cs.floor_air_f(cs.ENTRY_ROW) - 3.0) < 0.001, "one floor up is 3°F warmer")
	_check(cs.floor_air_f(cs.ENTRY_ROW + 22) > cs.MIN_AIR_F and cs.floor_air_f(cs.ENTRY_ROW + 23) == cs.MIN_AIR_F,
		"every floor down to Lower Level 23 has its own air, then it bottoms out at %.0f°F" % cs.MIN_AIR_F)

	# ── pipe a cavern on each of four levels ────────────────────────────────
	var rows: Array = [0, cs.ENTRY_ROW, cs.ENTRY_ROW + 5, cs.ENTRY_ROW + 17]
	var valves: Dictionary = {}   # cid -> its own valve
	var row_of: Dictionary = {}
	for row in rows:
		var t := Time.get_ticks_msec()
		var cid := _cavern_on_row(row)
		if not _check(cid >= 0, "a cavern is reachable on %s" % cs.floor_name(row)):
			continue
		var v := _pipe_cavern(cid)
		if _check(v.x != -99999 and cs.is_cavern_piped(cid), "%s (cavern %d, %.1f°F air) is piped to the yeast vents (%d ms)" % [cs.floor_name(row), cid, cs.floor_air_f(row), Time.get_ticks_msec() - t]):
			valves[cid] = v
			row_of[cid] = row
	if not _check(valves.size() == 4, "four levels piped"):
		quit(1)
		return
	var cids: Array = valves.keys()
	cids.sort_custom(func(a, b): return int(row_of[a]) < int(row_of[b]))   # upper → deepest

	# ── the warehouse and its coolship ──────────────────────────────────────
	change_scene_to_file(SCENE)
	for i in 8:
		await process_frame
	var found: Array = _find("is_cooled")
	if not _check(found.size() == 1, "the Sour Warehouse has a coolship"):
		quit(1)
		return
	cool = found[0]

	# Warm summer nights, all with the same outside temperature, two or more
	# days apart (so each batch has its own nights in the pan).
	var by_temp: Dictionary = {}
	for d in range(1, 365):
		var o: float = cool.outside_night_f(d)
		if o > SourTimeline.COOLSHIP_WARM_F + 3.0:
			var k := roundi(o * 10.0)
			if not by_temp.has(k):
				by_temp[k] = []
			var days: Array = by_temp[k]
			if days.is_empty() or d - int(days[-1]) >= 3:
				days.append(d)
	var nights: Array = []
	for k in by_temp:
		if (by_temp[k] as Array).size() > nights.size():
			nights = by_temp[k]
	if not _check(nights.size() >= 6, "six warm summer nights at the same outside temperature (%.1f°F): %s" % [cool.outside_night_f(nights[0]) if not nights.is_empty() else 0.0, str(nights)]):
		quit(1)
		return

	var results: Array = []
	# 1. vents off
	_set_day(nights[0])
	al.deactivate()
	results.append(_ko_night("Vents off", nights[0], 0))
	# 2–5. one level at a time, upper → deepest
	for i in cids.size():
		var cid: int = cids[i]
		var day: int = nights[i + 1]
		_set_day(day)
		al.deactivate()
		al.charge_days_remaining = 0.0
		_set_valves(valves, {cid: 100})
		_check(al.turn_on(), "%s: the vents turn on" % cs.floor_name(row_of[cid]))
		_check(absf(al.active_air_f() - cs.floor_air_f(row_of[cid])) < 0.05,
			"%s: only its air blows (%.1f°F, the floor's own %.1f°F)" % [cs.floor_name(row_of[cid]), al.active_air_f(), cs.floor_air_f(row_of[cid])])
		results.append(_ko_night(cs.floor_name(row_of[cid]), day, i + 1))
	# 6. the top and the bottom blowing together
	var top: int = cids[0]
	var bottom: int = cids[-1]
	var day6: int = nights[5]
	_set_day(day6)
	al.deactivate()
	al.charge_days_remaining = 0.0
	_set_valves(valves, {top: 100, bottom: 100})
	_check(al.turn_on(), "both ends: the vents turn on")
	var mixed: Dictionary = _ko_night("%s + %s" % [cs.floor_name(row_of[top]), cs.floor_name(row_of[bottom])], day6, 6)
	results.append(mixed)
	al.deactivate()

	# ── the table ────────────────────────────────────────────────────────────
	print("[COOLLEVELS]")
	print("[COOLLEVELS]   KO night                              outside  cave air   pan   nights  vinegar")
	for r in results:
		print("[COOLLEVELS]   %-36s  %5.1f°F  %s  %5.1f°F    %d     %.3f" % [r.label, r.outside, ("%5.1f°F" % r.air) if r.air >= 0.0 else "   off  ", r.pan, r.nights, r.vinegar])
	print("[COOLLEVELS]")
	for r in results:
		print("[COOLLEVELS]   %s → \"%s\"" % [r.label, r.text])
	print("[COOLLEVELS]")

	# ── what it should show ─────────────────────────────────────────────────
	var off: Dictionary = results[0]
	_check(absf(off.pan - off.outside) < 0.01, "vents off: the pan is just the warm night (%.1f°F)" % off.pan)
	_check(int(off.nights) == SourTimeline.COOLSHIP_WARM_NIGHTS and float(off.vinegar) > 0.0, "vents off: a warm night takes two nights and sours the pan a little (%.3f)" % off.vinegar)
	var levels: Array = results.slice(1, 5)
	for r in levels:
		var expect: float = r.outside + (r.air - r.outside) * al.COOLING_SHARE
		_check(absf(r.pan - expect) < 0.05, "%s: the pan is pulled %.0f%% of the way to the cave air (%.1f°F)" % [r.label, al.COOLING_SHARE * 100.0, r.pan])
		_check(r.pan < off.pan, "%s: cooler than with the vents off (%.1f < %.1f°F)" % [r.label, r.pan, off.pan])
		_check(bool(r.cooled), "%s: the wort is cool after %d night(s)" % [r.label, r.nights])
	for i in range(1, levels.size()):
		_check(levels[i].pan < levels[i - 1].pan, "deeper air, colder pan: %s %.1f°F < %s %.1f°F" % [levels[i].label, levels[i].pan, levels[i - 1].label, levels[i - 1].pan])
	var deepest: Dictionary = levels[-1]
	_check(deepest.pan <= SourTimeline.COOLSHIP_WARM_F and int(deepest.nights) == SourTimeline.COOLSHIP_NIGHTS and float(deepest.vinegar) == 0.0,
		"the deepest air makes it a clean one-night coolship (%.1f°F)" % deepest.pan)
	_check(float(deepest.vinegar) <= float(off.vinegar), "deep air: no more vinegar than vents off")
	_check(mixed.air < levels[0].air and mixed.air > levels[-1].air and mixed.pan < levels[0].pan and mixed.pan > levels[-1].pan,
		"top + bottom together: the air (%.1f°F) and the pan (%.1f°F) land in between" % [mixed.air, mixed.pan])
	_check(String(off.text).find("cave air") < 0 and String(deepest.text).find("cave air is cooling it") >= 0, "the coolship menu says when the cave air is cooling the pan")

	print("[COOLLEVELS] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
