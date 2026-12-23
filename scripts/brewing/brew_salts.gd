# brew_salts.gd — brewing salts you add to a brew's water (user 12-23).
#
#   gypsum            — crisp, dry bitterness: West Coast IPAs, pale ales, bitters
#   calcium_chloride  — soft and round: NEIPAs, wheat beers, malty ambers
#   baking_soda       — sodium bicarbonate, raises the mash pH: dark, roasty beers
#
# Stock lives in CraftingInventory (1 = 1 lb): buy bags on Computer → Supplies,
# or dig them in the cave (CaveState.BAND_SPECIALS). BrewSaltsPopup asks before a
# brew → recipe["salts"] {salt: ppm} → BrewhouseManager uses the stock up as the brew starts
# → batch_data["salts"] → beer score (BeerQualityCalculator.salt_adj).
#
# TO ADD A SALT: a row in SALTS + ORDER, its rule in match_for() + range_for(), an item in
# CraftingDatabase, and (if it's mined) CaveState.BAND_SPECIALS + ORE_SPOT_COLORS.
class_name BrewSalts

const BONUS := 5.0        # the perfect dose. These are the only points that take a beer over 95
const PENALTY := 4.0      # the wrong salt for the beer
const TOO_MUCH := 6.0     # the most points an overdose costs
const PERFECT_PPM := 5.0  # this close to the perfect dose is perfect
const STEP_PPM := 5
const MAX_PPM := 400
const PPM_PER_LB := 100.0 # what 1 lb does to 5 BBL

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
const PH_SODA := 0.2      # per 100 ppm of sodium bicarbonate
const PH_WATER := {"soft": -0.05, "gypsum": -0.05, "limestone": 0.2, "round": -0.05}

static func salt_name(s: String) -> String:
	return str((SALTS.get(s, {}) as Dictionary).get("name", s))

## Estimated mash pH for a style on this water (0 = unknown style).
static func mash_ph(style: String, water: String, soda_ppm: float = 0.0) -> float:
	var st = BeerStyleDatabase.get_style(style)
	if st == null:
		return 0.0
	var srm: float = (float(st.srm_min) + float(st.srm_max)) / 2.0
	return PH_PALE - PH_PER_SRM * srm + float(PH_WATER.get(water, 0.0)) + PH_SODA * soda_ppm / 100.0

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

# ── The perfect dose ─────────────────────────────────────────────────────────
# Every style has one salt and a safe range (it follows the spring water that suits it).
# WHERE in the range is perfect depends on the beer's colour (SRM), so a new malt bill
# moves it. The brewing water already carries some, so the right spring needs less added.

## What each spring already holds, in ppm of the salt it's known for.
const IN_WATER := {"gypsum": ["gypsum", 80.0], "round": ["calcium_chloride", 60.0], "limestone": ["baking_soda", 40.0], "soft": ["calcium_chloride", 10.0]}
## What a drinker notices: [too little, too much].
const TASTE := {
	"gypsum": ["it could be crisper", "it's harsh and chalky-dry"],
	"calcium_chloride": ["it could be rounder", "it's a bit salty"],
	"baking_soda": ["the malt tastes a bit sharp", "it's a bit chalky"],
}

## { salt, lo, hi } for a style, {} for one we don't know.
static func range_for(style: String) -> Dictionary:
	var st = BeerStyleDatabase.get_style(style)
	if st == null:
		return {}
	if Waters.match_for("gypsum", style) > 0:
		return {"salt": "gypsum", "lo": 150.0, "hi": 300.0} if StyleSimilarity.family_of(style) == "hoppy" else {"salt": "gypsum", "lo": 100.0, "hi": 200.0}
	if Waters.match_for("round", style) > 0:
		return {"salt": "calcium_chloride", "lo": 100.0, "hi": 200.0}
	if (float(st.srm_min) + float(st.srm_max)) / 2.0 >= 22.0:
		return {"salt": "baking_soda", "lo": 50.0, "hi": 200.0}
	if StyleSimilarity.family_of(style) in ["strong", "dark"]:
		return {"salt": "calcium_chloride", "lo": 80.0, "hi": 160.0}
	return {"salt": "calcium_chloride", "lo": 30.0, "hi": 80.0}      # lagers, Belgians, sours: a light touch

## The perfect ppm in the finished beer for a style at this colour.
static func perfect_ppm(style: String, srm: float) -> float:
	var r := range_for(style)
	if r.is_empty():
		return 0.0
	var st = BeerStyleDatabase.get_style(style)
	var t := clampf(inverse_lerp(float(st.srm_min), float(st.srm_max), srm), 0.0, 1.0)
	if r["salt"] == "gypsum":
		t = 1.0 - t      # the paler the beer, the more gypsum it takes
	return lerpf(r["lo"], r["hi"], lerpf(0.1, 0.9, t))

## A batch's salts as { salt: ppm added }.
static func doses(salts) -> Dictionary:
	if salts is Dictionary:
		return salts
	var out := {}
	for s in (salts if salts is Array else []):      # a brew from before doses
		out[str(s)] = 100.0
	return out

static func water_ppm(salt: String, water: String) -> float:
	var w: Array = IN_WATER.get(water, ["", 0.0])
	return float(w[1]) if w[0] == salt else 0.0

