# _taproom_save_runner.gd — does the work for tools/make_taproom_save.gd (see there).
extends Node

const SLOT: int = 4                       # "Slot 5" on the title screen (was empty)
const LABEL := "Taproom test"

## [name, style, SRM, turbidity, carb vols, ABV, IBU, brand colour, icon A, icon B, label ink]
## Styles chosen so each wants a DIFFERENT glass (GlassMatch.IDEAL).
const BEERS := [
	["Crystal Pils",     "Pilsner (German)", 3.0,  0.02, 2.6, 5.0, 34.0, "e9c84aff", "barley",   "mountain", "1d2b4aff"],  # pilsner glass
	["Sunny Weiss",      "Hefeweizen",       4.0,  0.65, 3.6, 5.2, 13.0, "f39c2eff", "sun",      "barley",   "4a2410ff"],  # weizen glass
	["Haze Daze",        "New England IPA",  5.0,  0.85, 2.4, 6.8, 45.0, "7cc242ff", "hop_long", "cloud",    "16301aff"],  # IPA glass / teku
	["Midnight Oats",    "Oatmeal Stout",   38.0,  0.10, 2.0, 5.6, 32.0, "2b1d16ff", "moon",     "star",     "e8d2a6ff"],  # stout glass / snifter
	["Farmhand Saison",  "Saison",           5.0,  0.25, 3.0, 6.5, 28.0, "c0532dff", "barn",     "sun",      "f7ecd2ff"],  # tulip
]
const KEGS_PER_BEER := 3

## Hand-blown glass looks: a colour dip + roll pattern per glass type (cycled).
const DIPS := [["", ""], ["cobalt_ore", "feather"], ["copper", "streak"], ["gold_dust", "speckle"],
	["iron_ore", "feather"], ["nickel_ore", "streak"]]

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _node(p: String) -> Node:
	return get_node_or_null(p)

