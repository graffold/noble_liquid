# flavor_supply_state.gd — Autoload singleton ("FlavorSupplyState").
#
# Flavorings for hard seltzer: buying them, mixing them, and making your own.
#
#   BUY      Three companies, like the maltsters: a price and a STAR quality each.
#              Zip Flavor Depot     — 2★, cheapest; weak, so it takes more
#              Orchard Road Extracts— 3★, the everyday default
#              Golden Grove Flavors — 4★, premium; made to order, two days
#            Sold in 1 quart (32 fl oz) bottles. 5★ can't be bought, only steeped at home.
#   MIX      Stir flavors you have into a new one and name it ("Beach Punch"). It's then a
#            flavoring like any other, and you can mix it again any time.
#   YOUR OWN Real flavor extract is fruit steeped in strong food-grade alcohol, strained, and
#            cooked down. Its stars come from time (two weeks to four), how fresh the
#            fruit was, and whether it's wild fruit in its own season. All three make 5★.
#   HAND OFF Once you've made a flavor, a company will make it for you: a setup fee, then a
#            bit over their usual price, at THEIR quality.
#
# stock: item → { "3.0": fl oz }, by star. An item is a READY key or a formula id ("mine_1").
extends Node

signal changed

const BOTTLE_OZ := 32.0
const MAX_BOTTLES := 200

const SUPPLIERS := {
	"zip": {"name": "Zip Flavor Depot", "star": 2, "price_oz": 0.65, "lead_days": 0, "setup": 120.0,
		"blurb": "Flavor by the drum. Cheap, and you can taste that it's cheap."},
	"orchard": {"name": "Orchard Road Extracts", "star": 3, "price_oz": 1.20, "lead_days": 0, "setup": 260.0,
		"blurb": "Honest natural flavors. What most small breweries use."},
	"golden": {"name": "Golden Grove Flavors", "star": 4, "price_oz": 2.20, "lead_days": 2, "setup": 550.0,
		"blurb": "A real flavor house with a lab and a tasting panel. Made to order."},
}
const SUPPLIER_ORDER := ["zip", "orchard", "golden"]
const CUSTOM_MARKUP := 1.25           # a company charges this much more to make YOUR flavor
const CUSTOM_EXTRA_DAYS := 1

## Ready-made flavors: { label, notes (FlavorDatabase, adding up to about 1) }
const READY := {
	"lime": {"label": "Lime", "notes": {"lime": 1.0}},
	"lemon": {"label": "Lemon", "notes": {"lemon": 1.0}},
	"orange": {"label": "Orange", "notes": {"orange": 1.0}},
	"grapefruit": {"label": "Grapefruit", "notes": {"citrus": 1.0}},
	"cherry": {"label": "Black Cherry", "notes": {"stonefruit": 0.6, "berry": 0.4}},
	"raspberry": {"label": "Raspberry", "notes": {"berry": 0.9, "floral": 0.1}},
	"blueberry": {"label": "Blueberry", "notes": {"berry": 1.0}},
	"strawberry": {"label": "Strawberry", "notes": {"strawberry": 1.0}},
	"peach": {"label": "Peach", "notes": {"stonefruit": 1.0}},
	"mango": {"label": "Mango", "notes": {"mango": 1.0}},
	"pineapple": {"label": "Pineapple", "notes": {"pineapple": 1.0}},
	"passion_fruit": {"label": "Passion Fruit", "notes": {"tropical": 1.0}},
	"watermelon": {"label": "Watermelon", "notes": {"melon": 1.0}},
	"green_apple": {"label": "Green Apple", "notes": {"green_apple": 1.0}},
	"grape": {"label": "White Grape", "notes": {"white_grape": 1.0}},
	"coconut": {"label": "Coconut", "notes": {"coconut": 1.0}},
	"ginger": {"label": "Ginger", "notes": {"spicy": 1.0}},
	"mint": {"label": "Mint", "notes": {"mint": 1.0}},
	"vanilla": {"label": "Vanilla", "notes": {"creamy": 0.8, "floral": 0.2}},
}

const MAX_PARTS := 4                  # flavors in one blend
const NAME_MAX := 28

