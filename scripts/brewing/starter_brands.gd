# starter_brands.gd — the brewery's two house beers on day 1 (user 12-11).
#
#   Pale Never Fails — American Pale Ale, 12 oz can: green (#2E7D32) brushed-aluminum body,
#                      gold (#FFA914) lid, "Liquid Bliss / PALE NEVER FAILS".
#   Saison Tonight   — Saison, 12 oz MATTE BLACK bottle: gold (#FFA914) paper label,
#                      blue (#1E5F8B) crown, "Liquid Bliss / Saison Tonight".
#
# A NEW game starts with both as recipes (their label already designed, both in the
# Beer Line Up) and roughly two weeks of taproom + Heights delivery stock, all in the
# cold room: 10 + 6 half-barrels, 10 + 10 sixtels, half a pallet of Pale Never Fails cans and
# half a pallet of Saison Tonight bottles. (The 8 empties in the empty-keg area stay
# empty now — they're for kegging.) Called by KegStorageManager on a fresh game only.
class_name StarterBrands
extends RefCounted

const PALE := "Pale Never Fails"
const SAISON := "Saison Tonight"

const GREEN := "2e7d32ff"
const GOLD := "ffa914ff"
const BLUE := "1e5f8bff"
const INK_DARK := "1b1b1bff"

## name: [style, SRM, turbidity, carb vols, ABV, IBU, keg quality, true-to-brand]
const BEERS := {
	PALE:   ["American Pale Ale", 6.0, 0.06, 2.4, 5.4, 40.0, 84.0, 86.0],
	SAISON: ["Saison",            5.0, 0.22, 3.0, 6.6, 28.0, 85.0, 87.0],
}

## Stock: half-barrels + sixtels per beer, and the case pallets.
const HALF_KEGS := { PALE: 10, SAISON: 6 }
const SIXTELS := { PALE: 10, SAISON: 10 }
const CAN_CASES_PALE: int = 50        # half of a 100-case can pallet
const BOTTLE_CASES_SAISON: int = 25   # half of a 50-case bottle pallet

# ── labels ───────────────────────────────────────────────────────────────────

static func pale_livery() -> Dictionary:
	var top := LiveryDesign.new_text("Liquid Bliss", 20.0)
	top.merge({ "font": "script", "u": 0.5, "v": 0.16, "color": GOLD, "finish": "metallic" }, true)
	var hop := LiveryDesign.new_shape("hop_wide")
	hop.merge({ "u": 0.5, "v": 0.42, "size": 0.30, "size_x": 0.30, "size_y": 0.30, "color": GOLD, "finish": "metallic" }, true)
	var l1 := LiveryDesign.new_text("PALE", 26.0)
	l1.merge({ "font": "impact", "u": 0.5, "v": 0.68, "color": "ffffffff" }, true)
	var l2 := LiveryDesign.new_text("NEVER FAILS", 18.0)
	l2.merge({ "font": "impact", "u": 0.5, "v": 0.84, "color": "ffffffff" }, true)
	return { "container": LiveryDesign.ContainerType.CAN_12, "finish": LiveryDesign.Finish.BRUSHED,
		"glass": LiveryDesign.GlassColor.BROWN, "beer_srm": 6.0, "transparent_bg": false,
		"base_color": GREEN, "lid_color": GOLD, "crown_color": GOLD, "wax_color": "8c1a1fff",
		"elements": [top, hop, l1, l2] }

static func saison_livery() -> Dictionary:
	var top := LiveryDesign.new_text("Liquid Bliss", 18.0)
	top.merge({ "font": "script", "u": 0.5, "v": 0.18, "color": INK_DARK }, true)
	var moon := LiveryDesign.new_shape("moon")
	moon.merge({ "u": 0.5, "v": 0.44, "size": 0.26, "size_x": 0.26, "size_y": 0.26, "color": BLUE }, true)
	var star := LiveryDesign.new_shape("star")
	star.merge({ "u": 0.62, "v": 0.36, "size": 0.09, "size_x": 0.09, "size_y": 0.09, "color": BLUE }, true)
	var l1 := LiveryDesign.new_text("Saison Tonight", 14.0)
	l1.merge({ "font": "serif", "u": 0.5, "v": 0.76, "color": INK_DARK }, true)
	return { "container": LiveryDesign.ContainerType.BOTTLE, "finish": LiveryDesign.Finish.MATTE,
		"glass": LiveryDesign.GlassColor.MATTE_BLACK, "beer_srm": 5.0, "transparent_bg": false,
		"base_color": GOLD, "lid_color": BLUE, "crown_color": BLUE, "wax_color": "8c1a1fff",
		"elements": [top, moon, star, l1] }

