# blending_vat_test.gd — blending spirits in the cellar's Blending Vat (CaveCellarState + SpiritBlend).
# Checks: building it; the blend math (average, bonuses, naming, the youngest part counts); flavors
# (every spirit has some, they mix by share, the barrel changes them, jars keep them); percentages; pouring
# part of a barrel and all of one; bottling with no wait; save/load; the menu, pad focus.
# Run:  Godot --headless --path . -s res://scripts/tests/blending_vat_test.gd
extends SceneTree

var fail := 0
var B
var F

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[VAT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _part(style: String, star: int, quarts: int, days: int = 100, size: int = 5, oak: float = 0.5) -> Dictionary:
	return {"style": style, "star": star, "quarts": quarts, "proof": 120.0, "oak": oak, "aged": style.begins_with("aged_"), "days": days, "size_gal": size, "flavor": F.of(style, star)}

func _barrel(style: String, star: int, jars: int, size: int, start: int) -> Dictionary:
	return {"style": style, "star": star, "jars": jars, "size_gal": size, "start_day": start, "proof": 120.0, "last_wiped": start, "samples": 0}

func _run() -> void:
	await process_frame
	B = load("res://scripts/cave/spirit_blend.gd")
	F = load("res://scripts/cave/spirit_flavor.gd")
	var M = load("res://scripts/forest/moonshine_state.gd")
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
	var best: Dictionary = B.taste([_part("aged_bourbon", 4, 20, 60, 5), _part("aged_rye_whiskey", 4, 20, 120, 15)])
	_check(best.star == 5, "two 4★ barrels, young + old, more flavors, balanced oak: 5★")
	_check(B.taste([_part("aged_bourbon", 4, 20, 60), _part("aged_bourbon", 4, 20, 120)]).star == 4, "two of the same spirit add no new flavor: still 4★")
	_check(B.taste([_part("aged_bourbon", 4, 20, 100), _part("aged_bourbon", 4, 20, 110, 15)]).star == 4, "too close in age: still 4★")
	_check(B.taste([_part("aged_bourbon", 4, 95, 60, 5), _part("aged_bourbon", 4, 5, 120, 15)]).star == 4, "a splash earns nothing")
	_check(B.taste([_part("aged_bourbon", 5, 20, 100), _part("aged_bourbon", 1, 20, 100)]).star == 3, "a bad barrel drags it down")
	_check(B.taste([_part("aged_bourbon", 5, 20), _part("aged_rye_whiskey", 5, 20)]).style == "aged_blended_whiskey", "two whiskeys: blended whiskey")
	_check(B.taste([_part("aged_kirsch", 3, 20), _part("aged_applejack", 3, 20)]).style == "aged_blended_fruit", "two fruit spirits: blended fruit spirit")
	_check(B.taste([_part("aged_bourbon", 3, 20), _part("aged_kirsch", 3, 20), _part("aged_rye_whiskey", 3, 20)]).style == "aged_house_blend", "whiskey and kirsch: house blend, in any order")
	_check(B.taste([_part("aged_bourbon", 4, 20), _part("bourbon", 4, 1, -1, 0, 0.0)]).style == "bourbon", "one unaged jar and it isn't barrel-aged")
	_check(B.taste([]).is_empty() and not B.allowed("vodka") and not B.allowed("gin") and B.allowed("aged_rum"), "nothing in it: no taste; vodka and gin stay out")

	# flavor
	var bare: Array = M.STYLES.keys().filter(func(st): return F.of(st, 5) == F.STYLE_NOTES["moonshine"] and st != "moonshine")
	_check(bare.is_empty(), "every spirit has its own flavor %s" % [bare])
	var rye_f: Dictionary = F.of("rye_whiskey", 5)
	var corn_f: Dictionary = F.of("corn_whiskey", 5)
	var m64: Dictionary = F.mix([{"flavor": rye_f, "quarts": 6}, {"flavor": corn_f, "quarts": 4}])
	_check(is_equal_approx(m64.spicy, rye_f.spicy * 0.6) and is_equal_approx(m64.corn, corn_f.corn * 0.4), "60% rye + 40% corn: each flavor by its share")
	var oaked: Dictionary = F.aged(rye_f, 0.8)
	_check(oaked.wood > 0.4 and oaked.vanilla > 0.3 and oaked.spicy < rye_f.spicy, "the barrel adds wood and vanilla and softens the spice")
	_check(F.of("bourbon", 2).rough > F.of("bourbon", 4).rough and not F.of("bourbon", 5).has("rough"), "a loose cut is rougher")

	# percentages
	var sh: Dictionary = B.set_share({}, "a", 30.0)
	_check(sh == {"a": 100.0}, "the first barrel is all of it")
	sh = B.set_share(sh, "b", 40.0)
	_check(is_equal_approx(sh.a, 60.0) and is_equal_approx(sh.b, 40.0), "40% of a second leaves 60% of the first")
	sh = B.set_share(sh, "c", 50.0)
	_check(is_equal_approx(sh.a, 30.0) and is_equal_approx(sh.b, 20.0), "a third at 50%: the others keep their balance")
	_check(B.set_share(sh, "c", 100.0) == {"c": 100.0} and not B.set_share(sh, "c", 0.0).has("c"), "100% pushes the rest out, 0% takes it out")
	_check(B.max_batch(sh, {"a": 60, "b": 10, "c": 200}, 120) == 50, "the batch stops where the scarcest barrel runs out")
	var sp: Dictionary = B.split({"a": 100.0 / 3.0, "b": 100.0 / 3.0, "c": 100.0 / 3.0}, 50)
	_check(sp.a + sp.b + sp.c == 50 and absi(sp.a - sp.b) <= 1, "whole quarts that add up")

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
	_check(cc.vat_preview().star == pre.star and cc.vat_preview().style == pre.style and is_equal_approx(cc.vat_preview().flavor.spicy, pre.flavor.spicy), "it tastes like the preview said")
	_check(cc.pour_in_vat({}) != "", "nothing picked, nothing poured")
	_check(cc.pour_in_vat({"bourbon|5": 8}) == "" and ms.jars_of("bourbon", 5) == 0, "jars go in too")
	ms.add_jars("rum", 3, 200)
	_check(cc.pour_in_vat({"rum|3": 200}).contains("room") and ms.jars_of("rum", 3) == 200, "more than fits: refused, and the jars are still there")
	ms.jars.erase("rum|3")

	# save, bottle
	var saved: Dictionary = JSON.parse_string(JSON.stringify(cc.get_save_data()))
	var want: Dictionary = cc.vat_preview()
	cc.load_save_data(saved)
	_check(cc.vat_preview().star == want.star and cc.vat_quarts() == want.quarts, "the vat survives a save")
	var out: Dictionary = cc.bottle_vat()
	_check(out.star == want.star and out.style == want.style and ms.jars_of(out.style, out.star) == want.quarts, "bottled right away, just as the preview said")
	_check(ms.jar_flavor(out.style, out.star).has("spicy") and is_equal_approx(ms.jar_flavor(out.style, out.star).spicy, want.flavor.spicy), "the bottled blend keeps the flavor it was mixed to")
	var jars_saved: Dictionary = JSON.parse_string(JSON.stringify(ms.get_save_data()))
	ms.load_save_data(jars_saved)
	_check(ms.jar_flavor(out.style, out.star).has("spicy"), "...after a save too")
	_check(cc.vat_quarts() == 0 and cc.bottle_vat().is_empty(), "the vat's empty again")
	saved.erase("vat")
	cc.load_save_data(saved)
	_check(not cc.has_vat(), "a save from before the vat loads fine")

	# the menu
	cc.vat = {"parts": []}
	cc.racks = {k: [_barrel("bourbon", 4, 20, 5, today - 30), _barrel("rye_whiskey", 4, 60, 15, today - 30)]}
	var scene := Node.new()
	root.add_child(scene)
	current_scene = scene
	var cellar = load("res://scripts/cave/cellar_menu.gd").new()
	cellar.cell = cell
	scene.add_child(cellar)
	cellar._open_vat()
	await process_frame
	var m = scene.get_child(1)
	_check(m._pour_btns.all(func(b): return b.disabled), "nothing picked: can't pour")
	var one_sl = m._cards[k + ":0"].slider
	var two_sl = m._cards[k + ":1"].slider
	one_sl.value = 100.0
	var spicy0: float = m._chart.score_values.spicy
	_check(m._all and m._batch == cc.vat_sources()[0].quarts, "one barrel at 100%: as much as it has")
	two_sl.grab_focus()
	two_sl.value = 75.0
	_check(one_sl.value == 25.0 and m._cards[k + ":0"].value.text == "25%", "75% rye moves the bourbon to 25%")
	_check(m._chart.score_values.spicy > spicy0 and root.gui_get_focus_owner() == two_sl, "the chart moves, and the pad stays on the slider")
	var texts: Array = m._table.get_children().filter(func(c): return c is Label).map(func(c): return c.text)
	_check(texts.any(func(x): return x.begins_with("▼") or x.begins_with("▲")), "the table says what changed")
	_check(m._msg.text.contains("rye whiskey"), "...compared with the main barrel")
	var ps: Dictionary = m._picks()
	_check(ps[k + ":1"] == 3 * ps[k + ":0"] or absi(ps[k + ":1"] - 3 * ps[k + ":0"]) <= 3, "the quarts match the percentages %s" % ps)
	m._amount.value = 20
	m._set_pct(k + ":0", 50.0)
	_check(m._batch <= 20 and m._batch > 0 and not m._all, "a smaller batch stays small when the percentages change")
	m._hold()
	_check(m._msg.text.contains("you kept"), "or with a blend you kept")
	m._pour()
	_check(cc.vat_quarts() > 0 and m._shares.is_empty(), "poured from the menu")
	m._bottle()
	_check(cc.vat_quarts() == 0, "bottled from the menu")
	var had: int = ms.jar_count()
	m._set_pct(k + ":0", 100.0)
	var pour: int = m._batch
	m._pour_and_bottle()
	_check(pour > 0 and cc.vat_quarts() == 0 and ms.jar_count() == had + pour, "blend and bottle in one go")
	m._close()
	await process_frame
	await process_frame
	_check(is_instance_valid(cellar) and cellar.is_inside_tree(), "closing it goes back to the cellar menu")
	cellar._close()

	cc.reset()
	ms.reset()
	print("[VAT] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
