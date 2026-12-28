# beer_style_database.gd
# Static registry of every beer style in Liquid Bliss.
class_name BeerStyleDatabase

enum YeastFamily { PACIFIC_HOP, COPPER_RIDGE, PUB_CLASSIC, FOGBREAK, OLD_COUNTRY, BAVARIAN_WHEAT, ABBEY_GOLD, TURBO }

class BeerStyle:
	var style_name: String = ""
	var yeast: int = 0
	var abv_min: float = 0.0; var abv_max: float = 0.0
	var ibu_min: int = 0;     var ibu_max: int = 0
	var srm_min: int = 0;     var srm_max: int = 0
	var sweetness_min: float = 0.0; var sweetness_max: float = 0.0
	var pop_maple_meadows: int = 5; var pop_the_heights: int = 5
	var pop_clonewood: int = 5;     var pop_vista_point: int = 5
	var pop_crystal_oasis: int = 5
	var flavor_notes: String = ""
	# ── Target turbidity (true-to-brand clarity) ──
	# 0.0 = crystal clear (lagers, pilsners)
	# 1.0 = full haze (NEIPAs, milkshake IPAs)
	# Beers filtered outside this range lose quality points.
	var turbidity_min: float = 0.0
	var turbidity_max: float = 0.15  # default: most styles want fairly clear beer
	# ── Target carbonation (volumes of CO2, force-carbonated in the bright tank) ──
	# Every style's floor is 2.0 — this brewery always force-carbs and kegs, so
	# even traditionally soft, cask-conditioned English ales get served livelier
	# than a real hand-pulled pint would be. See _build_carb_data() below.
	var carb_min: float = 2.2
	var carb_max: float = 2.5

	func overall_popularity() -> float:
		return (pop_maple_meadows + pop_the_heights + pop_clonewood + pop_vista_point + pop_crystal_oasis) / 5.0

	func popularity_for_borough(borough: int) -> int:
		match borough:
			0: return pop_maple_meadows
			1: return pop_the_heights
			2: return pop_clonewood
			3: return pop_vista_point
			4: return pop_crystal_oasis
		return 5

static var _all_styles: Array = []
static var _lookup: Dictionary = {}

static func _make(n:String,y:int,amin:float,amax:float,imin:int,imax:int,smin:int,smax:int,swmin:float,swmax:float,pmm:int,pth:int,pcl:int,pvp:int,pco:int,fn:String="") -> BeerStyle:
	var s = BeerStyle.new()
	s.style_name=n; s.yeast=y; s.abv_min=amin; s.abv_max=amax
	s.ibu_min=imin; s.ibu_max=imax; s.srm_min=smin; s.srm_max=smax
	s.sweetness_min=swmin; s.sweetness_max=swmax
	s.pop_maple_meadows=pmm; s.pop_the_heights=pth; s.pop_clonewood=pcl
	s.pop_vista_point=pvp; s.pop_crystal_oasis=pco; s.flavor_notes=fn
	return s

static func all_styles() -> Array:
	if _all_styles.is_empty():
		_build()
	return _all_styles

static func get_style(style_name: String) -> BeerStyle:
	if _lookup.is_empty():
		_build()
	return _lookup.get(style_name, null)

static func get_styles_by_yeast(yeast: int) -> Array:
	var result = []
	for s in all_styles():
		if s.yeast == yeast:
			result.append(s)
	return result

static func get_top_styles_for_borough(borough: int, count: int = 5) -> Array:
	var sorted = all_styles().duplicate()
	sorted.sort_custom(func(a,b): return a.popularity_for_borough(borough) > b.popularity_for_borough(borough))
	return sorted.slice(0, min(count, sorted.size()))