static func livery_for(beer: String) -> Dictionary:
	return pale_livery() if beer == PALE else saison_livery()

# ── recipes + line up ───────────────────────────────────────────────────────

## Both beers as HOUSE beers (user 12-17): not the player's recipes, so they stay
## out of the recipe book and don't take a Beer Line Up slot — but their labels,
## colours and style are known by name (RecipeLibrary.house_recipes) and their
## day-1 cases still sell to shops (SkuLineup.house_beers). Safe to repeat.
static func ensure_recipes(tree: SceneTree) -> void:
	var rl = tree.root.get_node_or_null("RecipeLibrary")
	if rl != null:
		var have: Array = []
		for r in rl.get_all_recipes():
			have.append(str(r.get("name", "")))
		for beer in BEERS:
			if have.has(beer):
				continue
			var b: Array = BEERS[beer]
			var r: Dictionary = TestSetup._pale_ale_recipe(5)
			r["name"] = beer
			r["style"] = b[0]
			r["est_srm"] = "%.1f" % float(b[1])
			r["est_abv"] = "%.2f %%" % float(b[4])
			r["target_ibu"] = int(b[5])
			r["label_color"] = GREEN if beer == PALE else GOLD
			if beer == SAISON:
				r["base_malt"] = "Pilsner"
				r["specialty_malts"] = [{ "name": "Wheat Malt", "pct": 10.0 }]
				r["hop_additions"] = [{ "boil_min": 60, "ibu": 28, "rows": [{ "hop": "Saaz", "weight": "0.50 lbs" }] }]
				r["dry_hops"] = []
				r["yeast"] = "Farmhouse"
			r["livery"] = livery_for(beer)
			r["starter_brand"] = true
			if rl.has_method("add_house_recipe"):
				rl.add_house_recipe(r)
			else:
				rl.add_recipe(r)
	var sku = tree.root.get_node_or_null("SkuLineup")
	if sku != null and sku.has_method("add_house_beer"):
		for beer in BEERS:
			sku.add_house_beer(beer)

static func batch_data(beer: String) -> Dictionary:
	var b: Array = BEERS[beer]
	var turb: float = float(b[2])
	return {
		"recipe_name": beer,
		"target_style": b[0],
		"style": b[0],
		"label_color": (GREEN if beer == PALE else GOLD).substr(0, 6),
		"actual_abv": b[4],
		"actual_ibu": b[5],
		"actual_srm": b[1],
		"carb_level": b[3],
		"incoming_turbidity": turb,
		"post_filter_turbidity": turb,
		"was_filtered": turb < 0.2,
		"turbidity_description": FilteringSystem.turbidity_description(turb),
		"starter_brand": true,
	}

# ── the cold-room stock ─────────────────────────────────────────────────────

## Pallet spots in the cold box — every pallet backed against a wall (user 12-11): the three keg
## pallets along the north wall, cans + bottles on the south wall either side of the door. The
## west wall holds the hop shelf + hop scale; the middle of the room stays open.
static func _spots(cold: Rect2) -> Array:
	var x0: float = cold.position.x
	var y0: float = cold.position.y
	var x1: float = cold.end.x
	var y1: float = cold.end.y
	return [
		Vector2(x1 - 214.0, y0 + 53.0), Vector2(x1 - 144.0, y0 + 53.0), Vector2(x1 - 74.0, y0 + 53.0),  # back (north) wall: half-barrels ×2, sixtels
		Vector2(x0 + 92.0, y1 - 53.0),                                                                 # south wall, west of the door: cans
		Vector2(x1 - 78.0, y1 - 53.0),                                                                 # south wall, east of the door: bottles
	]

