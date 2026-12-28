# forest_map_state.gd — autoload ForestMapState (class ForestMap): the player's own
# hand-drawn map of the forest (user 12-15: "if the player goes on the sight seeing
# spots or high up they can have a drawn map of what that area looks like, and mark
# water sources and where certain trees or plants grow").
#
# You can't see the lie of the land from the forest floor. Standing on a LOOKOUT —
# a sight-seeing spot along a trail, the hunting stand, anywhere up on the mountain
# range, and above all the two summits — you sketch what you can see into your map.
# The higher you are, the further you see (REVEAL_R by height). What you've sketched
# stays on the map (saved, key "forest_map"); the rest stays blank parchment.
#
# WALKING fills it in too, just the bit around you (WALK_R), so the map, and the
# forest loading screen that draws it, always shows where you've been.
#
# HEIGHT: the forest has no height map, so "high up" comes from the places that ARE
# high in the world: forest_mountains.gd (the range: anywhere on it = 2, its two
# summit lookouts = 3), the hunting stand (ForestLife "stand" = 2, a tree platform), the fire tower (3),
# and the trail SPOTS (TrailState.SPOTS = 1, the Pine overlook up on the National
# ridge = 2). height_at(p) is the one place that answers it.
#
# Markers (water, trees by species + age, wild plants, fruit, wild hops, bees) are
# read from the live forest scene by markers_in(world) and drawn by ForestMapView.
class_name ForestMap
extends Node

signal changed
signal revealed(lookout_id: String, new_cells: int)

const CELL := 120.0
const WORLD := Vector2(9800.0, 6000.0)
const COLS := 82          # ceil(9800 / 120)
const ROWS := 50          # 6000 / 120
## How far you can see from each height (px of forest).
const REVEAL_R: Array = [0.0, 950.0, 1700.0, 2800.0]
## How much of the forest floor goes on the map around you as you walk (px).
const WALK_R := 260.0
const HEIGHT_WORDS: Array = ["the forest floor", "a rise", "high ground", "a summit"]

const _MTN = preload("res://scripts/forest/forest_mountains.gd")
const _FL = preload("res://scripts/forest/forest_life.gd")
const _TS = preload("res://scripts/forest/trail_state.gd")

var _bits := PackedByteArray()      # COLS * ROWS, 1 = sketched
var seen: Dictionary = {}           # lookout id → day first sketched from
var last_new_cells: Array = []      # Vector2i cells from the latest scenic sketch
var scenic_sketching: bool = false  # true while a lookout sketch cue is playing
var _walked_cell := Vector2i(-1, -1)   # the cell you were last seen walking in

func _ready() -> void:
	reset()

func reset() -> void:
	_bits = PackedByteArray()
	_bits.resize(COLS * ROWS)
	seen = {}
	last_new_cells = []
	scenic_sketching = false
	_walked_cell = Vector2i(-1, -1)

# ── where's high? ─────────────────────────────────────────────────────────────
static var _lookouts: Array = []

## Every fixed lookout: {id, name, pos, r, height}.
static func lookouts() -> Array:
	if not _lookouts.is_empty():
		return _lookouts
	var out: Array = []
	for k in _MTN.LOOKOUTS:
		out.append({"id": "mtn_" + str(k), "name": str(_MTN.LOOKOUTS[k]["name"]), "pos": _MTN.LOOKOUTS[k]["pos"],
				"r": float(_MTN.LOOKOUT_R), "height": 3})
	for s in _TS.SPOTS:
		var sp: Dictionary = _TS.SPOTS[s]
		out.append({"id": "spot_" + str(s), "name": str(sp.name), "pos": sp.pos, "r": 75.0,
				"height": 2 if str(s) == "nat_overlook" else 1})
	var stand: Vector2 = _FL.find_pos("stand")
	if stand != Vector2.INF:
		out.append({"id": "stand", "name": "Hunting stand", "pos": stand, "r": 60.0, "height": 2})
	out.append({"id": "tower", "name": "Fire tower", "pos": (_FL.PLACES.tower.pos as Vector2) + _FL.TOWER_FOOT, "r": 60.0, "height": 3})
	_lookouts = out
	return out

## The lookout you're standing on (the highest if two overlap), or {}. Anywhere up on
## the mountain range counts as high ground (id "range", centred where you stand).
static func height_at(p: Vector2) -> Dictionary:
	var best := {}
	for l in lookouts():
		if p.distance_to(l.pos) < float(l.r) and (best.is_empty() or int(l.height) > int(best.height)):
			best = l
	if best.is_empty() and _MTN.on_range(p) and _MTN.on_trail(p):
		best = {"id": "range", "name": "Up on the range", "pos": p, "r": 0.0, "height": 2}
	return best

static func reveal_radius(height: int) -> float:
	return float(REVEAL_R[clampi(height, 0, REVEAL_R.size() - 1)])

# ── the sketched cells ────────────────────────────────────────────────────────
static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(p.x / CELL), 0, COLS - 1), clampi(int(p.y / CELL), 0, ROWS - 1))

static func cell_center(c: Vector2i) -> Vector2:
	return (Vector2(c) + Vector2(0.5, 0.5)) * CELL

