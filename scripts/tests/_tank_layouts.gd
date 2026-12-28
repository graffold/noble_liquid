# _tank_layouts.gd — brewery floors with 30+ fermentors, the ways players might lay them
# out (user 12-28). Shared by tank_layouts_test.gd (can you walk them?) and
# tools/_tank_rows_shot.gd (how do they look?). Not a test by itself.
#
# A row = {y: front edge (world px), f: facing, gap, x: first tank's left edge, t: [tanks]}
# A tank = "30" (upright), "30s" (stubby), "30h" (horizontal), "30h3" (stacked 3 high).
# In a back-to-back pair the north-facing row's FRONT is its north edge, so the two rows
# are placed by their backs: `back` instead of `y`.
extends RefCounted

const NAMES := ["back_to_back", "neat_rows", "big_and_small", "tight_blocks", "lager_hall", "messy"]

static func rows(which: String) -> Array:
	match which:
		"back_to_back":        # pairs of rows, backs touching, one aisle per pair
			return [
				{"back": 420.0, "f": "north", "gap": 10.0, "x": 60.0, "t": _n("30", 10)},
				{"back": 426.0, "f": "south", "gap": 10.0, "x": 60.0, "t": _n("30", 10)},
				{"back": 640.0, "f": "north", "gap": 10.0, "x": 60.0, "t": _n("50", 9)},
				{"back": 646.0, "f": "south", "gap": 10.0, "x": 60.0, "t": _n("15", 11)},
				{"back": 890.0, "f": "north", "gap": 12.0, "x": 60.0, "t": _n("100", 7)},
				{"back": 896.0, "f": "south", "gap": 12.0, "x": 60.0, "t": _n("250", 5)}]
		"neat_rows":           # every row the same size, all facing south, room to walk
			return [
				{"y": 390.0, "f": "south", "gap": 28.0, "x": 60.0, "t": _n("15", 10)},
				{"y": 520.0, "f": "south", "gap": 28.0, "x": 60.0, "t": _n("30", 9)},
				{"y": 670.0, "f": "south", "gap": 28.0, "x": 60.0, "t": _n("50", 8)},
				{"y": 850.0, "f": "south", "gap": 28.0, "x": 60.0, "t": _n("50s", 6)}]
		"big_and_small":       # all sizes mixed in every row, fronts lined up
			return [
				{"back": 470.0, "f": "north", "gap": 14.0, "x": 60.0, "t": ["250", "5", "50", "15", "100s", "30", "5", "100"]},
				{"back": 476.0, "f": "south", "gap": 14.0, "x": 60.0, "t": ["5", "30", "15s", "100", "50", "5", "30s", "15", "50", "5"]},
				{"back": 780.0, "f": "north", "gap": 14.0, "x": 60.0, "t": ["100", "15", "5", "250", "30", "50s", "15", "5", "50"]},
				{"back": 786.0, "f": "south", "gap": 14.0, "x": 60.0, "t": ["15", "5", "50", "30", "250s", "5", "15", "100", "30"]}]
		"tight_blocks":        # shoulder to shoulder; one aisle through the middle
			return [
				{"back": 420.0, "f": "north", "gap": 5.0, "x": 40.0, "t": _n("50", 5)},
				{"back": 425.0, "f": "south", "gap": 5.0, "x": 40.0, "t": _n("50", 5)},
				{"back": 420.0, "f": "north", "gap": 5.0, "x": 500.0, "t": _n("50", 5)},
				{"back": 425.0, "f": "south", "gap": 5.0, "x": 500.0, "t": _n("50", 5)},
				{"back": 640.0, "f": "north", "gap": 5.0, "x": 40.0, "t": _n("15", 6)},
				{"back": 645.0, "f": "south", "gap": 5.0, "x": 40.0, "t": _n("15", 6)},
				{"back": 640.0, "f": "north", "gap": 5.0, "x": 500.0, "t": _n("15", 8)},
				{"back": 645.0, "f": "south", "gap": 5.0, "x": 500.0, "t": _n("15", 8)}]
		"lager_hall":          # horizontals, some racked three high, uprights in front
			return [
				{"y": 440.0, "f": "south", "gap": 30.0, "x": 60.0, "t": ["30h3", "30h3", "30h3", "30h3"]},
				{"back": 610.0, "f": "north", "gap": 26.0, "x": 60.0, "t": ["60h2", "60h2", "60h2"]},
				{"back": 616.0, "f": "south", "gap": 26.0, "x": 60.0, "t": ["15h", "60h", "120h", "15h"]},
				{"y": 860.0, "f": "south", "gap": 24.0, "x": 60.0, "t": _n("30", 9)}]
	return []

