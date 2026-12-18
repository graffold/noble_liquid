# delivery_load.gd
# ─────────────────────────────────────────────────────────────────────────────
# The state of ONE delivery pallet: which cargo sits in which deck cell, and how
# high, plus the derived physics that feed the delivery van's handling.
#
# The deck is DeliveryCargoDatabase.DECK_COLS x DECK_ROWS cells, and the vertical
# budget is MAX_LAYERS grid layers (each one 12-oz-can tall). A placed unit is
# one cargo item: a footprint rectangle at a base layer, occupying layer_span
# layers of height (a can = 1 layer, a keg = 5). Because every unit knows its
# (col, row, layer, span, weight) it computes a real CENTER OF MASS:
#
#   x_bias  -1 (all weight LEFT)   .. +1 (RIGHT)
#   y_bias  -1 (all weight FRONT)  .. +1 (BACK)
#   height   0 (low on the deck)   .. 1  (piled high, tippy)
#
# -> nose-heavy = understeer, tail-heavy = oversteer, one-sided = pulls & rolls
# that way, piled-high = tips in hard corners. As the player delivers, units are
# removed and the bias shifts live.
#
# Pure logic (RefCounted): no scene, headless-testable, serializes to a Dict.
# ─────────────────────────────────────────────────────────────────────────────
extends RefCounted
class_name DeliveryLoad

const DB := preload("res://scripts/data/delivery_cargo_database.gd")

## One placed unit on the deck.
class Placement:
	var cargo_var : String   = ""
	var col       : int      = 0     # origin cell (top-left of footprint)
	var row       : int      = 0
	var layer     : int      = 0     # base (lowest) layer it rests on
	var footprint : Vector2i = Vector2i(1, 1)
	var span      : int      = 1     # how many layers of height it occupies

	## True if this unit occupies grid cell (c, r) at height layer L.
	func covers(c: int, r: int, L: int) -> bool:
		return c >= col and c < col + footprint.x \
			and r >= row and r < row + footprint.y \
			and L >= layer and L < layer + span

var placements : Array = []   # Array[Placement]

# ── Occupancy ────────────────────────────────────────────────────────────────

func _cell_filled(c: int, r: int, L: int) -> bool:
	for p in placements:
		if p.covers(c, r, L):
			return true
	return false

## Every (c, r) a footprint at origin would cover — or [] if it leaves the deck.
func _footprint_cells(col: int, row: int, fp: Vector2i) -> Array:
	if col < 0 or row < 0:
		return []
	if col + fp.x > DB.DECK_COLS or row + fp.y > DB.DECK_ROWS:
		return []
	var cells := []
	for c in range(col, col + fp.x):
		for r in range(row, row + fp.y):
			cells.append(Vector2i(c, r))
	return cells

# ── Placement rules ──────────────────────────────────────────────────────────

## Can this cargo go at (col, row) resting on base layer `layer`?  Requires: on
## the deck, its whole footprint x span is free, it fits under the height budget,
## and every footprint cell is supported directly below (or it sits on layer 0).
func can_place(cargo_var: String, col: int, row: int, layer: int) -> bool:
	var ct = DB.find(cargo_var)
	if ct == null:
		return false
	var span : int = ct.layer_span()
	if layer < 0 or layer + span > DB.MAX_LAYERS:
		return false
	var cells := _footprint_cells(col, row, ct.footprint)
	if cells.is_empty():
		return false
	for cell in cells:
		# support: something under the whole footprint, or resting on the deck
		if layer > 0 and not _cell_filled(cell.x, cell.y, layer - 1):
			return false
		# free: nothing already occupying any layer of this unit's height
		for L in range(layer, layer + span):
			if _cell_filled(cell.x, cell.y, L):
				return false
	return true

func place(cargo_var: String, col: int, row: int, layer: int) -> bool:
	if not can_place(cargo_var, col, row, layer):
		return false
	var ct = DB.find(cargo_var)
	var p = Placement.new()
	p.cargo_var = cargo_var
	p.col       = col
	p.row       = row
	p.layer     = layer
	p.footprint = ct.footprint
	p.span      = ct.layer_span()
	placements.append(p)
	return true

## Lowest legal base layer for this cargo at (col, row): the auto-drop height so
## the player just points at a column and the unit lands on top of the stack.
func drop_layer(cargo_var: String, col: int, row: int) -> int:
	for L in range(DB.MAX_LAYERS):
		if can_place(cargo_var, col, row, L):
			return L
	return -1

func place_drop(cargo_var: String, col: int, row: int) -> bool:
	var L := drop_layer(cargo_var, col, row)
	if L < 0:
		return false
	return place(cargo_var, col, row, L)