func is_revealed(p: Vector2) -> bool:
	if p.x < 0.0 or p.y < 0.0 or p.x >= WORLD.x or p.y >= WORLD.y:
		return false
	var c := cell_of(p)
	return _bits[c.y * COLS + c.x] != 0

func cell_revealed(c: Vector2i) -> bool:
	if c.x < 0 or c.y < 0 or c.x >= COLS or c.y >= ROWS:
		return false
	return _bits[c.y * COLS + c.x] != 0

func revealed_count() -> int:
	var n := 0
	for b in _bits:
		n += int(b != 0)
	return n

func revealed_share() -> float:
	return float(revealed_count()) / float(COLS * ROWS)

func has_any() -> bool:
	return revealed_count() > 0

## Sketch everything within `radius` of `at`. Returns how many cells were new.
func reveal(at: Vector2, radius: float) -> int:
	var n := 0
	var newly: Array = []
	var c0 := cell_of(at - Vector2(radius, radius))
	var c1 := cell_of(at + Vector2(radius, radius))
	for y in range(c0.y, c1.y + 1):
		for x in range(c0.x, c1.x + 1):
			var i: int = y * COLS + x
			if _bits[i] == 0 and cell_center(Vector2i(x, y)).distance_to(at) <= radius:
				_bits[i] = 1
				newly.append(Vector2i(x, y))
				n += 1
	if n > 0:
		last_new_cells = newly
		changed.emit()
	return n

## Walking at `p` puts the ground around you on the map. Cheap to call every tick:
## it only looks again when you step into a new cell. New cells, 0 if nothing new.
func walk_reveal(p: Vector2) -> int:
	var c := cell_of(p)
	if c == _walked_cell:
		return 0
	_walked_cell = c
	var from_lookout := last_new_cells   # that list is for the lookout sketch cue only
	var n: int = reveal(cell_center(c), WALK_R)
	last_new_cells = from_lookout
	return n

## Saves from before walking filled in the map: go by the footprints, tracks and
## hidden taprooms TrailState remembers (it loads before this does).
func _recall_walked() -> void:
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return
	for cells in [ts.wear, ts.surface]:
		for k in cells:
			walk_reveal(Trails.cell_center(Trails.key_cell(str(k))))
	for id in HiddenTaproomSpots.SPOTS:
		if ts.is_found(id):
			walk_reveal(HiddenTaproomSpots.SPOTS[id].pos)
	_walked_cell = Vector2i(-1, -1)

## Scenic-view hook: sketch from a lookout and flag the map-drawing cue.
func scenic_sketch(l: Dictionary, at: Vector2 = Vector2.INF) -> int:
	scenic_sketching = true
	var n: int = reveal_from(l, at)
	return n

func end_scenic_sketch() -> void:
	scenic_sketching = false

## Standing on lookout `l` (from height_at): sketch the view. New cells, 0 if nothing new.
func reveal_from(l: Dictionary, at: Vector2 = Vector2.INF) -> int:
	if l.is_empty():
		return 0
	var centre: Vector2 = at if at != Vector2.INF and str(l.id) == "range" else l.pos
	var n: int = reveal(centre, reveal_radius(int(l.height)))
	if not seen.has(str(l.id)):
		seen[str(l.id)] = _today()
	revealed.emit(str(l.id), n)
	return n

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0

# ── what's drawn on it ───────────────────────────────────────────────────────
const TREE_TINT: Dictionary = {
	"Oak": Color(0.36, 0.52, 0.26), "Cherry": Color(0.78, 0.38, 0.42),
	"Cork": Color(0.62, 0.5, 0.3), "Rubber": Color(0.25, 0.52, 0.5),
}
const WATER_INK := Color(0.2, 0.42, 0.68)

## Everything worth marking in the live forest `world` (the scene's World node),
## filtered to what you've sketched unless `all` is set.
## [{kind, pos, name, ...}] — kind: spring / pond / shallows / creek / dam /
## tree (species, stage, stump) / plant (pid, rarity, known) / fruit / herb / hop / bees.
func markers_in(world: Node, all: bool = false) -> Array:
	var out: Array = taproom_markers()
	for m in water_markers():
		if all or is_revealed(m.pos):
			out.append(m)
	if world == null:
		return out
	for n in world.get_children():
		if not (n is Node2D) or n.is_queued_for_deletion():
			continue
		var p: Vector2 = (n as Node2D).position
		if not all and not is_revealed(p):
			continue
		var m := _marker_for(n, p)
		if not m.is_empty():
			out.append(m)
	# wild plants + finds live under the ForestLife layer
	var life := world.get_node_or_null("ForestLife")
	if life:
		for n in life.get_children():
			if not (n is Node2D) or n.is_queued_for_deletion():
				continue
			var p2: Vector2 = (n as Node2D).position
			if not all and not is_revealed(p2):
				continue
			var m2 := _marker_for(n, p2)
			if not m2.is_empty():
				out.append(m2)
	return out

