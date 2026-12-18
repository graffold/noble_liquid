# hop_supply_state.gd — Autoload singleton ("HopSupplyState").
#
# Buying hops. Three suppliers, each a STAR grade (MaltQuality scale: 2★ = 40,
# 3★ = 60, 4★ = 80) and a CROP AGE (BeerQualityCalculator penalises hops older
# than 12 months). 5★ hops can't be bought — only grown at home.
#
#   Back-Shelf Hops    — 2★, last year's crop (~14 months), ×0.65 price, classic +
#                        aroma varieties only (no hyped / import hops), same day.
#   Greenbine Hop Co.  — 3★, this year's crop (~5 months), full catalog, same day.
#                        Its hops ARE the plain purchased stock (IngredientInventory vars).
#   Lupulin Reserve    — 4★, fresh off the harvest (~1 month), ×1.5, next day.
#
# Price = variety class × supplier multiplier, per lb. Packs: 1 lb bag or an
# 11 lb box at 10% off (the starting stock comes in 176 oz = 11 lb boxes).
# Back-Shelf / Lupulin hops are kept apart by star in
# IngredientInventory.bought_hop_bands so the weigh station offers them as
# their own sources. MaltSupplyState is the malt twin of this file.
extends Node

signal orders_changed

const OZ_PER_LB: float = 16.0
const PACKS := {
	"bag": { "label": "1 lb bag", "lbs": 1.0, "discount": 0.0 },
	"box": { "label": "11 lb box", "lbs": 11.0, "discount": 0.10 },
}
const MAX_PACKS_PER_ORDER: int = 100

# ── Variety classes (Greenbine everyday $/lb) ─────────────────────────────────
const CLASS_PRICE := { "classic": 9.0, "aroma": 13.0, "hyped": 18.0, "import": 22.0 }
const CLASS_LABEL := { "classic": "Classic", "aroma": "Aroma", "hyped": "Hyped", "import": "Import" }
## NZ / Australian hops in short supply — the priciest hops there are.
const IMPORT_HOPS := ["Nelson Sauvin", "Galaxy", "Riwaka"]
const HYPED_HOPS := ["Citra", "Mosaic", "Strata", "Sabro", "HBC 586", "HBC 630", "Idaho Gem"]
## Modern aroma hops + the imported European nobles (Saaz, Hallertau, Tettnang,
## Spalt, Hersbrucker, the Goldings). American "noble-style" hops stay classic.
const AROMA_HOPS := ["Amarillo", "Simcoe", "El Dorado", "Azacca", "Idaho 7", "Cashmere",
	"Ekuanot", "Vista", "Mandarina Bavaria", "Huell Melon", "Motueka", "Belma", "Lemon Drop",
	"Comet", "Hallertau Mittelfrüh", "Saaz", "Tettnang", "Spalt", "Hersbrucker",
	"East Kent Goldings", "Styrian Goldings"]
## Everything else (Cascade, Centennial, Chinook, CTZ, bittering hops, Fuggle,
## Willamette, Liberty, Mt. Hood…) is "classic".

const SUPPLIERS := {
	"back_shelf": {
		"name": "Back-Shelf Hops", "star": 2, "price_mult": 0.65, "lead_days": 0,
		"crop_age_months": 14, "classes": ["classic", "aroma"],
		"blurb": "Last season's boxes, marked down. Cheap, a little tired — and no hyped hops.",
	},
	"greenbine": {
		"name": "Greenbine Hop Co.", "star": 3, "price_mult": 1.0, "lead_days": 0,
		"crop_age_months": 5, "classes": ["classic", "aroma", "hyped", "import"],
		"blurb": "Big regional grower-merchant. Every variety, this year's crop, steady prices.",
	},
	"lupulin_reserve": {
		"name": "Lupulin Reserve", "star": 4, "price_mult": 1.5, "lead_days": 1,
		"crop_age_months": 1, "classes": ["classic", "aroma", "hyped", "import"],
		"blurb": "Sticky, top-of-the-crop lots fresh off the harvest. Delivered next morning.",
	},
}
const SUPPLIER_ORDER := ["back_shelf", "greenbine", "lupulin_reserve"]
## Home-grown hops are as fresh as it gets.
const HOME_CROP_AGE_MONTHS: int = 1

## Pending deliveries: [{ supplier, var, oz, arrival_day, cost }]
var pending_orders: Array = []

func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and not tm.hour_changed.is_connected(_on_hour_changed):
		tm.hour_changed.connect(_on_hour_changed)

func _on_hour_changed(_hour: int) -> void:
	_check_deliveries()

# ── Catalog ───────────────────────────────────────────────────────────────────

static func variety_class(hop_display: String) -> String:
	if hop_display in IMPORT_HOPS: return "import"
	if hop_display in HYPED_HOPS: return "hyped"
	if hop_display in AROMA_HOPS: return "aroma"
	return "classic"

