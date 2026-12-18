# Week-1 lesson PLAYTHROUGH on the real brewery scene (not just data checks).
# Loads main.tscn as a new game, lets the visit spawner bring each teacher in,
# talks to them through NPCCharacter.interact(), clicks through every dialogue
# line and choice, and does each task with the same calls the game makes.
# Sleeps the way EndDayHud does. Logs everything and fails on a stuck lesson.
# Run: Godot --headless -s res://scripts/tests/week1_playthrough.gd
# (Brad's Day 7 harvest is skipped: it needs the waste-out minigame.)
extends SceneTree

var lr
var fail := 0
var choice_pick := 0          # which choice index to click (cycled per choice)
var lines_seen := 0
var choices_seen := 0

func _init() -> void:
	_run.call_deferred()

func _say(msg: String) -> void:
	print("[PLAY] ", msg)

func _err(msg: String) -> void:
	push_error(msg)
	print("[PLAY] !! ", msg)
	fail += 1

# ── frame pump: drives dialogue like a player pressing E / clicking a choice ──
func _pump(frames: int) -> void:
	var pd = root.get_node("/root/PortraitDialogue")
	for i in frames:
		await process_frame
		if pd.is_open():
			if pd._choices_active():
				choices_seen += 1
				var n: int = pd._choices.size()
				pd._pick(choice_pick % n)
				choice_pick += 1
			else:
				lines_seen += 1
				pd._advance()

func _wait_until(cond: Callable, max_frames: int, what: String) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await _pump(1)
	_err("timed out waiting for: " + what)
	return false

func _npc_node(name: String):
	for n in get_nodes_in_group("npc"):
		if is_instance_valid(n) and NpcAppearances.canonical(String(n.npc_name)) == name:
			return n
	return null

func _player():
	return get_first_node_in_group("player")

func _open_task() -> Dictionary:
	for tid in lr._tasks.keys():
		return lr._tasks[tid]
	return {}

# ── talk to a teacher once the spawner has brought them in ──
func _talk(name: String) -> bool:
	_say("waiting for %s to arrive…" % name)
	if not await _wait_until(func(): return _npc_node(name) != null, 900, name + " to spawn"):
		return false
	_npc_node(name).interact(_player())
	if not lr.is_running():
		_err("%s did not start a lesson on interact" % name)
		return false
	_say("lesson started: " + lr._running)
	return true

# ── do whatever the open task wants, the way the game would ──
func _do_task(t: Dictionary) -> void:
	var ev: String = String(t.get("event", ""))
	var poll: String = String(t.get("poll", ""))
	_say("task → event='%s' poll='%s' objective='%s'" % [ev, poll, t.get("objective", "")])
	match ev:
		"recipe_saved":
			root.get_node("/root/RecipeLibrary").add_recipe({"name": "Collab Pale", "style": "American Pale Ale",
				"yeast": "Pacific Hoppy", "dry_hops": [{"hop": "Cascade", "lbs": 2.0}]})
		"brew_knocked_out":
			for h in ["brew_started", "mash_stuck", "lauter_started", "boil_started", "whirlpool_started"]:
				lr.notify(h, {})
			root.get_node("/root/BrewLog").register_brew({"name": "Collab Pale", "style": "American Pale Ale"})
		"tank_read_taken":
			var fi = _fermentor_interaction()
			if fi == null:
				_err("no fermentor interaction found for Tank Reads")
				lr.notify("tank_read_taken", {})
			else:
				fi._show_tank_reads()
				var pop = current_scene.get_node_or_null("TankReadsPopup")
				if pop == null:
					for c in root.get_children():
						if c.name == "TankReadsPopup": pop = c
				if pop: pop.queue_free(); root.get_node("/root/MenuStack").pop()
		"taproom_opened":
			root.get_node("/root/GameManager").enter_taproom()
		"taproom_closed":
			root.get_node("/root/GameManager").leave_taproom()
		"pint_poured":
			var pm = load("res://scripts/taproom/pour_minigame.gd").new()
			root.add_child(pm)
			await process_frame
			pm.pour_complete.emit({"completed": true, "pour_tag": "foamy"})
			pm.queue_free()
		"customer_served":
			for i in int(t.get("count", 1)):
				var c = load("res://scripts/taproom/customer_base.gd").new()
				c.satisfaction = 80.0
				root.add_child(c)
				await process_frame
				if i == 0:
					c.customer_left.emit(c, "impatient")   # one walk-out → hint bark
				c.customer_left.emit(c, "satisfied")
				c.queue_free()
		"keg_tapped":
			lr.notify("keg_tapped", {})
		_:
			match poll:
				"at_hop_yard":
					change_scene_to_file("res://scenes/outside.tscn")
				"hops_watered":
					var fs = root.get_node("/root/FarmState")
					fs.water(_hop_cell())
				"quick_grow_applied":
					root.get_node("/root/FarmState").apply_fertilizer(_hop_cell(), FarmPlot.Fertilizer.QUICK_GROW)
				_:
					_err("harness doesn't know how to do task ev=%s poll=%s" % [ev, poll])

