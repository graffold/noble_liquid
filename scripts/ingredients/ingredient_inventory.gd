# ingredient_inventory.gd — Autoload singleton. Add as "IngredientInventory"
extends Node

signal inventory_changed

# Water (in BBL - US Beer Barrels, 1 BBL = 31 gallons)
var water_bbl: float = 9999.0

# Farm output awaiting processing. RAW grain must be malted at the malt house
# before it can be brewed; WET hop cones must be pelletized (or wet-hopped in
# season). Keyed by crop/variety, e.g. raw_grain_lbs["barley"], wet_hops_oz["citra"].
var raw_grain_lbs: Dictionary = {}
var wet_hops_oz: Dictionary   = {}

# Farm-grown FINISHED malt (malted at the player's own malt house), kept SEPARATE
# from purchased malt so the brewer can choose which to use when weighing a
# recipe. Keyed by the SAME inventory_var as the purchased malt, e.g.
# farm_malt_lbs["two_row_lbs"]. Silos (SiloManager) are also farm malt.
var farm_malt_lbs: Dictionary = {}

# Quality (0–100) of the home-grown stock, aggregated as a lbs-weighted average.
# raw_grain_quality is set at harvest (how well it was grown); farm_malt_quality
# is set at the malt house (grow quality blended with malt-house quality).
var raw_grain_quality: Dictionary = {}
var farm_malt_quality: Dictionary = {}

# Farm malt broken out by STAR tier (like raw grain), so you can pick the 4★ bags
# vs the 3★ bags when weighing. farm_malt_bands["two_row_lbs"] = { "4": 140.0 }.
var farm_malt_bands: Dictionary = {}

# BOUGHT malt that isn't 3★ (MaltSupplyState: Clonewood 2★ / rough 1★ sacks,
# Copper Kiln 4★), by star, so the weigh station can offer each grade as its own
# source. 3★ Riverbend malt is the plain purchased stock (the vars below).
# bought_malt_bands["two_row_lbs"] = { "4": 200.0, "2": 150.0 }.
var bought_malt_bands: Dictionary = {}

# Raw grain broken out by STAR tier so the player sees the harvest spread, e.g.
# raw_grain_bands["barley"] = { 4: 200.0, 3: 300.0, 2: 100.0 }. Total per crop
# still lives in raw_grain_lbs; this is the visible distribution.
var raw_grain_bands: Dictionary = {}

# Grains — Base Malts (lbs)
var two_row_lbs: float         = 500.0
var winter_two_row_lbs: float  = 0.0   # high-protein winter barley (from the farm)
var pale_malt_lbs: float       = 200.0
var pilsner_malt_lbs: float    = 200.0
var maris_otter_lbs: float     = 200.0
var vienna_lbs: float          = 100.0
var munich_lbs: float          = 100.0
var munich_dark_lbs: float     = 50.0
var wheat_malt_lbs: float      = 100.0
var rye_malt_lbs: float        = 50.0

# Grains — Crystal / Caramel Malts (lbs)
var c10_lbs: float             = 30.0
var c20_lbs: float             = 30.0
var c40_lbs: float             = 30.0
var crystal_60_lbs: float      = 50.0
var c80_lbs: float             = 30.0
var c120_lbs: float            = 20.0

# Grains — Roasted Malts (lbs)
var chocolate_malt_lbs: float  = 20.0
var black_patent_lbs: float    = 10.0
var roasted_barley_lbs: float  = 30.0
var carafa_i_lbs: float        = 10.0
var carafa_ii_lbs: float       = 10.0
var carafa_iii_lbs: float      = 10.0

# Grains — Specialty Malts (lbs)
var victory_lbs: float         = 30.0
var biscuit_lbs: float         = 30.0
var aromatic_lbs: float        = 20.0
var honey_malt_lbs: float      = 20.0
var melanoidin_lbs: float      = 20.0
var special_b_lbs: float       = 15.0
var carapils_lbs: float        = 30.0
var malted_oats_lbs: float     = 50.0   # bought stock; also from the malt house
var oats_lbs: float            = 50.0   # "Flaked Oats" (bought; also flaking line)
var flaked_wheat_lbs: float    = 50.0   # bought stock; also from the flaking line
var flaked_corn_lbs: float     = 50.0   # bought stock; also from the flaking line
var rice_lbs: float            = 50.0
var acidulated_malt_lbs: float = 10.0