func _run() -> void:
	var tree := get_tree()
	var gm = _node("/root/GameManager")
	gm.is_new_game = true
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(60)
	for c in tree.current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			_node("/root/MenuStack").pop()
	await _frames(5)
	var lr = _node("/root/LessonRunner")
	if lr and lr.has_method("is_running") and lr.is_running() and lr.has_method("_end_lesson"):
		lr._end_lesson()
	if lr:
		for id in LessonDatabase.ids():   # a taproom test — nobody walks in to teach
			lr.completed[id] = true
			lr.completed_day[id] = 0

	# ── who we are: Liquid Bliss, a hop ringed with stars ──
	gm.brewery_name = "Liquid Bliss"
	gm.player_name = "Brewer"
	gm.brewery_logo = _hop_star_logo()
	gm.brand_color = Color("1f3b2a")
	_node("/root/EconomyManager").money = 50000.0

	# ── the five beers: recipes with their own label + brand colour ──
	var rl = _node("/root/RecipeLibrary")
	var bm = TestSetup._find_primary_manager(tree, TestSetup._find_primary_site(tree))
	var size_bbl: int = int(bm.size_bbl) if bm else 5
	for b in BEERS:
		var r: Dictionary = TestSetup._pale_ale_recipe(size_bbl)
		r["name"] = b[0]
		r["style"] = b[1]
		r["est_srm"] = "%.1f" % float(b[2])
		r["est_abv"] = "%.2f %%" % float(b[5])
		r["target_ibu"] = int(b[6])
		r["label_color"] = b[7]
		r["livery"] = _label(str(b[7]), str(b[0]).to_upper(), str(b[10]), str(b[8]), str(b[9]))
		rl.add_recipe(r)

	# ── empty the 8 starter kegs (so only the five test beers are around) ──
	for k in tree.get_nodes_in_group("beer_kegs"):
		if k.batch_data is Dictionary and bool(k.batch_data.get("starter", false)):
			k.state = 0
			k.batch_data = {}
			k.pints_in_keg = 0.0
			k.is_clean = true
			k._update_visual()

	# ── 5 pallets × 3 full half-barrels, in the cooler ──
	var ksm = tree.get_first_node_in_group("keg_storage_manager")
	var sg = _node("/root/SiteGrid")
	var cr: Array = sg.cold_rect
	var cold := Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3]))
	print("[taproom save] cooler = ", cold)
	# Brands SHARE pallets (a half-barrel pallet holds 8): 15 kegs → 2 pallets,
	# side by side along the back wall so the south door + walkway stay clear.
	var all_kegs: Array = []
	for b in BEERS:
		for s in KEGS_PER_BEER:
			all_kegs.append(b)
	var slots: Array = ksm._keg_slots(BeerKeg.KegSize.HALF_BBL)
	var per_pallet: int = slots.size()
	var n_pallets: int = ceili(float(all_kegs.size()) / float(per_pallet))
	var tm = _node("/root/TimeManager")
	var fdate: String = tm.formatted_date()
	var new_kegs: Array = []
	for p_i in range(n_pallets):
		var x: float = cold.position.x + cold.size.x * 0.5 + (float(p_i) - float(n_pallets - 1) * 0.5) * 76.0
		var pos := Vector2(x, cold.position.y + cold.size.y * 0.40)
		var pal: Pallet = ksm._spawn_pallet_node(pos, "TapTest_Kegs%d" % (p_i + 1))
		var on_this: Array = all_kegs.slice(p_i * per_pallet, mini((p_i + 1) * per_pallet, all_kegs.size()))
		pal.load_cargo("kegs_half_full", on_this.size())
		var lbl := pal.get_node_or_null("PalletLabel") as Label
		if lbl != null:
			lbl.position.y = Pallet.PALLET_DEPTH * 0.5 + 3.0
		for s in on_this.size():
			var off: Vector2 = slots[s]
			var keg: BeerKeg = ksm._create_beer_keg(BeerKeg.KegSize.HALF_BBL, pos + off, false)
			keg.home_pallet = pal
			keg.pallet_offset = off
			pal.cargo_nodes.append(keg)
			new_kegs.append([keg, on_this[s]])
	await _frames(3)
	for kb in new_kegs:
		var keg: BeerKeg = kb[0]
		var b: Array = kb[1]
		keg.fill_with_beer(_batch(b), 9999.0, fdate, 86.0, 88.0, true)
		keg.in_cooler = true
	print("[taproom save] filled %d kegs on %d shared cooler pallets" % [new_kegs.size(), n_pallets])

	# ── every glass unlocked, blown, and stocked (standard + your own blown) ──
	var gbs = _node("/root/GlassblowingSkill")
	var fi = _node("/root/FloorInventory")
	var gi := 0
	for r in CraftingRecipeDatabase.glass_shape_recipes():
		var gv: String = str(r.output)
		var nominal: float = GlassBlowingMinigame.nominal_cap_oz(gv)
		gbs.record_attempt(gv, 0.95, false, int(r.tier), {"widths": r.target_widths, "heights": r.target_heights,
			"volume_oz": nominal, "has_foot": false})
		gbs.type_xp[gv] = 100.0
		var dip: Array = DIPS[gi % DIPS.size()]
		gbs.set_colorant(gv, str(dip[0]), str(dip[1]))
		gbs.set_etch(gv, "embossed", 3.0, 0.0, 0.0)
		fi.add_to_storage(gv, 24 - fi.in_storage(gv) if fi.in_storage(gv) < 24 else 0)
		fi.add_to_storage("blown:" + gv, 12)
		gi += 1
	gbs.overall = 100.0
	var gss = _node("/root/GlassStationState")
	if gss:
		gss.furnace_tier = int(gss.MAX_FURNACE_TIER)

	# ── glass-blowing materials: glass batch + every colorant + both molds ──
	var ci = _node("/root/CraftingInventory")
	for m in [["quartz", 200], ["soda_ash", 200], ["limestone", 200], ["glass_batch", 50], ["molten_glass", 20],
			["copper", 40], ["cobalt_ore", 40], ["iron_ore", 40], ["nickel_ore", 40], ["gold_dust", 40],
			["handle_mold", 1], ["can_mold", 1]]:
		ci.add(str(m[0]), int(m[1]))

	# ── save it ──
	var ss = _node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.save_label = LABEL
	ss.save_game()
	print("[taproom save] saved \"%s\" to slot index %d (title screen: Slot %d)" % [LABEL, SLOT, SLOT + 1])
	await _frames(5)
	get_tree().quit()

