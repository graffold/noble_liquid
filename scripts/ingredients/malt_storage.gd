# malt_storage.gd — Autoload "MaltStorage": where the bagged malt stands, and how fresh it is.
#
# The malt itself is still counted in IngredientInventory (pounds). This works out where it
# goes (user 12-29):
#   PALLET  8 layers. One malt = 5 bags a layer (40), two = 4 (32), three = 3 (24), never more.
#           Every malt gets its own columns, so nothing has to be dug out from under anything.
#   RACK    30 slots for the malts you only need a little of: up to 2 bags of one malt a slot.
#   BINS    4 to a set. A malt you seal keeps its first 100 lb from getting older.
# You own the pallets and rack that came with the brewery (the Malt Staging spot) plus every
# "malt_*" piece of CellarGear you've set out. Malt that doesn't fit is never lost: it waits
# on the floor, and you just can't order more until there's room.
#
# FRESHNESS: pale malt costs a beer 1 point once it's 28 days old and 2 points in all from
# day 56, then no more. The darker the malt, the smaller the loss. The oldest bags are used first. Silos keep malt fresh.
extends Node

signal changed

const BAG_LBS := 50.0
const LAYERS := 8
const MAX_TYPES := 3
const RACK_SLOTS := 30
const RACK_BAGS := 2
const BINS_PER_SET := 4
const BIN_LBS := 100.0
const START_PALLETS := 2
const START_RACKS := 1
const FRESH_DAYS := 28.0
const STALE_DAYS := 56.0
const STEP_LOSS := 16.0         # malt quality lost at each age: 1 beer point (1 / BeerQualityCalculator.MALT_QUALITY_PTS)

## grain_var -> [[lbs, day it came in], …], oldest first. Kept in step with the inventory by sync().
var lots: Dictionary = {}
## The malts kept in sealed bins.
var bins: Array = []
var _last_day := -1

func _ready() -> void:
	var inv := get_node_or_null("/root/IngredientInventory")
	if inv:
		inv.inventory_changed.connect(_on_stock_changed)

func _on_stock_changed() -> void:
	sync()
	changed.emit()

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

# ─── What's here ─────────────────────────────────────────────────────────────

static func grain_vars() -> Array:
	return GrainDatabase.all_grains().map(func(g): return g.inventory_var).filter(func(v): return v != "")

## All the bagged malt of one kind: bought, off-grade bought and home-made (not the silos).
func bagged_lbs(v: String) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null or inv.get(v) == null:
		return 0.0
	var t: float = float(inv.get(v)) + float(inv.farm_malt(v))
	for sk in inv.bought_malt_band(v):
		t += float(inv.bought_malt_band(v)[sk])
	return maxf(t, 0.0)

static func bags_in(lbs: float) -> int:
	return ceili((lbs - 0.05) / BAG_LBS) if lbs > 0.05 else 0

func _gear_count(id: String) -> int:
	var fm = get_node_or_null("/root/FixtureMover")
	return (fm.gear as Array).filter(func(g): return g.size() > 0 and str(g[0]) == id).size() if fm else 0

func pallet_count() -> int:
	return START_PALLETS + _gear_count("malt_pallet")

func rack_count() -> int:
	return START_RACKS + _gear_count("malt_rack")

func bin_count() -> int:
	return BINS_PER_SET * _gear_count("malt_bins")

# ─── Sealed bins ─────────────────────────────────────────────────────────────

## The malts whose bins are really there (some may have been picked up again).
func sealed() -> Array:
	return bins.slice(0, bin_count())

func is_sealed(v: String) -> bool:
	return v in sealed()

func set_sealed(v: String, on: bool) -> bool:
	sync()
	if not on:
		bins.erase(v)
	elif not is_sealed(v):
		if sealed().size() >= bin_count():
			return false
		bins.erase(v)
		bins.push_front(v)
	changed.emit()
	return true

# ─── Where it stands ─────────────────────────────────────────────────────────

## Bags a layer for a pallet holding this many malts.
static func bags_per_layer(types: int) -> int:
	return maxi(0, 6 - types) if types > 0 and types <= MAX_TYPES else 0