# Hops — stored in oz internally. Purchased in 11 lb bags (176 oz each).
# Starting stock: popular hops get more bags, specialty hops get 1 bag (176 oz).
# 1 bag = 11 lbs = 176 oz
const HOP_BAG_OZ: float = 176.0   # 11 lbs per bag

# Hops — Citrus / Tropical (oz — 176 oz = 1 bag of 11 lbs)
var amarillo_oz: float       = 176.0
var azacca_oz: float         = 176.0
var belma_oz: float          = 176.0
var cascade_oz: float        = 352.0   # 2 bags — staple hop
var cashmere_oz: float       = 176.0
var centennial_oz: float     = 176.0
var citra_oz: float          = 352.0   # 2 bags — very popular
var el_dorado_oz: float      = 176.0
var galaxy_oz: float         = 176.0
var hbc586_oz: float         = 176.0
var hbc630_oz: float         = 176.0
var huell_melon_oz: float    = 176.0
var idaho7_oz: float         = 176.0
var idaho_gem_oz: float      = 176.0
var lemon_drop_oz: float     = 176.0
var mandarina_oz: float      = 176.0
var mosaic_oz: float         = 352.0   # 2 bags — very popular
var motueka_oz: float        = 176.0
var nelson_oz: float         = 176.0
var riwaka_oz: float         = 176.0
var sabro_oz: float          = 176.0
var strata_oz: float         = 176.0
var vista_oz: float          = 176.0

# Hops — Noble / Noble-adjacent (oz — 176 oz = 1 bag of 11 lbs)
var crystal_oz: float        = 176.0
var hallertau_oz: float      = 176.0
var hersbrucker_oz: float    = 176.0
var liberty_oz: float        = 176.0
var mthood_oz: float         = 176.0
var saaz_oz: float           = 176.0
var spalt_oz: float          = 176.0
var sterling_oz: float       = 176.0
var tettnang_oz: float       = 176.0
var tradition_oz: float      = 176.0
var ultra_oz: float          = 176.0
var vanguard_oz: float       = 176.0

# Hops — English / Earthy (oz — 176 oz = 1 bag of 11 lbs)
var ekg_oz: float            = 176.0
var fuggle_oz: float         = 176.0
var styrian_oz: float        = 176.0
var willamette_oz: float     = 176.0

# Hops — Bittering (oz — 176 oz = 1 bag of 11 lbs)
var cluster_oz: float        = 176.0
var magnum_oz: float         = 176.0
var nb_oz: float             = 176.0
var perle_oz: float          = 176.0

# Hops — Dank / Resin / Pine (oz — 176 oz = 1 bag of 11 lbs)
var apollo_oz: float         = 176.0
var bravo_oz: float          = 176.0
var chinook_oz: float        = 352.0   # 2 bags — popular
var comet_oz: float          = 176.0
var ctz_oz: float            = 176.0
var ekuanot_oz: float        = 176.0
var galena_oz: float         = 176.0
var nugget_oz: float         = 176.0
var simcoe_oz: float         = 352.0   # 2 bags — popular
var summit_oz: float         = 176.0
var warrior_oz: float        = 176.0

# Yeast (packets) — variable names match YeastDatabase.inventory_var
var pacific_hop_packets: int    = 10  # Pacific Hoppy (clean American ale)
var copper_ridge_packets: int   = 5   # Copper Ridge (malty ale)
var pub_classic_packets: int    = 5   # Pub Classic (English ale)
var fogbreak_packets: int       = 5   # Fogbreak (NEIPA / hazy)
var old_country_packets: int    = 5   # Old Country Lager
var bavarian_wheat_packets: int = 5   # Bavarian Wheat (hefe)
var abbey_gold_packets: int     = 5   # Abbey Gold (Belgian)
var turbo_packets: int          = 5   # Turbo (clean, high gravity, ferments plain sugar)

# Adjuncts
var lactose_lbs: float    = 10.0
var honey_lbs: float      = 5.0
var coriander_oz: float   = 8.0
var orange_peel_oz: float = 8.0
var vanilla_oz: float     = 4.0
var lactic_acid_oz: float = 0.0   # 88% lactic acid, fl oz — boil kettle (SourBeer)
var dextrose_lbs: float   = 0.0        # corn sugar — hard seltzer (Seltzer)
var yeast_nutrient_oz: float = 0.0     # …and what keeps its yeast alive
var extract_alcohol_oz: float = 0.0    # food-grade alcohol, fl oz — flavor extracts (FlavorSupplyState)

