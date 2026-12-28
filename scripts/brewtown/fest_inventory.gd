# fest_inventory.gd — every beer the brewery currently holds, across areas.
# The Fest / Cup entry picker reads this so a beer in a BBT, keg, cold box,
# cellar fermentor, or packaged inventory still shows up even when the player
# is standing in another room (or the brewery scene is unloaded).
class_name FestInventory
extends RefCounted

const AREAS := ["bbt", "keg", "cold_box", "cellar", "packaged"]

## Dedupes by brand, keeping the best quality and the union of areas.
## `sources` is { area: [{brand, style, quality}, ...] }.
static func aggregate(sources: Dictionary) -> Array:
	var by_brand := {}
	var order: Array = []
	for area in sources:
		var rows = sources[area]
		if not (rows is Array):
			continue
		for row in rows:
			if not (row is Dictionary):
				continue
			var brand := str(row.get("brand", "")).strip_edges()
			if brand == "":
				continue
			var quality := float(row.get("quality", 0.0))
			var style := str(row.get("style", ""))
			if not by_brand.has(brand):
				by_brand[brand] = {
					"brand": brand,
					"style": style,
					"quality": quality,
					"areas": [str(area)],
				}
				_carry(row, by_brand[brand])
				order.append(brand)
			else:
				var cur: Dictionary = by_brand[brand]
				if not str(area) in cur["areas"]:
					(cur["areas"] as Array).append(str(area))
				if quality > float(cur["quality"]):
					cur["quality"] = quality
					_carry(row, cur)
					if style != "":
						cur["style"] = style
	var out: Array = []
	for b in order:
		out.append(by_brand[b])
	out.sort_custom(func(a, c): return float(a["quality"]) > float(c["quality"]))
	return out

static func _carry(from: Dictionary, to: Dictionary) -> void:
	for k in EXTRAS:
		to.erase(k)
		if from.has(k):
			to[k] = from[k]

## Judges taste with their own palate, so a row's `quality` is the judges' score and `crowd` is
## what drinkers think. Also what a judge can pick out of this batch: its water, salts and flaws,
## and what would help a sour most ("wood:high", SourFinish).
static func _row(row: Dictionary, bd) -> Dictionary:
	row["crowd"] = row["quality"]
	if bd is Dictionary:
		row["quality"] = judged(float(row["quality"]), bd)
		row.merge(batch_info(bd))
	return row

## Judges taste with their own palate: a stored score as a judge would give it.
static func judged(score: float, bd: Dictionary) -> float:
	if score <= 0.0:
		return score      # unscored
	return clampf(score + float(bd.get("judge_gap", float(bd.get("judge_flavor_adj", 0.0)) - float(bd.get("flavor_adj", 0.0)))), 0.0, 100.0)

static func batch_info(bd: Dictionary) -> Dictionary:
	var off := SourFinish.worst(SourFinish.check(bd))
	return {"sour": "" if off.is_empty() else "%s:%s" % [off["key"], off["say"]], "water": str(bd.get("water", "city")), "water_ppm": float(bd.get("water_ppm", -1.0)), "salts": BrewSalts.doses(bd.get("salts", {})).duplicate(), "age": str(bd.get("age_state", "")),
		"flaws": {"diacetyl": float(bd.get("diacetyl_at_transfer", 0.0)), "acetaldehyde": float(bd.get("acetaldehyde_at_transfer", 0.0)),
			"dms": float(bd.get("dms_level", 0.0))}}

const EXTRAS := ["crowd", "water", "water_ppm", "salts", "flaws", "age", "sour"]       # these stay with the batch they came from

## Live brewery nodes + saved snapshot + packaged inventory, all areas.
static func collect(tree: SceneTree) -> Array:
	if tree == null:
		return []
	var sources := {
		"bbt": [],
		"keg": [],
		"cold_box": [],
		"cellar": [],
		"packaged": [],
	}
	_collect_live(tree, sources)
	_collect_saved(tree, sources)
	_collect_packaged_bins(tree, sources)
	return aggregate(sources)

