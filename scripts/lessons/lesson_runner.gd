# lesson_runner.gd — Autoload "LessonRunner". Plays NPC teaching lessons.
# ─────────────────────────────────────────────────────────────────────────────
# A lesson is DATA (see LessonDatabase / scripts/lessons/lessons/*.gd): a header
# plus an ordered list of steps. This node walks the steps:
#
#   say        NPC talks (PortraitDialogue).
#   ask        Personality / taste choice — no wrong answer. Each choice has a
#              standing `delta`, an in-voice `reply`; the step reveals a `trait`.
#   quiz       Facts. Choices are `correct` or not; every choice has a `reply`
#              (a wrong answer is corrected in-voice, never failed). A right
#              answer grants `xp` practice.
#   questions  Optional "Ask about…" menu; asking `min` or more pays `bonus`,
#              skipping all pays `skip` (both may reveal a trait).
#   task       The player DOES something. Waits for a game event (`event`) or a
#              polled condition (`poll`). Shows an objective in the tracker,
#              barks `hints`, and live `commentary` during the waste-out minigame.
#   graded     Lines picked by how the last task went (`grader` + `cases`).
#   reward     Unlock skills, grant XP, notebook entries, flags.
#   schedule   A text from the NPC N days later, optionally with its own task
#              (+ `flags` / `notebook` unlocked when it arrives).
#
# Tasks may set `count` (finish on the Nth event; graders see every event's
# data as `hits`). Header gates besides `trigger`: `after` (a lesson id that
# must be done), `min_day` (game day: Day 1 = the first day of a new game), `min_hour`, `friday`, `taproom_open`.
#   action     A named bespoke effect (e.g. gifting yeast).
#
# Any step may carry "if": "<cond>" (see _cond) to be skipped.
# Design: [[lesson-brad-yeast-harvest]] (the template).
extends Node

signal lesson_started(id: String)
signal lesson_finished(id: String)
signal task_finished(task_id: int, data: Dictionary)
signal trait_revealed(npc: String, trait_name: String)

# ─── Persistent state ────────────────────────────────────────────────────────
var completed: Dictionary = {}          # lesson id -> true
var completed_day: Dictionary = {}      # lesson id -> game day it finished
var flags: Dictionary = {}              # free-form story flags
var traits: Dictionary = {}             # npc -> Array[String] learned traits
var scheduled: Array = []               # [{due_day, npc, lines, task?, grader?, cases?, id}]

# ─── Runtime ─────────────────────────────────────────────────────────────────
var _running: String = ""               # id of the lesson playing now
var _ctx: Dictionary = {}               # per-run scratch (task data, deltas…)
var _tasks: Dictionary = {}             # task_id -> {event, poll, on_done?}
var _next_task_id: int = 1
var _poll_timer: float = 0.0
var _hud: CanvasLayer
var _tracker: PanelContainer
var _tracker_lbl: RichTextLabel
var _tracker_dragging: bool = false
var _tracker_drag_off: Vector2 = Vector2.ZERO
## Default sits bottom-left so the computer tab strip (top of Brewer's Desk)
## stays clickable while a brew tutorial task is active.
const TRACKER_DEFAULT_POS := Vector2(12, -1)  # y filled from viewport
var _bark: PanelContainer
var _bark_lbl: RichTextLabel
var _bark_left: float = 0.0
var _hooked_minigame: Node = null
var _commentary: Dictionary = {}
var _commentary_npc: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_hud()
	get_tree().node_added.connect(_on_node_added)
	var yi = get_node_or_null("/root/YeastInventory")
	if yi:
		yi.yeast_harvested.connect(func(b): _fire("yeast_harvested", {"batch": b}))
		if yi.has_signal("cell_count_taken"):
			yi.cell_count_taken.connect(func(b): _fire("cell_count_taken", {"batch": b}))
		if yi.has_signal("yeast_partly_pitched"):
			yi.yeast_partly_pitched.connect(func(b, n, s): _fire("yeast_pitched", {"batch": b, "billions": n, "status": s}))
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib:
		lib.recipe_added.connect(func(r): _fire("recipe_saved", {"recipe": r}))
	var blog = get_node_or_null("/root/BrewLog")
	if blog:
		# Registered at knockout, when the wort goes into the fermentor.
		blog.brew_registered.connect(func(b): _fire("brew_knocked_out", {"brew": b}))
	var hs = get_node_or_null("/root/HiringState")
	if hs:
		hs.posting_created.connect(func(pid): _fire("job_posted", {"posting": pid}))
		hs.candidate_hired.connect(func(eid): _fire("staff_hired", {"employee": eid}))
	var wp = get_node_or_null("/root/WeeklyPlan")
	if wp:
		wp.plan_changed.connect(func(): _fire("plan_changed", {}))
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm:
		sm.posted.connect(func(r): _fire("social_posted", {"report": r}))
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("taproom_mode_changed"):
		gm.taproom_mode_changed.connect(func(open: bool):
			_fire("taproom_opened" if open else "taproom_closed", {}))


func _place_tracker_default() -> void:
	if _tracker == null:
		return
	var vp: Vector2 = _tracker.get_viewport_rect().size
	_tracker.position = Vector2(12.0, maxf(80.0, vp.y - 160.0))
	_clamp_tracker()

func _clamp_tracker() -> void:
	if _tracker == null:
		return
	var vp: Vector2 = _tracker.get_viewport_rect().size
	var sz: Vector2 = _tracker.size
	if sz.x < 8.0:
		sz = Vector2(320, 90)
	_tracker.position.x = clampf(_tracker.position.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	_tracker.position.y = clampf(_tracker.position.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))

