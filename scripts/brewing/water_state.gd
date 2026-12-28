# water_state.gd — Autoload "WaterState" (class_name Waters).
#
# Brewing water (user 11-19). Five simple waters, like yeast — each just says
# what it's good for, no chemistry for the player:
#   (named like the yeasts — a hint at the style, user 11-19; the source is the subtitle)
#   city       Town Water     (town tap)       — fine for every style (no bonus, no penalty)
#   soft       Alpine Crisp   (soft sandstone) — lagers, pilsners, light + crisp, Belgian / farmhouse
#   gypsum     Pacific Bitter (gypsum spring)  — West Coast IPAs, pale ales, bitters (crisp dry bitterness)
#   limestone  Deepstone Dark (limestone cave) — stouts, porters, brown ales, dark lagers (+ bourbon later)
#   round      Haze Hollow    (creek falls)    — hazy / juicy IPAs, wheat beers, malty ambers
#
# THE BREWERY SIDE (the Water Station fixture):
#   • the INCOMING MANIFOLD has an inlet per water. City water is always piped
#     in. Every other water's inlet is CONNECTED once the player finds the
#     source and builds a pipe pathway back to the brewery (connect_source()) —
#     the forest map / cave pipelines are the next step and will call it.
#   • the manifold's selected inlet fills the HOT LIQUOR TANK (HLT, brewing water,
#     kept at HLT_TEMP_F) and the COLD LIQUOR TANK (CLT, knockout cooling water at
#     the season's ground-water temperature from WeatherManager).
#   • a tank holds one water; topping it up with a different water makes "mixed"
#     water, which brews like town tap (drain it to get a clean switch).
#   • a spring's ppm drifts with the season and the week (source_ppm). A tank keeps
#     the ppm it was filled with, and measure() tells the player what that is.
#   • a brew takes its water from the HLT and stamps the batch with it
#     (recipe["water", "water_ppm", "water_read"] → batch_data). Knockout pulls cooling water from
#     the CLT. An HLT too low to cover the brew falls back to town tap.
#
# QUALITY (BeerQualityCalculator.water_adj): right water +MATCH_BONUS, wrong
# water −MISMATCH_PENALTY, town tap / mixed 0. Sours and pumpkin beers have no spring
# of their own, so town tap is their right water.
class_name Waters
extends Node

signal changed

const MATCH_BONUS := 3.0        # user 12-28: part of the way from 80 to 85, knowing the brand is the rest
const MISMATCH_PENALTY := 5.0
const HLT_TEMP_F := 175.0
const GAL_PER_BBL := 31.0
## Brewing water per BBL of beer (strike + sparge, with losses).
const BREW_GAL_PER_BBL := 1.35 * GAL_PER_BBL
## Cooling water through the heat exchanger per BBL at knockout.
const KO_GAL_PER_BBL := 1.2 * GAL_PER_BBL
## Each tank holds this many brews' worth for the current brewhouse.
const TANK_BREWS := 1.5
const FILL_MINUTES := 15.0
const MEASURE_MINUTES := 10.0
## Where a spring's ppm sits between its lowest (-1) and highest (+1): spring rain and snowmelt
## thin it out, a dry fall makes it stronger, and every week is a little different.
const SEASON_DRIFT := [0.0, -0.6, 0.1, 0.6]      # TimeManager.Season: winter, spring, summer, fall
const WEEK_DRIFT := 0.4

## family / style rules. "good" and "bad" are StyleSimilarity families; the
## *_styles lists are exact style names that override the family (hazy vs West
## Coast IPAs are both "hoppy" but want different water).
const TYPES: Dictionary = {
	"city":      {"name": "Town Water",       "source": "town tap",         "color": Color(0.70, 0.75, 0.80),
			"good": [], "bad": [], "blurb": "Fine for every style. No bonus, no penalty."},
	"soft":      {"name": "Alpine Crisp",     "source": "soft sandstone water", "color": Color(0.55, 0.80, 0.95),
			"good": ["crisp", "farmhouse"], "bad": ["dark"],
			"bad_styles": ["Hefeweizen", "American Wheat", "Belgian Witbier"],
			"good_styles": ["Belgian Tripel", "Belgian Dubbel", "Belgian Dark Strong", "Saison"],
			"blurb": "Lagers, pilsners, light & crisp beers, Belgian and farmhouse."},
	"gypsum":    {"name": "Pacific Bitter",   "source": "gypsum spring",    "color": Color(0.92, 0.88, 0.70),
			"good": ["hoppy"], "bad": ["crisp"],
			"bad_styles": ["New England IPA", "Milkshake IPA"],
			"good_styles": ["Ordinary Bitter", "Best Bitter", "ESB", "English Pale Ale"],
			"blurb": "IPAs, pale ales and bitters — crisp, dry bitterness."},
	"limestone": {"name": "Deepstone Dark",   "source": "limestone cave",   "color": Color(0.80, 0.70, 0.55),
			"good": ["dark", "strong"], "bad": ["hoppy", "crisp"],
			"good_styles": ["Czech Dark Lager"], "bad_styles": [],
			"blurb": "Stouts, porters, brown ales and dark lagers."},
	"round":     {"name": "Haze Hollow",      "source": "creek falls",   "color": Color(0.66, 0.78, 0.96),
			"good": [], "bad": [],
			"good_styles": ["New England IPA", "Milkshake IPA", "Hefeweizen", "American Wheat", "Belgian Witbier",
					"American Amber Ale", "Märzen", "Czech Amber Lager", "Irish Red Ale", "Irish Amber Lager"],
			"bad_styles": ["American IPA", "Double IPA", "West Coast IPA"],
			"blurb": "Hazy & juicy IPAs, wheat beers, malty ambers. Not for crisp West Coast IPAs."},
}
const TYPE_ORDER: Array = ["city", "soft", "gypsum", "limestone", "round"]

