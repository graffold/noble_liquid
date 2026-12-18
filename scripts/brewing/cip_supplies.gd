# cip_supplies.gd — autoload. Tracks the portable CIP pump + cleaning chemical
# stock. Phase 1 uses this as the "you own a pump" gate for running a CIP and as
# the consumable stock the pour minigame draws from. Chemical restocking now
# has a real shop (see the ordering section below, and the Supplies tab on the
# Brewer's Desk computer) — a full movable-pump fixture + deadhead risk is
# still a later slice.
extends Node

## Whether the player owns a portable CIP pump at all.
## Phase-1 default = true so the CIP loop is playable before the shop exists.
var owns_pump: bool = true
## Biggest tank (BBL) this pump can push a spray ball on. Bigger tanks need a
## bigger pump; under-sized = can't reach the CIP arm with enough flow.
var pump_capacity_bbl: float = 30.0

## Cleaning chemical stock, in fluid ounces. Generous Phase-1 starting stock.
var caustic_oz: float = 640.0   # ~5 gal
var acid_oz: float = 320.0      # acid cycle (Phase 2), stocked now
var sani_oz: float = 640.0      # Star San / PAA
## Beer line cleaner concentrate (tap line cleaning, TapLineState). One 5-gal
## cleaning keg fill uses LINE_CLEANER_PER_FILL oz.
var line_oz: float = 80.0
const LINE_CLEANER_PER_FILL: float = 10.0

## Can this pump run a CIP on `tank`? Returns { ok: bool, reason: String }.
func can_cip(tank) -> Dictionary:
	if not owns_pump:
		return { "ok": false, "reason": "You need a portable CIP pump." }
	var pst = get_node_or_null("/root/PumpState")
	if pst and pst.is_failed("cip_pump"):
		return { "ok": false, "reason": "The CIP pump has failed. Replace its seals and gaskets (E on the pump → Service pump)." }
	var cap: float = float(tank.get("capacity_bbl")) if tank != null and tank.get("capacity_bbl") != null else 5.0
	if cap > pump_capacity_bbl + 0.01:
		return { "ok": false, "reason": "Pump too small for a %.0f BBL tank (max %.0f)." % [cap, pump_capacity_bbl] }
	# The pump is a real wheeled cart in the brewery: it runs ONE tank at a time
	# and has to be wheeled up within hose reach. (No cart in the scene — e.g.
	# headless tests — skips this check.)
	var cart = _pump_cart()
	if cart != null and tank != null:
		var tid: int = reg_id(tank)
		var bound: int = int(cart.bound_tank_id())
		if bound >= 0 and bound != tid:
			return { "ok": false, "reason": "The CIP pump is busy on %s." % String(cart.bound_tank_name()) }
		if bound != tid and not cart.in_reach_of(tank):
			return { "ok": false, "reason": "Wheel the CIP pump next to this tank first (E on the pump → Move)." }
	return { "ok": true, "reason": "" }

## Key a tank uses in active_cips: FVs = tank_id, BBTs = their own offset range
## (cip_reg_id), so FV 1 and BBT 1 never share a pump binding / HUD card.
static func reg_id(tank) -> int:
	if tank == null:
		return -1
	if tank.has_method("cip_reg_id"):
		return int(tank.cip_reg_id())
	return int(tank.get("tank_id")) if tank.get("tank_id") != null else -1

## The portable pump cart in the current scene (null if none).
func _pump_cart() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var carts := tree.get_nodes_in_group("cip_pump")
	return carts[0] if not carts.is_empty() else null

func has_caustic() -> bool: return caustic_oz > 0.5
func has_sani() -> bool:    return sani_oz > 0.5
func has_acid() -> bool:    return acid_oz > 0.5
func has_line_cleaner(fills: int = 1) -> bool: return line_oz + 0.01 >= LINE_CLEANER_PER_FILL * float(fills)
## How many cleaning keg fills of line cleaner are on hand.
func line_cleaner_fills() -> int: return int(floor((line_oz + 0.01) / LINE_CLEANER_PER_FILL))

