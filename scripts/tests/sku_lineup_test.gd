# sku_lineup_test.gd — headless self-test for SkuLineup (the packaged-beer lineup).
# Claiming slots by packaging, the main beer / flagship slot, swaps + cooldown, retiring
# (taproom vs dump), shops switching to the replacement, store minimums + facings,
# kegs never limited, seasons, the weekly score earning / losing slots, save / load.
# Run: godot --headless --path <project> --script scripts/tests/sku_lineup_test.gd
extends SceneTree

var _fails := 0
var _host: Node

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

const FAKE_PALLET := """extends Node
var cargo_qty: int = 0
func unload_cargo(n: int) -> int:
	var r: int = mini(n, cargo_qty)
	cargo_qty -= r
	return r
"""

func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s

func _pallet(beer: String, cases: int, age_days: int) -> Node:
	var p: Node = _script(FAKE_PALLET).new()
	p.cargo_qty = cases
	p.set_meta("packaged_beer_data", { "recipe_name": beer, "target_style": "American Pale Ale", "total_score": 80.0,
		"days_since_packaged": age_days })
	p.add_to_group("pallets")
	_host.add_child(p)
	return p

func _set_day(month: int, day: int) -> void:
	var tm = root.get_node("TimeManager")
	tm.year = 1
	tm.month = month
	tm.day = day

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	_host = Node.new()
	root.add_child(_host)
	var sku = root.get_node("SkuLineup")
	var va = root.get_node("VenueAccounts")
	var brep = root.get_node("BreweryReputation")
	var ft = root.get_node("FlagshipTracker")
	ft.flagships = []
	va._generate_roster()
	brep.overall = 30.0
	_set_day(1, 1)

	print("— a new brewery: %d empty slots (user 12-17: start with 6) —" % sku.START_SLOTS)
	_check(sku.slot_count == 6 and sku.count() == 0, "starts with 6 slots, all empty")
	sku.house_beers.clear()
	var c1: Dictionary = sku.claim_for_packaging("Pale One")
	_check(c1["ok"] and sku.slots[0] == "Pale One", "the first beer you package becomes your main beer (slot 1): %s" % c1["note"])
	_check(sku.tag(0) == "Main beer", "slot 1 is tagged Main beer until a flagship is earned")
	var c2: Dictionary = sku.claim_for_packaging("Hazy Two")
	_check(c2["ok"] and sku.slots[1] == "Hazy Two", "the next beer takes the free slot")
	_check(sku.tag(1) == "New", "a beer new to the lineup is tagged New")
	for fb in ["Filler 3", "Filler 4", "Filler 5", "Filler 6"]:
		sku.claim_for_packaging(fb)
	var c3: Dictionary = sku.claim_for_packaging("Stout Three")
	_check(not c3["ok"] and str(c3["note"]).find("full") >= 0, "a 7th beer can't be canned — lineup full")
	_check(sku.claim_for_packaging("Hazy Two")["ok"], "re-packaging a lineup beer is fine")

	print("— stores —")
	var heights: Array = va.venues_in("the_heights")
	var market: Dictionary = heights.filter(func(v): return v["type"] == "market")[0]
	var bshop: Dictionary = heights.filter(func(v): return v["type"] == "bottle_shop")[0]
	var pub: Dictionary = heights.filter(func(v): return v["type"] == "pub" and not va.is_friendly(v))[0]
	_check(va.pitch(market["id"], "Stout Three").find("Beer Line Up") >= 0, "a market won't take a beer that isn't in the lineup")
	_check(va.pitch(market["id"], "Hazy Two") == "", "…but takes a lineup beer")
	_check(va.pitch_block_reason(bshop).find("at least 3") < 0, "6 SKUs clear a bottle shop's 3+ minimum (%s)" % va.pitch_block_reason(bshop))
	_check(va.pitch(pub["id"], "Stout Three") == "", "a draft venue takes ANY beer (kegs aren't limited)")
	var pub_need: Dictionary = va.weekly_need(pub)
	_check(int(pub_need["cases"]) == 0 and float(pub_need["bbl"]) > 0.0, "the non-SKU beer goes to the pub in kegs only (%s)" % str(pub_need))
	var m_need: Dictionary = va.weekly_need(market)
	_check(int(m_need["cases"]) > 0, "the market orders cases of its SKU beer (%s)" % str(m_need))

	print("— swapping a beer out —")
	_pallet("Hazy Two", 30, 5)
	var err: String = sku.swap(1, "Stout Three", "taproom")
	_check(err == "" and sku.slots[1] == "Stout Three", "swap Hazy Two → Stout Three")
	_check(sku.retired.get("Hazy Two", "") == "taproom", "Hazy Two retired; leftovers taproom & to-go only")
	_check(int(va.stock_by_beer().get("Hazy Two", {}).get("cases", 0)) == 30, "its 30 leftover cases are still there (for the taproom)")
	_check(market["beer"] == "Stout Three", "the market that carried it switched to the replacement")
	_check(sku.swap(1, "Pale Four", "taproom").find("recently") >= 0, "can't swap the same slot again for a week")
	_check(not sku.claim_for_packaging("Hazy Two")["ok"], "the retired beer can't be canned any more (lineup full)")
	_set_day(1, 9)
	_check(sku.swap_wait(1) == 0, "a week later the slot can change again")
	_check(sku.swap(1, "Hazy Two", "dump") == "" and sku.retired.get("Stout Three", "") == "dump", "swap back, dumping Stout Three's leftovers")
	_check(int(sku.dumped_this_week) == 0, "nothing of Stout Three was packaged, so nothing dumped")
	sku.swap_wait(1)
	_set_day(1, 17)
	_check(sku.swap(1, "Stout Three", "dump") == "" and sku.dumped_this_week == 30 and int(va.stock_by_beer().get("Hazy Two", {}).get("cases", 0)) == 0,
		"dumping Hazy Two throws away its 30 cases (and counts against freshness)")

	print("— the flagship slot —")
	_check(sku.set_main_beer("Pale Four") == "" and sku.slots[0] == "Pale Four", "before a flagship is earned you pick the main beer")
	ft.flagships = [{ "brand": "Stout Three", "style": "Dry Irish Stout", "scope": 0, "prestige": 0.0 }]
	var fnotes: Array = sku.sync_flagship()
	_check(sku.slots[0] == "Stout Three" and sku.tag(0) == "Flagship", "an earned flagship takes slot 1 (%s)" % ", ".join(fnotes))
	_check(sku.slots[1] == "Pale Four", "the old main beer moved into the free slot")
	_check(sku.set_main_beer("Pale One").find("flagship") >= 0, "slot 1 is locked once a flagship is earned")
	ft.flagships = []

	print("— seasons —")
	_check(sku.style_season("Oktoberfest / Märzen") == "fall" and sku.style_season("Maibock") == "spring"
		and sku.style_season("Doppelbock") == "winter" and sku.style_season("American IPA") == "", "styles map to seasons (IPA: none)")
	_set_day(10, 1)
	_check(is_equal_approx(sku.season_mult("Märzen"), sku.IN_SEASON_MULT), "Märzen in the fall sells faster (x%.2f)" % sku.season_mult("Märzen"))
	_set_day(13, 1)
	_check(is_equal_approx(sku.season_mult("Märzen"), sku.JUST_ENDED_MULT), "just after its season it sags (x%.2f)" % sku.season_mult("Märzen"))
	_set_day(6, 1)
	_check(is_equal_approx(sku.season_mult("Märzen"), sku.OFF_SEASON_MULT), "way out of season, slower still (x%.2f)" % sku.season_mult("Märzen"))
	_check(is_equal_approx(sku.season_mult("American IPA"), 1.0), "a non-seasonal style doesn't care")

	print("— the weekly score: earning a slot —")
	for n in _host.get_children():
		n.free()
	_pallet("Stout Three", 40, 10)
	sku.dumped_this_week = 0
	for id in va.venues:
		va.venues[id]["status"] = "prospect"
	market["status"] = "listed"
	market["beer"] = "Stout Three"
	market["last"] = { "pace": 1.0, "short": false }
	sku.good_streak = 0
	sku.bad_streak = 0
	var all_notes: Array = []
	brep.overall = 55.0
	for w in 4:
		all_notes.append_array(sku.score_week())
	_check(sku.last_score >= sku.GOOD_SCORE, "stocked shop + fresh stock + rep 55 = a good week (%d)" % int(sku.last_score))
	_check(sku.slot_count == 7, "4 good weeks in a row (rep 55+) earn slot 7 → %d slots" % sku.slot_count)
	for w in 4:
		sku.score_week()
	_check(sku.slot_count == 7, "slot 8 needs reputation 62 — not yet at 55")

	print("— the weekly score: losing a slot —")
	sku.slots[6] = "Seasonal Five"
	market["last"] = { "pace": 0.5, "short": true }
	for n in _host.get_children():
		n.free()
	_pallet("Stout Three", 40, 90)     # all stale
	brep.overall = 5.0
	var lnotes: Array = []
	for w in 4:
		lnotes.append_array(sku.score_week())
	_check(sku.last_score < sku.BAD_SCORE, "stock-outs + stale stock + low rep = a bad week (%d)" % int(sku.last_score))
	_check(lnotes.any(func(n): return str(n).find("⚠") >= 0), "a warning comes first")
	_check(sku.slot_count == 6 and sku.retired.has("Seasonal Five"), "4 bad weeks lose the newest slot; its beer retires (never below 6)")

	print("— facings —")
	sku.slot_count = 6
	sku._fit_slots()
	sku.slots = ["A", "B", "C", "D", "E", ""]
	_check(is_equal_approx(sku.facings_mult("bottle_shop"), 1.0 + sku.FACING_BONUS * 2.0), "5 SKUs = 2 above a bottle shop's 3 → x%.2f cases" % sku.facings_mult("bottle_shop"))
	_check(is_equal_approx(sku.facings_mult("pub"), 1.0), "draft venues don't care about facings")

	print("— beer stats (Beer Line Up page) —")
	var bs = root.get_node("BeerStats")
	bs.beers.clear()
	_set_day(2, 3)
	bs.note_serve("Haze", 90.0, false)
	bs.note_serve("Haze", 70.0, true)
	bs.note_sale("Haze", "Taproom", "maple_meadows", 0.5)
	bs.note_sale("Haze", "The Tap List", "the_heights", 1.0)
	bs.note_sale("Haze", "Campus Pub", "the_heights", 1.5)
	bs.note_award("Haze", "Stars & Steins Cup", 91.0, "Gold")
	var tr: Array = bs.taproom_rating("Haze")
	var onl: Array = bs.online_rating("Haze")
	_check(int(tr[1]) == 2 and is_equal_approx(float(tr[0]), 4.0), "taproom rating = all serves (4.5★ + 3.5★ → %.1f★ from %d)" % [tr[0], tr[1]])
	_check(int(onl[1]) == 1 and is_equal_approx(float(onl[0]), 3.5), "online rating = reviewer serves only (%.1f★)" % onl[0])
	_check(bs.best_place("Haze")[0] == "Campus Pub" and bs.best_borough("Haze")[0] == "the_heights", "best store + best borough")
	_check(is_equal_approx(bs.bbl_per_week("Haze"), 3.0 / bs.SPEED_WEEKS), "selling %.2f bbl/week (3 bbl over %d weeks)" % [bs.bbl_per_week("Haze"), bs.SPEED_WEEKS])
	_check((bs.awards("Haze") as Array).size() == 1 and bs.awards("Haze")[0]["medal"] == "Gold", "awards recorded")
	var bsaved: Dictionary = JSON.parse_string(JSON.stringify(bs.get_save_data()))
	bs.beers.clear()
	bs.load_save_data(bsaved)
	_check(is_equal_approx(bs.bbl_per_week("Haze"), 3.0 / bs.SPEED_WEEKS) and int(bs.taproom_rating("Haze")[1]) == 2, "beer stats survive save/load")

	print("— save / load —")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(sku.get_save_data()))
	sku.slot_count = 2
	sku.slots = ["", ""]
	sku.load_save_data(saved)
	_check(sku.slot_count == 6 and sku.slots[4] == "E" and sku.retired.has("Seasonal Five"), "lineup survives save/load")

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
