# Headless smoke test: the week-2 lessons — Liz hiring, Ron bright tank +
# kegging, Brad + Theo cave, Misty forest, Warwick release. Checks data shape,
# every "if" condition is one the runner knows, gates (days_after, tank_ready),
# counter polls, pick: conditions, co-teacher standing, and graders.
# Run: Godot --headless -s res://scripts/tests/week2_lessons_smoke.gd
extends SceneTree

const IDS := ["liz_hiring", "ron_bright_tank", "brad_theo_cave", "misty_forest", "warwick_release"]
const KNOWN_CONDS := ["already_harvested", "already_brewed", "counted", "taproom_open",
	"has_growing_hops", "quick_grow_applied", "raining_today", "has_beer_in_tank",
	"tank_ready", "has_staff", "bbt_has_beer", "lines_broken"]

func _init() -> void:
	_run.call_deferred()

func _cond_ok(c: String) -> bool:
	if c == "":
		return true
	if c.begins_with("!"):
		c = c.substr(1)
	return c.begins_with("flag:") or c.begins_with("pick:") or c.begins_with("scene:") or c.begins_with("ms:") or KNOWN_CONDS.has(c)

func _run() -> void:
	var fail := 0
	var lr = root.get_node_or_null("/root/LessonRunner")
	if lr == null:
		push_error("LessonRunner autoload missing"); quit(1); return
	var nb = root.get_node_or_null("/root/BrewersNotebook")

	# 1) shape: known steps, replies, one correct per quiz, real notebook keys, known conds
	var known := ["say", "ask", "quiz", "questions", "task", "graded", "reward", "schedule", "action"]
	for id in LessonDatabase.ids():
		var lesson: Dictionary = LessonDatabase.get_lesson(id)
		for step in lesson.get("steps", []):
			var t := String(step.get("type", ""))
			if not _cond_ok(String(step.get("if", ""))):
				push_error("%s: unknown condition '%s'" % [id, step["if"]]); fail += 1
			if not known.has(t):
				push_error("%s: unknown step type %s" % [id, t]); fail += 1
			if t == "ask" or t == "quiz":
				for c in step.get("choices", []):
					if c.get("reply", []).is_empty():
						push_error("%s: choice without reply: %s" % [id, c.get("text")]); fail += 1
			if t == "quiz":
				var right := 0
				for c in step.get("choices", []):
					if c.get("correct", false): right += 1
				if right != 1: push_error("%s: quiz needs exactly one correct answer" % id); fail += 1
			for k in step.get("notebook", []):
				if nb and not nb.entries.has(k):
					push_error("%s: unknown notebook entry %s" % [id, k]); fail += 1
	for id in IDS:
		print("%s: %d steps" % [id, LessonDatabase.get_lesson(id).get("steps", []).size()])

	# 2) Theo + Misty can be put on screen
	if not NpcAppearances.has("Theo"): push_error("Theo needs an appearance"); fail += 1
	if not NpcAppearances.has("Misty"): push_error("Misty needs an appearance"); fail += 1

	# 3) days_after gates: Liz hiring 4 days after her Friday meeting
	var tm = root.get_node("/root/TimeManager")
	tm.month = tm.start_month; tm.year = tm.start_year   # game day == tm.day
	tm.day = 5; tm.hour = 9
	lr.completed["liz_friday_rush"] = true
	lr.completed_day["liz_friday_rush"] = tm.total_day_count()
	if lr._lesson_ready("liz_hiring"): push_error("Liz hiring too early"); fail += 1
	tm.day = 9
	if not lr._lesson_ready("liz_hiring"): push_error("Liz hiring should be ready 4 days later"); fail += 1
	# Ron's bright tank needs a READY fermentor
	lr.completed["ron_first_taproom_shift"] = true
	tm.day = 10
	if lr._lesson_ready("ron_bright_tank"): push_error("Ron bright tank needs a READY tank"); fail += 1
	var fmt = load("res://scripts/brewing/fermentor_tank.gd").new()
	fmt.add_to_group("fermentor_tanks")
	root.add_child(fmt)
	fmt.state = 5   # FermentorState.READY
	if not lr._lesson_ready("ron_bright_tank"): push_error("Ron bright tank should be ready with a READY tank"); fail += 1
	fmt.queue_free()
	lr.completed.clear(); lr.completed_day.clear()
	tm.day = 1; tm.hour = 0

	# 4) counter polls: a gained:<item> task finishes only when the item goes UP
	var inv = root.get_node("/root/CraftingInventory")
	var tid: int = lr._open_task({"poll": "gained:oak_wood"})
	if lr._poll_task(lr._tasks[tid]): push_error("gained: should not be done at start"); fail += 1
	inv.add("oak_wood", 1)
	if not lr._poll_task(lr._tasks[tid]): push_error("gained: should be done after +1"); fail += 1
	lr._tasks.erase(tid)

	# 5) pick: conditions read an ask's stored choice
	lr.flags["brad_yeast_harvest:hop_camp"] = "early"
	if not lr._cond("pick:brad_yeast_harvest:hop_camp=early"): push_error("pick: should match"); fail += 1
	if lr._cond("pick:brad_yeast_harvest:hop_camp=late"): push_error("pick: should not match"); fail += 1
	lr.flags.clear()

	# 6) carbonation grader
	if lr._grade("carb", {"carb": 2.4, "min": 2.2, "max": 2.5}) != "on_target": push_error("carb on target"); fail += 1
	if lr._grade("carb", {"carb": 1.9, "min": 2.2, "max": 2.5}) != "low": push_error("carb low"); fail += 1
	if lr._grade("carb", {"carb": 2.9, "min": 2.2, "max": 2.5}) != "high": push_error("carb high"); fail += 1

	# 7) hiring / social events reach tasks
	var t2: int = lr._open_task({"event": "job_posted"})
	root.get_node("/root/HiringState").posting_created.emit("p1")
	if lr._tasks.has(t2): push_error("job_posted did not complete"); fail += 1

	# 8) co-teacher standing: Theo's ask counts for Theo, not Brad
	lr._running = "brad_theo_cave"
	lr._ctx = {"npc": "Brad", "lesson_npc": "Brad", "deltas": {}, "node": null}
	lr._ctx["npc"] = "Theo"; lr._add_delta(5.0)
	lr._ctx["npc"] = "Brad"; lr._add_delta(2.0)
	if float(lr._ctx["deltas"].get("Theo", 0.0)) != 5.0 or float(lr._ctx["deltas"].get("Brad", 0.0)) != 2.0:
		push_error("per-NPC deltas wrong: %s" % lr._ctx["deltas"]); fail += 1
	lr._running = ""; lr._ctx = {}

	if fail == 0:
		print("WEEK2 LESSONS SMOKE: PASS")
	else:
		print("WEEK2 LESSONS SMOKE: FAIL (%d)" % fail)
	quit(fail)
