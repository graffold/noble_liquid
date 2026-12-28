# carry_state.gd — Autoload "CarryState" (class_name Carry). User 11-26.
#
# Forest produce (fruit, potatoes) no longer drops straight into the inventory:
# it goes into what you're CARRYING, and you have to put it away —
#   • the BREWERY (walk in: it's unloaded into cold storage, on the books), or
#   • the OG's hidden PANTRY in the cave (PantryState — off the books, cold, a
#     month of keeping). From the still valley you can lower a load straight
#     down the old hatch to the pantry — the cleared forest path makes that
#     the quick route.
#
# Carriers: BASKET (start, 60 lb) → BACKPACK (100 lb, bought) → WHEELBARROW
# (400 lb, metal shop). Owning = having the item in CraftingInventory. The
# wheelbarrow is pushed: you walk slower and it can't go into the cave (no
# ladders, no crawlways) — park it to go underground.
#
# Freshness (per lot): ripe fruit has LIFE (cave-days of keeping, 30 when
# picked). Carried it's warm and jostled: it burns life fast. Green (unripe)
# fruit doesn't age until it RIPENS (pantry ~14 days; faster when warm) — then
# its 30 days start. Past its life a lot rots: −25% a day.
# Shared lot rules live here as statics; PantryState reuses them.
class_name Carry
extends Node

signal changed

const TIERS := {
	"basket":      {"name": "Basket",      "cap": 60.0,  "item": "",            "speed": 1.0},
	"backpack":    {"name": "Backpack",    "cap": 100.0, "item": "backpack",    "speed": 1.0},
	"wheelbarrow": {"name": "Wheelbarrow", "cap": 400.0, "item": "wheelbarrow", "speed": 0.7},
}
const TIER_ORDER := ["basket", "backpack", "wheelbarrow"]
const BACKPACK_PRICE := 60.0

## What goes in the carrier (everything else forest-y still goes straight to
## the inventory — herbs, yeast, wood are light / handled elsewhere).
## Everything carried (not pocketed): potatoes + every fruit in FruitDB.
static var CARRY_ITEMS: Array = ["potatoes"] + FruitDB.items()
## Fruit (ages, feels the bananas' ethylene). Can it be picked green: can_green().
static var FRUIT_ITEMS: Array = FruitDB.items()
static var NAMES: Dictionary = _build_names()

static func _build_names() -> Dictionary:
	var out := {"potatoes": "Potatoes"}
	for k in FruitDB.FRUITS:
		out[str(FruitDB.FRUITS[k].item)] = str(FruitDB.FRUITS[k].label)
	out["foraged_fruit"] = "Wild Fruit"
	return out

static func can_green(item: String) -> bool:
	return bool(FruitDB.by_item(item).get("green", false))

const FRESH_LIFE := 30.0          # cave-days a ripe lot keeps
const POTATO_LIFE := 90.0
const BANANA_LIFE := 10.0         # bananas go fast (and push everything near them)
const GREEN_RIPEN := 14.0         # cave-days for green fruit to ripen
const ROT_PER_DAY := 0.25         # share lost every day past its life
## Life / ripening burned per day, by where the lot is.
const RATE_CARRIED := 12.0        # ripe fruit turns after ~2½ days carried (warm, jostled)
const RATE_PANTRY := 1.0          # cold cave: a month
const ETHYLENE_MULT := 2.0        # bananas nearby: ripe life burns 2×…
const ETHYLENE_RIPEN_MULT := 3.0  # …and green fruit ripens 3× faster

var tier: String = "basket"
var lots: Array = []              # [{item, lbs, green, ripen, life, early, wild}]

func _ci():
	return get_node_or_null("/root/CraftingInventory")

func _toast(t: String, sec: float = 2.5) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(t, sec)

# ── Lots (shared with PantryState) ──────────────────────────────────────────

static func new_lot(item: String, lbs: float, green: bool, wild: bool = false) -> Dictionary:
	var life := full_life(item)
	return {"item": item, "lbs": lbs, "green": green and can_green(item),
			"ripen": GREEN_RIPEN if green else 0.0, "life": life, "early": green and can_green(item), "wild": wild}

## Cave-days a just-ripe lot keeps.
static func full_life(item: String) -> float:
	var life := FRESH_LIFE
	if item == "potatoes":
		life = POTATO_LIFE
	elif item == "bananas":
		life = BANANA_LIFE
	else:
		life = float(FruitDB.by_item(item).get("life", FRESH_LIFE))   # berries go fast, apples keep
	return life