static func _collect_live(tree: SceneTree, sources: Dictionary) -> void:
	for bbt in tree.get_nodes_in_group("bright_tanks"):
		if not is_instance_valid(bbt):
			continue
		if float(bbt.get("pints_remaining") if bbt.get("pints_remaining") != null else 0.0) <= 0.0:
			continue
		var bd = bbt.get("batch_data")
		if not (bd is Dictionary):
			continue
		var brand := str(bd.get("recipe_name", ""))
		if brand == "":
			continue
		var q := 0.0
		if bbt.has_method("get_quality_score"):
			q = float(bbt.get_quality_score())
		elif bbt.get("quality_score") != null:
			q = float(bbt.get("quality_score"))
		sources["bbt"].append(_row({
			"brand": brand,
			"style": str(bd.get("target_style", bd.get("style", ""))),
			"quality": q,
		}, bd))

	for keg in tree.get_nodes_in_group("beer_kegs"):
		if not is_instance_valid(keg):
			continue
		if int(keg.get("state") if keg.get("state") != null else 0) != 2:
			continue
		var bd = keg.get("batch_data")
		if not (bd is Dictionary):
			continue
		var brand := str(bd.get("recipe_name", ""))
		if brand == "":
			continue
		sources["keg"].append(_row({
			"brand": brand,
			"style": str(bd.get("target_style", bd.get("style", ""))),
			"quality": float(keg.get("quality_score") if keg.get("quality_score") != null else 0.0),
		}, bd))

	for pal in tree.get_nodes_in_group("pallets"):
		if not is_instance_valid(pal) or not pal.has_meta("packaged_beer_data"):
			continue
		if int(pal.get("cargo_qty") if pal.get("cargo_qty") != null else 1) <= 0:
			continue
		var pd = pal.get_meta("packaged_beer_data")
		if not (pd is Dictionary):
			continue
		var brand := str(pd.get("recipe_name", ""))
		if brand == "":
			continue
		sources["cold_box"].append(_row({
			"brand": brand,
			"style": str(pd.get("target_style", pd.get("style", ""))),
			"quality": float(pd.get("total_score", 0.0)),
		}, pd))

	for fmt in tree.get_nodes_in_group("fermentor_tanks"):
		if not is_instance_valid(fmt):
			continue
		if float(fmt.get("current_bbl") if fmt.get("current_bbl") != null else 0.0) <= 0.0:
			continue
		var brand := str(fmt.get("recipe_name") if fmt.get("recipe_name") != null else "")
		var bd = fmt.get("batch_data")
		if brand == "" and bd is Dictionary:
			brand = str(bd.get("recipe_name", ""))
		if brand == "":
			continue
		var style := str(fmt.get("target_style") if fmt.get("target_style") != null else "")
		if style == "" and bd is Dictionary:
			style = str(bd.get("target_style", bd.get("style", "")))
		sources["cellar"].append(_row({
			"brand": brand,
			"style": style,
			"quality": _quality_from_batch(bd, brand, style, tree),
		}, bd))

static func _collect_saved(tree: SceneTree, sources: Dictionary) -> void:
	var ss = tree.root.get_node_or_null("SaveSystem")
	if ss == null:
		return
	var cache = ss.get("_pending_scene_data")
	if not (cache is Dictionary):
		return
	# Saved BBTs — beers sitting in bright tanks even if this scene isn't the brewery.
	for d in cache.get("bright_tanks", []):
		if not (d is Dictionary):
			continue
		if float(d.get("pints_remaining", 0.0)) <= 0.0:
			continue
		var bd: Dictionary = d.get("batch_data", {})
		var brand := str(bd.get("recipe_name", ""))
		if brand == "":
			continue
		sources["bbt"].append(_row({
			"brand": brand,
			"style": str(bd.get("target_style", bd.get("style", ""))),
			"quality": float(d.get("quality_score", bd.get("beer_quality", 0.0))),
		}, bd))
	for d in cache.get("beer_kegs", []):
		if not (d is Dictionary):
			continue
		if int(d.get("state", 0)) != 2:
			continue
		var bd: Dictionary = d.get("batch_data", {})
		var brand := str(bd.get("recipe_name", ""))
		if brand == "":
			continue
		sources["keg"].append(_row({
			"brand": brand,
			"style": str(bd.get("target_style", bd.get("style", ""))),
			"quality": float(d.get("quality_score", 0.0)),
		}, bd))
	for d in cache.get("pallets", []):
		if not (d is Dictionary) or not d.has("packaged_beer_data"):
			continue
		if int(d.get("cargo_qty", 1)) <= 0:
			continue
		var pd: Dictionary = d["packaged_beer_data"]
		var brand := str(pd.get("recipe_name", ""))
		if brand == "":
			continue
		sources["cold_box"].append(_row({
			"brand": brand,
			"style": str(pd.get("target_style", pd.get("style", ""))),
			"quality": float(pd.get("total_score", 0.0)),
		}, pd))
	for d in cache.get("fermentor_tanks", []):
		if not (d is Dictionary):
			continue
		if float(d.get("current_bbl", 0.0)) <= 0.0:
			continue
		var bd: Dictionary = d.get("batch_data", {})
		var brand := str(d.get("recipe_name", bd.get("recipe_name", "")))
		if brand == "":
			continue
		var style := str(d.get("target_style", bd.get("target_style", bd.get("style", ""))))
		sources["cellar"].append(_row({
			"brand": brand,
			"style": style,
			"quality": _quality_from_batch(bd, brand, style, tree),
		}, bd))

static func _collect_packaged_bins(tree: SceneTree, sources: Dictionary) -> void:
	var inv = tree.root.get_node_or_null("PackagedBeerInventory")
	if inv == null:
		return
	var bins: Dictionary = inv.get("bins") if inv.get("bins") is Dictionary else {}
	for recipe in bins:
		var counts = bins[recipe]
		if not (counts is Dictionary):
			continue
		var n := 0
		for c in counts:
			n += int(counts[c])
		if n <= 0:
			continue
		var brand := str(recipe)
		sources["packaged"].append({
			"brand": brand,
			"style": _style_from_log(tree, brand),
			"quality": _quality_from_log(tree, brand, ""),
		})

