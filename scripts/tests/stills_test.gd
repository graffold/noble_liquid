# stills_test.gd — the different stills (StillTypes + MoonshineState + StillShop), and time at the still.
# Checks: buying and swapping; what each kind does to a run (yield, hearts, quality, flavor, fuel, smoke,
# water); the thumper; the notes hold on any still; mashing and running take time and a wash needs the
# night; Hollis buys more the more you've sold him; every picture is there; the menu; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/stills_test.gd
extends SceneTree

var fail := 0
var M
var T
var ms
var ci
var tm

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[STILLS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _button(under: Node, text: String) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if b.text.begins_with(text) and not b.is_queued_for_deletion():
			return b
	return null

## Mash `bill` and run it with a perfect cut on the still in use.
func _batch(bill: Dictionary, mode: String = "natural") -> Dictionary:
	for k in bill:
		if k == "apple":
			ci.add("apples", int(bill[k]))
		else:
			ms.add_off_books(k, bill[k])
	ms.add_off_books("malt", M.malt_needed(bill))
	ci.add("charred_wood", 3)
	ci.add("mason_jar", 80)
	ms.cave_pump_charge = 100.0
	var err: String = ms.start_mash(bill, 0.8)
	if err != "":
		return {"error": err}
	ms.wash["day_started"] = ms.today() - 1
	var hs: float = M.hearts_start_for(bill) + ms.hearts_shift()
	var he: float = hs + M.hearts_width(0.8) + ms.hearts_extra()
	ms.cave_pump_charge = 100.0
	return ms.run_still(hs, he, hs, he, mode)

func _run() -> void:
	await process_frame
	M = load("res://scripts/forest/moonshine_state.gd")
	T = load("res://scripts/forest/still_types.gd")
	ms = root.get_node("MoonshineState")
	ci = root.get_node("CraftingInventory")
	tm = root.get_node("TimeManager")
	var em = root.get_node("EconomyManager")
	root.get_node("LessonRunner").completed["theo_still_howto"] = true
	root.get_node("LessonRunner").completed["theo_mythical_still"] = true
	ms.reset()
	_check(ms.set_still("pot_100") != "", "nothing to swap on a broken still")
	for f in ["still_found", "still_fixed", "cave_water_piped", "cave_pump"]:
		ms.set(f, true)
	ms.cave_pump_charge = 100.0
	var corn := {"corn": 100.0}

	# time
	tm.spend_minutes(1440.0 - tm.minute_of_day + 23.0 * 60.0)        # 11 at night
	ms.add_off_books("corn", 100.0)
	ms.add_off_books("malt", 12.0)
	var before: float = ms.today() * 1440.0 + tm.minute_of_day
	_check(ms.start_mash(corn, 0.8) == "" and is_equal_approx(ms.today() * 1440.0 + tm.minute_of_day - before, 60.0), "mashing takes an hour")
	_check(not ms.wash_ready() and ms.ferment_hours_left(ms.wash) > 5.0, "a wash made at 11 pm isn't ready at midnight")
	tm.spend_minutes(8.0 * 60.0)
	_check(ms.wash_ready(), "it's ready by morning")
	ci.add("charred_wood", 1)
	ci.add("mason_jar", 40)
	before = ms.today() * 1440.0 + tm.minute_of_day
	var out: Dictionary = ms.run_still(0.26, 0.6, 0.26, 0.63)
	_check(not out.has("error") and is_equal_approx(ms.today() * 1440.0 + tm.minute_of_day - before, 120.0), "running it takes two")

	# buying
	em.money = 1000.0
	_check(ms.set_still("pot_200").find("$7500") >= 0 and ms.still_id == T.FIRST, "can't buy what you can't afford")
	em.money = 100000.0
	var base := _batch(corn)
	_check(ms.set_still("pot_100") == "" and is_equal_approx(em.money, 97200.0) and ms.pot_gal() == 100.0, "bought and on the fire")
	ms.set_still(T.FIRST)
	ms.set_still("pot_100")
	_check(is_equal_approx(em.money, 97200.0), "swapping between your own is free")

	# size
	var fuel0: int = ci.get_count("charred_wood")
	ms.suspicion = 0.0
	tm.hour = 12
	var big := _batch({"corn": 200.0})
	_check(int(big.jars) >= int(base.jars) * 2 - 1 and int(big.star) == int(base.star), "twice the pot: %d jars, not %d" % [int(big.jars), int(base.jars)])
	_check(fuel0 + 3 - int(ci.get_count("charred_wood")) == 2, "and it burns 2 charred wood")
	_check(is_equal_approx(ms.smoke(false), 12.0) and is_equal_approx(ms.smoke(true), 5.0), "and smokes more")
	ms.add_off_books("corn", 200.0)
	ms.add_off_books("malt", 24.0)
	ms.start_mash({"corn": 200.0}, 0.8)
	_check(ms.set_still(T.FIRST).find("won't fit") >= 0, "a big wash can't move to a small pot")
	ms.wash = {}
	ms.cave_pump = false
	ms.still_water = 1
	_check(ms.can_mash(corn).find("2 tankfuls") >= 0, "a 100 gallon pot takes 2 tankfuls")
	ms.still_water = 2
	ms.set_still("pot_200")
	_check(ms.can_mash(corn).find("battery pump") >= 0, "200 gallons needs the battery pump")
	ms.cave_pump = true

	# kinds
	ms.set_still("column_50")
	var col := _batch(corn)
	_check(int(col.star) == 4, "a perfect cut of whiskey off a column stops at 4★")
	_check(float(ms.jar_flavor("corn_whiskey", 4).corn) < float(SpiritFlavor.of("corn_whiskey", 4).corn) * 0.6, "and has lost most of its corn")
	_check(int(_batch({"apple": 150.0}).star) == 3, "fruit brandy off it stops at 3★")
	var vod := _batch(corn, "vodka")
	_check(str(vod.style) == "vodka" and int(vod.star) == 5 and int(vod.jars) > int(base.jars), "vodka off it is easy, and there's more of it")
	_check(T.quality_for(ms.still(), "gin") > 0.0, "gin too")
	ms.set_still("alembic_50")
	_check(T.quality_for(ms.still(), "applejack") == 12.0 and T.quality_for(ms.still(), "bourbon") == 0.0, "an alembic lifts fruit and leaves whiskey alone")
	ms.jars = {}
	_check(int(_batch({"apple": 150.0}).star) == 5 and float(ms.jar_flavor("applejack", 5).green_apple) > 0.6, "applejack off it tastes more of apple")

	# the notes work on any still
	ms.set_still("column_50")
	_check(is_equal_approx(float(ms.note_for(corn).hearts_start), 0.26), "the notebook writes a recipe down the same from any still")
	_check(is_equal_approx(ms.noted_hearts(corn), 0.18) and ms.noted_hearts({"rye": 1.0}) < 0.0, "and marks it where this still's hearts start")

	# the thumper
	_check(ms.toggle_thumper() != "" and not ms.thumper_owned, "no thumper on a column")
	ms.set_still(T.FIRST)
	var money0: float = em.money
	_check(ms.toggle_thumper() == "" and ms.has_thumper() and is_equal_approx(money0 - em.money, T.THUMPER_PRICE), "bought a thumper")
	var th := _batch(corn)
	_check(int(th.jars) > int(base.jars) and ms.run_minutes() == 150.0, "it gives %d jars, not %d, and takes longer" % [int(th.jars), int(base.jars)])
	ms.toggle_thumper()
	ms.toggle_thumper()
	_check(ms.has_thumper() and is_equal_approx(money0 - em.money, T.THUMPER_PRICE), "in and out is free")

	# Hollis
	ms.sold_total = 0
	_check(ms.buyer_daily() == 12 and ms.buyer_next_step() == 60, "Hollis starts at 12 a day")
	ms.sold_total = 59
	while not ms.buyer_here():
		tm.spend_minutes(1440.0)
	ms.jars = {"bourbon|4": 30}
	ms.sell("bourbon", 4, 1)
	_check(ms.buyer_daily() == 18 and ms.buyer_jars_left_today() == 17, "60 jars in, he takes 18")
	ms.sold_total = 5000
	_check(ms.buyer_daily() == 36 and ms.buyer_next_step() == 0, "and 36 at most")

	# every still has its pictures and something to say
	for id in T.STILLS:
		var s: Dictionary = T.get_still(id)
		for thump in ([false, true] if s.takes_thumper else [false]):
			for lit in [false, true]:
				var p := "res://assets/forest/stills/%s.png" % T.picture(id, thump, lit)
				_check(ResourceLoader.exists(p), p)
		_check(T.pros(s).size() >= 2 and not T.cons(s).is_empty(), "%s has pros and cons" % id)
		for v in T.spokes(s).values():
			_check(v >= 0.0 and v <= 1.0, "%s fits its chart" % id)

	# the menu
	ms.wash = {}
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var still = load("res://scripts/forest/moonshine_still.gd").new()
	scene.add_child(still)
	still.interact_from_manager()
	await _frames(3)
	_button(still._menu, "Stills").pressed.emit()
	await _frames(3)
	var shop = scene.find_children("*", "CanvasLayer", false, false).filter(func(n): return n.get_script() == load("res://scripts/forest/still_shop.gd"))[0]
	_check(shop.is_ancestor_of(root.gui_get_focus_owner()), "the pad starts on a still")
	_button(shop, "25 gallon alembic").pressed.emit()
	_button(shop, "Buy it").pressed.emit()
	await _frames(2)
	_check(ms.still_id == "alembic_25", "bought from the menu")
	_button(shop, "Take the thumper out").pressed.emit()
	_check(not ms.has_thumper() and shop._msg.text.contains("out"), "thumper out from the menu")
	shop._close()
	await _frames(2)
	_check(still._menu != null, "closing it goes back to the still")
	still._close()

	# save / load
	var data: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.reset()
	_check(ms.still_id == T.FIRST and ms.stills_owned == [T.FIRST] and not ms.thumper_owned, "a new game has the old pot still")
	ms.load_save_data(data)
	_check(ms.still_id == "alembic_25" and "pot_200" in ms.stills_owned and ms.thumper_owned and ms.sold_total == 5000, "saved")
	ms.load_save_data({"still_fixed": true})
	_check(ms.still_id == T.FIRST and ms.pot_gal() == 50.0, "an old save keeps its 50 gallon pot")

	print("[STILLS] %s" % ("ALL PASS" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
