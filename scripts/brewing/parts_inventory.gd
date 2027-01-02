# parts_inventory.gd — Autoload singleton. Register as "PartsInventory".
# Tracks how many of each connectable part the player owns, how many
# are currently placed on the brewery floor, and how many are dirty
# (removed from floor but not yet cleaned).
#
# Each part has three counters:
#   counts[key]      — "ready to use" (clean, sitting in storage)
#   on_floor[key]    — "on the floor" (placed / connected in the world)
#   dirty[key]       — "dirty" (removed from floor, needs cleaning at Parts Sink)
#
# This is separate from CraftingInventory (raw materials / crafted components)
# because these are finished, ready-to-use brewing parts.
extends Node

signal changed

## part_key -> count (how many the player has in stock, ready to use)
var counts: Dictionary = {}

## part_key -> count (how many are placed / connected on the floor)
var on_floor: Dictionary = {}

## part_key -> count (how many are dirty and need cleaning)
var dirty: Dictionary = {}

func _ready() -> void:
	# Seed entries for every known part
	for part in PartsDatabase.all_parts():
		if not counts.has(part.inventory_key):
			counts[part.inventory_key] = 0
		if not on_floor.has(part.inventory_key):
			on_floor[part.inventory_key] = 0
		if not dirty.has(part.inventory_key):
			dirty[part.inventory_key] = 0

	# Starter kit — STARTER_EACH of every part, all ready to use (user 12-11: 20)
	for part in PartsDatabase.all_parts():
		counts[part.inventory_key] = STARTER_EACH
	starter_kit = STARTER_EACH

## (12-11) user: "give 20 of each part that connects to tanks" at game start.
## Older saves are topped up once to this many of each (stock + floor + dirty).
const STARTER_EACH := 20
var starter_kit: int = 0

func _top_up_starter_kit() -> void:
	if starter_kit >= STARTER_EACH:
		return
	for part in PartsDatabase.all_parts():
		var k: String = part.inventory_key
		var have: int = get_total(k)
		if have < STARTER_EACH:
			counts[k] = get_count(k) + (STARTER_EACH - have)
	starter_kit = STARTER_EACH

func get_count(key: String) -> int:
	return counts.get(key, 0)

func get_floor_count(key: String) -> int:
	return on_floor.get(key, 0)

func get_dirty_count(key: String) -> int:
	return dirty.get(key, 0)

func get_total(key: String) -> int:
	return get_count(key) + get_floor_count(key) + get_dirty_count(key)

func get_total_dirty() -> int:
	var total: int = 0
	for key in dirty:
		total += dirty[key]
	return total

func has_part(key: String) -> bool:
	return get_count(key) > 0

## Add parts to ready-to-use inventory (crafted, recovered from disconnecting)
func add(key: String, amount: int = 1) -> void:
	counts[key] = get_count(key) + amount
	changed.emit()

## Remove a part from ready-to-use inventory (used when placing/connecting).
## Returns true if successful, false if not enough in stock.
func remove(key: String, amount: int = 1) -> bool:
	if get_count(key) < amount:
		return false
	counts[key] -= amount
	changed.emit()
	return true

## Move a part from "ready to use" to "on the floor" (placed in the world).
func place_on_floor(key: String, amount: int = 1) -> bool:
	if get_count(key) < amount:
		return false
	counts[key] -= amount
	on_floor[key] = get_floor_count(key) + amount
	changed.emit()
	return true

## Move a part from "on the floor" to "dirty" (disconnected — needs cleaning).
func return_from_floor(key: String, amount: int = 1) -> bool:
	if get_floor_count(key) < amount:
		return false
	on_floor[key] -= amount
	dirty[key] = get_dirty_count(key) + amount
	changed.emit()
	return true

## A welded part is cut out: off the floor, and gone.
func scrap_from_floor(key: String) -> void:
	on_floor[key] = maxi(get_floor_count(key) - 1, 0)
	changed.emit()

## Move a part from "on the floor" back to "ready to use" directly (undo in builder).
func return_from_floor_clean(key: String, amount: int = 1) -> bool:
	if get_floor_count(key) < amount:
		return false
	on_floor[key] -= amount
	counts[key] = get_count(key) + amount
	changed.emit()
	return true

## Clean a dirty part — move from "dirty" to "ready to use".
func clean_part(key: String, amount: int = 1) -> bool:
	if get_dirty_count(key) < amount:
		return false
	dirty[key] -= amount
	counts[key] = get_count(key) + amount
	changed.emit()
	return true

## Clean ALL dirty parts at once (Parts Sink instant clean).
func clean_all_dirty() -> int:
	var total_cleaned: int = 0
	for key in dirty:
		var amt: int = dirty[key]
		if amt > 0:
			counts[key] = get_count(key) + amt
			total_cleaned += amt
			dirty[key] = 0
	if total_cleaned > 0:
		changed.emit()
	return total_cleaned

## Get all dirty parts with counts > 0 for the sink UI.
func get_dirty_parts() -> Array:
	var result: Array = []
	for part in PartsDatabase.all_parts():
		var count = get_dirty_count(part.inventory_key)
		if count > 0:
			result.append({
				"part": part,
				"count": count,
			})
	return result

## Get a display-friendly summary of all parts with count > 0
func get_stocked_parts() -> Array:
	var result: Array = []
	for part in PartsDatabase.all_parts():
		var count = get_count(part.inventory_key)
		if count > 0:
			result.append({
				"part": part,
				"count": count,
			})
	return result

## Get all parts (even with 0 count) for the full catalog view
func get_all_parts_with_counts() -> Array:
	var result: Array = []
	for part in PartsDatabase.all_parts():
		result.append({
			"part": part,
			"count": get_count(part.inventory_key),
			"floor": get_floor_count(part.inventory_key),
			"dirty": get_dirty_count(part.inventory_key),
		})
	return result

# ─── Save / Load ─────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"counts": counts.duplicate(),
		"on_floor": on_floor.duplicate(),
		"dirty": dirty.duplicate(),
		"starter_kit": starter_kit,
	}

func load_save_data(data: Dictionary) -> void:
	if data.has("counts"):
		counts = data["counts"].duplicate()
	elif data is Dictionary and not data.has("on_floor"):
		# Legacy save format — old saves stored counts directly
		counts = data.duplicate()
	if data.has("on_floor"):
		on_floor = data["on_floor"].duplicate()
	if data.has("dirty"):
		dirty = data["dirty"].duplicate()
	# Ensure new part types added after save are still tracked
	for part in PartsDatabase.all_parts():
		if not counts.has(part.inventory_key):
			counts[part.inventory_key] = 0
		if not on_floor.has(part.inventory_key):
			on_floor[part.inventory_key] = 0
		if not dirty.has(part.inventory_key):
			dirty[part.inventory_key] = 0
	starter_kit = int(data.get("starter_kit", 0)) if data is Dictionary else 0
	_top_up_starter_kit()
	changed.emit()