func consume_caustic(oz: float) -> void: caustic_oz = maxf(caustic_oz - maxf(oz, 0.0), 0.0)
func consume_sani(oz: float) -> void:    sani_oz = maxf(sani_oz - maxf(oz, 0.0), 0.0)
func consume_acid(oz: float) -> void:    acid_oz = maxf(acid_oz - maxf(oz, 0.0), 0.0)
func consume_line_cleaner(fills: int = 1) -> void: line_oz = maxf(line_oz - LINE_CLEANER_PER_FILL * float(fills), 0.0)

# ── Ordering (BusinessPurchasing) — the "later slice" mentioned above ───────
# Real-world basis: caustic/acid/sani replenishment ordered from a chemical
# distributor. Same shape as Co2Supply's delivery ordering (a price + flat fee,
# three speed tiers) — but chemicals come as discrete jugs rather than one
# bulk commodity, so QUALITY and QUANTITY land here instead of on CO2:
# QUALITY is a chance the whole order arrives premium-grade (bonus oz across
# the board); QUANTITY is a chance of a free bonus jug of sani thrown in.

## Chemicals come in real container sizes (12-17): a 5-gal PAIL is the small-
## brewery buy; a 55-gal DRUM and a 275-gal IBC TOTE are bulk, a lot cheaper
## per oz (a tote is what a CIP skid draws from), but you pay up front for a lot
## of chemical + more freight. Line cleaner comes in jugs/pails only.
## price = $ per container; freight = extra delivery charge per container.
const OZ_PER_GAL: float = 128.0
const CHEM_UNITS := {
	"caustic": [
		{"key": "pail", "label": "5 gal pail",   "gal": 5.0,   "price": 110.0,  "freight": 0.0},
		{"key": "drum", "label": "55 gal drum",  "gal": 55.0,  "price": 850.0,  "freight": 35.0},
		{"key": "tote", "label": "275 gal tote", "gal": 275.0, "price": 3300.0, "freight": 120.0},
	],
	"acid": [
		{"key": "pail", "label": "5 gal pail",   "gal": 5.0,   "price": 140.0,  "freight": 0.0},
		{"key": "drum", "label": "55 gal drum",  "gal": 55.0,  "price": 1150.0, "freight": 35.0},
		{"key": "tote", "label": "275 gal tote", "gal": 275.0, "price": 4400.0, "freight": 120.0},
	],
	"sani": [
		{"key": "pail", "label": "5 gal pail",   "gal": 5.0,   "price": 165.0,  "freight": 0.0},
		{"key": "drum", "label": "55 gal drum",  "gal": 55.0,  "price": 1400.0, "freight": 35.0},
		{"key": "tote", "label": "275 gal tote", "gal": 275.0, "price": 5500.0, "freight": 120.0},
	],
	"line": [
		{"key": "jug",  "label": "1 gal jug",    "gal": 1.0,   "price": 45.0,   "freight": 0.0},
		{"key": "pail", "label": "5 gal pail",   "gal": 5.0,   "price": 170.0,  "freight": 0.0},
	],
}
const CHEM_NAMES := {"caustic": "Caustic", "acid": "Acid", "sani": "Sanitizer", "line": "Line cleaner"}
const CHEM_ORDER := ["caustic", "acid", "sani", "line"]
const CHEM_BASE_DELIVERY_FEE: float = 25.0
const CHEM_DELIVERY_OPTIONS := [
	{"key": "asap",     "label": "ASAP (today)", "days": 0, "price_mult": 1.6,  "fee_mult": 1.5},
	{"key": "tomorrow", "label": "Tomorrow",      "days": 1, "price_mult": 1.25, "fee_mult": 1.15},
	{"key": "two_days", "label": "In 2 Days",     "days": 2, "price_mult": 1.0,  "fee_mult": 1.0},
]
## BusinessPurchasing QUALITY: extra oz across the board when premium-grade.
const PREMIUM_BONUS_PCT: float = 20.0
## BusinessPurchasing QUANTITY: a free bonus jug of sani on top of the order.
const BONUS_SANI_OZ: float = 64.0

