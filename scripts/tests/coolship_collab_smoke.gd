# coolship_collab_smoke.gd — summer coolshipping on cave air + Wren's coolship
# collab (user 12-21):
#   · each cave floor has its own air temperature, colder the deeper; two
#     caverns blowing = their temperatures weighted by flow share
#   · CaveAirline.warehouse_night_f: the vents pull the warehouse's night air
#     most of the way to the air's temperature; off = outside air
#   · in the real Sour Warehouse: a warm summer night needs two nights and
#     sours with the vents off, but is a clean one-night coolship with them on;
#     the menu tells you tonight's temperature over the pan
#   · the collab's timing ("soon" / "week" / "cold") gates the follow-up lesson
#   · wren_coolship_collab plays through: wort to the warehouse → coolship →
#     one night → foeder; the batch is tagged as a collab; Wren isn't "met"
# Run:  Godot --headless --path . -s res://scripts/tests/coolship_collab_smoke.gd
extends SceneTree

const SCENE := "res://scenes/sour_warehouse.tscn"
var fail := 0
var tm
var al
var lr
var cs

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[COOLSHIP] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1
	return ok

func _set_day(total_day: int) -> void:
	var doy: int = posmod(total_day - 1, 364)
	tm.year = (total_day - 1) / 364 + 1
	tm.month = doy / 28 + 1
	tm.day = doy % 28 + 1

func _next_night() -> void:
	_set_day(tm.total_day_count() + 1)
	al._on_day_changed()

