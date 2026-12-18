# cellar_layout.gd — the geometry of the tank-farm cellar's MODULE grid.
#
# The cellar grows one MODULE at a time; a module is a fixed 3-wide × 2-deep block
# of tank slots = 6 tanks. Modules tile on an integer grid (Vector2i) into a compact
# block. Walls are DERIVED: an edge is a wall only where it borders a module that
# ISN'T built (or the brewery-connection edge) — extending removes the old shared
# wall and wraps perimeter around the new footprint (same model as the brewery).
class_name CellarLayout

const SLOT_W: float = 200.0          # tank-slot pitch (a bit wider than a cone)
const SLOT_H: float = 185.0          # tall enough that a hanging cone clears the south wall
const MODULE_COLS: int = 3
const MODULE_ROWS: int = 2            # 3 × 2 = 6 tanks per module
const MODULE_W: float = SLOT_W * MODULE_COLS      # 600
const MODULE_H: float = SLOT_H * MODULE_ROWS      # 316
const BASE: Vector2 = Vector2(180.0, 230.0)       # scene px of module (0,0) top-left

## Pixel rect a module occupies (its floor footprint).
static func module_rect(m: Vector2i) -> Rect2:
	return Rect2(BASE + Vector2(m.x * MODULE_W, m.y * MODULE_H), Vector2(MODULE_W, MODULE_H))

## Bounding rect of the whole built block.
static func bounds(modules: Array) -> Rect2:
	if modules.is_empty():
		return Rect2()
	var r: Rect2 = module_rect(modules[0])
	for i in range(1, modules.size()):
		r = r.merge(module_rect(modules[i]))
	return r

## Perimeter wall segments as [a: Vector2, b: Vector2, side: String]. A module edge
## is perimeter only where the neighbouring module isn't built.
static func perimeter_edges(modules: Array) -> Array:
	var built: Dictionary = {}
	for m in modules:
		built[m] = true
	var edges: Array = []
	for m in modules:
		var r: Rect2 = module_rect(m)
		if not built.has(m + Vector2i(0, -1)):
			edges.append([r.position, r.position + Vector2(r.size.x, 0.0), "N"])
		if not built.has(m + Vector2i(0, 1)):
			edges.append([r.position + Vector2(0.0, r.size.y), r.position + r.size, "S"])
		if not built.has(m + Vector2i(-1, 0)):
			edges.append([r.position, r.position + Vector2(0.0, r.size.y), "W"])
		if not built.has(m + Vector2i(1, 0)):
			edges.append([r.position + Vector2(r.size.x, 0.0), r.position + r.size, "E"])
	return edges

## The 6 tank/cone anchor points inside a module (3 × 2), each near the top of its
## slot (the cone hangs down from there).
static func cone_positions(m: Vector2i) -> Array:
	var r: Rect2 = module_rect(m)
	var out: Array = []
	for row in range(MODULE_ROWS):
		for colc in range(MODULE_COLS):
			out.append(r.position + Vector2(SLOT_W * (colc + 0.5), SLOT_H * (row + 0.16)))
	return out

## Which unbuilt module coords are adjacent to the current block (valid places to
## add the next module). Empty set → the very first module goes at (0,0).
static func addable(modules: Array) -> Array:
	if modules.is_empty():
		return [Vector2i(0, 0)]
	var built: Dictionary = {}
	for m in modules:
		built[m] = true
	var cand: Dictionary = {}
	for m in modules:
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var n: Vector2i = m + d
			if not built.has(n):
				cand[n] = true
	return cand.keys()