var _pending_chem_order: Dictionary = {}   # {} = none, else {needed, arrival_day, cost, ...}

func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and not tm.hour_changed.is_connected(_on_hour_changed):
		tm.hour_changed.connect(_on_hour_changed)

func _on_hour_changed(_hour: int) -> void:
	_check_chem_delivery()

# ── Container catalog + the order cart ──────────────────────────────────────
## The cart being built on the Supplies tab: "chem:unit_key" -> count.
var chem_cart: Dictionary = {}

## Container options for a chemical (pail/drum/tote …).
static func chem_units(chem: String) -> Array:
	return CHEM_UNITS.get(chem, [])

static func chem_unit(chem: String, key: String) -> Dictionary:
	for u in chem_units(chem):
		if String(u["key"]) == key:
			return u
	return {}

## $ per oz for a container (bulk = cheaper).
static func price_per_oz(chem: String, key: String) -> float:
	var u: Dictionary = chem_unit(chem, key)
	if u.is_empty():
		return 0.0
	return float(u["price"]) / (float(u["gal"]) * OZ_PER_GAL)

func stock_oz(chem: String) -> float:
	match chem:
		"caustic": return caustic_oz
		"acid":    return acid_oz
		"sani":    return sani_oz
		"line":    return line_oz
	return 0.0

func cart_add(chem: String, key: String, n: int = 1) -> void:
	if chem_unit(chem, key).is_empty():
		return
	var k: String = chem + ":" + key
	chem_cart[k] = maxi(0, int(chem_cart.get(k, 0)) + n)
	if int(chem_cart[k]) <= 0:
		chem_cart.erase(k)

func cart_clear() -> void:
	chem_cart.clear()

func cart_is_empty() -> bool:
	return chem_cart.is_empty()

## Oz per chemical the cart would deliver.
func cart_oz() -> Dictionary:
	var out := {"caustic": 0.0, "acid": 0.0, "sani": 0.0, "line": 0.0}
	for k in chem_cart:
		var parts: PackedStringArray = String(k).split(":")
		var u: Dictionary = chem_unit(parts[0], parts[1])
		out[parts[0]] = float(out[parts[0]]) + float(u["gal"]) * OZ_PER_GAL * float(chem_cart[k])
	return out

## [ {chem, key, label, count, cost} ] — for the order summary.
func cart_lines() -> Array:
	var lines: Array = []
	for chem in CHEM_ORDER:
		for u in chem_units(chem):
			var n: int = int(chem_cart.get(chem + ":" + String(u["key"]), 0))
			if n > 0:
				lines.append({"chem": chem, "key": u["key"], "label": "%d × %s %s" % [n, CHEM_NAMES[chem], u["label"]],
					"count": n, "cost": float(u["price"]) * n})
	return lines

## Chemical $ (before delivery speed) and the per-container freight.
func _cart_goods_cost() -> float:
	var c := 0.0
	for L in cart_lines():
		c += float(L["cost"])
	return c

func _cart_freight() -> float:
	var f := 0.0
	for L in cart_lines():
		f += float(chem_unit(String(L["chem"]), String(L["key"]))["freight"]) * int(L["count"])
	return f

func _order_cost(opt: Dictionary) -> float:
	return (_cart_goods_cost() * float(opt["price_mult"]) + \
		(CHEM_BASE_DELIVERY_FEE + _cart_freight()) * float(opt["fee_mult"])) * _purchasing_discount_mult()

## BusinessPurchasing EFFICIENCY: less spent per order (own copy of the same
## helper Co2Supply has — no shared utility class in this codebase).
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