## Hops this supplier sells: [{ display, var, class }], by class then name.
func catalog(supplier: String) -> Array:
	var classes: Array = SUPPLIERS.get(supplier, {}).get("classes", [])
	var inv = get_node_or_null("/root/IngredientInventory")
	var out: Array = []
	for h in HopDatabase.all_hops():
		if h.inventory_var == "" or (inv and inv.get(h.inventory_var) == null):
			continue
		var c := variety_class(h.display_name)
		if c in classes:
			out.append({ "display": h.display_name, "var": h.inventory_var, "class": c })
	var order := ["classic", "aroma", "hyped", "import"]
	out.sort_custom(func(a, b):
		if a["class"] != b["class"]:
			return order.find(a["class"]) < order.find(b["class"])
		return str(a["display"]) < str(b["display"]))
	return out

func sells(supplier: String, hop_var: String) -> bool:
	for e in catalog(supplier):
		if e["var"] == hop_var:
			return true
	return false

func supplier_name(supplier: String) -> String:
	return str(SUPPLIERS.get(supplier, {}).get("name", supplier))

func supplier_star(supplier: String) -> int:
	return int(SUPPLIERS.get(supplier, {}).get("star", 3))

## Which supplier sells hops of this star grade (labels for the weigh station).
func supplier_for_star(star: int) -> String:
	if star <= 2:
		return "back_shelf"
	if star >= 4:
		return "lupulin_reserve"
	return "greenbine"

## Crop age (months) of bought hops of a star grade — 2★ old, 3★ this year, 4★ fresh.
func crop_age_for_star(star: int) -> int:
	return int(SUPPLIERS[supplier_for_star(star)]["crop_age_months"])

## $/lb before pack discount and skill discount.
func price_per_lb(supplier: String, hop_var: String) -> float:
	var s: Dictionary = SUPPLIERS.get(supplier, {})
	if s.is_empty():
		return 0.0
	return float(CLASS_PRICE[variety_class(hop_display(hop_var))]) * float(s["price_mult"])

func quote(supplier: String, hop_var: String, pack: String, count: int) -> float:
	var p: Dictionary = PACKS.get(pack, PACKS["bag"])
	return price_per_lb(supplier, hop_var) * float(p["lbs"]) * float(maxi(count, 0)) \
		* (1.0 - float(p["discount"])) * _purchasing_discount_mult()

func delivery_days(supplier: String) -> int:
	return _purchasing_sped_up_days(int(SUPPLIERS.get(supplier, {}).get("lead_days", 0)))

func hop_display(hop_var: String) -> String:
	for h in HopDatabase.all_hops():
		if h.inventory_var == hop_var:
			return h.display_name
	return hop_var

# ── Ordering ──────────────────────────────────────────────────────────────────

## Buy `count` packs (bag / box) of `hop_var`. Returns "" on success or a reason.
func place_order(supplier: String, hop_var: String, pack: String, count: int) -> String:
	if not SUPPLIERS.has(supplier):
		return "Unknown supplier."
	if not PACKS.has(pack):
		return "Unknown pack size."
	if count <= 0 or count > MAX_PACKS_PER_ORDER:
		return "Order 1–%d packs." % MAX_PACKS_PER_ORDER
	if not sells(supplier, hop_var):
		return "%s doesn't carry %s." % [supplier_name(supplier), hop_display(hop_var)]
	var cost := quote(supplier, hop_var, pack, count)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.spend_money(cost):
		return "Not enough money (need $%.0f)." % cost
	var order := { "supplier": supplier, "var": hop_var,
		"oz": float(PACKS[pack]["lbs"]) * OZ_PER_LB * count, "cost": cost }
	var days := delivery_days(supplier)
	if days <= 0:
		_deliver(order)
	else:
		var tm = get_node_or_null("/root/TimeManager")
		order["arrival_day"] = (tm.total_day_count() if tm else 0) + days
		pending_orders.append(order)
	orders_changed.emit()
	return ""

func _deliver(order: Dictionary) -> void:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return
	var v := str(order["var"])
	var star := supplier_star(str(order["supplier"]))
	if star == 3:
		# Greenbine = the plain purchased stock every system already reads.
		inv.set(v, float(inv.get(v)) + float(order["oz"]))
		inv.inventory_changed.emit()
	else:
		inv.add_bought_hops(v, float(order["oz"]), star)

func _check_deliveries() -> void:
	if pending_orders.is_empty():
		return
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else 0
	var arrived: Array = pending_orders.filter(func(o): return today >= int(o.get("arrival_day", 0)))
	if arrived.is_empty():
		return
	var gm = get_node_or_null("/root/GameManager")
	for o in arrived:
		_deliver(o)
		pending_orders.erase(o)
		if gm and gm.has_method("show_toast"):
			gm.show_toast("%s delivered %.0f lb of %s." % [supplier_name(str(o["supplier"])),
				float(o["oz"]) / OZ_PER_LB, hop_display(str(o["var"]))], 3.0)
	orders_changed.emit()

## BusinessPurchasing EFFICIENCY: less spent per order (same helper MaltSupplyState,
## CipSupplies and Co2Supply each carry).
func _purchasing_discount_mult() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	return 1.0 - pct / 100.0

## BusinessPurchasing SPEED: shaves days off the delivery ETA (never below same-day).
func _purchasing_sped_up_days(days: int) -> int:
	if days <= 0:
		return 0
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "SPEED", "percent", SkillTreeProgress.unlocked)
	return maxi(0, int(round(float(days) * (1.0 - pct / 100.0))))

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "pending_orders": pending_orders.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	pending_orders = data.get("pending_orders", []).duplicate(true)