## Spawn every starter pallet in the cold room. `ksm` = KegStorageManager (makes kegs).
static func stock_new_brewery(ksm: Node) -> void:
	var tree: SceneTree = ksm.get_tree()
	ensure_recipes(tree)
	var sg = tree.root.get_node_or_null("SiteGrid")
	var cold := Rect2(1000, 20, 350, 340)
	if sg != null and sg.cold_rect.size() == 4:
		cold = Rect2(float(sg.cold_rect[0]), float(sg.cold_rect[1]), float(sg.cold_rect[2]), float(sg.cold_rect[3]))
	var spots: Array = _spots(cold)
	var tm = tree.root.get_node_or_null("TimeManager")
	var fdate: String = tm.formatted_date() if tm and tm.has_method("formatted_date") else ""
	# half-barrels: 8 to a pallet, Pale first
	var halves: Array = []
	for beer in [PALE, SAISON]:
		for i in int(HALF_KEGS[beer]):
			halves.append(beer)
	var spot_i := 0
	var fills: Array = []                          # [keg, beer]
	var per: int = BeerKeg.KegSize.HALF_BBL
	var slots_h: Array = ksm._keg_slots(per)
	var p_i := 0
	while p_i * slots_h.size() < halves.size():
		var on_this: Array = halves.slice(p_i * slots_h.size(), mini((p_i + 1) * slots_h.size(), halves.size()))
		fills.append_array(_keg_pallet(ksm, spots[spot_i], "StarterKegs_Half%d" % (p_i + 1), "kegs_half_full",
			BeerKeg.KegSize.HALF_BBL, on_this))
		spot_i += 1
		p_i += 1
	# sixtels: one pallet of 20 (10 + 10)
	var sixtels: Array = []
	for beer in [PALE, SAISON]:
		for i in int(SIXTELS[beer]):
			sixtels.append(beer)
	fills.append_array(_keg_pallet(ksm, spots[spot_i], "StarterKegs_Sixtel", "kegs_sixth_full",
		BeerKeg.KegSize.SIXTEL, sixtels))
	spot_i += 1
	# case pallets
	_case_pallet(ksm, spots[spot_i], "StarterCases_" + PALE.replace(" ", ""), "can_cases_full", CAN_CASES_PALE, PALE, "can", fdate)
	spot_i += 1
	_case_pallet(ksm, spots[mini(spot_i, spots.size() - 1)], "StarterCases_" + SAISON.replace(" ", ""), "bottle_cases_full",
		BOTTLE_CASES_SAISON, SAISON, "bottle", fdate)
	# fill the kegs once they've run _ready
	(func():
		for f in fills:
			var keg = f[0]
			if not is_instance_valid(keg):
				continue
			var beer: String = f[1]
			var b: Array = BEERS[beer]
			keg.fill_with_beer(batch_data(beer), 9999.0, fdate, float(b[6]), float(b[7]), true)
			keg.in_cooler = true
		print("[StarterBrands] %d kegs of %s + %s, %d can cases, %d bottle cases in the cold room" % [
			fills.size(), PALE, SAISON, CAN_CASES_PALE, BOTTLE_CASES_SAISON])
	).call_deferred()

static func _keg_pallet(ksm: Node, pos: Vector2, pname: String, cargo: String, size: int, beers: Array) -> Array:
	var slots: Array = ksm._keg_slots(size)
	var pal: Pallet = ksm._spawn_pallet_node(pos, pname)
	pal.load_cargo(cargo, beers.size())
	var lbl := pal.get_node_or_null("PalletLabel") as Label
	if lbl != null:
		lbl.position.y = Pallet.PALLET_DEPTH * 0.5 + 3.0
	var out: Array = []
	for i in beers.size():
		var off: Vector2 = slots[i]
		var keg: BeerKeg = ksm._create_beer_keg(size, pos + off, false)
		keg.home_pallet = pal
		keg.pallet_offset = off
		pal.cargo_nodes.append(keg)
		out.append([keg, beers[i]])
	return out

static func _case_pallet(ksm: Node, pos: Vector2, pname: String, cargo: String, n: int, beer: String,
		pkg: String, fdate: String) -> void:
	var pal: Pallet = ksm._spawn_pallet_node(pos, pname)
	var data: Dictionary = batch_data(beer)
	var score: float = float(BEERS[beer][6])
	data.merge({ "packaged_date": fdate, "packaging_line": "Starter stock", "package_type": pkg,
		"cases_count": n, "days_since_packaged": 0, "total_score": score,
		"grade": BeerQualityCalculator._grade_from_score(score) }, true)
	pal.set_meta("packaged_beer_data", data)
	pal.load_cargo(cargo, n)