## Keep the tutorial box off the computer tab strip while Brewer's Desk is open.
func _nudge_tracker_off_computer() -> void:
	if _tracker == null or not _tracker.visible:
		return
	var scene = get_tree().current_scene if get_tree() else null
	if scene == null or scene.find_child("ComputerMenu", true, false) == null:
		_tracker.mouse_filter = Control.MOUSE_FILTER_STOP
		return
	# Clicks must reach the computer tabs while the tutorial box is up.
	_tracker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp: Vector2 = _tracker.get_viewport_rect().size
	# Computer tabs sit along the top of the desk overlay — park the box low.
	if _tracker.position.y < vp.y * 0.45:
		_tracker.position.y = maxf(80.0, vp.y - _tracker.size.y - 24.0)
		_clamp_tracker()

func _on_tracker_gui_input(event: InputEvent) -> void:
	if _tracker == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_tracker_dragging = event.pressed
		if event.pressed:
			_tracker_drag_off = _tracker.get_local_mouse_position()
		_tracker.accept_event()
	elif event is InputEventMouseMotion and _tracker_dragging:
		_tracker.position += event.relative
		_clamp_tracker()
		_tracker.accept_event()

func _process(delta: float) -> void:
	if _tracker != null and _tracker.visible:
		_nudge_tracker_off_computer()
	if _bark_left > 0.0:
		_bark_left -= delta
		if _bark_left <= 0.0:
			_bark.visible = false
	_poll_timer -= delta
	if _poll_timer > 0.0:
		return
	_poll_timer = 1.0
	for tid in _tasks.keys():
		var t: Dictionary = _tasks[tid]
		if String(t.get("poll", "")) != "" and _poll_task(t):
			_complete_task(tid, {})
	_deliver_due_texts()


# ═════════════════════════════════════════════════════════════════════════════
# Public API
# ═════════════════════════════════════════════════════════════════════════════

func is_running() -> bool:
	return _running != ""

## Game code reports something a lesson task may be waiting for
## (e.g. "tank_read_taken" from the fermentor's Tank Reads).
func notify(event: String, data: Dictionary = {}) -> void:
	_fire(event, data)

func has_flag(f: String) -> bool:
	return bool(flags.get(f, false))

func get_traits(npc: String) -> Array:
	return traits.get(npc, [])

## Brewers whose first meeting waits for their lesson — the visit spawner must
## not send them early.
func gated_visitors() -> Array:
	var out: Array = []
	for id in LessonDatabase.ids():
		var l: Dictionary = LessonDatabase.get_lesson(id)
		if l.get("first_meeting", false) and not completed.has(id):
			out.append(String(l["npc"]))
	return out

## The come-to-you NPC whose lesson is ready right now ("" if none).
func visitor_due() -> String:
	if is_running():
		return ""
	for id in LessonDatabase.ids():
		if _lesson_ready(id):
			return String(LessonDatabase.get_lesson(id)["npc"])
	return ""

## Called by NPCCharacter.interact(). Starts that NPC's ready lesson; returns
## false when there isn't one (the NPC falls back to normal talk).
func try_start_for_npc(npc: String, npc_node: Node = null) -> bool:
	if is_running():
		return false
	for id in LessonDatabase.ids():
		if String(LessonDatabase.get_lesson(id)["npc"]) == npc and _lesson_ready(id):
			start_lesson(id, npc_node)
			return true
	return false

## The player is standing in a Wild Yeast Cavern they've found: start a lesson
## that waits for that ("trigger": "cavern"), if one is ready. Returns true if
## one started.
func try_start_cavern_lesson() -> bool:
	if is_running():
		return false
	for id in LessonDatabase.ids():
		if String(LessonDatabase.get_lesson(id).get("trigger", "")) == "cavern" and _lesson_ready(id, true):
			start_lesson(id)
			return true
	return false

func start_lesson(id: String, npc_node: Node = null) -> void:
	var lesson: Dictionary = LessonDatabase.get_lesson(id)
	if lesson.is_empty() or is_running():
		return
	_running = id
	_ctx = {"npc": String(lesson["npc"]), "lesson_npc": String(lesson["npc"]), "deltas": {}, "node": npc_node}
	if npc_node and "_talking" in npc_node:
		npc_node._talking = true
	var prep: String = String(lesson.get("prepare", ""))
	if prep != "":
		_action(prep, {})
	lesson_started.emit(id)
	for step in lesson.get("steps", []):
		if not _cond(String(step.get("if", ""))):
			continue
		await _run_step(step)
	_finish_lesson(id, lesson)


# ═════════════════════════════════════════════════════════════════════════════
# Steps
# ═════════════════════════════════════════════════════════════════════════════

func _run_step(step: Dictionary) -> void:
	# A step can be spoken by a co-teacher ("npc": "Theo"); the lead returns after.
	if step.has("npc"):
		_ctx["npc"] = String(step["npc"])
		await _run_step_inner(step)
		_ctx["npc"] = String(_ctx["lesson_npc"])
	else:
		await _run_step_inner(step)

func _run_step_inner(step: Dictionary) -> void:
	match String(step.get("type", "say")):
		"say":       await _say(step.get("lines", []))
		"ask":       await _ask(step)
		"quiz":      await _quiz(step)
		"questions": await _questions(step)
		"task":      await _task(step)
		"graded":    await _graded(step)
		"reward":    _reward(step)
		"schedule":  _schedule(step)
		"action":    _action(String(step.get("name", "")), step)

func _npc() -> String:
	return String(_ctx.get("npc", ""))

