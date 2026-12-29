# order_manager.gd
#
# Add to Project ▸ Project Settings ▸ Autoload as "OrderManager".
#
# Bridges tap handles → waiting customers for the full pour-and-serve loop.
#
# FLOW:
#   1. Customer arrives at their bar seat
#      → CustomerBase calls OrderManager.add_order(self, beer_style)
#
#   2. Player holds [E] at a tap handle → pour minigame
#      → TapHandle calls OrderManager.stage_pint(beer_name, beer_style, quality)
#
#   3. Player walks over and CLICKS a waiting customer → serve picker opens
#      → player picks a poured style → OrderManager.try_deliver_style(self, style)
#      → OrderManager hands over that pint, calls customer.receive_pint(),
#        charges EconomyManager (pint price + tip), emits order_fulfilled
#
# HUD integration:
#   Connect to orders_changed signal to rebuild the order ticket list.

extends Node

# ── Signals ───────────────────────────────────────────────────────────────────

signal order_added(order: Dictionary)
signal order_fulfilled(order: Dictionary)
signal pint_staged(pint: Dictionary)
signal orders_changed          # fires after any add / fulfill / stage event

# ── Config ────────────────────────────────────────────────────────────────────

## Base price per pint (in dollars).
const PINT_PRICE: float = 7.0

## BrandMastery PRICE PREMIUM: how much more you charge per pint, by highest
## unlocked tier (0 = not unlocked). Satisfaction is quality-based, not
## price-based (see CustomerBase.calculate_tip / receive_pint), so this is a
## straight bonus with no downside.
const PRICE_PREMIUM_PCT := { 0: 0.0, 1: 5.0, 2: 10.0, 3: 15.0, 4: 20.0 }

## Max distance (px) between player and customer for [E] delivery to work.
const DELIVERY_RADIUS: float = 80.0

# ── State ─────────────────────────────────────────────────────────────────────

## All orders this session (both pending and fulfilled).
var _orders: Array = []

## Poured pints staged on the bar, waiting to be delivered.
var _staged_pints: Array = []

var _id_seq: int = 0

# ── Public API ────────────────────────────────────────────────────────────────

## Called by CustomerBase when the customer reaches their bar seat.
## beer_style should match keys in CustomerBase.BOROUGH_STYLES (e.g. "ipa").
func add_order(customer: Node, beer_style: String) -> int:
	var id := _id_seq
	_id_seq += 1
	var order := {
		"id":        id,
		"customer":  customer,
		"beer_style": beer_style,
		"fulfilled": false,
		"party_unserved": [],   # empty = solo (one pint completes it)
	}
	_orders.append(order)
	order_added.emit(order)
	orders_changed.emit()
	print("[OrderManager] Order #%d: %s wants %s" % [id, customer.name, beer_style])
	return id


## Register a GROUP order: the spokesperson orders one pint per member. serve_members
## = every member in serve order (orderer LAST). One ticket; each serve routes a
## pint to the next member until the table is full.
func add_party_order(orderer: Node, serve_members: Array, beer_style: String) -> int:
	var id := _id_seq
	_id_seq += 1
	var order := {
		"id":        id,
		"customer":  orderer,
		"beer_style": beer_style,
		"fulfilled": false,
		"party_unserved": serve_members.duplicate(),
	}
	_orders.append(order)
	order_added.emit(order)
	orders_changed.emit()
	print("[OrderManager] Party order #%d: table of %d wants %s" % [id, serve_members.size(), beer_style])
	return id


## Called by TapHandle after a pour completes (no active in-tap order).
## beer_style can be "" if the keg has no style metadata.
## Stage a fully-described poured pint on the bar. `pint` carries everything the
## serve score needs: style, beer_quality, pour_tag, glass_id, keg_days_old, etc.
func stage_pint(pint: Dictionary) -> void:
	pint["poured_at"] = Time.get_ticks_msec() / 1000.0
	_staged_pints.append(pint)
	pint_staged.emit(pint)
	orders_changed.emit()
	print("[OrderManager] Pint staged: %s (%s)" % [pint.get("beer_name", "pint"), pint.get("style", "")])


## Auto-match delivery: hands the customer the CLOSEST-style staged pint. Kept as
## a helper (e.g. for a future bartender employee), but the player now serves via
## the explicit click→serve_picker→try_deliver_style path. Returns true on success.
func try_deliver_to(customer: Node) -> bool:
	var order = _order_for(customer)
	if order == null:
		return false   # this customer isn't waiting for anything

	var pint = _best_pint_for(order.get("beer_style", ""))
	if pint == null:
		print("[OrderManager] No pint staged — pour one first!")
		return false

	_staged_pints.erase(pint)
	_hand_over(order, pint, true)   # auto-match = a hired bartender serving
	return true


