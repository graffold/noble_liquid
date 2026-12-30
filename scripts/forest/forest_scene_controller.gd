# forest_scene_controller.gd — root script of scenes/forest.tscn.
#
# Procedurally scatters trees/rubber taps/forage spots across the (now much
# bigger) forest floor from ForestState's persisted seed — mirrors
# CaveState._cavern_defs()'s index-based hashing (cave_state.gd:315-379),
# adapted to continuous pixel coordinates since the forest floor isn't a tile
# grid. Regenerates the IDENTICAL layout every time the scene loads:
# node_id is derived from generation order ("oak_3", "cherry_1", ...), and
# ForestState._felled/is_felled() keys stump/regrow state off node_id, so the
# layout itself MUST stay stable across reloads or a felled tree could come
# back as a different, un-felled one.
extends Node2D

const TREE_COUNT := 300            # forest grew 3× each way (user 11-20) — same density as before
const FORAGE_COUNT := 170
const VOLUNTEER_COUNT := 12      # wild saplings of greenhouse fruit (FruitDB.VOLUNTEERS)
const RUBBER_COUNT := 12
const MIN_SPACING := 90.0           # px between any two generated items' centers
const MAX_PLACEMENT_TRIES := 30

# Floor interior bounds — matches the enlarged Floor/walls in forest.tscn
# (Floor offset_left/top=60, right=9720, bottom=5940 → interior with margin).
const FLOOR_MIN := Vector2(140.0, 140.0)
const FLOOR_MAX := Vector2(9640.0, 5860.0)

# Keep clear of the fixed hand-placed items so nothing procedural overlaps
# the exit door / player spawn or the charring pit (both unchanged from
# their original forest.tscn positions).
const KEEPOUT: Array = [
	{"pos": Vector2(160.0, 5600.0), "radius": 170.0},   # ExitDoor + player spawn
	{"pos": Vector2(600.0, 5050.0), "radius": 170.0},  # CharringPit
	{"pos": Vector2(290.0, 5510.0), "radius": 90.0},   # Hollis's drop-off stump (MoonshineState.DROP_POS)
]

const TREE_SPECIES: Array = [
	{"w": 40, "species": "Oak",    "yield_var": "oak_wood",    "hits": 3, "yield_per_hit": 2, "fell_bonus": 6, "regrow": 3, "sweet": 0.09},
	{"w": 32, "species": "Cherry", "yield_var": "cherry_wood", "hits": 3, "yield_per_hit": 2, "fell_bonus": 6, "regrow": 3, "sweet": 0.12},
	{"w": 28, "species": "Cork",   "yield_var": "cork_wood",   "hits": 2, "yield_per_hit": 2, "fell_bonus": 4, "regrow": 3, "sweet": 0.16},
]
const FORAGE_TYPES: Array = [
	{"yield_var": "wild_herbs",          "label": "Wild Herbs"},
	{"yield_var": "foraged_fruit",       "label": "Foraged Fruit"},
	{"yield_var": "wild_yeast_culture",  "label": "Wild Yeast Culture"},
	# potatoes: moonshine mash (MoonshineState) — not a beer ingredient. 15 lb a dig.
	{"yield_var": "potatoes",            "label": "Potatoes", "amount": 15},
	# fruit for brandy (MoonshineState): one brandy per fruit. 20 lb a basket (fruit is only ~10% sugar).
	{"yield_var": "apples",              "label": "Apples",   "amount": 20},
	{"yield_var": "pears",               "label": "Pears",    "amount": 20},
	{"yield_var": "peaches",             "label": "Peaches",  "amount": 20},
	{"yield_var": "cherries",            "label": "Wild Cherries", "amount": 20},
]

var _seed: int = 0
var _placed: Array = []   # Vector2 positions already claimed, for min-spacing rejection

@onready var _world: Node2D = get_node("World")

## Flat ground art (trails, the valley path, springs, pipes, the clearing, the
## hatch / back-exit holes) draws UNDER the player (z 0); trees stay over him
## like a canopy. The floor sits under all of it. (user 11-26: walked "under" them)
const GROUND_Z := -1
const FLOOR_Z := -2

func _ready() -> void:
	_smooth_motion(true)
	add_to_group("pad_r3_on_foot")   # R3 = the ground menu (track_menu), not a click
	var floor_rect = get_node_or_null("World/Floor")
	if floor_rect:
		floor_rect.z_index = FLOOR_Z
	var fs = get_node_or_null("/root/ForestState")
	_seed = fs.grove_seed() if fs else randi()
	_generate_trees()
	_generate_forage()
	_generate_rubber()
	_generate_extra_trees()
	_place_still()
	_build_trails()
	_build_ground()
	_lay_paths()
	_birds = ForestBirds.new()   # living forest step 2: flocks that go up when someone comes near
	_birds.setup(_world, _seed)
	_life = ForestLifeLayer.new()   # living forest step 3: finds, windfalls, the beaver
	_life.name = "ForestLife"
	_world.add_child(_life)
	_life.setup(self, _world, _ground)
	_spawn_hidden_taprooms()   # before the season, so they get their snow
	_tree_arts.append_array(Scenery.plant(_world))
	Scenery.sort_trees(_world)
	_build_edge()
	# the light, the air and the snow of the season (by path: works before the editor has rescanned class names)
	var season = load("res://scripts/forest/forest_season.gd").new()
	_world.add_child(season)
	season.setup(_world, ForestGround._season(), ForestGround.visit_snowy)
	_resume_theo.call_deferred()

# ── The rest of the woods: trees nobody cuts, and what's past the map's edge ───
const FL := preload("res://scripts/forest/forest_life.gd")
const Scenery := preload("res://scripts/forest/forest_scenery.gd")
const Edge := preload("res://scripts/forest/forest_edge.gd")

func _build_edge() -> void:
	for w in ["WallTop", "WallBottom", "WallLeft", "WallRight"]:   # still solid, just not a green bar
		var bar := _world.get_node_or_null(w + "/V") as CanvasItem
		if bar:
			bar.visible = false
	var lanes: Array = [Edge.HOME]
	for t in Trails.TRAILS:
		lanes.append(Edge.past_the_edge(Trails.TRAILS[t].path))
	for f in Trails.FUTURE_TRAILS:
		lanes.append(Edge.past_the_edge(Trails.FUTURE_TRAILS[f].path))
	for l in ForestGround.lines():
		lanes.append(Array(ForestGround.drawn_line(l)))
	var home := TrailArt.new()   # the way back to the brewery
	home.name = "WayHome"
	home.z_index = GROUND_Z
	home.style = "dirt"
	home.points = Edge.HOME
	_world.add_child(home)
	var edge := Edge.new()
	_world.add_child(edge)
	edge.setup(lanes)