static func _build():
	var PH = YeastFamily.PACIFIC_HOP      # Clean/hoppy American ale
	var CR = YeastFamily.COPPER_RIDGE      # Dark/malty American ale
	var PC = YeastFamily.PUB_CLASSIC       # English ale
	var FB = YeastFamily.FOGBREAK          # Hazy / NEIPA
	var OC = YeastFamily.OLD_COUNTRY       # German/Czech/American lager
	var BW = YeastFamily.BAVARIAN_WHEAT    # German wheat ale
	var AG = YeastFamily.ABBEY_GOLD        # Belgian ale
	_all_styles = [
		# ── Pacific Hoppy (Clean / Hoppy American) ─────────────────────────────
		_make("American Wheat",PH,4.0,5.5,15,30,3,6,0.25,0.50,6,6,7,6,4,"Citrusy; soft wheat character"),
		_make("Blonde Ale",PH,4.0,5.5,15,28,3,6,0.25,0.50,6,5,8,6,4,"Balanced floral; light citrus"),
		_make("American Pale Ale",PH,4.5,6.2,30,50,4,10,0.10,0.35,6,8,6,8,6,"Floral or citrus expression"),
		_make("American IPA",PH,5.5,7.5,40,70,4,10,0.05,0.25,5,10,5,8,7,"Dank; piney; citrus; tropical"),
		_make("Wet-Hopped IPA",PH,5.5,7.5,40,65,4,9,0.05,0.25,5,9,4,8,8,"Fresh-hop; grassy; green; juicy — uses just-picked hops"),
		_make("Double IPA",PH,7.5,10.0,60,100,4,12,0.05,0.25,3,9,2,7,9,"Big hop flavor; citrus/dank"),
		_make("American Sour (Kettle Sour)",PH,3.5,5.5,5,15,2,6,0.05,0.30,5,9,4,6,7,"Tart citrus or fruit"),
		_make("Fruited Sour",PH,4.0,6.0,5,15,2,10,0.25,0.55,4,10,3,6,9,"Fruit-heavy; bright acidity"),
		_make("Cream Ale",PH,4.2,5.6,8,20,2,5,0.15,0.40,6,4,8,6,4,"Mild floral; light hop"),

		# ── Copper Ridge (Dark / Malty American) ─────────────────────────────
		_make("American Amber Ale",CR,4.5,6.2,25,40,10,17,0.30,0.55,7,5,8,7,5,"Balanced malt/hop"),
		_make("American Brown Ale",CR,4.3,6.2,20,30,18,35,0.35,0.60,8,4,7,8,5,"Earthy; mild dank"),
		_make("American Stout",CR,5.0,7.0,35,60,30,40,0.25,0.55,6,6,5,8,9,"Roast-forward; earthy hops"),
		_make("American Porter",CR,4.8,6.5,25,50,22,40,0.30,0.60,7,5,6,9,7,"Classic porter; neutral hops"),
		_make("American Barleywine",CR,8.0,12.0,50,100,10,20,0.25,0.55,4,6,3,10,8,"Fruity or citrus-forward"),
		_make("Pastry Stout",CR,8.0,14.0,20,60,30,40,0.60,0.90,3,10,2,5,10,"Sweet; fruity; dessert-like"),
		_make("Barrel-Aged Stout",CR,10.0,15.0,30,70,30,40,0.30,0.65,4,7,2,7,10,"Roast; oak; mild hops"),
		_make("Pumpkin Ale",CR,5.0,8.0,15,25,9,20,0.40,0.65,7,5,6,8,6,"Pumpkin; cinnamon; nutmeg; clove — autumn spice"),

		# ── Fogbreak (Hazy / NEIPA) ──────────────────────────────────────────
		_make("New England IPA",FB,6.0,8.0,20,50,3,7,0.20,0.45,4,10,3,7,8,"Citrus; tropical; juicy"),
		_make("Milkshake IPA",FB,6.0,8.0,20,40,4,10,0.50,0.80,3,10,2,5,8,"Sweet; fruity; creamy"),

		# ── Pub Classic (English Ale) ────────────────────────────────────────
		_make("Ordinary Bitter",PC,3.2,4.2,20,35,4,12,0.20,0.45,7,4,6,10,5,"Floral; earthy; balanced"),
		_make("Best Bitter",PC,3.8,4.8,25,40,5,14,0.20,0.45,7,4,6,10,5,"Floral; earthy; balanced"),
		_make("ESB",PC,4.6,6.2,30,50,6,14,0.25,0.50,7,5,6,10,6,"Balanced; mild floral hops"),
		_make("English Pale Ale",PC,4.5,5.5,20,40,4,10,0.20,0.45,7,5,6,10,6,"Floral; earthy; classic"),
		_make("English IPA",PC,5.0,7.0,35,60,6,14,0.15,0.40,6,6,5,10,7,"Dank; earthy; low citrus"),
		_make("English Porter",PC,4.0,5.4,18,35,20,30,0.30,0.55,7,5,5,10,7,"Classic porter; earthy hops"),
		_make("Oatmeal Stout",PC,4.2,5.9,25,40,22,40,0.40,0.70,6,5,5,10,8,"Smooth; roast-forward"),
		_make("Irish Red Ale",PC,3.8,5.0,18,28,9,14,0.25,0.50,7,4,7,9,6,"Toffee; toast; a dry hint of roast"),
		_make("Dry Irish Stout",PC,4.0,5.0,25,45,25,40,0.10,0.30,6,4,5,9,7,"Roasty; coffee; dry finish"),
		_make("English Barleywine",PC,8.0,12.0,35,70,8,22,0.35,0.65,5,6,3,10,9,"Dark fruit; mild citrus"),
		_make("Old Ale",PC,6.0,9.0,30,60,10,22,0.35,0.70,6,5,4,10,8,"Oxidized fruit; mild hops"),
		_make("Winter Warmer",PC,6.0,8.5,20,40,17,30,0.40,0.65,7,5,4,8,8,"Spiced; malty; dark fruit; festive"),

		# ── Old Country Lager (German/Czech/American Lager) ──────────────────
		_make("American Light Lager",OC,3.5,4.5,8,12,2,3,0.10,0.30,4,3,10,4,2,"Neutral; very low hop flavor"),
		_make("American Lager",OC,4.2,5.2,8,18,2,4,0.10,0.35,5,4,9,5,3,"Light floral; mild hop"),
		_make("Kölsch",OC,4.4,5.2,18,30,3,5,0.10,0.30,5,4,9,7,5,"Neutral; very low hop flavor"),
		_make("Helles Lager",OC,4.7,5.4,16,22,3,5,0.20,0.45,5,3,10,6,4,"Very mild hop flavor"),
		_make("Pilsner (German)",OC,4.5,5.2,25,45,2,4,0.05,0.25,5,4,9,7,5,"Noble hops; crisp; floral"),
		_make("Märzen",OC,5.0,6.0,18,25,7,14,0.30,0.55,7,5,8,7,6,"Malt-forward; mild noble hops"),
		_make("Berliner Weisse",OC,2.8,3.8,3,8,2,4,0.05,0.25,5,8,4,6,7,"Tart; citrus; fruit"),
		_make("Gose",OC,4.0,5.5,5,12,3,6,0.10,0.35,6,9,4,6,7,"Tart; citrus; saline"),
		_make("Czech Pale Lager",OC,3.0,4.1,20,35,3,6,0.15,0.40,6,4,8,7,5,"Noble hops; bready; crisp"),
		_make("Czech Amber Lager",OC,4.4,5.8,20,35,10,16,0.30,0.55,7,4,8,8,6,"Bready malt; noble hops; caramel"),
		_make("Irish Amber Lager",OC,4.2,5.4,16,26,9,15,0.25,0.50,7,4,8,8,5,"Light toast; caramel; clean finish"),
		_make("Czech Dark Lager",OC,4.4,5.8,18,34,17,35,0.35,0.65,7,4,7,9,6,"Rich malt; toast; noble hops"),

		# ── Bavarian Wheat (German Wheat Ale) ────────────────────────────────
		_make("Hefeweizen",BW,4.3,5.6,8,15,2,6,0.30,0.55,7,6,8,7,5,"Banana; clove; light citrus"),

		# ── Abbey Gold (Belgian Ale) ─────────────────────────────────────────
		_make("Saison",AG,5.0,7.5,20,35,4,8,0.05,0.25,10,7,5,7,8,"Spicy; citrus; floral"),
		_make("Belgian Witbier",AG,4.5,5.5,10,20,2,4,0.20,0.50,8,6,6,7,6,"Citrus; spice; wheat"),
		_make("Belgian Dubbel",AG,6.0,7.6,15,25,10,17,0.35,0.65,9,6,5,8,7,"Dark fruit; mild spice"),
		_make("Belgian Tripel",AG,7.5,9.5,20,40,4,7,0.15,0.45,9,7,4,9,7,"Citrus; spice; fruity"),
		_make("Belgian Dark Strong",AG,8.0,12.0,20,35,12,22,0.35,0.70,8,6,3,10,7,"Dark fruit; mild spice"),
		_make("Barrel-Aged Sour",AG,6.0,10.0,5,15,3,15,0.05,0.35,5,8,2,6,10,"Tart; oak; fruit"),
	]
	for s in _all_styles:
		_lookup[s.style_name] = s
	# Not a beer, so it's looked up by name but left out of all_styles(): the malt-and-hops recipe
	# pages, brewer talk and FEST quizzes that walk that list have nothing to say about it.
	_lookup["Hard Seltzer"] = _make("Hard Seltzer",YeastFamily.TURBO,4.0,8.0,0,5,0,2,0.0,0.15,5,9,7,4,8,"Clean; bubbly; tastes like whatever you put in it")
	_build_turbidity_data()
	_build_mash_data()
	_build_carb_data()