## Inlets on the manifold that have a pipe back to their source.
var connected: Dictionary = {"city": true}
## The inlet the manifold is feeding the tanks from.
var selected: String = "city"
## Tanks: { gal, water, ppm, read }  (water = a TYPES key or "mixed"; ppm = BrewSalts.IN_WATER's salt;
## read = the player has measured it)
var hlt: Dictionary = {"gal": 0.0, "water": "city", "ppm": 0.0, "read": false}
var clt: Dictionary = {"gal": 0.0, "water": "city", "ppm": 0.0, "read": false}
## Every save has its own weeks.
var ppm_seed: int = randi()

static func water_name(w: String) -> String:
	if w == "mixed":
		return "Mixed water"
	return str((TYPES.get(w, TYPES["city"]) as Dictionary).get("name", w))

## Where it comes from (the subtitle under the name).
static func water_source(w: String) -> String:
	return str((TYPES.get(w, TYPES["city"]) as Dictionary).get("source", ""))

# ── Match by style ────────────────────────────────────────────────────────────

## +1 = right water for this style, −1 = wrong, 0 = neutral (town tap, mixed, other).
static func match_for(water: String, style: String) -> int:
	if not TYPES.has(water) or water == "city":
		return 0
	var t: Dictionary = TYPES[water]
	if style in (t.get("good_styles", []) as Array):
		return 1
	if style in (t.get("bad_styles", []) as Array):
		return -1
	var fam := StyleSimilarity.family_of(style)
	if fam in (t.get("good", []) as Array):
		return 1
	if fam in (t.get("bad", []) as Array):
		return -1
	return 0

## No spring suits this style better, so town water is the right one.
static func town_suits(water: String, style: String) -> bool:
	return water in ["", "city"] and BeerStyleDatabase.get_style(style) != null and best_for(style) == "city"

## Beer score points for brewing `style` with `water`.
static func quality_adj(water: String, style: String) -> float:
	var m := 1 if town_suits(water, style) else match_for(water, style)
	return MATCH_BONUS if m > 0 else (-MISMATCH_PENALTY if m < 0 else 0.0)

## One line for a beer's results: "Pacific Bitter ✓ +3" / "Haze Hollow ✗ −5 (wrong for American IPA)".
static func result_line(water: String, style: String) -> String:
	var w := water if water != "" else "city"
	var m := 1 if town_suits(w, style) else match_for(w, style)
	if m > 0:
		return "%s ✓ +%d" % [water_name(w), int(MATCH_BONUS)]
	if m < 0:
		return "%s ✗ −%d (wrong for %s)" % [water_name(w), int(MISMATCH_PENALTY), style]
	return "%s (no bonus)" % water_name(w)

## A hint for recipe / brew screens: "Best water: Pacific Bitter (+3)".
static func hint_for(style: String) -> String:
	var b := best_for(style)
	if b == "city":
		return "Best water: %s (+%d)" % [water_name("city"), int(MATCH_BONUS)]
	return "Best water: %s (+%d) · from the %s" % [water_name(b), int(MATCH_BONUS), water_source(b)]

## The best water for a style (for recipe hints): the first that matches, else city.
static func best_for(style: String) -> String:
	for w in TYPE_ORDER:      # one that names the style beats one that suits its family
		if style in (TYPES[w].get("good_styles", []) as Array):
			return str(w)
	for w in TYPE_ORDER:
		if match_for(str(w), style) > 0:
			return str(w)
	return "city"

# ── Manifold ─────────────────────────────────────────────────────────────────

func is_piped(w: String) -> bool:
	return w == "city" or bool(connected.get(w, false))

