# yeast_database.gd
# Static list of available yeasts, one per yeast family.
class_name YeastDatabase

class Yeast:
	var display_name: String = ""
	var inventory_var: String = ""   # "packet" variable in IngredientInventory
	var family: int = 0              # Matches BeerStyleDatabase.YeastFamily
	var attenuation: float = 0.75    # 0–1, how dry the yeast ferments
	var pitch_temp_f: float = 68.0
	# How much haze this yeast leaves in suspension after fermentation.
	# 0.0 = very flocculant, drops bright (lager yeast — small cells, settles clean)
	# 1.0 = very low flocculation, stays suspended (hefe, NEIPA yeast)
	var haze_contribution: float = 0.2
	# Cleanup phase properties:
	# cleanup_speed: multiplier for how fast this strain reabsorbs off-flavors.
	#   1.0 = average, >1.0 = faster cleanup, <1.0 = slower cleanup
	var cleanup_speed: float = 1.0
	# drest_temp_bump_f: degrees F to raise fermentation temp during cleanup/d-rest.
	#   This "free rise" helps yeast clean up diacetyl faster.
	var drest_temp_bump_f: float = 3.0
	# Ester / phenol character this strain expresses at its clean reference temp.
	# Array of { "note": FlavorDatabase key, "weight": float 0–1 }. Empty = clean.
	# See FlavorAssignments.yeast_notes() for how ferment temp scales these.
	var flavor_notes: Array = []
	# How strongly WARM fermentation amplifies those esters/phenols. 0 = temp-
	# stable (clean strains show nothing regardless); higher = far more
	# banana / spice when fermented hot, cleaner when fermented cold.
	var temp_sensitivity: float = 1.0

static var _yeasts: Array = []

static func _make(p_name: String, inv: String, fam: int, att: float, temp: float, haze: float = 0.2, cleanup: float = 1.0, temp_bump: float = 3.0) -> Yeast:
	var y = Yeast.new()
	y.display_name  = p_name
	y.inventory_var = inv
	y.family        = fam
	y.attenuation   = att
	y.pitch_temp_f  = temp
	y.haze_contribution = haze
	y.cleanup_speed = cleanup
	y.drest_temp_bump_f = temp_bump
	return y

static func _build() -> void:
	var PH = BeerStyleDatabase.YeastFamily.PACIFIC_HOP
	var CR = BeerStyleDatabase.YeastFamily.COPPER_RIDGE
	var PC = BeerStyleDatabase.YeastFamily.PUB_CLASSIC
	var FB = BeerStyleDatabase.YeastFamily.FOGBREAK
	var OC = BeerStyleDatabase.YeastFamily.OLD_COUNTRY
	var BW = BeerStyleDatabase.YeastFamily.BAVARIAN_WHEAT
	var AG = BeerStyleDatabase.YeastFamily.ABBEY_GOLD
	var TB = BeerStyleDatabase.YeastFamily.TURBO
	#                                                              att   temp  haze  cleanup  bump
	_yeasts = [
		_make("Pacific Hoppy",      "pacific_hop_packets",    PH, 0.78, 68.0, 0.15, 1.2, 2.0),  # Clean American — fast cleanup, small bump
		_make("Copper Ridge",     "copper_ridge_packets",   CR, 0.75, 66.0, 0.20, 1.1, 2.0),  # Malty ale — slightly fast cleanup
		_make("Pub Classic",      "pub_classic_packets",    PC, 0.73, 65.0, 0.25, 0.9, 3.0),  # English — more esters/diacetyl, slower cleanup
		_make("Fogbreak",         "fogbreak_packets",       FB, 0.76, 68.0, 0.70, 0.8, 2.0),  # NEIPA — low floc means slow cleanup
		_make("Old Country Lager","old_country_packets",    OC, 0.80, 52.0, 0.05, 0.7, 4.0),  # Lager — slowest cleanup, needs big d-rest bump
		_make("Bavarian Wheat",   "bavarian_wheat_packets", BW, 0.74, 66.0, 0.75, 0.85, 3.0), # Hefe — moderate cleanup, phenolics linger
		_make("Abbey Gold",       "abbey_gold_packets",     AG, 0.77, 70.0, 0.30, 0.9, 3.0),  # Belgian — complex esters, moderate cleanup
		_make("Turbo",            "turbo_packets",          TB, 0.85, 75.0, 0.05, 1.5, 0.0),  # Comes with its own nutrient: eats plain sugar, ferments strong + dry, no esters
	]

	# Ester / phenol character per strain. Weights mirror the malt tiers used in
	# flavor_assignments.gd: 0.25 mild · 0.40 light · 0.65 medium · 1.00 strong.
	# The three clean strains stay empty — they let the malt and hops speak.
	_set_flavor("Pacific Hoppy",     [], 0.0)
	_set_flavor("Copper Ridge",      [{"note": "nutty", "weight": 0.25}], 0.6)
	_set_flavor("Pub Classic",       [{"note": "stonefruit", "weight": 0.40}, {"note": "berry", "weight": 0.25}], 1.0)
	_set_flavor("Fogbreak",          [{"note": "stonefruit", "weight": 0.40}, {"note": "citrus", "weight": 0.25}], 1.1)
	_set_flavor("Old Country Lager", [], 0.0)
	_set_flavor("Bavarian Wheat",    [{"note": "banana", "weight": 1.00}, {"note": "clove", "weight": 0.65}], 1.4)
	_set_flavor("Abbey Gold",        [{"note": "stonefruit", "weight": 0.65}, {"note": "spicy", "weight": 0.65}], 1.3)
	_set_flavor("Turbo",             [], 0.0)

