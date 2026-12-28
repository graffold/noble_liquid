# moonshine_test_run_test.gd — test runs at the still + the notebook's recipe notes (MoonshineState).
# Checks: a test uses a tenth, sits beside a full wash, ferments overnight, gives one jar and little
# suspicion; the notes (same recipe at any size, averaged, best star); a recipe's hearts stay put and the
# cuts minigame shows the marks; the still menu and the notebook, pad focus; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/moonshine_test_run_test.gd
extends SceneTree

var fail := 0
var M

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TESTRUN] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _button(under: Node, text: String) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if b.text.begins_with(text) and not b.is_queued_for_deletion():
			return b
	return null

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	await process_frame
	M = load("res://scripts/forest/moonshine_state.gd")
	var ms = root.get_node("MoonshineState")
	var ci = root.get_node("CraftingInventory")
	var tm = root.get_node("TimeManager")
	root.get_node("LessonRunner").completed["theo_still_howto"] = true
	root.get_node("LessonRunner").completed["theo_mythical_still"] = true
	ms.reset()
	var bill := {"corn": 70.0, "rye": 30.0, "apple": 0.0}
	ms.add_off_books("corn", 100.0)
	ms.add_off_books("rye", 50.0)
	ms.add_off_books("malt", 20.0)
	_check(ms.can_test(bill) != "", "no test on a broken still")
	for f in ["still_found", "still_fixed"]:
		ms.set(f, true)
	_check(ms.can_test(bill) != "", "no test without water")
	ms.cave_water_piped = true

	# the test itself (a dry tank is fine: it only takes a bucket)
	_check(ms.can_test({"wheat": 50.0}).find("wheat") >= 0 and ms.can_test({}) != "", "needs the ingredients")
	_check(ms.start_test(bill) == "", "a test goes in")
	_check(is_equal_approx(ms.off_books_lbs("corn"), 93.0) and is_equal_approx(ms.off_books_lbs("rye"), 47.0)
			and is_equal_approx(ms.off_books_lbs("malt"), 20.0 - 1.2), "it takes a tenth of the grain and malt")
	_check(ms.can_test(bill) != "" and not ms.test_ready() and ms.run_test(0.3, 0.6, 0.3, 0.6).has("error"), "one at a time, overnight")
	ms.cave_pump = true
	ms.cave_pump_charge = 100.0
	_check(ms.start_mash({"corn": 50.0}, 0.8) == "" and ms.has_wash(), "the big fermenter works alongside it")
	tm.spend_minutes(1440.0)
	_check(ms.test_ready(), "ready the next day")
	ci.add("mason_jar", 5)
	var jars0: int = ms.empty_jars()
	var out: Dictionary = ms.run_test(0.28, 0.62, 0.27, 0.64)
	_check(int(out.star) == 5 and str(out.style) == "bourbon" and ms.jars_of("bourbon", 5) == 1 and ms.empty_jars() == jars0 - 1, "a clean cut gives one 5★ jar of bourbon")
	_check(is_equal_approx(ms.suspicion, ms.SUS_TEST_RUN) and ms.last_run_day == ms.today(), "+1 suspicion, and not a quiet day")
	_check(ms.test_wash.is_empty() and ms.has_wash() and ms.runs_done == 0, "the jug's empty, the big wash untouched")

	# the notes
	var note: Dictionary = ms.note_for({"corn": 14.0, "rye": 6.0})
	_check(is_equal_approx(float(note.get("hearts_start", 0.0)), 0.27) and int(note.star) == 5 and not note.bill.has("apple"), "noted, and found again at any batch size")
	_check(ms.note_for({"corn": 50.0, "rye": 50.0}).is_empty(), "another recipe has no notes")
	ms._write_note(bill, "mixed", 40.0, 0.29, 3)
	note = ms.note_for(bill)
	_check(is_equal_approx(float(note.hearts_start), 0.28) and int(note.star) == 5 and int(note.runs) == 2, "a second run averages the marks and keeps the best star")
	ci.add("charred_wood", 1)
	ms.run_still(0.3, 0.6, 0.27, 0.6)
	_check(int(ms.note_for({"corn": 50.0}).get("runs", 0)) == 1, "a full run is noted too")

	# where the hearts fall
	_check(M.hearts_start_for({"corn": 100.0}) < M.hearts_start_for({"corn": 50.0, "apple": 50.0}) and M.hearts_start_for({"corn": 50.0, "apple": 50.0}) < M.hearts_start_for({"apple": 9.0}), "fruit throws more heads than corn, a mix is between")
	for g in M.INGREDIENTS:
		var hs: float = M.hearts_start_for({g.key: 10.0})
		_check(hs >= 0.2 and hs + M.hearts_width(1.0) < 0.85, "%s hearts fit in the run" % g.key)
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var Cuts = load("res://scripts/forest/cuts_minigame.gd")
	var near := true
	for i in 20:
		var cg = Cuts.open(4.0, 0.8, Callable(), 1.0, 0, 0.27, 0.27)
		near = near and absf(cg.hearts_start - 0.27) <= M.HEADS_DRIFT + 0.0001
		cg._close_view()
	_check(near, "the same recipe's hearts stay within the drift")
	await _frames(2)

	# the menus
	var still = load("res://scripts/forest/moonshine_still.gd").new()
	scene.add_child(still)
	ms.add_off_books("corn", 100.0)
	still._bill = bill.duplicate()
	still.interact_from_manager()
	await _frames(3)
	var b := _button(still._body, "Test run first")
	_check(b != null and not b.disabled, "the still offers a test run")
	b.pressed.emit()
	await _frames(3)
	_check(not ms.test_wash.is_empty() and _button(still._body, "Test run first") == null, "pressing it fills the jug")
	ms.test_wash["day_started"] = ms.today() - 1
	still._refresh()
	await _frames(3)
	_button(still._body, "Run the test").pressed.emit()
	await _frames(2)
	var game = scene.get_node("CutsMinigame")
	_check(is_equal_approx(game.noted_at, 0.28), "the run shows the notebook's marks")
	while game.pos < game.hearts_start + 0.02:
		game.advance(0.05)
	game.press()
	while game.pos < game.hearts_end - 0.02:
		game.advance(0.05)
	game.press()
	_check(ms.test_wash.is_empty() and int(ms.note_for(bill).runs) == 3, "cutting it finishes the test")
	game._close_view()
	await _frames(2)

	still.interact_from_manager()
	await _frames(2)
	_button(still._menu, "Recipe notes").pressed.emit()
	await _frames(3)
	var nb = scene.find_children("*", "CanvasLayer", false, false).filter(func(n): return n.get_script() == load("res://scripts/forest/still_notebook.gd"))[0]
	_check(root.gui_get_focus_owner() != null and nb.is_ancestor_of(root.gui_get_focus_owner()), "the notebook opens with the pad on a recipe")
	nb._show(ms.note_for(bill))
	_button(nb, "Put this recipe").pressed.emit()
	await _frames(3)
	var got: Dictionary = still._bill
	_check(still._menu != null and is_equal_approx(float(got.corn) / float(got.rye), 7.0 / 3.0), "its recipe goes back in the pot")
	ms.off_books["rye"] = 15.0
	still._use_note(ms.note_for(bill))
	_check(is_equal_approx(float(still._bill.rye), 15.0) and is_equal_approx(float(still._bill.corn), 35.0), "short of rye: a smaller batch, same recipe")
	still._close()

	# save / load
	ms.start_test(bill)
	var data: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.reset()
	_check(ms.recipe_notes.is_empty() and ms.test_wash.is_empty(), "a new game starts with an empty notebook")
	ms.load_save_data(data)
	_check(int(ms.note_for(bill).runs) == 3 and float(ms.test_wash.bill.corn) == 70.0, "the notes and the jug are saved")
	ms.load_save_data({})
	_check(ms.recipe_notes.is_empty(), "an old save loads")

	print("[TESTRUN] %s" % ("ALL PASS" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
