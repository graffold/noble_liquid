# brew_town_tasting.gd — static helper (no autoload; call BrewTownTasting.xxx).
#
# The TWO-AXIS TASTING BRIDGE for Brew Town USA (Phase 2). Turns a real player
# beer into the competition read:
#   • TASTE     (0-100) — hedonic execution: cleanliness, freshness, ingredients.
#                          What the taproom CROWD buys. Category-independent.
#   • TO-STYLE  (0-100) — how well the beer's ABV/IBU/SRM/body hit the ENTERED
#                          category's target window. What competition JUDGES medal.
#
# National medals are TO-STYLE driven — a delicious-but-off-style beer is a trap.
# The `diagnostics()` call names exactly WHY a beer misses (too pale, under-
# bittered…) — the raw material for the summit's info-warfare in Phase 3.
class_name BrewTownTasting

# Competition category (BrewTownUSA catalog) -> nearest BeerStyleDatabase style
# name (which carries the ABV/IBU/SRM/sweetness target window). Best-effort for
# categories the style DB doesn't model exactly.
const CATEGORY_TO_STYLE := {
	"West Coast IPA": "American IPA", "Hazy IPA": "New England IPA", "American Light Lager": "American Light Lager",
	"Double IPA": "Double IPA", "Session IPA": "American Pale Ale", "Cold IPA": "American IPA",
	"Black IPA": "American IPA", "Red IPA": "American Amber Ale", "Imperial Hazy IPA": "Milkshake IPA",
	"American Pale Ale": "American Pale Ale", "Amber Ale": "American Amber Ale", "Blonde Ale": "Blonde Ale",
	"Kolsch": "Kölsch", "Cream Ale": "Cream Ale", "ESB": "ESB", "California Common": "American Amber Ale",
	"German Pilsner": "Pilsner (German)", "Czech Pilsner": "Czech Pale Lager", "Helles": "Helles Lager",
	"Vienna Lager": "Märzen", "Oktoberfest": "Märzen", "Munich Dunkel": "Czech Dark Lager",
	"Schwarzbier": "Czech Dark Lager", "Bock": "Czech Dark Lager", "Doppelbock": "Czech Dark Lager",
	"Mexican Lager": "American Lager", "Rauchbier": "Märzen", "Eisbock": "Czech Dark Lager",
	"Baltic Porter": "American Porter", "Hefeweizen": "Hefeweizen", "American Wheat": "American Wheat",
	"Witbier": "Belgian Witbier", "Dunkelweizen": "Hefeweizen", "Weizenbock": "Hefeweizen",
	"American Stout": "American Stout", "Oatmeal Stout": "Oatmeal Stout", "Milk Stout": "American Stout",
	"Irish Dry Stout": "Dry Irish Stout", "Porter": "American Porter", "Brown Ale": "American Brown Ale",
	"Imperial Stout": "American Stout", "Barrel-Aged Imperial Stout": "Barrel-Aged Stout",
	"American Barleywine": "American Barleywine", "English Barleywine": "English Barleywine",
	"Wee Heavy": "Old Ale", "Old Ale": "Old Ale", "Saison": "Saison", "Belgian Blonde": "Belgian Tripel",
	"Belgian Dubbel": "Belgian Dubbel", "Belgian Tripel": "Belgian Tripel", "Belgian Quad": "Belgian Dark Strong",
	"Belgian Golden Strong": "Belgian Tripel", "Biere de Garde": "Saison", "Brett Saison": "Saison",
	"Gose": "Gose", "Berliner Weisse": "Berliner Weisse", "Fruited Kettle Sour": "Fruited Sour",
	"Flanders Red": "Barrel-Aged Sour", "Oud Bruin": "Barrel-Aged Sour", "Gueuze": "Barrel-Aged Sour",
	"Fruited Lambic": "Fruited Sour", "Fruit Beer": "Fruited Sour", "Pastry Stout": "Pastry Stout",
	"Coffee Beer": "American Stout", "Fresh-Hop IPA": "Wet-Hopped IPA", "Pumpkin Ale": "Pumpkin Ale",
	"Chili Beer": "American Amber Ale", "Herb-Spice Beer": "American Amber Ale", "Grodziskie": "American Wheat",
	"Kentucky Common": "American Amber Ale",
}


## The game style whose target window a category is judged against.
static func style_for_category(category: String) -> String:
	return str(CATEGORY_TO_STYLE.get(category, category))


## TO-STYLE fidelity (0-100): the beer's numbers vs the ENTERED category's window.
## Mirrors BeerQualityCalculator's style-match weights (ABV 8 / IBU 8 / SRM 7 /
## sweetness 7 = 30) rescaled to 100.
static func style_fidelity(abv: float, ibu: float, srm: float, body: float, category: String) -> float:
	var style = BeerStyleDatabase.get_style(style_for_category(category))
	if style == null:
		return 60.0  # unknown envelope — neutral, don't unfairly punish
	# body < 0 means "unknown" (e.g. BrewLog stores no body) — assume on-style so we
	# only judge measurable axes rather than faking a value that skews dry styles.
	var b := body
	if b < 0.0:
		b = (style.sweetness_min + style.sweetness_max) / 2.0
	var pts := 0.0
	pts += _score_range(abv, style.abv_min, style.abv_max, 8.0)
	pts += _score_range(ibu, float(style.ibu_min), float(style.ibu_max), 8.0)
	pts += _score_range(srm, float(style.srm_min), float(style.srm_max), 7.0)
	pts += MashCalculator.sweetness_style_match(b, style.sweetness_min, style.sweetness_max) * 7.0
	return clampf(pts / 30.0 * 100.0, 0.0, 100.0)


