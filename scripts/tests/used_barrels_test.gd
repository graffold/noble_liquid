# used_barrels_test.gd — barrels that remember what they held (BarrelWood), shared by the spirits
# (CaveAging) and the stouts (BeerBarrels). Checks: an emptied barrel waits with its history; a refill
# needs no char, oaks slower, loses less at first and tastes of the last one; bourbon needs a new one;
# spirit → stout → spirit; which barrels a stout takes; the stout's lift never passes 5 points; the
# picker in the cellar menu; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/used_barrels_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[USED] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _button(under: Node, text: String) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if b.text.contains(text) and not b.is_queued_for_deletion():
			return b
	return null

func _run() -> void:
	await process_frame
	var cc = root.get_node("CaveCellarState")
	var cs = root.get_node("CaveState")
	var ms = root.get_node("MoonshineState")
	var ci = root.get_node("CraftingInventory")
	var tm = root.get_node("TimeManager")
	cc.reset()
	ms.reset()
	tm.spend_minutes(1440.0 * 200.0)      # so a barrel can have been racked long ago
	var at: Vector3i = cs.cellar_room_center()
	var rye := {"style": "rye_whiskey", "star": 3, "jars": 20, "size_gal": 5, "start_day": tm.total_day_count() - 90, "proof": 120.0,
			"last_wiped": tm.total_day_count(), "samples": 0}

	# new → used
	ci.add("cask_5", 1)
	ci.add("charred_wood", 1)
	ms.add_jars("rye_whiskey", 3, 20)
	_check(cc.fill_barrel(at, "rye_whiskey") == "" and ci.get_count("charred_wood") == 0, "a new cask is charred")
	cc.racks[CaveAging.key(at)][0]["start_day"] -= 90
	var fresh: Dictionary = cc.barrel_state(at, 0)
	cc.empty_barrel(at, 0)
	_check(cc.used_barrels.size() == 1 and BarrelWood.text(cc.used_barrels[0]) == "held rye whiskey" and cc.barrels_on_hand(5) == 1 and cc.new_barrels(5) == 0, "emptied, it remembers the rye")

	# the refill
	ms.add_jars("corn_whiskey", 3, 20)
	_check(cc.fill_barrel(at, "corn_whiskey").contains("small cask"), "no new one left")
	_check(cc.fill_barrel(at, "corn_whiskey", -1, -1, 53, 0) != "", "the size has to match")
	_check(cc.fill_barrel(at, "corn_whiskey", -1, -1, 5, 0) == "" and cc.used_barrels.is_empty(), "the used one needs no char")
	var b: Dictionary = cc.racks[CaveAging.key(at)][0]
	_check(float(cc.barrel_state(at, 0).flavor.get("spicy", 0.0)) < 0.01, "it takes a while to taste of the last one")
	b["start_day"] -= 90
	var again: Dictionary = cc.barrel_state(at, 0)
	_check(again.extraction > fresh.extraction * 0.55 and again.extraction < fresh.extraction * 0.7, "oak %d%% where a new one gave %d%%" % [roundi(again.extraction * 100.0), roundi(fresh.extraction * 100.0)])
	_check(again.angels < fresh.angels, "it's soaked up its share already")
	_check(float(again.flavor.get("spicy", 0.0)) > 0.1 and not SpiritFlavor.of("corn_whiskey", 3).has("spicy"), "some of the rye's spice comes through")
	var out: Dictionary = cc.empty_barrel(at, 0)
	_check(str(out.style) == "aged_corn_whiskey" and BarrelWood.text(cc.used_barrels[0]) == "held corn whiskey last, 2 fills", "two fills now")
	var speeds: Array = range(6).map(func(n): return BarrelWood.oak_speed({"fills": n}))
	_check(speeds[0] == 1.0 and speeds[1] > speeds[2] and speeds[2] > speeds[3] and speeds[5] == speeds[3], "slower every time, then it stays")

	# bourbon
	ms.add_jars("bourbon", 4, 20)
	cc.fill_barrel(at, "bourbon", -1, -1, 5, 0)
	_check(str(cc.barrel_state(at, 0).style) == "corn_whiskey" and str(cc.empty_barrel(at, 0).style) == "aged_corn_whiskey", "bourbon in a used barrel is corn whiskey")

	# what a stout takes
	cc.reset()
	var spirit := BarrelWood.after({}, "bourbon", "spirit", SpiritFlavor.of("bourbon", 4))
	var beer := BarrelWood.after({}, "stout", "beer", {"chocolate": 0.6, "wood": 0.4})
	_check(not beer.notes.has("wood"), "the wood isn't what it held")
	cc._keep_used(53, beer.duplicate(true))
	cc._keep_used(53, spirit.duplicate(true))
	cc._keep_used(5, spirit.duplicate(true))
	ci.add("wooden_barrel", 1)
	_check(BeerBarrels.next_barrels(cc, 9) == [1, -1, 0], "a stout takes the spirit barrel, then a new one, then the beer barrel")
	_check(BeerBarrels.next_text(cc, 2) == "1 that held bourbon, 1 new", "and says so")
	_check(cc.barrel_choices().size() == 4 and cc.barrels_on_hand(53) == 3, "all to choose from")

	# spirit → stout
	var stout := {"recipe_name": "Old Bear", "brew_id": 1, "target_style": "Barrel-Aged Stout", "actual_abv": 12.5, "flavor_profile": {"chocolate": 0.6}}
	var aging := func(wood: Dictionary) -> Dictionary:
		return {"batch": stout.duplicate(true), "gal": 53.0, "days": 60, "felt": 60.0, "damp": 0.0, "dry": 0.0, "musty": false, "wood": wood}
	var plain := BeerBarrels.batch_of([aging.call({})])
	var lifted := BeerBarrels.batch_of([aging.call(spirit)])
	var pts0: float = SourFinish.check(plain).pts
	var pts1: float = SourFinish.check(lifted).pts
	_check(pts0 < 4.0 and is_equal_approx(pts1, pts0 + 1.0), "a spirit barrel wins back a point (%.1f, %.1f)" % [pts0, pts1])
	_check(is_equal_approx(SourFinish.check(BeerBarrels.batch_of([aging.call({}), aging.call(spirit)])).pts, snappedf(pts0 + 0.5, 0.1)), "half of it, half a point")
	_check(float(lifted.flavor_profile.get("corn", 0.0)) > 0.0 and not plain.flavor_profile.has("corn"), "and tastes of the bourbon")
	var perfect := plain.merged({"oak_days": 180.0, "oak": SourFinish.perfect_oak(12.5), "oak_air": 0.0, "oak_spirit": 1.0}, true)
	_check(is_equal_approx(SourFinish.check(perfect).pts, SourFinish.BONUS), "but never past the five")
	_check(SourFinish.lines(SourFinish.check(lifted)).any(func(l): return l.begins_with("What the barrel held")), "the bright tank shows it")
	_check(is_equal_approx(SourFinish.check(BeerBarrels.batch_of([aging.call(beer)])).pts, pts0), "a beer barrel wins nothing back")
	_check(BeerBarrels.line(aging.call(spirit)).contains("(held bourbon)"), BeerBarrels.line(aging.call(spirit)))
	# the same spot, slower
	var rack: Array = [aging.call({}), aging.call(spirit)]
	var felts: Array = rack.map(func(r):
		r["start_day"] = tm.total_day_count() - 60
		r["last_wiped"] = tm.total_day_count()
		return float(BeerBarrels.now(cc, r, at).felt) - 60.0)
	_check(is_equal_approx(felts[1], felts[0] * 0.6), "and takes wood more slowly")

	# stout → spirit
	cc._keep_used(5, BarrelWood.after(spirit, "stout", "beer", {"chocolate": 0.6, "roasted": 0.5}))
	cc.racks[CaveAging.key(at)] = [rye.merged({"wood": cc.used_barrels[-1]})]
	_check(float(cc.barrel_state(at, 0).flavor.get("chocolate", 0.0)) > 0.1, "whiskey out of a stout barrel has some chocolate")
	cc.racks.clear()

	# the menu
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	ms.jars = {}
	ms.add_jars("bourbon", 4, 30)
	ci.add("cask_5", 1)
	ci.add("charred_wood", 5)
	var m = load("res://scripts/cave/cellar_menu.gd").new()
	m.cell = at
	scene.add_child(m)
	await process_frame
	_check(_button(m, "5-gal small cask, new").text.begins_with("✓") and not _button(m, "Fill it with Bourbon").text.contains("comes out"), "a new cask to start with")
	_button(m, "5-gal small cask, held bourbon").pressed.emit()
	await process_frame
	_check(_button(m, "Fill it with Bourbon").text.contains("comes out as barrel-aged corn whiskey") or _button(m, "Fill it with Bourbon").text.contains("comes out as corn whiskey"), "a used one warns about bourbon")
	var n: int = cc.used_barrels.size()
	_button(m, "Fill it with Bourbon").pressed.emit()
	await process_frame
	_check(cc.used_barrels.size() == n - 1 and cc.rack(at).size() == 1 and BarrelWood.fills(cc.rack(at)[0].wood) == 1, "filled the one that was picked")
	m._close()

	# save / load, and barrels racked before any of this
	var data: Dictionary = JSON.parse_string(JSON.stringify(cc.get_save_data()))
	cc.reset()
	_check(cc.used_barrels.is_empty(), "a new game has none")
	cc.load_save_data(data)
	_check(cc.used_barrels.size() == n - 1 and cc.barrel_choices().any(func(o): return BarrelWood.text(o.wood) == "held stout last, 2 fills") and BarrelWood.is_spirit(cc.rack(at)[0].wood), "saved")
	cc.racks = {CaveAging.key(at): [rye]}
	_check(str(cc.barrel_state(at, 0).style) == "rye_whiskey" and str(cc.empty_barrel(at, 0).style) == "aged_rye_whiskey", "an old save's barrels still work")

	print("[USED] %s" % ("ALL PASS" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
