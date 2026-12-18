# grain_database.gd
# The complete malt list for Liquid Bliss, pulled directly from
# "6 ingrainces.pdf" (Base / Crystal / Roasted / Specialty).
#
# Each malt has:
#   display_name    — shown to the player
#   inventory_var   — matches a variable name in IngredientInventory (can be
#                     blank for malts we haven't added to inventory yet)
#   category        — BASE, CRYSTAL, ROASTED, or SPECIALTY
#   ppg             — Points Per Pound per Gallon (gravity potential)
#   efficiency_min  — low end of realistic brewhouse yield
#   efficiency_max  — high end
#   lovibond        — color intensity
#   notes           — flavor description
#   protein_level   — 0.0–1.0 how much haze-forming protein this grain adds
#   beta_glucan     — 0.0–1.0 how much beta-glucan gum this grain contributes
#                     (both affect pre-filter turbidity → filtering difficulty)
class_name GrainDatabase

enum Category { BASE, CRYSTAL, ROASTED, SPECIALTY }

class Grain:
	var display_name: String = ""
	var inventory_var: String = ""
	var category: int = Category.BASE
	var ppg: float = 36.0
	var efficiency_min: float = 0.70
	var efficiency_max: float = 0.80
	var lovibond: float = 2.0
	var notes: String = ""
	var protein_level: float = 0.3    # 0=low protein, 1=very high (wheat, oats)
	var beta_glucan: float = 0.2      # 0=low beta-glucan, 1=very high (oats, rye, barley)

	## Mid-point efficiency used in live estimates.
	func efficiency_avg() -> float:
		return (efficiency_min + efficiency_max) / 2.0

	func category_label() -> String:
		match category:
			Category.BASE:      return "Base"
			Category.CRYSTAL:   return "Crystal"
			Category.ROASTED:   return "Roasted"
			Category.SPECIALTY: return "Specialty"
		return ""

static var _base_malts: Array = []
static var _crystal_malts: Array = []
static var _roasted_malts: Array = []
static var _specialty_malts: Array = []

static func _make(
	display: String, inv: String, cat: int,
	ppg: float, eff_min: float, eff_max: float,
	lov: float, notes: String,
	protein: float = 0.3, b_glucan: float = 0.2
) -> Grain:
	var g = Grain.new()
	g.display_name    = display
	g.inventory_var   = inv
	g.category        = cat
	g.ppg             = ppg
	g.efficiency_min  = eff_min
	g.efficiency_max  = eff_max
	g.lovibond        = lov
	g.notes           = notes
	g.protein_level   = protein
	g.beta_glucan     = b_glucan
	return g