var _life: ForestLifeLayer = null
var _mountains: Node2D = null

# ── The ground + creeks (ForestGround, 12-02) ────────────────────────────────
# Nothing grows in the water; brambles swallow forage patches; meadows, rock and
# marsh are mostly open (trees thinned by ForestGround.TREE_KEEP). Then one
# ForestGround node draws the ground + creeks and blocks the deep water and
# the brambles.
var _ground: ForestGround = null
var _birds: ForestBirds = null
var _zone_now: String = ""
var _zone_shown: String = ""

static func _hash01(s: String) -> float:
	return float(abs(hash(s + "#keep")) % 10000) / 10000.0

func _build_ground() -> void:
	ForestGround.ensure_built()
	for n in _world.get_children():
		if not (n is Node2D) or not _is_generated(n) or n.is_queued_for_deletion():
			continue
		var p := (n as Node2D).position
		if ForestGround.water_near(p, 40.0):
			n.queue_free()
			continue
		var g: int = ForestGround.ground_at(p, false)
		var file: String = str(n.get_script().resource_path).get_file()
		if file == "forage_node.gd":
			if g == ForestGround.G.THICKET:
				n.queue_free()
			continue
		if file == "rubber_tree_node.gd":
			continue   # rubber likes it wet — leave the taps where they are
		if _hash01(str(n.name)) > float(ForestGround.TREE_KEEP[g]):
			n.queue_free()
	var floor_node := _world.get_node_or_null("Floor")
	var above_floor: int = floor_node.get_index() + 1 if floor_node else 0
	_ground = ForestGround.new()
	_world.add_child(_ground)
	# creeks draw over the trails (bridges on top) but under the springs, spots + trees
	var top := above_floor
	for c in _world.get_children():
		var nm := str(c.name)
		if nm.begins_with("Trail_") or nm.begins_with("FutureTrail_") or nm in ["WearLayer", "ConnectorPaths", "StillClearing"]:
			top = maxi(top, c.get_index())
	_world.move_child(_ground, top + 1)
	_ground.setup(_world, above_floor)

## Theo's still lessons pick back up here if a save cut one short — only once
## you've reached the still (the cave intro belongs in the cave).
func _resume_theo() -> void:
	var ms = get_node_or_null("/root/MoonshineState")
	if ms and ms.still_found and ms.has_method("maybe_start_theo"):
		ms.maybe_start_theo()

func _rand01(i: int, salt: int) -> float:
	var h: int = hash([_seed, i, salt])
	return float(abs(h) % 1000000) / 1000000.0

static func _pick_weighted(pool: Array, r: float) -> Dictionary:
	var total := 0
	for p in pool:
		total += int(p["w"])
	var target := r * float(total)
	var acc := 0.0
	for p in pool:
		acc += float(p["w"])
		if target <= acc:
			return p
	return pool[pool.size() - 1]

## Rolls a position for generation index `i` using a stable salt range unique
## to that item (so trees/forage/rubber never accidentally reuse the same
## hash inputs), rejecting candidates too close to the keepout zones or any
## already-placed item. Falls back to the last rolled spot on total failure
## (a rare, harmless overlap beats silently dropping the item).
func _roll_position(i: int, salt_base: int) -> Vector2:
	var candidate := Vector2.ZERO
	for attempt in range(MAX_PLACEMENT_TRIES):
		var rx := _rand01(i, salt_base + attempt * 2)
		var ry := _rand01(i, salt_base + attempt * 2 + 1)
		candidate = Vector2(
			lerpf(FLOOR_MIN.x, FLOOR_MAX.x, rx),
			lerpf(FLOOR_MIN.y, FLOOR_MAX.y, ry),
		)
		if _is_clear(candidate):
			_placed.append(candidate)
			return candidate
	_placed.append(candidate)
	return candidate

func _is_clear(pos: Vector2) -> bool:
	for k in KEEPOUT:
		if pos.distance_to(k["pos"]) < float(k["radius"]):
			return false
	for p in _placed:
		if pos.distance_to(p) < MIN_SPACING:
			return false
	return true

func _generate_trees() -> void:
	for i in TREE_COUNT:
		var def: Dictionary = _pick_weighted(TREE_SPECIES, _rand01(i, 1))
		_spawn_tree(i, def, _roll_position(i, 100))

## (12-02) The ground thins trees out of meadows / rock / marsh (ForestGround
## TREE_KEEP), so the woods get more trees UNDER the canopy instead — new ids
## after every older one (TREE_COUNT + j), only on leaf-litter ground.
const EXTRA_TREE_COUNT := 120

func _generate_extra_trees() -> void:
	ForestGround.ensure_built()
	for j in EXTRA_TREE_COUNT:
		var i: int = TREE_COUNT + j
		var def: Dictionary = _pick_weighted(TREE_SPECIES, _rand01(i, 1))
		var pos := Vector2.INF
		for attempt in 40:
			var c := Vector2(lerpf(FLOOR_MIN.x, FLOOR_MAX.x, _rand01(i, 100 + attempt * 2)),
					lerpf(FLOOR_MIN.y, FLOOR_MAX.y, _rand01(i, 101 + attempt * 2)))
			if ForestGround.ground_at(c, false) == ForestGround.G.LITTER and not ForestGround.is_special(c) \
					and not ForestGround.water_near(c, 70.0) and _is_clear(c):
				pos = c
				break
		if pos == Vector2.INF:
			continue
		_placed.append(pos)
		_spawn_tree(i, def, pos)

func _spawn_tree(i: int, def: Dictionary, pos: Vector2) -> void:
		var tree_script = load("res://scripts/forest/tree_node.gd")
		var tree := Area2D.new()
		var species: String = String(def["species"])
		tree.name = "%s%d" % [species, i]
		tree.position = pos
		tree.set_script(tree_script)
		tree.set("node_id", "%s_%d" % [species.to_lower(), i])
		tree.set("species_label", species)
		tree.set("yield_var", String(def["yield_var"]))
		tree.set("hits_to_fell", int(def["hits"]))
		tree.set("yield_per_hit", int(def["yield_per_hit"]))
		tree.set("fell_bonus_yield", int(def["fell_bonus"]))
		tree.set("regrow_days", int(def["regrow"]))
		tree.set("sweet_zone_width", float(def["sweet"]))
		_world.add_child(tree)
		_build_tree_visual(tree, species, i)

func _build_tree_visual(tree: Area2D, species: String, i: int = 0) -> void:
	var s := _add_tree_art(tree, species, i)

	var label := Label.new()
	label.name = "Label"
	label.offset_left = -40.0
	label.offset_top = -120.0 * s
	label.offset_right = 40.0
	label.offset_bottom = -120.0 * s + 16.0
	label.visible = false   # shown only when the player is close (see _update_forest_view)
	_near_labels.append(label)
	label.add_theme_color_override("font_color", Color(0.85, 0.9, 0.75))
	label.add_theme_font_size_override("font_size", 10)
	label.text = species
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tree.add_child(label)

	var col := CollisionShape2D.new()
	col.name = "Col"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(56, 56)
	col.shape = shape
	tree.add_child(col)