# ─── Turbidity Data ─────────────────────────────────────────────────────────
# Per-style target turbidity range (0.0 = crystal clear, 1.0 = full haze).
# Beers must be filtered to land within this range for "true to brand" clarity.
#
# Guideline:
#   0.00–0.05  Brilliant (light lagers, pilsners)
#   0.05–0.15  Clear (most ales, amber, brown)
#   0.15–0.30  Slight haze acceptable (wheat beers, saisons, sours)
#   0.50–0.80  Intentionally hazy (NEIPAs, milkshake IPAs)
#   0.80–1.00  Full haze (heavily fruited hazies)

static func _set_turbidity(style_name: String, t_min: float, t_max: float) -> void:
	var s = _lookup.get(style_name, null)
	if s != null:
		s.turbidity_min = t_min
		s.turbidity_max = t_max

static func _build_turbidity_data() -> void:
	# ── Lagers — crystal clear ───────────────────────────────────────────
	_set_turbidity("American Light Lager",    0.00, 0.03)
	_set_turbidity("American Lager",          0.00, 0.05)
	_set_turbidity("Kölsch",                  0.00, 0.05)
	_set_turbidity("Helles Lager",            0.00, 0.05)
	_set_turbidity("Pilsner (German)",        0.00, 0.03)
	_set_turbidity("Märzen",                  0.00, 0.08)
	_set_turbidity("Czech Pale Lager",        0.00, 0.05)
	_set_turbidity("Czech Amber Lager",       0.00, 0.08)
	_set_turbidity("Irish Amber Lager",       0.00, 0.08)
	_set_turbidity("Irish Red Ale",           0.03, 0.12)
	_set_turbidity("Czech Dark Lager",        0.00, 0.08)

	# ── Clean ales — clear to slight haze ────────────────────────────────
	_set_turbidity("Hard Seltzer",            0.00, 0.10)
	_set_turbidity("American Wheat",          0.10, 0.25)
	_set_turbidity("Blonde Ale",              0.02, 0.10)
	_set_turbidity("American Pale Ale",       0.02, 0.12)
	_set_turbidity("American IPA",            0.03, 0.15)
	_set_turbidity("Double IPA",              0.03, 0.15)
	_set_turbidity("Cream Ale",               0.00, 0.08)
	_set_turbidity("American Sour (Kettle Sour)", 0.05, 0.20)
	_set_turbidity("Fruited Sour",            0.10, 0.35)

	# ── Dark / malty ales — moderate haze acceptable ─────────────────────
	_set_turbidity("American Amber Ale",      0.03, 0.12)
	_set_turbidity("American Brown Ale",      0.03, 0.15)
	_set_turbidity("American Stout",          0.05, 0.20)
	_set_turbidity("American Porter",         0.05, 0.18)
	_set_turbidity("American Barleywine",     0.05, 0.20)
	_set_turbidity("Pastry Stout",            0.10, 0.35)
	_set_turbidity("Barrel-Aged Stout",       0.05, 0.25)

	# ── Fogbreak (Hazy) — WANTS haze ────────────────────────────────────
	_set_turbidity("New England IPA",         0.55, 0.90)
	_set_turbidity("Milkshake IPA",           0.65, 0.95)

	# ── English ales — clear to light haze ───────────────────────────────
	_set_turbidity("Ordinary Bitter",         0.02, 0.10)
	_set_turbidity("Best Bitter",             0.02, 0.10)
	_set_turbidity("ESB",                     0.03, 0.12)
	_set_turbidity("English Pale Ale",        0.02, 0.12)
	_set_turbidity("English IPA",             0.03, 0.15)
	_set_turbidity("English Porter",          0.05, 0.18)
	_set_turbidity("Oatmeal Stout",           0.08, 0.25)
	_set_turbidity("English Barleywine",      0.05, 0.20)
	_set_turbidity("Old Ale",                 0.05, 0.20)

	# ── German wheat — haze is part of the style ────────────────────────
	_set_turbidity("Hefeweizen",              0.30, 0.60)

	# ── Belgian ales — varies widely ────────────────────────────────────
	_set_turbidity("Saison",                  0.10, 0.30)
	_set_turbidity("Belgian Witbier",         0.30, 0.55)
	_set_turbidity("Belgian Dubbel",          0.05, 0.18)
	_set_turbidity("Belgian Tripel",          0.03, 0.12)
	_set_turbidity("Belgian Dark Strong",     0.05, 0.20)
	_set_turbidity("Barrel-Aged Sour",        0.10, 0.30)

	# ── Sour / tart — some haze expected ────────────────────────────────
	_set_turbidity("Berliner Weisse",         0.10, 0.30)
	_set_turbidity("Gose",                    0.10, 0.30)

