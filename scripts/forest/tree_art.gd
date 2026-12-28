# tree_art.gd — top-down art for a forest tree (Oak / Cherry / Cork / Rubber),
# drawn in code: a soft shadow, the trunk, and a layered canopy lit from the
# top-left. Birch, Pine, Willow and Giant are never cut: they ring the secret taprooms
# (HiddenTaproomSpots) and fill out the woods (forest_scenery.gd). The CANOPY is its own child node so it alone can fade out when the
# player walks behind / under it (forest_scene_controller drives update_state;
# the whole tree fades, trunk included) —
# you can see yourself, and whatever's hidden back there, through the leaves.
# A felled tree (TreeNode._is_stump) draws as a ringed stump with no canopy.
class_name TreeArt
extends Node2D

const FADED_ALPHA := 0.32
const FADE_SPEED := 6.0

var species: String = "Oak"
## Per-tree size jitter (set by the generator) × the tree's life stage (step 2:
## young trees are small, old ones big; a sapling has its own sprite).
var _base_size: float = 1.0
var size: float:
	get:
		return _base_size * _stage_scale()
	set(v):
		_base_size = v
const STAGE_SCALE := [0.45, 0.66, 1.0, 1.3]
const SAPLING_DRAW := 1.8        # the sapling sprite is small: draw it waist-high next to the player

## The host tree's life stage (ForestState.Stage), -1 = no stages (rubber trees).
func host_stage() -> int:
	if host == null or not is_instance_valid(host):
		return -1
	var st = host.get("stage")
	return int(st) if st != null else -1

func _stage_scale() -> float:
	var st := host_stage()
	return 1.0 if st < 0 else float(STAGE_SCALE[st])

func _host_dug() -> bool:
	return host != null and is_instance_valid(host) and host.has_method("is_dug") and bool(host.is_dug())

## TreeNode: the tree grew into its next stage / a stump sprouted / got dug.
func on_stage_changed() -> void:
	_pick_art()
	queue_redraw()
	if _canopy:
		_canopy.queue_redraw()
var seed_i: int = 0                   # per-tree shape jitter
var host: Node = null                 # the TreeNode / RubberTreeNode this belongs to

var _canopy: Node2D
var _stump: bool = false
var _faded: bool = false
var _alpha: float = 1.0

const PALETTE := {
	"Oak":    {"leaf": Color(0.15, 0.36, 0.12), "hi": Color(0.26, 0.52, 0.18), "trunk": Color(0.36, 0.24, 0.13)},
	"Cherry": {"leaf": Color(0.22, 0.42, 0.17), "hi": Color(0.36, 0.58, 0.24), "trunk": Color(0.42, 0.22, 0.17)},
	"Cork":   {"leaf": Color(0.30, 0.38, 0.18), "hi": Color(0.44, 0.52, 0.27), "trunk": Color(0.62, 0.50, 0.34)},
	"Rubber": {"leaf": Color(0.07, 0.27, 0.14), "hi": Color(0.16, 0.42, 0.24), "trunk": Color(0.44, 0.38, 0.30)},
}

# ── Blender-baked trees (art work/forest trees 3d/build_forest_trees.py, 12-02) ──
# Packaging-line house look; each tree = a trunk sprite (with the whole tree's ground
# shadow) + a crown sprite on the same canvas, so the crown can fade / change by season:
#   summer leaves · fall colour (oak, cherry) · spring blossom (cherry) · winter: oak and
#   cherry stand bare (their _bare trunk). 3 variants per species; stump_<sp> when felled.
const ART_DIR := "res://assets/forest/trees/"
const VARIANTS := 3
static var _meta: Dictionary = {}
static var _tex: Dictionary = {}
static var _tried := false

static func art_load() -> void:
	if _tried:
		return
	_tried = true
	var f := FileAccess.open(ART_DIR + "forest_trees_meta.json", FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		return
	for k in d:
		if typeof(d[k]) != TYPE_DICTIONARY:
			continue
		_meta[str(k)] = d[k]
		var path: String = ART_DIR + str(k) + ".png"
		if (d[k] as Dictionary).has("w") and ResourceLoader.exists(path):
			var t = load(path)
			if t is Texture2D:
				_tex[str(k)] = t

var _key: String = ""          # "tree_oak_1" (empty → code-drawn)
var _crown: String = ""        # which crown sprite this season ("" = none: bare)
var _trunk: String = ""

func _season_now() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.current_season) if tm and tm.get("current_season") != null else 2

const TURNS := ["oak", "cherry", "willow", "birch", "giant"]   # colours in fall, bare in winter

