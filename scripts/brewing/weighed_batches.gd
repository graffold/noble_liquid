# weighed_batches.gd — Autoload singleton. Register as "WeighedBatches".
#
# Tracks how many times each recipe's grain and hops have been weighed out
# and are sitting on the staging area waiting to be brewed.
#
# Structure:
#   malt_batches[recipe_name] = { "count": int, "accuracy": float (last) }
#   hop_batches[recipe_name]  = { "count": int, "accuracy": float (last) }
extends Node

signal malt_batches_changed
signal hop_batches_changed

var malt_batches: Dictionary = {}   # recipe_name → { count, accuracy }
var hop_batches: Dictionary = {}    # recipe_name → { count, accuracy }
# Pellet-basis boil hop OZ that the player weighed as CO₂ EXTRACT instead of leaf
# pellets. Extract is near-massless in the kettle, so this much hop weight is REMOVED
# from the batch's hop load at brew start → lower load → better yield.
var extract_bittering: Dictionary = {}   # recipe_name → oz replaced by extract
## Weighed DRY-HOP lots, waiting at the scale for the fermentor. Nothing has left
## inventory yet — each lot lists exactly which source every hop comes from, and
## the FV pulls them from stock when the lot goes in.
## recipe_name → [ { lines: [{hop, var, kind, form, star, oz}], accuracy,
##                   hop_quality, hop_age_months, homegrown, total_oz } ]
var dry_hop_lots: Dictionary = {}

## Called after the grain weighing minigame completes for a recipe.
## `bbl` is the brewhouse size the malt was weighed for (so the brew can warn on
## a size mismatch). Pass -1 (default) to leave any already-stored size untouched
## — e.g. when re-adding a batch that was returned after a cancelled mash-in.
## `malt_quality` (0–100) is the lbs-weighted grade of the malt actually weighed
## (supplier sacks, farm bags, silos); `homegrown` = any of it came off the farm.
## Pass -1 / false to keep what's stored (e.g. a batch returned after a cancel).
func add_malt_batch(recipe_name: String, accuracy: float, bbl: int = -1,
		malt_quality: float = -1.0, homegrown: bool = false) -> void:
	if not malt_batches.has(recipe_name):
		malt_batches[recipe_name] = {"count": 0, "accuracy": 0.0, "bbl": -1}
	malt_batches[recipe_name]["count"] += 1
	malt_batches[recipe_name]["accuracy"] = accuracy
	if bbl >= 0:
		malt_batches[recipe_name]["bbl"] = bbl
	if malt_quality >= 0.0:
		malt_batches[recipe_name]["malt_quality"] = malt_quality
		malt_batches[recipe_name]["homegrown"] = homegrown
	malt_batches_changed.emit()

## Grade of the weighed malt for a recipe (MaltQuality 0–100; bought 3★ if unknown).
func get_malt_quality(recipe_name: String) -> float:
	return float(malt_batches.get(recipe_name, {}).get("malt_quality", MaltQuality.PURCHASED))

func get_malt_homegrown(recipe_name: String) -> bool:
	return bool(malt_batches.get(recipe_name, {}).get("homegrown", false))

## The brewhouse size (BBL) a recipe's weighed malt was measured for, or -1 if
## unknown (older saves / batches weighed before sizes were tracked).
func get_malt_bbl(recipe_name: String) -> int:
	if not malt_batches.has(recipe_name):
		return -1
	return int(malt_batches[recipe_name].get("bbl", -1))

## Called after the hop weighing minigame completes for a recipe.
## `hop_quality` (0–100) / `hop_age_months` are the oz-weighted grade and crop
## age of the hops weighed (supplier / farm); -1 keeps what's stored.
func add_hop_batch(recipe_name: String, accuracy: float, hop_quality: float = -1.0,
		hop_age_months: int = -1, homegrown: bool = false) -> void:
	if not hop_batches.has(recipe_name):
		hop_batches[recipe_name] = {"count": 0, "accuracy": 0.0}
	hop_batches[recipe_name]["count"] += 1
	hop_batches[recipe_name]["accuracy"] = accuracy
	if hop_quality >= 0.0:
		hop_batches[recipe_name]["hop_quality"] = hop_quality
		hop_batches[recipe_name]["hop_age_months"] = hop_age_months
		hop_batches[recipe_name]["homegrown"] = homegrown
	hop_batches_changed.emit()