func _marker_for(n: Node, p: Vector2) -> Dictionary:
	if n is TreeNode:
		var t := n as TreeNode
		var stump: bool = t._is_stump()
		if stump and t.is_dug():
			return {}
		return {"kind": "tree", "pos": p, "name": t.display_name(), "species": t.species_label,
				"stage": int(t.stage), "stump": stump}
	if n is RubberTreeNode:
		return {"kind": "tree", "pos": p, "name": "Rubber Tree", "species": "Rubber", "stage": 2, "stump": false}
	if n is ForageNode:
		var f := n as ForageNode
		var yv := str(f.yield_var)
		var kind := "herb" if yv in ["wild_herbs", "potatoes", "wild_yeast_culture"] else "fruit"
		return {"kind": kind, "pos": p, "name": str(f.display_name_label), "item": yv}
	if n is ForestPlantPatch:
		var pp := n as ForestPlantPatch
		var fp = get_node_or_null("/root/ForestPlants")
		var rar: int = int(fp.rarity(pp.pid)) if fp else 0
		var known: bool = rar < 2 or (fp != null and bool(fp.found.get(pp.pid, false)))
		return {"kind": "plant", "pos": p, "pid": pp.pid, "rarity": rar, "known": known,
				"name": (str(fp.plant_name(pp.pid)) if fp else pp.pid) if known else "Something rare?"}
	if n is ForestFind:
		var ff := n as ForestFind
		if ff.kind == "hop":
			return {"kind": "hop", "pos": p, "name": "Wild hops"}
		if ff.kind == "hive":
			return {"kind": "bees", "pos": p, "name": "Bee tree"}
		if ff.kind == "stand":
			return {"kind": "lookout", "pos": p, "name": "Hunting stand"}
		if ff.kind in ["giant", "ruin", "dock"]:
			return {"kind": "place", "pos": p, "name": str(_FL.PLACES[ff.kind].name)}
		if ff.kind == "orchard":
			return {"kind": "fruit", "pos": p, "name": "Old orchard"}
	return {}

## The secret taprooms you've found: always on your map, with how much beer is left.
func taproom_markers() -> Array:
	var out: Array = []
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return out
	for id in HiddenTaproomSpots.SPOTS:
		if ts.is_found(id):
			var open: bool = ts.stops.has(id)
			out.append({"kind": "taproom", "pos": HiddenTaproomSpots.SPOTS[id].pos, "open": open,
					"name": "%s%s" % [Trails.spot_name(id), " (%d beers)" % ts.fridge_cans(id) if open else ""]})
	return out

## Water you can mark from up high: springs, the pond, the shallows, a label on each
## creek (at its first sketched bend), the beaver's pond once it's built.
func water_markers() -> Array:
	var out: Array = []
	for w in _TS.SPRINGS:
		out.append({"kind": "spring", "pos": _TS.SPRINGS[w].pos, "name": str(_TS.SPRINGS[w].name), "water": str(w)})
	out.append({"kind": "pond", "pos": ForestGround.POND.c, "name": str(ForestGround.POND.name)})
	for s in ForestGround.SHALLOWS:
		out.append({"kind": "shallows", "pos": s.pos, "name": str(s.name)})
	for l in ForestGround.lines():
		var pts: PackedVector2Array = l.pts
		var at: Vector2 = pts[int(pts.size() / 2.0)]
		for q in pts:
			if is_revealed(q):
				at = q
				break
		out.append({"kind": "creek", "pos": at, "name": str(l.name)})
	var fl = get_node_or_null("/root/ForestLife")
	if fl and fl.has_method("dam_built") and fl.dam_built():
		var ds: Dictionary = _FL.dam_site()
		if not ds.is_empty():
			out.append({"kind": "dam", "pos": ds.pos, "name": "Beaver pond"})
	return out

## {species → count} of standing trees in what you've sketched (map legend).
func tree_counts(markers: Array) -> Dictionary:
	var out: Dictionary = {}
	for m in markers:
		if str(m.kind) == "tree" and not bool(m.get("stump", false)):
			out[str(m.species)] = int(out.get(str(m.species), 0)) + 1
	return out

# ── save ─────────────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	# pack 8 cells a byte → base64 (JSON-safe, ~700 bytes for the whole forest)
	var packed := PackedByteArray()
	packed.resize(int(ceil(COLS * ROWS / 8.0)))
	for i in _bits.size():
		if _bits[i] != 0:
			packed[i >> 3] |= 1 << (i & 7)
	return {"v": 2, "cols": COLS, "rows": ROWS, "bits": Marshalls.raw_to_base64(packed), "seen": seen.duplicate()}

func load_save_data(d: Dictionary) -> void:
	reset()
	if int(d.get("cols", COLS)) != COLS or int(d.get("rows", ROWS)) != ROWS:
		return   # a different grid — start the map over rather than misplace it
	var packed: PackedByteArray = Marshalls.base64_to_raw(str(d.get("bits", "")))
	for i in _bits.size():
		if (i >> 3) < packed.size() and (packed[i >> 3] >> (i & 7)) & 1:
			_bits[i] = 1
	seen = (d.get("seen", {}) as Dictionary).duplicate()
	if int(d.get("v", 1)) < 2:
		_recall_walked()
	changed.emit()