## Tree art (TreeArt) for a tree / rubber tree node. Returns its size jitter.
func _add_tree_art(tree: Node2D, species: String, i: int) -> float:
	var art := TreeArt.new()
	art.name = "Art"
	art.species = species
	art.size = 0.85 + _rand01(i, 7) * 0.35
	art.seed_i = i
	art.host = tree
	tree.add_child(art)
	_tree_arts.append(art)
	return art.size

# ── See-through trees + nearby labels ─────────────────────────────────────────
const VIEW_TICK := 0.1
const LABEL_NEAR := 150.0
var _tree_arts: Array = []
var _near_labels: Array = []
var _view_t: float = 0.0
var _base_speed: float = -1.0
var on_path: bool = false   # is the player on a trail / path right now (walks faster)

func _process(delta: float) -> void:
	_drive_zoom(delta)
	_place_hints()
	if _sketch_cue and is_instance_valid(_sketch_cue):
		_sketch_t += delta
		var ink := _sketch_cue.find_child("SketchInk", true, false)
		if ink:
			ink.queue_redraw()
		if _sketch_t > 2.6:
			_end_scenic_sketch()
	_view_t -= delta
	if _view_t > 0.0:
		return
	_view_t = VIEW_TICK
	_update_forest_view()

## Fade the canopy the player is behind / under, and show only nearby labels.
func _update_forest_view() -> void:
	var player := _world.get_node_or_null("Player") as Node2D
	if player == null:
		return
	var pp := player.global_position
	_apply_forest_zoom(player)
	_walk_the_ground(player, pp)
	var fm = get_node_or_null("/root/ForestMapState")
	if fm:
		fm.walk_reveal(pp)
	_check_lookout(pp)
	for a in _tree_arts:
		if is_instance_valid(a):
			a.update_state(pp)
	for l in _near_labels:
		if is_instance_valid(l):
			var host := (l as Label).get_parent() as Node2D
			l.visible = host != null and host.global_position.distance_to(pp) < LABEL_NEAR

## The forest's forage mix (user 11-26): herbs / yeast / potatoes, plus a patch
## of every wild fruit in FruitDB, weighted so SPRING has the most wild fruit.
## Built once in a fixed order → stable node ids (ForestState patches key on them).
static func forage_mix() -> Array:
	var out: Array = []
	for i in 3:
		out.append({"yield_var": "wild_herbs", "label": "Wild Herbs"})
		out.append({"yield_var": "potatoes", "label": "Potatoes", "amount": 15})
	for i in 2:
		out.append({"yield_var": "wild_yeast_culture", "label": "Wild Yeast Culture"})
	for k in FruitDB.forest_keys():
		var d: Dictionary = FruitDB.FRUITS[k]
		var w := 3 if FruitDB.SPRING in (d.seasons as Array) else 2
		for i in w:
			out.append({"yield_var": str(d.item), "label": str(d.label), "amount": int(FruitDB.full_lbs(k))})
	return out

func _generate_forage() -> void:
	var mix := forage_mix()
	# interleave so neighbouring ids aren't all one fruit
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	for i in range(mix.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = mix[i]; mix[i] = mix[j]; mix[j] = t
	for i in FORAGE_COUNT:
		var def: Dictionary = mix[i % mix.size()]
		_spawn_forage("Forage%d" % i, _roll_position(1000 + i, 200), def, i)
	# patches the forest grew (leave the last ¼ and they spread)
	var fs = get_node_or_null("/root/ForestState")
	if fs:
		for si in fs.sprouts.size():
			var sp: Dictionary = fs.sprouts[si]
			var fd: Dictionary = FruitDB.def(str(sp.fruit))
			if fd.is_empty():
				continue
			var at := Vector2(float(sp.x), float(sp.y)).clamp(FLOOR_MIN, FLOOR_MAX)
			_spawn_forage("Sprout%d" % si, at, {"yield_var": str(fd.item), "label": str(fd.label),
					"amount": int(FruitDB.full_lbs(str(sp.fruit)))}, 5000 + si)
	# wild volunteers of greenhouse fruit (user 11-27): dig them up before the frost
	var vk: Array = FruitDB.volunteer_keys()
	for vi in VOLUNTEER_COUNT:
		var vd: Dictionary = FruitDB.def(str(vk[vi % vk.size()]))
		_spawn_forage("Volunteer%d" % vi, _roll_position(3000 + vi, 200), {"yield_var": str(vd.item), "label": str(vd.label),
				"amount": 10, "volunteer": true}, 3000 + vi)

func _spawn_forage(nm: String, pos: Vector2, def: Dictionary, i: int) -> Area2D:
	var node := Area2D.new()
	node.name = nm
	node.position = pos
	node.set_script(load("res://scripts/forest/forage_node.gd"))
	node.set("yield_var", String(def["yield_var"]))
	node.set("display_name_label", String(def["label"]))
	node.set("patch_id", nm)
	node.set("volunteer", bool(def.get("volunteer", false)))
	node.z_index = GROUND_Z   # ground plants: the player walks in front of them
	if def.has("amount"):
		node.set("yield_amount", int(def["amount"]))
	_world.add_child(node)

	var visual := ColorRect.new()
	visual.name = "Visual"
	visual.offset_left = -14.0
	visual.offset_top = -14.0
	visual.offset_right = 14.0
	visual.offset_bottom = 14.0
	visual.color = Color(0, 0, 0, 0)   # the art below draws it; Visual just hides it while picked
	node.add_child(visual)
	var fart := Node2D.new()
	fart.set_script(load("res://scripts/forest/forage_art.gd"))
	fart.set("yield_var", String(def["yield_var"]))
	fart.set("seed_i", i)
	fart.position = Vector2(14, 14)
	visual.add_child(fart)

	var label := Label.new()
	label.name = "Label"
	label.offset_left = -80.0
	label.offset_top = -34.0
	label.offset_right = 80.0
	label.offset_bottom = -18.0
	label.visible = false
	_near_labels.append(label)
	label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.6))
	label.add_theme_font_size_override("font_size", 10)
	label.text = String(def["label"])
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.add_child(label)

	var col := CollisionShape2D.new()
	col.name = "Col"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(40, 40)
	col.shape = shape
	node.add_child(col)
	return node