func _say(lines) -> void:
	var arr: Array = lines if lines is Array else [lines]
	if arr.is_empty():
		return
	PortraitDialogue.say(PortraitLibrary.slugify(_npc()), arr, _npc())
	await PortraitDialogue.finished

func _choose(lines, choices: Array) -> String:
	var arr: Array = lines if lines is Array else [lines]
	var opts: Array = []
	for c in choices:
		opts.append({"text": String(c["text"]), "id": String(c["id"])})
	PortraitDialogue.say_with_choices(PortraitLibrary.slugify(_npc()), arr, _npc(), opts)
	var picked = await PortraitDialogue.choice_made
	# The dialogue closes right after choice_made; let it settle before the reply.
	await get_tree().process_frame
	return String(picked)

func _find(choices: Array, id: String) -> Dictionary:
	for c in choices:
		if String(c["id"]) == id:
			return c
	return choices[0] if not choices.is_empty() else {}

func _ask(step: Dictionary) -> void:
	var choices: Array = step.get("choices", [])
	var picked: String = await _choose(step.get("lines", []), choices)
	var c: Dictionary = _find(choices, picked)
	_add_delta(float(c.get("delta", 0.0)))
	if step.has("id"):
		flags["%s:%s" % [_running, step["id"]]] = String(c.get("id", ""))
	if c.has("flag"):
		flags[String(c["flag"])] = true
	if c.has("action"):
		_action(String(c["action"]), c)
	await _say(c.get("reply", []))
	if step.has("trait"):
		_reveal(String(step["trait"]))

func _quiz(step: Dictionary) -> void:
	var choices: Array = step.get("choices", [])
	var picked: String = await _choose(step.get("lines", []), choices)
	var c: Dictionary = _find(choices, picked)
	if bool(c.get("correct", false)) and step.has("xp"):
		_practice(step["xp"])
	# A choice may carry a standing "delta" for whoever's asking (a guest
	# co-teacher's quiz is how they warm up to you without a personality ask).
	_add_delta(float(c.get("delta", 0.0)))
	await _say(c.get("reply", []))

func _questions(step: Dictionary) -> void:
	var topics: Array = step.get("topics", []).duplicate()
	var asked: int = 0
	var prompt = step.get("lines", ["Anything you want to ask?"])
	while not topics.is_empty():
		var choices: Array = []
		for i in range(topics.size()):
			choices.append({"text": String(topics[i]["text"]), "id": str(i)})
		choices.append({"text": String(step.get("done_text", "That's all.")), "id": "done"})
		var picked: String = await _choose(prompt, choices)
		if picked == "done" or picked == "":
			break
		var t: Dictionary = topics[int(picked)]
		topics.remove_at(int(picked))
		asked += 1
		await _say(t.get("reply", []))
		prompt = step.get("again_lines", ["Anything else?"])
	var outcome: Dictionary = step.get("bonus", {}) if asked >= int(step.get("min", 2)) \
		else (step.get("skip", {}) if asked == 0 else {})
	if not outcome.is_empty():
		_add_delta(float(outcome.get("delta", 0.0)))
		await _say(outcome.get("reply", []))
		if outcome.has("trait"):
			_reveal(String(outcome["trait"]))
	elif step.has("trait"):
		_reveal(String(step["trait"]))

func _task(step: Dictionary) -> void:
	if bool(step.get("optional", false)):
		# Doesn't hold up the lesson — tracked in the background until done.
		var otid: int = _open_task(step)
		var npc: String = _npc()
		var done_line: String = String(step.get("done_bark", ""))
		_tasks[otid]["on_done"] = func(_d: Dictionary):
			if done_line != "":
				bark(npc, done_line)
		if step.has("start_bark"):
			bark(_npc(), String(step["start_bark"]))
		return
	var tid: int = _open_task(step)
	_tasks[tid]["objective"] = String(step.get("objective", ""))
	_set_tracker(_npc(), String(step.get("objective", "")))
	if step.has("start_bark"):
		bark(_npc(), String(step["start_bark"]))
	_commentary = step.get("commentary", {})
	_commentary_npc = _npc()
	var data: Dictionary = {}
	while true:
		var r: Array = await task_finished
		if int(r[0]) == tid:
			data = r[1]
			break
	_commentary = {}
	_set_tracker("", "")
	_ctx["last_task"] = data
	if data.has("batch"):
		_ctx["batch"] = data["batch"]
	if step.has("done_bark"):
		bark(_npc(), String(step["done_bark"]))

func _graded(step: Dictionary) -> void:
	var key: String = _grade(String(step.get("grader", "")), _ctx.get("last_task", {}))
	var cases: Dictionary = step.get("cases", {})
	await _say(cases.get(key, cases.get("default", [])))

func _reward(step: Dictionary) -> void:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls:
		for s in step.get("unlock", []):
			if ls.has_method("unlock_capability"):
				ls.unlock_capability(String(s))
		var g: Dictionary = step.get("grant", {})
		for s in g.keys():
			ls.grant(String(s), float(g[s]))
	if step.has("xp"):
		_practice(step["xp"])
	var nb = get_node_or_null("/root/BrewersNotebook")
	if nb:
		for k in step.get("notebook", []):
			nb.unlock_entry(String(k))
	for f in step.get("flags", []):
		flags[String(f)] = true

func _schedule(step: Dictionary) -> void:
	var item: Dictionary = step.duplicate(true)
	item["due_day"] = _today() + int(step.get("days", 1))
	item["npc"] = _npc()
	item.erase("type")
	scheduled.append(item)