# Brewing Additives (enzymes in oz + kettle finings in tablets). Catalog + effects
# live in EnzymeDatabase; these are just the stock jars. inv_var names must match
# EnzymeDatabase entries.
var diacetyl_gone_oz: float    = 0.0   # Diacetyl-Gone (ALDC enzyme) — knockout
var lauter_fast_oz: float      = 0.0   # Lauter-Fast (β-glucanase) — mash
var extra_extract_oz: float    = 0.0   # Extra-Extract (glucoamylase) — mash
var flock_hard_tablets: float  = 0.0   # Flock-Hard (kettle fining, tablets) — whirlpool
var filter_eazy_oz: float      = 0.0   # Filter-Eazy (β-glucanase) — fermentor
var thin_it_oz: float          = 0.0   # Thin-It (α-amylase) — mash
var chill_guard_oz: float      = 0.0   # Chill-Guard (protease) — fermentor
var fresh_lock_oz: float       = 0.0   # Fresh-Lock (glucose oxidase) — bright tank

func has_ingredient(ingredient_name: String, amount: float) -> bool:
	return get(ingredient_name + "_lbs") >= amount if ingredient_name.ends_with("_lbs") \
		else get(ingredient_name + "_oz") >= amount if ingredient_name.ends_with("_oz") \
		else false

func consume(ingredient_var: String, amount: float) -> bool:
	var current = get(ingredient_var)
	if current == null or current < amount:
		return false
	set(ingredient_var, current - amount)
	inventory_changed.emit()
	return true

func restock(ingredient_var: String, amount: float) -> void:
	var current = get(ingredient_var)
	if current != null:
		set(ingredient_var, current + amount)
		inventory_changed.emit()

## Add raw (unmalted) grain from the farm, keyed by crop ("barley", "wheat"…).
## `quality` (0–100) is how well it was grown; it's pooled as a weighted average.
func add_raw_grain(crop_key: String, lbs: float, quality: float = MaltQuality.PURCHASED) -> void:
	var had := float(raw_grain_lbs.get(crop_key, 0.0))
	raw_grain_quality[crop_key] = MaltQuality.blend(
		float(raw_grain_quality.get(crop_key, quality)), had, quality, lbs)
	raw_grain_lbs[crop_key] = had + lbs
	# Bin into a star band so the harvest spread is visible. String keys ("1".."5")
	# because the save file is JSON (int dict keys would come back as strings).
	var sk := str(MaltQuality.star_count(quality))
	var b: Dictionary = raw_grain_bands.get(crop_key, {})
	b[sk] = float(b.get(sk, 0.0)) + lbs
	raw_grain_bands[crop_key] = b
	inventory_changed.emit()

func raw_grain_quality_of(crop_key: String) -> float:
	return float(raw_grain_quality.get(crop_key, MaltQuality.PURCHASED))

## Star bands for a crop: { star(1-5): lbs }.
func raw_grain_band(crop_key: String) -> Dictionary:
	return raw_grain_bands.get(crop_key, {})

## Lbs of one specific star band of a raw crop.
func raw_grain_band_lbs(crop_key: String, star: int) -> float:
	return float((raw_grain_bands.get(crop_key, {}) as Dictionary).get(str(star), 0.0))

## Pull from ONE star band (malting a chosen grade). Returns false if it's short.
func consume_raw_grain_band(crop_key: String, star: int, lbs: float) -> bool:
	var b: Dictionary = raw_grain_bands.get(crop_key, {})
	var sk := str(star)
	var have := float(b.get(sk, 0.0))
	if have < lbs:
		return false
	b[sk] = have - lbs
	raw_grain_bands[crop_key] = b
	raw_grain_lbs[crop_key] = maxf(0.0, float(raw_grain_lbs.get(crop_key, 0.0)) - lbs)
	inventory_changed.emit()
	return true

# ── Hop stocks: wet cones (by star band) + home-processed hops (by form + star) ──
# Wet cones and home hops carry a QUALITY star (from the hop harvest) so you can
# pick which grade to process / brew, exactly like malt. Home hops use a packed
# "form|star" grade key ("pellet|4", "whole_cone|3"). Purchased hops (the *_oz
# vars) are all T90 pellets.
var home_hops: Dictionary = {}       # hop_var -> { "form|star" -> oz }
# BOUGHT hops off the 3★ standard (HopSupplyState: Back-Shelf 2★ last year's
# crop, Lupulin Reserve 4★ fresh), by star — the weigh station offers each as
# its own source. 3★ Greenbine hops are the plain purchased stock (the vars).
var bought_hop_bands: Dictionary = {} # hop_var -> { "star" -> oz }
var wet_hops_bands: Dictionary = {}  # variety -> { star -> oz }
var hop_extract: Dictionary = {}     # hop_var -> { "oz": lbs, "aa": % } (CO₂ extract)