## A hired bartender hands over a pint they poured and carried themselves (StaffBartender).
## False when this customer isn't waiting any more.
## `cut` = the share of the price a temp keeps.
func serve_by_staff(customer: Node, pint: Dictionary, cut: float = 0.0) -> bool:
	var order = _order_for(customer)
	if order == null:
		return false
	_hand_over(order, pint, true, cut)
	return true


## Serve a SPECIFIC poured style the player picked from the bar (via the serve
## picker). Hands over the oldest staged pint of that exact style. Returns true
## on success. This is the explicit counterpart to try_deliver_to's auto-match.
func try_deliver_style(customer: Node, style: String) -> bool:
	var order = _order_for(customer)
	if order == null:
		return false
	var pint = null
	for p in _staged_pints:
		if str(p.get("style", "")) == style:
			pint = p
			break
	if pint == null:
		return false   # that style isn't on the bar anymore
	_staged_pints.erase(pint)
	_hand_over(order, pint, false)   # serve picker = the player is behind the bar
	return true


## One pint for this order: the next member of a group who's owed one, or the customer.
func _hand_over(order: Dictionary, pint: Dictionary, by_staff: bool, cut: float = 0.0) -> void:
	var party: Array = order.get("party_unserved", [])
	if not party.is_empty():
		# GROUP: hand this pint to the next member still owed a beer.
		var target = null
		while not party.is_empty() and target == null:
			var m = party.pop_front()
			if is_instance_valid(m):
				target = m
		_deliver_pint(target, pint, by_staff, cut)
		var orderer = order.get("customer")
		if is_instance_valid(orderer) and orderer.has_method("set_party_remaining"):
			orderer.set_party_remaining(party.size())
		if party.is_empty():
			order["fulfilled"] = true
			order_fulfilled.emit(order)
		orders_changed.emit()
		return

	# SOLO: one pint completes the order.
	_deliver_pint(order.get("customer"), pint, by_staff, cut)
	order["fulfilled"] = true
	order_fulfilled.emit(order)
	orders_changed.emit()


## The house always gets the pint price. The TIP goes to whoever served it: the
## player's own pocket when they're behind the bar, the hired bartender's when
## staff served (tracked on EconomyManager, never added to the brewery's money).
func _pay_for_pint(customer: Node, by_staff: bool, cut: float = 0.0) -> void:
	var em := get_node_or_null("/root/EconomyManager")
	if em == null or not em.has_method("add_money"):
		return
	var price := _effective_pint_price()
	var tip: float = customer.calculate_tip(price) if customer.has_method("calculate_tip") else 0.0
	price *= 1.0 - cut
	if by_staff:
		em.add_money(price)
		if em.has_method("add_staff_tip"):
			em.add_staff_tip(tip)
	else:
		em.add_money(price + tip)
	if em.has_method("note_taproom_income"):
		em.note_taproom_income(price + (0.0 if by_staff else tip))
	if em.has_method("note_pint_sold"):
		em.note_pint_sold()
	# Some guests have a drink from the back bar as well, once you make your own spirits.
	var dist := get_node_or_null("/root/DistilleryState")
	if dist:
		dist.maybe_pour()
	print("[OrderManager] Sold! $%.2f + $%.2f tip (%s) = $%.2f to the house" % [
		price, tip, "bartender's" if by_staff else "yours", price + (0.0 if by_staff else tip)])


## Hand ONE staged pint to `target`: runs their serve score + collects payment.
## Does NOT decide order fulfillment (the caller does). Shared by solo + party serves.
func _deliver_pint(target: Node, pint: Dictionary, by_staff: bool, cut: float = 0.0) -> void:
	if target == null or not is_instance_valid(target):
		return
	var served := pint.duplicate()
	served["pour_age_sec"] = (Time.get_ticks_msec() / 1000.0) - float(pint.get("poured_at", 0.0))
	if target.has_method("receive_pint"):
		target.receive_pint(served)
	_pay_for_pint(target, by_staff, cut)
	# TaproomEvents: tally toward today's pre-sell minimum, if there is one.
	var tes := get_node_or_null("/root/TaproomEventsState")
	if tes and tes.has_method("record_pint_sold"):
		tes.record_pint_sold()


## Distinct styles currently poured on the bar, as [{style, count}], for the
## serve picker to list. Order matches first-seen (oldest pours first).
func staged_style_counts() -> Array:
	var seen: Dictionary = {}
	var out: Array = []
	for p in _staged_pints:
		var s := str(p.get("style", ""))
		if seen.has(s):
			out[seen[s]]["count"] += 1
		else:
			seen[s] = out.size()
			out.append({"style": s, "count": 1})
	return out