# ─── Carbonation Data ───────────────────────────────────────────────────────
# Per-style target carbonation range, in volumes of CO2 (see co2_supply.gd for
# what a "volume" costs in real CO2 weight). Landing inside the range should
# read as "true to brand"; outside it costs quality points the same way an
# off-turbidity beer does (see turbidity_style_match() in filtering_system.gd
# for the falloff shape this will reuse).
#
# Every style is floored at 2.0 volumes — this brewery always force-carbonates
# and kegs, so even a traditionally soft, cask-conditioned English ale gets
# served livelier here than a real hand-pulled pint would be.
#
# Guideline (real-world, keg-served):
#   2.0–2.3   Soft      — English ales, stouts, porters, barleywines
#   2.3–2.6   Standard  — most American ales, ambers, lagers
#   2.6–3.0   Lively    — sours, saisons, Belgian ales, tart wheat beers
#   3.0–3.6   Bright    — hefeweizen and other big wheat/Belgian styles

## Extra volumes added to each side of every style's range below. A force-carb
## lands within ±0.3 vol of the range's midpoint (BrightTank._finish_carbonation),
## so a range needs to be at least 0.6 wide for a normal run to stay on-style.
const CARB_RANGE_PAD: float = 0.15
## …and narrow styles get padded further until they're at least this wide.
const CARB_RANGE_MIN_WIDTH: float = 0.6