## A price quote for every delivery option for what's in the cart.
func get_chem_order_quotes() -> Array:
	var oz: Dictionary = cart_oz()
	var total_oz: float = float(oz["caustic"]) + float(oz["acid"]) + float(oz["sani"]) + float(oz["line"])
	var quotes: Array = []
	for opt in CHEM_DELIVERY_OPTIONS:
		quotes.append({
			"key": opt["key"], "label": opt["label"], "days": opt["days"],
			"total_oz": total_oz, "cost": _order_cost(opt),
		})
	return quotes

func get_pending_chem_order() -> Dictionary:
	return _pending_chem_order.duplicate(true)

## Place a chemical delivery order for the containers in the cart.
## Returns "" on success, else a reason the order couldn't be placed.
func place_chem_order(option_key: String) -> String:
	if not _pending_chem_order.is_empty():
		return "A chemical delivery is already on the way."
	if cart_is_empty():
		return "Add some pails, drums or totes first."
	var needed: Dictionary = cart_oz()
	var opt := _find_chem_option(option_key)
	if opt.is_empty():
		return "Unknown delivery option."

	var cost: float = _order_cost(opt)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.can_afford(cost):
		return "Not enough money (need $%.0f)." % cost

	# QUALITY: a chance the whole order arrives premium-grade.
	var quality_chance: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "QUALITY", "percent", SkillTreeProgress.unlocked) / 100.0
	var premium: bool = quality_chance > 0.0 and randf() < quality_chance
	if premium:
		for chem in needed.keys():
			needed[chem] = float(needed[chem]) * (1.0 + PREMIUM_BONUS_PCT / 100.0)

	# QUANTITY: a chance of a free bonus jug of sani on top of the order.
	var quantity_chance: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "QUANTITY", "percent", SkillTreeProgress.unlocked) / 100.0
	var bonus_sani: bool = quantity_chance > 0.0 and randf() < quantity_chance
	if bonus_sani:
		needed["sani"] = float(needed["sani"]) + BONUS_SANI_OZ

	em.spend_money(cost)
	cart_clear()
	var days: int = _purchasing_sped_up_days(int(opt["days"]))

	if days <= 0:
		_apply_chem_delivery(needed)
		return ""

	var tm = get_node_or_null("/root/TimeManager")
	var arrival_day: int = (tm.total_day_count() if tm else 0) + days
	_pending_chem_order = {
		"needed": needed, "arrival_day": arrival_day, "option_key": option_key, "cost": cost,
		"premium": premium, "bonus_sani": bonus_sani,
	}
	return ""

func _find_chem_option(key: String) -> Dictionary:
	for opt in CHEM_DELIVERY_OPTIONS:
		if opt["key"] == key:
			return opt
	return {}

func _apply_chem_delivery(amounts: Dictionary) -> void:
	caustic_oz += float(amounts.get("caustic", 0.0))
	acid_oz += float(amounts.get("acid", 0.0))
	sani_oz += float(amounts.get("sani", 0.0))
	line_oz += float(amounts.get("line", 0.0))

func _check_chem_delivery() -> void:
	if _pending_chem_order.is_empty():
		return
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else 0
	if today >= int(_pending_chem_order.get("arrival_day", 0)):
		_apply_chem_delivery(_pending_chem_order.get("needed", {}))
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			var msg := "Chemical delivery arrived."
			if bool(_pending_chem_order.get("premium", false)):
				msg += " Premium-grade — extra concentrate included."
			if bool(_pending_chem_order.get("bonus_sani", false)):
				msg += " Bonus jug of sani thrown in!"
			gm.show_toast(msg, 3.0)
		_pending_chem_order = {}

# ── Active-CIP registry (drives the CIP hub from ANY scene) ─────────────────
# tank_id -> { name, phase, start_gm, end_gm }. Tanks write here on start/stop/
# finish so the hub can show running CIPs even while their scene is unloaded.
var active_cips: Dictionary = {}

