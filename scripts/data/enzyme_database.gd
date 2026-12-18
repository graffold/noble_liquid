# enzyme_database.gd
# Central catalog for brewing additives — ENZYMES (liquids, carefully poured) and
# FININGS (kettle tablets/powder, dropped in). Despite the file name it covers both.
#
# Shared lifecycle:
#   1. Bought in the office computer (Buy Equipment → Brewing Additives), stocked on
#      IngredientInventory (`inv_var`) in the additive's own `unit`.
#   2. Flagged on a recipe with a checkbox (`use_<id>`) so the recipe calls for it.
#   3. Dosed at its brewing STAGE. `form == "liquid"` runs the pour mini-game (accuracy
#      → strength); `form == "tablet"` is a simple count-based add.
#   4. Its effect is applied at the matching calculation, scaled by that strength.
#
# Pure static data — referenced as `EnzymeDatabase.<method>()` via class_name.
class_name EnzymeDatabase

# Stage ids — WHERE the additive is dosed.
const STAGE_MASH: String      = "mash"        # mash-in minigame
const STAGE_WHIRLPOOL: String = "whirlpool"   # whirlpool minigame (kettle/whirlpool)
const STAGE_KNOCKOUT: String  = "knockout"    # knockout minigame (with the yeast)
const STAGE_FERMENTOR: String = "fermentor"   # fermentor menu (in the FV)
const STAGE_BRIGHT: String    = "bright_tank" # bright-tank menu (near packaging)