## Bespoke effects lessons can name. Keep each one small and self-contained.
func _action(action_name: String, _step: Dictionary) -> void:
	match action_name:
		"theo_fix_og_lift":
			# (user 12-02) Theo gets the OG's old lift running on the first cave trip.
			var cs = get_node_or_null("/root/CaveState")
			if cs and cs.has_method("fix_og_lift"):
				cs.fix_og_lift()
			var tm = get_node_or_null("/root/TimeManager")
			if tm and tm.has_method("spend_minutes"):
				tm.spend_minutes(30.0)
		"prep_ron_day_one":
			var blog = get_node_or_null("/root/BrewLog")
			_ctx["already_brewed"] = blog != null and not blog.all_brews.is_empty()
		"set_starter_style":
			# Ron's part-1 collab beer becomes the starter kegs.
			var style: String = String(_step.get("style", ""))
			flags["starter_style"] = style
			for ksm in get_tree().get_nodes_in_group("keg_storage_manager"):
				if ksm.has_method("restyle_starter_kegs"):
					ksm.restyle_starter_kegs(style)
		"plan_coolship_collab":
			# (user 12-21) Wren's coolship collab: "soon" (tomorrow), "week"
			# (once the vents have filled the room) or "cold" (the old way:
			# wait for a cold night outside, however long that takes).
			var when: String = String(_step.get("when", "soon"))
			flags["coolship_collab_when"] = when
			flags["coolship_collab_due"] = _today() + (7 if when == "week" else 1)
		"tag_coolship_collab":
			# The wort in the coolship is the collab beer (brewed with Wren).
			for c in get_tree().get_nodes_in_group("coolships"):
				if is_instance_valid(c) and not (c.current_batch as Dictionary).is_empty():
					c.current_batch["collab_with"] = String(_step.get("with", "Wren"))
		"theo_still_kit":
			# Theo's starter kit for the first run (once): the hookup pipe (set aside for
			# the still — MoonshineState.theo_pipe_ready, not the inventory, user 11-27),
			# off-books corn + malt, one charred log.
			if not has_flag("theo_still_kit"):
				flags["theo_still_kit"] = true
				var inv = get_node_or_null("/root/CraftingInventory")
				if inv:
					inv.add("charred_wood", 1)
				var ms = get_node_or_null("/root/MoonshineState")
				if ms:
					ms.add_off_books("corn", 50.0)
					ms.add_off_books("malt", 8.0)
					if inv:
						inv.add("mason_jar", 12)   # enough jars for the first run
						inv.add("gasket", 2)       # new leathers for the OG's hand pump
		"prep_harvest_state":
			_ctx["already_harvested"] = _yeast_already_harvested_today()
			if _ctx["already_harvested"]:
				_ctx["batch"] = _latest_vessel_batch()
		"gift_half_yeast":
			var batch = _ctx.get("batch", null)
			if batch == null:
				batch = _latest_vessel_batch()
			if batch != null:
				batch.take_cells(batch.cell_count_billions * 0.5)
			flags["brad_gift_yeast"] = true
			# Mixed-culture collab invite ~2 weeks out (fast-tracks the Friend gate).
			scheduled.append({
				"due_day": _today() + 14, "npc": "Brad", "id": "brad_mixed_culture_invite",
				"lines": ["Remember that yeast you gave me? I blended it with a couple of my house bugs. It's a MIXED CULTURE now and it's weird and wonderful.",
					"Come brew it with me at Odd Chirping. Bring boots you don't love."],
				"flags": ["collab_invite_brad_mixed_culture"],
			})


# ═════════════════════════════════════════════════════════════════════════════
# Tasks, events, polling
# ═════════════════════════════════════════════════════════════════════════════

func _open_task(step: Dictionary) -> int:
	var tid: int = _next_task_id
	_next_task_id += 1
	_tasks[tid] = {"event": String(step.get("event", "")), "poll": String(step.get("poll", "")),
		"hints": step.get("hints", {}), "npc": _npc(), "count": int(step.get("count", 1)), "hits": [],
		"base": _counter(String(step.get("poll", "")))}
	return tid

func _complete_task(tid: int, data: Dictionary) -> void:
	if not _tasks.has(tid):
		return
	var t: Dictionary = _tasks[tid]
	_tasks.erase(tid)
	if t.has("on_done"):
		(t["on_done"] as Callable).call(data)
	task_finished.emit(tid, data)

## Pale ales + IPAs. By style family, not by name: a Czech Pale Lager is no hoppy pale.
static func _is_hoppy(recipe: Dictionary) -> bool:
	return StyleSimilarity.family_of(String(recipe.get("style", ""))) == "hoppy"

func _fire(event: String, data: Dictionary) -> void:
	for tid in _tasks.keys():
		var t: Dictionary = _tasks[tid]
		# An event can name its own hint, so advice fits the beer being brewed.
		var hint_key: String = String(data.get("hint", ""))
		var hint: String = String(t.get("hints", {}).get(hint_key if hint_key != "" else event, ""))
		if hint != "":
			bark(String(t.get("npc", "")), hint)
		if String(t.get("event", "")) == event:
			# `count` tasks ("serve 3 customers") finish on the Nth event and
			# hand the grader every event's data as `hits`.
			var hits: Array = t.get("hits", [])
			hits.append(data)
			if hits.size() < int(t.get("count", 1)):
				var left: int = int(t["count"]) - hits.size()
				if t.has("objective"):
					_set_tracker(String(t["npc"]), "%s (%d to go)" % [t["objective"], left])
				continue
			var out: Dictionary = data.duplicate()
			out["hits"] = hits
			_complete_task(tid, out)

