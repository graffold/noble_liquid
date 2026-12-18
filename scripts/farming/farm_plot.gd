# farm_plot.gd
# Crop configuration + enums for the farm. This is the single source of truth
# for crop tuning; the live simulation and plot state live in the FarmState
# autoload, and the visual plot nodes in outside.tscn read from FarmState.
#
# (Kept as a Node2D with class_name so existing `is FarmPlot` / enum references
# resolve; it carries no per-plot simulation itself anymore.)
extends Node2D
class_name FarmPlot

enum PlotState { EMPTY, PLANTED, GROWING, HARVESTABLE, FALLOW }
enum CropType { NONE, BARLEY, WHEAT, RYE, OATS, CORN, WINTER_BARLEY, HOPS, SUGAR_BEET }   # new crops go at the END (saves store the int)
enum Fertilizer { NONE, QUICK_GROW, BULK_BLOOM, PREMIUM_FEED, SPENT_YEAST, BAT_GUANO }   # new ones at the END (saves store the int)

# ─── Crop data table ─────────────────────────────────────────────────────────
# grow     : days to first harvest
# regrow   : days between perennial harvests (hops only)
# yield    : raw lbs per harvested CELL (hops use inv_mult to convert lbs→oz)
# seed     : seed/rhizome cost per cell
# raw      : raw_grain_lbs key the harvest banks into (must be malted to brew)
# inv_mult : multiplier on harvest amount (hops: 16 → lbs to oz of wet cones)
# ground   : tillable ground crop (participates in rotation)
# trellis  : grows on a trellis (perennial; pick a hop variety at planting)
# winter_only : only plantable in winter
# ⚠ TEST GROW TIMES — all grain ready in 2 days, hops in 3. Revert to normal
# later: barley 12, wheat 12, rye 14, oats 13, corn 15, winter_barley 14,
# hops grow 20 / regrow 12.
const CROP_DATA := {
	CropType.BARLEY:        { "name": "Barley",        "grow": 2, "yield": 100.0, "seed": 50.0, "raw": "barley",        "ground": true },
	CropType.WHEAT:         { "name": "Wheat",         "grow": 2, "yield":  90.0, "seed": 45.0, "raw": "wheat",         "ground": true },
	CropType.RYE:           { "name": "Rye",           "grow": 2, "yield":  80.0, "seed": 45.0, "raw": "rye",           "ground": true },
	CropType.OATS:          { "name": "Oats",          "grow": 2, "yield":  85.0, "seed": 40.0, "raw": "oats",          "ground": true },
	CropType.CORN:          { "name": "Corn",          "grow": 2, "yield": 110.0, "seed": 35.0, "raw": "corn",          "ground": true },
	CropType.WINTER_BARLEY: { "name": "Winter Barley", "grow": 2, "yield": 140.0, "seed": 30.0, "raw": "winter_barley", "ground": true, "winter_only": true },
	CropType.HOPS:          { "name": "Hops",          "grow": 3, "regrow": 3, "yield": 20.0, "seed": 40.0, "inv_mult": 16.0, "trellis": true },
	# Sugar beets: moonshine sugar (MoonshineState) — real grow ~12 days. Not malted or flaked.
	CropType.SUGAR_BEET:    { "name": "Sugar Beets",   "grow": 2, "yield": 150.0, "seed": 30.0, "raw": "sugar_beet",    "ground": true },
}

# ─── Structures & care ───────────────────────────────────────────────────────
const TRELLIS_COST: float    = 200.0   # one-time, locks a plot to hops
const HOPS_THIRST_MULT: float = 1.5    # hops take 1.5× the dry-day penalty

# ─── Crop rotation (ground plots only) ───────────────────────────────────────
const ROTATION_BONUS: float   = 0.15
const ROTATION_PENALTY: float = 0.20