# ── Steeping your own ────────────────────────────────────────────────────────
const MAX_JARS := 4
const MAX_FRUITS := 3                 # kinds of fruit in one jar
const ALCOHOL_OZ_PER_LB := 16.0       # about as much alcohol as crushed fruit
const EXTRACT_OZ_PER_LB := 1.0        # what's left once it's strained and cooked down to a concentrate
const STEEP_DAYS := {14: 2.0, 21: 2.5, 28: 3.0}      # days in the jar → stars…
const FRESH_STARS := 1.0              # …plus up to this for fresh, ripe-picked fruit…
const SEASON_STARS := 1.0             # …and this for wild fruit in season (greenhouse fruit never is)
const PLAIN_FRESH := 0.5              # fruit nobody kept track of (bought, or from an older save)

var stock: Dictionary = {}
## Your flavors: id → { name, kind: "blend" / "own", parts: {item: n} or {fruit: lb}, makers: [supplier] }
var formulas: Dictionary = {}
var jars: Array = []                  # steeping: [{ name, fruits: {fruit: lb}, start_day, told, fresh, season }]
var fruit_lots: Dictionary = {}       # cold storage fruit: item → [{ lbs, fresh 0-1, wild }], oldest first
var pending_orders: Array = []        # [{ supplier, key, bottles, cost, arrival_day }]
var _next_id := 1

func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and not tm.hour_changed.is_connected(_on_hour_changed):
		tm.hour_changed.connect(_on_hour_changed)

func _on_hour_changed(_hour: int) -> void:
	_check_deliveries()
	for j in jars:
		var ready := 2 if jar_days(j) >= 28 else (1 if jar_days(j) >= 14 else 0)
		if ready > int(j.get("told", 0)):
			j["told"] = ready
			_toast("%s is ready to strain. Leave it %d more days and it gets even better." % [j["name"], 28 - jar_days(j)] if ready == 1
				else "%s has steeped four weeks: it's as good as it gets. Strain it at the computer." % j["name"])

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 4.0)

# ── What a flavor is ─────────────────────────────────────────────────────────

func item_name(key: String) -> String:
	if READY.has(key):
		return str(READY[key]["label"])
	return str(formulas.get(key, {}).get("name", key))

## Its FlavorDatabase notes at full strength.
func item_notes(key: String) -> Dictionary:
	if READY.has(key):
		return READY[key]["notes"]
	var f: Dictionary = formulas.get(key, {})
	if f.is_empty():
		return {}
	return fruit_notes(f["parts"]) if f["kind"] == "own" else blend_notes(f["parts"])

## The notes of some flavors mixed by parts: { item: parts }.
func blend_notes(parts: Dictionary) -> Dictionary:
	var lists := {}
	for k in parts:
		lists[k] = item_notes(str(k))
	return _mix_notes(parts, lists)

static func fruit_notes(fruits: Dictionary) -> Dictionary:
	var lists := {}
	for k in fruits:
		lists[k] = {str(SourBeer.FRUIT_NOTE.get(str(k), "fruit")): 1.0}
	return _mix_notes(fruits, lists)

static func _mix_notes(parts: Dictionary, lists: Dictionary) -> Dictionary:
	var total := total_parts(parts)
	var out := {}
	for k in parts:
		for n in lists[k]:
			out[n] = float(out.get(n, 0.0)) + float(lists[k][n]) * float(parts[k]) / maxf(total, 0.001)
	return out

## "Pineapple-Lime", or "Fruit Punch" for three or more: a name to start from.
static func suggest_name(labels: Array) -> String:
	if labels.is_empty():
		return ""
	return "Fruit Punch" if labels.size() > 2 else "-".join(labels)

## A name nobody else has: "Fruit Punch", "Fruit Punch 2"…
func free_name(wanted: String) -> String:
	var base := wanted.strip_edges().left(NAME_MAX)
	if base == "":
		base = "House Flavor"
	var taken: Array = READY.values().map(func(r): return str(r["label"]).to_lower())
	taken += formulas.values().map(func(f): return str(f["name"]).to_lower())
	taken += jars.map(func(j): return str(j["name"]).to_lower())
	var out := base
	var n := 2
	while out.to_lower() in taken:
		out = "%s %d" % [base, n]
		n += 1
	return out