const WET_SHELF_DAYS: int        = 7
const WHOLE_CONE_SHELF_DAYS: int = 60
const PELLET_SHELF_DAYS: int     = 180
var wet_hops_day: Dictionary  = {}   # variety -> avg day added
var home_hops_day: Dictionary = {}   # hop_var -> { grade_key -> avg day added }

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

static func _blend_day(old_day: float, old_amt: float, new_day: float, new_amt: float) -> float:
	var tot := old_amt + new_amt
	return new_day if tot <= 0.0 else (old_day * old_amt + new_day * new_amt) / tot

static func _hop_name(hop_var: String) -> String:
	for h in HopDatabase.all_hops():
		if h.inventory_var == hop_var:
			return String(h.display_name)
	return String(hop_var).replace("_oz", "").capitalize()

# ── Grade-key helpers (form + star packed into one string) ──
static func grade_key(form: String, star: int) -> String:
	return "%s|%d" % [form, star]

static func grade_form(key: String) -> String:
	return String(key.split("|")[0])

static func grade_star(key: String) -> int:
	var parts := key.split("|")
	return int(parts[1]) if parts.size() > 1 else 3

# ── Wet cones ──
## Add wet hop cones. `quality` (0–100) is the harvest grade → star band.
func add_wet_hops(variety_key: String, oz: float, quality: float = MaltQuality.PURCHASED) -> void:
	var had := float(wet_hops_oz.get(variety_key, 0.0))
	var t := float(_today())
	wet_hops_day[variety_key] = _blend_day(float(wet_hops_day.get(variety_key, t)), had, t, oz)
	wet_hops_oz[variety_key] = had + oz
	var sk := str(MaltQuality.star_count(quality))
	var b: Dictionary = wet_hops_bands.get(variety_key, {})
	b[sk] = float(b.get(sk, 0.0)) + oz
	wet_hops_bands[variety_key] = b
	inventory_changed.emit()

func wet_hops(variety_key: String) -> float:
	return float(wet_hops_oz.get(variety_key, 0.0))

func wet_hops_band(variety_key: String) -> Dictionary:
	return wet_hops_bands.get(variety_key, {})

func wet_hops_band_oz(variety_key: String, star: int) -> float:
	return float((wet_hops_bands.get(variety_key, {}) as Dictionary).get(str(star), 0.0))

## Pull wet cones from ONE star band (the pelletizer processes a chosen grade).
func consume_wet_hops_band(variety_key: String, star: int, oz: float) -> bool:
	var b: Dictionary = wet_hops_bands.get(variety_key, {})
	var sk := str(star)
	var have := float(b.get(sk, 0.0))
	if have < oz:
		return false
	b[sk] = have - oz
	wet_hops_bands[variety_key] = b
	wet_hops_oz[variety_key] = maxf(0.0, float(wet_hops_oz.get(variety_key, 0.0)) - oz)
	inventory_changed.emit()
	return true

func consume_wet_hops(variety_key: String, oz: float) -> bool:
	var have := float(wet_hops_oz.get(variety_key, 0.0))
	if have < oz:
		return false
	wet_hops_oz[variety_key] = have - oz
	var b: Dictionary = wet_hops_bands.get(variety_key, {})
	var remaining := oz
	for star in [1, 2, 3, 4, 5]:
		if remaining <= 0.0:
			break
		var sk := str(star)
		var bl := float(b.get(sk, 0.0))
		var take := minf(bl, remaining)
		if take > 0.0:
			b[sk] = bl - take
			remaining -= take
	wet_hops_bands[variety_key] = b
	inventory_changed.emit()
	return true

# ── Home-processed hops (form + star) ──
func add_home_hops(hop_var: String, form: String, star: int, oz: float) -> void:
	var gk := grade_key(form, star)
	var f: Dictionary = home_hops.get(hop_var, {})
	var had := float(f.get(gk, 0.0))
	f[gk] = had + oz
	home_hops[hop_var] = f
	var d: Dictionary = home_hops_day.get(hop_var, {})
	d[gk] = _blend_day(float(d.get(gk, float(_today()))), had, float(_today()), oz)
	home_hops_day[hop_var] = d
	inventory_changed.emit()

func home_hops_grades(hop_var: String) -> Dictionary:
	return home_hops.get(hop_var, {})

