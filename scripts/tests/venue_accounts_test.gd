# venue_accounts_test.gd — headless self-test for VenueAccounts (self-distribution):
# roster, pitching, case trial → tap line, strikes, stockouts, the chain grocery,
# real-stock deliveries, save/load and the Accounts tab.
# Run: godot --headless --path <project> --script scripts/tests/venue_accounts_test.gd
extends SceneTree

var _fails := 0
var _host: Node

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

## Stand-ins for the brewery's real case pallets and full kegs.
const FAKE_PALLET := """extends Node
var cargo_qty: int = 0
func unload_cargo(n: int) -> int:
	var r: int = mini(n, cargo_qty)
	cargo_qty -= r
	return r
"""
const FAKE_KEG := """extends Node
var state: int = 2
var is_on_tap: bool = false
var is_being_carried: bool = false
var batch_data: Dictionary = {}
var quality_score: float = 0.0
var keg_size: int = 1
func empty_keg() -> void:
	state = 0
	batch_data = {}
"""

const FAKE_DISTRICT := """extends Node3D
func poi_curb(name: String, out_m: float = 6.0) -> Vector3:
	return Vector3(10, 0, 20) if name == "The Tap List" else Vector3.INF
"""
const FAKE_CAMPUS := """extends Node
var _van = null
var mill = null
var main_st = null
"""
const FAKE_VAN := """extends Node3D
var velocity: Vector3 = Vector3.ZERO
"""

## Put the calendar on a weekday (0 = Monday) at an hour, for the delivery cadence.
func _set_dow(dow: int, hour: int) -> void:
	var tm = root.get_node("TimeManager")
	tm.year = 1
	tm.month = 1
	tm.day = dow + 1
	tm.hour = hour
	tm.minute_of_day = hour * 60.0
	tm._day_timer = (hour / 24.0) * tm.REAL_SECONDS_PER_DAY

func _pallet_cases() -> int:
	var n := 0
	for p in _host.get_children():
		if p.has_meta("packaged_beer_data"):
			n += int(p.cargo_qty)
	return n

## Wednesday night → Thursday's run → Friday → Sunday judgement.
func _finish_week(va, dr) -> Dictionary:
	_set_dow(2, 20)
	dr.process_day()
	_set_dow(3, 10)
	dr.run_route_without_driving()
	_set_dow(4, 20)
	dr.process_day()
	var r: Dictionary = va.resolve_week()
	va.weeks_closed += 1
	return r

## One full delivery week: Monday posts Tuesday, run it, Wednesday posts Thursday, run it, Sunday.
func _run_week(va, dr, deliver_tue: bool, deliver_thu: bool) -> Dictionary:
	_set_dow(0, 20)
	dr.process_day()
	_set_dow(1, 10)
	if deliver_tue:
		dr.run_route_without_driving()
	_set_dow(2, 20)
	dr.process_day()
	_set_dow(3, 10)
	if deliver_thu:
		dr.run_route_without_driving()
	_set_dow(4, 20)
	dr.process_day()
	var r: Dictionary = va.resolve_week()
	va.weeks_closed += 1
	return r

func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s

func _stock(brand: String, style: String, q: float, cases: int, half_kegs: int) -> void:
	var ps := _script(FAKE_PALLET)
	var p: Node = ps.new()
	p.cargo_qty = cases
	p.set_meta("packaged_beer_data", { "recipe_name": brand, "target_style": style, "total_score": q })
	p.add_to_group("pallets")
	_host.add_child(p)
	var ks := _script(FAKE_KEG)
	for i in half_kegs:
		var k: Node = ks.new()
		k.batch_data = { "recipe_name": brand, "target_style": style }
		k.quality_score = q
		k.add_to_group("beer_kegs")
		_host.add_child(k)

func _clear_stock() -> void:
	for n in _host.get_children():
		n.free()

