# floor_items_database.gd
# Everything the player can PLACE on the brewery / taproom floor:
# tanks (FMT, BBT), taproom furniture, taps, glassware.
# Pulled from "8 Crafting LB.pdf" + "5 Brewhouse size and time .pdf" +
# "9 taproom.pdf".
class_name FloorItemsDatabase

enum Category { TANK, FURNITURE, TAP_HARDWARE, GLASSWARE, REFRIGERATION, DECOR, EQUIPMENT, LOGISTICS }

class Item:
	var display_name: String = ""
	var inventory_var: String = ""
	var category: int = Category.TANK
	var size_bbl: int = 0        # only used for tanks
	var notes: String = ""
	## Glassware only: stackable glasses (pints, mugs, becher) nest, so they take
	## far less rack space than shaped/stemmed glasses. See footprint().
	var stackable: bool = false

static var _items: Array = []

static func _make(n: String, v: String, c: int, size: int = 0, notes: String = "", stackable: bool = false) -> Item:
	var i = Item.new()
	i.display_name  = n
	i.inventory_var = v
	i.category      = c
	i.size_bbl      = size
	i.notes         = notes
	i.stackable     = stackable
	return i

static func _build() -> void:
	var T = Category.TANK
	var F = Category.FURNITURE
	var TH = Category.TAP_HARDWARE
	var GL = Category.GLASSWARE
	var R  = Category.REFRIGERATION
	var D  = Category.DECOR
	var E  = Category.EQUIPMENT
	var L  = Category.LOGISTICS
	_items = [
		# ── Fermenters (FMTs) by size ─────────────────────────
		_make("5 BBL FMT",    "fmt_5",    T, 5,    "Starter fermenter"),
		_make("15 BBL FMT",   "fmt_15",   T, 15),
		_make("30 BBL FMT",   "fmt_30",   T, 30),
		_make("50 BBL FMT",   "fmt_50",   T, 50),
		_make("100 BBL FMT",  "fmt_100",  T, 100),
		_make("250 BBL FMT",  "fmt_250",  T, 250),
		_make("400 BBL FMT",  "fmt_400",  T, 400),
		_make("500 BBL FMT",  "fmt_500",  T, 500),

		# ── Bright tanks (BBTs) by size ───────────────────────
		_make("5 BBL BBT",    "bbt_5",    T, 5),
		_make("15 BBL BBT",   "bbt_15",   T, 15),
		_make("30 BBL BBT",   "bbt_30",   T, 30),
		_make("50 BBL BBT",   "bbt_50",   T, 50),
		_make("100 BBL BBT",  "bbt_100",  T, 100),
		_make("250 BBL BBT",  "bbt_250",  T, 250),
		_make("400 BBL BBT",  "bbt_400",  T, 400),
		_make("500 BBL BBT",  "bbt_500",  T, 500),

		# ── Specialty vessels ────────────────────────────────
		_make("Cool Ship",    "cool_ship",    T, 0, "Open fermentation"),
		_make("Wooden Barrel","wooden_barrel",T, 1, "Small aging vessel"),
		_make("Foudre",       "foudre",       T, 15,"Large wooden vessel"),

		# ── Taproom furniture ─────────────────────────────────
		# Standard dining
		_make("4-Top Table",       "table_4top",      F, 0, "Standard 4-seat dining table with chairs"),
		_make("Dining Chair",      "chair_dining",    F, 0, "Goes with 4-top tables"),
		# Bar-height / high tops
		_make("High-Top Table",    "table_hightop",   F, 0, "Bar-height table — seats 2–4 on stools"),
		_make("Bar Stool",         "bar_stool",       F, 0, "Tall stool for high-top tables and bar counter"),
		# Booths
		_make("Booth (2-seat)",    "booth_2",         F, 0, "Wall booth — seats 2 per side (4 total)"),
		_make("Booth (4-seat)",    "booth_4",         F, 0, "Large corner booth — seats up to 6"),
		# Bar counter seating
		_make("Bar Counter Seat",  "bar_counter_seat",F, 0, "Fixed seat along the taproom bar counter"),
		# Legacy / generic
		_make("Table",        "table",        F, 0, "Seats 4"),
		_make("Bench",        "bench",        F, 0, "Bench seating"),
		_make("Stool",        "stool",        F, 0, "Bar stool"),
		_make("Chair",        "chair",        F, 0),
		_make("Fence Panel",  "fence",        F, 0, "Patio fencing"),
		_make("Fence Gate",   "fence_gate",   F, 0),
		_make("Patio Tile",   "patio_tile",   F, 0),
		# Outdoor seating (Construction skill tree) — place these outside.
		_make("Fire Pit",             "fire_pit",             F, 0, "Outdoor seating"),
		_make("Outdoor Picnic Table", "outdoor_picnic_table", F, 0, "Outdoor seating"),
		_make("Deck Panel",   "deck_panel",   F, 0),
		_make("Stairs",       "stairs",       F, 0),
		_make("Shelving",     "shelving",     F, 0, "Taproom + brewery"),

		# ── Tap / pour hardware ───────────────────────────────
		_make("Tap Handle",       "tap_handle",    TH, 0, "Wood"),
		_make("Tap Tower (4)",    "tap_tower_4",   TH, 0),
		_make("Tap Tower (8)",    "tap_tower_8",   TH, 0),
		_make("Taphouse Bar",     "taphouse_bar",  TH, 0, "Main serving bar"),

		# ── Glassware (types match 8 Crafting LB.pdf) ─────────
		# Last arg = STACKABLE: straight-walled pints/mugs/becher nest and pack many
		# per rack; stemmed/shaped/tall glasses don't (footprint() turns this into
		# rack space).
		_make("Shaker Pint",      "shaker_pint",       GL, 0, "American workhorse",               true),
		_make("Nonic Pint",       "nonic_pint",        GL, 0, "English ales",                     true),
		_make("Pilsner Glass",    "pilsner_glass",     GL, 0, "Crisp lagers"),
		_make("Weizen Glass",     "weizen_glass",      GL, 0, "Wheat beers"),
		_make("Tulip",            "tulip_glass",       GL, 0, "Belgian + strong"),
		_make("Snifter",          "snifter",           GL, 0, "High-ABV"),
		_make("Teku",             "teku",              GL, 0, "Modern craft"),
		_make("Stout/Dimple Mug", "dimple_mug",        GL, 0, "Dark ales",                        true),
		_make("Stein (Maßkrug)",  "stein",             GL, 0, "German lagers"),
		_make("Willi Becher",     "willi_becher",      GL, 0, "All-purpose German lager glass",   true),
		_make("Goblet/Chalice",   "goblet",            GL, 0, "Belgian strong"),
		_make("IPA Glass",        "ipa_glass",         GL, 0, "All IPAs",                         true),
		_make("Stout Glass",      "stout_glass",       GL, 0, "All stouts"),
		_make("Stemmed Sour",     "stemmed_sour",      GL, 0, "All sours"),
		_make("Growler (64oz)",   "growler",           GL, 0, "Takeaway"),
		_make("Crowler (32oz)",   "crowler",           GL, 0, "Canned takeaway"),
		_make("Taster (4oz)",     "taster",            GL, 0, "Flight tasters"),

		# ── Refrigeration ─────────────────────────────────────
		_make("Tapbox",                "tapbox",              R, 0, "Portable tap w/ cold"),
		_make("Shipping-Container Frig","shipping_frig",      R, 0),
		_make("Coldbox Walk-In",       "coldbox",             R, 0, "4-pallet capacity"),
		_make("Cellar / Beer Cave",    "cellar",              R, 0),

		# ── Decor ────────────────────────────────────────────
		_make("Wooden Sign",   "wooden_sign",   D, 0),
		_make("Menu Board",    "menu_board",    D, 0),

		# ── Brewery Equipment (placed on floor near brewhouse) ──
		_make("Grain Scale",         "grain_scale",         E, 0, "Platform scale for weighing malt — place to the right of the brewhouse"),
		_make("Malt Staging Area",   "malt_staging_area",   E, 0, "Pallet area for 50 lb bags — place to the right of brewhouse, next to scale"),
		_make("Malt Silo",           "malt_silo",           E, 0, "Hooks up to the grain scale: base malt from your bags is weighed out by itself, exactly, with no bags to move"),
		_make("Hop Scale",           "hop_scale",           E, 0, "Small precision scale for weighing hops (oz) — place inside cold storage"),
		_make("Hop Staging Area",    "hop_staging_area",    E, 0, "Shelf area for hop packages — place inside cold storage, next to hop scale"),

		# ── Logistics (pallets, material handling) ────────────
		_make("Pallet",              "pallet",              L, 0, "Wooden pallet — holds grain, hops, kegs, cases, drums"),
		_make("Pallet Jack",         "pallet_jack",         L, 0, "Hand jack — push/pull pallets at 75 % walk speed"),
		_make("Forklift",            "forklift",            L, 0, "Ride-in forklift — moves + stacks pallets, faster than walking"),

		# ── Spent Grain Containers (grain-out after lautering) ────
		_make("55 Gal Drum (cut top)", "drum_55gal",        L, 0, "Holds 105 lbs spent grain — 4 per pallet, moved by forklift/pallet jack"),
		_make("275 Gal Tote (cut top)","tote_275gal",       L, 0, "Holds 525 lbs spent grain — moved by forklift/pallet jack"),
		_make("Self-Dumping Hopper",   "hopper_self_dump",  L, 0, "Holds 4000 lbs spent grain — multiple batches, moved by forklift"),

		# ── Connectable Brewing Parts (1.5\" tri-clamp) ──────────
		_make("T-Fitting (1.5\")",       "t_fitting",        E, 0, "3-way splitter/merger — connects any part to all 3 ends"),
		_make("Sight Glass (1.5\")",     "sight_glass_part", E, 0, "Inline transparent section — see what's flowing"),
		_make("90 Elbow (1.5\")",        "elbow_90",         E, 0, "90-degree turn — use two to go up-and-over for forklifts"),
		_make("Keg Coupler (1.5\")",     "keg_coupler",      E, 0, "End of line — connects to kegs for filling"),
		_make("Butterfly Valve (1.5\")", "butterfly_valve",   E, 0, "Inline valve — open/close to control flow"),
		_make("Brew Hose (1.5\")",       "brew_hose",        E, 0, "Flexible hose — connects parts to each other"),
		_make("Drain Hose (1.5\")",      "drain_hose",       E, 0, "Connects to floor drain — dump waste liquids"),
	]

