# pantry_state.gd — Autoload "PantryState" (class_name Pantry). User 11-26.
#
# The OG's hidden pantry: a cold storeroom off the old pipe's crawlway (door at
# CaveState.PANTRY_DOOR_CELL), found along with the spring. Drawn like the
# brewery (scenes/pantry.tscn), not the cave grid. Everything in here is OFF
# THE BOOKS — the still draws its fruit (and the grain stash) from here.
#
#   • ROOM: a GRID_W × GRID_H tile grid. It starts as the OG's little 4×3 room
#     (+ the door nook and the hatch nook); dig out a rock tile next to the
#     floor (DIG_MINUTES) to grow it, then BUILD on the new floor: a shelf
#     (more fruit storage) or a barrel rack (ages spirit, like the cave cellar).
#   • SHELVES hold fruit lots (SHELF_LBS each). Cold cave: ripe fruit keeps a
#     month (Carry.RATE_PANTRY); green fruit ripens here first.
#   • BANANAS give off ethylene: fruit on the same shelf or a NEIGHBOURING one
#     (8 tiles around) goes off twice as fast — and green fruit ripens 3× faster.
#     So: keep bananas on their own shelf, away from the fruit… unless you want
#     those green apples ripe by the weekend.
#   • THE OG'S STASH (one time, the crates): glass jars, barrels, grain.
#   • RACKS: the OG's rack + built ones age barrels through CaveCellarState at
#     virtual cellar cells (CaveAging.pantry_cell_for) — no rack limit; a bigger
#     dug-out room is a bigger, steadier chamber.
class_name Pantry
extends Node

signal changed

const GRID_W := 26        # room to dig: barrels need space (user 11-26)
const GRID_H := 18
const START_OPEN := [
	Vector2i(3, 7), Vector2i(4, 7), Vector2i(5, 7), Vector2i(6, 7),
	Vector2i(3, 8), Vector2i(4, 8), Vector2i(5, 8), Vector2i(6, 8),
	Vector2i(3, 9), Vector2i(4, 9), Vector2i(5, 9), Vector2i(6, 9),
	Vector2i(2, 8),   # door nook (west) → the cave crawlway
	Vector2i(5, 6),   # hatch nook (north) → ladder up to the still valley
]
const DOOR_TILE := Vector2i(2, 8)
const HATCH_TILE := Vector2i(5, 6)
const START_FIXTURES := {
	"3,7": "shelf", "4,7": "shelf", "6,7": "crate", "6,9": "rack", "3,9": "hooks",
}
const SHELF_LBS := 150.0
const DIG_MINUTES := 120.0
const SHELF_COST := {"plank": 2, "beam": 1}
const RACK_COST := {"plank": 4, "beam": 2}

## The OG's stash, found in his crates (once).
const STASH_JARS := 24
const STASH_BARRELS := 3
const STASH_GRAIN := {"corn": 40.0, "rye": 30.0, "malt": 15.0}
const HATCH_MINUTES := 10.0

var open_tiles: Array = []        # Array[Vector2i]
var fixtures: Dictionary = {}     # "x,y" → "shelf" | "rack" | "crate"
var shelves: Dictionary = {}      # "x,y" → [lot, …] (Carry lot dicts)
var stash_taken: bool = false
var visited: bool = false

func _init() -> void:
	reset()

static func tkey(t: Vector2i) -> String:
	return "%d,%d" % [t.x, t.y]

static func untkey(k: String) -> Vector2i:
	var p := k.split(",")
	return Vector2i(int(p[0]), int(p[1]))

func _toast(t: String, sec: float = 2.5) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(t, sec)

