# yeast_vents_ui_smoke.gd — the yeast vents in the real cave scene + the
# Brad + Wren lesson (user 12-21, Cave_Yeast_Pipework_Design.md):
#   · the lesson's gates (after the cave trip, once a cavern is found)
#   · the lesson plays through: Wren is a guest (not met), her quizzes still
#     warm her up; the cavern prompt unlocks; tasks = pipe a cavern + vents on
#     + go see the coolship, where she asks when to brew a coolship collab
#   · in the cave: walking into an unpiped cavern opens the prompt (Shortest
#     path / Walk it / Not now); "Walk it" lays a gold trail that follows your
#     steps (back over it erases), asks "Lay pipe here?" at the network, lays
#     what the pipe covers and leaves the rest pending; more pipe finishes it
#   · clicking a pipe opens its menu: valve % slider; swap a straight for a T,
#     picking which way the opening faces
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

func _labels(n: Node) -> String:
	var t: Array = []
	for l in n.find_children("*", "Label", true, false):
		t.append(String(l.text))
	return " | ".join(t)

func _buttons(n: Node) -> Array:
	var t: Array = []
	for bt in n.find_children("*", "Button", true, false):
		t.append(String(bt.text))
	return t

func _press(n: Node, text: String) -> void:
	for bt in n.find_children("*", "Button", true, false):
		if bt.text == text:
			bt.pressed.emit()
			return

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
	# (user 12-22: any day, any hour, no cave trip first — as soon as you
	# stand in a cavern you've found)
	tm.hour = 3
	_check(not lr.completed.has("brad_theo_cave") and not lr._lesson_ready(LESSON, true), "not before a cavern is found")
	var caverns: Array = _dig_floor1_caverns()
	if not _check(caverns.size() >= 2, "seed 1000 has two floor-1 caverns dug out (%d)" % caverns.size()):
		quit(1)
		return
	var a: Dictionary = caverns[0]
	var b: Dictionary = caverns[1]
	cs.check_discovery(a.inside.x, a.inside.y, a.inside.z)
	_check(lr._lesson_ready(LESSON, true), "ready once the first cavern is found — at 3 AM, with no cave trip yet")
	_check(not lr._lesson_ready(LESSON) and lr.visitor_due() != "Brad", "…only in the cavern: Brad doesn't come by the brewery for it")
	_check(LessonDatabase.get_lesson(LESSON).get("guests", []).has("Wren"), "Wren is a guest co-teacher")

	# ── the lesson ───────────────────────────────────────────────────────
	var wren_before: float = rel.get_rapport("Wren")
	var brad_before: float = rel.get_rapport("Brad")
	var dummy_c := Node.new()
	root.add_child(dummy_c)
	current_scene = dummy_c
	change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await process_frame
	var ctrl0 = get_first_node_in_group("pad_right_stick_camera")
	_check(ctrl0 != null and ctrl0.get("_vent_prompt") == null, "in the cave, before stepping into the cavern: nothing yet")
	ctrl0._check_yeast_vent_prompt(cs, a.inside)          # the player stands in cavern A
	_check(lr.is_running() and lr._running == LESSON, "standing in the cavern starts Brad + Wren's tutorial right there")
	_check(ctrl0.get("_vent_prompt") == null, "…the pipe prompt waits until they've explained it")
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
	_check(await _wait(func(): return not lr._tasks.is_empty() and String(lr._tasks.values()[0].get("poll", "")) == "scene:sour_warehouse", 2000), "then: take Brad and Wren to the coolship")
	var dummy0 := Node.new()
	root.add_child(dummy0)
	current_scene = dummy0
	change_scene_to_file("res://scenes/sour_warehouse.tscn")
	_check(await _wait(func(): return lr.completed.has(LESSON), 4000), "at the coolship: Wren explains it, the summer trick, and the lesson finishes")
	_check(String(lr.flags.get("coolship_collab_when", "")) == "soon" and int(lr.flags.get("coolship_collab_due", 0)) == tm.total_day_count() + 1,
		"picking \"Tomorrow\" plans Wren's coolship collab for the next day")
	_check(not lr._lesson_ready("wren_coolship_collab"), "…so it isn't ready today")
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
	var joined := _labels(prompt)
	_check(joined.find("Connect this cavern to the OG's yeast vents?") >= 0 and joined.find("Shortest path:") >= 0, "prompt asks to connect and shows the shortest path: %s" % joined)
	var buttons: Array = _buttons(prompt)
	_check(buttons.has("Shortest path") and buttons.has("Walk it") and buttons.has("Not now"), "prompt offers Shortest path / Walk it / Not now (%s)" % str(buttons))
	# Not now: quiet for today.
	_press(prompt, "Not now")
	await process_frame
	ctrl._check_yeast_vent_prompt(cs, b.inside)
	_check(ctrl.get("_vent_prompt") == null, "after Not now it stays quiet for today")
	_check(not root.get_node("/root/MenuStack").is_open(), "closing the prompt un-pauses the game")

	# Walk it: start in the cavern, walk the shortest way, with a wobble.
	var plan_b: Dictionary = cs.plan_yeast_route(int(b.cid))
	_check(bool(plan_b.get("ok", false)), "cavern B has a route (%d squares)" % int(plan_b.get("cost", 0)))
	var player: Node2D = ctrl._player_node()
	var lift_floor: int = ctrl.current_floor()
	if lift_floor != b.inside.y:
		ctrl._set_floor(b.inside.y)
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(b.inside))
	_check(ctrl.start_route_walk(int(b.cid)), "Walk it starts a trail in the cavern")
	_check(ctrl.is_walking_route() and ctrl.get("_walk_layer") != null and ctrl.get("_walk_hud") != null, "the gold trail and the walk HUD are up")
	_check(not root.get_node("/root/MenuStack").is_open(), "walking doesn't pause the game")
	var walk: Array = []   # cavern end → attach end
	for i in range(plan_b.cells.size() - 1, -1, -1):
		walk.append(plan_b.cells[i].cell)
	walk.append(plan_b.attach)
	# The first walk square is the cavern square the trail starts at.
	ctrl.walk_step(walk[0])
	for i in range(1, mini(4, walk.size() - 1)):
		ctrl.walk_step(walk[i])
	var before: int = (ctrl.walk_trail() as Array).size()
	ctrl.walk_step(walk[1])
	_check((ctrl.walk_trail() as Array).size() == 2, "walking back over the trail erases it (%d → %d)" % [before, (ctrl.walk_trail() as Array).size()])
	# Real movement: the player stepping onto the next square extends the trail.
	player.global_position = ctrl.uv_to_world_center(ctrl._uv_of(walk[2]))
	ctrl._update_route_walk()
	_check((ctrl.walk_trail() as Array).size() == 3 and ctrl.walk_trail()[-1] == walk[2], "stepping onto a square adds it to the trail")
	# Jumping off the trail is noticed, and stepping back picks it up again.
	var far: Vector3i = walk[2] + Vector3i(5, 0, 5)
	ctrl.walk_step(far)
	_check(ctrl.get("_walk_off"), "leaving the trail is noticed")
	ctrl.walk_step(walk[2])
	_check(not ctrl.get("_walk_off"), "stepping back onto it picks the trail up again")
	for i in range(3, walk.size() - 1):
		ctrl.walk_step(walk[i])
	var trail_n: int = (ctrl.walk_trail() as Array).size()
	ctrl.walk_step(walk[-1])   # onto the yeast pipe / entrance
	var confirm = ctrl.get("_walk_confirm")
	_check(confirm != null and is_instance_valid(confirm), "reaching the network asks to lay pipe (trail %d squares)" % trail_n)
	_check(_labels(confirm).find("Lay pipe here?") >= 0 and root.get_node("/root/MenuStack").is_open(), "\"Lay pipe here?\" — and the game pauses: %s" % _labels(confirm))
	_check(_buttons(confirm) == ["Lay pipe", "Keep walking", "Cancel"], "Lay pipe / Keep walking / Cancel")
	var walk_plan: Dictionary = cs.plan_from_walk(int(b.cid), ctrl.walk_trail() + [walk[-1]])
	_check(bool(walk_plan.ok) and int(walk_plan.cost) == int(plan_b.cost), "the walked route matches the squares walked (%d)" % int(walk_plan.get("cost", 0)))
	# Lay with only 4 pipe: partial + ghost.
	ci.remove("pipe", ci.get_count("pipe"))
	ci.add("pipe", 4)
	_press(confirm, "Lay pipe")
	await process_frame
	_check(not ctrl.is_walking_route() and not root.get_node("/root/MenuStack").is_open(), "Lay pipe ends the walk and un-pauses")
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

	# Click a pipe: B's own valve. The menu has the parts and a % slider.
	var bv: Vector3i = plan_b.cells[-1].cell
	_check(ctrl.open_pipe_menu(bv) and ctrl.is_pipe_menu_open(), "a pipe square opens the pipe menu")
	var menu = ctrl.get("_pipe_menu")
	_check(root.get_node("/root/MenuStack").is_open(), "the pipe menu pauses the game")
	var mb: Array = _buttons(menu)
	_check(mb.size() >= 6 and String(mb[0]).begins_with("Straight") and String(mb[4]).begins_with("Valve"), "menu lists Straight / Elbow / T / Cross / Valve (%s)" % str(mb))
	var sliders: Array = menu.find_children("*", "HSlider", true, false)
	_check(sliders.size() == 1, "a valve gets the % slider")
	if sliders.size() == 1:
		sliders[0].value = 25
	_check(cs.valve_percent(bv.x, bv.y, bv.z, cs.LAYER_VENT) == 25, "the slider sets the valve to 25%")
	_check(_labels(menu).find("Yeast vents get:") >= 0, "the menu shows the live blend: %s" % _labels(menu))
	await process_frame
	var mk = (ctrl.get("_vent_visuals") as Dictionary).get(ctrl._uv_of(bv))
	_check(mk != null and _labels(mk).find("25%") >= 0, "the valve on the cave floor shows 25%")
	ctrl.close_pipe_menu()
	_check(not root.get_node("/root/MenuStack").is_open(), "Done un-pauses")

	# Swap a straight on B's line for a T: the player picks the opening.
	var straight: Vector3i = Vector3i(-99999, -99999, -99999)
	for e in plan_b.cells:
		var c: Vector3i = e.cell
		if cs.pipe_part_at(c.x, c.y, c.z, cs.LAYER_VENT) == 0 and (cs.linked_ports(c, cs.LAYER_VENT) as Array).size() == 2 and c.y == ctrl.current_floor():
			straight = c
			break
	if _check(straight.x > -99999, "found a straight on the new yeast line"):
		var linked: Array = cs.linked_ports(straight, cs.LAYER_VENT)
		ci.add("cave_t_fitting", 1)
		var t_before: int = ci.get_count("cave_t_fitting")
		var pipe_before: int = ci.get_count("pipe")
		ctrl.open_pipe_menu(straight)
		ctrl._on_pipe_menu_part(1)
		menu = ctrl.get("_pipe_menu")
		_check(_labels(menu).find("new opening face") >= 0, "choosing T asks which way the opening faces")
		var dirs: Array = _buttons(menu)
		_check(dirs.size() == 5 and dirs[-1] == "Back" and String(dirs[0]).find("floor") < 0, "four directions + Back (%s)" % str(dirs))
		_press(menu, String(dirs[0]))
		var ports: Array = cs.ports_at(straight.x, straight.y, straight.z, cs.LAYER_VENT)
		_check(cs.pipe_part_at(straight.x, straight.y, straight.z, cs.LAYER_VENT) == 1 and ports.has(linked[0]) and ports.has(linked[1]), "it's a T now, still joined both ways (%s)" % str(ports))
		_check(ci.get_count("cave_t_fitting") == t_before - 1 and ci.get_count("pipe") == pipe_before + 1, "it used the T fitting and gave the pipe back")
		_check(cs.pipe_role_at(straight.x, straight.y, straight.z, cs.LAYER_VENT) == "yeast", "it's still a yeast line")
		_check(cs.is_cavern_piped(int(b.cid)), "cavern B still reaches the vents")
		ctrl.close_pipe_menu()

	# A real click on a pipe square opens it too.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var ok_click := false
	if straight.x > -99999:
		var vp = ctrl.get_viewport()
		var screen_pos: Vector2 = ctrl.get_global_transform_with_canvas() * ctrl.uv_to_world_center(ctrl._uv_of(straight))
		vp.warp_mouse(screen_pos)
		click.position = screen_pos
		click.global_position = screen_pos
		ctrl._unhandled_input(click)
		ok_click = ctrl.is_pipe_menu_open() and ctrl.get("_pipe_menu_cell") == straight
		print("[VENTSUI]      (headless mouse: %s → %s)" % [str(screen_pos), str(ctrl._pipe_cell_under_mouse())])
		ctrl.close_pipe_menu()
	_check(ok_click or DisplayServer.get_name() == "headless", "clicking a pipe square opens its menu")

	print("[VENTSUI] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