func _poll_task(t: Dictionary) -> bool:
	var p: String = String(t["poll"])
	if _is_counter(p):
		return _counter(p) > float(t.get("base", 0.0))
	return _poll(p)

func _poll(cond: String) -> bool:
	if cond.begins_with("scene:"):
		# "scene:cave" → the player is in res://scenes/cave.tscn
		var sc := get_tree().current_scene
		return sc != null and sc.scene_file_path == "res://scenes/%s.tscn" % cond.substr(6)
	if cond.begins_with("ms:"):
		# "ms:still_fixed" → a MoonshineState flag (a var, or a no-arg method like has_wash)
		var ms = get_node_or_null("/root/MoonshineState")
		if ms == null:
			return false
		var key: String = cond.substr(3)
		if ms.has_method(key):
			return bool(ms.call(key))
		return bool(ms.get(key))
	if cond.begins_with("cs:"):
		# "cs:player_at_og_lift" → a CaveState no-arg method / var (the cave)
		var cs = get_node_or_null("/root/CaveState")
		if cs == null:
			return false
		var ckey: String = cond.substr(3)
		if cs.has_method(ckey):
			return bool(cs.call(ckey))
		return bool(cs.get(ckey))
	match cond:
		"bbt_has_beer":
			for bt in get_tree().get_nodes_in_group("bright_tanks"):
				if is_instance_valid(bt) and int(bt.state) != BrightTank.BrightTankState.EMPTY:
					return true
		"biotrans_dry_hop":
			for fmt in get_tree().get_nodes_in_group("fermentor_tanks"):
				if is_instance_valid(fmt) and "biotrans_dry_hop_oz" in fmt and float(fmt.biotrans_dry_hop_oz) > 0.0:
					return true
		"vents_on":
			var al = get_node_or_null("/root/CaveAirline")
			return al != null and al.is_active()
		"sour_wort_waiting":
			# Wort knocked out to the Sour Warehouse, waiting at the coolship (or already in it).
			var st = get_node_or_null("/root/SourTransfer")
			if st and st.has_pending():
				return true
			for c in get_tree().get_nodes_in_group("coolships"):
				if is_instance_valid(c) and not (c.current_batch as Dictionary).is_empty():
					return true
		"charring_started":
			var cp = get_node_or_null("/root/CharringPitState")
			return cp != null and (cp.is_busy() or cp.is_ready())
		"post_harvest_dry_hop":
			for fmt in get_tree().get_nodes_in_group("fermentor_tanks"):
				if is_instance_valid(fmt) and "post_harvest_dry_hop_oz" in fmt and float(fmt.post_harvest_dry_hop_oz) > 0.0:
					return true
		"at_hop_yard":
			var scene := get_tree().current_scene
			return scene != null and scene.scene_file_path == "res://scenes/outside.tscn"
		"taproom_open":
			return _taproom_open()
		"hops_watered":
			for c in _growing_hop_cells():
				if bool(c.get("watered_today", false)):
					return true
		"quick_grow_applied":
			for c in _growing_hop_cells():
				if int(c.get("grow_fert", 0)) == FarmPlot.Fertilizer.QUICK_GROW:
					return true
	return false

func _on_node_added(node: Node) -> void:
	if node is WasteOutMinigame:
		_hooked_minigame = node
		node.flow_state_changed.connect(_on_flow_state)
		if not node.pathway_mode:
			_fire("harvest_simple_mode", {})
	elif node is BrewhouseManager:
		# Brew-day steps, so a lesson can talk the player through a brew.
		node.brew_started.connect(func(_r): _fire("brew_started", {}))
		node.mash_stuck.connect(func(): _fire("mash_stuck", {}))
		node.lauter_started.connect(func(): _fire("lauter_started", {}))
		node.boil_started.connect(func(_m): _fire("boil_started", {}))
		node.whirlpool_rest_started.connect(func(_m):
			_fire("whirlpool_started", {"hint": "" if _is_hoppy(node.active_recipe) else "whirlpool_not_hoppy"}))
	elif node is PourMinigame:
		# Taproom: every finished pour, with its grade (perfect / foamy / flat /
		# overpour / underpour). A cancelled pour is "pour_dumped".
		node.pour_complete.connect(func(r: Dictionary):
			if bool(r.get("completed", false)):
				_fire("pint_poured", {"pour_tag": String(r.get("pour_tag", ""))})
			else:
				_fire("pour_dumped", {}))
	elif node is CustomerBase:
		node.customer_left.connect(func(c, reason: String):
			if reason == "satisfied":
				_fire("customer_served", {"satisfaction": float(c.satisfaction)})
			elif reason == "impatient":
				_fire("customer_walked_out", {}))
	elif node is BrightTank:
		node.carbonation_complete.connect(func():
			_fire("carbonation_done", {"carb": float(node.carb_level),
				"min": float(node.carb_range_min), "max": float(node.carb_range_max)}))
	elif node is BeerKeg:
		node.beer_filled.connect(func(_k): _fire("keg_filled", {}))
	elif node.has_signal("keg_connected") and node.has_signal("keg_removed"):
		# A taproom tap slot.
		node.keg_connected.connect(func(_k): _fire("keg_tapped", {}))

func _on_flow_state(zone: String, to_drain: bool, to_keg: bool) -> void:
	if _commentary.is_empty():
		return
	var key: String = zone
	if to_drain and to_keg:
		key = "both"
	elif zone == "good" and to_drain:
		key = "good_to_drain"
	elif (zone == "empty") and to_keg:
		key = "beer_to_keg"
	elif zone == "none":
		return
	var line: String = String(_commentary.get(key, ""))
	if line != "":
		bark(_commentary_npc, line, 3.5)