## The sprites for a tree this season: [key, trunk, crown] (crown "" = bare), [] = no art.
static func art_for(p_species: String, seed_n: int, se: int) -> Array:
	art_load()
	var sp := p_species.to_lower()
	var k := "tree_%s_%d" % [sp, absi(seed_n) % VARIANTS]
	if not _tex.has(k + "_trunk"):
		k = "tree_%s_0" % sp   # the giant has the one
	if not (_tex.has(k + "_trunk") and _tex.has(k + "_leaves")):
		return []
	if sp in TURNS:
		if se == 0 and _tex.has(k + "_bare"):
			return [k, k + "_bare", ""]
		if se == 3 and _tex.has(k + "_fall"):
			return [k, k + "_trunk", k + "_fall"]
		if se == 1 and _tex.has(k + "_bloom"):
			return [k, k + "_trunk", k + "_bloom"]
	return [k, k + "_trunk", k + "_leaves"]

## Draw baked sprite `key` on `ci` with its ground point at `at`.
static func draw_key(ci: CanvasItem, key: String, at: Vector2, s: float, mod: Color = Color.WHITE) -> void:
	var t: Texture2D = _tex.get(key)
	if t == null:
		return
	var m: Dictionary = _meta[key]
	var an: Array = m.anchor
	ci.draw_texture_rect(t, Rect2(at - Vector2(float(an[0]), float(an[1])) * 0.5 * s, Vector2(float(m.w), float(m.h)) * 0.5 * s), false, mod)

func _pick_art() -> void:
	var se := _season_now()
	var a := art_for(species, seed_i, se)
	if a.is_empty():
		return
	_key = a[0]
	_trunk = a[1]
	_crown = a[2]
	var sp := species.to_lower()
	var turns: bool = sp in TURNS
	_sapling = ""
	var sk := "sapling_" + sp
	if _tex.has(sk):
		_sapling = sk
		if turns and se == 0 and _tex.has(sk + "_bare"):
			_sapling = sk + "_bare"
		elif turns and se == 3 and _tex.has(sk + "_fall"):
			_sapling = sk + "_fall"

var _sapling: String = ""

func _is_sapling() -> bool:
	return not _stump and host_stage() == 0 and _sapling != ""

## Draw baked sprite `key` with its ground point at the node origin (s = scale,
## default the stage-scaled size).
func _sprite(target: CanvasItem, key: String, s: float = -1.0) -> void:
	draw_key(target, key, Vector2.ZERO, size if s < 0.0 else s)

func _ready() -> void:
	_pick_art()
	_canopy = Node2D.new()
	_canopy.name = "Canopy"
	add_child(_canopy)
	_canopy.draw.connect(_draw_canopy)
	_stump = _host_is_stump()
	_canopy.visible = not _stump

## Canopy centre in this node's space (for the fade test).
func canopy_center() -> Vector2:
	if _is_sapling():
		return Vector2(0, -28.0 * _base_size)
	if _key != "" and _meta.has(_key):
		var c: Array = _meta[_key].canopy
		return Vector2(float(c[0]), float(c[1])) * size
	return Vector2(0, -64.0 * size)

func canopy_radius() -> float:
	if _is_sapling():
		return 16.0 * _base_size
	if _key != "" and _meta.has(_key):
		return float(_meta[_key].canopy[2]) * size
	return (44.0 if species != "Cork" else 38.0) * size

func _host_is_stump() -> bool:
	return host != null and is_instance_valid(host) and host.has_method("_is_stump") and bool(host._is_stump())

## Called by the forest controller a few times a second.
func update_state(player_pos: Vector2) -> void:
	var st := _host_is_stump()
	if st != _stump:
		_stump = st
		_canopy.visible = not st
		queue_redraw()
	var c := global_position + canopy_center()
	var r := canopy_radius() + 14.0
	# behind / under the leaves: inside the canopy circle, or tucked in above the trunk
	_faded = not _stump and (player_pos.distance_to(c) < r
			or (absf(player_pos.x - global_position.x) < 30.0 * size and player_pos.y < global_position.y - 8.0 and player_pos.y > c.y - r))
	set_process(not is_equal_approx(_alpha, FADED_ALPHA if _faded else 1.0))   # only while fading

func is_faded() -> bool:
	return _faded

func _process(delta: float) -> void:
	var target := FADED_ALPHA if _faded else 1.0
	if not is_equal_approx(_alpha, target):
		_alpha = move_toward(_alpha, target, FADE_SPEED * delta)
		modulate.a = _alpha   # whole tree, so the trunk doesn't cover the player either
	else:
		set_process(false)

func _rand(k: int) -> float:
	return float(abs(hash([seed_i, k])) % 1000) / 1000.0

func _ellipse(center: Vector2, rx: float, ry: float, col: Color, target: CanvasItem = null) -> void:
	var pts := PackedVector2Array()
	for i in 20:
		var a := TAU * i / 20.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	(target if target else self).draw_colored_polygon(pts, col)