func _generate_rubber() -> void:
	var rubber_script = load("res://scripts/forest/rubber_tree_node.gd")
	for i in RUBBER_COUNT:
		var pos := _roll_position(2000 + i, 300)
		var node := Area2D.new()
		node.name = "Rubber%d" % i
		node.position = pos
		node.set_script(rubber_script)
		node.set("node_id", "rubber_%d" % i)
		_world.add_child(node)

		var rs := _add_tree_art(node, "Rubber", 2000 + i)

		var label := Label.new()
		label.name = "Label"
		label.offset_left = -40.0
		label.offset_top = -120.0 * rs
		label.offset_right = 40.0
		label.offset_bottom = -120.0 * rs + 16.0
		label.visible = false
		_near_labels.append(label)
		label.add_theme_color_override("font_color", Color(0.85, 0.9, 0.75))
		label.add_theme_font_size_override("font_size", 10)
		label.text = "Rubber Tree"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		node.add_child(label)

		var col := CollisionShape2D.new()
		col.name = "Col"
		var shape := RectangleShape2D.new()
		shape.size = Vector2(56, 56)
		col.shape = shape
		node.add_child(col)

# ── The hidden still (MoonshineState) ─────────────────────────────────────────
# A fixed clearing in the far corner. Anything the generator happened to put in
# the clearing is removed AFTER generation, so every other tree keeps its
# position + node_id (felled/regrow state stays matched to the right tree).
func _place_still() -> void:
	var still_pos: Vector2 = Moonshine.STILL_POS
	for n in _world.get_children():
		if not (n is Node2D):
			continue
		var p := (n as Node2D).position
		var crowded: bool = p.distance_to(still_pos) < Moonshine.STILL_CLEAR_RADIUS
		for pp in Moonshine.PATCH_POSITIONS:
			if p.distance_to(pp) < Moonshine.PATCH_CLEAR_RADIUS:
				crowded = true
		# the valley's rock ring + the path line through its gap stay clear of trees
		if _is_generated(n):
			var sv = load("res://scripts/forest/still_valley.gd")
			if absf(p.distance_to(still_pos) - Moonshine.VALLEY_RADIUS) < Moonshine.VALLEY_ROCK_R + 45.0 or sv.in_mountain(p) or sv.in_pass(p) or load("res://scripts/forest/forest_mountains.gd").on_range(p):
				crowded = true
			var gp: Vector2 = Moonshine.valley_gap_pos()
			var out_dir := Vector2(cos(Moonshine.VALLEY_GAP_ANGLE), sin(Moonshine.VALLEY_GAP_ANGLE))
			if _dist_to_path(p, [gp - out_dir * 160.0, gp + out_dir * (sv.PASS_LENGTH - Moonshine.VALLEY_RADIUS + 80.0)]) < 75.0:
				crowded = true
		if crowded:
			n.queue_free()
	# hidden patches (off the books) tucked in the trees round the still
	for i in Moonshine.PATCH_POSITIONS.size():
		var hp := Area2D.new()
		hp.name = "HiddenPatch%d" % i
		hp.set_script(load("res://scripts/forest/hidden_patch.gd"))
		hp.set("patch_index", i)
		hp.position = Moonshine.PATCH_POSITIONS[i]
		_world.add_child(hp)
	var clearing := TextureRect.new()   # trodden earth, soft at the edge
	clearing.z_index = GROUND_Z
	clearing.name = "StillClearing"
	clearing.texture = HiddenTaproomSpot._earth()
	clearing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	clearing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clearing.modulate = Color(0.72, 0.76, 0.82, 0.85)
	clearing.size = Vector2(440, 330)
	clearing.position = still_pos - clearing.size * 0.5
	_world.add_child(clearing)
	var floor_node := _world.get_node_or_null("Floor")
	_world.move_child(clearing, floor_node.get_index() + 1 if floor_node else 0)   # just above the floor, under everything else
	var still := Area2D.new()
	still.name = "MoonshineStill"
	still.set_script(load("res://scripts/forest/moonshine_still.gd"))
	still.position = still_pos
	_world.add_child(still)
	var buyer := Area2D.new()
	buyer.name = "MoonshineBuyer"
	buyer.set_script(load("res://scripts/forest/moonshine_buyer.gd"))
	buyer.position = still_pos + Vector2(-120, 40)
	_world.add_child(buyer)
	# his drop-off, by the road out
	var stump := Area2D.new()
	stump.name = "MoonshineDrop"
	stump.set_script(load("res://scripts/forest/moonshine_drop.gd"))
	stump.position = Moonshine.DROP_POS
	_world.add_child(stump)
	# the cave's back exit (two-way door), hidden until the cave spring is found
	var back := Area2D.new()
	back.name = "CaveBackExit"
	back.set_script(load("res://scripts/forest/cave_back_exit.gd"))
	back.position = Moonshine.CAVE_EXIT_POS
	_world.add_child(back)
	# the OG's hatch down to the pantry (CarryState / PantryState) — lower loads
	# straight in from the valley; the cleared path makes this the quick route
	var hatch := Area2D.new()
	hatch.z_index = GROUND_Z
	hatch.name = "PantryHatch"
	hatch.set_script(load("res://scripts/forest/carrier_spot.gd"))
	hatch.set("mode", "hatch")
	hatch.position = Moonshine.CAVE_EXIT_POS + Vector2(-120, -20)
	_world.add_child(hatch)
	# (12-02) the mountain range west of the still — added first so the still's
	# hollow + its ravine draw over its east flank
	var range_node := Node2D.new()
	range_node.set_script(load("res://scripts/forest/forest_mountains.gd"))
	_world.add_child(range_node)
	_mountains = range_node
	# herbs + berries along the mountain trails
	var mtn_forage: Array = []
	for d in forage_mix():
		if String(d.get("yield_var", "")) in ["wild_herbs", "blackberries", "raspberries", "wild_berries", "huckleberries"]:
			mtn_forage.append(d)
	if mtn_forage.is_empty():
		mtn_forage = forage_mix().slice(0, 2)
	var spots: Array = [Vector2(960, 4600), Vector2(1250, 4500), Vector2(1080, 4640), Vector2(870, 5380), Vector2(910, 5520)]
	for si in spots.size():
		_spawn_forage("MountainForage%d" % si, spots[si] + Vector2(0, -2), mtn_forage[si % mtn_forage.size()], 7000 + si)
	# the rock-ringed valley: the only way in is the cave (or a cleared gap)
	var valley := Node2D.new()
	valley.set_script(load("res://scripts/forest/still_valley.gd"))
	_world.add_child(valley)

