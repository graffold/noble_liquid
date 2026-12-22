# togo_manager.gd
#
# Manages the to-go cooler/shelf in the taproom.
# The player stocks it from their canned/packaged inventory.
# Customers who love the beer (80%+ satisfaction) will check it and may buy.
#
# PRICING:
#   6-pack  = price_per_can × 6  (slight discount vs singles)
#   Case    = price_per_can × 24 (bigger discount, but high volume)
#
# HOW TO SET UP IN GODOT:
#   1. Add a Node to the TaproomScene root. Name it "ToGoManager".
#   2. Attach this script.
#   3. Add it to the "togo_manager" group so customer_base.gd can find it,
#      OR expose it via /root/TaproomManager.get_togo_beers().
#   4. Add a CanvasLayer UI for the restock panel (Tab or separate button).
#      The panel lists beers in inventory and lets the player set stock qty.
#
# STOCK FLOW:
#   - Player opens restock panel (press [R] near the cooler, or from taproom HUD).
#   - Player allocates cans from their PackagingInventory into the cooler.
#   - Each beer entry tracks: name, style, qty_6pack, qty_case, price_per_can.
#   - When a customer buys, stock decreases and EconomyManager is credited.
#   - If stock runs out, that beer is removed from the available list.

extends Node

# ── Stock structure ───────────────────────────────────────────────────────────
# Each entry: { name, style, borough_preference, qty_6pack, qty_case, price_per_can }

var stock: Array = []

# ── Signals ───────────────────────────────────────────────────────────────────

signal stock_updated()
signal sale_made(pack_type: String, beer_name: String, revenue: float)

# ── Ready ─────────────────────────────────────────────────────────────────────

func _ready() -> void:
	# Listen for purchase signals from any customer in the scene
	# (customers emit togo_purchase; we connect in taproom_scene.gd after spawning)
	pass

# ── Public API ────────────────────────────────────────────────────────────────

## Returns the current stock list (used by customer_base.gd to decide what to buy).
func get_togo_beers() -> Array:
	return stock.filter(func(e): return e.get("qty_6pack", 0) > 0 or e.get("qty_case", 0) > 0)

## Player stocks the cooler with cans from inventory.
## Call from the restock UI with the beer entry and how many packs to add.
func add_stock(beer_name: String, beer_style: String, borough_pref: String,
               qty_6pack: int, qty_case: int, price_per_can: float) -> void:
	# Find existing entry for this beer
	for entry in stock:
		if entry["name"] == beer_name:
			entry["qty_6pack"]  += qty_6pack
			entry["qty_case"]   += qty_case
			stock_updated.emit()
			return
	# New beer entry
	stock.append({
		"name":              beer_name,
		"style":             beer_style,
		"borough_preference": borough_pref,
		"qty_6pack":         qty_6pack,
		"qty_case":          qty_case,
		"price_per_can":     price_per_can,
	})
	stock_updated.emit()

## Called when a customer completes a to-go purchase.
## pack_type: "6pack" or "case"
func process_sale(pack_type: String, beer_name: String) -> float:
	var revenue := 0.0
	for entry in stock:
		if entry["name"] != beer_name:
			continue

		var cans_per_pack := 6 if pack_type == "6pack" else 24
		var discount      := 0.90 if pack_type == "6pack" else 0.80   # 10% / 20% off vs singles
		revenue = entry["price_per_can"] * cans_per_pack * discount

		# Deduct stock
		if pack_type == "6pack":
			if entry["qty_6pack"] <= 0:
				print("[ToGoManager] Out of 6-packs for %s." % beer_name)
				return 0.0
			entry["qty_6pack"] -= 1
		else:
			if entry["qty_case"] <= 0:
				# Try to fill a case from 6-pack stock (4 × 6-packs = 1 case)
				if entry["qty_6pack"] >= 4:
					entry["qty_6pack"] -= 4
				else:
					print("[ToGoManager] Not enough stock for a case of %s." % beer_name)
					return 0.0
			else:
				entry["qty_case"] -= 1

		break

	if revenue <= 0.0:
		return 0.0

	# Credit the player
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("add_money"):
		em.add_money(revenue)
		if em.has_method("note_taproom_income"):
			em.note_taproom_income(revenue)
	elif em:
		em.money += revenue

	sale_made.emit(pack_type, beer_name, revenue)
	stock_updated.emit()
	print("[ToGoManager] Sold a %s of %s for $%.2f." % [pack_type, beer_name, revenue])
	return revenue

## Remove a beer from the cooler entirely (e.g. player takes stock back).
func remove_beer(beer_name: String) -> void:
	stock = stock.filter(func(e): return e["name"] != beer_name)
	stock_updated.emit()

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Array:
	return stock.duplicate(true)

func load_save_data(data: Array) -> void:
	stock = data.duplicate(true)
	stock_updated.emit()