static func _build() -> void:
	var C_BASE = Category.BASE
	var C_CRYST = Category.CRYSTAL
	var C_ROAST = Category.ROASTED
	var C_SPEC  = Category.SPECIALTY

	# ── 1. BASE MALTS ──────────────────────────────────────────────────────
	#                                                                              protein  beta-glucan
	_base_malts = [
		_make("American 2-Row",  "two_row_lbs",        C_BASE, 36.0, 0.72, 0.82, 2.0, "Clean, neutral base malt",       0.30, 0.15),
		_make("Winter 2-Row",    "winter_two_row_lbs", C_BASE, 36.0, 0.70, 0.80, 2.2, "Hardy winter barley — high protein, hazy & hard to filter", 0.55, 0.35),
		_make("Pale Ale Malt",   "pale_malt_lbs",      C_BASE, 36.0, 0.70, 0.80, 3.0, "Slightly richer than 2-row",     0.35, 0.15),
		_make("Pilsner Malt",    "pilsner_malt_lbs",   C_BASE, 37.0, 0.72, 0.84, 1.6, "Very light, high extract",       0.25, 0.10),
		_make("Maris Otter",     "maris_otter_lbs",    C_BASE, 36.0, 0.70, 0.80, 3.5, "English biscuit character",       0.35, 0.18),
		_make("Vienna Malt",     "vienna_lbs",         C_BASE, 35.0, 0.70, 0.80, 3.5, "Light toast, amber lagers",       0.30, 0.15),
		_make("Munich Light",    "munich_lbs",         C_BASE, 34.0, 0.68, 0.78, 7.5, "Malty, bread crust",              0.35, 0.20),
		_make("Munich Dark",     "munich_dark_lbs",    C_BASE, 34.0, 0.68, 0.78, 12.0,"Deep malt, dunkel styles",        0.35, 0.20),
		_make("Wheat Malt",      "wheat_malt_lbs",     C_BASE, 38.0, 0.70, 0.82, 2.0, "High protein, haze",              0.80, 0.30),
		_make("Rye Malt",        "rye_malt_lbs",       C_BASE, 37.0, 0.68, 0.78, 3.0, "Spicy, dry",                      0.45, 0.65),
		_make("Malted Oats",     "malted_oats_lbs",    C_BASE, 33.0, 0.62, 0.72, 2.5, "Malted oats — creamy, silky",     0.70, 0.80),
	]

	# ── 2. CRYSTAL / CARAMEL MALTS ────────────────────────────────────────
	#  Crystal malts: low protein (already converted), minimal beta-glucan
	_crystal_malts = [
		_make("C-10",  "c10_lbs",  C_CRYST, 34.0, 0.65, 0.75, 10.0,  "Light caramel",              0.15, 0.10),
		_make("C-20",  "c20_lbs",  C_CRYST, 34.0, 0.65, 0.75, 20.0,  "Caramel, honey",             0.15, 0.10),
		_make("C-40",  "c40_lbs",  C_CRYST, 34.0, 0.65, 0.75, 40.0,  "Toffee, caramel",            0.15, 0.10),
		_make("C-60",  "crystal_60_lbs", C_CRYST, 34.0, 0.65, 0.75, 60.0, "Rich caramel, amber ales",0.15, 0.10),
		_make("C-80",  "c80_lbs",  C_CRYST, 34.0, 0.65, 0.75, 80.0,  "Dark caramel, raisin",       0.18, 0.10),
		_make("C-120", "c120_lbs", C_CRYST, 33.0, 0.60, 0.70, 120.0, "Burnt sugar, dark fruit",    0.18, 0.10),
	]

	# ── 3. ROASTED MALTS ──────────────────────────────────────────────────
	#  Roasting denatures proteins → lower protein haze, beta-glucan destroyed by heat
	_roasted_malts = [
		_make("Chocolate Malt", "chocolate_malt_lbs", C_ROAST, 33.0, 0.55, 0.65, 300.0, "Cocoa, roast",            0.10, 0.05),
		_make("Black Patent",   "black_patent_lbs",   C_ROAST, 32.0, 0.50, 0.60, 525.0, "Sharp roast",             0.08, 0.05),
		_make("Roasted Barley", "roasted_barley_lbs", C_ROAST, 32.0, 0.50, 0.60, 450.0, "Coffee, dry stout",       0.12, 0.08),
		_make("Carafa I",       "carafa_i_lbs",       C_ROAST, 32.0, 0.55, 0.65, 300.0, "Smooth roast",            0.10, 0.05),
		_make("Carafa II",      "carafa_ii_lbs",      C_ROAST, 32.0, 0.55, 0.65, 400.0, "Darker, smoother",        0.08, 0.05),
		_make("Carafa III",     "carafa_iii_lbs",     C_ROAST, 32.0, 0.55, 0.65, 500.0, "Very dark, low bitterness",0.08, 0.05),
	]

	# ── 4. SPECIALTY MALTS ────────────────────────────────────────────────
	#  Oats = highest beta-glucan in brewing; Wheat adjuncts = high protein
	_specialty_malts = [
		_make("Victory Malt",   "victory_lbs",    C_SPEC, 34.0, 0.65, 0.75, 25.0,  "Biscuit, nutty",          0.20, 0.12),
		_make("Biscuit Malt",   "biscuit_lbs",    C_SPEC, 34.0, 0.65, 0.75, 25.0,  "Toasty",                  0.20, 0.12),
		_make("Aromatic Malt",  "aromatic_lbs",   C_SPEC, 35.0, 0.65, 0.75, 20.0,  "Intense malt aroma",      0.25, 0.15),
		_make("Honey Malt",     "honey_malt_lbs", C_SPEC, 34.0, 0.65, 0.75, 22.5,  "Sweet, honey-like",       0.20, 0.10),
		_make("Melanoidin Malt","melanoidin_lbs", C_SPEC, 34.0, 0.65, 0.75, 25.0,  "Malt depth, red color",   0.25, 0.15),
		_make("Special B",      "special_b_lbs",  C_SPEC, 33.0, 0.60, 0.70, 165.0, "Raisin, plum, dark fruit",0.15, 0.10),
		# Older inventory items we still support:
		_make("Carapils",       "carapils_lbs",   C_SPEC, 33.0, 0.65, 0.75, 2.0,   "Body & head retention",   0.20, 0.15),
		_make("Flaked Wheat",   "flaked_wheat_lbs",C_SPEC, 35.0, 0.68, 0.78, 2.0,   "Body, head retention",    0.80, 0.30),
		_make("Flaked Oats",    "oats_lbs",       C_SPEC, 33.0, 0.65, 0.75, 2.5,   "Smooth, creamy body",     0.70, 0.85),
		_make("Flaked Corn",    "flaked_corn_lbs",C_SPEC, 37.0, 0.70, 0.80, 1.5,   "Light lager adjunct",     0.15, 0.05),
		_make("Flaked Rice",    "rice_lbs",       C_SPEC, 38.0, 0.70, 0.80, 1.0,   "Crisp, dry lager adjunct",0.10, 0.05),
		_make("Acidulated Malt","acidulated_malt_lbs", C_SPEC, 33.0, 0.65, 0.75, 2.0, "Lowers mash pH",       0.25, 0.15),
	]

# ─── Public accessors ────────────────────────────────────────────────────────

static func base_malts() -> Array:
	if _base_malts.is_empty():
		_build()
	return _base_malts

static func crystal_malts() -> Array:
	if _crystal_malts.is_empty():
		_build()
	return _crystal_malts

static func roasted_malts() -> Array:
	if _roasted_malts.is_empty():
		_build()
	return _roasted_malts

static func specialty_malts() -> Array:
	if _specialty_malts.is_empty():
		_build()
	return _specialty_malts

## Every non-base malt (crystal + roasted + specialty). This is what the
## player picks from when adding a "specialty" to their bill.
static func all_additions() -> Array:
	return crystal_malts() + roasted_malts() + specialty_malts()

static func all_grains() -> Array:
	return base_malts() + all_additions()

static func get_grain_by_display(p_name: String) -> Grain:
	for g in all_grains():
		if g.display_name == p_name:
			return g
	return null
