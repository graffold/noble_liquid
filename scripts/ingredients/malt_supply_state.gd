# malt_supply_state.gd — Autoload singleton ("MaltSupplyState").
#
# Buying malt. Three suppliers, each with its own price and STAR quality
# (MaltQuality: 2★ = 40, 3★ = 60, 4★ = 80). 5★ malt can't be bought — only grown
# and malted at home with maxed farm knowledge (see MaltQuality / FarmKnowledge).
#
#   Clonewood Bulk Grain   — 2★, cheapest; the odd sack comes in at 1★.
#   Riverbend Malting      — 3★, the everyday default; always in stock. Its malt
#                            IS the plain "purchased" stock (IngredientInventory vars).
#   Copper Kiln Maltsters  — 4★, premium; delivered the next day.
#
# Clonewood/Copper Kiln sacks are kept apart by star in
# IngredientInventory.bought_malt_bands so the weigh station can offer them as
# their own sources. Orders come in 50 lb sacks (the weigh minigame's bag).
# BusinessPurchasing EFFICIENCY/SPEED apply, same as CipSupplies chemical orders.
extends Node

signal orders_changed

const SACK_LBS: float = 50.0
const MAX_SACKS_PER_ORDER: int = 200

const SUPPLIERS := {
	"clonewood": {
		"name": "Clonewood Bulk Grain", "star": 2,
		"base_price": 0.55, "specialty_price": 1.25, "lead_days": 0,
		"blurb": "Sacks by the pallet, no questions asked. Cheap — and the odd sack is rough.",
	},
	"riverbend": {
		"name": "Riverbend Malting", "star": 3,
		"base_price": 0.80, "specialty_price": 1.80, "lead_days": 0,
		"blurb": "The dependable maltster every brewery in town runs on. Always in stock.",
	},
	"copper_kiln": {
		"name": "Copper Kiln Maltsters", "star": 4,
		"base_price": 1.35, "specialty_price": 3.00, "lead_days": 1,
		"blurb": "Small-batch kilning the award-winners swear by. Delivered next morning.",
	},
}
const SUPPLIER_ORDER := ["clonewood", "riverbend", "copper_kiln"]

## Clonewood: chance each sack is a rough lot (1★ instead of 2★).
const CLONEWOOD_ROUGH_SACK_CHANCE: float = 0.15

## Pending deliveries: [{ supplier, var, lbs, star_lbs: {star: lbs}, arrival_day, cost }]
var pending_orders: Array = []

func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and not tm.hour_changed.is_connected(_on_hour_changed):
		tm.hour_changed.connect(_on_hour_changed)

func _on_hour_changed(_hour: int) -> void:
	_check_deliveries()

# ── Catalog ───────────────────────────────────────────────────────────────────

## Every malt that can be bought: [{ display, var, category }], base malts first.
func buyable_grains() -> Array:
	var out: Array = []
	for g in GrainDatabase.all_grains():
		if g.inventory_var == "":
			continue
		out.append({ "display": g.display_name, "var": g.inventory_var, "category": g.category })
	out.sort_custom(func(a, b):
		if int(a["category"]) != int(b["category"]):
			return int(a["category"]) < int(b["category"])
		return str(a["display"]) < str(b["display"]))
	return out

func supplier_name(supplier: String) -> String:
	return str(SUPPLIERS.get(supplier, {}).get("name", supplier))

func supplier_star(supplier: String) -> int:
	return int(SUPPLIERS.get(supplier, {}).get("star", 3))

## Which supplier sells malt of this star grade (labels for the weigh station).
func supplier_for_star(star: int) -> String:
	if star <= 2:
		return "clonewood"
	if star >= 4:
		return "copper_kiln"
	return "riverbend"

## $/lb before skill discounts. Base malts use the base price; everything else
## (crystal, roasted, specialty) the specialty price.
func price_per_lb(supplier: String, grain_var: String) -> float:
	var s: Dictionary = SUPPLIERS.get(supplier, {})
	if s.is_empty():
		return 0.0
	return float(s["base_price"]) if _is_base(grain_var) else float(s["specialty_price"])

func quote(supplier: String, grain_var: String, sacks: int) -> float:
	return price_per_lb(supplier, grain_var) * SACK_LBS * float(maxi(sacks, 0)) * _purchasing_discount_mult()

func delivery_days(supplier: String) -> int:
	return _purchasing_sped_up_days(int(SUPPLIERS.get(supplier, {}).get("lead_days", 0)))