func home_hops_oz(hop_var: String, form: String, star: int) -> float:
	return float((home_hops.get(hop_var, {}) as Dictionary).get(grade_key(form, star), 0.0))

func consume_home_hops(hop_var: String, form: String, star: int, oz: float) -> bool:
	var gk := grade_key(form, star)
	var f: Dictionary = home_hops.get(hop_var, {})
	var have := float(f.get(gk, 0.0))
	if have < oz:
		return false
	f[gk] = have - oz
	home_hops[hop_var] = f
	inventory_changed.emit()
	return true

## ── Hop extract (CO₂ extraction — high-AA concentrate, packaged in CANS) ──
## hop_extract[hop_var] = { "aa": %, "cans": {"1":n,"2":n,…}, "open_oz": loose/resealed oz }.
## Fresh extract lands LOOSE (open_oz); the player packages it into sealed cans. Brewing
## draws loose first, then opens sealed cans — a PARTIAL open loses EXTRACT_CLING of the
## can's leftover to residue on the can + spoon (rewards matching can size to the need).
const EXTRACT_CAN_SIZES: Array = [1, 2, 4, 8, 16]
const EXTRACT_CLING: float = 0.10   # 10% of the leftover clings + is lost on a partial open

# Three pools per variety: raw_oz (fresh, UNCANNED — must be packaged, NOT brewable),
# cans (sealed, brewable), open_oz (a resealed opened can — brewable, no new cling).
func _extract_entry(hop_var: String) -> Dictionary:
	var e: Dictionary = hop_extract.get(hop_var, {})
	if e.has("oz") and not e.has("raw_oz"):   # migrate legacy {oz, aa}
		e["raw_oz"] = float(e.get("oz", 0.0))
		e.erase("oz")
	if not e.has("cans"):    e["cans"] = {}
	if not e.has("raw_oz"):  e["raw_oz"] = 0.0
	if not e.has("open_oz"): e["open_oz"] = 0.0
	if not e.has("aa"):      e["aa"] = 0.0
	return e

func add_hop_extract(hop_var: String, oz: float, aa: float) -> void:
	if oz <= 0.0:
		return
	var e := _extract_entry(hop_var)
	var had := extract_total_oz(hop_var)
	var total := had + oz
	e["aa"] = ((float(e["aa"]) * had) + (aa * oz)) / total if total > 0.0 else aa
	e["raw_oz"] = float(e["raw_oz"]) + oz    # fresh extract is UNCANNED — package it first
	hop_extract[hop_var] = e
	inventory_changed.emit()

func _cans_oz(e: Dictionary) -> float:
	var t := 0.0
	var cans: Dictionary = e["cans"]
	for k in cans.keys():
		t += float(String(k).to_int()) * float(cans[k])
	return t

## Everything on hand (raw + cans + open) — for display.
func extract_total_oz(hop_var: String) -> float:
	var e := _extract_entry(hop_var)
	return float(e["raw_oz"]) + float(e["open_oz"]) + _cans_oz(e)

## Only what you can brew with (cans + resealed leftovers — NOT raw/uncanned).
func extract_brewable_oz(hop_var: String) -> float:
	var e := _extract_entry(hop_var)
	return float(e["open_oz"]) + _cans_oz(e)

func hop_extract_oz(hop_var: String) -> float:
	return extract_brewable_oz(hop_var)   # weigh-out uses brewable only

func hop_extract_aa(hop_var: String) -> float:
	return float(_extract_entry(hop_var)["aa"])

func extract_raw_oz(hop_var: String) -> float:
	return float(_extract_entry(hop_var)["raw_oz"])

func extract_open_oz(hop_var: String) -> float:
	return float(_extract_entry(hop_var)["open_oz"])

func extract_cans(hop_var: String) -> Dictionary:
	return _extract_entry(hop_var)["cans"]

## Package RAW (uncanned) extract into up to `count` cans of `size` oz. Returns cans made.
func package_extract_cans(hop_var: String, size: int, count: int) -> int:
	var e := _extract_entry(hop_var)
	var raw_oz := float(e["raw_oz"])
	var can_make := int(floor(raw_oz / float(size)))
	var made: int = min(count, can_make)
	if made <= 0:
		return 0
	e["raw_oz"] = raw_oz - float(made * size)
	var cans: Dictionary = e["cans"]
	var k := str(size)
	cans[k] = int(cans.get(k, 0)) + made
	e["cans"] = cans
	hop_extract[hop_var] = e
	inventory_changed.emit()
	return made

