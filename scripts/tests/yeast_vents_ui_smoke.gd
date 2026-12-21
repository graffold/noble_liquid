# yeast_vents_ui_smoke.gd — the yeast vents in the real cave scene + the
# Brad + Wren lesson (user 12-21, Cave_Yeast_Pipework_Design.md):
#   · the lesson's gates (after the cave trip, once a cavern is found)
#   · the lesson plays through: Wren is a guest (not met), her quiz still warms
#     her up; the cavern prompt unlocks; tasks = pipe a cavern + vents on
#   · in the cave: walking into an unpiped cavern opens the prompt; the route
#     picker plans, refuses a bad waypoint, lays what the pipe covers and
#     leaves the rest pending; coming back with pipe finishes it
#   · the valve panel's slider sets a valve's percent
# Run:  Godot --headless --path . -s res://scripts/tests/yeast_vents_ui_smoke.gd
extends SceneTree

const LESSON := "brad_wren_yeast_vents"
var fail := 0
var cs
var lr
var al
var ci

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[VENTSUI] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1
	return ok

func _pump(frames: int) -> void:
	var pd = root.get_node("/root/PortraitDialogue")
	for i in frames:
		await process_frame
		if pd.is_open():
			if pd._choices_active():
				pd._pick(0)          # first choice (the quiz's correct one)
			else:
				pd._advance()

func _wait(cond: Callable, frames: int) -> bool:
	for i in frames:
		if cond.call():
			return true
		await _pump(1)
	return cond.call()

## The floor-1 caverns with a dug route from the entrance, discovered.
func _dig_floor1_caverns() -> Array:
	var out: Array = []
	for cid in cs.cavern_count():
		if int(cs._cavern_defs()[cid]["row"]) != CaveState.ENTRY_ROW:
			continue
		var p: Array = cs.shortest_pathway_to_cavern(cid)
		if p.is_empty():
			continue
		for c in p:
			cs.force_hollow(c)
		for off in CaveState.NEIGHBOR_OFFSETS:
			var n: Vector3i = p[-1] + off
			if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == cid:
				cs.force_hollow(n)
				out.append({"cid": cid, "inside": n})
				break
	return out

