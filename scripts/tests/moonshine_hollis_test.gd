# moonshine_hollis_test.gd — what Hollis does once he trusts you: special requests and the drop-off
# stump (MoonshineState). Checks: nothing before he trusts you; what he asks for; filling one, a better
# star will do, saying no, running out; the stump's room, price, suspicion (once a trip, less at night)
# and money in the morning; both menus; the stump stands clear in the forest; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/moonshine_hollis_test.gd
extends SceneTree

var fail := 0
var ms
var em
var tm
var lr

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[HOLLIS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _night() -> void:
	tm.spend_minutes(1440.0)
	ms._on_day_changed()

func _to_buyer_day() -> void:
	while not ms.buyer_here():
		tm.spend_minutes(1440.0)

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
	lr.set_process(false)                 # so the texts stay put
	lr.scheduled = []
	lr.completed["theo_still_howto"] = true
	lr.completed["theo_mythical_still"] = true
	for s in ms.REQUEST_STRETCH:
		_check(Moonshine.STYLES.has(s), "%s is a real liquor" % s)

	# before he trusts you
	ms.reset()
	ms.still_found = true
	ms.still_fixed = true
	ms.sold_total = 59
	ms.add_jars("moonshine", 3, 20)
	_night()
	_check(ms.request.is_empty() and ms.leave_jars("moonshine", 3, 1) != "" and ms.jar_count() == 20, "nothing special until he trusts you")

	# a request turns up, and it's a fair one
	ms.sold_total = 60
	_night()
	_check(not ms.request.is_empty() and lr.scheduled.size() == 1 and lr.scheduled[0].npc == "Hollis", "then he texts: %s" % ms.request_text())
	var fair := true
	for i in 200:
		ms.recipe_notes = {"a": {"style": "gin", "star": 5}, "b": {"style": "vodka", "star": 1}} if i % 2 else {}
		ms._new_request()
		var r: Dictionary = ms.request
		var left: int = ms.request_days_left()
		var dow: int = (int(tm.day_of_week()) + left) % 7
		fair = fair and dow == 5 and left >= 7 and left <= 20 and int(r.star) in [3, 4] and int(r.n) <= 12 \
				and (str(r.style) in ms.REQUEST_STRETCH or i % 2 == 1) \
				and float(r.pay) > Moonshine.price_for(r.star, r.style) * float(r.n) * 1.4
	_check(fair, "always due on a Saturday a week or more off, 3 or 4 stars, something you can make, paid well")
	ms.recipe_notes = {}

	# filling it
	ms.request = {"style": "bourbon", "star": 3, "n": 6, "pay": 300.0, "due": ms.today() + 13}
	ms.add_jars("bourbon", 2, 9)
	ms.add_jars("bourbon", 3, 4)
	_to_buyer_day()
	_check(ms.request_have() == 4 and ms.fill_request().contains("4 of the 6"), "too few that are good enough")
	ms.add_jars("bourbon", 5, 4)
	var cash: float = em.money
	var sold: int = ms.sold_total
	var today_left: int = ms.buyer_jars_left_today()
	_check(ms.fill_request() == "" and is_equal_approx(em.money, cash + 300.0) and ms.sold_total == sold + 6, "filled and paid")
	_check(ms.jars_of("bourbon", 2) == 9 and ms.jars_of("bourbon", 3) == 0 and ms.jars_of("bourbon", 5) == 2, "the plainest that'll do go first")
	_check(ms.buyer_jars_left_today() == today_left, "and he'll still take his usual")
	_night()
	_check(ms.request.is_empty(), "a few days' rest")
	for i in ms.REQUEST_GAP_DAYS:
		_night()
	_check(not ms.request.is_empty(), "then another")
	cash = em.money
	for i in 21:
		if ms.request.is_empty():
			break
		_night()
	_check(ms.request.is_empty() and is_equal_approx(em.money, cash), "missing one costs nothing")

	# the stump
	ms.request = {}
	ms.next_request_day = ms.today() + 99
	ms.suspicion = 0.0
	ms.jars = {}
	ms.add_jars("moonshine", 3, 20)
	tm.hour = 12
	_check(ms.leave_jars("moonshine", 3, 5) == "" and is_equal_approx(ms.suspicion, ms.SUS_DROP_DAY), "a daytime trip gets noticed")
	_check(ms.leave_jars("moonshine", 3, 20) == "" and is_equal_approx(ms.suspicion, ms.SUS_DROP_DAY), "once a trip, not once a jar")
	_check(ms.jars_of("moonshine", 3) == 8 and ms.drop_room() == 0 and ms.leave_jars("moonshine", 3, 1).contains("full"), "12 at a time")
	var pay: float = ms.drop_price(3, "moonshine") * 12.0
	_check(pay > Moonshine.price_for(3) * 12.0, "it pays better than he does in person")
	cash = em.money
	sold = ms.sold_total
	_night()
	_check(ms.drop.is_empty() and is_equal_approx(ms.drop_cash, pay) and ms.sold_total == sold + 12 and is_equal_approx(em.money, cash), "in the morning the money's in the stump")
	_check(is_equal_approx(ms.take_drop_cash(), pay) and is_equal_approx(em.money, cash + pay) and ms.take_drop_cash() == 0.0, "picked up once")
	ms.suspicion = 0.0
	tm.hour = 22
	ms.leave_jars("moonshine", 3, 1)
	_check(is_equal_approx(ms.suspicion, ms.SUS_DROP_NIGHT), "half the notice after dark")

	# save / load
	ms.request = {"style": "gin", "star": 4, "n": 8, "pay": 320.0, "due": ms.today() + 9}
	ms.drop_cash = 50.0
	var data: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.reset()
	_check(ms.request.is_empty() and ms.drop.is_empty() and ms.drop_cash == 0.0, "a new game starts clean")
	ms.load_save_data(data)
	_check(ms.request_text() == "8 jars of gin, 4★ or better" and ms.request_days_left() == 9 and ms.drop_room() == 11 and ms.drop_cash == 50.0, "saved")

	# in the forest
	change_scene_to_file("res://scenes/forest.tscn")
	for i in 30:
		await process_frame
	var world: Node = current_scene.get_node("World")
	var stump = world.get_node("MoonshineDrop")
	var near: Array = []
	for n in world.get_children():
		if n != stump and n is Area2D and n.position.distance_to(stump.position) < 90.0:
			near.append(n.name)
	_check(near.is_empty(), "the stump stands clear %s" % [near])
	_check(stump.monitoring and stump.position.distance_to(world.get_node("Player").position) > 60.0, "and he's told you about it")
	ms.add_jars("rye_whiskey", 4, 3)
	stump.interact_from_manager()
	await process_frame
	_check(stump._msg.text.contains("$50") and ms.drop_cash == 0.0, "opening it finds the money")
	_button(stump._body, "Leave all").pressed.emit()
	await process_frame
	_check(int(ms.drop.n) == 4 and ms.jars_of("rye_whiskey", 4) == 0, "jars left from the menu")
	stump._close()
	_to_buyer_day()
	ms.request["due"] = ms.today() + 1
	ms.add_jars("gin", 4, 8)
	var hollis = world.get_node("MoonshineBuyer")
	hollis.interact_from_manager()
	await process_frame
	_button(hollis._body, "Hand them over").pressed.emit()
	await process_frame
	_check(ms.request.is_empty() and ms.jars_of("gin", 4) == 0 and hollis._msg.text.contains("$320"), "request filled from his menu")
	ms.request = {"style": "gin", "star": 4, "n": 8, "pay": 320.0, "due": ms.today()}
	hollis._refresh()
	await process_frame
	_button(hollis._body, "Not this one").pressed.emit()
	_check(ms.request.is_empty(), "or turned down")
	hollis._close()

	print("[HOLLIS] %s" % ("ALL PASS" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
