# co2_supply.gd — autoload. The brewery's shared CO2 stock, in pounds.
#
# Real-world basis: craft breweries keep a bulk CO2 tank (usually outside —
# see co2_tank.gd for the physical, placeable version of it) and either order
# deliveries from a gas supplier or run a recovery system that ties into every
# fermenting tank's blow-off / spunding line at once, purifies what comes off,
# and stores it for reuse — carbonation, purging, hop extraction, whatever
# needs it. This autoload is the actual stock behind that tank: capacity,
# current level, delivery ordering, and the recovery system's hourly pull —
# the Co2Tank node is just a visual + interactive front end onto this.
extends Node

## Bulk CO2 tank sizes a brewery can grow into, cheapest (starting) first. Real
## small-craft tanks run ~500 lb; mid-size production breweries commonly step
## up to 1000-1500 lb to cut how often a delivery truck has to show up.
## "cost" is what it takes to swap the CURRENT tank for that size.
const CAPACITY_TIERS: Array = [
	{"lbs": 500.0,  "cost": 0.0},       # the tank that comes with the purchase
	{"lbs": 1000.0, "cost": 3500.0},    # a proper mid-size production tank
	{"lbs": 1500.0, "cost": 6000.0},    # as big as a small craft brewery gets
]

## Share of a batch's CO2 that actually reaches the shared stock. The rest
## vents during the most vigorous early hours before a tank is fully sealed
## up, or is lost to leaks in a small system — real recovery systems recover
## roughly half to three-quarters of what a batch makes.
const RECAPTURE_EFFICIENCY: float = 0.6
## Recovery-skid throughput cap, per fermenting tank, per game hour.
const MAX_RECAPTURE_LBS_PER_TANK_PER_HOUR: float = 2.0

# ── Ordering ──────────────────────────────────────────────────────────────
# Real bulk-CO2 delivery pricing: a per-lb rate for the gas itself, plus a flat
# delivery/hazmat fee that doesn't scale with order size — the reason real
# breweries order in bulk rather than topping up constantly. Rush delivery
# (same day) costs a real premium over standing a few days ahead.
const BASE_PRICE_PER_LB: float = 0.22
const BASE_DELIVERY_FEE: float = 60.0
const DELIVERY_OPTIONS: Array = [
	{"key": "asap",     "label": "ASAP (today)", "days": 0, "price_mult": 1.6,  "fee_mult": 1.5},
	{"key": "tomorrow", "label": "Tomorrow",      "days": 1, "price_mult": 1.25, "fee_mult": 1.15},
	{"key": "two_days", "label": "In 2 Days",     "days": 2, "price_mult": 1.0,  "fee_mult": 1.0},
]

## Phase-1 default = true, same reasoning as CipSupplies.owns_pump: the loop
## should be playable before a proper equipment shop exists to buy it from.
var owns_recovery_system: bool = true

var co2_lbs: float = 30.0   # starting stock so early carbonation/extraction works

# ── Physical tank (bought once from the equipment shop, see co2_tank.gd) ──
var tank_placed: bool = false
var tank_position: Vector2 = Vector2.ZERO
## Which CAPACITY_TIERS entry the tank is currently sized to (0 = starting size).
var tank_tier: int = 0
var capacity_lbs: float = 500.0   # kept in sync with CAPACITY_TIERS[tank_tier]["lbs"]

var _pending_order: Dictionary = {}   # {} = none. Else {lbs, arrival_day, option_key, cost}

func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and not tm.hour_changed.is_connected(_on_hour_changed):
		tm.hour_changed.connect(_on_hour_changed)

func has(lbs: float) -> bool:
	return co2_lbs >= lbs - 0.01

func consume(lbs: float) -> void:
	co2_lbs = maxf(co2_lbs - maxf(lbs, 0.0), 0.0)

func add(lbs: float) -> void:
	co2_lbs = minf(co2_lbs + maxf(lbs, 0.0), capacity_lbs)

func get_pending_order() -> Dictionary:
	return _pending_order.duplicate()

## The next size up, or {} if the tank's already at the biggest one.
func get_next_tier() -> Dictionary:
	var next_idx: int = tank_tier + 1
	if next_idx >= CAPACITY_TIERS.size():
		return {}
	return CAPACITY_TIERS[next_idx]

## Swap in the next tank size. Keeps whatever CO2 is currently in stock — you're
## upgrading the vessel, not refilling it. Returns "" on success, else a reason.
func expand_tank() -> String:
	var next: Dictionary = get_next_tier()
	if next.is_empty():
		return "Already the biggest tank size available."
	var cost: float = float(next["cost"])
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.can_afford(cost):
		return "Not enough money (need $%.0f)." % cost
	em.spend_money(cost)
	tank_tier += 1
	capacity_lbs = float(next["lbs"])
	return ""

## BusinessPurchasing EFFICIENCY: less spent per order (applies to CO2 and to
## CipSupplies' chemical orders alike — see that file's own copy of this).
func _purchasing_discount_mult() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	return 1.0 - pct / 100.0