## {pallets: [[{var, bags, cols}, …] per pallet], rack: [{var, bags}, …], floor: {var: bags}}.
## `extra` = {var: lbs} still to come.
func plan(extra: Dictionary = {}) -> Dictionary:
	var big: Array = []
	var small: Array = []
	for v: String in grain_vars():
		var n := bags_in(bagged_lbs(v) + float(extra.get(v, 0.0)) - (BIN_LBS if is_sealed(v) else 0.0))
		if n > RACK_BAGS:
			big.append([n, v])
		elif n > 0:
			small.append([n, v])
	big.sort_custom(func(a, b): return a[0] > b[0])
	small.sort_custom(func(a, b): return a[0] > b[0])
	var pallets: Array = []
	for i in pallet_count():
		pallets.append([])
	var on_floor := {}
	# Whole pallets of one malt first, then what's left of each shares.
	var rest: Array = []
	var free := 0
	for b in big:
		while b[0] >= 5 * LAYERS and free < pallets.size():
			pallets[free].append({"var": b[1], "bags": 5 * LAYERS, "cols": 5})
			free += 1
			b[0] -= 5 * LAYERS
		if b[0] > 0:
			rest.append(b)
	rest.sort_custom(func(a, b): return a[0] > b[0])
	for b in rest:
		_put_on_pallets(pallets, b[1], b[0], on_floor)
	var rack: Array = []
	for s in small:
		if rack.size() < rack_count() * RACK_SLOTS:
			rack.append({"var": s[1], "bags": s[0]})
		else:
			_put_on_pallets(pallets, s[1], s[0], on_floor)
	return {"pallets": pallets, "rack": rack, "floor": on_floor}

## Columns still free on a pallet for one more malt.
static func _room_on(pallet: Array, v: String) -> int:
	var used := 0
	for p in pallet:
		if p["var"] == v:
			return 0
		used += int(p["cols"])
	return maxi(0, bags_per_layer(pallet.size() + 1) - used)

func _put_on_pallets(pallets: Array, v: String, bags: int, on_floor: Dictionary) -> void:
	while bags > 0:
		var need := ceili(float(bags) / LAYERS)
		var best: Array = []
		var room := 0
		for p: Array in pallets:
			var r := mini(_room_on(p, v), need)
			if r > room:
				room = r
				best = p
		if room == 0:
			on_floor[v] = int(on_floor.get(v, 0)) + bags
			return
		var n := mini(bags, room * LAYERS)
		best.append({"var": v, "bags": n, "cols": room})
		bags -= n

static func _floor_bags(p: Dictionary) -> int:
	var t := 0
	for v in p["floor"]:
		t += int(p["floor"][v])
	return t

## "" if `lbs` more of `v` fits in the storage (on top of what's already ordered), or why not.
func room_for(v: String, lbs: float) -> String:
	var coming := {}
	var ms = get_node_or_null("/root/MaltSupplyState")
	if ms:
		for o in ms.pending_orders:
			if int(o.get("silo", -1)) < 0:
				coming[str(o["var"])] = float(coming.get(str(o["var"]), 0.0)) + float(o["lbs"])
	var before := _floor_bags(plan(coming))
	coming[v] = float(coming.get(v, 0.0)) + lbs
	var short := _floor_bags(plan(coming)) - before
	if short <= 0:
		return ""
	return "No room for %d of those bags. Set out another malt pallet or rack (Build Mode, Place Gear), or have it sent to a silo." % short

## Where one malt stands, in words.
func where(v: String, p: Dictionary) -> String:
	var out: PackedStringArray = []
	if is_sealed(v):
		out.append("Sealed bin")
	for i in (p["pallets"] as Array).size():
		for e in p["pallets"][i]:
			if e["var"] == v:
				out.append("Pallet %d" % (i + 1))
	for e in p["rack"]:
		if e["var"] == v:
			out.append("Rack")
	if p["floor"].has(v):
		out.append("On the floor")
	return ", ".join(out)

# ─── Freshness ───────────────────────────────────────────────────────────────

static func _lovibond(v: String) -> float:
	for g in GrainDatabase.all_grains():
		if g.inventory_var == v:
			return g.lovibond
	return 2.0

## How hard age hits this malt: 1 for pale malts (up to 4 L), near 0 for black ones.
static func age_hit(v: String) -> float:
	return 1.0 / (1.0 + maxf(0.0, _lovibond(v) - 4.0) / 25.0)