# ── Stock ────────────────────────────────────────────────────────────────────

static func stars_text(star: float) -> String:
	return "%d★" % roundi(star) if absf(star - roundf(star)) < 0.05 else "%.1f★" % star

static func _star_key(star: float) -> String:
	return "%.1f" % star

func add_stock(key: String, star: float, oz: float) -> void:
	var s: Dictionary = stock.get_or_add(key, {})
	s[_star_key(star)] = float(s.get(_star_key(star), 0.0)) + oz
	changed.emit()

func take(key: String, star: float, oz: float) -> bool:
	var s: Dictionary = stock.get(key, {})
	var left: float = float(s.get(_star_key(star), 0.0)) - oz
	if left < -0.01:
		return false
	if left < 0.05:
		s.erase(_star_key(star))
		if s.is_empty():
			stock.erase(key)
	else:
		s[_star_key(star)] = left
	changed.emit()
	return true

func total_oz(key: String) -> float:
	var out := 0.0
	for v in (stock.get(key, {}) as Dictionary).values():
		out += float(v)
	return out

## Everything on the shelf: [{ key, name, star, oz, notes }], by name, best first.
func lots() -> Array:
	var out: Array = []
	for k in stock:
		for s in stock[k]:
			out.append({"key": k, "name": item_name(k), "star": str(s).to_float(), "oz": float(stock[k][s]), "notes": item_notes(k)})
	out.sort_custom(func(a, b): return a["star"] > b["star"] if a["name"] == b["name"] else str(a["name"]) < str(b["name"]))
	return out

## Take `oz` of an item, best bottles first. Returns their average star.
func _take_best(key: String, oz: float) -> float:
	var stars: Array = (stock.get(key, {}) as Dictionary).keys().map(func(s): return str(s).to_float())
	stars.sort()
	stars.reverse()
	var left := oz
	var sum := 0.0
	for s in stars:
		var n := minf(left, float(stock[key][_star_key(s)]))
		take(key, s, n)
		sum += n * s
		left -= n
		if left <= 0.001:
			break
	return sum / maxf(oz, 0.001)

# ── Mixing ───────────────────────────────────────────────────────────────────

## Give one flavor `pct` of the blend. The others make room, keeping their balance with each other, so
## `shares` ({ item: percent }) always make 100.
static func set_share(shares: Dictionary, key: String, pct: float) -> Dictionary:
	var rest := total_parts(shares) - float(shares.get(key, 0.0))
	if rest <= 0.001:
		return {key: 100.0} if pct > 0.0 else {}
	var out := {}
	for k in shares:
		if k != key and pct < 100.0:
			out[k] = float(shares[k]) * (100.0 - pct) / rest
	if pct > 0.0:
		out[key] = pct
	return out

static func total_parts(parts: Dictionary) -> float:
	var out := 0.0
	for k in parts:
		out += float(parts[k])
	return out

## "" if `oz` of this blend can be mixed right now, else what's short.
func mix_block(parts: Dictionary, oz: float) -> String:
	if parts.size() < 2:
		return "Pick at least two flavors."
	if parts.size() > MAX_PARTS:
		return "Four flavors is plenty."
	var total := total_parts(parts)
	for k in parts:
		var need := oz * float(parts[k]) / total
		if total_oz(str(k)) + 0.01 < need:
			return "Needs %.0f oz of %s (you have %.0f)." % [ceilf(need), item_name(str(k)), floorf(total_oz(str(k)))]
	return ""

## Mix a new flavor and give it a name. Returns its id, "" if it can't be mixed.
func create_blend(wanted_name: String, parts: Dictionary, oz: float) -> String:
	if mix_block(parts, oz) != "":
		return ""
	var id := _add_formula(free_name(wanted_name), "blend", parts)
	mix_again(id, oz)
	return id

func mix_again(id: String, oz: float) -> String:
	var parts: Dictionary = formulas[id]["parts"]
	var why := mix_block(parts, oz)
	if why != "":
		return why
	var total := total_parts(parts)
	var star := 0.0
	for k in parts:
		var share := float(parts[k]) / total
		star += _take_best(str(k), oz * share) * share
	add_stock(id, star, oz)
	return ""