# ═════════════════════════════════════════════════════════════════════════════
# Conditions + graders
# ═════════════════════════════════════════════════════════════════════════════

func _cond(c: String) -> bool:
	if c == "":
		return true
	if c.begins_with("!"):
		return not _cond(c.substr(1))
	if c.begins_with("flag:"):
		return has_flag(c.substr(5))
	if c.begins_with("pick:"):
		# "pick:<lesson>:<ask id>=<choice id>" — what the player chose in an ask.
		var kv: PackedStringArray = c.substr(5).split("=")
		return kv.size() == 2 and String(flags.get(kv[0], "")) == kv[1]
	if c.begins_with("scene:") or c.begins_with("ms:") or c.begins_with("cs:"):
		return _poll(c)
	match c:
		"already_harvested": return bool(_ctx.get("already_harvested", false))
		"already_brewed": return bool(_ctx.get("already_brewed", false))
		"counted":
			var b = _ctx.get("batch", null)
			return b != null and b.cell_count_known
		"taproom_open": return _taproom_open()
		"has_growing_hops": return not _growing_hop_cells().is_empty()
		"quick_grow_applied": return _poll("quick_grow_applied")
		"raining_today":
			var wm = get_node_or_null("/root/WeatherManager")
			return wm != null and wm.auto_waters_today()
		"has_beer_in_tank": return _beer_tank() != null
		"tank_ready": return _ready_tank() != null
		"has_staff": return _counter("more:staff") > 0.0
		"bbt_has_beer": return _poll("bbt_has_beer")
		"lines_broken": return not LineRepair.still_broken(get_tree()).is_empty()
		"coolship_collab_due":
			if not flags.has("coolship_collab_when") or _today() < int(flags.get("coolship_collab_due", 0)):
				return false
			if String(flags["coolship_collab_when"]) == "cold":
				return _outside_night_f(_today()) <= SourTimeline.COOLSHIP_WARM_F
			return true
	push_warning("[LessonRunner] unknown condition: %s" % c)
	return true

func _grade(grader: String, data: Dictionary) -> String:
	match grader:
		"harvest":
			var b = data.get("batch", _ctx.get("batch", null))
			if b == null:
				return "default"
			var r: Dictionary = b.harvest_result
			if String(r.get("mode", "")) == "simple":
				return "no_drain"
			if float(r.get("contamination", 0.0)) > 0.15:
				return "trub"
			if float(r.get("wasted_good_yeast", 0.0)) > 0.25:
				return "wasted"
			if float(r.get("beer_pints_to_keg", 0.0)) > maxf(b.slurry_pints, 1.0) * 0.3:
				return "beer"
			return "clean"
		"pitch":
			return String(data.get("status", "default"))
		"recipe":
			var r: Dictionary = data.get("recipe", {})
			if r.is_empty():
				return "default"
			if not _is_hoppy(r):
				return "not_hoppy"
			if r.get("dry_hops", []).is_empty():
				return "no_dry_hop"
			return "good"
		"pour":
			var tag: String = String(data.get("pour_tag", ""))
			return tag if tag != "" else "default"
		"shift":
			# Average satisfaction of the guests served during the task.
			var hits: Array = data.get("hits", [])
			if hits.is_empty():
				return "default"
			var sum: float = 0.0
			for h in hits:
				sum += float(h.get("satisfaction", 50.0))
			var avg: float = sum / hits.size()
			if avg >= 75.0:
				return "great"
			return "ok" if avg >= 50.0 else "rough"
		"carb":
			if not data.has("carb"):
				return "default"
			var v: float = float(data["carb"])
			if v < float(data.get("min", 0.0)):
				return "low"
			return "high" if v > float(data.get("max", 99.0)) else "on_target"
		"tank_read":
			match int(data.get("state", -1)):
				FermentorTank.FermentorState.FERMENTING: return "fermenting"
				FermentorTank.FermentorState.D_REST: return "d_rest"
				FermentorTank.FermentorState.COLD_CRASH: return "cooling"
	return "default"


# ═════════════════════════════════════════════════════════════════════════════
# Helpers
# ═════════════════════════════════════════════════════════════════════════════

func _lesson_ready(id: String, in_cavern: bool = false) -> bool:
	if completed.has(id):
		return false
	var l: Dictionary = LessonDatabase.get_lesson(id)
	var rel = get_node_or_null("/root/BrewerRelations")
	if l.get("first_meeting", false) and rel and rel.has_met(String(l["npc"])):
		return false
	# Optional gates any lesson may add to its header.
	if l.has("after") and not completed.has(String(l["after"])):
		return false
	if l.has("days_after") and _today() < int(completed_day.get(String(l.get("after", "")), 0)) + int(l["days_after"]):
		return false
	var tm = get_node_or_null("/root/TimeManager")
	if l.has("min_day") and game_day() < int(l["min_day"]):
		return false
	if l.has("min_hour") and tm and int(tm.hour) < int(l["min_hour"]):
		return false
	if bool(l.get("friday", false)) and not (tm and tm.is_friday()):
		return false
	if bool(l.get("taproom_open", false)) and not _taproom_open():
		return false
	# Any condition _cond() understands, e.g. "cs:has_discovered_cavern".
	if l.has("if") and not _cond(String(l["if"])):
		return false
	match String(l.get("trigger", "")):
		"new_game":
			return true     # Day 1: the first visitor through the door
		"tank_harvest_ready":
			return _any_tank_harvest_optimal() or _latest_vessel_batch() != null
		"day":
			return true     # only the header gates above
		"tank_ready":
			return _ready_tank() != null
		"cavern":
			return in_cavern  # only when the player stands in a found cavern (CaveDigController)
	return false