func _fermentor_interaction():
	for n in get_nodes_in_group("fermentor_tanks"):
		for c in n.get_children():
			if c.has_method("_show_tank_reads"):
				return c
		if n.get_parent():
			for c in n.get_parent().get_children():
				if c.has_method("_show_tank_reads") and c.get("_tank") == n:
					return c
	for n in current_scene.find_children("*", "", true, false):
		if n.has_method("_show_tank_reads"):
			return n
	return null

## A growing hop cell (plants one on cell 0 if the yard is empty).
func _hop_cell() -> int:
	var fs = root.get_node("/root/FarmState")
	for i in fs.cells.size():
		var c: Dictionary = fs.cells[i]
		if int(c.crop_type) == FarmPlot.CropType.HOPS and int(c.state) in [FarmPlot.PlotState.PLANTED, FarmPlot.PlotState.GROWING]:
			return i
	return 0

func _plant_hops() -> void:
	var fs = root.get_node("/root/FarmState")
	fs.plow(0); fs.build_trellis(0)
	var ok: bool = fs.plant(0, FarmPlot.CropType.HOPS, "Cascade")
	_say("planted a hop on cell 0: %s (state %s)" % [ok, fs.cells[0].state])

# ── run a lesson to the end, doing its tasks ──
func _play_lesson(id: String, max_frames: int = 6000) -> void:
	var frames := 0
	while lr.is_running() and frames < max_frames:
		await _pump(1)
		frames += 1
		var t: Dictionary = _open_task()
		if not t.is_empty() and not root.get_node("/root/PortraitDialogue").is_open() and not t.get("_done_by_harness", false):
			# optional tasks are left to finish in the background; still do them
			t["_done_by_harness"] = true
			await _do_task(t)
			if String(t.get("poll", "")) == "at_hop_yard":
				await _wait_until(func(): return not lr._tasks.values().any(func(x): return String(x.get("poll", "")) == "at_hop_yard"), 900, "hop-yard task to finish outside")
				_say("now in: " + str(current_scene.scene_file_path if current_scene else "?"))
				change_scene_to_file("res://scenes/main.tscn")
				await _pump(120)
	if lr.is_running():
		_err("%s still running after %d frames (step stuck?) tasks=%s" % [id, frames, lr._tasks])
	elif not lr.completed.has(id):
		_err("%s ended but isn't marked complete" % id)
	else:
		_say("✔ %s complete (lines %d, choices %d)" % [id, lines_seen, choices_seen])
	lines_seen = 0; choices_seen = 0

# ── sleep the way EndDayHud does (no report screen) ──
func _sleep() -> void:
	var tm = root.get_node("/root/TimeManager")
	for h in (24 - tm.hour) + 6:
		for tank in get_nodes_in_group("fermentor_tanks"):
			if tank.state in [1, 2, 3, 4]:
				tank._on_hour_changed(-1)
	tm._advance_day()
	tm.hour = 6
	tm._prev_hour = 6
	tm.hour_changed.emit(6)
	root.get_node("/root/EndDayHud")._advance_offscene_day_systems(tm)
	await _pump(5)
	_say("── slept → game day %d (%s) ──" % [lr.game_day(), tm.weekday_name()])