func _add_formula(nm: String, kind: String, parts: Dictionary) -> String:
	var id := "mine_%d" % _next_id
	_next_id += 1
	formulas[id] = {"name": nm, "kind": kind, "parts": parts.duplicate(), "makers": []}
	return id

# ── Steeping your own ────────────────────────────────────────────────────────

func jar_days(j: Dictionary) -> int:
	return _today() - int(j["start_day"])

## Stars an extract has earned after this many days, 0 = not ready. `fresh` and `season` are 0-1.
static func steep_star(days: int, fresh: float, season: float) -> float:
	var out := 0.0
	for d in STEEP_DAYS:
		if days >= int(d):
			out = float(STEEP_DAYS[d])
	return snappedf(out + FRESH_STARS * fresh + SEASON_STARS * season, 0.5) if out > 0.0 else 0.0

func jar_star(j: Dictionary, days: int = -1) -> float:
	return steep_star(jar_days(j) if days < 0 else days, float(j.get("fresh", PLAIN_FRESH)), float(j.get("season", 0.0)))

# How good the fruit in cold storage is (CarryState tells us as it's put away).

func note_fruit(item: String, lbs: int, fresh: float, wild: bool) -> void:
	if FruitDB.key_of(item) == "":
		return
	_square_up(item, -lbs)
	fruit_lots.get_or_add(item, []).append({"lbs": lbs, "fresh": fresh, "wild": wild})
	changed.emit()

## The still, the tanks and the kitchen use fruit too, oldest first: forget what's gone.
## `coming` < 0: that much is in the count already, but not in the lots yet.
func _square_up(item: String, coming: int = 0) -> void:
	var ci = get_node_or_null("/root/CraftingInventory")
	var have: int = (ci.get_count(item) if ci else 0) + coming
	var list: Array = fruit_lots.get(item, [])
	var known := 0
	for l in list:
		known += int(l["lbs"])
	while known > maxi(have, 0) and not list.is_empty():
		var gone := mini(known - maxi(have, 0), int(list[0]["lbs"]))
		list[0]["lbs"] = int(list[0]["lbs"]) - gone
		known -= gone
		if int(list[0]["lbs"]) <= 0:
			list.pop_front()

## The best `lbs` of a fruit in cold storage: { fresh 0-1, wild 0-1 }. Doesn't use it up.
func fruit_grade(item: String, lbs: int) -> Dictionary:
	_square_up(item)
	var list: Array = fruit_lots.get(item, []).duplicate()
	list.sort_custom(_better)
	var left := lbs
	var fresh := 0.0
	var wild := 0.0
	for l in list:
		var n := mini(left, int(l["lbs"]))
		fresh += n * float(l["fresh"])
		wild += n * (1.0 if l["wild"] else 0.0)
		left -= n
	fresh += left * PLAIN_FRESH
	return {"fresh": fresh / maxf(lbs, 1.0), "wild": wild / maxf(lbs, 1.0)}

static func _better(a: Dictionary, b: Dictionary) -> bool:
	return float(a["fresh"]) + (1.0 if a["wild"] else 0.0) > float(b["fresh"]) + (1.0 if b["wild"] else 0.0)

## Take the best `lbs` off the books (the caller takes it out of CraftingInventory). Returns its grade.
func take_fruit(item: String, lbs: int) -> Dictionary:
	var out := fruit_grade(item, lbs)
	var list: Array = fruit_lots.get(item, [])
	var by_best := list.duplicate()
	by_best.sort_custom(_better)
	var left := lbs
	for l in by_best:
		var n := mini(left, int(l["lbs"]))
		l["lbs"] = int(l["lbs"]) - n
		left -= n
	fruit_lots[item] = list.filter(func(l): return int(l["lbs"]) > 0)
	return out

func in_season(fruit: String) -> bool:
	return FruitDB.in_season_outside(fruit, FruitDB.now_season(get_tree()))