static func _quality_from_batch(bd, brand: String, style: String, tree: SceneTree) -> float:
	if bd is Dictionary:
		var q := float(bd.get("beer_quality", bd.get("total_score", bd.get("quality", 0.0))))
		if q > 0.0:
			return q
	return _quality_from_log(tree, brand, style)

static func _quality_from_log(tree: SceneTree, brand: String, style: String) -> float:
	var bl = tree.root.get_node_or_null("BrewLog")
	if bl == null:
		return 0.0
	var best := 0.0
	for b in bl.all_brews:
		if str(b.get("beer_name", "")) != brand:
			continue
		if style != "" and str(b.get("style", "")) != style:
			continue
		best = maxf(best, float(b.get("beer_quality", 0.0)))
	return best

static func _style_from_log(tree: SceneTree, brand: String) -> String:
	var bl = tree.root.get_node_or_null("BrewLog")
	if bl == null:
		return ""
	for i in range(bl.all_brews.size() - 1, -1, -1):
		var b: Dictionary = bl.all_brews[i]
		if str(b.get("beer_name", "")) == brand:
			return str(b.get("style", ""))
	return ""

# ── Entering a beer uses some up ─────────────────────────────────────────────

const ENTRY_PINTS := 24.0       # one case, or this much from a keg or tank

## Take one entry's worth of `brand`: a case first, then a keg, then a tank.
## Works on the loaded brewery, or on its saved snapshot when you're elsewhere.
## Returns where it came from ("" = nothing found).
static func use_up(tree: SceneTree, brand: String) -> String:
	for pal in tree.get_nodes_in_group("pallets"):
		if is_instance_valid(pal) and pal.has_meta("packaged_beer_data") and int(pal.get("cargo_qty")) > 0 \
				and str(pal.get_meta("packaged_beer_data").get("recipe_name", "")) == brand:
			pal.unload_cargo(1)
			return "case"
	for keg in tree.get_nodes_in_group("beer_kegs"):
		if is_instance_valid(keg) and int(keg.get("state")) == 2 and str(keg.batch_data.get("recipe_name", "")) == brand:
			keg.pints_in_keg -= ENTRY_PINTS
			if keg.pints_in_keg <= 0.0:
				keg.empty_keg()
			return "keg"
	for t in tree.get_nodes_in_group("bright_tanks"):
		if is_instance_valid(t) and float(t.pints_remaining) > 0.0 and str(t.batch_data.get("recipe_name", "")) == brand:
			t.pints_remaining = maxf(1.0, t.pints_remaining - ENTRY_PINTS)   # the dregs keep the tank's own emptying steps working
			return "bbt"
	for t in tree.get_nodes_in_group("fermentor_tanks"):
		if is_instance_valid(t) and float(t.current_bbl) > 0.0 and str(t.batch_data.get("recipe_name", t.get("recipe_name"))) == brand:
			t.current_bbl = maxf(0.01, t.current_bbl - ENTRY_PINTS / 248.0)
			return "cellar"
	var ss = tree.root.get_node_or_null("SaveSystem")
	var live := not tree.get_nodes_in_group("brewhouse_manager").is_empty()     # the snapshot is stale while the brewery is loaded
	var cache = ss.get("_pending_scene_data") if ss and not live else null
	if cache is Dictionary:
		for d in cache.get("pallets", []):
			if d is Dictionary and int(d.get("cargo_qty", 0)) > 0 and str((d.get("packaged_beer_data", {}) as Dictionary).get("recipe_name", "")) == brand:
				d["cargo_qty"] = int(d["cargo_qty"]) - 1
				return "case"
		for d in cache.get("beer_kegs", []):
			if d is Dictionary and int(d.get("state", 0)) == 2 and str((d.get("batch_data", {}) as Dictionary).get("recipe_name", "")) == brand:
				d["pints_in_keg"] = maxf(1.0, float(d.get("pints_in_keg", 0.0)) - ENTRY_PINTS)
				return "keg"
		for d in cache.get("bright_tanks", []):
			if d is Dictionary and float(d.get("pints_remaining", 0.0)) > 0.0 and str((d.get("batch_data", {}) as Dictionary).get("recipe_name", "")) == brand:
				d["pints_remaining"] = maxf(1.0, float(d["pints_remaining"]) - ENTRY_PINTS)
				return "bbt"
		for d in cache.get("fermentor_tanks", []):
			if d is Dictionary and float(d.get("current_bbl", 0.0)) > 0.0 and str(d.get("recipe_name", (d.get("batch_data", {}) as Dictionary).get("recipe_name", ""))) == brand:
				d["current_bbl"] = maxf(0.01, float(d["current_bbl"]) - ENTRY_PINTS / 248.0)
				return "cellar"
	var inv = tree.root.get_node_or_null("PackagedBeerInventory")
	if inv:
		for c in (inv.bins.get(brand, {}) as Dictionary):
			if inv.remove(brand, c, 1):
				return "packaged"
	return ""