# ── Trails (TrailState) ───────────────────────────────────────────────────────
# Trails cross the forest toward the boroughs. Like the still clearing, anything
# the generator put on a trail / spot / spring is removed AFTER generation, so
# the other trees keep their node_ids.
const TRAIL_CLEAR := 72.0          # px each side of a trail's centre line
const FORAGE_TRAIL_CLEAR := 40.0   # forage patches are small — only clear them right off the trail
const TRAIL_SIDE_PATCH := 160.0   # a fruit patch this close to a trail is "trail-side"
const FUTURE_TRAIL_CLEAR := 44.0  # overgrown paths: just enough to read as a path
const GENERATED_SCRIPTS := ["tree_node.gd", "forage_node.gd", "rubber_tree_node.gd"]
const HIKER_COLORS := [Color(0.25, 0.45, 0.8), Color(0.8, 0.35, 0.25), Color(0.3, 0.6, 0.35),
		Color(0.85, 0.65, 0.2), Color(0.55, 0.35, 0.7)]
var _connectors: Node2D = null

static func _dist_to_path(p: Vector2, path: Array) -> float:
	var best := INF
	for i in path.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, path[i], path[i + 1])))
	return best

func _is_generated(n: Node) -> bool:
	var s = n.get_script()
	return s != null and str(s.resource_path).get_file() in GENERATED_SCRIPTS

func _build_trails() -> void:
	var floor_node := _world.get_node_or_null("Floor")
	var above_floor: int = floor_node.get_index() + 1 if floor_node else 0
	# clear the corridors
	var keep_clear: Array = []
	for t in Trails.TRAILS:
		keep_clear.append({"path": Trails.TRAILS[t].path, "r": TRAIL_CLEAR, "trees_only": true})
		keep_clear.append({"path": Trails.TRAILS[t].path, "r": FORAGE_TRAIL_CLEAR})
		keep_clear.append({"pos": Trails.TRAILS[t].trailhead, "r": 90.0})
	for f in Trails.FUTURE_TRAILS:
		keep_clear.append({"path": Trails.FUTURE_TRAILS[f].path, "r": FUTURE_TRAIL_CLEAR})
	keep_clear.append({"pos": Trails.CROSSROADS, "r": 110.0})
	for pl in FL.PLACES:
		keep_clear.append({"pos": FL.PLACES[pl].pos, "r": FL.PLACES[pl].r})
	for s in Trails.SPOTS:
		keep_clear.append({"pos": Trails.SPOTS[s].pos, "r": 95.0})
	for h in HiddenTaproomSpots.SPOTS:   # room for the ring of trees, the seats and a crowd
		keep_clear.append({"pos": HiddenTaproomSpots.SPOTS[h].pos, "r": HiddenTaproomSpots.SPOTS[h].conceal_r})
	for w in Trails.SPRINGS:
		keep_clear.append({"pos": Trails.SPRINGS[w].pos, "r": 80.0})
	for n in _world.get_children():
		if not (n is Node2D) or not _is_generated(n):
			continue
		var p := (n as Node2D).position
		for k in keep_clear:
			if k.get("trees_only", false) and str(n.get_script().resource_path).get_file() == "forage_node.gd":
				continue
			var d: float = _dist_to_path(p, k.path) if k.has("path") else p.distance_to(k.pos)
			if d < float(k.r):
				n.queue_free()
				break
	# fruit patches right by a trail: stripping them bare gets noticed (user 11-26)
	for n in _world.get_children():
		if n is ForageNode and not n.is_queued_for_deletion():
			for t in Trails.TRAILS:
				if _dist_to_path((n as Node2D).position, Trails.TRAILS[t].path) < TRAIL_SIDE_PATCH:
					n.near_trail = true
					break
	# overgrown paths toward the other boroughs (not open yet — the room is saved for them)
	for f in Trails.FUTURE_TRAILS:
		var fd: Dictionary = Trails.FUTURE_TRAILS[f]
		var fl := TrailArt.new()
		fl.z_index = GROUND_Z
		fl.name = "FutureTrail_%s" % f
		fl.points = Edge.past_the_edge(fd.path)
		fl.style = str(fd.get("style", "dirt"))
		fl.overgrown = true
		fl.seed_i = hash(f)
		_world.add_child(fl)
		_world.move_child(fl, above_floor)
		var fe := Label.new()
		fe.name = "FutureTrailEdge_%s" % f
		fe.text = str(fd.edge_label)
		fe.add_theme_font_size_override("font_size", 14)
		fe.add_theme_color_override("font_color", Color(0.6, 0.65, 0.48))
		var p0: Vector2 = fd.path[0]
		fe.position = p0 + Vector2(-260 if p0.x > 9000.0 else 20, 20 if p0.y < 200.0 else -46)
		_world.add_child(fe)
	var cross := Label.new()
	cross.name = "CrossroadsLabel"
	cross.text = "Crossroads — overgrown trails"
	cross.add_theme_font_size_override("font_size", 14)
	cross.add_theme_color_override("font_color", Color(0.65, 0.7, 0.5))
	cross.position = Trails.CROSSROADS + Vector2(-110, -70)
	_world.add_child(cross)
	# the trails themselves, just above the floor
	for t in Trails.TRAIL_ORDER:
		var td: Dictionary = Trails.TRAILS[t]
		var line := TrailArt.new()
		line.z_index = GROUND_Z
		line.name = "Trail_%s" % t
		line.points = Edge.past_the_edge(td.path)
		line.style = str(td.get("style", "dirt"))
		line.seed_i = hash(t)
		_world.add_child(line)
		_world.move_child(line, above_floor)
		var edge := Label.new()
		edge.name = "TrailEdge_%s" % t
		edge.text = str(td.edge_label)
		edge.add_theme_font_size_override("font_size", 16)
		edge.add_theme_color_override("font_color", Color(0.95, 0.9, 0.75))
		var end_pt: Vector2 = td.path[0] if str(td.edge_label).begins_with("←") else td.path[td.path.size() - 1]
		edge.position = end_pt + (Vector2(20, -48) if str(td.edge_label).begins_with("←") else Vector2(-190, -48))
		_world.add_child(edge)
		var sign := Area2D.new()
		sign.name = "Trailhead_%s" % t
		sign.set_script(load("res://scripts/forest/trailhead.gd"))
		sign.set("trail", t)
		sign.position = td.trailhead + Vector2(0, -40)
		_world.add_child(sign)
		# hikers (cosmetic): more on busy days
		var ts = get_node_or_null("/root/TrailState")
		var n_hikers: int = clampi(int(ts.hikers_today(t) / 4.0) if ts else 2, 1, 10)
		for i in n_hikers:
			var h := Node2D.new()
			h.name = "Hiker_%s_%d" % [t, i]
			h.set_script(load("res://scripts/forest/trail_hiker.gd"))
			h.set("path", td.path)
			h.set("color", HIKER_COLORS[i % HIKER_COLORS.size()])
			h.set("speed", 30.0 + 12.0 * float(i % 3))
			h.set("_seg", i % (td.path.size() - 1))
			h.set("_t", fmod(0.37 * i, 1.0))
			_world.add_child(h)
	for s in Trails.SPOTS:
		var st := Area2D.new()
		st.name = "TrailSpot_%s" % s
		st.set_script(load("res://scripts/forest/trail_stop.gd"))
		st.set("spot", s)
		st.position = Trails.SPOTS[s].pos
		_world.add_child(st)
	for w in Trails.SPRINGS:
		var sp := Area2D.new()
		sp.z_index = GROUND_Z
		sp.name = "Spring_%s" % w
		sp.set_script(load("res://scripts/forest/water_spring.gd"))
		sp.set("water", w)
		sp.position = Trails.SPRINGS[w].pos
		_world.add_child(sp)
	_make_wear_layer(above_floor)
	_build_chimney_caps()
	# connector paths from the forest exit to each connected trailhead
	_connectors = Node2D.new()
	_connectors.name = "ConnectorPaths"
	_world.add_child(_connectors)
	_world.move_child(_connectors, above_floor)
	var ts2 = get_node_or_null("/root/TrailState")
	if ts2:
		ts2.changed.connect(_refresh_connectors)

