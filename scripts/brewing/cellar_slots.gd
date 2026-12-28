# cellar_slots.gd — session store of which tank-farm SLOT holds what.
#
# Each module has 6 slots (index 0..5). A slot is empty until the player buys an
# FV or BBT into it; the type is then fixed (with a stable tank_id) until removed.
# Static so it survives the outside↔cellar scene reloads; saved along with SiteGrid.
class_name CellarSlots

static var types: Dictionary = {}     # "mx_my_i" -> "fv" | "bbt"
static var sizes: Dictionary = {}     # "mx_my_i" -> capacity BBL
static var ids: Dictionary = {}       # "mx_my_i" -> stable tank_id
static var _next_id: int = 1

## Buyable sizes for tank-farm tanks (BBL).
const SIZES: Array = [250, 500, 1000]

static func skey(m: Vector2i, i: int) -> String:
	return "%d_%d_%d" % [m.x, m.y, i]

static func get_type(m: Vector2i, i: int) -> String:
	return String(types.get(skey(m, i), ""))

static func is_empty(m: Vector2i, i: int) -> bool:
	return get_type(m, i) == ""

static func slot_id(m: Vector2i, i: int) -> int:
	return int(ids.get(skey(m, i), 0))

static func slot_size(m: Vector2i, i: int) -> int:
	return int(sizes.get(skey(m, i), 500))

static func buy(m: Vector2i, i: int, t: String, size: int) -> void:
	var k := skey(m, i)
	types[k] = t
	sizes[k] = size
	if not ids.has(k):
		ids[k] = _next_id
		_next_id += 1

static func remove(m: Vector2i, i: int) -> void:
	var k := skey(m, i)
	types.erase(k)
	sizes.erase(k)
	ids.erase(k)

static func get_save_data() -> Dictionary:
	return {"types": types.duplicate(), "sizes": sizes.duplicate(), "ids": ids.duplicate(), "next_id": _next_id}

static func load_save_data(d: Dictionary) -> void:
	types = d.get("types", {}).duplicate()
	sizes = d.get("sizes", {}).duplicate()
	ids = d.get("ids", {}).duplicate()
	_next_id = int(d.get("next_id", 1))
