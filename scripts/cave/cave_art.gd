# cave_art.gd — how the cave looks. Two jobs:
#   1. The ground: one picture over the whole floor (cave_ground.gdshader), told
#      what each 64 px square is with set_kind(). The TileMapLayer under it still
#      does the walls' collision; it just isn't drawn any more.
#   2. sprite() / put(): the rendered props (ladders, lanterns, the lift …), each
#      already lined up with the square it stands on.
# Art: tools/blender/build_cave_ground.py + build_cave_props.py → assets/cave/.
# Nothing here changes how the cave plays.
class_name CaveArt
extends Node2D

## What a square is. The number is its layer in TILES; below K_FLOOR is rock.
enum { K_SOFT, K_MEDIUM, K_HARD, K_SOLID, K_TOUGH, K_RUBBLE, K_MUD_WET, K_MUD_DRY,
		K_FLOOR, K_CAVERN, K_WORN, K_BED, K_WATER }
const TILES: Array = ["rock_soft", "rock_medium", "rock_hard", "rock_solid", "rock_tough", "rubble", "mud_wet", "mud_dry",
		"floor", "floor_cavern", "floor_worn", "bed_dry", "water"]
const GROUND_DIR := "res://assets/cave/ground/"
const PROP_DIR := "res://assets/cave/props/"
const CELL := 64.0
const PAD := 14             # squares of solid mountain drawn past the floor's edge (more than half a screen)
const SCALE := 0.5          # props are rendered at twice their size in the game

## How far above the middle of its square a prop's picture sits, in px (the camera
## it was rendered with leans back, so tall things reach up the screen).
const LIFT: Dictionary = {
	"ladder_down": 13.0, "ladder_up": 13.0, "ladder_both": 13.0, "lantern": 15.0, "lift": 22.0, "camp": 7.0,
	"stalagmite_0": 14.0, "stalagmite_1": 14.0, "stalagmite_2": 14.0, "mushroom_0": 4.0, "mushroom_1": 4.0,
	"cellar": 3.0, "waterfall": 11.0, "icefall": 11.0, "pantry_door": 22.0, "back_exit": 25.0,
}

## Which of the four ore pictures a mineral uses (tinted by its own colour).
const ORE_SHAPES: Dictionary = {
	"quartz": "crystal", "quartz_crystal": "crystal", "azurite": "crystal", "malachite": "crystal", "lithium_ore": "crystal",
	"limestone": "lump", "clay": "lump", "gravel": "lump", "large_stone": "lump", "pebbles": "lump", "ochre": "lump",
	"graphite": "lump", "bat_guano": "lump",
	"saltpeter": "salt", "rock_salt": "salt", "gypsum": "salt", "baking_soda": "salt", "calcium_chloride": "salt",
}
const ORE_SIZE := Vector2(42, 42)

static var _props: Dictionary = {}
static var _tile_arrays: Dictionary = {}
static var _noise: Texture2D = null
static var _glow: GradientTexture2D = null

var _map: Image = null
var _map_tex: ImageTexture = null
var _origin := Vector2i.ZERO     # the square at the map's first pixel
var _dirty := false
var _mat: ShaderMaterial = null

# ─── the ground ───────────────────────────────────────────────────────────────
static func _tiles(names: Array) -> Texture2DArray:
	if not _tile_arrays.has(names):
		var imgs: Array[Image] = []
		for n in names:
			var img: Image = (load(GROUND_DIR + n + ".png") as Texture2D).get_image()
			if img.is_compressed():
				img.decompress()
			img.convert(Image.FORMAT_RGBA8)
			img.generate_mipmaps()
			imgs.append(img)
		var arr := Texture2DArray.new()
		arr.create_from_images(imgs)
		_tile_arrays[names] = arr
	return _tile_arrays[names]

static func _noise_texture() -> Texture2D:
	if _noise == null:
		var fn := FastNoiseLite.new()
		fn.seed = 7
		fn.frequency = 0.03
		fn.fractal_octaves = 3
		_noise = ImageTexture.create_from_image(fn.get_seamless_image(256, 256))
	return _noise

## The ground shader with a set of tiles: one name per kind, in order.
static func ground_material(names: Array) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/cave/cave_ground.gdshader")
	m.set_shader_parameter("tiles", _tiles(names))
	m.set_shader_parameter("noise_tex", _noise_texture())
	return m

func _init() -> void:
	name = "CaveGround"
	_mat = ground_material(TILES)
	material = _mat