func _batch(b: Array) -> Dictionary:
	var turb: float = float(b[3])
	return {
		"recipe_name": b[0],
		"target_style": b[1],
		"label_color": str(b[7]).substr(0, 6),
		"actual_abv": b[5],
		"actual_ibu": b[6],
		"actual_srm": b[2],
		"carb_level": b[4],
		"incoming_turbidity": turb,
		"post_filter_turbidity": turb,
		"was_filtered": turb < 0.2,
		"turbidity_description": FilteringSystem.turbidity_description(turb),
	}

## Brewery logo: a green hop in the middle, ringed by gold stars, "LIQUID BLISS".
func _hop_star_logo() -> Dictionary:
	var disc := LiveryDesign.new_shape("circle")
	disc.merge({ "u": 0.5, "v": 0.44, "size": 0.74, "size_x": 0.74, "size_y": 0.74, "color": "2c5a3cff" }, true)
	var hop := LiveryDesign.new_shape("hop")
	hop.merge({ "u": 0.5, "v": 0.44, "size": 0.40, "size_x": 0.40, "size_y": 0.40, "color": "9bd65aff" }, true)
	var stars: Array = []
	for i in range(8):                       # 8 stars evenly around the hop
		var a: float = TAU * float(i) / 8.0 - PI * 0.5
		var st := LiveryDesign.new_shape("star")
		var sz: float = 0.085 if i % 2 == 0 else 0.06
		st.merge({ "u": 0.5 + cos(a) * 0.30, "v": 0.44 + sin(a) * 0.30, "size": sz, "size_x": sz, "size_y": sz,
			"color": "f2c94cff" }, true)
		stars.append(st)
	var txt := LiveryDesign.new_text("LIQUID BLISS", 24.0)
	txt.merge({ "u": 0.5, "v": 0.89, "color": "f5ecd2ff" }, true)
	return { "container": 0, "finish": 1, "transparent_bg": false, "base_color": "1f3b2aff",
		"lid_color": "ccccd1ff", "crown_color": "ccccd1ff", "wax_color": "8c1a1fff",
		"elements": [disc, hop] + stars + [txt] }

## A beer's can label: its own two icons over its brand colour + names.
func _label(base: String, beer_txt: String, ink: String, icon_a: String, icon_b: String) -> Dictionary:
	var a := LiveryDesign.new_shape(icon_a)
	a.merge({ "u": 0.5, "v": 0.30, "size": 0.32, "size_x": 0.32, "size_y": 0.32, "color": ink }, true)
	var b := LiveryDesign.new_shape(icon_b)
	b.merge({ "u": 0.5, "v": 0.58, "size": 0.13, "size_x": 0.13, "size_y": 0.13, "color": ink }, true)
	var t1 := LiveryDesign.new_text("LIQUID BLISS", 16.0)
	t1.merge({ "u": 0.5, "v": 0.74, "color": ink }, true)
	var t2 := LiveryDesign.new_text(beer_txt, 22.0)
	t2.merge({ "u": 0.5, "v": 0.86, "color": ink }, true)
	return { "container": 0, "finish": 1, "transparent_bg": false, "base_color": base,
		"lid_color": "ccccd1ff", "crown_color": "ccccd1ff", "wax_color": "8c1a1fff",
		"elements": [a, b, t1, t2] }