func _spend(m: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(m)

func _ci():
	return get_node_or_null("/root/CraftingInventory")

## The pantry exists once the spring (and the old pipe beside it) is found.
func found() -> bool:
	var cs = get_node_or_null("/root/CaveState")
	return cs != null and cs.spring_found()

# ── Room ────────────────────────────────────────────────────────────────────

func is_open(t: Vector2i) -> bool:
	return t in open_tiles

func fixture_at(t: Vector2i) -> String:
	return str(fixtures.get(tkey(t), ""))

## A rock tile you can dig: inside the outer wall, next to the floor.
func is_diggable(t: Vector2i) -> bool:
	if is_open(t) or t.x < 1 or t.y < 1 or t.x > GRID_W - 2 or t.y > GRID_H - 2:
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if is_open(t + d):
			return true
	return false

func diggable_tiles() -> Array:
	var out: Array = []
	for y in GRID_H:
		for x in GRID_W:
			var t := Vector2i(x, y)
			if is_diggable(t):
				out.append(t)
	return out

func dig(t: Vector2i) -> String:
	if not is_diggable(t):
		return "Can't dig there."
	_spend(DIG_MINUTES)
	open_tiles.append(t)
	changed.emit()
	return ""

## Empty floor you can build on (not the door / hatch nooks).
func is_buildable(t: Vector2i) -> bool:
	return is_open(t) and t != DOOR_TILE and t != HATCH_TILE and fixture_at(t) == ""

func rack_tiles() -> Array:
	var out: Array = []
	for k in fixtures:
		if str(fixtures[k]) == "rack":
			out.append(untkey(k))
	out.sort_custom(func(a, b): return a.y * 100 + a.x < b.y * 100 + b.x)
	return out

func build_block_reason(t: Vector2i, kind: String) -> String:
	if not is_buildable(t):
		return "No room there."
	var cost: Dictionary = SHELF_COST if kind == "shelf" else RACK_COST
	var c = _ci()
	for it in cost:
		if c == null or int(c.get_count(it)) < int(cost[it]):
			return "Needs %s (wood bench)." % _cost_text(cost)
	return ""

static func _cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for it in cost:
		parts.append("%d %s" % [int(cost[it]), str(it) + ("s" if int(cost[it]) > 1 else "")])
	return ", ".join(parts)

func build(t: Vector2i, kind: String) -> String:
	var why := build_block_reason(t, kind)
	if why != "":
		return why
	var cost: Dictionary = SHELF_COST if kind == "shelf" else RACK_COST
	var c = _ci()
	for it in cost:
		c.remove(it, int(cost[it]))
	fixtures[tkey(t)] = kind
	if kind == "shelf":
		shelves[tkey(t)] = []
	_spend(60.0)
	changed.emit()
	return ""

## Cave cell the barrels on this rack age in (CaveCellarState).
func rack_cell(t: Vector2i) -> Vector3i:
	return CaveAging.pantry_cell_for(t)   # a virtual cellar cell: steady, buffered by the room size

# ── The OG's stash ──────────────────────────────────────────────────────────

func take_stash() -> String:
	if stash_taken:
		return "The crates are empty now."
	stash_taken = true
	var c = _ci()
	if c:
		c.add("mason_jar", STASH_JARS)
		c.add("wooden_barrel", STASH_BARRELS)
	var ms = get_node_or_null("/root/MoonshineState")
	if ms:
		for g in STASH_GRAIN:
			ms.add_off_books(g, float(STASH_GRAIN[g]))
	_spend(15.0)
	changed.emit()
	return ""

# ── Shelves + fruit ─────────────────────────────────────────────────────────

func shelf_keys() -> Array:
	var out: Array = []
	for k in fixtures:
		if str(fixtures[k]) == "shelf":
			out.append(k)
	out.sort()
	return out

func shelf_lots(k: String) -> Array:
	return shelves.get(k, [])

func shelf_load(k: String) -> float:
	return Carry.lots_lbs(shelf_lots(k))

func shelf_space(k: String) -> float:
	return maxf(SHELF_LBS - shelf_load(k), 0.0)

func capacity() -> float:
	return SHELF_LBS * float(shelf_keys().size())

func stored_lbs() -> float:
	var t := 0.0
	for k in shelf_keys():
		t += shelf_load(k)
	return t

func has_bananas(k: String) -> bool:
	for l in shelf_lots(k):
		if str(l.item) == "bananas" and float(l.lbs) >= 0.5:
			return true
	return false

## Bananas on this shelf or any of the 8 around it.
func ethylene_at(k: String) -> bool:
	var t := untkey(k)
	for o in shelf_keys():
		var u := untkey(o)
		if absi(u.x - t.x) <= 1 and absi(u.y - t.y) <= 1 and has_bananas(o):
			return true
	return false

## Move lots onto ONE shelf (a lot that only part-fits is split). Consumes
## what fit from `lots` in place. Returns lbs stored.
func store_lots_at(k: String, lots: Array) -> float:
	if not shelves.has(k):
		return 0.0
	var moved := 0.0
	var i := 0
	while i < lots.size():
		var space := shelf_space(k)
		if space < 0.5:
			break
		var l: Dictionary = lots[i]
		var take := minf(float(l.lbs), space)
		var part := l.duplicate()
		part.lbs = take
		(shelves[k] as Array).append(part)
		moved += take
		l.lbs = float(l.lbs) - take
		if float(l.lbs) < 0.5:
			lots.remove_at(i)
		else:
			i += 1
	if moved > 0.0:
		changed.emit()
	return moved

## Fill any shelves (the hatch from the valley). Bananas go to the shelf with
## the least other fruit around it; fruit avoids banana shelves when it can.
func store_lots(lots: Array) -> float:
	var moved := 0.0
	var bananas := lots.filter(func(l): return str(l.item) == "bananas")
	var rest := lots.filter(func(l): return str(l.item) != "bananas")
	var keys := shelf_keys()
	if not bananas.is_empty():
		var bk := keys.duplicate()
		bk.sort_custom(func(a, b): return _fruit_near(a) < _fruit_near(b))
		for k in bk:
			moved += store_lots_at(k, bananas)
	if not rest.is_empty():
		var fk := keys.duplicate()
		fk.sort_custom(func(a, b): return int(ethylene_at(a)) < int(ethylene_at(b)))
		for k in fk:
			moved += store_lots_at(k, rest)
	lots.clear()
	lots.append_array(bananas + rest)   # what didn't fit stays with the caller
	return moved

func _fruit_near(k: String) -> float:
	var t := untkey(k)
	var n := 0.0
	for o in shelf_keys():
		var u := untkey(o)
		if absi(u.x - t.x) <= 1 and absi(u.y - t.y) <= 1:
			for l in shelf_lots(o):
				if str(l.item) != "bananas":
					n += float(l.lbs)
	return n

## Ripe lbs of a carry item on the shelves (the still can use these).
func ripe_lbs(item: String) -> float:
	var t := 0.0
	for k in shelf_keys():
		for l in shelf_lots(k):
			if str(l.item) == item and Carry.is_ripe(l):
				t += float(l.lbs)
	return t

func total_lbs(item: String) -> float:
	var t := 0.0
	for k in shelf_keys():
		for l in shelf_lots(k):
			if str(l.item) == item:
				t += float(l.lbs)
	return t

## Take ripe fruit for a mash — the closest-to-turning first. False = short.
func take(item: String, lbs: float) -> bool:
	if ripe_lbs(item) + 0.01 < lbs:
		return false
	var pool: Array = []
	for k in shelf_keys():
		for l in shelf_lots(k):
			if str(l.item) == item and Carry.is_ripe(l):
				pool.append(l)
	pool.sort_custom(func(a, b): return float(a.life) < float(b.life))
	var need := lbs
	for l in pool:
		var t := minf(float(l.lbs), need)
		l.lbs = float(l.lbs) - t
		need -= t
		if need <= 0.001:
			break
	_prune()
	changed.emit()
	return true

## Put one lot from a shelf back into the carrier (to move it). "" = done.
func lot_to_carrier(k: String, idx: int) -> String:
	var arr: Array = shelf_lots(k)
	if idx < 0 or idx >= arr.size():
		return "Nothing there."
	var carry = get_node_or_null("/root/CarryState")
	if carry == null:
		return ""
	var l: Dictionary = arr[idx]
	var room: float = carry.space_left()
	if room < 0.5:
		return "Your %s is full." % carry.tier_name().to_lower()
	var take := minf(room, float(l.lbs))
	var part := l.duplicate()
	part.lbs = take
	carry.lots.append(part)
	l.lbs = float(l.lbs) - take
	_prune()
	carry.changed.emit()
	changed.emit()
	return ""

func _prune() -> void:
	for k in shelves:
		shelves[k] = (shelves[k] as Array).filter(func(l): return float(l.lbs) >= 0.5)

# ── Day ─────────────────────────────────────────────────────────────────────

func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	var lost := 0.0
	var eth: Dictionary = {}
	for k in shelf_keys():
		eth[k] = ethylene_at(k)   # decided before anything ripens or rots today
	for k in shelf_keys():
		for l in shelf_lots(k):
			lost += Carry.age_lot(l, Carry.RATE_PANTRY, bool(eth[k]))
	_prune()
	if lost >= 1.0:
		_toast("Something's rotting in the pantry (−%.0f lb)." % lost, 3.5)
	changed.emit()

# ── Save ────────────────────────────────────────────────────────────────────

func reset() -> void:
	open_tiles = START_OPEN.duplicate()
	fixtures = START_FIXTURES.duplicate()
	shelves = {}
	for k in fixtures:
		if str(fixtures[k]) == "shelf":
			shelves[k] = []
	stash_taken = false
	visited = false

func get_save_data() -> Dictionary:
	var ot: Array = []
	for t in open_tiles:
		ot.append([t.x, t.y])
	return {"layout_v": LAYOUT_V, "open": ot, "fixtures": fixtures.duplicate(), "shelves": shelves.duplicate(true),
			"stash_taken": stash_taken, "visited": visited}

func load_save_data(d: Dictionary) -> void:
	reset()
	if d.has("open"):
		open_tiles = []
		for p in d["open"]:
			open_tiles.append(Vector2i(int(p[0]), int(p[1])))
	if d.has("fixtures"):
		fixtures = (d["fixtures"] as Dictionary).duplicate()
	if d.has("shelves"):
		shelves = (d["shelves"] as Dictionary).duplicate(true)
	for k in fixtures:
		if str(fixtures[k]) == "shelf" and not shelves.has(k):
			shelves[k] = []
	if int(d.get("layout_v", 1)) < 2 and d.has("open"):
		_shift_layout(Vector2i(0, 5))   # the 10×7 room of the first build sat 5 rows higher
	stash_taken = bool(d.get("stash_taken", false))
	visited = bool(d.get("visited", false))
	changed.emit()

## Layout versions: 1 = the first 10×7 room (11-26 morning), 2 = 26×18 with the
## OG's room 5 rows lower. Old saves are shifted so the door / hatch line up.
const LAYOUT_V := 2

func _shift_layout(d: Vector2i) -> void:
	var ot: Array = []
	for t in open_tiles:
		ot.append(t + d)
	open_tiles = ot
	var fx: Dictionary = {}
	for k in fixtures:
		fx[tkey(untkey(k) + d)] = fixtures[k]
	fixtures = fx
	var sh: Dictionary = {}
	for k in shelves:
		sh[tkey(untkey(k) + d)] = shelves[k]
	shelves = sh
	for t in [DOOR_TILE, HATCH_TILE]:   # the nooks must be floor whatever happened
		if not t in open_tiles:
			open_tiles.append(t)

## Nearest open floor tile to `t` (for putting a player back on the floor).
func nearest_open(t: Vector2i) -> Vector2i:
	var best: Vector2i = DOOR_TILE + Vector2i(1, 0)
	var bd := 1 << 30
	for o in open_tiles:
		var dd: int = (o - t).length_squared()
		if dd < bd and o != DOOR_TILE and o != HATCH_TILE:
			bd = dd
			best = o
	return best
