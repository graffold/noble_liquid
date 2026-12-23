# brew_salts.gd — brewing salts you add to a brew's water (user 12-23).
#
#   gypsum            — crisp, dry bitterness: West Coast IPAs, pale ales, bitters
#   calcium_chloride  — soft and round: NEIPAs, wheat beers, malty ambers
#   baking_soda       — sodium bicarbonate, raises the mash pH: dark, roasty beers
#
# Stock lives in CraftingInventory (1 = 1 lb): buy bags on Computer → Supplies,
# or dig them in the cave (CaveState.BAND_SPECIALS). BrewSaltsPopup asks before a
# brew → recipe["salts"] → BrewhouseManager uses the stock up as the brew starts
# → batch_data["salts"] → beer score (BeerQualityCalculator.salt_adj).
#
# TO ADD A SALT: a row in SALTS + ORDER, its rule in match_for(), an item in
# CraftingDatabase, and (if it's mined) CaveState.BAND_SPECIALS + ORE_SPOT_COLORS.
class_name BrewSalts

const BONUS := 5.0        # less than the right spring water (+8): springs stay worth piping in
const PENALTY := 4.0
const TOTAL_CAP := 10.0   # water + salts together never move a beer more than this
const LBS_PER_5_BBL := 1

const SALTS: Dictionary = {
	"gypsum": {"name": "Gypsum", "bag_lbs": 5, "price": 12.0, "color": Color(0.92, 0.88, 0.70),
			"blurb": "Crisp, dry bitterness. West Coast IPAs, pale ales, bitters."},
	"calcium_chloride": {"name": "Calcium Chloride", "bag_lbs": 5, "price": 15.0, "color": Color(0.66, 0.78, 0.96),
			"blurb": "Soft and round. Hazy IPAs, wheat beers, malty ambers."},
	"baking_soda": {"name": "Sodium Bicarbonate (Baking Soda)", "bag_lbs": 5, "price": 8.0, "color": Color(0.80, 0.70, 0.55),
			"blurb": "Raises your mash pH. Dark malt makes the mash too acidic; this brings it back, so stouts and porters taste smooth, not sour."},
}
const ORDER: Array = ["gypsum", "calcium_chloride", "baking_soda"]

# ── Mash pH (a simple estimate) ──────────────────────────────────────────────
# Dark malt is acidic, so the darker the beer the lower the mash pH. Hard water
# and sodium bicarbonate push it back up. Happy range: PH_LOW … PH_HIGH.
const PH_PALE := 5.65
const PH_PER_SRM := 0.014
const PH_LOW := 5.31
const PH_HIGH := 5.62
const PH_SODA := 0.2
const PH_WATER := {"soft": -0.05, "gypsum": -0.05, "limestone": 0.2, "round": -0.05}

static func salt_name(s: String) -> String:
	return str((SALTS.get(s, {}) as Dictionary).get("name", s))

## Estimated mash pH for a style on this water (0 = unknown style).
static func mash_ph(style: String, water: String, soda: bool = false) -> float:
	var st = BeerStyleDatabase.get_style(style)
	if st == null:
		return 0.0
	var srm: float = (float(st.srm_min) + float(st.srm_max)) / 2.0
	return PH_PALE - PH_PER_SRM * srm + float(PH_WATER.get(water, 0.0)) + (PH_SODA if soda else 0.0)

## +1 = this salt helps the beer, −1 = hurts it, 0 = does nothing much.
static func match_for(salt: String, style: String, water: String = "city") -> int:
	match salt:
		"gypsum":
			return Waters.match_for("gypsum", style)
		"calcium_chloride":
			return Waters.match_for("round", style)
		"baking_soda":
			var ph := mash_ph(style, water)
			if ph <= 0.0:
				return 0
			if ph < PH_LOW:
				return 1
			return -1 if ph + PH_SODA > PH_HIGH else 0
	return 0

## Beer score points from the salts, on top of the water's own ± (capped together).
static func quality_adj(salts: Array, style: String, water: String) -> float:
	var sum := 0.0
	for s in salts:
		var m := match_for(str(s), style, water)
		sum += BONUS if m > 0 else (-PENALTY if m < 0 else 0.0)
	var base := Waters.quality_adj(water, style)
	return clampf(base + sum, -TOTAL_CAP, TOTAL_CAP) - base

## The salt that helps this style on plain town water, or "".
static func best_for(style: String) -> String:
	for s in ORDER:
		if match_for(str(s), style) > 0:
			return str(s)
	return ""

## For recipe screens: "Salt: Gypsum (+5)", or "" when none helps.
static func hint_for(style: String) -> String:
	var b := best_for(style)
	return "" if b == "" else "Salt: %s (+%d)" % [salt_name(b), int(BONUS)]

## What a salt would do to this beer, in plain words.
static func effect_line(salt: String, style: String, water: String) -> String:
	var m := match_for(salt, style, water)
	if salt == "baking_soda":
		if m > 0:
			return "Good. The dark malt makes this mash too sour, and this fixes it."
		if m < 0:
			return "Bad. The mash pH would go too high and taste harsh."
		return "Not needed. The mash pH is already fine."
	if m > 0:
		return "Good for %s." % style
	return "Wrong for %s." % style if m < 0 else "Not much difference in %s." % style

## Results row: "Gypsum ✓, Calcium Chloride ✗  (+1)".
static func result_line(salts: Array, style: String, water: String) -> String:
	var parts: Array = []
	for s in salts:
		var m := match_for(str(s), style, water)
		parts.append(salt_name(str(s)) + (" ✓" if m > 0 else (" ✗" if m < 0 else "")))
	return "%s  (%+d)" % [", ".join(parts), int(quality_adj(salts, style, water))]

## Pounds of EACH chosen salt one brew takes.
static func dose_lbs(brewhouse_bbl: float) -> int:
	return maxi(1, ceili(brewhouse_bbl / 5.0)) * LBS_PER_5_BBL

## Take the chosen salts out of stock. Returns the ones that really went in.
static func use_up(salts: Array, brewhouse_bbl: float, inv: Node) -> Array:
	var used: Array = []
	if inv == null:
		return used
	for s in salts:
		if SALTS.has(str(s)) and not used.has(str(s)) and inv.remove(str(s), dose_lbs(brewhouse_bbl)):
			used.append(str(s))
	return used