## Draw `need` oz for brewing: loose first, then whole cans that fit (no cling), then
## a partial open (loses EXTRACT_CLING of that can's leftover). Returns true if fully met.
func consume_hop_extract(hop_var: String, need: float) -> bool:
	if need <= 0.0:
		return true
	var e := _extract_entry(hop_var)
	var open_oz := float(e["open_oz"])
	var cans: Dictionary = e["cans"]
	var remaining := need
	# 1. loose / already-open extract — no new cling
	var take := minf(open_oz, remaining)
	open_oz -= take
	remaining -= take
	# 2. open sealed cans
	var guard := 0
	while remaining > 0.001 and guard < 200:
		guard += 1
		var opened := false
		for s in [16, 8, 4, 2, 1]:        # whole can that fits → no cling
			var k := str(s)
			if int(cans.get(k, 0)) > 0 and float(s) <= remaining + 0.001:
				cans[k] = int(cans[k]) - 1
				remaining -= float(s)
				opened = true
				break
		if opened:
			continue
		var partial := false               # else open the smallest can, partial use + cling
		for s in [1, 2, 4, 8, 16]:
			var k := str(s)
			if int(cans.get(k, 0)) > 0:
				cans[k] = int(cans[k]) - 1
				var leftover := float(s) - remaining
				open_oz += maxf(0.0, leftover - leftover * EXTRACT_CLING)
				remaining = 0.0
				partial = true
				break
		if not partial:
			break                          # out of cans
	e["open_oz"] = open_oz
	e["cans"] = cans
	hop_extract[hop_var] = e
	inventory_changed.emit()
	return remaining <= 0.001

## Spoil any hops past their shelf life (run on the day roll). Returns [{name, oz, kind}].
func spoil_hops() -> Array:
	var today := _today()
	var spoiled: Array = []
	for v in wet_hops_oz.keys():
		var oz := float(wet_hops_oz[v])
		if oz <= 0.0:
			continue
		if today - int(float(wet_hops_day.get(v, today))) >= WET_SHELF_DAYS:
			spoiled.append({ "name": _hop_name(v), "oz": oz, "kind": "wet cones" })
			wet_hops_oz[v] = 0.0
			wet_hops_bands.erase(v)
			wet_hops_day.erase(v)
	for hv in home_hops.keys():
		var f: Dictionary = home_hops[hv]
		var d: Dictionary = home_hops_day.get(hv, {})
		for gk in f.keys():
			var oz := float(f[gk])
			if oz <= 0.0:
				continue
			var shelf := WHOLE_CONE_SHELF_DAYS if grade_form(gk) == "whole_cone" else PELLET_SHELF_DAYS
			if today - int(float(d.get(gk, today))) >= shelf:
				spoiled.append({ "name": "%s (%s %d★)" % [_hop_name(hv), grade_form(gk), grade_star(gk)], "oz": oz, "kind": "dried hops" })
				f[gk] = 0.0
				d.erase(gk)
		home_hops[hv] = f
		home_hops_day[hv] = d
	if not spoiled.is_empty():
		inventory_changed.emit()
	return spoiled

## Pounds of a given RAW (unmalted) farm grain currently on hand.
func raw_grain(crop_key: String) -> float:
	return float(raw_grain_lbs.get(crop_key, 0.0))

## Pull raw grain for processing at the malt house. Returns false if short.
func consume_raw_grain(crop_key: String, lbs: float) -> bool:
	var have := float(raw_grain_lbs.get(crop_key, 0.0))
	if have < lbs:
		return false
	raw_grain_lbs[crop_key] = have - lbs
	# Draw down the star bands lowest-first (bulk-malt your worst grain).
	var b: Dictionary = raw_grain_bands.get(crop_key, {})
	var remaining := lbs
	for star in [1, 2, 3, 4, 5]:
		if remaining <= 0.0:
			break
		var sk := str(star)
		var bl := float(b.get(sk, 0.0))
		var take := minf(bl, remaining)
		if take > 0.0:
			b[sk] = bl - take
			remaining -= take
	raw_grain_bands[crop_key] = b
	inventory_changed.emit()
	return true

