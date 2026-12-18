# delivery_cargo_database.gd
# ─────────────────────────────────────────────────────────────────────────────
# The finished-goods cargo you load onto a DELIVERY pallet for the driving /
# delivery layer. SEPARATE from PalletCargoDatabase (the brewery's single-cargo
# floor pallets). Here a pallet is a spatial PUZZLE you MIX cargo on.
#
# THE DECK:  8 cols (L<->R) x 5 rows (front<->back) = 40 floor cells, on a real
# 48" x 40" GMA pallet (each cell ~= 6" x 8").
#
# THE HEIGHT BUDGET:  you can stack up to the height of TEN 12 oz cans.
#   A 12 oz can = 4.83" tall  ->  max load height = 10 * 4.83 = 48.3".
# Every cargo type has a real height, so how many stack is just:
#       layer_span = ceil(height / can_height)      (grid layers it occupies)
#       max_stack  = floor(MAX_LAYERS / layer_span) (how many pile up)
# and the full-pallet count falls out of footprint tiling x stacking:
#       per_layer   = floor(8 / w) * floor(5 / d)
#       full_pallet = per_layer * max_stack
#
# Cans (1 can tall) stack all 10 layers; kegs (23.4") only 2 high.
# ─────────────────────────────────────────────────────────────────────────────
class_name DeliveryCargoDatabase

# ── Deck geometry (one pallet) ───────────────────────────────────────────────
const DECK_COLS  : int = 8      # left  <-> right  (x, drives handling L/R)
const DECK_ROWS  : int = 5      # front <-> back   (y, drives handling under/over)

# Real GMA pallet, inches — used by the continuous circle/rect packing puzzle
const DECK_W_IN  : float = 48.0   # left <-> right
const DECK_D_IN  : float = 40.0   # front <-> back

# ── Height budget (vertical) ─────────────────────────────────────────────────
const CAN_HEIGHT_IN   : float = 4.83                       # a 12 oz can
const LAYER_HEIGHT_IN : float = CAN_HEIGHT_IN              # one grid layer = one can tall
const MAX_LAYERS      : int   = 10                         # "ten cans tall"
const MAX_HEIGHT_IN   : float = MAX_LAYERS * LAYER_HEIGHT_IN  # 48.3"

## One loadable finished-goods type.
class CargoType:
	var display_name : String   = ""
	var cargo_var    : String   = ""
	var footprint    : Vector2i = Vector2i(1, 1)  # (w cols, d rows) on the deck
	var height_in    : float    = 4.83            # real height (drives stacking)
	var unit_weight  : float    = 0.0             # lbs per unit (full/finished)
	var color        : Color    = Color.WHITE
	var category     : String   = "keg"           # "keg" | "case"

	# real footprint for the packing puzzle (inches):
	#   kegs are CYLINDERS -> a circle from the top;  cases are rectangles
	var shape   : String = "rect"    # "circle" | "rect"
	var dia_in  : float  = 10.0      # circle diameter (kegs)
	var rw_in   : float  = 16.0      # rect width  (deck X)
	var rd_in   : float  = 11.0      # rect depth  (deck Y)

	func radius_in() -> float: return dia_in * 0.5
	func half_w() -> float:    return rw_in * 0.5
	func half_d() -> float:    return rd_in * 0.5
	## Top-down footprint area (in^2) — circle area for kegs, rect for cases.
	func footprint_area_in() -> float:
		return PI * radius_in() * radius_in() if shape == "circle" else rw_in * rd_in

	## Grid layers this item occupies (rounded up to whole can-heights).
	func layer_span() -> int:
		return max(int(ceil(height_in / LAYER_HEIGHT_IN)), 1)

	## How many of this item can pile up within the 10-can height budget.
	func max_stack() -> int:
		return max(int(MAX_LAYERS / layer_span()), 1)

	## Units that fit on ONE layer, given the deck and this footprint.
	func per_layer() -> int:
		var across = int(DECK_COLS / float(footprint.x))
		var deep   = int(DECK_ROWS / float(footprint.y))
		return max(across * deep, 0)

	## The canonical "a whole pallet of just this" count.
	func full_pallet() -> int:
		return per_layer() * max_stack()

	func cell_area() -> int:
		return footprint.x * footprint.y


static var _types : Array = []

static func _make(name: String, v: String, fp: Vector2i, h: float,
		wt: float, col: Color, cat: String) -> CargoType:
	var c          = CargoType.new()
	c.display_name = name
	c.cargo_var    = v
	c.footprint    = fp
	c.height_in    = h
	c.unit_weight  = wt
	c.color        = col
	c.category     = cat
	return c

static func _build() -> void:
	# name                       key                fp             height  wt     color                    cat
	var can  = _make("Full Can Case",    "can_case_full",   Vector2i(4,1),  4.83,  12.0,  Color(0.55,0.62,0.70), "case")
	can.shape = "rect";  can.rw_in = 16.0;  can.rd_in = 11.0        # 24-pack case
	var bot  = _make("Full Bottle Case", "bottle_case_full",Vector2i(4,1),  9.50,  20.0,  Color(0.45,0.55,0.40), "case")
	bot.shape = "rect";  bot.rw_in = 16.0;  bot.rd_in = 11.0        # 24-pack case (taller)
	var six  = _make("Full 1/6 BBL Sixtel","keg_sixth_full", Vector2i(2,2), 23.38,  58.0,  Color(0.80,0.72,0.35), "keg")
	six.shape = "circle"; six.dia_in = 9.25                        # sixtel cylinder
	var half = _make("Full 1/2 BBL Barrel","keg_half_full", Vector2i(2,2), 23.38, 161.0,  Color(0.65,0.45,0.22), "keg")
	half.shape = "circle"; half.dia_in = 16.125                    # half-barrel cylinder
	_types = [can, bot, six, half]

static func all_types() -> Array:
	if _types.is_empty():
		_build()
	return _types

static func find(cargo_var: String) -> CargoType:
	for ct in all_types():
		if ct.cargo_var == cargo_var:
			return ct
	return null

## Total cell-slots in the pallet volume (deck cells x layers) — the fill divisor.
static func total_slots() -> int:
	return DECK_COLS * DECK_ROWS * MAX_LAYERS
