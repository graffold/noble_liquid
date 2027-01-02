# delivery_mail_test.gd — headless: the morning email (deliver, hire a driver, wait until Saturday)
# and the garage (buying cars, old saves).
# Run: godot --headless --path <project> --script scripts/tests/delivery_mail_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

var dr
var tm
var em

## Today's orders are exactly these accounts, and there's beer for them on the truck.
func _orders(names: Array, beer_for := 99) -> void:
	dr.stops = []
	dr.truck = {}
	dr.van_pallets = []
	dr.van_loose = {}
	dr.mail_answered = -999
	dr.nh_last_built = tm.total_day_count()
	for nm in names:
		dr._add_nh_stop(nm, dr._today())
		dr.stops.back()["beer"] = "Haze Craze"
	if beer_for > 0:
		dr.truck["Haze Craze"] = { "cases": beer_for, "can_cases": beer_for, "bottle_cases": beer_for, "bbl": float(beer_for),
			"keg_money_per_bbl": 300.0, "quality": 80.0, "style": "Hazy IPA" }

func _set_dow(dow: int) -> void:
	while int(tm.day_of_week()) != dow:
		tm._advance_day()

func _run() -> void:
	await process_frame
	dr = root.get_node("DeliveryRoutes")
	tm = root.get_node("TimeManager")
	em = root.get_node("EconomyManager")
	tm._running = false
	em.money = 5000.0
	var names: Array = dr.NH_ACCOUNTS.keys().filter(func(n): return dr.map_of(n) == "nh").slice(0, 3)

	print("— how long it takes —")
	_set_dow(1)
	_orders(names)
	var one: Dictionary = dr.estimate(dr.stops.slice(0, 1))
	var all: Dictionary = dr.estimate(dr.stops)
	_check(float(one["game"]) > 15.0 and float(one["game"]) < 240.0, "one stop: %.0f minutes of the day" % one["game"])
	_check(float(all["game"]) > float(one["game"]) and (all["at"] as Array).size() == 3, "three stops take longer: %.0f" % all["game"])
	_check(float(all["real"]) > 0.2 and float(all["real"]) < 15.0, "%.1f minutes of real driving" % all["real"])
	_check(DeliveryRoutes_time(62.0) == "1 h" and DeliveryRoutes_time(95.0) == "1 h 35 min", "times read well")

	print("— the email —")
	var mail = load("res://scripts/ui/delivery_mail.gd").morning(root)
	_check(mail != null and paused, "a morning with orders opens the email")
	mail.close()
	await process_frame
	await process_frame
	_check(not paused and dr.mail_waiting(), "deciding later keeps the question open")
	dr.answer_mail("me")
	_check(load("res://scripts/ui/delivery_mail.gd").morning(root) == null, "answered: it doesn't ask again")

	print("— a hired driver —")
	_orders(names)
	_check(dr.covered(dr.open_stops_today()).size() == 3, "there's beer for all three")
	var fee: float = dr.driver_fee(dr.open_stops_today())
	var cash: float = em.money
	var said: String = dr.hire_driver()
	_check(said != "" and is_equal_approx(em.money, cash - fee), "the driver costs $%.0f: %s" % [fee, said])
	_check(dr.open_stops_today().is_empty() and dr.plan_stops(true).is_empty(), "the orders are theirs now, not yours")
	_check(dr._tick_driver(dr._now_minute()) == 0, "nothing is delivered the moment they leave")
	_check(dr._tick_driver(dr._now_minute() + float(all["at"][0]) + 0.1) == 1, "the first stop gets its beer when the clock gets there")
	dr.load_save_data(dr.get_save_data())
	_check(dr.driver_is_out() and dr.is_processing(), "a save in between keeps the driver on the road")
	var notes: Array = []
	dr._finish_driver_run(notes)
	_check(not dr.driver_is_out() and notes.size() == 1 and dr.stops.all(func(s): return s["status"] == "delivered"), "going to bed: they finish the round")
	_check(em.money > cash - fee, "and the shops paid")
	_orders(names, 0)
	cash = em.money
	said = dr.hire_driver()
	_check(said == "" and is_equal_approx(em.money, cash) and dr.open_stops_today().size() == 3, "no beer: no driver, no charge, and the orders stay yours (%s, $%.0f, %d)" % [said, em.money - cash, dr.open_stops_today().size()])

	print("— waiting —")
	_set_dow(3)
	_orders(names)
	var rel: float = dr._nh_account(names[0])["relationship"]
	var cases: Array = dr.stops.map(func(s): return [int(s["cases"]), float(s["bbl"])])
	dr.wait_with_orders()
	dr.process_day()
	tm._advance_day()
	var mine: Array = dr.stops.filter(func(s): return s.get("waited", false))
	_check(mine.size() == 3 and mine.all(func(s): return int(s["day"]) == 4), "overnight they move on to Friday")
	_check(is_equal_approx(dr._nh_account(names[0])["relationship"], rel), "and nobody is cross")
	_check(dr.mail_waiting(), "Friday's email asks about them again")
	var per_name := {}
	for s in dr.open_stops_today():
		per_name[s["name"]] = int(per_name.get(s["name"], 0)) + 1
	_check(per_name.values().all(func(n): return n == 1), "one drop per shop, even if it ordered again")
	dr._add_to_stop(mine[0], dr.NH_ACCOUNTS[mine[0]["name"]])
	_check(int(mine[0]["cases"]) > cases[0][0] or float(mine[0]["bbl"]) > cases[0][1], "a second order makes it one bigger drop")
	dr.process_day()
	tm._advance_day()
	_check(dr._today() == 5 and not dr.can_wait(), "Saturday: no more waiting")
	dr.process_day()
	_check(float(dr._nh_account(names[0])["relationship"]) < rel, "not delivered by Saturday night: a missed delivery")

	print("— the garage —")
	dr.load_save_data({ "van_vehicle": 2, "car_paint": { "Co-op": { "body": "ff0000" } } })
	_check(dr.owned_cars == ["Velvet Bubble", "Sky-Wagon", "Co-op"], "an old save keeps the cars it used: %s" % [dr.owned_cars])
	dr.load_save_data({})
	_check(dr.owned_cars == ["Velvet Bubble"], "a new game starts with one car")
	em.money = 10000.0
	var g = load("res://scripts/ui/car_select_screen.gd").new()
	root.add_child(g)
	g.open_garage()
	_check(g._shown.size() == 13 and not g._paint_btn.disabled, "the garage shows every car")
	g._show_car(1)
	_check(g._paint_btn.disabled and g._upgrades_btn.disabled, "no painting a car that isn't yours")
	g._big_button()
	_check(dr.owns_car("Gale Force-AWD") and is_equal_approx(em.money, 500.0) and not g._paint_btn.disabled, "bought it")
	g._bought_at = -1000
	g._big_button()
	_check(dr.van_vehicle == 1, "and it's the delivery car now")
	g._show_car(12)
	_check(g._take.disabled and not dr.buy_car("Vector Aero"), "too dear: no sale")
	g._cancel()
	await process_frame
	var pick = load("res://scripts/ui/car_select_screen.gd").new()
	root.add_child(pick)
	pick.open(1)
	_check(pick._shown == [0, 1], "before a delivery you only see your own cars")
	pick._step(1)
	_check(pick.index == 0, "and flipping wraps around them")
	pick._cancel()
	_check(dr.owned_index(5, 1) == 1 and dr.owned_index(0, 1) == 0, "the number keys only swap to cars you own")
	dr.load_save_data(dr.get_save_data())
	_check(dr.owned_cars.size() == 2, "the save keeps them")

	print("DELIVERY MAIL TEST: %s" % ("ALL PASSED" if _fails == 0 else "%d FAILED" % _fails))
	quit(0 if _fails == 0 else 1)

func DeliveryRoutes_time(m: float) -> String:
	return dr.time_text(m)