# ── Paths you built + the water pipes along them (path_router.gd, water_pipes.gd) ─────
const PathRouter := preload("res://scripts/forest/path_router.gd")
var _pipes: Node2D = null
var _paths_drawn := ""

func _lay_paths() -> void:
	PathRouter.world = _world
	PathRouter.forget()
	var fs = get_node_or_null("/root/ForestState")
	if fs and not fs.ground_changed.is_connected(PathRouter.forget):
		fs.ground_changed.connect(PathRouter.forget)
	var ts = get_node_or_null("/root/TrailState")
	if ts:
		ts.reroute_old_paths()
	_refresh_connectors()
	_pipes = load("res://scripts/forest/water_pipes.gd").new()
	_world.add_child(_pipes)
	_world.move_child(_pipes, _ground.get_index() + 1)   # over the footbridges, under the trees

func _refresh_connectors() -> void:
	if _connectors == null or not is_instance_valid(_connectors):
		return
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return
	var lines: Array = []
	var names: Array = []
	for b in ts.built_paths:
		lines.append(Array(Trails.unpack_points(b.pts)))
		names.append("Connector_%s" % b.to if str(b.kind) == "trail" else "Path_%d" % names.size())
	for t in Trails.TRAIL_ORDER:   # no way round was found for this one: the old straight line
		if bool(ts.connected.get(t, false)) and ts.trail_path(t).is_empty():
			lines.append(Trails.connector_points(t))
			names.append("Connector_%s" % t)
	if str(hash(lines)) == _paths_drawn:
		return
	_paths_drawn = str(hash(lines))
	for c in _connectors.get_children():
		_connectors.remove_child(c)
		c.queue_free()
	for i in lines.size():
		var line := TrailArt.new()
		line.z_index = GROUND_Z
		line.name = names[i]
		line.style = "gravel"
		line.points = lines[i]
		line.seed_i = i
		_connectors.add_child(line)

# ── Walk-worn tracks (TrailState) ─────────────────────────────────────────────
# Every step wears the ground (bent grass → trampled → dirt track); your speed
# depends on what's underfoot (trail / gravel fast, dirt a bit faster, mud slow);
# in the snow you leave footprints. T opens the track menu (gravel it, cover
# your tracks). A small hint shows when there's something to do underfoot.
var _wear_layer: WearLayer = null
var _last_walk_pos := Vector2.INF
var _last_print_pos := Vector2.INF
var _track_hint: Label = null

func _make_wear_layer(above_floor: int) -> void:
	_wear_layer = WearLayer.new()
	_wear_layer.name = "WearLayer"
	_world.add_child(_wear_layer)
	_world.move_child(_wear_layer, above_floor)   # under the trails, trees and everything else
	_track_hint = Label.new()
	_track_hint.name = "TrackHint"
	_track_hint.add_theme_font_size_override("font_size", 11)
	_track_hint.add_theme_color_override("font_color", Color(0.95, 0.9, 0.7))
	_track_hint.visible = false
	_world.add_child(_track_hint)

func _walk_the_ground(player: Node2D, pp: Vector2) -> void:
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		return
	if _last_walk_pos == Vector2.INF:
		_last_walk_pos = pp
		_last_print_pos = pp
	var moved := pp - _last_walk_pos
	if moved.length() > 6.0:
		var carrying: bool = player.get("speed_modifier") != null and float(player.get("speed_modifier")) < 1.0
		ts.walk(pp, moved.normalized(), carrying)
		if ForestGround.snowy_now() and pp.distance_to(_last_print_pos) > 28.0 \
				and (ForestGround.water_code(pp) == 0 or ForestGround.ice_at(pp)):
			ts.add_snow_print(pp, moved.normalized())
			_last_print_pos = pp
		_last_walk_pos = pp
	if player.get("speed") != null:
		if _base_speed < 0.0:
			_base_speed = float(player.get("speed"))
		var mult: float = ts.speed_mult_at(pp)
		on_path = mult >= Trails.PATH_SPEED_MULT
		player.set("speed", _base_speed * mult)
	if _track_hint:
		var st: int = ts.stage_at(pp)
		_track_hint.visible = st >= 3 and not ts.on_route(pp)
		_track_hint.text = "[T] gravel this track" if st == 3 else "[T] path"
		var gh: String = ForestGround.hint_at(pp)   # floods, fords, logs, banks, brambles
		if gh != "" and not _track_hint.visible:
			_track_hint.visible = true
			_track_hint.text = gh
		var pw: String = ts.pipe_near(pp) if not _track_hint.visible else ""
		if ts.path_marker != Vector2.INF:
			_track_hint.visible = true
			_track_hint.text = "[T] build the path to here"
		elif pw != "":
			_track_hint.visible = true
			_track_hint.text = "%s water, %s" % [Waters.water_name(pw), "flowing to the brewery" if ts.is_flowing(pw) else "pump not running"]
	_note_zone(pp)

## Walking into a new part of the forest says where you are (once it sticks).
var _zone_ticks: int = 0
func _note_zone(pp: Vector2) -> void:
	var z: String = ForestGround.zone_name(pp)
	if z == "" or z == _zone_shown:
		_zone_now = z
		_zone_ticks = 0
		return
	if z != _zone_now:
		_zone_now = z
		_zone_ticks = 0
		return
	_zone_ticks += 1
	if _zone_ticks >= 8:   # ~0.8 s inside it — no flicker on the wobbly edges
		_zone_shown = z
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast(z, 1.6)

