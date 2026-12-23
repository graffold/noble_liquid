# cave_air_oak_smoke.gd — pumping cold cave air into the Sour Warehouse pulls
# oak (user 12-21). Wood breathes: each swing in the room's temperature pushes
# beer into the staves and back out. Every day the vents switch on or off (or
# the blend's temperature changes) is a swing, so:
#   · a foeder whose room had cave air pumped in again and again pulls more
#     wood than one under a steady line (same beer, same room)
#   · inside the warehouse = the weather outside, unless cave air is pumped in,
#     and it never drops below freezing
#   · colder (deeper) air swings the room harder
#   · the foeder's oak goes along into the barrel, and to packaging
# Run:  Godot --headless --path . -s res://scripts/tests/cave_air_oak_smoke.gd
extends SceneTree

const SCENE := "res://scenes/sour_warehouse.tscn"
var fail := 0
var tm
var al
var cs
# Loaded at run time: naming these classes here would compile them before the autoloads exist.
var FoederScript
var Timeline

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[OAKAIR] %s %s" % ["ok  " if ok else "FAIL", msg])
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

func _wort() -> Dictionary:
	return {"name": "Cave Lambic", "style": "Lambic", "bbl": 3.0,
		"flavor_profile": {"bready": 0.3, "honey": 0.15}, "og": 1.048, "abv": 5.5, "ibu": 8}

func _vents_on(air_f: float) -> void:
	root.get_node("/root/CraftingInventory").add("cave_battery", 1)
	al.charge_days_remaining = 0.0
	al._charge()
	al._open_segment({"green_apple": 1.0}, 1.0, 1, "cave", air_f)

## Run `days` nights. pump_every > 0: vents on for that many days, off for
## that many, and so on (pumping cave air in again and again); 0 = a steady line.
func _run_days(days: int, pump_every: int, air_f: float) -> void:
	for i in days:
		_set_day(tm.total_day_count() + 1)
		al._on_day_changed()
		var want_on: bool = pump_every == 0 or (i / pump_every) % 2 == 0
		if want_on and not al.is_active():
			_vents_on(air_f)   # (also tops the battery up on a steady line)
		elif not want_on and al.is_active():
			al.deactivate()