## What a jar of these would start with: { fresh, season }, each 0-1, averaged by weight.
func jar_grade(fruits: Dictionary) -> Dictionary:
	var fresh := 0.0
	var season := 0.0
	for k in fruits:
		var g := fruit_grade(str(FruitDB.def(str(k)).item), int(fruits[k]))
		fresh += float(g["fresh"]) * float(fruits[k])
		season += float(g["wild"]) * float(fruits[k]) if in_season(str(k)) else 0.0
	var total := maxf(_lbs(fruits), 1.0)
	return {"fresh": fresh / total, "season": season / total}

static func fresh_word(fresh: float) -> String:
	return "picked fresh" if fresh >= 0.8 else ("fairly fresh" if fresh >= 0.45 else "past its best")

static func _lbs(fruits: Dictionary) -> float:
	var out := 0.0
	for k in fruits:
		out += float(fruits[k])
	return out

static func alcohol_for(fruits: Dictionary) -> float:
	return _lbs(fruits) * ALCOHOL_OZ_PER_LB

static func extract_from(fruits: Dictionary) -> float:
	return _lbs(fruits) * EXTRACT_OZ_PER_LB

func steep_block(fruits: Dictionary) -> String:
	var ci = get_node_or_null("/root/CraftingInventory")
	var ii = get_node_or_null("/root/IngredientInventory")
	if fruits.is_empty() or _lbs(fruits) <= 0.0:
		return "Pick some fruit."
	if fruits.size() > MAX_FRUITS:
		return "Three kinds of fruit is plenty for one jar."
	if jars.size() >= MAX_JARS:
		return "All %d jars are full. Strain one first." % MAX_JARS
	for k in fruits:
		var have: int = ci.get_count(str(FruitDB.def(str(k)).item)) if ci else 0
		if have < int(fruits[k]):
			return "Needs %d lb of %s (you have %d)." % [int(fruits[k]), str(FruitDB.def(str(k)).label).to_lower(), have]
	var need := alcohol_for(fruits)
	if ii == null or float(ii.get(Seltzer.ALCOHOL_VAR)) + 0.01 < need:
		return "Needs %.0f oz of food-grade alcohol. Buy it at the computer: Equipment, Brewing Additives." % need
	return ""

## Crush the fruit into a jar of alcohol. `wanted_name` is kept if you've made this one before.
func start_jar(wanted_name: String, fruits: Dictionary, again: bool = false) -> String:
	var why := steep_block(fruits)
	if why != "":
		return why
	var ci = get_node("/root/CraftingInventory")
	var grade := jar_grade(fruits)
	for k in fruits:
		take_fruit(str(FruitDB.def(str(k)).item), int(fruits[k]))
		ci.remove(str(FruitDB.def(str(k)).item), int(fruits[k]))
	get_node("/root/IngredientInventory").consume(Seltzer.ALCOHOL_VAR, alcohol_for(fruits))
	jars.append({"name": wanted_name if again else free_name(wanted_name), "fruits": fruits.duplicate(), "start_day": _today(), "told": 0,
		"fresh": grade["fresh"], "season": grade["season"]})
	changed.emit()
	return ""

## Strain a jar: the extract goes on the shelf, and the recipe is yours to keep.
func strain(index: int) -> String:
	if index < 0 or index >= jars.size():
		return "No such jar."
	var j: Dictionary = jars[index]
	var star := jar_star(j)
	if star <= 0.0:
		return "Not ready. It needs at least 14 days."
	jars.remove_at(index)
	var id := ""
	for k in formulas:
		if formulas[k]["name"] == j["name"]:
			id = k
	if id == "":
		id = _add_formula(str(j["name"]), "own", j["fruits"])
	add_stock(id, star, extract_from(j["fruits"]))
	return ""

# ── The companies ────────────────────────────────────────────────────────────

func supplier_name(supplier: String) -> String:
	return str(SUPPLIERS.get(supplier, {}).get("name", supplier))

func makes(supplier: String, key: String) -> bool:
	return READY.has(key) or supplier in formulas.get(key, {}).get("makers", [])

## What a company sells you: the ready flavors, then any of yours it makes. [{ key, name }]
func catalog(supplier: String) -> Array:
	var out: Array = READY.keys().map(func(k): return {"key": k, "name": item_name(k)})
	out.sort_custom(func(a, b): return str(a["name"]) < str(b["name"]))
	for id in formulas:
		if makes(supplier, id):
			out.append({"key": id, "name": "%s (your recipe)" % item_name(id)})
	return out