func _draw() -> void:
	if _stump and _host_dug():
		return   # dug out: just ground
	if _is_sapling():
		_sprite(self, _sapling, _base_size * SAPLING_DRAW)
		return
	if _key != "":
		var stump_key := "stump_" + species.to_lower()
		if _stump and _tex.has(stump_key):
			_sprite(self, stump_key)
			return
		if not _stump:
			_sprite(self, _trunk)
			return
	var p: Dictionary = PALETTE.get(species, PALETTE["Oak"])
	var s := size
	_ellipse(Vector2(4 * s, 4 * s), 36.0 * s, 13.0 * s, Color(0, 0, 0, 0.28))   # shadow
	var tw := (16.0 if species == "Cork" else 11.0) * s
	if _stump:
		_ellipse(Vector2(0, -4 * s), tw * 1.1, tw * 0.6, (p.trunk as Color).darkened(0.25))
		_ellipse(Vector2(0, -6 * s), tw * 0.95, tw * 0.5, Color(0.72, 0.58, 0.38))
		_ellipse(Vector2(0, -6 * s), tw * 0.55, tw * 0.28, Color(0.6, 0.46, 0.28))
		_ellipse(Vector2(0, -6 * s), tw * 0.2, tw * 0.1, Color(0.48, 0.35, 0.2))
		return
	var trunk: Color = p.trunk
	draw_rect(Rect2(-tw * 0.5, -44.0 * s, tw, 44.0 * s), trunk)
	draw_rect(Rect2(-tw * 0.5, -44.0 * s, tw * 0.35, 44.0 * s), trunk.lightened(0.15))   # lit side
	if species == "Cork":
		for k in 4:
			var y := -8.0 * s - k * 9.0 * s
			draw_line(Vector2(-tw * 0.4, y), Vector2(tw * 0.3, y - 4 * s), trunk.darkened(0.4), 1.5)
	elif species == "Rubber":
		draw_line(Vector2(-tw * 0.5, -20 * s), Vector2(tw * 0.5, -26 * s), Color(0.9, 0.88, 0.8), 1.5)   # tap cut
		draw_rect(Rect2(tw * 0.5, -24 * s, 7 * s, 8 * s), Color(0.6, 0.62, 0.65))                         # cup

func _draw_canopy() -> void:
	if _is_sapling():
		return
	if _key != "":
		if _crown != "":
			_sprite(_canopy, _crown)
		return
	var p: Dictionary = PALETTE.get(species, PALETTE["Oak"])
	var s := size
	var c := canopy_center()
	var leaf: Color = p.leaf
	var hi: Color = p.hi
	var r := canopy_radius()
	if species == "Rubber":
		# glossy long leaves in a rosette
		for k in 9:
			var a := TAU * k / 9.0 + _rand(1)
			var d := Vector2.from_angle(a) * r * 0.55
			_ellipse(c + d, r * 0.42, r * 0.2, leaf, _canopy)
		_ellipse(c, r * 0.45, r * 0.4, leaf.lightened(0.05), _canopy)
		for k in 5:
			var a2 := TAU * k / 5.0 + 0.4
			_ellipse(c + Vector2.from_angle(a2) * r * 0.35 + Vector2(-4, -4) * s, r * 0.22, r * 0.1, hi, _canopy)
		return
	# a ring of overlapping puffs + a full middle, dark under-layer first
	var puffs := 7 if species == "Oak" else 6
	_canopy.draw_circle(c + Vector2(3, 5) * s, r * 0.95, leaf.darkened(0.35))
	for k in puffs:
		var a := TAU * k / puffs + _rand(2) * 0.6
		var off := Vector2.from_angle(a) * r * (0.48 + _rand(10 + k) * 0.12)
		_canopy.draw_circle(c + off, r * (0.48 + _rand(20 + k) * 0.1), leaf)
	_canopy.draw_circle(c, r * 0.62, leaf)
	# highlights toward the top-left light
	for k in 4:
		var a := PI * 1.15 + k * 0.38
		_canopy.draw_circle(c + Vector2.from_angle(a) * r * 0.36, r * 0.22, hi)
	_canopy.draw_circle(c + Vector2(-r * 0.18, -r * 0.24), r * 0.16, hi.lightened(0.12))
	if species == "Cherry":
		for k in 9:
			var a := TAU * _rand(30 + k)
			var d := Vector2.from_angle(a) * r * (0.25 + _rand(40 + k) * 0.6)
			_canopy.draw_circle(c + d, 3.0 * s, Color(0.72, 0.08, 0.16))
	elif species == "Cork":
		for k in 6:
			var a := TAU * _rand(50 + k)
			_canopy.draw_circle(c + Vector2.from_angle(a) * r * 0.55, r * 0.12, leaf.darkened(0.25))   # gappy, sparse look