func _run() -> void:
	_host = Node.new()
	root.add_child(_host)
	var va = root.get_node("VenueAccounts")
	var brep = root.get_node("BreweryReputation")
	var gm = root.get_node("GameManager")
	gm.starting_borough = 1   # The Heights
	va._generate_roster()
	va.weeks_closed = 0
	brep.overall = 40.0
	# packaged lineup (SkuLineup): the beers these tests send in cases are SKUs, and 4 of them so the
	# chain grocery (wants 4+) will meet. sku_lineup_test.gd covers the lineup rules themselves.
	var sku = root.get_node("SkuLineup")
	sku.slot_count = 4
	sku.slots = ["Haze Craze", "Plain Lager", "Test Saison", "Test Stout"]
	sku.last_swap_day = [-999, -999, -999, -999]

	print("— roster —")
	_check(va.venues.size() == 32 * 3 + 33 + 9, "138 venues (3 busy boroughs × 32, The Heights 33 incl. the campus farmers' market, Maple Meadows 9): %d" % va.venues.size())
	var by_name := {}
	for id in va.venues:
		by_name[va.venues[id]["name"]] = va.venues[id]
	_check(by_name.has("The Tap List") and by_name["The Tap List"]["type"] == "craft_bar", "The Tap List is a craft bar in The Heights")
	_check(by_name.has("The Bierhaus") and by_name["The Bierhaus"]["style_slot"] == "crisp", "The Bierhaus is lager-only")
	_check(by_name.has("The Roadhouse"), "The Roadhouse is in Maple Meadows")
	var groc := 0
	var maple_groc := 0
	for id in va.venues:
		if va.venues[id]["type"] == "chain_grocery":
			groc += 1
			if va.venues[id]["borough"] == "maple_meadows":
				maple_groc += 1
	_check(groc == 4 and maple_groc == 0, "one chain grocery per busy borough, none in Maple Meadows")
	_check(va.venues_in("the_heights").size() == 33, "The Heights lists its 33 venues")

	print("— pitching —")
	var heights: Array = va.venues_in("the_heights")
	var grocery: Dictionary = heights[0]
	_check(grocery["type"] == "chain_grocery", "grocery listed first")
	_check(va.pitch_block_reason(grocery).find("reputation 55") >= 0, "grocery won't meet below rep 55")
	var friendly: Array = heights.filter(func(v): return va.is_friendly(v))
	_check(friendly.size() == 2, "2 friendly pubs in the starting borough")
	_check(va.pitch(friendly[0]["id"], "Haze Craze") == "" and friendly[0]["status"] == "on_tap",
		"a friendly pub puts you straight on draft")
	var craft: Dictionary = by_name["The Tap List"]
	_check(va.pitch(craft["id"], "Haze Craze") == "" and craft["status"] == "trial", "The Tap List starts with a case trial")
	var resto: Dictionary = heights.filter(func(v): return v["type"] == "restaurant")[0]
	_check(va.pitch(resto["id"], "Haze Craze") == "", "a restaurant takes a case trial")
	var market: Dictionary = heights.filter(func(v): return v["type"] == "market")[0]
	_check(va.pitch(market["id"], "Haze Craze") == "", "a market takes a case trial")
	_check(va.pitch(craft["id"], "Haze Craze") != "", "can't pitch a venue that's already an account")

	print("— the delivery manifest (Monday posts Tuesday's run) —")
	var dr = root.get_node("DeliveryRoutes")
	dr.stops = []
	dr.nh_enabled = false        # this test checks the account runs on their own (not the Heights 2.0 daily route)
	dr.truck = {}
	_stock("Haze Craze", "New England IPA", 85.0, 400, 30)
	_set_dow(0, 20)
	dr.process_day()
	var tue: Array = dr.stops.filter(func(s): return int(s["day"]) == 1)
	_check(tue.size() == 4, "Tuesday's manifest has a stop for each of the 4 accounts (%d)" % tue.size())
	var mstop: Array = tue.filter(func(s): return s["name"] == market["name"])
	var mneed: Dictionary = market.get("week_need", {})
	_check(not mstop.is_empty() and int(mstop[0]["cases"]) == int(ceil(float(mneed.get("cases", 0)) * 0.4)),
		"Tuesday is ~40%% of the market's week (%s of %s cases)" % [str(mstop[0]["cases"]) if not mstop.is_empty() else "?", str(mneed.get("cases", "?"))])
	_set_dow(1, 10)
	var pallet_cases0 := _pallet_cases()
	var lt: String = dr.load_truck()
	_check(lt.begins_with("Loaded") and _pallet_cases() < pallet_cases0, "loading the truck takes cases off the pallet (%d → %d)" % [pallet_cases0, _pallet_cases()])
	_check(dr.truck.has("Haze Craze") and int(dr.truck["Haze Craze"]["cases"]) > 0, "…and they ride in the truck")
	_check(dr.drivable_stops("the_heights").filter(func(s): return s["name"] == "The Tap List").size() == 1,
		"The Tap List is a drivable stop (it's on the Mill District map)")
	var paid0: float = float(dr.week_paid)
	var rr: Dictionary = dr.run_route_without_driving()
	_check(int(rr["stops"]) == 4 and float(dr.week_paid) > paid0, "the quick route delivered 4 stops and got paid ($%.0f)" % float(rr["money"]))
	_check(int(market.get("on_hand_cases", 0)) > 0, "the market has your cases on hand")

	_set_dow(1, 11)
	var es: Dictionary = { "day": 1, "name": "Empty Test", "venue_id": market["id"], "type": "market", "borough": "the_heights",
		"beer": "Nobody Brewed This", "cases": 3, "bbl": 0.0, "status": "loaded" }
	dr.stops.append(es)
	var er: Dictionary = dr.deliver_stop(dr.stops.size() - 1)
	_check(not bool(er["ok"]) and es["status"] == "loaded", "a stop with nothing on the truck isn't 'delivered' for $0 — it stays open")
	dr.stops.erase(es)

	print("— a good beer climbs the ladder over real delivery weeks (q85 hazy) —")
	_finish_week(va, dr)   # Wednesday → Thursday run → Friday → Sunday
	var money0 := 0.0
	for wk in 4:
		var r: Dictionary = _run_week(va, dr, true, true)
		money0 += float(r["revenue"])
	_check(craft["status"] == "on_tap" and int(craft["lines"]) == 1, "case trial passed — The Tap List put you on draft")
	_check(resto["status"] == "on_tap", "the restaurant put you on draft too")
	_check(market["status"] == "listed", "the market keeps you on the shelf")
	_check(money0 > 1000.0, "4 delivery weeks paid $%.0f" % money0)
	_check(int(friendly[0]["strikes"]) == 0, "no strikes for a good beer, delivered on time")
	var sd = root.get_node("SalesDemand")
	_check(sd.lifetime_bbl("New England IPA") > 1.0, "deliveries count as bbl poured (%.2f bbl)" % sd.lifetime_bbl("New England IPA"))

	print("— late drop-off + a missed Thursday —")
	_set_dow(0, 20)
	dr.process_day()
	_set_dow(1, 20)                        # 8 PM — outside every venue's window
	dr.load_truck()
	var rel0: float = float(friendly[0]["relationship"])
	var fi: int = -1
	for i in dr.stops.size():
		if dr.stops[i]["name"] == friendly[0]["name"] and dr.stops[i]["status"] == "loaded":
			fi = i
	var dlv: Dictionary = dr.deliver_stop(fi)
	_check(bool(dr.stops[fi]["late"]) and float(friendly[0]["relationship"]) < rel0, "an 8 PM drop-off is late — small relationship hit")
	_set_dow(2, 20)
	dr.process_day()                       # Thursday's manifest (Tuesday's other stops never went out)
	_check(dr.stops.filter(func(s): return int(s["day"]) == 1 and s["status"] == "loaded").is_empty(),
		"Thursday's manifest folds in Tuesday's undelivered stops")
	_set_dow(3, 20)
	dr.process_day()                       # Thursday night: not delivered → rolls to Friday
	_check(dr.stops.filter(func(s): return int(s["day"]) == 4 and s["status"] != "delivered").size() > 0, "undelivered Thursday stops roll to Friday")
	var names_fri: Array = dr.stops.filter(func(s): return int(s["day"]) == 4).map(func(s): return s["name"])
	var dup := false
	for n in names_fri:
		if names_fri.count(n) > 1:
			dup = true
	_check(not dup, "one Friday stop per venue (no Tuesday duplicates)")
	var rel1: float = float(friendly[0]["relationship"])
	_set_dow(4, 20)
	var fr: Dictionary = dr.process_day()  # Friday night: missed
	_check(fr["notes"].size() > 0 and float(friendly[0]["relationship"]) < rel1, "Friday night: missed deliveries hurt the relationship")
	var r3: Dictionary = va.resolve_week()
	va.weeks_closed += 1
	_check(r3["warnings"].size() + r3["losses"].size() >= 1, "Sunday: venues that didn't get Thursday's beer ran short")

	print("— stockout at an impatient bar —")
	_clear_stock()
	if craft["status"] != "on_tap":
		craft["status"] = "on_tap"
		craft["lines"] = 1
		craft["strikes"] = 0
	var r2: Dictionary = _run_week(va, dr, true, true)
	_check(craft["status"] == "cooldown", "The Tap List (impatient) dropped you when nothing came")
	_check(market["status"] in ["trial", "listed"], "the patient market is still an account")
	_check(r2["losses"].size() >= 1, "the loss shows in the weekly report")

	print("— the chain grocery —")
	brep.overall = 60.0
	_clear_stock()
	_stock("Plain Lager", "American Lager", 70.0, 400, 0)
	va.venues[grocery["id"]]["status"] = "prospect"
	var em = root.get_node("EconomyManager")
	em.money = 10000.0
	_check(va.pitch_block_reason(grocery) == "", "at rep 60 the grocery will meet")
	_check(va.pitch(grocery["id"], "Plain Lager") == "" and is_equal_approx(em.money, 9500.0), "pitching pays the $500 slotting fee")
	_run_week(va, dr, true, true)
	_check(grocery["status"] == "cooldown", "a q70 lager the college crowd shrugs at isn't selling at full pace — delisted")
	_check(va.pitch_block_reason(grocery).find("won't meet") >= 0, "and they won't meet again for a while")

	print("— drive mode: pull up to a marker and stop —")
	_clear_stock()
	_stock("Haze Craze", "New England IPA", 85.0, 400, 30)
	craft["status"] = "trial"
	craft["strikes"] = 0
	craft["beer"] = "Haze Craze"
	_set_dow(0, 20)
	dr.process_day()
	_set_dow(1, 10)
	dr.load_truck()
	var fake_district = _script(FAKE_DISTRICT).new()
	var fake_campus = _script(FAKE_CAMPUS).new()
	fake_campus.mill = fake_district
	var van := Node3D.new()
	van.set_script(_script(FAKE_VAN))
	fake_campus._van = van
	_host.add_child(fake_district)
	_host.add_child(van)
	_host.add_child(fake_campus)
	var rd = load("res://scripts/logistics/delivery_route_driver.gd").new()
	rd.campus = fake_campus
	_host.add_child(rd)
	await process_frame
	_check(rd._markers.has("The Tap List"), "a marker stands at The Tap List's curb")
	var inv_page: Dictionary = rd._book.current()
	_check(rd._book.pages.size() >= 1 and inv_page.get("name", "") == "The Tap List", "the invoice book opens on The Tap List's page")
	_check(int(inv_page.get("no", 0)) >= 1 and not (inv_page.get("lines", []) as Array).is_empty(),
		"the page has a red number (%d) and handwritten lines (%s)" % [int(inv_page.get("no", 0)), str(inv_page.get("lines", []))])
	_check(str(inv_page.get("area", "")).begins_with("The Heights"), "To: says where it is (%s)" % inv_page.get("area", ""))
	_check(str(rd._arrow.get_meta("target", "")) == "The Tap List", "the arrow points at the page's store")
	var inv_total: float = dr.invoice_total(dr.stops[dr.loaded_stop_index_for("The Tap List")])
	van.position = Vector3(500, 0, 500)
	await process_frame
	_check(dr.loaded_stop_index_for("The Tap List") >= 0, "driving past far away delivers nothing")
	van.position = Vector3(10, 0, 20)      # the fake curb point
	van.velocity = Vector3(8, 0, 0)        # still rolling
	await process_frame
	_check(dr.loaded_stop_index_for("The Tap List") >= 0, "rolling through at speed doesn't drop off")
	van.velocity = Vector3.ZERO
	await process_frame
	_check(dr.loaded_stop_index_for("The Tap List") < 0 and not rd._markers.has("The Tap List"),
		"stopped at the marker → delivered, marker gone")
	_check(int(craft.get("on_hand_cases", 0)) > 0, "The Tap List has the cases")
	_check(bool(rd._book.current().get("delivered", false)), "its invoice page is stamped DELIVERED")
	var paid: float = 0.0
	for s in dr.todays_stops():
		if s["name"] == "The Tap List":
			paid = float(s.get("paid", 0.0))
	_check(absf(paid - inv_total) < 0.01, "paid the invoice total ($%.2f vs $%.2f)" % [paid, inv_total])
	rd.queue_free()

	print("— ask: best seller —")
	var dive: Dictionary = heights.filter(func(v): return v["type"] == "dive_bar" and v["ask"] == "best_seller")[0]
	var sdn = root.get_node("SalesDemand")
	var top: String = va._top_seller()
	var p_top: float = va._pace(dive, "X", 75.0, "American Lager", "X", sdn)
	var p_other: float = va._pace(dive, "Y", 75.0, "American Lager", "X", sdn)
	_check(p_other < p_top, "sending something other than your best seller sells slower (%.2f vs %.2f)" % [p_other, p_top])
	var bh: Dictionary = by_name["The Bierhaus"]
	_check(va._pace(bh, "Y", 75.0, "New England IPA", "", sdn) < va._pace(bh, "Y", 75.0, "American Lager", "", sdn),
		"an IPA on the Bierhaus's lager-only handle sells slower")

	print("— save / load —")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(va.get_save_data()))
	var tap_status: String = craft["status"]
	va._generate_roster()
	va.load_save_data(saved)
	_check(va.venues[craft["id"]]["status"] == tap_status, "account states survive save (%s)" % tap_status)
	_check(int(va.weeks_closed) == int(saved["weeks_closed"]), "week counter survives save")

	print("— Accounts tab builds —")
	_clear_stock()
	var cs := Node.new()
	root.add_child(cs)
	current_scene = cs
	var menu = load("res://scenes/computer_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var page = menu.tabs.get_node_or_null("Accounts")
	var pitches := 0
	if page:
		for b in page.find_children("*", "Button", true, false):
			if str(b.text).begins_with("Pitch"):
				pitches += 1
	_check(page != null and pitches > 0, "Accounts tab lists venues with Pitch buttons (%d)" % pitches)
	menu._refresh_accounts_tab()
	await process_frame
	_check(menu.tabs.get_node_or_null("Accounts") != null, "refresh rebuilds the tab in place")
	menu.queue_free()

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