static func _set_carb(style_name: String, c_min: float, c_max: float) -> void:
	var s = _lookup.get(style_name, null)
	if s != null:
		var pad: float = maxf(CARB_RANGE_PAD, (CARB_RANGE_MIN_WIDTH - (c_max - c_min)) / 2.0)
		s.carb_min = c_min - pad
		s.carb_max = c_max + pad

static func _build_carb_data() -> void:
	# ── Pacific Hoppy (Clean / Hoppy American) ───────────────────────────
	_set_carb("Hard Seltzer",                  2.7, 3.0)
	_set_carb("American Wheat",                2.4, 2.7)
	_set_carb("Blonde Ale",                    2.3, 2.6)
	_set_carb("American Pale Ale",              2.2, 2.6)
	_set_carb("American IPA",                   2.2, 2.6)
	_set_carb("Wet-Hopped IPA",                 2.2, 2.5)
	_set_carb("Double IPA",                     2.1, 2.5)
	_set_carb("American Sour (Kettle Sour)",    2.6, 3.0)
	_set_carb("Fruited Sour",                   2.6, 3.0)
	_set_carb("Cream Ale",                      2.5, 2.8)

	# ── Copper Ridge (Dark / Malty American) ─────────────────────────────
	_set_carb("American Amber Ale",             2.2, 2.5)
	_set_carb("American Brown Ale",             2.1, 2.4)
	_set_carb("American Stout",                 2.0, 2.3)
	_set_carb("American Porter",                2.0, 2.3)
	_set_carb("American Barleywine",            2.0, 2.3)
	_set_carb("Pastry Stout",                   2.2, 2.5)
	_set_carb("Barrel-Aged Stout",              2.0, 2.2)
	_set_carb("Pumpkin Ale",                    2.2, 2.5)

	# ── Fogbreak (Hazy / NEIPA) ───────────────────────────────────────────
	_set_carb("New England IPA",                2.4, 2.7)
	_set_carb("Milkshake IPA",                  2.3, 2.6)

	# ── Pub Classic (English Ale) — softest styles, still floored at 2.0 ──
	_set_carb("Ordinary Bitter",                2.0, 2.2)
	_set_carb("Best Bitter",                    2.0, 2.2)
	_set_carb("ESB",                            2.0, 2.3)
	_set_carb("English Pale Ale",               2.0, 2.3)
	_set_carb("English IPA",                    2.1, 2.4)
	_set_carb("English Porter",                 2.0, 2.2)
	_set_carb("Oatmeal Stout",                  2.0, 2.2)
	_set_carb("Dry Irish Stout",                2.0, 2.2)
	_set_carb("English Barleywine",             2.0, 2.3)
	_set_carb("Old Ale",                        2.0, 2.3)
	_set_carb("Winter Warmer",                  2.1, 2.4)

	# ── Old Country Lager (German/Czech/American Lager) ──────────────────
	_set_carb("American Light Lager",           2.5, 2.8)
	_set_carb("American Lager",                 2.4, 2.7)
	_set_carb("Kölsch",                         2.4, 2.7)
	_set_carb("Helles Lager",                   2.4, 2.6)
	_set_carb("Pilsner (German)",               2.5, 2.8)
	_set_carb("Märzen",                         2.3, 2.6)
	_set_carb("Berliner Weisse",                2.8, 3.2)
	_set_carb("Gose",                           2.6, 3.0)
	_set_carb("Czech Pale Lager",               2.4, 2.7)
	_set_carb("Czech Amber Lager",              2.3, 2.6)
	_set_carb("Irish Amber Lager",              2.3, 2.6)
	_set_carb("Irish Red Ale",                  2.1, 2.5)
	_set_carb("Czech Dark Lager",               2.2, 2.5)

	# ── Bavarian Wheat (German Wheat Ale) ────────────────────────────────
	_set_carb("Hefeweizen",                     3.0, 3.6)

	# ── Abbey Gold (Belgian Ale) ─────────────────────────────────────────
	_set_carb("Saison",                         2.8, 3.4)
	_set_carb("Belgian Witbier",                2.6, 3.0)
	_set_carb("Belgian Dubbel",                 2.3, 2.7)
	_set_carb("Belgian Tripel",                 2.5, 2.9)
	_set_carb("Belgian Dark Strong",            2.3, 2.7)
	_set_carb("Barrel-Aged Sour",               2.6, 3.0)

# ─── Mash Data ──────────────────────────────────────────────────────────────
# Per-style recommended mash temperature (°F) and mash thickness (qt/lb).
#
# Mash Temperature:
#   148°F = very dry / fermentable (light lagers, saisons, sours)
#   152°F = balanced (pale ales, IPAs, wheats)
#   156°F = full-bodied / sweet (stouts, porters, pastry styles)
#   158°F = maximum sweetness (milkshake, pastry stout)
#
# Mash Thickness (quarts of water per pound of grain):
#   Thin   1.75–2.00 qt/lb → more enzyme mobility, drier finish, lagers
#   Medium 1.25–1.50 qt/lb → balanced, standard for most ales
#   Thick  1.00–1.25 qt/lb → less enzyme mobility, fuller body, big beers