## Start a floor: `cells` is its rectangle in screen squares (u,v), all solid until set_kind().
func begin(cells: Rect2i, grid_origin: Vector2) -> void:
	var r := cells.grow(PAD)
	_origin = r.position
	_map = Image.create(r.size.x, r.size.y, false, Image.FORMAT_L8)
	_map.fill(Color8(K_SOLID, K_SOLID, K_SOLID))
	_map_tex = ImageTexture.create_from_image(_map)
	position = grid_origin + Vector2(r.position) * CELL
	_mat.set_shader_parameter("kind_map", _map_tex)
	_mat.set_shader_parameter("map_origin", Vector2(_origin))
	_mat.set_shader_parameter("grid_origin", grid_origin)
	queue_redraw()

func set_kind(uv: Vector2i, kind: int) -> void:
	var p := uv - _origin
	if _map == null or not Rect2i(Vector2i.ZERO, _map.get_size()).has_point(p):
		return
	_map.set_pixelv(p, Color8(kind, kind, kind))
	if not _dirty:   # sent to the screen once, however many squares changed (also while paused)
		_dirty = true
		_send_map.call_deferred()

func kind_at(uv: Vector2i) -> int:
	var p := uv - _origin
	if _map == null or not Rect2i(Vector2i.ZERO, _map.get_size()).has_point(p):
		return K_SOLID
	return _map.get_pixelv(p).r8

## The band's colour, and whether embers glow in the cracks (the Hot Vents).
func set_band(tint: Color, hot: bool) -> void:
	_mat.set_shader_parameter("tint", tint)
	_mat.set_shader_parameter("heat", 1.0 if hot else 0.0)

func _send_map() -> void:
	_dirty = false
	_map_tex.update(_map)

func _draw() -> void:
	if _map:
		draw_rect(Rect2(Vector2.ZERO, Vector2(_map.get_size()) * CELL), Color.WHITE)

# ─── props ────────────────────────────────────────────────────────────────────
static func tex(prop: String) -> Texture2D:
	if not _props.has(prop):
		_props[prop] = load(PROP_DIR + prop + ".png")
	return _props[prop]

## A prop as a node, standing on the point it's placed at.
static func sprite(prop: String, size := 1.0) -> Sprite2D:
	var s := Sprite2D.new()
	s.name = prop.to_pascal_case()
	s.texture = tex(prop)
	s.scale = Vector2.ONE * SCALE * size
	s.offset = Vector2(0, -float(LIFT.get(prop, 0.0)) / SCALE)
	return s

## The same, drawn straight onto a node that does its own drawing.
static func put(ci: CanvasItem, prop: String, at: Vector2, size := 1.0, tint := Color.WHITE) -> void:
	var t := tex(prop)
	var s := t.get_size() * SCALE * size
	ci.draw_texture_rect(t, Rect2(at - s / 2.0 - Vector2(0, float(LIFT.get(prop, 0.0)) * size), s), false, tint)

static func ore_tex(ore_var: String) -> Texture2D:
	return tex("ore_" + String(ORE_SHAPES.get(ore_var, "metal")))

## Soft round light, white in the middle; tint it.
static func glow_tex() -> GradientTexture2D:
	if _glow == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.4, Color(1, 1, 1, 0.38))
		_glow = GradientTexture2D.new()
		_glow.gradient = g
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
		_glow.width = 128
		_glow.height = 128
	return _glow

static func put_glow(ci: CanvasItem, at: Vector2, radius: float, col: Color) -> void:
	ci.draw_texture_rect(glow_tex(), Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), false, col)

## Loose stones, stalagmites and (in the yeast caverns) mushrooms: which one, if
## any, stands in this open square, and where. Always the same for the same square.
## They keep to the right-hand corners, clear of the pipe lanes and the middle.
static func dressing(cell: Vector3i, kind: int, rock_right: bool, rock_above: bool) -> Dictionary:
	if not (kind == K_FLOOR or kind == K_CAVERN) or not rock_right:
		return {}
	var h: int = absi(hash([cell, "dressing"]))
	var roll := h % 100
	var n: int = (h / 100) % 6
	var at := Vector2(21, -9 if rock_above else 14)
	if kind == K_CAVERN and roll < 34:
		return {"prop": "mushroom_%d" % (n % 2), "at": at, "size": 0.75}
	if roll < 12:
		return {"prop": "stalagmite_%d" % (n % 3), "at": at, "size": 0.72}
	if roll < 38:
		return {"prop": "stones_%d" % (n % 3), "at": at, "size": 0.62}
	return {}