## Quality points lost by malt `v` after `days`.
static func loss_at(v: String, days: float) -> float:
	var steps := 0.0 if days < FRESH_DAYS else (1.0 if days < STALE_DAYS else 2.0)
	return STEP_LOSS * age_hit(v) * steps

## Quality points lost by the next `lbs` you'd use (the oldest bags go first).
func loss_of(v: String, lbs: float) -> float:
	sync()
	var today := _today()
	var left := lbs
	var used := 0.0
	var sum := 0.0
	for lot in lots.get(v, []):
		if left <= 0.0:
			break
		var take := minf(left, float(lot[0]))
		sum += take * loss_at(v, today - float(lot[1]))
		used += take
		left -= take
	return sum / used if used > 0.0 else 0.0

func freshness(v: String) -> String:
	var l := loss_of(v, bagged_lbs(v))
	if l < 2.0:
		return "Fresh"
	return "Getting old" if l < 24.0 else "Stale"

## Bring the lots in step with the stock: more malt came in today, less was used oldest first.
func sync() -> void:
	var today := _today()
	if _last_day >= 0 and today > _last_day:
		for v in sealed():
			_hold_age(v, today - _last_day)
	_last_day = today
	for v: String in grain_vars():
		var have := bagged_lbs(v)
		var mine: Array = lots.get(v, [])
		var diff := have
		for lot in mine:
			diff -= float(lot[0])
		if diff > 0.01:
			if not mine.is_empty() and int(mine[-1][1]) == today:
				mine[-1][0] = float(mine[-1][0]) + diff
			else:
				mine.append([diff, today])
		while diff < -0.01 and not mine.is_empty():
			var take := minf(-diff, float(mine[0][0]))
			mine[0][0] = float(mine[0][0]) - take
			diff += take
			if float(mine[0][0]) <= 0.01:
				mine.pop_front()
		if mine.is_empty():
			lots.erase(v)
		else:
			lots[v] = mine

## The 100 lb in the bin (the bags in use, so the oldest) don't get older.
func _hold_age(v: String, days: int) -> void:
	var left := BIN_LBS
	var out: Array = []
	for lot in lots.get(v, []):
		var held := minf(left, float(lot[0]))
		left -= held
		if held > 0.0:
			out.append([held, int(lot[1]) + days])
		if float(lot[0]) - held > 0.01:
			out.append([float(lot[0]) - held, int(lot[1])])
	out.sort_custom(func(a, b): return a[1] < b[1])
	lots[v] = out

# ─── Bags into a silo ────────────────────────────────────────────────────────

## Tip up to `lbs` of bagged `v` into a silo. Returns the pounds that went in.
func bags_to_silo(silo_id: int, v: String, lbs: float) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	var sm = get_node_or_null("/root/SiloManager")
	if inv == null or sm == null or not sm.takes(silo_id, v):
		return 0.0
	var todo := minf(lbs, sm.room_in(silo_id))
	var loss := loss_of(v, todo)
	var done := 0.0
	var n := minf(todo, float(inv.get(v)))
	if n > 0.0 and inv.consume(v, n):
		done += sm.fill(silo_id, v, n, maxf(0.0, MaltQuality.PURCHASED - loss), false)
	for sk in inv.bought_malt_band(v).keys():
		n = minf(todo - done, float(inv.bought_malt_band(v).get(sk, 0.0)))
		if n > 0.0 and inv.consume_bought_malt_band(v, int(sk), n):
			done += sm.fill(silo_id, v, n, maxf(0.0, MaltQuality.quality_for_star(int(sk)) - loss), false)
	for sk in inv.farm_malt_band(v).keys():
		n = minf(todo - done, float(inv.farm_malt_band(v).get(sk, 0.0)))
		if n > 0.0 and inv.consume_farm_malt_band(v, int(sk), n):
			done += sm.fill(silo_id, v, n, maxf(0.0, MaltQuality.quality_for_star(int(sk)) - loss))
	return done

# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	sync()
	return {"lots": lots.duplicate(true), "bins": bins.duplicate(), "last_day": _last_day}

func load_save_data(data: Dictionary) -> void:
	lots = (data.get("lots", {}) as Dictionary).duplicate(true)
	bins = (data.get("bins", []) as Array).duplicate()
	_last_day = int(data.get("last_day", -1))
	changed.emit()
