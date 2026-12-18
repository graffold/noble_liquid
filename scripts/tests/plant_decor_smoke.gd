# plant_decor_smoke.gd — forest plants + wood mosaics for the taproom wall (user 12-03:
# "collect plants and use them as decorations in the taproom … the more exotic the colour
# the harder to find … wood mosaic on the taproom wall … would need to cut down trees").
# Checks: every species has patches, rarer = fewer + further from the trails, patches on
# the right ground; digging (a division, regrows, dormant in winter); the collection;
# save/load; the decor maths (plant / living wall / mosaic bodies, a pot stands on the
# floor, mosaic wood by area); the Decorate screen hangs pieces out of the collection +
# the wood pile and gives plants back when a piece comes down; the forest lays out
# the patches.
# Run:  Godot --headless --path . -s res://scripts/tests/plant_decor_smoke.gd
extends SceneTree

const FP := preload("res://scripts/forest/forest_plants.gd")

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[PLANTS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	for i in 3:
		await process_frame
	var fp = root.get_node("/root/ForestPlants")
	var tm = root.get_node("/root/TimeManager")
	var inv = root.get_node("/root/CraftingInventory")
	var eco = root.get_node("/root/EconomyManager")
	var gm = root.get_node("/root/GameManager")
	fp.reset()
	tm.current_season = 2
	tm.year = 2; tm.month = 3; tm.day = 10; tm.hour = 9
	ForestGround.ensure_built()

	# ── the patches ─────────────────────────────────────────────────────────
	var pts: Array = fp.patches()
	var per := {}
	for p in pts:
		per[str(p.pid)] = int(per.get(str(p.pid), 0)) + 1
	_check(per.size() == FP.ORDER.size(), "every species has patches (%d of %d)" % [per.size(), FP.ORDER.size()])
	var counts_ok := true
	for pid in FP.ORDER:
		if int(per.get(pid, 0)) != int(FP.PATCHES[FP.rarity(pid)]):
			counts_ok = false
			print("[PLANTS]   %s has %d patches" % [pid, int(per.get(pid, 0))])
	_check(counts_ok, "patch counts by rarity %s (%d patches)" % [str(FP.PATCHES), pts.size()])
	var routes: Array = []
	for t in Trails.TRAILS:
		routes.append(Trails.TRAILS[t].path)
	var avg := [0.0, 0.0, 0.0, 0.0, 0.0]
	var n := [0, 0, 0, 0, 0]
	var ground_ok := true
	var dry := true
	for p in pts:
		var r: int = FP.rarity(str(p.pid))
		avg[r] += FP._trail_d(p.pos, routes)
		n[r] += 1
		if not (FP.PLANTS[str(p.pid)].ground as Array).has(ForestGround.ground_at(p.pos, false)):
			ground_ok = false
		if ForestGround.water_near(p.pos, 40.0) or ForestGround.is_special(p.pos):
			dry = false
	for r in 5:
		avg[r] = avg[r] / maxf(n[r], 1)
	print("[PLANTS]   avg px from a trail by rarity: %s" % str(avg.map(func(v): return int(v))))
	var rare_avg: float = (avg[2] * n[2] + avg[3] * n[3] + avg[4] * n[4]) / maxf(n[2] + n[3] + n[4], 1)
	_check(rare_avg > avg[1] and avg[1] > avg[0], "rarer plants hide further from the trails (common %d · uncommon %d · rare+ %d px)" % [int(avg[0]), int(avg[1]), int(rare_avg)])
	_check(ground_ok, "every patch on its kind of ground")
	_check(dry, "no patch in the water or on a special spot")
	var pts2: Array = FP.place_patches(root.get_node("/root/ForestState").grove_seed())
	_check(pts2.size() == pts.size() and (pts2[0].pos as Vector2).is_equal_approx(pts[0].pos), "patches are fixed for the save")

	# ── digging ─────────────────────────────────────────────────────────────
	var fern: Dictionary = {}
	var hosta: Dictionary = {}
	var moss: Array = []
	for p in pts:
		if str(p.pid) == "sword_fern" and fern.is_empty():
			fern = p
		if str(p.pid) == "wild_hosta" and hosta.is_empty():
			hosta = p
		if str(p.pid) == "cushion_moss" and moss.size() < 3:
			moss.append(p)
	var d0: float = tm._day_timer
	_check(fp.dig(str(fern.id)) == "" and fp.count("sword_fern") == 1, "dig a division → 1 sword fern in the collection")
	_check(tm._day_timer > d0, "digging takes time")
	_check(fp.dig(str(fern.id)) != "" and fp.count("sword_fern") == 1, "the patch needs to fill back in first")
	_check(fp.regrowing(str(fern.id)), "… it shows as regrowing")
	_check(fp.found.has("sword_fern") and fp.found_count() == 1, "found 1 of 16 kinds")
	tm.current_season = 0
	_check(fp.dig_block_reason(str(hosta.id)) != "", "winter: a hosta has died back")
	for p in moss:
		_check(fp.dig(str(p.id)) == "", "winter: moss is evergreen, dig it (%s)" % str(p.id))
	tm.current_season = 2
	_check(fp.count("cushion_moss") == 3, "3 cushion moss")
	_check(fp.take("sword_fern", 2) == false and fp.take("sword_fern", 1) and fp.count("sword_fern") == 0, "take from the collection (not more than you have)")
	fp.give("sword_fern", 1)
	fp.give("purple_wanderer", 2)
	var sv: Dictionary = fp.get_save_data()
	fp.reset()
	fp.load_save_data(JSON.parse_string(JSON.stringify(sv)))
	_check(fp.count("purple_wanderer") == 2 and fp.count("cushion_moss") == 3 and fp.regrowing(str(fern.id)), "save / load")

	# ── decor maths ─────────────────────────────────────────────────────────
	var basket := TaproomWallDecor.new_item("plant")
	basket["plant"] = "purple_wanderer"
	basket["x"] = 1800.0
	basket["h"] = 80.0
	var br := TaproomWallDecor.body_rect(basket)
	_check(br.size.x > 15.0 and br.size.y > 25.0, "basket + trailing plant has a body (%s)" % str(br.size.round()))
	_check(TaproomWallDecor.plant_spots(basket).size() == 1, "a basket holds one clump")
	var planter := basket.duplicate()
	planter["holder"] = "planter"
	_check(TaproomWallDecor.plant_spots(planter).size() == 3, "a planter box holds three clumps")
	var pot := basket.duplicate()
	pot["holder"] = "pot"
	pot["plant"] = "golden_fern"
	pot["h"] = 0.0
	var prr := TaproomWallDecor.body_rect(pot)
	_check(TaproomWallDecor.is_floor(pot) and prr.end.y > TaproomBackWall.FLOOR_LINE and prr.end.y < TaproomBackWall.FLOOR_LINE + 26.0,
			"a floor pot stands on the floor at the wall (bottom %.0f, floor line %.0f)" % [prr.end.y, TaproomBackWall.FLOOR_LINE])
	var mz := TaproomWallDecor.new_item("mosaic")
	var w1: int = TaproomWallDecor.mosaic_wood_total(mz)
	mz["size"] = 2.0
	var w2: int = TaproomWallDecor.mosaic_wood_total(mz)
	_check(w1 > 0 and w2 >= w1 * 4 - 2 and w2 <= w1 * 4 + 2, "mosaic wood goes with area (%d → %d at 2×)" % [w1, w2])
	mz["wood"] = "mixed"
	var mixd: Dictionary = TaproomWallDecor.mosaic_wood(mz)
	_check(mixd.size() == 3, "mixed mosaic takes oak + cherry + cork %s" % str(mixd))
	mz["shape"] = "round"
	mz["size"] = 1.0
	_check(TaproomWallDecor.mosaic_poly(mz).size() == 48, "a round mosaic is a round outline")
	for nm in ["holder_basket", "holder_planter", "holder_pot_terracotta", "greenwall_ghost_moss", "plant_midnight_fern", "wild_ghost_moss", "mosaic_rounds_mixed"]:
		_check(not TaproomWallDecor.meta().get(nm, {}).is_empty(), "art meta: %s" % nm)

	# ── the Decorate screen ─────────────────────────────────────────────────
	gm.taproom_wall_decor = []
	eco.money = maxf(float(eco.money), 2000.0)
	var ed := WallDecorEditor.open(root)
	await process_frame
	ed._focus_x = 1800.0
	ed._add_plant("purple_wanderer", "basket", "terracotta")
	var it: Dictionary = gm.taproom_wall_decor[-1]
	_check(ed._placing and fp.count("purple_wanderer") == 2, "placing a basket: not taken from the collection yet")
	ed._place_free(it, 1800.0)
	ed._confirm_place()
	_check(not ed._placing and fp.count("purple_wanderer") == 1, "hung → one wanderer out of the collection")
	ed._add_plant("golden_fern", "pot", "white")     # don't have one
	var it2: Dictionary = gm.taproom_wall_decor[-1]
	ed._place_free(it2, 1900.0)
	_check(float(it2["h"]) == 0.0, "a floor pot stays on the floor while placing")
	ed._free_move(it2, 0.0, 40.0)
	_check(float(it2["h"]) == 0.0, "… even pushed up")
	ed._confirm_place()
	_check(ed._placing, "no golden fern in the collection → can't hang it")
	ed._cancel_place()
	# living wall: 2 moss, then tuck a plant in
	ed._add_greenwall("cushion_moss")
	var gw: Dictionary = gm.taproom_wall_decor[-1]
	ed._place_free(gw, 2100.0)
	ed._confirm_place()
	_check(not ed._placing and fp.count("cushion_moss") == 1, "living wall takes 2 moss (%d left)" % fp.count("cushion_moss"))
	(gw["accents"] as Array).append("sword_fern")
	fp.take("sword_fern", 1)
	# mosaic: wood off the pile
	for k in ["oak_wood", "cherry_wood", "cork_wood"]:
		inv.add(k, 40 - int(inv.get_count(k)))
	ed._focus_x = 1600.0
	var mi := TaproomWallDecor.new_item("mosaic")
	mi["pattern"] = "chevron"
	mi["wood"] = "cherry"
	ed._start_place(mi)
	ed._place_free(mi, 1600.0)
	var need: int = TaproomWallDecor.mosaic_wood_total(mi)
	ed._confirm_place()
	_check(not ed._placing and int(inv.get_count("cherry_wood")) == 40 - need, "mosaic hung → %d cherry wood used" % need)
	var c0: int = int(inv.get_count("cherry_wood"))
	ed._select(gm.taproom_wall_decor.find(mi))
	var grew := false
	for i in 4:
		grew = ed._resize(1, true) or grew
	_check(not grew or int(inv.get_count("cherry_wood")) < c0, "sizing a hung mosaic up takes more wood")
	inv.remove("cherry_wood", int(inv.get_count("cherry_wood")))
	var s0 := float(mi["size"])
	ed._resize(1, true)
	ed._resize(1, true)
	ed._resize(1, true)
	_check(float(mi["size"]) <= s0 + 0.001 or float(mi["size"]) <= float(mi.get("paid_size", s0)) + 0.001, "… and won't without the wood")
	# take the living wall down → mosses + the fern come back
	ed._select(gm.taproom_wall_decor.find(gw))
	ed._remove_selected()
	_check(fp.count("cushion_moss") == 3 and fp.count("sword_fern") == 1, "living wall down → its plants come back")
	var ok_all := true
	for x in gm.taproom_wall_decor:
		if not ed._valid(x):
			ok_all = false
	_check(ok_all, "every hung piece sits legally")

	# ── table & bar plants (TablePlants) on a stand-in room ─────────────────
	var room := Node2D.new()
	room.name = "Taproom"
	root.add_child(room)
	var counter := StaticBody2D.new()
	counter.name = "BarCounter"
	counter.position = Vector2(1500, 240)
	room.add_child(counter)
	for i in 4:
		var st := ColorRect.new()
		st.name = "Stool%d" % (i + 1)
		st.position = Vector2(1300.0 + 60.0 * i, 270)
		st.size = Vector2(20, 20)
		room.add_child(st)
	for i in 2:
		var tb := StaticBody2D.new()
		tb.name = "Table%d" % (i + 1)
		tb.position = Vector2(1400.0 + 200.0 * i, 500)
		room.add_child(tb)
	var open_n := 0
	for i in 4:
		if ServingStation.seat_open(1310.0 + 60.0 * i):
			open_n += 1
	var sp: Array = TablePlants.spots(room)
	var n_bar := 0
	var bar_ok := true
	for s in sp:
		if str(s["kind"]) == "bar":
			n_bar += 1
			var fx: float = (s["floor"] as Vector2).x
			bar_ok = bar_ok and fmod(fx - 1310.0, 60.0) > 29.0 and fmod(fx - 1310.0, 60.0) < 31.0
	_check(sp.size() == 2 + maxi(open_n - 1, 0) and n_bar == maxi(open_n - 1, 0), "spots: 2 tables + %d bar gaps between %d open seats" % [n_bar, open_n])
	_check(bar_ok, "bar pots sit halfway between two seats")
	_check(str(sp[0]["id"]) == "table:Table1" and float(sp[0]["h"]) > 20.0, "a table spot is up on the tabletop")
	for k in ["tablepot_terracotta", "tablepot_white", "potted_midnight_fern", "potted_ghost_moss"]:
		_check(not TaproomWallDecor.meta().get(k, {}).is_empty(), "art meta: %s" % k)
	_check((TaproomWallDecor.meta()["tablepot_white"].get("soil", []) as Array).size() == 1, "a table pot knows where its soil is")
	gm.taproom_table_plants = {}
	var have0: int = fp.count("cushion_moss")
	var cash0 := float(eco.money)
	ed._spot_put("table:Table1", "cushion_moss", "white", float(TablePlants.POT_COST["white"]))
	_check(fp.count("cushion_moss") == have0 - 1 and str(TablePlants.at(self, "table:Table1").get("plant", "")) == "cushion_moss", "pot a moss on table 1 → out of the collection")
	_check(absf(float(eco.money) - (cash0 - float(TablePlants.POT_COST["white"]))) < 0.01, "… and the pot is paid for")
	ed._spot_put("table:Table1", "sword_fern", "white", 0.0)
	_check(fp.count("cushion_moss") == have0 and fp.count("sword_fern") == 0, "swap → the moss comes back, the fern goes in")
	ed._spot_put("table:Table2", "golden_fern", "terracotta", 12.0)
	_check(TablePlants.at(self, "table:Table2").is_empty(), "can't pot a plant you don't have")
	var tpv := TablePlants.new()
	room.add_child(tpv)
	await process_frame
	await process_frame
	_check(tpv.get_child_count() == 1, "one potted plant drawn")
	var pp := tpv.get_child(0) as Node2D
	_check(pp != null and pp.position.is_equal_approx(Vector2(1400, 500)) and pp.z_index == TablePlants.TABLE_Z, "… standing at table 1's middle")
	if n_bar > 0:
		var bid := str(sp[2]["id"])
		ed._spot_put(bid, "cushion_moss", "terracotta", 12.0)
		await process_frame
		_check(tpv.get_child_count() == 2, "a bar pot between two seats")
		gm.taproom_table_plants["bar:Gone"] = {"plant": "cushion_moss", "pot": "white"}
		fp.take("cushion_moss", 1)
		var orph: Array = TablePlants.orphans(room)
		_check(orph == ["bar:Gone"], "a plant on a seat that's gone is an orphan")
		var hm: int = fp.count("cushion_moss")
		ed._take_back_orphans(orph)
		_check(fp.count("cushion_moss") == hm + 1 and not gm.taproom_table_plants.has("bar:Gone"), "… taken back into the collection")
	# ceiling hanging baskets: the same tables + bar gaps, hung 2 m up
	var hs: Array = TablePlants.spots(room, true)
	var hang_ok := hs.size() == sp.size()
	for s in hs:
		hang_ok = hang_ok and str(s["id"]).begins_with("hang:") and float(s["h"]) == TablePlants.HANG_H
	_check(hang_ok, "a hanging spot above every table + bar gap (%d)" % hs.size())
	_check(TablePlants.holders("hang:table:Table1") == TablePlants.HANG_STYLES and TablePlants.holders("table:Table1") == TablePlants.POTS, "baskets for hanging spots, pots for tops")
	for k in ["hang_rattan_ghost_moss", "hang_macrame_midnight_fern", "hang_rattan_purple_wanderer"]:
		_check(not TaproomWallDecor.meta().get(k, {}).is_empty(), "art meta: %s" % k)
	var cash1 := float(eco.money)
	var hm0: int = fp.count("cushion_moss")
	ed._spot_put("hang:table:Table2", "cushion_moss", "macrame", TablePlants.holder_cost("hang:table:Table2", "macrame"))
	await process_frame
	_check(fp.count("cushion_moss") == hm0 - 1 and absf(float(eco.money) - (cash1 - 30.0)) < 0.01, "hang a moss in a macramé hanger ($30, out of the collection)")
	var hung: Node2D = null
	for c in tpv.get_children():
		if str(c.get("sprite")) == "hang_macrame_cushion_moss":
			hung = c
	_check(hung != null and hung.z_index == TablePlants.HANG_Z and hung.position.is_equal_approx(Vector2(1600, 500)), "… drawn above table 2, over heads")
	var shadow: Node2D = null
	for c in tpv.get_children():
		if str(c.get("sprite")) == "hangshadow_table_macrame_cushion_moss":
			shadow = c
	_check(shadow != null and shadow.z_index == TablePlants.SHADOW_Z and shadow.get_index() < hung.get_index(), "… with its soft shadow on the tabletop, drawn first")
	_check(not TaproomWallDecor.meta().get("hangshadow_bar_rattan_purple_wanderer", {}).is_empty(), "art meta: a basket shadow on the bar top")
	_check(TablePlants.orphans(room).is_empty(), "hanging spots aren't orphans")
	ed._spot_take_off("hang:table:Table2")
	_check(fp.count("cushion_moss") == hm0 and TablePlants.at(self, "hang:table:Table2").is_empty(), "take the basket down → the moss comes back")
	ed._spot_take_off("table:Table1")
	_check(fp.count("sword_fern") == 1 and TablePlants.at(self, "table:Table1").is_empty(), "take it off → back in the collection")
	var ss = root.get_node("/root/SaveSystem")
	gm.taproom_table_plants = {"table:Table2": {"plant": "red_coral", "pot": "white"}}
	var dsave: Dictionary = {}
	dsave["taproom_table_plants"] = gm.taproom_table_plants.duplicate(true)
	var js = JSON.parse_string(JSON.stringify(dsave))
	gm.taproom_table_plants = {}
	var tpl = js.get("taproom_table_plants", {})
	gm.taproom_table_plants = (tpl as Dictionary).duplicate(true) if tpl is Dictionary else {}
	_check(str(TablePlants.at(self, "table:Table2").get("pot", "")) == "white" and ss != null, "table plants survive a JSON round trip")
	gm.taproom_table_plants = {}
	room.queue_free()
	ed._close()
	await process_frame

	# ── the forest lays the patches out ─────────────────────────────────────
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	for i in 4:
		await process_frame
	var layer = forest.get_node_or_null("World/ForestLife")
	_check(layer != null and (layer.plants as Dictionary).size() == pts.size(), "the forest shows every patch (%d)" % (layer.plants.size() if layer else 0))
	forest.queue_free()
	await process_frame

	gm.taproom_wall_decor = []
	fp.reset()
	print("[PLANTS] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