func _run() -> void:
	await process_frame
	FoederScript = load("res://scripts/brewing/foeder.gd")
	Timeline = load("res://scripts/brewing/sour_timeline.gd")
	tm = root.get_node("/root/TimeManager")
	al = root.get_node("/root/CaveAirline")
	cs = root.get_node("/root/CaveState")
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})
	al.load_save_data({})
	var shallow: float = cs.floor_air_f(cs.ENTRY_ROW)
	var deep: float = cs.floor_air_f(cs.row_of_floor(30))

	# ── the room swing per pump-in ───────────────────────────────────────────
	var summer := -1
	for d in range(1, 365):
		if al.room_temp_on_day(d) >= 68.0:
			summer = d
			break
	_set_day(summer)
	_vents_on(shallow)
	var sh: float = al.room_shift_f(summer)
	_vents_on(deep)
	var dp: float = al.room_shift_f(summer)
	print("[OAKAIR]      summer room %.0f°F: shallow air shifts it %.1f°F, Floor 30 air %.1f°F" % [al.room_temp_on_day(summer), sh, dp])
	_check(sh < 0.0 and dp < sh, "pumping cave air in cools the room, deeper air more (%.1f vs %.1f °F)" % [sh, dp])
	var wm = root.get_node("/root/WeatherManager")
	_check(absf(al.warehouse_temp_f(summer) - (float(wm.air_temp_on_day(summer)) + dp)) < 0.01, "vents on: the warehouse is the weather pulled toward the cave air (%.0f°F)" % al.warehouse_temp_f(summer))
	al.deactivate()
	_check(al.room_shift_f(summer + 3) == 0.0, "vents off: no shift")
	_check(al.warehouse_temp_f(summer + 3) == float(wm.air_temp_on_day(summer + 3)) and Timeline.warehouse_f(summer + 3) == float(wm.air_temp_on_day(summer + 3)),
		"vents off: inside the warehouse is the weather outside (%.0f°F)" % al.warehouse_temp_f(summer + 3))

	# ── the building never freezes ───────────────────────────────────────────
	var coldest_out := 999.0
	var coldest_in := 999.0
	for d in range(1, 365):
		coldest_out = minf(coldest_out, float(wm.air_temp_on_day(d)))
		coldest_in = minf(coldest_in, al.warehouse_temp_f(d))
	_check(coldest_in >= al.MIN_ROOM_F, "the warehouse never drops below freezing (coldest %.0f°F inside, %.0f°F outside)" % [coldest_in, coldest_out])
	_check(al.warehouse_night_f(5.0, summer + 3) >= al.MIN_ROOM_F, "…not even on a 5°F night")

	change_scene_to_file(SCENE)
	for i in 8:
		await process_frame
	var foeders: Array = _find("oak_extraction").filter(func(n): return is_instance_of(n, FoederScript))
	var racks: Array = get_nodes_in_group("barrel_pallets")
	if not _check(foeders.size() >= 2 and racks.size() >= 1, "warehouse has foeders and barrel racks"):
		quit(1)
		return

	# ── same beer, same room: a steady line vs pumping cold air in again and again
	var steady = foeders[0]
	_set_day(summer)
	_vents_on(shallow)
	steady.receive_batch(_wort())
	_run_days(60, 0, shallow)
	var st_c: Dictionary = steady.oak_climate()
	var st_oak: float = steady.oak_extraction()
	var wood_s: float = float(steady.oak_notes().get("wood", 0.0))
	print("[OAKAIR]      steady line, 60 days: %.0f°F of swing (%.0f from the vents, %d pump-ins) → oak %.0f%%" % [float(st_c.swing_f), float(st_c.vent_swing_f), int(st_c.vent_events), st_oak * 100.0])
	_check(int(st_c.vent_events) == 0, "a steady line isn't pumping cold air in and out")

	var pumped = foeders[1]
	_set_day(summer + 364)   # the same 60 days a year later
	al.deactivate()
	pumped.receive_batch(_wort())
	_run_days(60, 3, deep)
	var pu_c: Dictionary = pumped.oak_climate()
	var pu_oak: float = pumped.oak_extraction()
	print("[OAKAIR]      pumped every 3 days, 60 days: %.0f°F of swing (%.0f from the vents, %d pump-ins) → oak %.0f%%" % [float(pu_c.swing_f), float(pu_c.vent_swing_f), int(pu_c.vent_events), pu_oak * 100.0])
	_check(int(pu_c.vent_events) >= 15 and int(pu_c.vent_events) <= 20, "pumping cold air in and out counts each swing (%d)" % int(pu_c.vent_events))
	_check(pu_oak > st_oak * 1.5, "…and pulls a lot more oak (%.0f%% vs %.0f%%)" % [pu_oak * 100.0, st_oak * 100.0])
	var wood_p: float = float(pumped.oak_notes().get("wood", 0.0))
	_check(wood_p > wood_s and float(pumped.current_flavor().get("wood", 0.0)) > 0.0, "more wood in the flavor (%.2f vs %.2f)" % [wood_p, wood_s])
	_check(pumped._status_text().find("cave air swung it") >= 0, "the foeder shows it: %s" % pumped._status_text().split("\n")[-1])
	_check(float((pumped.pkg_batch().get("barrel_notes", {}) as Dictionary).get("wood", 0.0)) > 0.0, "bottling straight from the foeder keeps its oak")

	# ── into a barrel: the foeder's oak comes along, and the barrel keeps swinging
	var rack = racks[0]
	_check(rack.fill_barrel_from(pumped), "fill a barrel from the pumped foeder")
	var bi: int = 0
	for i in rack.barrels.size():
		if rack.barrel_has_beer(i):
			bi = i
	var prior: float = float((rack.barrels[bi].batch_data.get("oak_notes_prior", {}) as Dictionary).get("wood", 0.0))
	_check(absf(prior - wood_p) < 0.001, "the barrel carries the foeder's wood (%.2f)" % prior)
	var b0: float = float(rack._oak_notes_for(bi).get("wood", 0.0))
	_run_days(30, 3, deep)
	var info: Dictionary = rack.barrel_aging_info(bi)
	_check(int(info.vent_events) >= 8 and int(info.vent_events) <= 10 and float(info.vent_swing_f) > 0.0, "the barrel feels the pump-ins too (%d, %.0f°F)" % [int(info.vent_events), float(info.vent_swing_f)])
	_check(float(rack._oak_notes_for(bi).get("wood", 0.0)) > b0, "…and keeps pulling wood on top")

	print("[OAKAIR] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