## Full competition read for a finished batch entered in `category`.
## Returns { category, taste, to_style, grade, is_trap, diagnostics }.
static func evaluate_batch(batch, category: String) -> Dictionary:
	var full = BeerQualityCalculator.score(batch)
	# Taste = execution axis (process + freshness + ingredients), rescaled 0-100.
	var taste := clampf((full.process_score + full.freshness_score + full.ingredient_score) / 70.0 * 100.0, 0.0, 100.0)
	var to_style := style_fidelity(batch.actual_abv, batch.actual_ibu, batch.actual_srm, batch.body_score, category)
	return _assemble(category, taste, to_style,
		batch.actual_abv, batch.actual_ibu, batch.actual_srm, batch.body_score)


## Read straight from a BeerRecipe (uses its estimates; taste must be supplied
## from a finished batch's quality, since a recipe on paper has no execution yet).
static func evaluate_recipe(recipe: BeerRecipe, category: String, taste: float = -1.0) -> Dictionary:
	var abv := recipe.estimated_abv()
	var ibu := recipe.estimated_ibu()
	var srm := recipe.estimated_srm()
	var body := recipe.get_body_score()
	var to_style := style_fidelity(abv, ibu, srm, body, category)
	var t := taste if taste >= 0.0 else to_style  # fallback: paper beer, no execution read
	return _assemble(category, t, to_style, abv, ibu, srm, body)


## Evaluate a stored beer RECORD against a category. A record carries the numbers
## a BrewLog batch has: { abv, ibu, srm, body?, quality?(0-100), style_match?(0-30) }.
## Taste is derived from the batch's execution (quality minus its style component).
static func evaluate_record(rec: Dictionary, category: String) -> Dictionary:
	var abv := float(rec.get("abv", 0.0))
	var ibu := float(rec.get("ibu", 0.0))
	var srm := float(rec.get("srm", 0.0))
	var body := float(rec.get("body", -1.0))   # -1 = unknown (BrewLog stores no body)
	var to_style := style_fidelity(abv, ibu, srm, body, category)
	var taste: float
	if rec.has("quality") and rec.has("style_match"):
		taste = clampf((float(rec["quality"]) - float(rec["style_match"])) / 70.0 * 100.0, 0.0, 100.0)
	else:
		taste = float(rec.get("taste", to_style))
	return _assemble(category, taste, to_style, abv, ibu, srm, body)

## For each style, pick the player's BEST-to-style beer from `records`, returning
## { style -> { to_style, taste, grade, is_trap, diagnostics, name } } ready to feed
## the summit as player_beers. records: [{ name, abv, ibu, srm, body?, quality?, style_match? }]
static func best_player_entries(records: Array, styles: Array) -> Dictionary:
	var out: Dictionary = {}
	for st in styles:
		var best: Dictionary = {}
		for rec in records:
			var read := evaluate_record(rec, st)
			read["name"] = str(rec.get("name", "Your beer"))
			if best.is_empty() or read["to_style"] > best["to_style"]:
				best = read
		if not best.is_empty():
			out[st] = best
	return out


static func _assemble(category: String, taste: float, to_style: float, abv: float, ibu: float, srm: float, body: float) -> Dictionary:
	return {
		"category": category,
		"taste": taste,
		"to_style": to_style,
		"grade": grade_for(to_style),
		"is_trap": taste >= 75.0 and to_style <= 60.0,   # delicious but off-style
		"diagnostics": diagnostics(abv, ibu, srm, body, category),
	}


## Expert diagnostics: which attributes fall OUTSIDE the category window, and how.
## These are the "flaws" the summit surfaces (knowledge-gated) in Phase 3.
static func diagnostics(abv: float, ibu: float, srm: float, body: float, category: String) -> Array:
	var out: Array = []
	var style = BeerStyleDatabase.get_style(style_for_category(category))
	if style == null:
		return out
	_flag(out, abv, style.abv_min, style.abv_max, "too weak for the style", "too boozy for the style")
	_flag(out, ibu, float(style.ibu_min), float(style.ibu_max), "under-bittered", "too bitter for the style")
	_flag(out, srm, float(style.srm_min), float(style.srm_max), "too pale in color", "too dark in color")
	if body >= 0.0:   # only flag body when we actually know it
		_flag(out, body, style.sweetness_min, style.sweetness_max, "too thin-bodied / dry", "too sweet / heavy")
	return out


static func grade_for(to_style: float) -> String:
	if to_style >= 90.0: return "Dead-on style"
	if to_style >= 75.0: return "Solidly to-style"
	if to_style >= 60.0: return "Slightly off-style"
	if to_style >= 40.0: return "Off-style"
	return "Wrong category"


static func _flag(out: Array, val: float, lo: float, hi: float, under_msg: String, over_msg: String) -> void:
	# Only flag a MEANINGFUL miss (>10% of the window outside), so borderline
	# beers don't read as flawed.
	var window: float = maxf(hi - lo, 0.001)
	if val < lo - window * 0.1:
		out.append(under_msg)
	elif val > hi + window * 0.1:
		out.append(over_msg)


static func _score_range(actual: float, rmin: float, rmax: float, max_pts: float) -> float:
	if actual >= rmin and actual <= rmax:
		return max_pts
	var range_size: float = maxf(rmax - rmin, 0.001)
	var midpoint := (rmin + rmax) / 2.0
	var distance := absf(actual - midpoint) - range_size / 2.0
	var deduct := clampf(distance / (range_size * 0.5), 0.0, 1.0) * max_pts
	return maxf(0.0, max_pts - deduct)