## A fermentor whose beer is READY to transfer (null if none).
func _ready_tank():
	for fmt in get_tree().get_nodes_in_group("fermentor_tanks"):
		if is_instance_valid(fmt) and "state" in fmt and int(fmt.state) == FermentorTank.FermentorState.READY:
			return fmt
	return null

## Numbers a task can wait to see go UP from when it opened
## (poll "gained:<inventory item>" or "more:<counter>").
func _counter(key: String) -> float:
	if key.begins_with("gained:"):
		var inv = get_node_or_null("/root/CraftingInventory")
		return float(inv.get_count(key.substr(7))) if inv else 0.0
	match key:
		"more:cave_digs":
			var cs = get_node_or_null("/root/CaveState")
			return float(cs._modified.size()) if cs else 0.0
		"more:cave_beams":
			var cs = get_node_or_null("/root/CaveState")
			return float(cs.beamed_cells().size()) if cs else 0.0
		"more:caverns":
			var cs = get_node_or_null("/root/CaveState")
			return float(cs._cavern_discovered.size()) if cs else 0.0
		"more:trees_felled":
			var fs = get_node_or_null("/root/ForestState")
			return float(fs._felled.size()) if fs else 0.0
		"more:staff":
			var sr = get_node_or_null("/root/StaffRoster")
			return float(sr.employees.size()) if sr else 0.0
		"more:social_posts":
			var sm = get_node_or_null("/root/SocialMediaState")
			return float(sm.post_history.size()) if sm else 0.0
	return 0.0

func _is_counter(key: String) -> bool:
	return key.begins_with("gained:") or key.begins_with("more:")

func _taproom_open() -> bool:
	var gm = get_node_or_null("/root/GameManager")
	return gm != null and gm.is_taproom_mode()

## Hop cells that are in the ground and growing (not yet ripe).
func _growing_hop_cells() -> Array:
	var out: Array = []
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		return out
	for c in fs.cells:
		if int(c.get("crop_type", 0)) == FarmPlot.CropType.HOPS and \
				int(c.get("state", 0)) in [FarmPlot.PlotState.PLANTED, FarmPlot.PlotState.GROWING]:
			out.append(c)
	return out

## The first fermentor with beer in it (null if none).
func _beer_tank():
	for fmt in get_tree().get_nodes_in_group("fermentor_tanks"):
		if is_instance_valid(fmt) and "state" in fmt and int(fmt.state) in [
				FermentorTank.FermentorState.FERMENTING, FermentorTank.FermentorState.D_REST,
				FermentorTank.FermentorState.COLD_CRASH, FermentorTank.FermentorState.CONDITIONING]:
			return fmt
	return null

func _any_tank_harvest_optimal() -> bool:
	for fmt in get_tree().get_nodes_in_group("fermentor_tanks"):
		if not is_instance_valid(fmt) or not fmt.has_method("get_harvest_readiness"):
			continue
		if fmt.yeast_already_harvested:
			continue
		if String(fmt.get_harvest_readiness().get("label", "")) == "Optimal":
			return true
	return false

func _yeast_already_harvested_today() -> bool:
	return _latest_vessel_batch() != null and not _any_tank_harvest_optimal()

func _latest_vessel_batch():
	var yi = get_node_or_null("/root/YeastInventory")
	if yi == null:
		return null
	var list: Array = yi.get_vessel_batches()
	return list.back() if not list.is_empty() else null

func _practice(xp) -> void:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return
	var d: Dictionary = xp if xp is Dictionary else {}
	for s in d.keys():
		ls.add_practice(String(s), float(d[s]))

func _reveal(trait_name: String) -> void:
	var npc: String = _npc()
	var list: Array = traits.get(npc, [])
	if list.has(trait_name):
		return
	list.append(trait_name)
	traits[npc] = list
	trait_revealed.emit(npc, trait_name)
	bark("", "🔍 You learned something about %s: %s" % [npc, trait_name], 4.0)

## Standing nudges are kept per NPC, so a co-teacher (a step with its own
## "npc") earns their own.
func _add_delta(amount: float) -> void:
	var d: Dictionary = _ctx["deltas"]
	d[_npc()] = float(d.get(_npc(), 0.0)) + amount

func _finish_lesson(id: String, lesson: Dictionary) -> void:
	completed[id] = true
	completed_day[id] = _today()
	var rel = get_node_or_null("/root/BrewerRelations")
	var deltas: Dictionary = _ctx.get("deltas", {})
	var lead: String = String(lesson["npc"])
	if not deltas.has(lead):
		deltas[lead] = 0.0
	for who in lesson.get("co_teachers", []):
		if not deltas.has(who):
			deltas[who] = 0.0
	# "guests": co-teachers who tag along without it counting as meeting them
	# (user 12-21: Wren comes with Brad; her real first meeting is at her own
	# brewery) — their standing still moves.
	var guests: Array = lesson.get("guests", [])
	if rel:
		for who in deltas.keys():
			var meets: bool = (who == lead and lesson.get("first_meeting", false)) or \
				(who != lead and not guests.has(who) and not rel.has_met(String(who)))
			if meets and rel.has_method("apply_first_meeting"):
				rel.apply_first_meeting(String(who), float(deltas[who]), false)
			elif rel.has_method("adjust_standing"):
				rel.adjust_standing(String(who), float(deltas[who]))
	var node = _ctx.get("node", null)
	if node and is_instance_valid(node) and "_talking" in node:
		node._talking = false
	_running = ""
	_ctx = {}
	lesson_finished.emit(id)

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm and tm.has_method("total_day_count") else 0

