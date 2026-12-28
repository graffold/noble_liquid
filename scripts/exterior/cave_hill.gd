# cave_hill.gd — the rocky hill east of the creek, with the cave's mouth in it
# (outside.tscn, World/CaveHill). Three tiers of the cave's own rock
# (cave_ground.gdshader, mossy on top), pines and boulders on them, the timbered
# mouth at the end of the bridge, and the creek springing out of the hill's foot.
# The way in is still World/Cave/Entrance, exactly where it was; this is how it
# looks, plus the walls that keep you off the hill.
# Art: tools/blender/build_cave_mouth.py + build_cave_ground.py → assets/cave/.
extends Node2D

const Creek := preload("res://scripts/exterior/creek.gd")
const DIR := "res://assets/cave/outside/"
const CELL := 64.0
## World px, on the 64 px grid. The hill fills the map east of the creek (the cave
## map calls the same ground "the cave hill").
const AREA := Rect2(3840, -896, 2432, 2304)
const DRAWN_FROM := 3968.0                 # the grid starts further west, so its own edge never shows
## The trodden ground between the bridge and the mouth.
const CLEARING := Rect2(4160, 448, 192, 512)
const MOUTH := Vector2(4238, 738)          # the middle of the doorway, on the ground
const MOUTH_PX := 0.8                      # 100 px renders → 80 px a unit
const FALLS := Vector2(4110, 46)

## kind → tile: 3 (solid) is the hill's top, 1 its cliffs, 8 trodden ground.
const TILES: Array = ["rock_soft", "rock_medium", "rock_hard", "hill_top", "rock_tough", "rubble", "mud_wet", "mud_dry", "floor_worn"]
const SOLID := 3
const OPEN := 8

var _mats: Array = []

func _ready() -> void:
	_clearing()
	for tier in 3:
		_tier(tier)
		_plant(tier)
	_sprite("spring_falls", FALLS, 0.8, Vector2(0, 0.35 * cos(deg_to_rad(40.0)) + 0.45 * sin(deg_to_rad(40.0))))
	_sprite("cave_mouth", MOUTH, MOUTH_PX, Vector2(-0.95, 0.35 * cos(deg_to_rad(40.0)) + 0.6 * sin(deg_to_rad(40.0))))
	_walls()
	# the old flat stand-ins; their nodes stay (the door hangs off them)
	for p in ["CaveClearing", "Cave/V", "Cave/L", "Cave/L2", "Cave/Sidewalk", "Cave/DoorVisual"]:
		var n := get_node_or_null("../" + p) as CanvasItem
		if n:
			n.visible = false
	_weather()
	var wm = get_node_or_null("/root/WeatherManager")
	if wm:
		wm.weather_changed.connect(func(_c): _weather())

## Where each tier's cliff runs: the hill is everything east of this x, at height y.
static func edge(tier: int, y: float) -> float:
	var sway := sin(y / 210.0 + tier * 2.1) + 0.6 * sin(y / 87.0 + tier * 4.0)
	match tier:
		0:
			if y < 0.0:
				return 4032.0
			if y < CLEARING.position.y or y >= CLEARING.end.y:
				return 4160.0
			return 4224.0 if y >= 576.0 and y < 832.0 else 4352.0
		1:
			return 4544.0 + roundf(sway * 1.6) * CELL
		_:
			return 5056.0 + roundf(sway * 2.6) * CELL

static func is_hill(tier: int, p: Vector2) -> bool:
	return p.x >= edge(tier, p.y)

func _material() -> ShaderMaterial:
	var m := CaveArt.ground_material(TILES)
	m.set_shader_parameter("cell_px", CELL)
	m.set_shader_parameter("tile_cells", 9.0)
	m.set_shader_parameter("rough", 2.0)
	m.set_shader_parameter("sink", 0.0)
	m.set_shader_parameter("face_kind", 1)
	m.set_shader_parameter("sun_from", -1.0)   # as in the yard and the forest
	m.set_shader_parameter("face_light", 1.75)
	m.set_shader_parameter("grid_origin", AREA.position)
	_mats.append(m)
	return m

func _map(solid: Callable) -> ImageTexture:
	# one row more than is drawn: past the map's end the shader sees solid rock
	var img := Image.create(int(AREA.size.x / CELL), int(AREA.size.y / CELL) + 1, false, Image.FORMAT_L8)
	for y in img.get_height():
		for x in img.get_width():
			var k: int = SOLID if solid.call(AREA.position + Vector2(x + 0.5, y + 0.5) * CELL) else OPEN
			img.set_pixel(x, y, Color8(k, k, k))
	return ImageTexture.create_from_image(img)

func _sheet(outline: PackedVector2Array, m: ShaderMaterial, what: String) -> void:
	var p := Polygon2D.new()
	p.name = what
	p.polygon = outline
	p.material = m
	add_child(p)

## Its west side is the creek's bank (creek.gd), with a notch where the bridge lands.
func _clearing() -> void:
	var m := _material()
	m.set_shader_parameter("kind_map", _map(func(_p): return false))
	var r := CLEARING.grow_side(SIDE_RIGHT, 64.0).grow_side(SIDE_TOP, 32.0).grow_side(SIDE_BOTTOM, 32.0)
	var deck: Control = get_node("../Bridge")
	var edges := PackedVector2Array([r.end, Vector2(r.end.x, r.position.y)])
	var y := r.position.y
	while y <= r.end.y:
		var on_deck: bool = y > deck.position.y - 26.0 and y < deck.get_rect().end.y + 4.0
		edges.append(Vector2(deck.get_rect().end.x + 5.0 if on_deck else Creek.mid(y) + 62.0, y))
		y += 4.0
	_sheet(edges, m, "Clearing")