## Returns the nearest waiting customer within DELIVERY_RADIUS of player_pos.
## Used by HUDs to highlight who's about to be served.
func nearest_waiting_customer(player_pos: Vector2) -> Node:
	var best: Node = null
	var best_dist := DELIVERY_RADIUS
	for o in _orders:
		if o["fulfilled"]:
			continue
		var c: Node2D = o.get("customer")
		if c == null or not is_instance_valid(c):
			continue
		var d: float = c.global_position.distance_to(player_pos)
		if d < best_dist:
			best_dist = d
			best = c
	return best


## Returns all unfulfilled orders with valid customer nodes.
func get_active_orders() -> Array:
	var out := []
	for o in _orders:
		if o["fulfilled"]:
			continue
		var c = o.get("customer")
		if c and is_instance_valid(c):
			out.append(o)
	return out


## How many pints are ready on the bar.
func staged_count() -> int:
	return _staged_pints.size()

## Live (read-only) view of the pints sitting on the bar, oldest first. Used by
## the BarPintRail to draw the physical glasses. Don't mutate the result.
func staged_pints() -> Array:
	return _staged_pints

## Bar staging capacity (an upgradeable taproom stat, lives on GameManager).
func bar_capacity() -> int:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.get("bar_pint_capacity") != null:
		return int(gm.bar_pint_capacity)
	return 5

## Free staging slots on the bar right now (>= 0).
func bar_free_slots() -> int:
	return maxi(bar_capacity() - _staged_pints.size(), 0)

## True when the bar is at capacity — no more pints can be staged.
func bar_is_full() -> bool:
	return _staged_pints.size() >= bar_capacity()


## Throw away a pint that's sitting on the bar (badly poured, gone flat, wrong
## beer). Its glass goes to the dishwasher; the beer already left the keg, so it's
## counted as waste. Returns the oz dumped (0 if the pint wasn't on the bar).
func dump_staged_pint(pint: Dictionary) -> float:
	var idx: int = -1
	for i in _staged_pints.size():
		if is_same(_staged_pints[i], pint):
			idx = i
			break
	if idx < 0:
		return 0.0
	_staged_pints.remove_at(idx)
	var fi = get_node_or_null("/root/FloorInventory")
	if fi and fi.has_method("soil_glass"):
		fi.soil_glass(str(pint.get("glass_id", "shaker_pint")))
	var oz: float = float(pint.get("delivered_oz", 0.0))
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("note_pour_waste"):
		em.note_pour_waste(0.0, 0.0, oz)
	orders_changed.emit()
	print("[OrderManager] Dumped a pint off the bar: %s (%.1f oz)" % [pint.get("beer_name", "pint"), oz])
	return oz

## Clear all state (call when taproom closes).
func clear_session() -> void:
	# Pints left sitting on the bar were poured into real glasses — those glasses
	# are now dirty (they don't vanish). Send them to the dishwasher.
	var fi = get_node_or_null("/root/FloorInventory")
	if fi and fi.has_method("soil_glass"):
		for p in _staged_pints:
			fi.soil_glass(str(p.get("glass_id", "shaker_pint")))
	_orders.clear()
	_staged_pints.clear()
	orders_changed.emit()

# ── Internal ──────────────────────────────────────────────────────────────────

## BrandMastery PRICE PREMIUM: today's actual charge-per-pint.
func _effective_pint_price() -> float:
	var tier := _highest_unlocked_tier("BrandMastery", "PRICE PREMIUM")
	var pct: float = PRICE_PREMIUM_PCT.get(tier, 0.0)
	return PINT_PRICE * (1.0 + pct / 100.0)

func _highest_unlocked_tier(tree_key: String, branch_name: String) -> int:
	var best: int = 0
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		if String(n.get("branch", "")).to_upper() == branch_name.to_upper() \
				and SkillTreeProgress.unlocked.has(n.get("id")):
			best = maxi(best, int(n.get("tier", 0)))
	return best

func _order_for(customer: Node):
	for o in _orders:
		if o.get("customer") == customer and not o["fulfilled"]:
			return o
	return null


## Pick the staged pint whose style is CLOSEST to what the customer wanted
## (StyleSimilarity), so substitutes are handled gracefully.
func _best_pint_for(wanted_style: String):
	if _staged_pints.is_empty():
		return null
	var best = null
	var best_pen := -999.0
	for p in _staged_pints:
		var pen: float = StyleSimilarity.substitution_penalty(wanted_style, str(p.get("style", "")))
		if pen > best_pen:   # closer to 0 = better match
			best_pen = pen
			best = p
	return best