# ── Forest camera: closer in (user 12-15) ────────────────────────────────────
# PlayerMover gives the forest player a plain Camera2D at zoom 1.0 (a frame or
# so after the scene loads); the forest pulls it in once it's there. Only this
# scene's camera — the brewery keeps main_scene.gd's own zoom. The lookouts and
# the hunting stand still pull back from (and return to) whatever this is.
const FOREST_ZOOM := 1.6
var _zoom_done := false

# Mouse wheel zooms out a little and back; pad D-pad down steps out, then wraps
# back in (D-pad up is the map here). Kept small on purpose: you see a bit more
# around you, but you still have to walk to find things — the lookouts are for the
# big view.
const FOREST_ZOOM_MIN := 1.2
const FOREST_ZOOM_STEP := 0.1    # per wheel notch
const PAD_ZOOM_STEP := 0.2       # per D-pad press
const VIEW_SETTLE := 1.3         # s the lookout / stand tween owns the camera after you leave
var _zoom_want: float = FOREST_ZOOM
var _view_wait: float = 0.0

func _zoom_by(step: float) -> void:
	_zoom_want = clampf(_zoom_want + step, FOREST_ZOOM_MIN, FOREST_ZOOM)

func _zoom_pad() -> void:
	if _zoom_want <= FOREST_ZOOM_MIN + 0.01:
		_zoom_want = FOREST_ZOOM
	else:
		_zoom_by(-PAD_ZOOM_STEP)

## Up on a lookout or the hunting stand, they own the camera.
func _high_view() -> bool:
	return (_life != null and _life._on_stand) or (_mountains != null and _mountains._at_lookout != "")

func _drive_zoom(delta: float) -> void:
	if not _zoom_done:
		return
	if _high_view():
		_view_wait = VIEW_SETTLE
		return
	_view_wait = maxf(_view_wait - delta, 0.0)
	var pm = get_node_or_null("/root/PlayerMover")
	var cam: Camera2D = pm.camera if pm and is_instance_valid(pm.camera) else null
	if cam == null or _view_wait > 0.0 or is_equal_approx(cam.zoom.x, _zoom_want):
		return
	var z: float = lerpf(cam.zoom.x, _zoom_want, 1.0 - exp(-10.0 * delta))
	if absf(z - _zoom_want) < 0.002:
		z = _zoom_want
	cam.zoom = Vector2(z, z)

# ── Smooth walking ───────────────────────────────────────────────────────────
# The player moves on physics ticks (60 a second) while the camera glides every
# drawn frame, and the project snaps everything to whole pixels. Zoomed in, that
# made the brewer shake against the ground with every step. In the forest the
# player + their camera are drawn in between physics ticks, with no snapping.
# Everything else moves itself every frame, so it stays out of the interpolation.
var _was_snap := false
var _was_interp := false
var _was_root_mode: int = Node.PHYSICS_INTERPOLATION_MODE_INHERIT

func _smooth_motion(on: bool) -> void:
	var tree := get_tree()
	var vp := tree.root
	if on:
		_was_snap = vp.snap_2d_transforms_to_pixel
		_was_interp = tree.physics_interpolation
		_was_root_mode = vp.physics_interpolation_mode
		vp.snap_2d_transforms_to_pixel = false
		vp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		tree.physics_interpolation = true
		var player := _world.get_node_or_null("Player") as Node2D
		if player:
			player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	else:
		vp.snap_2d_transforms_to_pixel = _was_snap
		vp.physics_interpolation_mode = _was_root_mode as Node.PhysicsInterpolationMode
		tree.physics_interpolation = _was_interp

func _exit_tree() -> void:
	_smooth_motion(false)

var _tick_from := Vector2.INF   # where the player was on the last two physics ticks
var _tick_to := Vector2.INF

func _physics_process(_delta: float) -> void:
	var player := _world.get_node_or_null("Player") as Node2D
	if player == null:
		return
	var p := player.global_position
	_tick_from = _tick_to if _tick_to != Vector2.INF and _tick_to.distance_to(p) < 60.0 else p
	_tick_to = p

## The hints under / over the player follow them every frame, not on the view tick.
func _place_hints() -> void:
	var player := _world.get_node_or_null("Player") as Node2D
	if player == null:
		return
	var now := player.global_position
	var at := now
	if _tick_to != Vector2.INF and _tick_to.distance_to(now) < 60.0:   # (not across a jump)
		at = _tick_from.lerp(_tick_to, Engine.get_physics_interpolation_fraction())
	if _track_hint:
		_track_hint.position = at + Vector2(-50, 34)
	if _map_hint:
		_map_hint.position = at + Vector2(-90, -78)

func _apply_forest_zoom(player: Node2D) -> void:
	if _zoom_done:
		return
	for c in player.get_children():
		if c is Camera2D:
			(c as Camera2D).zoom = Vector2(FOREST_ZOOM, FOREST_ZOOM)
			_zoom_done = true
			return

# ── Lookouts + your drawn map (ForestMapState, 12-15 / Phase 2C) ─────────────
# [M] / pad D-pad ▲ opens the map anywhere in the forest. Up on a lookout /
# high ground (scenic view) you sketch what you can see — the higher, the
# further — with a map-drawing cue as newly charted trails and water ink in.
# Walking puts the ground right around you on it as well (walk_reveal).
var _lookout: Dictionary = {}
var _map_hint: Label = null
var _sketch_cue: CanvasLayer = null
var _sketch_t: float = 0.0

func scenic_view_active() -> bool:
	return not _lookout.is_empty()

func _check_lookout(pp: Vector2) -> void:
	var l: Dictionary = ForestMap.height_at(pp)
	var id: String = str(l.get("id", ""))
	var was: String = str(_lookout.get("id", ""))
	_lookout = l
	if id != "":
		var st = get_node_or_null("/root/ForestMapState")
		if st:
			var n: int = 0
			if id != was or id == "range":
				n = st.scenic_sketch(l, pp) if st.has_method("scenic_sketch") else st.reveal_from(l, pp)
			else:
				n = st.reveal_from(l, pp)
			if id != was:
				_begin_scenic_sketch(l, n)
				var gm = get_node_or_null("/root/GameManager")
				if gm and gm.has_method("show_toast"):
					gm.show_toast(("You sketch the view from %s into your map." if n > 0 else "%s — it's already in your map.") % str(l.name), 2.6)
	elif was != "":
		_end_scenic_sketch()
	if _map_hint == null:
		_map_hint = Label.new()
		_map_hint.name = "MapHint"
		_map_hint.z_index = 5
		_map_hint.add_theme_font_size_override("font_size", 11)
		_map_hint.add_theme_color_override("font_color", Color(1.0, 0.92, 0.65))
		_map_hint.add_theme_color_override("font_outline_color", Color(0.1, 0.08, 0.05))
		_map_hint.add_theme_constant_override("outline_size", 4)
		_map_hint.set_meta("pad_prompts", {"[M]": "[D-pad ▲]"})
		_world.add_child(_map_hint)
	_map_hint.visible = true
	if id != "":
		_map_hint.text = "[M] Your map — drawn from %s" % ("up here" if id == "range" else str(l.name))
	else:
		_map_hint.text = "[M] Your map"
	_place_hints()