func _is_base(grain_var: String) -> bool:
	for g in GrainDatabase.all_grains():
		if g.inventory_var == grain_var:
			return g.category == GrainDatabase.Category.BASE
	return false

# ── Ordering ──────────────────────────────────────────────────────────────────

## Buy `sacks` × 50 lb of `grain_var` from `supplier`, as bags or blown into a silo. Returns "" on success or a
## reason it couldn't be placed.
func place_order(supplier: String, grain_var: String, sacks: int, silo_id: int = -1) -> String:
	if not SUPPLIERS.has(supplier):
		return "Unknown supplier."
	if sacks <= 0 or sacks > MAX_SACKS_PER_ORDER:
		return "Order 1–%d sacks." % MAX_SACKS_PER_ORDER
	if price_per_lb(supplier, grain_var) <= 0.0 or not _known_grain(grain_var):
		return "They don't sell that."
	var cost := quote(supplier, grain_var, sacks)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.can_afford(cost):
		return "Not enough money (need $%.0f)." % cost
	var why := room_problem(grain_var, SACK_LBS * sacks, silo_id)
	if why != "":
		return why
	em.spend_money(cost)

	var star_lbs := _roll_sack_stars(supplier, sacks)
	var order := { "supplier": supplier, "var": grain_var, "lbs": SACK_LBS * sacks,
		"star_lbs": star_lbs, "cost": cost, "silo": silo_id }
	var days := delivery_days(supplier)
	if days <= 0:
		_deliver(order)
	else:
		var tm = get_node_or_null("/root/TimeManager")
		order["arrival_day"] = (tm.total_day_count() if tm else 0) + days
		pending_orders.append(order)
	orders_changed.emit()
	return ""

## Why this much malt can't be delivered there ("" = it fits).
func room_problem(grain_var: String, lbs: float, silo_id: int = -1) -> String:
	if silo_id < 0:
		return get_node("/root/MaltStorage").room_for(grain_var, lbs)
	var sm = get_node("/root/SiloManager")
	if not sm.takes(silo_id, grain_var):
		return "That silo can't take this malt."
	var room: float = sm.room_in(silo_id)
	for o in pending_orders:
		if int(o.get("silo", -1)) == silo_id:
			if str(o["var"]) != grain_var:
				return "%s is already on its way to that silo." % grain_display(str(o["var"]))
			room -= float(o["lbs"])
	return "" if lbs <= room + 0.1 else "That silo only has room for %d lb more." % int(maxf(room, 0.0))

## How the sacks grade out: { "star": lbs } (JSON-safe keys). Only Clonewood varies.
func _roll_sack_stars(supplier: String, sacks: int) -> Dictionary:
	var star := supplier_star(supplier)
	var out := {}
	for i in sacks:
		var s := star
		if supplier == "clonewood" and randf() < CLONEWOOD_ROUGH_SACK_CHANCE:
			s = 1
		out[str(s)] = float(out.get(str(s), 0.0)) + SACK_LBS
	return out

func _deliver(order: Dictionary) -> void:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return
	var v := str(order["var"])
	var star_lbs: Dictionary = order.get("star_lbs", {})
	for sk in star_lbs:
		var lbs := float(star_lbs[sk])
		var silo_id := int(order.get("silo", -1))
		if silo_id >= 0:                    # whatever the silo won't take comes in bags
			var q: float = MaltQuality.PURCHASED if int(sk) == 3 else MaltQuality.quality_for_star(int(sk))
			lbs -= get_node("/root/SiloManager").fill(silo_id, v, lbs, q, false)
			if lbs <= 0.0:
				continue
		if int(sk) == 3:
			# Riverbend = the plain purchased stock every system already reads.
			inv.set(v, float(inv.get(v)) + lbs)
			inv.inventory_changed.emit()
		else:
			inv.add_bought_malt(v, lbs, int(sk))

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
			gm.show_toast("%s delivered %d lbs of %s." % [supplier_name(str(o["supplier"])),
				int(o["lbs"]), grain_display(str(o["var"]))], 3.0)
	orders_changed.emit()

func _known_grain(grain_var: String) -> bool:
	return get_node_or_null("/root/IngredientInventory") != null \
		and get_node("/root/IngredientInventory").get(grain_var) != null

func grain_display(grain_var: String) -> String:
	for g in GrainDatabase.all_grains():
		if g.inventory_var == grain_var:
			return g.display_name
	return grain_var

## BusinessPurchasing EFFICIENCY: less spent per order (same helper CipSupplies
## and Co2Supply each carry — no shared utility class in this codebase).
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
