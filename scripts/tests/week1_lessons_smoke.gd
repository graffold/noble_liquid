# Headless smoke test: the week-1 lessons after Ron's tutorial — Ron's first
# taproom shift (+ Day 2 / Day 3 texts), Otis's hop yard, Liz's Friday rush.
# Checks data shape, header gates, count tasks, graders and notebook entries.
# Run: Godot --headless -s res://scripts/tests/week1_lessons_smoke.gd
extends SceneTree

const IDS := ["ron_first_taproom_shift", "otis_hop_yard", "liz_friday_rush"]

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var fail := 0
	var lr = root.get_node_or_null("/root/LessonRunner")
	if lr == null:
		push_error("LessonRunner autoload missing"); quit(1); return
	var nb = root.get_node_or_null("/root/BrewersNotebook")

	# 1) every lesson loads, has known steps, replies, and real notebook keys
	var known := ["say", "ask", "quiz", "questions", "task", "graded", "reward", "schedule", "action"]
	for id in IDS:
		var lesson: Dictionary = LessonDatabase.get_lesson(id)
		if lesson.is_empty():
			push_error("%s missing" % id); fail += 1; continue
		for step in lesson.get("steps", []):
			var t := String(step.get("type", ""))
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
		print("%s: %d steps" % [id, lesson.get("steps", []).size()])

	# 2) gates: nothing new is ready on a fresh Day 1
	for id in IDS:
		if lr._lesson_ready(id): push_error("%s should not be ready on Day 1" % id); fail += 1
	if not lr.gated_visitors().has("Farmer Otis"): push_error("Otis should be gated"); fail += 1
	if not lr.gated_visitors().has("Taproom Liz"): push_error("Liz should be gated"); fail += 1

	# Day 2, 5 pm, Ron's tutorial done → Ron's shift is ready
	var tm = root.get_node("/root/TimeManager")
	tm.month = tm.start_month; tm.year = tm.start_year   # game day == tm.day
	lr.completed["ron_brewing_tutorial"] = true
	tm.day = 2; tm.hour = 17
	if not lr._lesson_ready("ron_first_taproom_shift"): push_error("Ron's shift should be ready Day 2 5pm"); fail += 1
	tm.hour = 12
	if lr._lesson_ready("ron_first_taproom_shift"): push_error("Ron's shift not before 5pm"); fail += 1
	if lr._lesson_ready("otis_hop_yard"): push_error("Otis not before Day 3"); fail += 1
	tm.day = 3
	if not lr._lesson_ready("otis_hop_yard"): push_error("Otis should be ready Day 3"); fail += 1
	# Liz: needs the shift done, a Friday, and the taproom open
	lr.completed["ron_first_taproom_shift"] = true
	tm.day = 5
	var friday: bool = tm.is_friday()
	var gm = root.get_node("/root/GameManager")
	gm.current_state = gm.GameState.TAPROOM
	if lr._lesson_ready("liz_friday_rush") != friday:
		push_error("Liz readiness should follow Friday (is_friday=%s)" % friday); fail += 1
	gm.current_state = gm.GameState.PLAYING
	if lr._lesson_ready("liz_friday_rush"): push_error("Liz needs the taproom open"); fail += 1
	lr.completed.clear()
	tm.day = 1; tm.hour = 0

	# 3) count task: finishes on the 3rd customer and grades the average
	var tid: int = lr._open_task({"event": "customer_served", "count": 3})
	var done: Array = []
	lr.task_finished.connect(func(id, d): if id == tid: done.append(d))
	lr.notify("customer_served", {"satisfaction": 90.0})
	lr.notify("customer_served", {"satisfaction": 80.0})
	if not lr._tasks.has(tid): push_error("count task finished too early"); fail += 1
	lr.notify("customer_served", {"satisfaction": 70.0})
	if lr._tasks.has(tid) or done.is_empty(): push_error("count task did not finish on 3"); fail += 1
	elif lr._grade("shift", done[0]) != "great": push_error("shift avg 80 should be great, got %s" % lr._grade("shift", done[0])); fail += 1
	if lr._grade("shift", {"hits": [{"satisfaction": 30.0}]}) != "rough": push_error("shift 30 should be rough"); fail += 1
	if lr._grade("shift", {}) != "default": push_error("empty shift should be default"); fail += 1

	# 4) other graders + events
	if lr._grade("pour", {"pour_tag": "foamy"}) != "foamy": push_error("pour grader"); fail += 1
	if lr._grade("tank_read", {"state": 1}) != "fermenting": push_error("tank_read grader"); fail += 1
	var t2: int = lr._open_task({"event": "tank_read_taken"})
	lr.notify("tank_read_taken", {"state": 1})
	if lr._tasks.has(t2): push_error("tank_read_taken did not complete"); fail += 1
	var t3: int = lr._open_task({"event": "taproom_opened"})
	gm.taproom_mode_changed.emit(true)
	if lr._tasks.has(t3): push_error("taproom_opened did not complete"); fail += 1

	# 5) Ron's tutorial Day 2 text now carries the tank-read task
	var ron: Dictionary = LessonDatabase.get_lesson("ron_brewing_tutorial")
	var has_task := false
	for s in ron["steps"]:
		if String(s.get("id", "")) == "ron_day2_text" and s.has("task"):
			has_task = String(s["task"].get("event", "")) == "tank_read_taken"
	if not has_task: push_error("Ron's Day 2 text should ask for a tank read"); fail += 1

	if fail == 0:
		print("WEEK1 LESSONS SMOKE: PASS")
	else:
		print("WEEK1 LESSONS SMOKE: FAIL (%d)" % fail)
	quit(fail)