## ── Farm-grown finished malt (separate from purchased malt) ──
## `quality` (0–100) is the finished malt quality; pooled as a weighted average.
func add_farm_malt(malt_var: String, lbs: float, quality: float = MaltQuality.PURCHASED) -> void:
	var had := float(farm_malt_lbs.get(malt_var, 0.0))
	farm_malt_quality[malt_var] = MaltQuality.blend(
		float(farm_malt_quality.get(malt_var, quality)), had, quality, lbs)
	farm_malt_lbs[malt_var] = had + lbs
	# Bin into a star band (JSON-safe string keys) so grades stay pickable.
	var sk := str(MaltQuality.star_count(quality))
	var b: Dictionary = farm_malt_bands.get(malt_var, {})
	b[sk] = float(b.get(sk, 0.0)) + lbs
	farm_malt_bands[malt_var] = b
	inventory_changed.emit()

func farm_malt(malt_var: String) -> float:
	return float(farm_malt_lbs.get(malt_var, 0.0))

func farm_malt_quality_of(malt_var: String) -> float:
	return float(farm_malt_quality.get(malt_var, MaltQuality.PURCHASED))

## Star bands of farm malt: { star(1-5): lbs }.
func farm_malt_band(malt_var: String) -> Dictionary:
	return farm_malt_bands.get(malt_var, {})

func farm_malt_band_lbs(malt_var: String, star: int) -> float:
	return float((farm_malt_bands.get(malt_var, {}) as Dictionary).get(str(star), 0.0))

## Consume farm malt from ONE star band. Returns false if that band is short.
func consume_farm_malt_band(malt_var: String, star: int, lbs: float) -> bool:
	var b: Dictionary = farm_malt_bands.get(malt_var, {})
	var sk := str(star)
	var have := float(b.get(sk, 0.0))
	if have < lbs:
		return false
	b[sk] = have - lbs
	farm_malt_bands[malt_var] = b
	farm_malt_lbs[malt_var] = maxf(0.0, float(farm_malt_lbs.get(malt_var, 0.0)) - lbs)
	inventory_changed.emit()
	return true

## ── One hop SOURCE, as the weigh station names it ──
## kind "purchased" (Greenbine 3★ = the plain var) · "supplier" (bought_hop_bands,
## by star) · "home" (home_hops, by form + star). Used when a weighed dry-hop lot
## is pulled from stock at the fermentor.
func hop_source_oz(hop_var: String, kind: String, form: String, star: int) -> float:
	match kind:
		"supplier":
			return float(bought_hop_band(hop_var).get(str(star), 0.0))
		"home":
			return home_hops_oz(hop_var, form, star)
	var v = get(hop_var)
	return float(v) if v != null else 0.0

## Take up to `oz` from one hop source. Returns the oz actually taken (less if short).
func take_hop_source(hop_var: String, kind: String, form: String, star: int, oz: float) -> float:
	var taken: float = minf(oz, hop_source_oz(hop_var, kind, form, star))
	if taken <= 0.0:
		return 0.0
	match kind:
		"supplier":
			consume_bought_hop_band(hop_var, star, taken)
		"home":
			consume_home_hops(hop_var, form, star, taken)
		_:
			consume(hop_var, taken)
	return taken

## ── Bought hops off the 3★ standard (HopSupplyState suppliers) ──
func add_bought_hops(hop_var: String, oz: float, star: int) -> void:
	var b: Dictionary = bought_hop_bands.get(hop_var, {})
	var sk := str(star)
	b[sk] = float(b.get(sk, 0.0)) + oz
	bought_hop_bands[hop_var] = b
	inventory_changed.emit()

## Star bands of bought hops: { "star": oz }.
func bought_hop_band(hop_var: String) -> Dictionary:
	return bought_hop_bands.get(hop_var, {})

## Consume bought hops from ONE star band. Returns false if that band is short.
func consume_bought_hop_band(hop_var: String, star: int, oz: float) -> bool:
	var b: Dictionary = bought_hop_bands.get(hop_var, {})
	var sk := str(star)
	var have := float(b.get(sk, 0.0))
	if have < oz - 0.01:
		return false
	b[sk] = maxf(0.0, have - oz)
	bought_hop_bands[hop_var] = b
	inventory_changed.emit()
	return true

## ── Bought malt off the 3★ standard (MaltSupplyState suppliers) ──
func add_bought_malt(malt_var: String, lbs: float, star: int) -> void:
	var b: Dictionary = bought_malt_bands.get(malt_var, {})
	var sk := str(star)
	b[sk] = float(b.get(sk, 0.0)) + lbs
	bought_malt_bands[malt_var] = b
	inventory_changed.emit()

## Star bands of bought malt: { "star": lbs }.
func bought_malt_band(malt_var: String) -> Dictionary:
	return bought_malt_bands.get(malt_var, {})