# ─── Fertilizer ──────────────────────────────────────────────────────────────
const FERT_GROW_SPEEDUP: float = 0.25
const FERT_YIELD_BOOST: float  = 0.30
const FERT_QUALITY_GRADES: int = 1
const FERT_COST := {
	Fertilizer.QUICK_GROW:   30.0,
	Fertilizer.BULK_BLOOM:   40.0,
	Fertilizer.PREMIUM_FEED: 60.0,
	Fertilizer.SPENT_YEAST:  0.0,    # free — it's a bucket of your own wasted-out yeast
	Fertilizer.BAT_GUANO:    0.0,    # free — dug from the cave (Band 2)
}
## Spent yeast (user 11-30): the slurry you'd otherwise dump from a fermentor's
## cone, bucketed and worked into the soil before planting — free nitrogen.
## Costs one bucket from CraftingInventory instead of money.
const SPENT_YEAST_ITEM := "spent_yeast"
const SPENT_YEAST_YIELD_BOOST: float = 0.15
## Bat guano (user 12-02): dug from the cave's Band 2 floors, where the piles
## build back up. The richest pre-plant amendment there is — paid in guano.
const BAT_GUANO_ITEM := "bat_guano"
const BAT_GUANO_YIELD_BOOST: float = 0.35

# Crops never fully die (soft failure) — yield floors at this fraction of base.
const MIN_YIELD_FRACTION: float = 0.10


# ─── Static lookups ──────────────────────────────────────────────────────────
static func crop_info(crop: int) -> Dictionary:
	return CROP_DATA.get(crop, {})

static func crop_display_name(crop: int) -> String:
	return crop_info(crop).get("name", "—")

static func grow_days_for(crop: int) -> int:
	return int(crop_info(crop).get("grow", 12))

static func regrow_days_for(crop: int) -> int:
	var info := crop_info(crop)
	return int(info.get("regrow", info.get("grow", 12)))

static func yield_for(crop: int) -> float:
	return float(crop_info(crop).get("yield", 0.0))

static func seed_cost_for(crop: int) -> float:
	return float(crop_info(crop).get("seed", 0.0))

## raw_grain_lbs key this crop banks into (ground crops only; "" for hops).
static func raw_key_for(crop: int) -> String:
	return String(crop_info(crop).get("raw", ""))

static func inventory_mult_for(crop: int) -> float:
	return float(crop_info(crop).get("inv_mult", 1.0))

## Hop varieties the player can plant on a trellis (display names from HopDatabase).
static func hop_varieties() -> Array:
	var out: Array = []
	for h in HopDatabase.all_hops():
		out.append(h.display_name)
	return out

## The IngredientInventory/wet-cone key for a hop variety display name.
static func hop_inventory_var(variety: String) -> String:
	var h = HopDatabase.get_hop_by_display(variety)
	return h.inventory_var if h else ""

static func is_ground_crop(crop: int) -> bool:
	return bool(crop_info(crop).get("ground", false))

static func is_trellis_crop(crop: int) -> bool:
	return bool(crop_info(crop).get("trellis", false))

static func is_winter_only(crop: int) -> bool:
	return bool(crop_info(crop).get("winter_only", false))

static func fertilizer_name(fert: int) -> String:
	match fert:
		Fertilizer.QUICK_GROW:   return "Quick-Grow"
		Fertilizer.BULK_BLOOM:   return "Bulk Bloom"
		Fertilizer.PREMIUM_FEED: return "Premium Feed"
		Fertilizer.SPENT_YEAST:  return "Spent Yeast"
		Fertilizer.BAT_GUANO:    return "Bat Guano"
		_:                       return "None"

## Crops the player may plant given the season and whether the plot has a
## trellis. Trellis plots grow only hops; winter grows only Winter Barley;
## otherwise the rotation-friendly ground crops (no winter-only, no trellis).
static func plantable_crops(is_winter: bool, has_trellis: bool) -> Array:
	if has_trellis:
		return [CropType.HOPS]
	if is_winter:
		return [CropType.WINTER_BARLEY]
	var out: Array = []
	for crop in CROP_DATA.keys():
		if is_ground_crop(crop) and not is_winter_only(crop) and not is_trellis_crop(crop):
			out.append(crop)
	return out
