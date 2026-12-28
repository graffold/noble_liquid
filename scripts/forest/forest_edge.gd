# forest_edge.gd — the woods past the edge of the map, so the forest doesn't stop at a
# line. Art only: you still can't walk past the walls. Drawn in blocks, so the ones off
# the screen cost nothing. Trails and the way home run on out through it.
# Built by forest_scene_controller.gd; load it by path (no class_name).
extends Node2D

const INSIDE := Rect2(60, 60, 9660, 5880)
const DEPTH := 1150.0              # as far as you can see past the edge from a lookout
const BLOCK := 800.0
const STEP := Vector2(122, 84)     # between trees
const LANE := 105.0                # px each side of a trail left open
const HOME := [Vector2(230, 5600), Vector2(60, 5600), Vector2(-400, 5570), Vector2(-1250, 5600)]
## Woods past each side: [species, …], one picked per tree.
const KINDS: Dictionary = {
	"north": ["Pine", "Pine", "Pine", "Oak", "Birch"],
	"east":  ["Oak", "Pine", "Oak", "Cork"],
	"south": ["Oak", "Willow", "Oak", "Birch", "Cork"],
	"west":  ["Oak", "Oak", "Birch", "Cherry", "Pine"],
}

var _lanes: Array = []

## A trail's points, carried on out past the map's edge at whichever ends reach it.
static func past_the_edge(path: Array) -> Array:
	var out := path.duplicate()
	var near := INSIDE.grow(-150.0)
	for last in [false, true]:
		var p: Vector2 = out[-1] if last else out[0]
		if near.has_point(p):
			continue
		var from: Vector2 = out[-2] if last else out[1]
		var q: Vector2 = p + (p - from).normalized() * DEPTH * 1.2
		if last:
			out.append(q)
		else:
			out.push_front(q)
	return out

func setup(lanes: Array) -> void:
	name = "ForestEdge"
	z_index = -1   # the player walks over the nearest crowns, like the rest of the ground
	_lanes = lanes
	var out := INSIDE.grow(DEPTH)
	var season := ForestGround._season()
	var y := out.position.y
	while y < out.end.y:
		var x := out.position.x
		while x < out.end.x:
			var r := Rect2(x, y, BLOCK, BLOCK)
			if not INSIDE.grow(-BLOCK * 0.1).encloses(r):
				_block(r, season)
			x += BLOCK
		y += BLOCK

func _side(p: Vector2) -> String:
	if p.y < INSIDE.position.y:
		return "north"
	if p.y > INSIDE.end.y:
		return "south"
	return "west" if p.x < INSIDE.position.x else "east"

func _open(p: Vector2) -> bool:
	for path in _lanes:
		if ForestGround._dist_to_path(p, path) < LANE or ForestGround._dist_to_path(p - Vector2(0, 70), path) < LANE * 0.75:
			return true
	return false

## Trees rooted in this block, back to front: [[pos, species, seed, scale], …].
func _trees_in(r: Rect2) -> Array:
	var out: Array = []
	var x0 := ceili(r.position.x / STEP.x)
	var y0 := ceili(r.position.y / STEP.y)
	for iy in range(y0, ceili(r.end.y / STEP.y)):
		for ix in range(x0, ceili(r.end.x / STEP.x)):
			var h: int = absi(hash([ix, iy, 5077]))
			var p := Vector2(ix + 0.7 * (h % 97) / 97.0 + (0.5 if iy % 2 else 0.0), iy + 0.6 * (h % 89) / 89.0) * STEP
			# rooted outside, and south ones low enough that their crowns only brush the edge
			if p.x > INSIDE.position.x - 15.0 and p.x < INSIDE.end.x + 15.0 and p.y > INSIDE.position.y - 5.0 and p.y < INSIDE.end.y + 75.0:
				continue
			if p.x > 640.0 and p.x < 2400.0 and p.y > 5900.0 and p.y < 6160.0:
				continue   # the range's own foot
			if _open(p):
				continue
			var kinds: Array = KINDS[_side(p)]
			out.append([p, kinds[(h / 7) % kinds.size()], h % 1000, 0.95 + 0.4 * (h % 83) / 83.0])
	out.sort_custom(func(a, b): return a[0].y < b[0].y)
	return out

func _block(r: Rect2, season: int) -> void:
	var trees := _trees_in(r)
	if trees.is_empty():
		return
	var n := Node2D.new()
	n.draw.connect(func():
		for t in trees:
			var art: Array = TreeArt.art_for(t[1], t[2], season)
			if art.is_empty():
				continue
			TreeArt.draw_key(n, art[1], t[0], t[3])
			if art[2] != "":
				TreeArt.draw_key(n, art[2], t[0], t[3]))
	add_child(n)
