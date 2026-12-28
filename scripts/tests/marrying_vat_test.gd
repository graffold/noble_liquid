# marrying_vat_test.gd — blending spirits in the cellar's Marrying Vat (CaveCellarState + SpiritBlend).
# Checks: building it; the blend math (average, bonuses, naming, the youngest part counts); pouring
# part of a barrel and all of one; resting; bottling early is rough; save/load; the menu, pad focus.
# Run:  Godot --headless --path . -s res://scripts/tests/marrying_vat_test.gd
extends SceneTree

var fail := 0
var B

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[VAT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _part(style: String, star: int, quarts: int, days: int = 100, size: int = 5, oak: float = 0.5) -> Dictionary:
	return {"style": style, "star": star, "quarts": quarts, "proof": 120.0, "oak": oak, "aged": style.begins_with("aged_"), "days": days, "size_gal": size}

func _barrel(style: String, star: int, jars: int, size: int, start: int) -> Dictionary:
	return {"style": style, "star": star, "jars": jars, "size_gal": size, "start_day": start, "proof": 120.0, "last_wiped": start, "samples": 0}

func _run() -> void:
	await process_frame
	B = load("res://scripts/cave/spirit_blend.gd")
	var cc = root.get_node("CaveCellarState")
	var ms = root.get_node("MoonshineState")
	var ci = root.get_node("CraftingInventory")
	var cs = root.get_node("CaveState")
	var today: int = root.get_node("TimeManager").total_day_count()
	cc.reset()
	ms.reset()

	# the math
	var one: Dictionary = B.taste([_part("aged_bourbon", 4, 20)])
	_check(one.star == 4 and one.style == "aged_bourbon", "one barrel on its own stays what it was")
	var best: Dictionary = B.taste([_part("aged_bourbon", 4, 20, 60, 5), _part("aged_bourbon", 4, 20, 120, 15)])
	_check(best.star == 5, "two 4★ barrels, young + old, small + big, balanced oak: 5★")
	_check(B.taste([_part("aged_bourbon", 4, 20, 100), _part("aged_bourbon", 4, 20, 110, 15)]).star == 4, "too close in age: still 4★")
	_check(B.taste([_part("aged_bourbon", 4, 95, 60, 5), _part("aged_bourbon", 4, 5, 120, 15)]).star == 4, "a splash earns nothing")
	_check(B.taste([_part("aged_bourbon", 5, 20, 100), _part("aged_bourbon", 1, 20, 100)]).star == 3, "a bad barrel drags it down")
	_check(B.taste([_part("aged_bourbon", 5, 20), _part("aged_rye_whiskey", 5, 20)]).style == "aged_blended_whiskey", "two whiskeys: blended whiskey")
	_check(B.taste([_part("aged_kirsch", 3, 20), _part("aged_applejack", 3, 20)]).style == "aged_blended_fruit", "two fruit spirits: blended fruit spirit")
	_check(B.taste([_part("aged_bourbon", 3, 20), _part("aged_kirsch", 3, 20), _part("aged_rye_whiskey", 3, 20)]).style == "aged_house_blend", "whiskey and kirsch: house blend, in any order")
	_check(B.taste([_part("aged_bourbon", 4, 20), _part("bourbon", 4, 1, -1, 0, 0.0)]).style == "bourbon", "one unaged jar and it isn't barrel-aged")
	_check(B.taste([]).is_empty() and not B.allowed("vodka") and not B.allowed("gin") and B.allowed("aged_rum"), "nothing in it: no taste; vodka and gin stay out")

	# building it
	_check(cc.build_vat() != "" and not cc.has_vat(), "no wood, no vat")
	for item in cc.VAT_COST:
		ci.add(item, cc.VAT_COST[item])
	var beams: int = ci.get_count("beam")
	_check(cc.build_vat() == "" and cc.has_vat() and ci.get_count("beam") == beams - cc.VAT_COST.beam, "built from beams, planks and hoops")
	_check(cc.build_vat() != "", "only one")

	# pouring
	var cell: Vector3i = cs.cellar_room_center()
	var k: String = cc.key(cell)
	cc.racks[k] = [_barrel("bourbon", 4, 20, 5, today - 10), _barrel("bourbon", 4, 20, 5, today - 10), _barrel("rye_whiskey", 3, 60, 15, today - 60)]
	ms.add_jars("bourbon", 5, 8)
	ms.add_jars("vodka", 5, 8)
	var src: Array = cc.vat_sources()
	_check(src.size() == 4, "3 barrels and the bourbon jars can go in, the vodka can't")
	var all_a: int = src[0].quarts
	var rye: int = src[2].quarts
	var picks := {k + ":0": 999, k + ":1": 999, k + ":2": 10}
	var pre: Dictionary = cc.vat_preview(picks)
	_check(cc.vat_quarts() == 0 and cc.rack(cell).size() == 3, "a preview pours nothing")
	_check(cc.pour_in_vat(picks) == "" and cc.vat_quarts() == all_a * 2 + 10, "poured in: two whole casks and 10 quarts of the rye")
	_check(cc.rack(cell).size() == 1 and cc.barrel_state(cell, 0).style == "rye_whiskey" and int(cc.barrel_state(cell, 0).jars_left) == rye - 10, "the empty casks come off the rack, the rye keeps the rest")
	_check(cc.vat_preview() == pre, "it tastes like the preview said")
	_check(cc.pour_in_vat({}) != "", "nothing picked, nothing poured")
	_check(cc.pour_in_vat({"bourbon|5": 8}) == "" and ms.jars_of("bourbon", 5) == 0, "jars go in too")
	ms.add_jars("rum", 3, 200)
	_check(cc.pour_in_vat({"rum|3": 200}).contains("room") and ms.jars_of("rum", 3) == 200, "more than fits: refused, and the jars are still there")
	ms.jars.erase("rum|3")

	# save, rest, bottle
	var saved: Dictionary = JSON.parse_string(JSON.stringify(cc.get_save_data()))
	var want: Dictionary = cc.vat_preview()
	cc.load_save_data(saved)
	_check(cc.vat_preview().star == want.star and cc.vat_quarts() == want.quarts and cc.vat_days_left() == B.MARRY_DAYS, "the vat survives a save")
	var early: Dictionary = cc.bottle_vat()
	_check(early.rough and early.star == maxi(want.star - 1, 1) and early.jars == want.quarts and ms.jars_of(early.style, early.star) == want.quarts, "bottled right away: rough, a star less")
	_check(cc.vat_quarts() == 0 and cc.bottle_vat().is_empty(), "the vat's empty again")
	cc.load_save_data(saved)
	cc.vat["start_day"] = today - B.MARRY_DAYS
	var good: Dictionary = cc.bottle_vat()
	_check(not good.rough and good.star == want.star, "rested a week: the full %d★" % want.star)
	saved.erase("vat")
	cc.load_save_data(saved)
	_check(not cc.has_vat(), "a save from before the vat loads fine")

	# the menu
	cc.vat = {"parts": [], "start_day": today}
	cc.racks = {k: [_barrel("bourbon", 4, 20, 5, today - 30)]}
	var scene := Node.new()
	root.add_child(scene)
	current_scene = scene
	var cellar = load("res://scripts/cave/cellar_menu.gd").new()
	cellar.cell = cell
	scene.add_child(cellar)
	cellar._open_vat()
	await process_frame
	var m = scene.get_child(1)
	var plus = m.find_children("*", "Button", true, false).filter(func(b): return b.text == "+")[0]
	plus.grab_focus()
	plus.pressed.emit()
	await process_frame
	var fo = root.gui_get_focus_owner()
	_check(fo != null and fo.text == "+" and m._picks.values() == [5], "+ adds 5 quarts and keeps the pad's highlight")
	m._picks = {k + ":0": 999}
	m._pour()
	_check(cc.vat_quarts() > 0 and cc.racks.is_empty() and m._picks.is_empty(), "poured from the menu")
	m._bottle()
	_check(cc.vat_quarts() == 0, "bottled from the menu")
	m._close()
	await process_frame
	await process_frame
	_check(is_instance_valid(cellar) and cellar.is_inside_tree(), "closing it goes back to the cellar menu")
	cellar._close()

	cc.reset()
	ms.reset()
	print("[VAT] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