static func _set_flavor(display: String, notes: Array, sensitivity: float) -> void:
	for y in _yeasts:
		if y.display_name == display:
			y.flavor_notes = notes
			y.temp_sensitivity = sensitivity
			return

static func all_yeasts() -> Array:
	if _yeasts.is_empty():
		_build()
	return _yeasts

static func get_yeast_by_display(p_name: String) -> Yeast:
	for y in all_yeasts():
		if y.display_name == p_name:
			return y
	return null

static func get_yeasts_for_family(family: int) -> Array:
	var out = []
	for y in all_yeasts():
		if y.family == family:
			out.append(y)
	return out

static func family_name(family: int) -> String:
	match family:
		BeerStyleDatabase.YeastFamily.PACIFIC_HOP:    return "Pacific Hoppy"
		BeerStyleDatabase.YeastFamily.COPPER_RIDGE:   return "Copper Ridge"
		BeerStyleDatabase.YeastFamily.PUB_CLASSIC:    return "Pub Classic"
		BeerStyleDatabase.YeastFamily.FOGBREAK:       return "Fogbreak"
		BeerStyleDatabase.YeastFamily.OLD_COUNTRY:    return "Old Country Lager"
		BeerStyleDatabase.YeastFamily.BAVARIAN_WHEAT: return "Bavarian Wheat"
		BeerStyleDatabase.YeastFamily.ABBEY_GOLD:     return "Abbey Gold"
		BeerStyleDatabase.YeastFamily.TURBO:          return "Turbo"
	return "Unknown"

## Docked when the yeast isn't even a backup for the style. The brew menu hides those, but a
## recipe can still call for one, and staff brew what the recipe says.
const UNSUITED_PENALTY := 0.5

## How wrong this brew's yeast is for its style: 0.0 right … 0.5 can't brew it (the beer score's
## yeast_substitution_penalty). What the yeast menu picked, else worked out from the brew.
static func brew_penalty(brew: Dictionary) -> float:
	if brew.has("yeast_substitution_penalty"):
		return float(brew["yeast_substitution_penalty"])
	var yeast_name := str(brew.get("yeast_name", ""))
	var y := get_yeast_by_display(yeast_name if yeast_name != "" else str(brew.get("yeast", "")))
	var style := str(brew.get("style", ""))
	if y == null or BeerStyleDatabase.get_style(style) == null:
		return 0.0
	var penalty: float = BeerStyleDatabase.get_yeast_penalty(style, y.family)
	return penalty if penalty >= 0.0 else UNSUITED_PENALTY