func lookout_here() -> Dictionary:
	return _lookout

func open_map() -> ForestMapView:
	var player := _world.get_node_or_null("Player") as Node2D
	if player == null:
		return null
	if get_tree().current_scene and get_tree().current_scene.find_child("ForestMapView", false, false) != null:
		return null
	var look: Dictionary = _lookout.duplicate() if not _lookout.is_empty() else {
		"id": "floor", "name": "the forest floor", "height": 0, "scenic": false,
	}
	if not look.has("scenic"):
		look["scenic"] = scenic_view_active()
	return ForestMapView.open(_world, player.global_position, look)

func _unhandled_input(event: InputEvent) -> void:
	var wheel: int = 0
	if event is InputEventMouseButton and event.pressed:
		wheel = int(event.button_index == MOUSE_BUTTON_WHEEL_UP) - int(event.button_index == MOUSE_BUTTON_WHEEL_DOWN)
	var pad_zoom: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_DPAD_DOWN
	if wheel != 0 or pad_zoom:
		if get_tree().paused or get_viewport().gui_get_focus_owner() != null or _high_view():
			return
		if pad_zoom:
			_zoom_pad()
		else:
			_zoom_by(FOREST_ZOOM_STEP * wheel)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("forest_map"):
		var ms = get_node_or_null("/root/MenuStack")
		if ms and ms.is_open():
			return
		open_map()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("track_menu"):
		var player := _world.get_node_or_null("Player") as Node2D
		if player == null or get_tree().current_scene.find_child("TrackMenu", false, false) != null:
			return
		var m := TrackMenu.new()
		m.name = "TrackMenu"
		m.pos = player.global_position
		get_tree().current_scene.add_child(m)
		get_viewport().set_input_as_handled()

func _begin_scenic_sketch(l: Dictionary, new_cells: int) -> void:
	if _sketch_cue and is_instance_valid(_sketch_cue):
		_sketch_cue.queue_free()
	_sketch_cue = null
	_sketch_t = 0.0
	_sketch_cue = CanvasLayer.new()
	_sketch_cue.name = "ScenicSketchCue"
	_sketch_cue.layer = 40
	var paper := ColorRect.new()
	paper.name = "SketchPaper"
	paper.color = Color(0.93, 0.87, 0.71, 0.88)
	paper.anchor_left = 1.0
	paper.anchor_right = 1.0
	paper.offset_left = -210
	paper.offset_right = -16
	paper.offset_top = 16
	paper.offset_bottom = 118
	_sketch_cue.add_child(paper)
	var ink := Node2D.new()
	ink.name = "SketchInk"
	paper.add_child(ink)
	ink.draw.connect(func():
		var p := clampf(_sketch_t / 2.0, 0.0, 1.0)
		ink.draw_line(Vector2(12, 78), Vector2(12 + 150.0 * p, 70 - 8.0 * p), Color(0.27, 0.19, 0.11, 0.85), 1.6)
		ink.draw_line(Vector2(18, 88), Vector2(18 + 120.0 * p, 92), Color(0.2, 0.42, 0.68, 0.8), 1.8)
		var pencil := Vector2(12 + 150.0 * p, 70 - 8.0 * p)
		ink.draw_line(pencil, pencil + Vector2(14, -8), Color(0.85, 0.7, 0.28), 2.4)
	)
	var cap := Label.new()
	cap.name = "SketchCaption"
	cap.text = "Sketching %s…" % str(l.get("name", "the view"))
	cap.position = Vector2(10, 8)
	cap.add_theme_font_size_override("font_size", 12)
	cap.add_theme_color_override("font_color", Color(0.27, 0.19, 0.11))
	paper.add_child(cap)
	var note := Label.new()
	note.text = ("%d new patches inked" % new_cells) if new_cells > 0 else "already on your map"
	note.position = Vector2(10, 28)
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.35, 0.26, 0.16))
	paper.add_child(note)
	add_child(_sketch_cue)
	set_process(true)

func _end_scenic_sketch() -> void:
	if _sketch_cue and is_instance_valid(_sketch_cue):
		_sketch_cue.queue_free()
	_sketch_cue = null
	var st = get_node_or_null("/root/ForestMapState")
	if st and st.has_method("end_scenic_sketch"):
		st.end_scenic_sketch()

func scenic_map_update_hook() -> Dictionary:
	## Test / UI hook: scenic view is updating the hand-drawn map.
	var st = get_node_or_null("/root/ForestMapState")
	return {
		"scenic": scenic_view_active(),
		"sketching": _sketch_cue != null and is_instance_valid(_sketch_cue),
		"new_cells": (st.last_new_cells.size() if st and st.get("last_new_cells") != null else 0),
	}

func _spawn_hidden_taprooms() -> void:
	for id in HiddenTaproomSpots.ids():
		var spot := HiddenTaproomSpot.new()
		spot.setup(str(id))
		_world.add_child(spot)

# ── Cave chimney caps (CaveCellarState) ──────────────────────────────────────
# A chimney bored up from the cave cellar pokes out of the forest floor above
# it: a rusty pipe cap among a few rocks. Near a trail someone notices it.
var _chimney_caps: Node2D = null

func _build_chimney_caps() -> void:
	_chimney_caps = Node2D.new()
	_chimney_caps.name = "ChimneyCaps"
	_world.add_child(_chimney_caps)
	_chimney_caps.draw.connect(_draw_chimney_caps)
	var cc = get_node_or_null("/root/CaveCellarState")
	if cc:
		cc.changed.connect(_chimney_caps.queue_redraw)

func _draw_chimney_caps() -> void:
	var cc = get_node_or_null("/root/CaveCellarState")
	if cc == null:
		return
	for k in cc.chimneys:
		var p: Vector2 = CaveAging.surface_pos(CaveAging.unkey(str(k)))
		for o in [Vector2(-16, 8), Vector2(14, 10), Vector2(-4, 16)]:
			_chimney_caps.draw_circle(p + o, 7.0, Color(0.42, 0.4, 0.37))
		_chimney_caps.draw_rect(Rect2(p + Vector2(-6, -22), Vector2(12, 26)), Color(0.48, 0.32, 0.22))   # rusty pipe
		_chimney_caps.draw_rect(Rect2(p + Vector2(-11, -28), Vector2(22, 7)), Color(0.38, 0.26, 0.18))   # cap