## Tonight's air outside (°F), the same way the coolship reckons it.
func _outside_night_f(day: int) -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	var air: float = float(wm.air_temp_on_day(day)) if wm and wm.has_method("air_temp_on_day") else 50.0
	return air - 15.0

## Texts arrive on their day, as a bark + an optional background task.
func _deliver_due_texts() -> void:
	if is_running() or PortraitDialogue.is_open() or scheduled.is_empty():
		return
	var today: int = _today()
	for item in scheduled.duplicate():
		if int(item.get("due_day", 0)) > today:
			continue
		scheduled.erase(item)
		var npc: String = String(item.get("npc", ""))
		var lines: Array = item.get("lines", [])
		bark(npc, "📱 " + "  ".join(PackedStringArray(lines)), 7.0)
		for f in item.get("flags", []):
			flags[String(f)] = true
		var nb = get_node_or_null("/root/BrewersNotebook")
		if nb:
			for k in item.get("notebook", []):
				nb.unlock_entry(String(k))
		if item.has("task"):
			var task: Dictionary = item["task"]
			var tid: int = _next_task_id
			_next_task_id += 1
			var cases: Dictionary = item.get("cases", {})
			var grader: String = String(item.get("grader", ""))
			_tasks[tid] = {"event": String(task.get("event", "")), "poll": String(task.get("poll", "")),
				"hints": task.get("hints", {}), "npc": npc,
				"count": int(task.get("count", 1)), "hits": [],
				"objective": String(task.get("objective", "")), "base": _counter(String(task.get("poll", ""))),
				"on_done": _on_text_task_done.bind(npc, grader, cases)}
			_set_tracker(npc, String(task.get("objective", "")))
		break   # one text at a time

func _on_text_task_done(data: Dictionary, npc: String, grader: String, cases: Dictionary) -> void:
	_set_tracker("", "")
	var reply = cases.get(_grade(grader, data), cases.get("default", []))
	var reply_arr: Array = reply if reply is Array else [reply]
	if not reply_arr.is_empty():
		bark(npc, "📱 " + "  ".join(PackedStringArray(reply_arr)), 6.0)


# ═════════════════════════════════════════════════════════════════════════════
# HUD: objective tracker + bark line
# ═════════════════════════════════════════════════════════════════════════════

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 101
	add_child(_hud)

	_tracker = PanelContainer.new()
	_tracker.name = "BrewTutorialBox"
	_tracker.anchor_left = 0.0
	_tracker.anchor_top = 0.0
	_tracker.anchor_right = 0.0
	_tracker.anchor_bottom = 0.0
	_tracker.mouse_filter = Control.MOUSE_FILTER_STOP
	_tracker.visible = false
	_tracker.gui_input.connect(_on_tracker_gui_input)
	_hud.add_child(_tracker)
	_tracker_lbl = RichTextLabel.new()
	_tracker_lbl.bbcode_enabled = true
	_tracker_lbl.fit_content = true
	_tracker_lbl.custom_minimum_size = Vector2(300, 0)
	_tracker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tracker.add_child(_tracker_lbl)
	_place_tracker_default()

	_bark = PanelContainer.new()
	_bark.anchor_left = 0.5
	_bark.anchor_right = 0.5
	_bark.offset_left = -330
	_bark.offset_right = 330
	_bark.offset_top = 12
	_bark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bark.visible = false
	_hud.add_child(_bark)
	_bark_lbl = RichTextLabel.new()
	_bark_lbl.bbcode_enabled = true
	_bark_lbl.fit_content = true
	_bark_lbl.custom_minimum_size = Vector2(640, 0)
	_bark_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bark.add_child(_bark_lbl)

func _set_tracker(npc: String, objective: String) -> void:
	if objective == "":
		_tracker.visible = false
		return
	_tracker_lbl.text = "[color=#e8c46a]%s[/color]\n%s\n[color=#9a9588]Drag to move[/color]" % [npc if npc != "" else "Task", objective]
	_tracker.visible = true
	_clamp_tracker()
	_nudge_tracker_off_computer()

## A short non-blocking line on screen (works over minigames and menus).
func bark(npc: String, text: String, seconds: float = 4.0) -> void:
	_bark_lbl.text = ("[color=#e8c46a]%s:[/color] %s" % [npc, text]) if npc != "" else text
	_bark.visible = true
	_bark_left = seconds


# ═════════════════════════════════════════════════════════════════════════════
# Save / load (registered in SaveSystem as "lessons")
# ═════════════════════════════════════════════════════════════════════════════

func get_save_data() -> Dictionary:
	var sched: Array = []
	for s in scheduled:
		sched.append(s)
	return {"completed": completed, "completed_day": completed_day, "flags": flags,
		"traits": traits, "scheduled": sched}

func load_save_data(data: Dictionary) -> void:
	completed = data.get("completed", {})
	completed_day = data.get("completed_day", {})
	flags = data.get("flags", {})
	traits = data.get("traits", {})
	scheduled = data.get("scheduled", [])

## Day of the playthrough: 1 on a new game's first day (the calendar itself
## starts mid-year, so total_day_count() is not this).
func game_day() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 1
	var start: int = (int(tm.start_year) - 1) * tm.TOTAL_DAYS_YEAR \
		+ (int(tm.start_month) - 1) * tm.DAYS_PER_MONTH + int(tm.start_day)
	return _today() - start + 1