class MashProfile:
	var recommended_temp_f: float = 152.0
	var mash_thickness_qt_lb: float = 1.50

static var _mash_data: Dictionary = {}

static func _mash(temp: float, thickness: float) -> MashProfile:
	var m = MashProfile.new()
	m.recommended_temp_f = temp
	m.mash_thickness_qt_lb = thickness
	return m

static func get_mash_profile(style_name: String) -> MashProfile:
	if _mash_data.is_empty():
		if _all_styles.is_empty():
			_build()
		else:
			_build_mash_data()
	return _mash_data.get(style_name, _mash(152.0, 1.50))

static func _build_mash_data() -> void:
	# ── American Styles ──────────────────────────────────────────────────
	#                                          Temp°F  Thickness qt/lb
	_mash_data["American Light Lager"]       = _mash(148.0, 2.00)  # bone dry, thin
	_mash_data["American Lager"]             = _mash(149.0, 1.90)  # very dry, thin
	_mash_data["American Wheat"]             = _mash(152.0, 1.50)  # balanced, medium
	_mash_data["Blonde Ale"]                 = _mash(152.0, 1.50)  # balanced, medium
	_mash_data["American Pale Ale"]          = _mash(151.0, 1.50)  # slightly dry, medium
	_mash_data["American IPA"]               = _mash(150.0, 1.50)  # dry finish, medium
	_mash_data["New England IPA"]            = _mash(154.0, 1.38)  # fuller body, med-thick
	_mash_data["Double IPA"]                 = _mash(149.0, 1.50)  # dry despite gravity
	_mash_data["American Amber Ale"]         = _mash(154.0, 1.38)  # medium body
	_mash_data["American Brown Ale"]         = _mash(154.0, 1.38)  # medium body
	_mash_data["American Stout"]             = _mash(154.0, 1.25)  # full body, thick
	_mash_data["American Porter"]            = _mash(154.0, 1.25)  # full body, thick
	_mash_data["American Barleywine"]        = _mash(153.0, 1.13)  # balanced-sweet, thick
	_mash_data["American Sour (Kettle Sour)"]= _mash(148.0, 1.75)  # very dry, thin
	_mash_data["Fruited Sour"]               = _mash(152.0, 1.50)  # balanced, medium
	_mash_data["Pastry Stout"]               = _mash(157.0, 1.00)  # very sweet, very thick
	_mash_data["Milkshake IPA"]              = _mash(156.0, 1.13)  # sweet body, thick
	_mash_data["Barrel-Aged Stout"]          = _mash(154.0, 1.13)  # medium-full, thick

	# ── English Styles ───────────────────────────────────────────────────
	_mash_data["Ordinary Bitter"]            = _mash(152.0, 1.50)  # balanced, medium
	_mash_data["Best Bitter"]                = _mash(152.0, 1.50)  # balanced, medium
	_mash_data["ESB"]                        = _mash(153.0, 1.38)  # balanced-full, medium
	_mash_data["English Pale Ale"]           = _mash(152.0, 1.50)  # balanced, medium
	_mash_data["English IPA"]                = _mash(151.0, 1.50)  # slightly dry, medium
	_mash_data["English Porter"]             = _mash(154.0, 1.25)  # full body, thick
	_mash_data["Oatmeal Stout"]              = _mash(156.0, 1.25)  # sweet/creamy, thick
	_mash_data["English Barleywine"]         = _mash(154.0, 1.13)  # full body, thick
	_mash_data["Old Ale"]                    = _mash(155.0, 1.13)  # full body, thick

	# ── German Styles ────────────────────────────────────────────────────
	_mash_data["Kölsch"]                     = _mash(149.0, 1.88)  # dry/crisp, thin
	_mash_data["Helles Lager"]               = _mash(152.0, 1.75)  # balanced, thin-med
	_mash_data["Pilsner (German)"]           = _mash(149.0, 1.88)  # very crisp, thin
	_mash_data["Märzen"]                     = _mash(154.0, 1.50)  # medium-full, medium
	_mash_data["Hefeweizen"]                 = _mash(153.0, 1.50)  # balanced, medium
	_mash_data["Berliner Weisse"]            = _mash(148.0, 1.88)  # bone dry, thin
	_mash_data["Gose"]                       = _mash(149.0, 1.75)  # dry, thin

	# ── Czech Styles ─────────────────────────────────────────────────────
	_mash_data["Czech Pale Lager"]           = _mash(149.0, 1.88)  # crisp, thin
	_mash_data["Czech Amber Lager"]          = _mash(152.0, 1.63)  # balanced, med-thin
	_mash_data["Irish Amber Lager"]          = _mash(152.0, 1.63)  # balanced, med-thin
	_mash_data["Irish Red Ale"]              = _mash(152.0, 1.38)  # medium body, dry finish
	_mash_data["Czech Dark Lager"]           = _mash(154.0, 1.50)  # fuller body, medium

	# ── Belgian Styles ───────────────────────────────────────────────────
	_mash_data["Saison"]                     = _mash(148.0, 1.75)  # bone dry, thin
	_mash_data["Belgian Witbier"]            = _mash(152.0, 1.50)  # balanced, medium
	_mash_data["Belgian Dubbel"]             = _mash(154.0, 1.25)  # full body, thick
	_mash_data["Belgian Tripel"]             = _mash(149.0, 1.50)  # dry, medium
	_mash_data["Belgian Dark Strong"]        = _mash(155.0, 1.13)  # full body, very thick
	_mash_data["Barrel-Aged Sour"]           = _mash(149.0, 1.50)  # dry, medium

	_build_yeast_subs()