func _set_hour(h: int) -> void:
	var tm = root.get_node("/root/TimeManager")
	tm.hour = h
	tm._day_timer = (h / 24.0) * tm.REAL_SECONDS_PER_DAY
	tm.hour_changed.emit(h)

func _texts() -> void:
	# give scheduled texts a few poll ticks, then do any text task
	await _pump(150)
	var t := _open_task()
	if not t.is_empty():
		await _do_task(t)
		await _pump(90)

func _run() -> void:
	lr = root.get_node("/root/LessonRunner")
	var gm = root.get_node("/root/GameManager")
	gm.is_new_game = true
	change_scene_to_file("res://scenes/main.tscn")
	await _pump(60)
	# the brewery-naming prompt opens on a new game; close it
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free(); root.get_node("/root/MenuStack").pop()
	_say("game day %d, %s, %02d:00" % [lr.game_day(), root.get_node("/root/TimeManager").weekday_name(), root.get_node("/root/TimeManager").hour])
	if _player() == null: _err("no player in main scene")

	# Day 1 — talking to a teacher early must not burn their first meeting
	var rel0 = root.get_node("/root/BrewerRelations")
	for early in ["Farmer Otis", "Taproom Liz", "Brad"]:
		var n = _npc_node(early)
		if n:
			n.interact(_player())
			await _pump(30)
			if rel0.has_met(early): _err("talking to %s on Day 1 marked them met (lesson lost)" % early)
			if lr.is_running(): _err("%s started a lesson on Day 1" % early)
	# Day 1 — Ron's tutorial
	for id in ["ron_first_taproom_shift", "otis_hop_yard", "liz_friday_rush"]:
		if lr._lesson_ready(id): _err("%s ready on Day 1 — gates wrong" % id)
	if await _talk("Taproom Ron"):
		await _play_lesson("ron_brewing_tutorial")
	await _sleep()

	# Day 2 — morning text (tank reads), then Ron at 5 pm
	await _texts()
	if lr._lesson_ready("ron_first_taproom_shift"): _err("Ron's shift ready before 5 pm")
	_set_hour(17)
	if await _talk("Taproom Ron"):
		await _play_lesson("ron_first_taproom_shift")
	if gm.is_taproom_mode(): gm.leave_taproom()
	await _sleep()

	# Day 3 — biotrans text, Otis
	await _texts()
	if not lr.has_flag("biotrans_taught"): _err("Day 3 biotrans text never arrived")
	_plant_hops()
	if await _talk("Farmer Otis"):
		await _play_lesson("otis_hop_yard")
	await _sleep()   # D4
	await _sleep()   # D5 (Friday)

	# Day 5 — Friday: Liz needs the taproom open
	if lr._lesson_ready("liz_friday_rush"): _err("Liz ready with the taproom closed")
	gm.enter_taproom()
	await _pump(10)
	if await _talk("Taproom Liz"):
		await _play_lesson("liz_friday_rush")
	gm.leave_taproom()

	_say("flags: %s" % lr.flags)
	_say("traits: %s" % lr.traits)
	_say("scheduled: " + str(lr.scheduled.map(func(s): return "%s@%s" % [str(s.get("id")), str(s.get("due_day"))])))
	var rel = root.get_node("/root/BrewerRelations")
	for who in ["Taproom Ron", "Farmer Otis", "Taproom Liz"]:
		_say("%s met=%s standing=%.1f" % [who, rel.has_met(who), rel.get_standing(who)])
	var nb = root.get_node("/root/BrewersNotebook")
	for k in ["recipe_basics", "learning_paths", "tank_reads", "taproom_service", "biotrans_dry_hop", "hop_yard_care"]:
		if not nb.entries[k].is_unlocked: _err("notebook entry %s not unlocked" % k)

	print("WEEK1 PLAYTHROUGH: %s" % ("PASS" if fail == 0 else "FAIL (%d)" % fail))
	quit(fail)