## Consume bought malt from ONE star band. Returns false if that band is short.
func consume_bought_malt_band(malt_var: String, star: int, lbs: float) -> bool:
	var b: Dictionary = bought_malt_bands.get(malt_var, {})
	var sk := str(star)
	var have := float(b.get(sk, 0.0))
	if have < lbs - 0.01:
		return false
	b[sk] = maxf(0.0, have - lbs)
	bought_malt_bands[malt_var] = b
	inventory_changed.emit()
	return true

func consume_farm_malt(malt_var: String, lbs: float) -> bool:
	var have := float(farm_malt_lbs.get(malt_var, 0.0))
	if have < lbs:
		return false
	farm_malt_lbs[malt_var] = have - lbs
	inventory_changed.emit()
	return true

# ─── Save / Load ────────────────────────────────────────────────────────────
# List of every ingredient variable name so we can loop over them.
const _SAVE_VARS: Array[String] = [
	"water_bbl",
	# Farm output awaiting processing + farm-grown finished malt (+ quality)
	"raw_grain_lbs","wet_hops_oz","wet_hops_bands","farm_malt_lbs","home_hops",
	"wet_hops_day","home_hops_day","hop_extract",
	"raw_grain_quality","farm_malt_quality","raw_grain_bands","farm_malt_bands",
	"bought_malt_bands","bought_hop_bands",
	# Base malts
	"two_row_lbs","winter_two_row_lbs","pale_malt_lbs","pilsner_malt_lbs","maris_otter_lbs",
	"vienna_lbs","munich_lbs","munich_dark_lbs","wheat_malt_lbs","rye_malt_lbs",
	# Crystal
	"c10_lbs","c20_lbs","c40_lbs","crystal_60_lbs","c80_lbs","c120_lbs",
	# Roasted
	"chocolate_malt_lbs","black_patent_lbs","roasted_barley_lbs",
	"carafa_i_lbs","carafa_ii_lbs","carafa_iii_lbs",
	# Specialty
	"victory_lbs","biscuit_lbs","aromatic_lbs","honey_malt_lbs","melanoidin_lbs",
	"special_b_lbs","carapils_lbs","malted_oats_lbs","oats_lbs","flaked_wheat_lbs","flaked_corn_lbs","rice_lbs","acidulated_malt_lbs",
	# Hops (alphabetical)
	"amarillo_oz","apollo_oz","azacca_oz","belma_oz","bravo_oz",
	"cascade_oz","cashmere_oz","centennial_oz","chinook_oz","citra_oz",
	"cluster_oz","comet_oz","crystal_oz","ctz_oz",
	"ekg_oz","ekuanot_oz","el_dorado_oz",
	"fuggle_oz","galena_oz","galaxy_oz",
	"hallertau_oz","hbc586_oz","hbc630_oz","hersbrucker_oz","huell_melon_oz",
	"idaho7_oz","idaho_gem_oz",
	"lemon_drop_oz","liberty_oz",
	"magnum_oz","mandarina_oz","mosaic_oz","motueka_oz","mthood_oz",
	"nb_oz","nelson_oz","nugget_oz",
	"perle_oz","riwaka_oz",
	"saaz_oz","sabro_oz","simcoe_oz","spalt_oz","sterling_oz","strata_oz","summit_oz","styrian_oz",
	"tettnang_oz","tradition_oz","ultra_oz","vanguard_oz","vista_oz",
	"warrior_oz","willamette_oz",
	# Yeast
	"pacific_hop_packets","copper_ridge_packets","pub_classic_packets",
	"fogbreak_packets","old_country_packets","bavarian_wheat_packets","abbey_gold_packets","turbo_packets",
	# Adjuncts
	"lactose_lbs","honey_lbs","coriander_oz","orange_peel_oz","vanilla_oz","lactic_acid_oz",
	"dextrose_lbs","yeast_nutrient_oz","extract_alcohol_oz",
	# Brewing additives (enzymes + finings)
	"diacetyl_gone_oz","lauter_fast_oz","extra_extract_oz","flock_hard_tablets","filter_eazy_oz",
	"thin_it_oz","chill_guard_oz","fresh_lock_oz",
]

func get_save_data() -> Dictionary:
	var data: Dictionary = {}
	for v in _SAVE_VARS:
		data[v] = get(v)
	return data

func load_save_data(data: Dictionary) -> void:
	for v in _SAVE_VARS:
		if data.has(v):
			set(v, data[v])
	inventory_changed.emit()