func set_cip_status(tank_id: int, tank_name: String, phase: String, start_gm: float, end_gm: float) -> void:
	# Normal pump wear: each caustic / sani cycle that STARTS runs the CIP pump (PumpState).
	var prev: String = str((active_cips.get(tank_id, {}) as Dictionary).get("phase", ""))
	if phase.ends_with("_running") and phase != prev:
		var ps = get_node_or_null("/root/PumpState")
		if ps:
			var cart = _pump_cart()
			ps.add_use_wear("cip_pump", 1.0, (cart as Node2D).global_position if cart is Node2D else null)
	active_cips[tank_id] = { "name": tank_name, "phase": phase, "start_gm": start_gm, "end_gm": end_gm }

func clear_cip_status(tank_id: int) -> void:
	active_cips.erase(tank_id)

# ── CIP clock (game-minutes, brew-step aware) ──────────────────────────────
# Brew-day steps run on their own compressed clock (mash-in "takes" 30 game-min
# but finishes in a few real seconds; boil = 2 game-min per real sec) and do NOT
# push TimeManager forward, so a CIP running alongside a brew would barely move.
# Every brew step credits the game-minutes it represents here, and every CIP
# timer (tanks + HUD) reads now_gm() = TimeManager clock + this credit — so if
# mashing in takes 30 game-min, every running CIP advances 30 min too.
var cip_clock_credit: float = 0.0

## Absolute CIP game-minute clock (monotonic). Use this for ALL CIP timing.
func now_gm() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	var base: float = 0.0
	if tm != null:
		base = float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)
	return base + cip_clock_credit

func has_running_cip() -> bool:
	for id in active_cips:
		var c = active_cips[id]
		if c is Dictionary:
			var ph: String = String(c.get("phase", ""))
			if ph == "caustic_running" or ph == "sani_running":
				return true
	return false

## Brew steps call this with the game-minutes they just represented.
## `real_delta` (seconds) is passed by CONTINUOUS steps (mash rest, boil,
## whirlpool rest) that tick while the world clock is also running — the world
## clock's own advance over that delta is subtracted so it isn't counted twice.
func credit_brew_minutes(mins: float, real_delta: float = 0.0) -> void:
	if mins <= 0.0 or not has_running_cip():
		return
	var world_min: float = 0.0
	var tm = get_node_or_null("/root/TimeManager")
	if tm != null and real_delta > 0.0 and not get_tree().paused:
		world_min = real_delta * (float(tm.game_minutes_per_real_second()) if tm.has_method("game_minutes_per_real_second") \
				else (1440.0 / float(tm.REAL_SECONDS_PER_DAY)) * float(tm.time_scale))
	var extra: float = mins - world_min
	if extra > 0.0:
		cip_clock_credit += extra

# ─── Save / Load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"owns_pump": owns_pump,
		"pump_capacity_bbl": pump_capacity_bbl,
		"caustic_oz": caustic_oz,
		"acid_oz": acid_oz,
		"sani_oz": sani_oz,
		"line_oz": line_oz,
		"active_cips": active_cips.duplicate(true),
		"cip_clock_credit": cip_clock_credit,
		"pending_chem_order": _pending_chem_order.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	owns_pump = data.get("owns_pump", true)
	pump_capacity_bbl = data.get("pump_capacity_bbl", 30.0)
	caustic_oz = data.get("caustic_oz", 640.0)
	acid_oz = data.get("acid_oz", 320.0)
	sani_oz = data.get("sani_oz", 640.0)
	line_oz = float(data.get("line_oz", 80.0))
	cip_clock_credit = float(data.get("cip_clock_credit", 0.0))
	var pending = data.get("pending_chem_order", {})
	_pending_chem_order = pending.duplicate(true) if pending is Dictionary else {}
	# Keys come back from JSON as strings — coerce tank ids back to ints.
	active_cips = {}
	var raw = data.get("active_cips", {})
	if raw is Dictionary:
		for k in raw.keys():
			active_cips[int(k)] = raw[k]