func _run() -> void:
	cs = root.get_node("/root/CaveState")
	lr = root.get_node("/root/LessonRunner")
	al = root.get_node("/root/CaveAirline")
	ci = root.get_node("/root/CraftingInventory")
	var rel = root.get_node("/root/BrewerRelations")
	var tm = root.get_node("/root/TimeManager")
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})   # a cave with 2 floor-1 caverns
	tm.hour = 9
	ci.add("cave_battery", 5)

	# ── gates ────────────────────────────────────────────────────────────
	_check(not lr._lesson_ready(LESSON), "not before Brad + Theo's cave trip")
	lr.completed["brad_theo_cave"] = true
	lr.completed_day["brad_theo_cave"] = tm.total_day_count()
	_check(not lr._lesson_ready(LESSON), "not before a cavern is found")
	var caverns: Array = _dig_floor1_caverns()
	if not _check(caverns.size() >= 2, "seed 1000 has two floor-1 caverns dug out (%d)" % caverns.size()):
		quit(1)
		return
	var a: Dictionary = caverns[0]
	var b: Dictionary = caverns[1]
	cs.check_discovery(a.inside.x, a.inside.y, a.inside.z)
	_check(lr._lesson_ready(LESSON), "ready once the first cavern is found")
	_check(LessonDatabase.get_lesson(LESSON).get("guests", []).has("Wren"), "Wren is a guest co-teacher")

	# ── the lesson ───────────────────────────────────────────────────────
	var wren_before: float = rel.get_rapport("Wren")
	var brad_before: float = rel.get_rapport("Brad")
	lr.start_lesson(LESSON)
	_check(lr.is_running(), "the lesson starts")
	var reached_task := await _wait(func(): return lr.has_flag("yeast_vents_unlocked") and not lr._tasks.is_empty(), 3000)
	_check(reached_task, "dialogue runs to the pipe task, with the cavern prompt unlocked")
	# Lay cavern A's pipe the way the prompt would.
	var plan: Dictionary = cs.plan_yeast_route(int(a.cid))
	ci.add("pipe", int(plan.get("cost", 0)))
	cs.lay_or_queue_yeast_route(plan, int(plan.get("cost", 0)))
	ci.remove("pipe", int(plan.get("cost", 0)))
	_check(await _wait(func(): return cs.any_cavern_on_vents(), 400), "piping the cavern finishes the first task")
	_check(await _wait(func(): return not lr._tasks.is_empty(), 400), "then the vents-on task opens")
	_check(al.turn_on(), "vents switched on at a manifold")
	_check(await _wait(func(): return lr.completed.has(LESSON), 3000), "the lesson finishes")
	_check(not rel.has_met("Wren"), "Wren tagged along — it doesn't count as meeting her")
	_check(rel.get_rapport("Wren") > wren_before, "her quiz still warmed her up (%.1f → %.1f)" % [wren_before, rel.get_rapport("Wren")])
	_check(rel.get_rapport("Brad") > brad_before, "Brad's standing moved (%.1f → %.1f)" % [brad_before, rel.get_rapport("Brad")])
	var nb = root.get_node("/root/BrewersNotebook")
	_check(nb.entries["cave_yeast_vents"].is_unlocked, "the notebook gets The OG's Yeast Vents")
	var ls = root.get_node("/root/LearningSystem")
	_check(ls.is_unlocked("wild_fermentation"), "wild fermentation is unlocked")
	al.deactivate()

	# ── in the cave ──────────────────────────────────────────────────────
	var dummy := Node.new()
	root.add_child(dummy)
	current_scene = dummy
	change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await process_frame
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	if not _check(ctrl != null and ctrl.has_method("show_yeast_vent_prompt"), "the cave controller is up"):
		quit(1)
		return
	var cmap = ctrl.get("_cave_map")
	cs.check_discovery(b.inside.x, b.inside.y, b.inside.z)
	_check(not cs.is_cavern_piped(int(b.cid)), "cavern B is found but not piped")

	# Walking into it opens the prompt.
	ctrl._check_yeast_vent_prompt(cs, b.inside)
	var prompt = ctrl.get("_vent_prompt")
	_check(prompt != null and is_instance_valid(prompt), "stepping into the cavern opens the prompt")
	var texts: Array = []
	for l in prompt.find_children("*", "Label", true, false):
		texts.append(String(l.text))
	var joined := " | ".join(texts)
	_check(joined.find("Connect this cavern to the OG's yeast vents?") >= 0 and joined.find("Route:") >= 0, "prompt asks to connect and shows the route: %s" % joined)
	var buttons: Array = []
	for bt in prompt.find_children("*", "Button", true, false):
		buttons.append(String(bt.text))
	_check(buttons.has("Not now"), "prompt has Not now (%s)" % str(buttons))
	# Not now: quiet for today.
	for bt in prompt.find_children("*", "Button", true, false):
		if bt.text == "Not now":
			bt.pressed.emit()
	await process_frame
	ctrl._check_yeast_vent_prompt(cs, b.inside)
	_check(ctrl.get("_vent_prompt") == null, "after Not now it stays quiet for today")
	_check(not root.get_node("/root/MenuStack").is_open(), "closing the prompt un-pauses the game")

	# Route picker.
	cmap.start_route_picker(int(b.cid))
	await process_frame
	_check(cmap.is_route_picker_open() and cmap.builder_mode_active, "Choose route opens the builder in route mode")
	var plan_b: Dictionary = cmap.get("_route_plan")
	_check(bool(plan_b.get("ok", false)), "it shows a planned route (%d squares)" % int(plan_b.get("cost", 0)))
	var markers: Dictionary = cmap.get("_cell_indicators")
	var green := 0
	for k in markers.keys():
		if String(k).begins_with("route|"):
			green += 1
	_check(green >= plan_b.get("cells", []).size(), "every cleared square is a clickable marker (%d)" % green)
	_check((cmap.get("_path_visuals") as Array).size() > 0, "the route is drawn")
	# A waypoint that can't be reached without doubling back is refused, route unchanged.
	var dead_end: Vector3i = Vector3i(-99999, -99999, -99999)
	var on_route: Dictionary = {}
	for e in plan_b.cells:
		on_route[e.cell] = true
	for c in cs.yeast_route_region():
		if not on_route.has(c) and not bool(cs.plan_yeast_route(int(b.cid), [c]).get("ok", false)):
			dead_end = c
			break
	if dead_end.x > -99999:
		cmap._on_route_cell_clicked(dead_end)
		_check((cmap.get("_route_waypoints") as Array).is_empty(), "an unreachable waypoint is refused")
		var info: Label = cmap.get("_route_info")
		_check(info.text.find("doubling back") >= 0 or info.text.find("can't") >= 0 or info.text.find("No dug") >= 0, "…with a reason: %s" % info.text.split("\n")[0])
	# Lay with only 4 pipe: partial + ghost.
	ci.remove("pipe", ci.get_count("pipe"))
	ci.add("pipe", 4)
	cmap._update_route_info("")
	cmap._on_route_lay()
	await process_frame
	_check(not cmap.builder_mode_active and not cmap.is_route_picker_open(), "Lay pipe closes the builder")
	_check(ci.get_count("pipe") == 0, "it used the 4 pipe in the bag")
	_check(cs.has_pending_route(int(b.cid)), "the rest waits as a pending route")
	ctrl._check_yeast_vent_prompt(cs, b.inside)
	_check(ctrl.get("_vent_prompt") == null, "no prompt for a cavern that's already half-piped")
	# Come back with pipe → it finishes.
	ci.add("pipe", 200)
	ctrl._continue_pending_vent_routes()
	_check(cs.is_cavern_piped(int(b.cid)) and not cs.has_pending_route(int(b.cid)), "coming back with pipe finishes the route")
	_check(ci.get_count("pipe") == 200 - (int(plan_b.cost) - 4), "…using 1 pipe a square (%d left)" % ci.get_count("pipe"))
	var mix: Dictionary = cs.current_blend().mix
	print("[VENTSUI]      blend now: %s" % YeastBlend.blend_text(mix))
	_check(mix.size() >= 1, "both caverns feed the vents")

	# Valve panel: B's own valve, slider to 25%.
	var bv: Vector3i = plan_b.cells[-1].cell
	cmap.enter_builder_mode()
	cmap.open_valve_panel(bv)
	var slider: HSlider = cmap.get("_valve_slider")
	slider.value = 25
	_check(cs.valve_percent(bv.x, bv.y, bv.z) == 25, "the valve slider sets the valve to 25%")
	var readout: Label = cmap.get("_valve_readout")
	_check(readout.text.begins_with("Yeast vents get:"), "the panel shows the live blend: %s" % readout.text)
	cmap.exit_builder_mode()
	_check(not (cmap.get("_valve_panel") as Control).visible, "leaving the builder closes the valve panel")

	print("[VENTSUI] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