static func all_items() -> Array:
	if _items.is_empty():
		_build()
	return _items

static func items_in_category(cat: int) -> Array:
	var out = []
	for i in all_items():
		if i.category == cat:
			out.append(i)
	return out

static func get_item(v: String):
	for i in all_items():
		if i.inventory_var == v:
			return i
	return null

# ── Glassware storage footprint ──────────────────────────────────────────────
# How much rack space ONE glass of a given type uses. Stackable glasses nest, so
# four fit in the room of one shaped/stemmed glass. Storage areas have a footprint
# capacity (see FloorInventory.STAGING_FOOTPRINT_CAP), so stackable = store more.
const STACK_FOOTPRINT: float    = 0.25   # 4 stackable glasses per rack unit
const NONSTACK_FOOTPRINT: float = 1.0    # shaped/stemmed: 1 per rack unit

static func is_stackable(v: String) -> bool:
	var it = get_item(v)
	return it != null and it.stackable

static func footprint(v: String) -> float:
	return STACK_FOOTPRINT if is_stackable(v) else NONSTACK_FOOTPRINT

static func category_label(cat: int) -> String:
	match cat:
		Category.TANK:          return "Tank"
		Category.FURNITURE:     return "Furniture"
		Category.TAP_HARDWARE:  return "Taps / Bar"
		Category.GLASSWARE:     return "Glassware"
		Category.REFRIGERATION: return "Cold Storage"
		Category.DECOR:         return "Decor"
		Category.EQUIPMENT:     return "Brewery Equipment"
		Category.LOGISTICS:     return "Logistics"
	return "Item"