func _find(method: String) -> Array:
	var out: Array = []
	var stack: Array = [current_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.has_method(method):
			out.append(n)
		stack.append_array(n.get_children())
	return out

## Vents on, blowing a Floor 20 cavern's cold air (beats any summer night).
func _deep_vents_on() -> void:
	if al.is_active() and al.active_air_f() < 50.0:
		return
	root.get_node("/root/CraftingInventory").add("cave_battery", 1)
	al._charge()
	al._open_segment({"green_apple": 1.0}, 1.0, 1, "cave", cs.floor_air_f(cs.row_of_floor(20)))

func _wort() -> Dictionary:
	return {"name": "Cave Lambic", "style": "Lambic", "bbl": 3.0,
		"flavor_profile": {"bready": 0.3, "honey": 0.15}, "og": 1.048, "abv": 5.5, "ibu": 8}

func _pump(frames: int) -> void:
	var pd = root.get_node("/root/PortraitDialogue")
	for i in frames:
		await process_frame
		if pd.is_open():
			if pd._choices_active():
				pd._pick(0)
			else:
				pd._advance()

func _wait(cond: Callable, frames: int) -> bool:
	for i in frames:
		if cond.call():
			return true
		await _pump(1)
	return cond.call()

func _run() -> void:
	tm = root.get_node("/root/TimeManager")
	al = root.get_node("/root/CaveAirline")
	lr = root.get_node("/root/LessonRunner")
	cs = root.get_node("/root/CaveState")
	var ci = root.get_node("/root/CraftingInventory")
	var st = root.get_node("/root/SourTransfer")
	var rel = root.get_node("/root/BrewerRelations")
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})
	al.load_save_data({})
	ci.add("cave_battery", 50)

	# ── the math ─────────────────────────────────────────────────────────────
	var entry: float = cs.floor_air_f(cs.ENTRY_ROW)
	var deep: float = cs.floor_air_f(cs.row_of_floor(20))
	_check(entry == 56.0 and deep < entry and cs.floor_air_f(cs.ENTRY_ROW - 1) > entry, "each floor has its own air: the deeper, the colder (entry %.1f°F, Floor 20 %.1f°F)" % [entry, deep])
	_check(cs.floor_air_f(cs.ROWS - 1) >= cs.MIN_AIR_F, "the bottom of the cave bottoms out at %.0f°F" % cs.MIN_AIR_F)
	var mixed: float = cs.blend_air_f([{"flow": 0.25, "air_f": 56.0}, {"flow": 0.75, "air_f": 46.0}])
	_check(absf(mixed - 48.5) < 0.01, "25%% shallow 56°F + 75%% deep 46°F air blows at %.1f°F" % mixed)
	_check(al.warehouse_night_f(75.0, tm.total_day_count()) == 75.0, "vents off: the warehouse night is just the outside night")
	var d0: int = tm.total_day_count()
	ci.add("cave_battery", 1)
	al._charge()
	al._open_segment({"green_apple": 1.0}, 1.0, 1, "cave", entry)
	var sh70: float = al.warehouse_night_f(70.0, d0)
	var sh80: float = al.warehouse_night_f(80.0, d0)
	print("[COOLSHIP]      shallow air: 70°F night → %.1f°F · 80°F night → %.1f°F" % [sh70, sh80])
	_check(sh70 <= SourTimeline.COOLSHIP_WARM_F, "shallow cave air turns a 70°F night cold (%.1f°F)" % sh70)
	_check(sh80 > SourTimeline.COOLSHIP_WARM_F and sh80 < SourTimeline.COOLSHIP_WARM_F + 4.0, "…but in an 80°F heat wave it only takes the edge off (%.1f°F)" % sh80)
	al._open_segment({"green_apple": 1.0}, 1.0, 1, "cave", deep)
	var dp80: float = al.warehouse_night_f(80.0, d0)
	_check(dp80 <= SourTimeline.COOLSHIP_WARM_F, "deep air (Floor 20) beats the heat wave (%.1f°F)" % dp80)
	_check(al.air_f_on_day(d0) == deep and al.active_air_f() == deep, "the airline remembers the air's temperature")
	al._open_segment({"green_apple": 1.0}, 0.5, 1, "cave", deep)
	_check(al.warehouse_night_f(80.0, d0) > dp80, "a line turned down to 50%% cools less (%.1f°F)" % al.warehouse_night_f(80.0, d0))
	var frozen: float = al.warehouse_night_f(20.0, d0)
	_check(frozen >= 34.0 and frozen <= SourTimeline.COOLSHIP_WARM_F, "a freezing night is warmed toward the cave air, but stays a cold night (%.1f°F)" % frozen)
	_check(al.strength_on_day(d0 - 5) == 0.0, "before the vents went on, no cooling")
	al.deactivate()

	# ── a warm summer night in the real warehouse ────────────────────────────
	change_scene_to_file(SCENE)
	for i in 8:
		await process_frame
	var coolships: Array = _find("is_cooled")
	var foeders: Array = _find("sour_maturity")
	if not _check(coolships.size() == 1 and foeders.size() >= 1, "warehouse has a coolship and foeders"):
		quit(1)
		return
	var cool = coolships[0]
	var summer := -1
	for d in range(1, 365):
		var o: float = cool.outside_night_f(d)
		if o > SourTimeline.COOLSHIP_WARM_F + 4.0 and o < 70.0:
			summer = d
			break
	_check(summer > 0, "the calendar has a warm summer night (day %d, %.0f°F outside)" % [summer, cool.outside_night_f(summer)])
	_set_day(summer)
	al._on_day_changed()
	# Vents off: the old problem.
	_check(cool.night_temp_f(summer) > SourTimeline.COOLSHIP_WARM_F, "vents off: a warm night over the pan (%.0f°F)" % cool.night_temp_f(summer))
	_check(cool.tonight_text().find("A warm night") >= 0, "the menu warns: %s" % cool.tonight_text())
	# Vents on: the OG's trick.
	_check(al.activate("green_apple", 1), "vents on")
	_check(cool.night_temp_f(summer) <= SourTimeline.COOLSHIP_WARM_F, "vents on: the same night is cold over the pan (%.0f°F)" % cool.night_temp_f(summer))
	_check(cool.tonight_text().find("cave air is cooling it") >= 0 and cool.tonight_text().find("A cold night") >= 0, "the menu says so: %s" % cool.tonight_text())
	cool._open_menu()
	var menu = current_scene.find_child("CoolshipMenu", true, false)
	var tonight = menu.find_child("Tonight", true, false) if menu else null
	_check(tonight != null and String(tonight.text).begins_with("Tonight over the pan:"), "the coolship menu shows tonight over the pan")
	if menu:
		menu.queue_free()
	await process_frame

	# ── the collab's timing ──────────────────────────────────────────────────
	lr.completed["brad_theo_cave"] = true
	lr.completed["brad_wren_yeast_vents"] = true
	lr.completed_day["brad_wren_yeast_vents"] = tm.total_day_count()
	tm.hour = 9
	lr._action("plan_coolship_collab", {"when": "cold"})
	_next_night()
	_check(not lr._lesson_ready("wren_coolship_collab"), "\"wait for a cold night\" in summer: Wren doesn't come yet")
	lr._action("plan_coolship_collab", {"when": "week"})
	_check(not lr._lesson_ready("wren_coolship_collab"), "\"a week\": not the next day")
	lr._action("plan_coolship_collab", {"when": "soon"})
	lr.flags["brad_wren_yeast_vents:coolship_collab_when"] = "soon"
	_check(not lr._lesson_ready("wren_coolship_collab"), "\"tomorrow\": not today")
	_next_night()
	_deep_vents_on()
	_check(lr._lesson_ready("wren_coolship_collab"), "\"tomorrow\": she's due the next day")
	for id in LessonDatabase.ids():   # (the other lessons aren't what this test is about)
		if id != "wren_coolship_collab" and not lr.completed.has(id):
			lr.completed[id] = true
	_check(lr.visitor_due() == "Wren", "Wren is the visitor due (%s)" % lr.visitor_due())

	# ── brew day ─────────────────────────────────────────────────────────────
	var wren_before: float = rel.get_rapport("Wren")
	lr.start_lesson("wren_coolship_collab")
	_check(await _wait(func(): return not lr._tasks.is_empty(), 2000), "Wren talks you into brew day")
	st.receive_batch(_wort())
	_check(await _wait(func(): return lr._tasks.size() == 1 and String(lr._tasks.values()[0].get("event", "")) == "coolship_filled", 2000), "wort knocked out to the warehouse; next: the coolship")
	cool._pull()
	_check(await _wait(func(): return String(cool.current_batch.get("collab_with", "")) == "Wren", 2000), "into the coolship — tagged as the collab with Wren")
	_check(await _wait(func(): return not lr._tasks.is_empty() and String(lr._tasks.values()[0].get("event", "")) == "coolship_racked", 2000), "next: one night, then the foeder")
	_next_night()
	_deep_vents_on()
	_check(cool.is_cooled(), "one summer night with the vents on and it's cool")
	_check(cool.coolship_vinegar() == 0.0, "…and no vinegar")
	_check(not cool.cave_notes().is_empty(), "it picked up the cave air: %s" % str(cool.cave_notes()))
	var fd = null
	for f in foeders:
		if not f.has_beer():
			fd = f
			break
	cool._transfer_to(fd)
	_check(fd != null and String(fd.batch_data.get("collab_with", "")) == "Wren", "racked into %s, still the Wren collab" % (fd.get_display_name() if fd else "?"))
	_check(await _wait(func(): return lr.completed.has("wren_coolship_collab"), 3000), "the collab lesson finishes")
	_check(lr.has_flag("wren_coolship_collab_done"), "collab done flag")
	_check(rel.get_rapport("Wren") > wren_before, "Wren warms up (%.1f → %.1f)" % [wren_before, rel.get_rapport("Wren")])
	_check(not rel.has_met("Wren"), "still not her first meeting (that's at Vista Point)")

	print("[COOLSHIP] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
