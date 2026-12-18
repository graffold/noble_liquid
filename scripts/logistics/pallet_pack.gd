# pallet_pack.gd  (class_name PalletPack)
# ─────────────────────────────────────────────────────────────────────────────
# A real, continuous pallet-packing puzzle: you place items anywhere on a
# 48" x 40" deck (inches), no overlaps. Kegs are CYLINDERS (circles from the
# top), cases are RECTANGLES. Where the weight sits on the deck becomes the
# van's center-of-mass, so how you pack changes the handling.
#
# Provides the same center_of_mass()/total_weight() interface as DeliveryLoad,
# so a DeliveryVehicle can carry a PalletPack straight into the driving layer.
# ─────────────────────────────────────────────────────────────────────────────
extends RefCounted
class_name PalletPack

const DB := preload("res://scripts/data/delivery_cargo_database.gd")
const OVERHANG_IN : float = 6.0   # items may hang this far past the pallet edge (kegs overhang)

class Item:
	var cargo_var : String = ""
	var pos       : Vector2 = Vector2.ZERO   # center on the deck, inches (0..48, 0..40)
	var rot90     : bool = false             # rect rotated 90° (swap w/d)

var items : Array = []   # Array[Item]

func _spec(cv: String):
	return DB.find(cv)

# ── geometry ─────────────────────────────────────────────────────────────────

## Half-extents (x, y) in inches for a rect item, honoring its rotation.
func _rect_ext(it) -> Vector2:
	var s = _spec(it.cargo_var)
	var hw : float = s.half_w()
	var hd : float = s.half_d()
	return Vector2(hd, hw) if it.rot90 else Vector2(hw, hd)

func _overlaps(a, b) -> bool:
	var sa = _spec(a.cargo_var)
	var sb = _spec(b.cargo_var)
	if sa == null or sb == null:
		return false
	if sa.shape == "circle" and sb.shape == "circle":
		return a.pos.distance_to(b.pos) < sa.radius_in() + sb.radius_in() - 0.01
	if sa.shape == "rect" and sb.shape == "rect":
		var ea = _rect_ext(a)
		var eb = _rect_ext(b)
		return absf(a.pos.x - b.pos.x) < ea.x + eb.x - 0.01 \
			and absf(a.pos.y - b.pos.y) < ea.y + eb.y - 0.01
	# circle vs rect: closest point on the rect to the circle center
	var circ = a if sa.shape == "circle" else b
	var rect = b if sa.shape == "circle" else a
	var sc = _spec(circ.cargo_var)
	var er = _rect_ext(rect)
	var closest := Vector2(
		clampf(circ.pos.x, rect.pos.x - er.x, rect.pos.x + er.x),
		clampf(circ.pos.y, rect.pos.y - er.y, rect.pos.y + er.y))
	return circ.pos.distance_to(closest) < sc.radius_in() - 0.01

func _in_bounds(it) -> bool:
	# items may overhang the pallet edge by up to OVERHANG_IN (real keg pallets do)
	var s = _spec(it.cargo_var)
	if s == null:
		return false
	var lo := -OVERHANG_IN
	var hiw : float = DB.DECK_W_IN + OVERHANG_IN
	var hid : float = DB.DECK_D_IN + OVERHANG_IN
	var ex : Vector2
	if s.shape == "circle":
		ex = Vector2(s.radius_in(), s.radius_in())
	else:
		ex = _rect_ext(it)
	return it.pos.x - ex.x >= lo and it.pos.x + ex.x <= hiw \
		and it.pos.y - ex.y >= lo and it.pos.y + ex.y <= hid

# ── placement ────────────────────────────────────────────────────────────────

func can_place(cargo_var: String, pos: Vector2, rot90: bool = false, ignore = null) -> bool:
	var probe = Item.new()
	probe.cargo_var = cargo_var
	probe.pos = pos
	probe.rot90 = rot90
	if not _in_bounds(probe):
		return false
	for other in items:
		if other == ignore:
			continue
		if _overlaps(probe, other):
			return false
	return true

func place(cargo_var: String, pos: Vector2, rot90: bool = false):
	if not can_place(cargo_var, pos, rot90):
		return null
	var it = Item.new()
	it.cargo_var = cargo_var
	it.pos = pos
	it.rot90 = rot90
	items.append(it)
	return it

## Add without validation (the UI lets you arrange freely, then validates).
func add_free(cargo_var: String, pos: Vector2, rot90: bool = false):
	var it = Item.new()
	it.cargo_var = cargo_var
	it.pos = pos
	it.rot90 = rot90
	items.append(it)
	return it

func item_valid(it) -> bool:
	if not _in_bounds(it):
		return false
	for o in items:
		if o != it and _overlaps(it, o):
			return false
	return true

func is_valid() -> bool:
	for it in items:
		if not item_valid(it):
			return false
	return true

func remove(it) -> void:
	items.erase(it)

func clear() -> void:
	items.clear()

# ── tallies ──────────────────────────────────────────────────────────────────

func manifest() -> Dictionary:
	var out := {}
	for it in items:
		out[it.cargo_var] = int(out.get(it.cargo_var, 0)) + 1
	return out

func unit_count() -> int:
	return items.size()

func total_weight() -> float:
	var w := 0.0
	for it in items:
		var s = _spec(it.cargo_var)
		if s:
			w += s.unit_weight
	return w

## Fraction of the deck area covered (circles leave real gaps — that's the puzzle).
func fill_fraction() -> float:
	var used := 0.0
	for it in items:
		var s = _spec(it.cargo_var)
		if s:
			used += s.footprint_area_in()
	return used / (DB.DECK_W_IN * DB.DECK_D_IN)

# ── center of mass (drives the van handling) ─────────────────────────────────

func center_of_mass() -> Dictionary:
	var tw := 0.0
	var sx := 0.0
	var sy := 0.0
	var sh := 0.0
	var cx : float = DB.DECK_W_IN * 0.5
	var cy : float = DB.DECK_D_IN * 0.5
	for it in items:
		var s = _spec(it.cargo_var)
		if s == null:
			continue
		var w : float = s.unit_weight
		sx += w * (it.pos.x - cx)
		sy += w * (it.pos.y - cy)
		sh += w * clampf(s.height_in / DB.MAX_HEIGHT_IN, 0.0, 1.0)
		tw += w
	if tw <= 0.0:
		return {"x_bias": 0.0, "y_bias": 0.0, "height": 0.0, "weight": 0.0}
	return {
		"x_bias":  clampf((sx / tw) / (DB.DECK_W_IN * 0.5), -1.0, 1.0),
		"y_bias":  clampf((sy / tw) / (DB.DECK_D_IN * 0.5), -1.0, 1.0),
		"height":  clampf(sh / tw, 0.0, 1.0),
		"weight":  tw,
	}

# ── serialization ────────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var arr := []
	for it in items:
		arr.append({"cargo_var": it.cargo_var, "x": it.pos.x, "y": it.pos.y, "rot90": it.rot90})
	return {"items": arr}

func from_dict(d: Dictionary) -> void:
	items.clear()
	for e in d.get("items", []):
		var it = Item.new()
		it.cargo_var = str(e.get("cargo_var", ""))
		it.pos = Vector2(float(e.get("x", 0.0)), float(e.get("y", 0.0)))
		it.rot90 = bool(e.get("rot90", false))
		items.append(it)