## Grade / crop age / homegrown of a recipe's weighed hops, written onto the
## active recipe when the hops go in (→ fermentor → BeerQualityCalculator).
## Read BEFORE use_hop_batch() (it erases the entry when the count hits 0).
func apply_hop_info(recipe_name: String, recipe: Dictionary) -> void:
	var e: Dictionary = hop_batches.get(recipe_name, {})
	recipe["hop_quality"] = float(e.get("hop_quality", MaltQuality.PURCHASED))
	recipe["hop_age_months"] = int(e.get("hop_age_months", 5))
	recipe["used_homegrown_hops"] = bool(e.get("homegrown", false))

## Use one malt batch (e.g., when starting a brew). Returns false if none.
func use_malt_batch(recipe_name: String) -> bool:
	if not malt_batches.has(recipe_name) or malt_batches[recipe_name]["count"] <= 0:
		return false
	malt_batches[recipe_name]["count"] -= 1
	if malt_batches[recipe_name]["count"] <= 0:
		malt_batches.erase(recipe_name)
	malt_batches_changed.emit()
	return true

## Get the stored accuracy for a hop batch (0.0–1.0). Returns 1.0 if not found.
func get_hop_accuracy(recipe_name: String) -> float:
	if not hop_batches.has(recipe_name):
		return 1.0
	return hop_batches[recipe_name].get("accuracy", 1.0)

## Get the stored accuracy for a malt batch (0.0–1.0). Returns 1.0 if not found.
func get_malt_accuracy(recipe_name: String) -> float:
	if not malt_batches.has(recipe_name):
		return 1.0
	return malt_batches[recipe_name].get("accuracy", 1.0)

## Record how much boil hop weight (pellet-basis oz) was weighed as CO₂ extract for
## this recipe's latest hop weighing. Overwrites (the latest weigh session wins).
func set_extract_bittering(recipe_name: String, pellet_oz: float) -> void:
	if pellet_oz > 0.0:
		extract_bittering[recipe_name] = pellet_oz
	else:
		extract_bittering.erase(recipe_name)

## Oz of pellet-basis boil hops replaced by extract for this recipe (0 if none).
func get_extract_bittering_oz(recipe_name: String) -> float:
	return float(extract_bittering.get(recipe_name, 0.0))

## Use one hop batch. Returns false if none.
func use_hop_batch(recipe_name: String) -> bool:
	if not hop_batches.has(recipe_name) or hop_batches[recipe_name]["count"] <= 0:
		return false
	hop_batches[recipe_name]["count"] -= 1
	if hop_batches[recipe_name]["count"] <= 0:
		hop_batches.erase(recipe_name)
		extract_bittering.erase(recipe_name)
	hop_batches_changed.emit()
	return true

## Get all malt batches as an Array of { "name", "count", "accuracy" }.
func get_malt_list() -> Array:
	var out: Array = []
	for rname in malt_batches.keys():
		var b = malt_batches[rname]
		if b["count"] > 0:
			out.append({"name": rname, "count": b["count"], "accuracy": b["accuracy"]})
	return out

## Get all hop batches as an Array of { "name", "count", "accuracy" }.
func get_hop_list() -> Array:
	var out: Array = []
	for rname in hop_batches.keys():
		var b = hop_batches[rname]
		if b["count"] > 0:
			out.append({"name": rname, "count": b["count"], "accuracy": b["accuracy"]})
	return out

# ─── Dry-hop lots ───────────────────────────────────────────────────────────
func add_dry_hop_lot(recipe_name: String, lot: Dictionary) -> void:
	var lots: Array = dry_hop_lots.get(recipe_name, [])
	lots.append(lot)
	dry_hop_lots[recipe_name] = lots
	hop_batches_changed.emit()

func dry_hop_lots_for(recipe_name: String) -> Array:
	return dry_hop_lots.get(recipe_name, [])

## Remove and return lot `index` for a recipe ({} if there isn't one).
func take_dry_hop_lot(recipe_name: String, index: int) -> Dictionary:
	var lots: Array = dry_hop_lots.get(recipe_name, [])
	if index < 0 or index >= lots.size():
		return {}
	var lot: Dictionary = lots[index]
	lots.remove_at(index)
	if lots.is_empty():
		dry_hop_lots.erase(recipe_name)
	else:
		dry_hop_lots[recipe_name] = lots
	hop_batches_changed.emit()
	return lot

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"malt_batches": malt_batches.duplicate(true),
		"hop_batches": hop_batches.duplicate(true),
		"extract_bittering": extract_bittering.duplicate(true),
		"dry_hop_lots": dry_hop_lots.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	malt_batches = data.get("malt_batches", {})
	hop_batches = data.get("hop_batches", {})
	extract_bittering = data.get("extract_bittering", {})
	dry_hop_lots = data.get("dry_hop_lots", {})