## Remove the top-most unit whose footprint covers (col, row).
func remove_top(col: int, row: int) -> String:
	var best : Placement = null
	for p in placements:
		if col >= p.col and col < p.col + p.footprint.x \
		and row >= p.row and row < p.row + p.footprint.y:
			if best == null or p.layer > best.layer:
				best = p
	if best == null:
		return ""
	placements.erase(best)
	return best.cargo_var

# ── Tallies ──────────────────────────────────────────────────────────────────

func manifest() -> Dictionary:
	var out := {}
	for p in placements:
		out[p.cargo_var] = int(out.get(p.cargo_var, 0)) + 1
	return out

func unit_count() -> int:
	return placements.size()

func total_weight() -> float:
	var w := 0.0
	for p in placements:
		var ct = DB.find(p.cargo_var)
		if ct:
			w += ct.unit_weight
	return w

## Fraction of the pallet volume that's used (0..1). "No empty spots" = 1.
func fill_fraction() -> float:
	var used := 0
	for p in placements:
		used += p.footprint.x * p.footprint.y * p.span
	return float(used) / float(DB.total_slots())

# ── Center of mass — the whole point ─────────────────────────────────────────

## { x_bias, y_bias, height, weight }.  Biases normalized -1..1 (0 = centered);
## height 0..1.  Empty pallet returns all zeros.
func center_of_mass() -> Dictionary:
	var total_w := 0.0
	var sx := 0.0
	var sy := 0.0
	var sh := 0.0
	var center_x : float = (DB.DECK_COLS - 1) / 2.0
	var center_y : float = (DB.DECK_ROWS - 1) / 2.0
	for p in placements:
		var ct = DB.find(p.cargo_var)
		if ct == null:
			continue
		var w  = ct.unit_weight
		var cx = p.col + (p.footprint.x - 1) / 2.0
		var cy = p.row + (p.footprint.y - 1) / 2.0
		var ch = p.layer + (p.span - 1) / 2.0     # mid-height of the unit
		sx += w * (cx - center_x)
		sy += w * (cy - center_y)
		sh += w * ch
		total_w += w
	if total_w <= 0.0:
		return {"x_bias": 0.0, "y_bias": 0.0, "height": 0.0, "weight": 0.0}
	var half_x : float = max(center_x, 0.001)
	var half_y : float = max(center_y, 0.001)
	var max_h  : float = max(DB.MAX_LAYERS - 1, 1)
	return {
		"x_bias":  clampf((sx / total_w) / half_x, -1.0, 1.0),
		"y_bias":  clampf((sy / total_w) / half_y, -1.0, 1.0),
		"height":  clampf((sh / total_w) / max_h, 0.0, 1.0),
		"weight":  total_w,
	}

# ── Handling — how this load bends the van's physics ─────────────────────────

func handling_profile(van_capacity_lb: float = 2000.0) -> Dictionary:
	var com  = center_of_mass()
	var load : float = com["weight"]
	var load_ratio : float = clampf(load / max(van_capacity_lb, 1.0), 0.0, 1.5)
	var height : float = com["height"]
	return {
		"accel_mult":      clampf(1.0 - 0.45 * load_ratio, 0.35, 1.0),
		"top_speed_mult":  clampf(1.0 - 0.15 * load_ratio, 0.70, 1.0),
		"brake_dist_mult": 1.0 + 0.70 * load_ratio,
		"grip_mult":       clampf(1.0 - 0.25 * height - 0.15 * load_ratio, 0.45, 1.0),
		# >0 nose-heavy (push/understeer), <0 tail-heavy (loose/oversteer)
		"steer_balance":   -com["y_bias"],
		# lateral pull + roll toward the loaded side (>0 right, <0 left)
		"side_pull":       com["x_bias"],
		"roll":            clampf(height * (0.4 + 0.6 * load_ratio), 0.0, 1.0),
		"x_bias":          com["x_bias"],
		"y_bias":          com["y_bias"],
		"height":          height,
		"weight":          load,
		"load_ratio":      load_ratio,
	}

# ── Serialization ────────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var arr := []
	for p in placements:
		arr.append({
			"cargo_var": p.cargo_var,
			"col": p.col, "row": p.row, "layer": p.layer,
			"fx": p.footprint.x, "fy": p.footprint.y, "span": p.span,
		})
	return {"placements": arr}

func from_dict(d: Dictionary) -> void:
	placements.clear()
	for e in d.get("placements", []):
		var p = Placement.new()
		p.cargo_var = str(e.get("cargo_var", ""))
		p.col   = int(e.get("col", 0))
		p.row   = int(e.get("row", 0))
		p.layer = int(e.get("layer", 0))
		p.footprint = Vector2i(int(e.get("fx", 1)), int(e.get("fy", 1)))
		p.span  = int(e.get("span", 1))
		placements.append(p)
