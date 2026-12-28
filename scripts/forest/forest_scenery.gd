# forest_scenery.gd — the trees nobody cuts: pines on the high ground, birches in the
# open, willows by the water, great oaks in the old growth. Art and a solid trunk only
# (no id, nothing saved), so the choppable trees keep their places and ids.
# forest_scene_controller.gd calls plant() last, once it knows what else is there.
# Load it by path (no class_name): works before the editor has rescanned class names.
extends RefCounted

const FL := preload("res://scripts/forest/forest_life.gd")
const STEP := 205.0                # one try in every square this big …
const SEED := 20261228
const ROOM := 105.0                # … if nothing else stands this close
const TRAIL_ROOM := 95.0
const UNDER_ROOM := 150.0          # a crown this far up the screen mustn't hide a trail
## zone → [[species, chance], …]
const WOODS: Dictionary = {
	"ridge":     [["Pine", 0.42], ["Birch", 0.1]],
	"crag":      [["Pine", 0.45]],
	"meadow":    [["Birch", 0.2]],
	"glade":     [["Birch", 0.34]],
	"oldgrowth": [["Giant", 0.13], ["Pine", 0.08]],
	"home":      [["Birch", 0.12], ["Pine", 0.14]],
	"boulders":  [["Pine", 0.28]],
	"marsh":     [["Willow", 0.2], ["Birch", 0.05]],
}
const BANK_WILLOWS := 0.6          # by the water, whatever the zone
const SIZE: Dictionary = {"Pine": [0.95, 1.35], "Birch": [0.9, 1.2], "Willow": [0.95, 1.25], "Giant": [0.55, 0.72]}
const TRUNK: Dictionary = {"Pine": Vector2(30, 24), "Birch": Vector2(24, 20), "Willow": Vector2(38, 28), "Giant": Vector2(62, 34)}

static func _r(ix: int, iy: int, salt: int) -> float:
	return float(absi(hash([SEED, ix, iy, salt])) % 10000) / 10000.0

## Which tree grows here ("" = none).
static func _species(p: Vector2, ix: int, iy: int) -> String:
	var g: int = ForestGround.ground_at(p, false)
	if g == ForestGround.G.THICKET:
		return ""
	var roll := _r(ix, iy, 3)
	if ForestGround.water_near(p, 150.0):
		return "Willow" if roll < BANK_WILLOWS and not ForestGround.water_near(p, 55.0) else ""
	for w in WOODS.get(ForestGround.zone_id(p), []):
		roll -= float(w[1])
		if roll < 0.0:
			return str(w[0])
	return ""

## Things to keep clear of: [{pos, r}].
static func _keep_clear(world: Node2D) -> Array:
	var out: Array = [{"pos": Vector2(160, 5600), "r": 260.0}, {"pos": Vector2(600, 5050), "r": 230.0}, {"pos": Trails.CROSSROADS, "r": 260.0}]
	for s in Trails.SPOTS:
		out.append({"pos": Trails.SPOTS[s].pos, "r": 170.0})
	for w in Trails.SPRINGS:
		out.append({"pos": Trails.SPRINGS[w].pos, "r": 260.0})
	for t in Trails.TRAILS:
		out.append({"pos": Trails.TRAILS[t].trailhead, "r": 160.0})
	for h in HiddenTaproomSpots.SPOTS:
		out.append({"pos": HiddenTaproomSpots.SPOTS[h].pos, "r": float(HiddenTaproomSpots.SPOTS[h].conceal_r) + 90.0})
	for id in FL.FIND_ORDER:
		out.append({"pos": FL.find_pos(id), "r": 190.0})
	for id in FL.PLACES:
		out.append({"pos": FL.PLACES[id].pos, "r": float(FL.PLACES[id].r) + 60.0})
	for c in ForestGround.crossings():
		out.append({"pos": c.pos, "r": 170.0})
	var dam: Dictionary = FL.dam_site()
	if not dam.is_empty():
		out.append({"pos": dam.pos, "r": 420.0})
	for n in world.get_children():
		if n is Area2D and not n.is_queued_for_deletion():   # every tree, patch, plant and windfall
			out.append({"pos": (n as Node2D).position, "r": ROOM})
	return out

static func _routes() -> Array:
	var out: Array = ForestGround._routes()
	var ts = ForestGround._node("/root/TrailState")
	if ts:
		for b in ts.built_paths:
			out.append(Array(Trails.unpack_points(b.pts)))
	return out

## Plant them under `world`. Returns the TreeArts, for the see-through-leaves check.
static func plant(world: Node2D) -> Array:
	var arts: Array = []
	var clear := _keep_clear(world)
	var routes := _routes()
	for iy in int(5880.0 / STEP):
		for ix in int(9660.0 / STEP):
			var p := Vector2(60.0 + (ix + _r(ix, iy, 1)) * STEP, 60.0 + (iy + _r(ix, iy, 2)) * STEP)
			if p.x < 130.0 or p.y < 130.0 or p.x > 9650.0 or p.y > 5870.0 or ForestGround.is_special(p):
				continue
			var sp := _species(p, ix, iy)
			if sp == "":
				continue
			var ok := true
			for k in clear:
				if p.distance_squared_to(k.pos) < float(k.r) * float(k.r):
					ok = false
					break
			if ok:
				for path in routes:
					if ForestGround._dist_to_path(p, path) < TRAIL_ROOM or ForestGround._dist_to_path(p - Vector2(0, UNDER_ROOM * 0.6), path) < TRAIL_ROOM:
						ok = false
						break
			if not ok:
				continue
			clear.append({"pos": p, "r": ROOM})
			arts.append(_tree(world, sp, p, ix * 1000 + iy))
	return arts

static func _tree(world: Node2D, sp: String, p: Vector2, i: int) -> TreeArt:
	var body := StaticBody2D.new()
	body.name = "Scenery%s%d" % [sp, i]
	body.position = p
	body.add_to_group("forest_scenery")
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = TRUNK[sp]
	cs.shape = sh
	cs.position = Vector2(0, -6)
	body.add_child(cs)
	var art := TreeArt.new()
	art.name = "Art"
	art.species = sp
	art.seed_i = i
	art.size = lerpf(SIZE[sp][0], SIZE[sp][1], _r(i, 0, 4))
	body.add_child(art)
	world.add_child(body)
	return art

## Trees further down the screen stand in front. Only the trees trade places with each
## other: everything else in the world keeps its layer.
static func sort_trees(world: Node2D) -> void:
	var trees: Array = []
	var slots: Array = []
	for n in world.get_children():
		if n.is_queued_for_deletion():
			continue
		if n is TreeNode or n is RubberTreeNode or n.is_in_group("forest_scenery"):
			trees.append(n)
			slots.append(n.get_index())
	trees.sort_custom(func(a, b): return a.position.y < b.position.y)
	for i in trees.size():
		world.move_child(trees[i], slots[i])