# ─── Yeast Substitution System ─────────────────────────────────────────────
# Each style has an ideal yeast (set in the BeerStyle.yeast field above).
# Some styles allow backup yeasts with a score penalty (0.0–1.0 as fraction).
# yeast_points() turns it into points off the finished beer's score.
#
# Example: American IPA ideal = Pacific Hoppy (nothing lost)
#          backup 1 = Pub Classic (0.05 = -3 points)
#          backup 2 = Fogbreak (0.15 = -12 points)
#
# Styles with no entry here (or empty array) = ideal yeast only, no subs.

class YeastSub:
	var family: int = 0       # YeastFamily enum value
	var penalty: float = 0.0  # 0.0–1.0 score penalty (0.05 = -5%)

static var _yeast_subs: Dictionary = {}  # { "style_name": [YeastSub, ...] }

static func _sub(fam: int, pen: float) -> YeastSub:
	var s = YeastSub.new()
	s.family = fam
	s.penalty = pen
	return s

## Get backup yeast options for a style. Returns array of YeastSub (may be empty).
static func get_yeast_subs(style_name: String) -> Array:
	if _yeast_subs.is_empty():
		if _all_styles.is_empty():
			_build()
		else:
			_build_yeast_subs()
	return _yeast_subs.get(style_name, [])

const UNSUITED_POINTS := 30.0

## Points a beer loses for its yeast (user 12-28: the more wrong, the more it costs):
## 0.05 → 3, 0.10 → 7, 0.15 → 12, 0.20 → 18, and never more than UNSUITED_POINTS.
static func yeast_points(penalty: float) -> float:
	var step := maxf(penalty, 0.0) * 20.0
	return minf(step * (step + 5.0) / 2.0, UNSUITED_POINTS)

## Check if a yeast family is allowed for a style. Returns the penalty (0.0 if ideal).
## Returns -1.0 if the yeast is NOT allowed for this style at all.
static func get_yeast_penalty(style_name: String, yeast_family: int) -> float:
	var style = get_style(style_name)
	if style == null:
		return -1.0
	# Ideal yeast = no penalty
	if style.yeast == yeast_family:
		return 0.0
	# Check substitutes
	for sub in get_yeast_subs(style_name):
		if sub.family == yeast_family:
			return sub.penalty
	if yeast_family == YeastFamily.TURBO:
		return _turbo_penalty(style)
	# Not allowed
	return -1.0

const TURBO_STRONG_ABV := 8.0

## Turbo ferments anything, and adds nothing. Right at home in a strong beer that wants a clean
## yeast; a miss in one whose flavor comes from its yeast.
static func _turbo_penalty(style: BeerStyle) -> float:
	var clean: bool = style.yeast in [YeastFamily.PACIFIC_HOP, YeastFamily.COPPER_RIDGE, YeastFamily.OLD_COUNTRY]
	var strong: bool = style.abv_max >= TURBO_STRONG_ABV
	if clean:
		return 0.0 if strong else 0.05
	return 0.10 if strong else 0.20

## Get a player-facing message for a yeast substitution penalty.
## Returns "" for the ideal yeast (no penalty), or a flavor message for backups.
## Returns a rejection message if the yeast is not allowed at all.
static func get_yeast_sub_message(style_name: String, yeast_family: int) -> String:
	var penalty = get_yeast_penalty(style_name, yeast_family)
	if penalty == 0.0:
		return ""  # Ideal yeast, no message needed
	var cost := " (−%d points)" % roundi(yeast_points(penalty) if penalty > 0.0 else UNSUITED_POINTS)
	if penalty < 0.0:
		return "This yeast can't brew this style." + cost
	elif penalty <= 0.05:
		return "Not technically true to brand, but solid." + cost
	elif penalty <= 0.10:
		return "Not true to brand, just vibes." + cost
	elif penalty <= 0.15:
		return "Bold choice... the judges won't love it." + cost
	else:
		return "The yeast said 'I'll try' but it's nervous." + cost