static func _n(t: String, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(t)
	return out

## Take the starter brewery's own kit off the floor so there's an empty hall to fill.
static func clear_hall(brewery: Node) -> void:
	for c in brewery.get_children():
		if c is Control:
			c.hide()
		elif c is Node2D and not (c.name in ["BrewhouseSite", "WortPump", "BrewhouseInteraction"]):
			c.free()

## Put every tank of a layout down through the REAL placing code (so the game itself
## agrees each spot is allowed). Returns {tanks, refused}.
static func build(which: String, brewery: Node, vmm: Node) -> Dictionary:
	var VF = load("res://scripts/brewing/vessel_factory.gd")
	var out := {"tanks": [], "refused": []}
	if which == "messy":
		_messy(brewery, vmm, VF, out)
		return out
	for r in rows(which):
		var x: float = r["x"]
		for spec: String in r["t"]:
			var high := 1
			var s := spec
			if s.contains("h") and not s.ends_with("h"):
				high = int(s.get_slice("h", 1))
				s = s.get_slice("h", 0) + "h"
			var below = null
			for lvl in high:
				var t = _make(brewery, VF, s, r["f"], out)
				var foot: Rect2 = t.footprint_rect_global()
				var top := foot.position.y
				if r.has("back"):
					top = float(r["back"]) - foot.size.y if r["f"] == "north" else float(r["back"])
				else:
					top = float(r["y"]) - foot.size.y
				var at: Vector2 = t.global_position + Vector2(x, top) - foot.position
				if below != null:
					at = below.global_position - Vector2(0, t.stack_pitch_px())
				_put(vmm, t, at, out)
				below = t
				if lvl == high - 1:
					x += foot.size.x + float(r["gap"])
	return out

static func _make(brewery: Node, VF, s: String, facing: String, out: Dictionary):
	var bbl := int(s)
	var dims: Dictionary = VF.horizontal_dims(bbl) if s.ends_with("h") else VF.fermentor_dims(bbl, "stubby" if s.ends_with("s") else "normal")
	var t = VF.create_fermentor(401 + out["tanks"].size(), float(bbl), Vector2(-3000, -3000), dims)
	t.facing = facing
	brewery.add_child(t)
	out["tanks"].append(t)
	return t

static func _put(vmm: Node, t, at: Vector2, out: Dictionary) -> bool:
	vmm.start_move(t)
	vmm._try_place(at)
	if vmm.is_moving:
		var why: String = vmm._reject_reason
		vmm.cancel_move()
		out["refused"].append("%s at %s: %s" % [t.name, at, why])
		return false
	return true

## No plan at all: tanks dropped wherever they fit, facing any way.
static func _messy(brewery: Node, vmm: Node, VF, out: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1228
	var kinds := ["5", "15", "30", "50", "30s", "100", "15h", "5", "50s", "250"]
	for i in 34:
		var t = _make(brewery, VF, kinds[i % kinds.size()], "north" if rng.randf() < 0.4 else "south", out)
		var foot: Rect2 = t.footprint_rect_global()
		for tries in 200:
			var p := Vector2(rng.randf_range(50, 1000), rng.randf_range(330, 1000))
			if _put(vmm, t, t.global_position + p - foot.position, {"refused": []}):
				break
		if t.global_position.x < 0.0:
			out["refused"].append(t.name + ": no room")