## 0 (gone soft) … 1 (picked ripe today). Fruit picked green never gets past half: it ripens,
## but it never gets the flavor of the plant.
static func freshness(lot: Dictionary) -> float:
	var f := 1.0 if bool(lot.green) else clampf(float(lot.life) / full_life(str(lot.item)), 0.0, 1.0)
	return f * (0.5 if bool(lot.get("early", false)) else 1.0)

static func is_ripe(lot: Dictionary) -> bool:
	return not bool(lot.get("green", false))

## One day of keeping at `rate`, with or without bananas nearby. Returns lbs lost.
static func age_lot(lot: Dictionary, rate: float, ethylene: bool) -> float:
	if bool(lot.green):
		lot.ripen = float(lot.ripen) - rate * (ETHYLENE_RIPEN_MULT if ethylene else 1.0)
		if float(lot.ripen) <= 0.0:
			lot.green = false
			lot.ripen = 0.0
		return 0.0
	var burn := rate * (ETHYLENE_MULT if ethylene and str(lot.item) != "bananas" and str(lot.item) in FRUIT_ITEMS else 1.0)
	lot.life = float(lot.life) - burn
	if float(lot.life) < 0.0:
		var lost := float(lot.lbs) * ROT_PER_DAY
		lot.lbs = float(lot.lbs) - lost
		return lost
	return 0.0

## "fresh 24 d" / "green — ripe in 9 d" / "going soft" / "rotting"
static func lot_status(lot: Dictionary, rate: float = RATE_PANTRY) -> String:
	if bool(lot.green):
		return "green — ripe in ~%d d" % int(ceil(float(lot.ripen) / maxf(rate, 0.01)))
	var d := float(lot.life) / maxf(rate, 0.01)
	if float(lot.life) < 0.0:
		return "rotting"
	if d < 2.0:
		return "going soft"
	return "fresh ~%d d" % int(d)

static func lots_lbs(arr: Array) -> float:
	var t := 0.0
	for l in arr:
		t += float(l.lbs)
	return t

static func item_name(item: String) -> String:
	return str(NAMES.get(item, item.capitalize()))

# ── Carriers ────────────────────────────────────────────────────────────────

func owns(t: String) -> bool:
	var it: String = str((TIERS.get(t, {}) as Dictionary).get("item", ""))
	if it == "":
		return true
	var c = _ci()
	return c != null and int(c.get_count(it)) > 0

func owned_tiers() -> Array:
	var out: Array = []
	for t in TIER_ORDER:
		if owns(t):
			out.append(t)
	return out

func tier_name(t: String = "") -> String:
	return str((TIERS.get(tier if t == "" else t, {}) as Dictionary).get("name", "Basket"))

func capacity() -> float:
	return float((TIERS.get(tier, TIERS["basket"]) as Dictionary).cap)

func load_lbs() -> float:
	return lots_lbs(lots)

func space_left() -> float:
	return maxf(capacity() - load_lbs(), 0.0)

func is_wheelbarrow() -> bool:
	return tier == "wheelbarrow"

func speed_mult() -> float:
	return float((TIERS.get(tier, TIERS["basket"]) as Dictionary).speed)

## Switch carrier — the load comes along if it fits ("" = done).
func switch_block_reason(t: String) -> String:
	if not TIERS.has(t):
		return "No such carrier."
	if not owns(t):
		return "You don't have a %s." % tier_name(t)
	if t == tier:
		return "You've already got the %s." % tier_name(t)
	if load_lbs() > float(TIERS[t].cap) + 0.01:
		return "The %s can't hold the %.0f lb you're carrying — unload first." % [tier_name(t), load_lbs()]
	return ""

func switch_to(t: String) -> String:
	var why := switch_block_reason(t)
	if why != "":
		return why
	tier = t
	changed.emit()
	return ""

## Scenes the wheelbarrow can't go into ("" = fine). The cave is fine since
## 12-02: the OG's haulage way is wide, and his lift takes a loaded wheelbarrow
## once it has a cart deck (CaveState.og_lift_tier 3) — ladders it can't climb
## (cave_dig_controller blocks that). The pantry's door off the crawlway is
## still too narrow.
func scene_block_reason(scene_path: String) -> String:
	if is_wheelbarrow() and scene_path.ends_with("pantry.tscn"):
		return "The wheelbarrow won't fit through the pantry door. Swap carriers first (brewery door, the still's hatch, or the pantry)."
	return ""