func setup_fee(supplier: String) -> float:
	return float(SUPPLIERS[supplier]["setup"]) * _purchasing_discount_mult()

## Give a company your recipe to make. "" on success.
func hand_off(supplier: String, id: String) -> String:
	if not SUPPLIERS.has(supplier) or not formulas.has(id):
		return "They can't make that."
	if makes(supplier, id):
		return "They already make it."
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.spend_money(setup_fee(supplier)):
		return "Not enough money (need $%.0f)." % setup_fee(supplier)
	formulas[id]["makers"].append(supplier)
	changed.emit()
	return ""

func price_per_bottle(supplier: String, key: String) -> float:
	return float(SUPPLIERS[supplier]["price_oz"]) * BOTTLE_OZ * (1.0 if READY.has(key) else CUSTOM_MARKUP)

func quote(supplier: String, key: String, bottles: int) -> float:
	return price_per_bottle(supplier, key) * float(maxi(bottles, 0)) * _purchasing_discount_mult()

func delivery_days(supplier: String, key: String = "") -> int:
	var days := int(SUPPLIERS[supplier]["lead_days"])
	if formulas.has(key):
		days += CUSTOM_EXTRA_DAYS
	return _purchasing_sped_up_days(days)

func place_order(supplier: String, key: String, bottles: int) -> String:
	if not SUPPLIERS.has(supplier) or not makes(supplier, key):
		return "They don't make that."
	if bottles <= 0 or bottles > MAX_BOTTLES:
		return "Order 1–%d bottles." % MAX_BOTTLES
	var cost := quote(supplier, key, bottles)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.spend_money(cost):
		return "Not enough money (need $%.0f)." % cost
	var order := {"supplier": supplier, "key": key, "bottles": bottles, "cost": cost}
	var days := delivery_days(supplier, key)
	if days <= 0:
		_deliver(order)
	else:
		order["arrival_day"] = _today() + days
		pending_orders.append(order)
	changed.emit()
	return ""

func _deliver(o: Dictionary) -> void:
	add_stock(str(o["key"]), float(SUPPLIERS[str(o["supplier"])]["star"]), int(o["bottles"]) * BOTTLE_OZ)

func _check_deliveries() -> void:
	var today := _today()
	for o in pending_orders.filter(func(p): return today >= int(p["arrival_day"])):
		pending_orders.erase(o)
		_deliver(o)
		_toast("%s delivered %d bottle%s of %s." % [supplier_name(str(o["supplier"])), int(o["bottles"]),
			"" if int(o["bottles"]) == 1 else "s", item_name(str(o["key"]))])

## BusinessPurchasing EFFICIENCY / SPEED, same as MaltSupplyState.
func _purchasing_discount_mult() -> float:
	return 1.0 - SkillTreeDatabase.max_effect("BusinessPurchasing", "EFFICIENCY", "percent", SkillTreeProgress.unlocked) / 100.0

func _purchasing_sped_up_days(days: int) -> int:
	if days <= 0:
		return 0
	var pct: float = SkillTreeDatabase.max_effect("BusinessPurchasing", "SPEED", "percent", SkillTreeProgress.unlocked)
	return maxi(0, roundi(float(days) * (1.0 - pct / 100.0)))

# ── Save / Load ──────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"stock": stock.duplicate(true), "formulas": formulas.duplicate(true), "jars": jars.duplicate(true),
		"pending_orders": pending_orders.duplicate(true), "fruit_lots": fruit_lots.duplicate(true), "next_id": _next_id}

func load_save_data(data: Dictionary) -> void:
	stock = data.get("stock", {}).duplicate(true)
	formulas = data.get("formulas", {}).duplicate(true)
	jars = data.get("jars", []).duplicate(true)
	pending_orders = data.get("pending_orders", []).duplicate(true)
	fruit_lots = data.get("fruit_lots", {}).duplicate(true)
	_next_id = int(data.get("next_id", 1))
	changed.emit()