## Every additive. `category` = enzyme|fining, `form` = liquid|tablet, `unit` is the
## stock unit, `dose_per_bbl` is the recommended dose, `pack_amount` is what one
## purchase adds. `effect` holds stage-specific magnitudes read by that stage's code.
static func all_enzymes() -> Array:
	return [
		{
			"id": "aldc",
			"brand": "Diacetyl-Gone",
			"real_name": "ALDC (α-acetolactate decarboxylase)",
			"category": "enzyme", "form": "liquid", "unit": "oz",
			"inv_var": "diacetyl_gone_oz",
			"stage": STAGE_KNOCKOUT,
			"dose_per_bbl": 5.0,
			"pack_amount": 128.0,
			"pack_label": "1 gal jug (128 oz)",
			"price": 250.0,
			"color": "bfd94a",
			"blurb": "Enzyme. Poured in with the yeast at knockout — stops diacetyl before it forms, no diacetyl rest needed, beats hop creep.",
			"effect": {},   # ALDC keeps its own dedicated wiring in FermentorTank
		},
		{
			"id": "lauter_fast",
			"brand": "Lauter-Fast",
			"real_name": "β-glucanase",
			"category": "enzyme", "form": "liquid", "unit": "oz",
			"inv_var": "lauter_fast_oz",
			"stage": STAGE_MASH,
			"dose_per_bbl": 4.0,
			"pack_amount": 128.0,
			"pack_label": "128 oz jug",
			"price": 200.0,
			"color": "8fd0ff",
			"blurb": "Enzyme. Added in the mash — breaks down gummy β-glucans so the wort runs off faster and the mash is far less likely to stick.",
			"effect": { "stuck_mash_mult": 0.30 },   # ×0.30 bed damage at full strength
		},
		{
			"id": "extra_extract",
			"brand": "Extra-Extract",
			"real_name": "Glucoamylase (AMG)",
			"category": "enzyme", "form": "liquid", "unit": "oz",
			"inv_var": "extra_extract_oz",
			"stage": STAGE_MASH,
			"dose_per_bbl": 4.0,
			"pack_amount": 128.0,
			"pack_label": "128 oz jug",
			"price": 275.0,
			"color": "ffcf6b",
			"blurb": "Enzyme. Added in the mash — breaks complex sugars into fermentable ones. Drier, more attenuated, higher ABV, lighter body.",
			"effect": { "attenuation_bonus": 0.08 },  # +0.08 attenuation at full strength
		},
		{
			"id": "flock_hard",
			"brand": "Flock-Hard",
			"real_name": "Kettle fining (Whirlfloc-type)",
			"category": "fining", "form": "tablet", "unit": "tablets",
			"inv_var": "flock_hard_tablets",
			"stage": STAGE_WHIRLPOOL,
			"dose_per_bbl": 2.0,           # ~2 tablets/bbl
			"pack_amount": 50.0,
			"pack_label": "tub of 50 tablets",
			"price": 120.0,
			"color": "c78bff",
			"blurb": "Kettle fining (a tablet, not an enzyme). Dropped in the whirlpool — tightens the trub cone and helps proteins/yeast settle, so there's more, cleaner yeast to harvest.",
			"effect": { "cone_quality_bonus": 0.15 }, # +0.15 cone quality at full strength
		},
		{
			"id": "filter_eazy",
			"brand": "Filter-Eazy",
			"real_name": "β-glucanase (viscosity)",
			"category": "enzyme", "form": "liquid", "unit": "oz",
			"inv_var": "filter_eazy_oz",
			"stage": STAGE_FERMENTOR,
			"dose_per_bbl": 4.0,
			"pack_amount": 128.0,
			"pack_label": "128 oz jug",
			"price": 225.0,
			"color": "8affc0",
			"blurb": "Enzyme. Added in the fermentor — drops beer viscosity so it filters faster at lower pressure with better yield.",
			"effect": { "filter_pressure_mult": 0.6 },  # ×0.6 pressure rise at full strength
		},
		{
			"id": "thin_it",
			"brand": "Thin-It",
			"real_name": "High-temp α-amylase",
			"category": "enzyme", "form": "liquid", "unit": "oz",
			"inv_var": "thin_it_oz",
			"stage": STAGE_MASH,
			"dose_per_bbl": 4.0,
			"pack_amount": 128.0,
			"pack_label": "128 oz jug",
			"price": 190.0,
			"color": "ffd9a0",
			"blurb": "Enzyme. Added in the mash — liquefies starch in high-adjunct (corn/rice/flaked) mashes so they convert instead of gumming up. Extra extract → higher OG/ABV, most of all with lots of adjunct.",
			"effect": { "extract_bonus": 0.06 },   # up to +6% ABV at full strength + full adjunct
		},
		{
			"id": "chill_guard",
			"brand": "Chill-Guard",
			"real_name": "Protease",
			"category": "enzyme", "form": "liquid", "unit": "oz",
			"inv_var": "chill_guard_oz",
			"stage": STAGE_FERMENTOR,
			"dose_per_bbl": 3.0,
			"pack_amount": 128.0,
			"pack_label": "128 oz jug",
			"price": 210.0,
			"color": "a0e0ff",
			"blurb": "Enzyme. Added cold-side in the fermentor — chews chill-haze proteins for crystal-clear beer. BUT it also trims foam proteins, so it costs some head retention. Best on clarity-focused beers, skip it on foam-forward styles.",
			"effect": { "clarity_refund_pts": 5.0, "foam_cost_pts": 3.5 },
		},
		{
			"id": "fresh_lock",
			"brand": "Fresh-Lock",
			"real_name": "Glucose oxidase (O₂ scavenger)",
			"category": "enzyme", "form": "liquid", "unit": "oz",
			"inv_var": "fresh_lock_oz",
			"stage": STAGE_BRIGHT,
			"dose_per_bbl": 3.0,
			"pack_amount": 128.0,
			"pack_label": "128 oz jug",
			"price": 240.0,
			"color": "a0ffd0",
			"blurb": "Enzyme. Added in the bright tank before packaging — scavenges oxygen so the beer stays fresh far longer on the shelf (slower staling, higher out-the-door quality).",
			"effect": { "shelf_extend": 0.5 },   # extends the fresh window up to +50% at full strength
		},
	]

## Look up one additive by id, or {} if unknown.
static func get_by_id(enzyme_id: String) -> Dictionary:
	for e in all_enzymes():
		if e["id"] == enzyme_id:
			return e
	return {}

## Additives dosed at a given stage.
static func for_stage(stage: String) -> Array:
	var out: Array = []
	for e in all_enzymes():
		if e["stage"] == stage:
			out.append(e)
	return out

## The recipe key that flags a recipe as calling for this additive.
static func recipe_key(enzyme_id: String) -> String:
	return "use_%s" % enzyme_id

## The active-brew key set once the additive has been dosed in.
static func dosed_key(enzyme_id: String) -> String:
	return "%s_dosed" % enzyme_id

## The active-brew key holding the dose strength (0-1).
static func strength_key(enzyme_id: String) -> String:
	return "%s_strength" % enzyme_id

## Effective 0-1 strength of an additive for a brew dict: 0 if not dosed.
static func brew_strength(brew: Dictionary, enzyme_id: String) -> float:
	if not brew.get(dosed_key(enzyme_id), false):
		return 0.0
	return clampf(float(brew.get(strength_key(enzyme_id), 0.0)), 0.0, 1.0)
