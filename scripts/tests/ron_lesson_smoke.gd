# Headless smoke test: Ron's Day 1 lesson data, gating, the recipe grader,
# the part-1 starter-keg restyle, and the new notebook entries.
# Run: Godot --headless -s res://scripts/tests/ron_lesson_smoke.gd
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var fail := 0

	# 1) lesson loads, every step has a known type, every ask/quiz has replies
	var lesson: Dictionary = LessonDatabase.get_lesson("ron_brewing_tutorial")
	if lesson.is_empty(): push_error("ron lesson missing"); quit(1); return
	var known := ["say", "ask", "quiz", "questions", "task", "graded", "reward", "schedule", "action"]
	for step in lesson.get("steps", []):
		var t := String(step.get("type", ""))
		if not known.has(t):
			push_error("unknown step type %s" % t); fail += 1
		if t == "ask" or t == "quiz":
			for c in step.get("choices", []):
				if c.get("reply", []).is_empty():
					push_error("choice without reply: %s" % c.get("text")); fail += 1
	print("ron lesson: %d steps" % lesson.get("steps", []).size())

	# 2) gating: Ron waits for his lesson, and he's the Day 1 visitor
	var lr = root.get_node_or_null("/root/LessonRunner")
	if lr == null:
		push_error("LessonRunner autoload missing"); quit(1); return
	if not lr.gated_visitors().has("Taproom Ron"):
		push_error("Ron should be gated until his lesson"); fail += 1
	if lr.visitor_due() != "Taproom Ron":
		push_error("Ron should be due on a new game, got '%s'" % lr.visitor_due()); fail += 1
	if LessonDatabase.ids()[0] != "ron_brewing_tutorial":
		push_error("Ron's lesson must come first"); fail += 1

	# 3) recipe grader
	var cases := {
		"good": {"style": "American Pale Ale", "dry_hops": [{"hop": "Cascade", "lbs": 2.0}]},
		"no_dry_hop": {"style": "American IPA", "dry_hops": []},
		"not_hoppy": {"style": "Porter", "dry_hops": [{"hop": "Cascade", "lbs": 2.0}]},
	}
	for want in cases:
		var got: String = lr._grade("recipe", {"recipe": cases[want]})
		if got != want: push_error("recipe grader: want %s got %s" % [want, got]); fail += 1
	if lr._grade("recipe", {}) != "default": push_error("empty recipe should grade default"); fail += 1

	# 4) recipe_saved / brew_knocked_out events reach an open task
	var tid: int = lr._open_task({"event": "recipe_saved"})
	root.get_node("/root/RecipeLibrary").add_recipe(cases["good"].duplicate())
	if lr._tasks.has(tid): push_error("recipe_saved did not complete the task"); fail += 1
	var bid: int = lr._open_task({"event": "brew_knocked_out"})
	root.get_node("/root/BrewLog").register_brew({"name": "Test Pale", "style": "American Pale Ale"})
	if lr._tasks.has(bid): push_error("brew_knocked_out did not complete the task"); fail += 1

	# 5) starter-keg restyle: only untouched starter kegs change
	var BK = load("res://scripts/brewing/beer_keg.gd")
	var ksm = load("res://scripts/brewing/keg_storage_manager.gd").new()
	var kegs: Array = []
	for i in 3:
		var k = BK.new()
		k.keg_size = BK.KegSize.HALF_BBL
		k.fill_with_beer({"recipe_name": "Pale Ale", "target_style": "pale_ale", "starter": true},
			999.0, "", 82.0, 85.0, true)
		kegs.append(k)
	kegs[1].pints_in_keg -= 10.0                 # already poured from
	kegs[2].batch_data.erase("starter")           # the player's own beer
	ksm._half_bbl_kegs = kegs
	var n: int = ksm.restyle_starter_kegs("porter")
	if n != 1 or String(kegs[0].batch_data.get("target_style")) != "porter":
		push_error("restyle should change exactly the untouched starter keg (changed %d)" % n); fail += 1
	if String(kegs[1].batch_data.get("target_style")) != "pale_ale" \
			or String(kegs[2].batch_data.get("target_style")) != "pale_ale":
		push_error("restyle touched a poured or non-starter keg"); fail += 1
	if ksm.restyle_starter_kegs("nonsense") != 0: push_error("unknown style must do nothing"); fail += 1
	for k in kegs: k.free()
	ksm.free()

	# 6) notebook entries the reward unlocks exist
	var nb = root.get_node_or_null("/root/BrewersNotebook")
	for key in ["recipe_basics", "learning_paths"]:
		if nb == null or not nb.entries.has(key):
			push_error("notebook entry missing: %s" % key); fail += 1

	if fail == 0:
		print("RON LESSON SMOKE: PASS")
	else:
		print("RON LESSON SMOKE: FAIL (%d)" % fail)
	quit(fail)