func _tier(tier: int) -> void:
	var m := _material()
	m.set_shader_parameter("kind_map", _map(func(p): return is_hill(tier, p)))
	m.set_shader_parameter("only_rock", true)
	m.set_shader_parameter("wall", [0.95, 0.9, 0.95][tier])
	m.set_shader_parameter("lift", [0.90, 1.0, 1.10][tier])
	_sheet(PackedVector2Array([Vector2(DRAWN_FROM, AREA.position.y), Vector2(AREA.end.x, AREA.position.y), AREA.end, Vector2(DRAWN_FROM, AREA.end.y)]),
			m, "Tier%d" % tier)

## Pines and boulders standing on one tier, back to front, clear of its edge and of
## the next tier's cliff.
func _plant(tier: int) -> void:
	var spots: Array = []
	var y := AREA.position.y + 130.0
	while y < AREA.end.y - 40.0:
		var x := 4040.0 + float(absi(hash([tier, y])) % 150)
		while x < AREA.end.x - 60.0:
			var h: int = absi(hash([tier, int(x), int(y), "hill"]))
			var p := Vector2(x + float(h % 70) - 35.0, y + float((h / 70) % 60) - 30.0)
			var fits := true
			for o in [Vector2(-90, 0), Vector2(60, 0), Vector2(0, -110), Vector2(0, 90), Vector2(-60, 90)]:
				fits = fits and is_hill(tier, p + o) and (tier == 2 or not is_hill(tier + 1, p + o))
			if fits and p.distance_to(MOUTH + Vector2(110, -60)) > 330.0 and (h / 4200) % 100 < 62:
				spots.append([p, h])
			x += 165.0
		y += 120.0
	spots.sort_custom(func(a, b): return a[0].y < b[0].y)
	for s in spots:
		var h: int = s[1]
		if (h / 7) % 5 == 0:
			_forest_sprite("ground", "rock_b_%d" % ((h / 11) % 4), s[0], 0.8)
		else:
			var grow := 0.62 + float((h / 13) % 40) / 100.0
			var shade := Sprite2D.new()
			shade.texture = CaveArt.glow_tex()
			shade.modulate = Color(0, 0, 0, 0.75)
			shade.scale = Vector2(3.2, 1.9) * grow
			shade.position = s[0] + Vector2(34, -8) * grow
			add_child(shade)
			_forest_sprite("trees", "tree_pine_%d_leaves" % ((h / 11) % 3), s[0], grow)

static var _metas: Dictionary = {}

func _forest_sprite(folder: String, key: String, at: Vector2, size: float) -> void:
	var s := forest_sprite(folder, key, at, size)
	_snowable(s)
	add_child(s)

## One of the forest's own sprites, standing on `at`.
static func forest_sprite(folder: String, key: String, at: Vector2, size: float) -> Sprite2D:
	if not _metas.has(folder):
		_metas[folder] = JSON.parse_string(FileAccess.get_file_as_string("res://assets/forest/%s/forest_%s_meta.json" % [folder, folder]))
	var a: Array = _metas[folder][key]["anchor"]
	var s := Sprite2D.new()
	s.texture = load("res://assets/forest/%s/%s.png" % [folder, key])
	s.centered = false
	s.offset = -Vector2(float(a[0]), float(a[1]))
	s.scale = Vector2.ONE * size
	s.position = at
	return s

## One of build_cave_mouth.py's pictures. `lean` = where its ground point is from the
## picture's middle, in Blender units (x right, y down).
func _sprite(key: String, at: Vector2, size: float, lean: Vector2) -> void:
	var s := Sprite2D.new()
	s.name = key.to_pascal_case()
	s.texture = load(DIR + key + ".png")
	s.offset = -lean * 100.0
	s.scale = Vector2.ONE * size
	s.position = at
	_snowable(s)
	add_child(s)

func _snowable(s: Sprite2D) -> void:
	s.add_to_group("cave_hill_snow")

func _weather() -> void:
	var snow: float = BreweryVenue.snow_today(self)
	for m in _mats:
		(m as ShaderMaterial).set_shader_parameter("snow", snow)
	var dust: ShaderMaterial = null
	if snow > 0.0:
		dust = ShaderMaterial.new()
		dust.shader = load("res://scripts/forest/snow_dust.gdshader")
		dust.set_shader_parameter("amount", 0.6)
	for s in get_children():
		if s.is_in_group("cave_hill_snow"):
			(s as CanvasItem).material = dust

## You can't walk up the hill: one box per run of rows with the same edge.
func _walls() -> void:
	var body := StaticBody2D.new()
	body.name = "HillWalls"
	add_child(body)
	var y0 := AREA.position.y
	var y := y0
	while y < AREA.end.y:
		y += CELL
		if y < AREA.end.y and is_equal_approx(edge(0, y + 1.0), edge(0, y0 + 1.0)):
			continue
		var x := edge(0, y0 + 1.0)
		var sh := RectangleShape2D.new()
		sh.size = Vector2(AREA.end.x - x, y - y0)
		var col := CollisionShape2D.new()
		col.shape = sh
		col.position = Vector2(x, y0) + sh.size / 2.0
		body.add_child(col)
		y0 = y