## A pipe pathway from this water's source reached the brewery (forest map /
## cave pipelines call this when they're built).
func connect_source(w: String) -> void:
	if TYPES.has(w):
		connected[w] = true
		changed.emit()

func disconnect_source(w: String) -> void:
	if w != "city":
		connected.erase(w)
		if selected == w:
			selected = "city"
		changed.emit()

func select_inlet(w: String) -> String:
	if not TYPES.has(w):
		return "No such water."
	if not is_piped(w):
		return "%s isn't piped to the brewery yet. Find the source and build a pipe back." % water_name(w)
	selected = w
	changed.emit()
	return ""

# ── What's in the water ──────────────────────────────────────────────────────

## The ppm coming out of a source today, always inside BrewSalts.water_range(). Town water: 0.
func source_ppm(w: String) -> float:
	if not BrewSalts.IN_WATER.has(w):
		return 0.0
	var tm = get_node_or_null("/root/TimeManager")
	var week: int = (int(tm.total_day_count()) - 1) / 7 if tm else 0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d|%s|%d" % [ppm_seed, w, week])
	var at: float = float(SEASON_DRIFT[int(tm.current_season)] if tm else 0.0) + rng.randf_range(-WEEK_DRIFT, WEEK_DRIFT)
	return roundf(float(BrewSalts.IN_WATER[w][1]) + at * float(BrewSalts.IN_WATER[w][2]))

## Is there anything in the hot liquor tank to measure? (Town and mixed water brew as 0 ppm.)
func can_measure() -> bool:
	return float(hlt.gal) > 0.5 and BrewSalts.IN_WATER.has(str(hlt.water)) and not bool(hlt.read)

func measure() -> void:
	if not can_measure():
		return
	hlt["read"] = true
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(MEASURE_MINUTES)
	changed.emit()

## "87 ppm of gypsum" once measured, "Not measured. Usually 60 to 100 ppm of gypsum" before, "" for town water.
func reading_text() -> String:
	var w := str(hlt.water)
	if float(hlt.gal) <= 0.5 or not BrewSalts.IN_WATER.has(w):
		return ""
	var salt: String = BrewSalts.IN_WATER[w][0]
	var nm := BrewSalts.short_name(salt).to_lower()
	if bool(hlt.read):
		return "Measured: %d ppm of %s" % [int(hlt.ppm), nm]
	return "Not measured. Usually %d to %d ppm of %s" % (BrewSalts.water_range(salt, w) + [nm])

# ── Tanks ────────────────────────────────────────────────────────────────────

func _bm():
	var tree := get_tree()
	return tree.get_first_node_in_group("brewhouse_manager") if tree else null

## The brewhouse's batch size (BBL) — tanks are sized from it.
func brewhouse_bbl() -> float:
	var bl = get_node_or_null("/root/BrewhouseLoadout")
	if bl and bl.get("size_bbl") != null:
		return maxf(float(bl.get("size_bbl")), 1.0)
	return 5.0

func capacity_gal() -> float:
	return round(brewhouse_bbl() * BREW_GAL_PER_BBL * TANK_BREWS)

func tank(which: String) -> Dictionary:
	return hlt if which == "hlt" else clt

func tank_temp_f(which: String) -> float:
	if which == "hlt":
		return HLT_TEMP_F
	var wm = get_node_or_null("/root/WeatherManager")
	return float(wm.ground_water_temp_f()) if wm and wm.has_method("ground_water_temp_f") else 55.0

## Fill a tank to the top from the manifold's selected inlet. Mixing a different
## water into what's left makes "mixed" water. Returns "" on success.
func fill(which: String) -> String:
	var t := tank(which)
	var cap := capacity_gal()
	var room: float = cap - float(t.gal)
	if room <= 0.5:
		return "It's already full."
	var w: String = selected
	# a spring's pump has to be running to push its water here (TrailState pumps)
	var trs = get_node_or_null("/root/TrailState")
	if trs and trs.has_method("is_flowing") and not trs.is_flowing(w):
		return trs.flow_block_reason(w)
	# a spring downstream of a clear-cut runs muddy for a while (ForestState, step 2)
	var fst = get_node_or_null("/root/ForestState")
	if fst and fst.has_method("spring_cloudy_reason"):
		var cloudy: String = fst.spring_cloudy_reason(w)
		if cloudy != "":
			return cloudy
	var ppm := source_ppm(w)
	if float(t.gal) > 0.5 and str(t.water) != w:
		t["water"] = "mixed"
		ppm = 0.0
	else:
		if float(t.gal) > 0.5:      # last week's water is still in there
			ppm = roundf((float(t.ppm) * float(t.gal) + ppm * room) / cap)
		t["water"] = w
	t["ppm"] = ppm
	t["read"] = false
	t["gal"] = cap
	if trs and trs.has_method("on_tank_fill"):
		trs.on_tank_fill(w)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(FILL_MINUTES)
	changed.emit()
	return ""