## How the salts turned out: { salt, added, ppm (with the water's own), pts, say }.
## say = "low" / "high" / "right" / "wrong" (a salt that doesn't suit the beer) / "" (none added).
static func check(salts, style: String, water: String, srm: float) -> Dictionary:
	var r := range_for(style)
	var d := doses(salts)
	if r.is_empty():
		return {"salt": "", "added": 0.0, "ppm": 0.0, "pts": 0.0, "say": ""}
	var salt: String = r["salt"]
	var added := float(d.get(salt, 0.0))
	var ppm := added + water_ppm(salt, water)
	var pts := 0.0
	var say := ""
	if added > 0.0:
		var off := ppm - perfect_ppm(style, srm)
		say = "right" if absf(off) <= PERFECT_PPM else ("low" if off < 0.0 else "high")
		if ppm > float(r["hi"]) + PERFECT_PPM:
			pts = -minf(TOO_MUCH, 1.0 + (ppm - float(r["hi"])) / float(r["hi"]) * 8.0)
		elif ppm < float(r["lo"]) - PERFECT_PPM:
			pts = 0.0
		else:
			pts = maxf(1.0, BONUS - 4.0 * maxf(absf(off) - PERFECT_PPM, 0.0) / ((float(r["hi"]) - float(r["lo"])) * 0.5))
	for s in d:
		if str(s) != salt and match_for(str(s), style, water) < 0 and float(d[s]) > 0.0:
			pts -= PENALTY * minf(1.0, float(d[s]) / 100.0)
			say = "wrong"
	return {"salt": salt, "added": added, "ppm": ppm, "pts": snappedf(pts, 0.1), "say": say}

static func quality_adj(salts, style: String, water: String, srm: float) -> float:
	return float(check(salts, style, water, srm)["pts"])

## What the taste says about the dose, in plain words ("" when there's nothing to say).
static func clue(c: Dictionary) -> String:
	match str(c["say"]):
		"right": return "The salts are spot on."
		"wrong": return "One of the salts doesn't suit this beer."
		"low", "high":
			var word: String = TASTE[c["salt"]][0 if c["say"] == "low" else 1]
			return "%s, %s." % ["So close" if float(c["pts"]) >= 4.0 else ("Nearly there" if float(c["pts"]) >= 2.5 else "Not there yet"), word]
	return ""

## What your past brews say about the dose for this beer: [lo, hi] ppm. Starts as the safe range
## and closes in. `log` = BrewersNotebook.salt_log[style]: [{ ppm, srm, say }].
static func known_range(style: String, srm: float, log: Array) -> Array:
	var r := range_for(style)
	if r.is_empty():
		return [0.0, 0.0]
	var lo: float = r["lo"]
	var hi: float = r["hi"]
	for t in log:
		var here := float(t["ppm"]) + perfect_ppm(style, srm) - perfect_ppm(style, float(t["srm"]))      # the same dose, moved to this colour
		match str(t["say"]):
			"low": lo = maxf(lo, here)
			"high": hi = minf(hi, here)
			"right":
				lo = maxf(lo, here - PERFECT_PPM)
				hi = minf(hi, here + PERFECT_PPM)
	return [floorf(lo / STEP_PPM) * STEP_PPM, ceilf(hi / STEP_PPM) * STEP_PPM]

## The salt for this style, or "".
static func best_for(style: String) -> String:
	return str(range_for(style).get("salt", ""))

## For recipe screens: "Salt: Gypsum, 150 to 300 ppm (the perfect spot depends on the color)".
static func hint_for(style: String) -> String:
	var r := range_for(style)
	return "" if r.is_empty() else "Salt: %s, %d to %d ppm (the perfect spot depends on the color)" % [salt_name(r["salt"]), int(r["lo"]), int(r["hi"])]

## What a salt would do to this beer, in plain words.
static func effect_line(salt: String, style: String, water: String, srm: float, log: Array) -> String:
	if salt == best_for(style):
		var k := known_range(style, srm, log)
		var own := water_ppm(salt, water)
		return "%s %d to %d ppm.%s" % ["Your notes say" if not log.is_empty() else "The one for this beer. Safe range:", int(k[0]), int(k[1]),
			" Your water already has %d." % int(own) if own > 0.0 else ""]
	return "Wrong for %s." % style if match_for(salt, style, water) < 0 else "Not much difference in %s." % style

## Results row: "Gypsum 180 ppm  (+3.2)".
static func result_line(salts, style: String, water: String, srm: float) -> String:
	var parts: Array = []
	var d := doses(salts)
	for s in d:
		parts.append("%s %d ppm" % [salt_name(str(s)).get_slice(" (", 0), int(float(d[s]) + water_ppm(str(s), water))])
	return "%s  (%+.1f)" % [", ".join(parts), quality_adj(salts, style, water, srm)]

## Pounds of a salt it takes to add this many ppm.
static func lbs_for(ppm: float, brewhouse_bbl: float) -> int:
	return 0 if ppm <= 0.0 else maxi(1, ceili(ppm / PPM_PER_LB * brewhouse_bbl / 5.0 - 0.001))

## The most ppm you can add with what's in stock.
static func max_ppm(lbs: int, brewhouse_bbl: float) -> int:
	return mini(MAX_PPM, int(floorf(lbs * PPM_PER_LB * 5.0 / brewhouse_bbl / STEP_PPM)) * STEP_PPM)

## Take the chosen salts out of stock. Returns the ones that really went in.
static func use_up(salts, brewhouse_bbl: float, inv: Node) -> Dictionary:
	var used := {}
	if inv == null:
		return used
	var d := doses(salts)
	for s in d:
		if SALTS.has(str(s)) and float(d[s]) > 0.0 and inv.remove(str(s), lbs_for(float(d[s]), brewhouse_bbl)):
			used[str(s)] = float(d[s])
	return used