static func _build_yeast_subs() -> void:
	var PH = YeastFamily.PACIFIC_HOP
	var CR = YeastFamily.COPPER_RIDGE
	var PC = YeastFamily.PUB_CLASSIC
	var FB = YeastFamily.FOGBREAK
	var OC = YeastFamily.OLD_COUNTRY
	var BW = YeastFamily.BAVARIAN_WHEAT
	var AG = YeastFamily.ABBEY_GOLD

	# ── Pacific Hoppy styles ───────────────────────────────────────────────
	_yeast_subs["Hard Seltzer"]               = [_sub(PH, 0.10), _sub(OC, 0.10), _sub(CR, 0.15)]
	_yeast_subs["American Wheat"]             = [_sub(CR, 0.05), _sub(OC, 0.10)]
	_yeast_subs["Blonde Ale"]                 = [_sub(CR, 0.05), _sub(PC, 0.10)]
	_yeast_subs["American Pale Ale"]          = [_sub(PC, 0.05), _sub(FB, 0.15)]
	_yeast_subs["American IPA"]               = [_sub(PC, 0.05), _sub(FB, 0.15)]
	_yeast_subs["Double IPA"]                 = [_sub(PC, 0.05), _sub(FB, 0.15)]
	_yeast_subs["Cream Ale"]                  = [_sub(OC, 0.05), _sub(CR, 0.10)]
	# American Sour (Kettle Sour) — no subs
	# Fruited Sour — no subs

	# ── Copper Ridge styles ──────────────────────────────────────────────
	_yeast_subs["American Amber Ale"]         = [_sub(PH, 0.10), _sub(PC, 0.10)]
	_yeast_subs["American Brown Ale"]         = [_sub(PC, 0.10), _sub(PH, 0.15)]
	_yeast_subs["American Stout"]             = [_sub(PC, 0.10)]
	_yeast_subs["American Porter"]            = [_sub(PC, 0.10), _sub(PH, 0.15)]
	_yeast_subs["American Barleywine"]        = [_sub(PC, 0.15), _sub(AG, 0.20)]
	# Pastry Stout — no subs
	# Barrel-Aged Stout — no subs

	# ── Fogbreak styles ──────────────────────────────────────────────────
	_yeast_subs["New England IPA"]            = [_sub(PH, 0.20)]
	# Milkshake IPA — no subs

	# ── Pub Classic styles ───────────────────────────────────────────────
	_yeast_subs["Ordinary Bitter"]            = [_sub(CR, 0.15), _sub(PH, 0.20)]
	_yeast_subs["Best Bitter"]                = [_sub(CR, 0.15), _sub(PH, 0.20)]
	_yeast_subs["ESB"]                        = [_sub(CR, 0.10), _sub(PH, 0.15)]
	_yeast_subs["English Pale Ale"]           = [_sub(PH, 0.10)]
	_yeast_subs["English IPA"]                = [_sub(PH, 0.10), _sub(FB, 0.20)]
	_yeast_subs["English Porter"]             = [_sub(CR, 0.10)]
	_yeast_subs["Oatmeal Stout"]              = [_sub(CR, 0.10)]
	_yeast_subs["English Barleywine"]         = [_sub(CR, 0.15), _sub(AG, 0.20)]
	_yeast_subs["Old Ale"]                    = [_sub(AG, 0.15), _sub(CR, 0.20)]

	# ── Old Country Lager styles ─────────────────────────────────────────
	_yeast_subs["American Light Lager"]       = [_sub(PH, 0.15)]
	_yeast_subs["American Lager"]             = [_sub(PH, 0.15)]
	_yeast_subs["Kölsch"]                     = [_sub(PH, 0.10)]
	# Helles Lager — no subs
	# Pilsner (German) — no subs
	_yeast_subs["Märzen"]                     = [_sub(CR, 0.15)]
	_yeast_subs["Berliner Weisse"]            = [_sub(PH, 0.15)]
	_yeast_subs["Gose"]                       = [_sub(PH, 0.15)]
	# Czech Pale Lager — no subs
	_yeast_subs["Czech Amber Lager"]          = [_sub(CR, 0.20)]
	_yeast_subs["Irish Amber Lager"]          = [_sub(CR, 0.20)]
	_yeast_subs["Irish Red Ale"]              = [_sub(CR, 0.10)]
	_yeast_subs["Czech Dark Lager"]           = [_sub(CR, 0.20)]

	# ── Bavarian Wheat styles ────────────────────────────────────────────
	# Hefeweizen — no subs (banana + clove IS the style)

	# ── Abbey Gold styles ────────────────────────────────────────────────
	_yeast_subs["Saison"]                     = [_sub(PH, 0.20)]
	_yeast_subs["Belgian Witbier"]            = [_sub(BW, 0.15)]
	_yeast_subs["Belgian Dubbel"]             = [_sub(CR, 0.20)]
	# Belgian Tripel — no subs
	# Belgian Dark Strong — no subs
	# Barrel-Aged Sour — no subs
