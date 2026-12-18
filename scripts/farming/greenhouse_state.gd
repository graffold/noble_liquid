# greenhouse_state.gd — Autoload "GreenhouseState" (user 11-26).
#
# The hop nursery is also the GREENHOUSE: BED_COUNT beds along its glass walls
# grow any tropical / tender fruit (FruitDB "greenhouse": sugarcane, agave,
# bananas, pineapple, mango, papaya, passion fruit, guava, figs, citrus,
# apricots) at ANY time of year — that's the point of the glass. (Peaches grow
# outside — a summer forest tree.)
#   • plant a start (FruitDB price) → first crop after `grow` days;
#   • trees / canes crop again every `regrow` days; regrow 0 (pineapple,
#     agave) = one crop, then the bed is empty for a new start;
#   • harvest goes into what you're CARRYING (CarryState). If it doesn't all
#     fit, the rest waits on the bed (`waiting`).
# Day-stamped (TimeManager.total_day_count) — no day tick needed.
# Saved via SaveSystem key "greenhouse".
extends Node

signal changed

const BED_COUNT := 6

## beds[i] = {} (empty) or {fruit, planted, last, waiting}
##   planted = day planted · last = day of the last harvest (-1 = none yet)
##   waiting = lbs harvested that didn't fit your carrier
var beds: Array = []

func _ready() -> void:
	reset()

func reset() -> void:
	beds.clear()
	for i in BED_COUNT:
		beds.append({})
	changed.emit()

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm else 0

func bed(i: int) -> Dictionary:
	return beds[i] if i >= 0 and i < beds.size() else {}

func is_empty(i: int) -> bool:
	return bed(i).is_empty()

func fruit_of(i: int) -> String:
	return str(bed(i).get("fruit", ""))

## Day the next crop is ripe (or -1 for an empty bed).
func ready_day(i: int) -> int:
	var b := bed(i)
	if b.is_empty():
		return -1
	var d := FruitDB.def(str(b.fruit))
	if int(b.get("last", -1)) < 0:
		return int(b.planted) + FruitDB.gh_grow(str(b.fruit))
	return int(b.last) + FruitDB.gh_regrow(str(b.fruit))

func days_left(i: int) -> int:
	return maxi(ready_day(i) - _today(), 0)

## 0..1 growth toward the next crop (for the art).
func growth(i: int) -> float:
	var b := bed(i)
	if b.is_empty():
		return 0.0
	var d := FruitDB.def(str(b.fruit))
	var start: int = int(b.planted) if int(b.get("last", -1)) < 0 else int(b.last)
	var span: int = maxi(FruitDB.gh_grow(str(b.fruit)) if int(b.get("last", -1)) < 0 else FruitDB.gh_regrow(str(b.fruit)), 1)
	return clampf(float(_today() - start) / float(span), 0.0, 1.0)

func is_ripe(i: int) -> bool:
	return not is_empty(i) and (_today() >= ready_day(i) or float(bed(i).get("waiting", 0.0)) >= 0.5)

## Today's price for a start: wild fruit in season outside is cheaper (FruitDB.gh_price).
func start_price(key: String) -> float:
	var tm = get_node_or_null("/root/TimeManager")
	return FruitDB.gh_price(key, int(tm.current_season) if tm else FruitDB.SPRING)

func plant_block_reason(i: int, key: String) -> String:
	if not is_empty(i):
		return "Something's already growing here."
	if not (key in FruitDB.greenhouse_plantable()):
		return "That doesn't grow in the greenhouse."
	var price := start_price(key)
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("can_afford") and not em.can_afford(price):
		return "A start costs $%d." % int(price)
	return ""

func plant(i: int, key: String) -> String:
	var why := plant_block_reason(i, key)
	if why != "":
		return why
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("spend_money") and not em.spend_money(start_price(key)):
		return "Not enough money."
	beds[i] = {"fruit": key, "planted": _today(), "last": -1, "waiting": 0.0}
	changed.emit()
	return ""

## Wild saplings dug up in the forest (FruitDB.VOLUNTEERS) you're holding.
func saplings_held() -> Dictionary:
	var out := {}
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci == null:
		return out
	for k in FruitDB.volunteer_keys():
		var n: int = int(ci.get_count(FruitDB.sapling_item(k)))
		if n > 0:
			out[k] = n
	return out

## Plant a dug-up wild sapling: free, and it's already growing (a head start
## of FruitDB.SAPLING_HEAD_START of the grow time).
func plant_sapling(i: int, key: String) -> String:
	if not is_empty(i):
		return "Something's already growing here."
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci == null or not ci.remove(FruitDB.sapling_item(key), 1):
		return "You don't have a %s sapling — dig one up in the forest." % FruitDB.sapling_name(key).to_lower()
	var skip := int(round(float(FruitDB.gh_grow(key)) * FruitDB.SAPLING_HEAD_START))
	beds[i] = {"fruit": key, "planted": _today() - skip, "last": -1, "waiting": 0.0, "wild": true}
	changed.emit()
	return ""

## Harvest into the carrier. Returns {taken, left, error}.
func harvest(i: int, green: bool = false) -> Dictionary:
	if not is_ripe(i):
		return {"error": "Not ripe yet — %d more day%s." % [days_left(i), "" if days_left(i) == 1 else "s"]}
	var b := bed(i)
	var d := FruitDB.def(str(b.fruit))
	var lbs: float = float(b.get("waiting", 0.0))
	if lbs < 0.5:
		lbs = FruitDB.gh_yield(str(b.fruit))
		# a fresh crop: start the clock to the next one
		if FruitDB.gh_regrow(str(b.fruit)) > 0:
			b.last = _today()
		else:
			b["done"] = true   # one crop (pineapple / agave): the bed frees once it's all picked
	var c = get_node_or_null("/root/CarryState")
	var took := lbs
	if c:
		took = float(c.add(str(d.item), lbs, green and bool(d.get("green", false))))
		if took < 0.5:
			b.waiting = lbs
			changed.emit()
			return {"error": "Your %s is full — unload it first." % c.tier_name().to_lower(), "taken": 0.0, "left": lbs}
	b.waiting = maxf(lbs - took, 0.0)
	if float(b.waiting) < 0.5:
		b.waiting = 0.0
		if bool(b.get("done", false)):
			beds[i] = {}
	changed.emit()
	return {"taken": took, "left": float(b.get("waiting", 0.0)) if not beds[i].is_empty() else 0.0}

func clear_bed(i: int) -> void:
	if i >= 0 and i < beds.size():
		beds[i] = {}
		changed.emit()

func get_save_data() -> Dictionary:
	return {"beds": beds.duplicate(true)}

func load_save_data(d: Dictionary) -> void:
	reset()
	var arr: Array = d.get("beds", [])
	for i in mini(arr.size(), BED_COUNT):
		beds[i] = (arr[i] as Dictionary).duplicate(true) if arr[i] is Dictionary else {}
	changed.emit()