## BusinessPurchasing SPEED: faster to place an order — shaves days off the
## delivery ETA (never below same-day).
func _purchasing_sped_up_days(days: int) -> int:
	if days <= 0:
		return 0
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "SPEED", "percent", SkillTreeProgress.unlocked)
	return maxi(0, int(round(float(days) * (1.0 - pct / 100.0))))

## A price + lb quote for every delivery option, based on how much is needed
## to top the tank off right now. Call fresh each time the order menu opens —
## the amount (and so the price) shrinks as the tank refills on its own.
func get_order_quotes() -> Array:
	var needed: float = maxf(0.0, capacity_lbs - co2_lbs)
	var discount: float = _purchasing_discount_mult()
	var quotes: Array = []
	for opt in DELIVERY_OPTIONS:
		var cost: float = (needed * BASE_PRICE_PER_LB * float(opt["price_mult"]) + \
			BASE_DELIVERY_FEE * float(opt["fee_mult"])) * discount
		quotes.append({
			"key": opt["key"], "label": opt["label"], "days": opt["days"],
			"lbs": needed, "cost": cost,
		})
	return quotes

## Place a delivery order (tops the tank off to capacity_lbs). option_key is
## one of "asap" / "tomorrow" / "two_days". Returns "" on success, else a
## reason the order couldn't be placed.
func place_order(option_key: String) -> String:
	if not _pending_order.is_empty():
		return "A delivery is already on the way."
	var needed: float = capacity_lbs - co2_lbs
	if needed <= 0.5:
		return "Tank's already full."
	var opt := _find_option(option_key)
	if opt.is_empty():
		return "Unknown delivery option."

	var cost: float = (needed * BASE_PRICE_PER_LB * float(opt["price_mult"]) + \
		BASE_DELIVERY_FEE * float(opt["fee_mult"])) * _purchasing_discount_mult()
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.can_afford(cost):
		return "Not enough money (need $%.0f)." % cost
	em.spend_money(cost)

	var days: int = _purchasing_sped_up_days(int(opt["days"]))

	# ASAP (or sped up to same-day) means the truck's already on its way in.
	if days <= 0:
		add(needed)
		return ""

	var tm = get_node_or_null("/root/TimeManager")
	var arrival_day: int = (tm.total_day_count() if tm else 0) + days
	_pending_order = {
		"lbs": needed, "arrival_day": arrival_day, "option_key": option_key, "cost": cost,
	}
	return ""

func _find_option(key: String) -> Dictionary:
	for opt in DELIVERY_OPTIONS:
		if opt["key"] == key:
			return opt
	return {}

func _on_hour_changed(_hour: int) -> void:
	_check_pending_delivery()
	_run_recapture()

## Every game hour, recapture a share of the CO2 each actively-fermenting tank
## has made so far, straight into the shared stock. One recovery system is
## understood to be plumbed into every fermentor at once (matches how real
## brewery CO2-recovery skids tie into several fermenters on one shared line),
## so there's nothing to individually connect — it just runs.
func _run_recapture() -> void:
	if not owns_recovery_system:
		return
	for fmt in get_tree().get_nodes_in_group("fermentor_tanks"):
		if not is_instance_valid(fmt):
			continue
		if not fmt.has_method("get_recapturable_co2_lbs"):
			continue
		var actively_fermenting: bool = fmt.state in [
			FermentorTank.FermentorState.FERMENTING, FermentorTank.FermentorState.D_REST]
		if not actively_fermenting:
			continue
		var available: float = fmt.get_recapturable_co2_lbs()
		var take: float = minf(available, MAX_RECAPTURE_LBS_PER_TANK_PER_HOUR)
		var drawn: float = fmt.draw_co2_lbs(take)   # marks it "dealt with" on the tank's ledger
		if drawn > 0.0:
			add(drawn * RECAPTURE_EFFICIENCY)         # only this share actually reaches the stock

func _check_pending_delivery() -> void:
	if _pending_order.is_empty():
		return
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else 0
	if today >= int(_pending_order.get("arrival_day", 0)):
		add(float(_pending_order.get("lbs", 0.0)))
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("CO2 delivery arrived: %.0f lb." % _pending_order.get("lbs", 0.0), 3.0)
		_pending_order = {}

func get_save_data() -> Dictionary:
	return {
		"co2_lbs": co2_lbs,
		"owns_recovery_system": owns_recovery_system,
		"tank_placed": tank_placed,
		"tank_position_x": tank_position.x,
		"tank_position_y": tank_position.y,
		"pending_order": _pending_order.duplicate(),
		"tank_tier": tank_tier,
		"capacity_lbs": capacity_lbs,
	}

func load_save_data(data: Dictionary) -> void:
	co2_lbs = data.get("co2_lbs", 30.0)
	owns_recovery_system = data.get("owns_recovery_system", true)
	tank_placed = data.get("tank_placed", false)
	tank_position = Vector2(data.get("tank_position_x", 0.0), data.get("tank_position_y", 0.0))
	_pending_order = data.get("pending_order", {})
	tank_tier = int(data.get("tank_tier", 0))
	capacity_lbs = float(data.get("capacity_lbs", CAPACITY_TIERS[0]["lbs"]))
