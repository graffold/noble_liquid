# moonshine_agent_test.gd — getting caught at the secret still (MoonshineState, The agent).
# Checks: Theo's warning at 70, once; the agent booked at 100, two days off; what counts as evidence;
# a clean visit costs nothing; caught = a fine (never more than you've got), jars and wash gone, barrels
# and the vat safe; the second time the still's wrecked; hidden jars; strikes fade; menu; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/moonshine_agent_test.gd
extends SceneTree

var fail := 0
var ms
var em
var tm
var lr

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[AGENT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _texts() -> int:
	return lr.scheduled.filter(func(t): return t.get("id", "") == "theo_agent").size()

func _night() -> void:
	tm.spend_minutes(1440.0)
	ms._on_day_changed()

func _fresh() -> void:
	ms.reset()
	lr.scheduled = []
	for f in ["still_found", "still_fixed", "cave_water_piped"]:
		ms.set(f, true)
	em.money = 5000.0

func _button(under: Node, text: String) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if b.text.begins_with(text) and not b.is_queued_for_deletion():
			return b
	return null

func _run() -> void:
	await process_frame
	ms = root.get_node("MoonshineState")
	em = root.get_node("EconomyManager")
	tm = root.get_node("TimeManager")
	lr = root.get_node("LessonRunner")
	var cc = root.get_node("CaveCellarState")
	lr.set_process(false)                 # so the texts stay put to be counted
	lr.completed["theo_still_howto"] = true
	lr.completed["theo_mythical_still"] = true

	# the warning
	_fresh()
	ms.add_suspicion(69.0, "t")
	_check(_texts() == 0, "no word at 69")
	ms.add_suspicion(2.0, "t")
	ms.add_suspicion(-5.0, "t")
	ms.add_suspicion(10.0, "t")
	_check(_texts() == 1 and ms.agent_day < 0, "Theo warns once at 70")
	ms.add_suspicion(-40.0, "t")
	ms.add_suspicion(40.0, "t")
	_check(_texts() == 2, "and again after it's cooled right down")

	# a clean visit
	ms.add_suspicion(100.0, "t")
	_check(ms.agent_day == ms.today() + 2 and _texts() == 3, "at 100 the agent's two days off, and Theo says so")
	_check(ms.evidence().is_empty(), "a cold empty still is no evidence")
	_night()
	_check(ms.agent_day > 0, "not yet")
	_night()
	_check(ms.agent_day < 0 and ms.strikes == 0 and em.money == 5000.0 and is_equal_approx(ms.suspicion, ms.SUS_AFTER_CLEAN), "he finds nothing: no fine, and suspicion drops")

	# caught
	cc.vat = {"parts": [{"style": "bourbon", "star": 4, "quarts": 20, "proof": 120.0, "oak": 0.5, "aged": false, "days": 0, "size_gal": 5, "flavor": {}}]}
	ms.add_jars("bourbon", 4, 9)
	ms.wash = {"day_started": ms.today(), "bill": {"corn": 50.0}}
	ms.last_run_day = ms.today() + 1
	_check(ms.evidence().size() == 3, "jars, a wash and a warm still all count (%s)" % ", ".join(ms.evidence()))
	ms.add_suspicion(100.0, "t")
	_night()
	_night()
	_check(ms.strikes == 1 and is_equal_approx(em.money, 4250.0), "caught: a $750 fine")
	_check(ms.jar_count() == 0 and not ms.has_wash() and ms.still_fixed, "jars and wash gone, the still stands")
	_check(cc.vat_quarts() == 20, "the cave's untouched")
	_check(is_equal_approx(ms.suspicion, ms.SUS_AFTER_CAUGHT) and ms.agent_note.contains("9 jars"), "and it's written up")

	# again, short of money
	em.money = 300.0
	ms.add_jars("rye_whiskey", 3, 4)
	ms.add_suspicion(100.0, "t")
	_night()
	_night()
	_check(ms.strikes == 2 and is_equal_approx(em.money, 0.0), "the fine never takes more than you've got")
	_check(not ms.still_fixed and ms.can_mash({"corn": 1.0}).contains("broken"), "the second time he wrecks the still")
	ms.add_suspicion(100.0, "t")
	_check(ms.agent_day < 0, "nobody comes for a wreck")
	em.money = 5000.0
	_check(ms.fix_still() == "", "and it can be fixed again")

	# hiding
	_fresh()
	ms.add_jars("bourbon", 4, 9)
	_check(ms.hide_jars() != "", "nothing to hide from")
	ms.add_suspicion(100.0, "t")
	_check(ms.hide_jars() == "" and ms.evidence().is_empty(), "jars hidden in the cave are no evidence")
	while not ms.buyer_here():
		tm.spend_minutes(1440.0)
	_check(ms.sell("bourbon", 4, 1).contains("hidden"), "but they can't be sold")
	ms._on_day_changed()
	_check(ms.jar_count() == 9 and not ms.jars_hidden and ms.strikes == 0, "he's been: they're all still there, and back out")

	# strikes fade
	ms.strikes = 1
	ms.last_strike_day = ms.today() - ms.STRIKE_FADE_DAYS
	ms._on_day_changed()
	_check(ms.strikes == 0, "a quiet season and he's forgotten you")

	# the menu
	_fresh()
	ms.add_jars("bourbon", 4, 9)
	ms.wash = {"day_started": ms.today(), "bill": {"corn": 50.0}}
	ms.add_suspicion(100.0, "t")
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var still = load("res://scripts/forest/moonshine_still.gd").new()
	scene.add_child(still)
	still.interact_from_manager()
	for i in 4:
		await process_frame
	_button(still._body, "Hide the jars").pressed.emit()
	await process_frame
	_button(still._body, "Pour out").pressed.emit()
	await process_frame
	_check(ms.evidence().is_empty() and _button(still._body, "Hide the jars") == null, "the menu clears it all up")
	still._close()

	# save / load, and a save already stuck at 100
	var data: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.reset()
	ms.load_save_data(data)
	_check(ms.agent_day > 0 and ms.jars_hidden, "saved")
	ms.load_save_data({"still_fixed": true, "still_found": true, "suspicion": 100.0, "last_run_day": ms.today()})
	_check(ms.agent_day < 0, "an old save loads")
	ms._on_day_changed()
	_check(ms.agent_day == ms.today() + 2, "and gets the same two days' notice")

	print("[AGENT] %s" % ("ALL PASS" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