func buy_backpack() -> String:
	if owns("backpack"):
		return "You already have a backpack."
	var em = get_node_or_null("/root/EconomyManager")
	if em and not em.spend_money(BACKPACK_PRICE):
		return "A backpack costs $%d." % int(BACKPACK_PRICE)
	_ci().add("backpack", 1)
	changed.emit()
	return ""

# ── Picking + unloading ─────────────────────────────────────────────────────

static func carries(item: String) -> bool:
	return item in CARRY_ITEMS

## Put up to `lbs` in the carrier. Returns the lbs that fit. `wild` = picked in the forest.
func add(item: String, lbs: float, green: bool = false, wild: bool = false) -> float:
	var take := minf(lbs, space_left())
	if take <= 0.0:
		return 0.0
	# merge into a same-kind lot picked today (same freshness)
	var fresh := new_lot(item, take, green, wild)
	for l in lots:
		if str(l.item) == item and bool(l.green) == bool(fresh.green) and is_equal_approx(float(l.life), float(fresh.life)) \
				and is_equal_approx(float(l.ripen), float(fresh.ripen)) and bool(l.get("wild", false)) == wild \
				and bool(l.get("early", false)) == bool(fresh.early):
			l.lbs = float(l.lbs) + take
			changed.emit()
			return take
	lots.append(fresh)
	changed.emit()
	return take

func carried_of(item: String) -> float:
	var t := 0.0
	for l in lots:
		if str(l.item) == item:
			t += float(l.lbs)
	return t

## Brewery: everything goes into cold storage (CraftingInventory, on the books).
## Green fruit just finishes ripening in the walk-in. Returns lbs unloaded.
func unload_to_brewery() -> float:
	if lots.is_empty():
		return 0.0
	var c = _ci()
	var fs = get_node_or_null("/root/FlavorSupplyState")      # remembers how good the fruit was
	var total := 0.0
	for l in lots:
		var n := int(round(float(l.lbs)))
		if n > 0 and c:
			c.add(str(l.item), n)
			if fs:
				fs.note_fruit(str(l.item), n, freshness(l), bool(l.get("wild", false)))
		total += float(l.lbs)
	lots.clear()
	changed.emit()
	return total

## Hand the whole load to the pantry (it decides shelf placement). Returns lbs moved.
func unload_to_pantry() -> float:
	var p = get_node_or_null("/root/PantryState")
	if p == null or lots.is_empty():
		return 0.0
	var moved: float = p.store_lots(lots)
	changed.emit()
	return moved

func hud_text() -> String:
	return "%s %.0f/%.0f lb" % [tier_name(), load_lbs(), capacity()]

# ── Day ─────────────────────────────────────────────────────────────────────

func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	var lost := 0.0
	for l in lots:
		lost += age_lot(l, RATE_CARRIED, false)
	lots = lots.filter(func(l): return float(l.lbs) >= 1.0)
	if lost >= 1.0:
		_toast("Fruit's going bad in your %s (−%.0f lb). Get it into storage." % [tier_name().to_lower(), lost], 3.5)
	changed.emit()

# ── Brewery auto-unload (walking in) ────────────────────────────────────────

const BREWERY_SCENE := "res://scenes/main.tscn"
var _last_scene: String = ""

func _process(_dt: float) -> void:
	var cs := get_tree().current_scene
	var p: String = cs.scene_file_path if cs else ""
	if p == _last_scene:
		return
	_last_scene = p
	if p == BREWERY_SCENE and not lots.is_empty():
		var n := unload_to_brewery()
		if n >= 1.0:
			_toast("Unloaded %.0f lb into the brewery's cold storage." % n, 3.0)

# ── Save ────────────────────────────────────────────────────────────────────

func reset() -> void:
	tier = "basket"
	lots = []
	changed.emit()

func get_save_data() -> Dictionary:
	return {"tier": tier, "lots": lots.duplicate(true)}

func load_save_data(d: Dictionary) -> void:
	tier = str(d.get("tier", "basket"))
	if not TIERS.has(tier):
		tier = "basket"
	lots = (d.get("lots", []) as Array).duplicate(true)
	changed.emit()
