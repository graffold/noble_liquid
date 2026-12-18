# pallet_cargo_database.gd
# Defines every cargo type that can sit on a pallet, plus max quantities.
# A pallet is ~56×42 px (width of two players, 1/4 shorter in depth).
class_name PalletCargoDatabase

## Each cargo type the player can stack onto a pallet.
class CargoType:
	var display_name  : String = ""   # e.g. "Hops (44 lb boxes)"
	var cargo_var     : String = ""   # lookup key, e.g. "hops_boxes"
	var max_per_pallet: int    = 0    # how many fit on one pallet
	var unit_label    : String = ""   # "boxes", "cases", "kegs", "drums", "bags", "buckets"
	var unit_weight   : float  = 0.0  # lbs per unit (for display / gameplay feel)
	var notes         : String = ""

static var _types: Array = []

static func _make(n: String, v: String, mx: int, unit: String,
		wt: float = 0.0, notes: String = "") -> CargoType:
	var c            = CargoType.new()
	c.display_name   = n
	c.cargo_var      = v
	c.max_per_pallet = mx
	c.unit_label     = unit
	c.unit_weight    = wt
	c.notes          = notes
	return c

static func _build() -> void:
	_types = [
		# ── Raw Ingredients ───────────────────────────────────────────────
		_make("Grain (50 lb bags)",       "grain_bags",          20,  "bags",     50.0,
			"Base & specialty malt in 50 lb sacks"),
		_make("Hops (44 lb boxes)",       "hops_boxes",          25,  "boxes",    44.0,
			"Whole-leaf or pellet hops, refrigerated"),
		_make("Adjuncts (50 lb bags)",    "adjunct_bags",        20,  "bags",     50.0,
			"Oats, wheat, rye, corn, rice — any bagged adjunct"),
		_make("Fruit Puree (33 lb pails)","fruit_pails",          8,  "pails",    33.0,
			"Aseptic fruit puree in sealed pails"),
		_make("Honey / Syrup (55 gal)",   "honey_drums",          4,  "drums",   500.0,
			"Liquid adjunct sugars — honey, maple, dark candi syrup"),

		# ── Packaging — Empty ─────────────────────────────────────────────
		_make("Empty Cans (bulk)",        "empty_cans_bulk",   7800,  "cans",      0.0,
			"Bulk empty 12 oz cans — 780 per layer, 10 layers, fed into the canning line"),
		_make("Empty Bottles (bulk)",     "empty_bottles_bulk",2280,  "bottles",   0.0,
			"Bulk empty bottles — 456 per layer, 5 layers, fed into the bottling line"),
		_make("Empty 750ml Bottles (bulk)","empty_bottles_750_bulk",600, "bottles", 0.0,
			"Bulk empty 750ml bottles for the sour bottler — 120 per layer, 5 layers"),
		_make("Empty Bottles (cases)",    "bottle_cases",        50,  "cases",     0.0,
			"12-pack cases of empty bottles"),
		_make("Empty Cans (cases)",       "can_cases",          100,  "cases",     0.0,
			"24-pack flats of empty cans"),
		_make("Empty 1/2 BBL Kegs",       "kegs_half_empty",      8,  "kegs",     30.0,
			"Standard half-barrel shells (empty)"),
		_make("Empty 1/6 BBL Kegs",       "kegs_sixth_empty",    20,  "kegs",     12.0,
			"Sixtel shells (empty)"),
		_make("Empty 1/4 BBL Kegs",       "kegs_quarter_empty",  12,  "kegs",     22.0,
			"Pony keg / quarter-barrel shells (empty)"),

		# ── Packaging — Full (finished beer) ─────────────────────────────
		_make("Full Bottle Cases",        "bottle_cases_full",   50,  "cases",    20.0,
			"12-pack cases of filled, labeled bottles"),
		_make("Full 750ml Cases",         "bottle750_cases_full",35,  "cases",    32.0,
			"12-pack cases of filled, labeled 750ml bottles (sour program)"),
		_make("Full Can Cases",           "can_cases_full",     100,  "cases",    12.0,
			"24-pack flats of filled, sealed cans"),
		_make("Full 1/2 BBL Kegs",        "kegs_half_full",       8,  "kegs",    161.0,
			"Filled half-barrels (~161 lbs each)"),
		_make("Full 1/6 BBL Kegs",        "kegs_sixth_full",     20,  "kegs",     58.0,
			"Filled sixtels (~58 lbs each)"),
		_make("Full 1/4 BBL Kegs",        "kegs_quarter_full",   12,  "kegs",     87.0,
			"Filled pony kegs (~87 lbs each)"),

		# ── Sour Program ──────────────────────────────────────────────────
		_make("Oak Barrels",              "barrels",              2,  "barrels", 110.0,
			"Wine/spirit barrels for sour aging — 2 per rack pallet, stack 8 high"),

		# ── Spent / Waste ─────────────────────────────────────────────────
		_make("Spent Grain (5 gal buckets)","spent_grain_buckets", 12, "buckets",  50.0,
			"Wet spent grain after lautering — heavy, must be moved quickly"),
		_make("Spent Hops (bags)",         "spent_hops_bags",     20,  "bags",     15.0,
			"Used hop material bagged for compost or livestock feed"),
		_make("Trub / Yeast Slurry (buckets)","trub_buckets",     10,  "buckets",  40.0,
			"Cone dump — cold break, hop matter, and spent yeast"),

		# ── Chemicals / Sanitation ────────────────────────────────────────
		_make("55 Gal Drums",              "drums_55",             4,  "drums",   460.0,
			"CIP chemicals, caustic, sanitizer, or adjunct syrups"),
		_make("Chemical Totes (275 gal)",  "chemical_totes",       1,  "totes",  2400.0,
			"IBC tote — bulk caustic or acid cleaner"),
		_make("Cleaning Supplies (cases)", "cleaning_cases",      20,  "cases",    20.0,
			"Boxed peracetic acid, StarSan, iodophor, etc."),

		# ── Gas ────────────────────────────────────────────────────────────
		# CO2 no longer comes from here — it's ordered directly at the CO2 Tank
		# (see co2_tank.gd / co2_supply.gd), which quotes a real price + delivery
		# fee and can also be topped up by the CO2 Recovery system.
		_make("Nitrogen Cylinders",        "n2_cylinders",         6,  "cylinders",110.0,
			"High-pressure N2 for nitrogenated beers and pushing"),

		# ── Packaging Supplies ────────────────────────────────────────────
		_make("Label Rolls / Boxes",       "label_boxes",         30,  "boxes",    10.0,
			"Printed labels for bottles and cans"),
		_make("Crowns / Caps (cases)",     "crown_cases",         40,  "cases",    20.0,
			"Bottle caps / crown corks"),
		_make("Can Ends (sleeves)",        "can_end_sleeves",     80,  "sleeves",   8.0,
			"Lid ends for canning line"),
		_make("Cardboard / Trays (flat)",  "cardboard_flats",     60,  "flats",     5.0,
			"Flat cardboard and 6-pack trays for the packaging line"),
		_make("Shrink Wrap (rolls)",       "shrink_wrap_rolls",   20,  "rolls",    15.0,
			"Heat-shrink film for palletizing finished goods"),
	]

## Return every cargo type.
static func all_types() -> Array:
	if _types.is_empty():
		_build()
	return _types

## Look up a cargo type by its cargo_var key.
static func find(cargo_var: String) -> CargoType:
	for ct in all_types():
		if ct.cargo_var == cargo_var:
			return ct
	return null

## Convenience: list of all cargo_var strings (for drop-downs, etc.).
static func all_cargo_vars() -> Array:
	var out = []
	for ct in all_types():
		out.append(ct.cargo_var)
	return out