func drain(which: String) -> void:
	var t := tank(which)
	t["gal"] = 0.0
	t["water"] = selected
	t["ppm"] = 0.0
	t["read"] = false
	changed.emit()

## Brewing water for a batch of `bbl`: drawn from the HLT. Returns the water the
## beer is made with — the HLT's water if it holds enough, else town tap.
func draw_for_brew(bbl: float) -> String:
	var need := maxf(bbl, 0.0) * BREW_GAL_PER_BBL
	if need <= 0.0:
		return "city"
	if float(hlt.gal) + 0.5 < need:
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("Not enough water in the hot liquor tank — brewing with town water.", 3.0)
		return "city"
	hlt["gal"] = float(hlt.gal) - need
	var w: String = str(hlt.water)
	changed.emit()
	return "city" if w == "mixed" else w

## The water a brew of `bbl` would actually get right now (HLT's, or town water if short / mixed).
func brew_water_now(bbl: float) -> String:
	var need := maxf(bbl, 0.0) * BREW_GAL_PER_BBL
	if float(hlt.gal) + 0.5 < need or str(hlt.water) == "mixed":
		return "city"
	return str(hlt.water)

## What a brew's log says about that water: { water_ppm, water_read }.
func brew_water_info(bbl: float) -> Dictionary:
	if brew_water_now(bbl) == "city":
		return {"water_ppm": 0.0, "water_read": false}
	return {"water_ppm": float(hlt.ppm), "water_read": bool(hlt.read)}

## Before a brew: is the HLT's water wrong for this style? → what can the player switch to.
## { wrong: bool, water, best, best_ready: bool, best_why }
func brew_water_check(style: String, bbl: float) -> Dictionary:
	var w := brew_water_now(bbl)
	var best := best_for(style)
	var why := ""
	if best == "city":
		why = "No piped water suits this style better than town water."
	elif not is_piped(best):
		why = "%s isn't piped to the brewery yet." % water_name(best)
	else:
		var trs = get_node_or_null("/root/TrailState")
		if trs and trs.has_method("flow_block_reason"):
			why = trs.flow_block_reason(best)
	return {"wrong": match_for(w, style) < 0, "water": w, "best": best, "best_ready": why == "", "best_why": why}

## Drain the HLT and refill it from `w` (switches the manifold). Returns "" on success.
func switch_hlt_to(w: String) -> String:
	var prev := selected
	var err := select_inlet(w)
	if err != "":
		return err
	var keep: Dictionary = hlt.duplicate()
	hlt["gal"] = 0.0
	err = fill("hlt")
	if err != "":
		hlt = keep          # pump off etc. — leave the tank as it was
		selected = prev
		changed.emit()
	return err

## Knockout cooling water from the CLT (it goes through the heat exchanger, not
## into the beer). Returns how much was drawn.
func draw_for_knockout(bbl: float) -> float:
	var need := maxf(bbl, 0.0) * KO_GAL_PER_BBL
	var got := minf(need, float(clt.gal))
	clt["gal"] = float(clt.gal) - got
	changed.emit()
	return got

# ── Save ─────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"connected": connected.duplicate(), "selected": selected,
			"hlt": hlt.duplicate(), "clt": clt.duplicate(), "ppm_seed": ppm_seed}

func load_save_data(d: Dictionary) -> void:
	connected = {"city": true}
	var c = d.get("connected", {})
	if c is Dictionary:
		for k in c:
			if bool(c[k]):
				connected[str(k)] = true
	selected = str(d.get("selected", "city"))
	if not is_piped(selected):
		selected = "city"
	for pair in [["hlt", hlt], ["clt", clt]]:
		var src = d.get(pair[0], {})
		if src is Dictionary:
			(pair[1] as Dictionary)["gal"] = float(src.get("gal", 0.0))
			(pair[1] as Dictionary)["water"] = str(src.get("water", "city"))
			(pair[1] as Dictionary)["ppm"] = float(src.get("ppm", BrewSalts.IN_WATER.get(str(src.get("water", "city")), ["", 0.0])[1]))
			(pair[1] as Dictionary)["read"] = bool(src.get("read", false))
	ppm_seed = int(d.get("ppm_seed", randi()))
	changed.emit()

func reset() -> void:
	connected = {"city": true}
	selected = "city"
	hlt = {"gal": 0.0, "water": "city", "ppm": 0.0, "read": false}
	clt = {"gal": 0.0, "water": "city", "ppm": 0.0, "read": false}
	ppm_seed = randi()
	changed.emit()
