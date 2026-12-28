# creek.gd — the creek between the yard and the cave hill, and the bridge over it
# (outside.tscn, World/Creek). The water and its banks are the forest's
# (forest_water.gdshader, TrailArt's baked bank strip); the bridge, wooden or steel,
# and the culvert under Bottom Street are tools/blender/build_yard_bridge.py.
# Only how it looks: World/Bridge, the creek walls and CaveFreight's forklift gate
# still decide where you can go. It comes from a spring, so like the forest's
# spring brooks it never freezes.
extends Node2D

const CaveHill := preload("res://scripts/exterior/cave_hill.gd")
const DIR := "res://assets/cave/outside/"
const MID := 4106.0
const WIDTH := 100.0
const BANK_PX := 22.0
const TOP := 30.0                          # the falls in the hill's foot (cave_hill.gd)
const BOTTOM := 2400.0                     # further than you can see from the street
const STREET := Vector2(1400, 1460)        # Bottom Street's north and south edge
const ART_PX := 0.8                        # 100 px renders → 80 px a unit
## The flat stand-ins this replaces. The nodes stay: Bridge is the deck's rectangle.
const OLD: Array = ["CreekWater", "CreekBank", "Bridge", "BridgeRail1", "BridgeRail2", "BridgeLbl", "CreekLbl",
		"CreekRipple0", "CreekRipple1", "CreekRipple2", "CreekRipple3", "CreekRipple4", "CreekRipple5", "CreekRipple6", "CreekRipple7"]

var _bridge: Sprite2D = null
var _snowy: Array = []

func _ready() -> void:
	for p in OLD:
		var n := get_node_or_null("../" + p) as CanvasItem
		if n:
			n.visible = false
	_water()
	_plants()
	var deck := get_node_or_null("../Bridge") as Control
	if deck:
		_bridge = _sprite("bridge_wood", deck.position + deck.size / 2.0, 0.1)
	set_steel(false)
	_sprite("culvert", Vector2(MID, STREET.y), 0.0).z_index = 1      # over the street's edge
	_weather()
	var wm = get_node_or_null("/root/WeatherManager")
	if wm:
		wm.weather_changed.connect(func(_c): _weather())

## Which bridge stands there (CaveFreight, when it's upgraded).
func set_steel(steel: bool) -> void:
	if _bridge:
		_bridge.texture = load(DIR + ("bridge_steel" if steel else "bridge_wood") + ".png")

## The middle of the creek at height y: a slight wander, inside the creek's walls.
static func mid(y: float) -> float:
	return MID + 4.0 * sin(y / 95.0) + 3.0 * sin(y / 41.0 + 1.0)

func _water() -> void:
	var pts := PackedVector2Array()
	var y := TOP
	while y <= BOTTOM:
		pts.append(Vector2(mid(y), y))
		y += 20.0
	var bank := TrailArt.strip_line("bank_m", pts, WIDTH + BANK_PX * 2.0)
	if bank:
		bank.name = "Banks"
		bank.show_behind_parent = false
		add_child(bank)
		_snowy.append(bank)
	ForestGround._water_textures()
	var m := ShaderMaterial.new()
	m.shader = load(ForestGround.WATER_SHADER)
	m.set_shader_parameter("noise_tex", ForestGround._noise_tex)
	m.set_shader_parameter("deep_col", Color(0.12, 0.34, 0.50))
	m.set_shader_parameter("shallow_col", Color(0.33, 0.58, 0.62))
	m.set_shader_parameter("flow", 45.0)
	m.set_shader_parameter("foam", 0.28)
	m.set_shader_parameter("width_px", WIDTH)
	m.set_shader_parameter("reach", 44.0)
	m.set_shader_parameter("clear", 0.45)
	var w := Line2D.new()
	w.name = "Water"
	w.points = pts
	w.width = WIDTH
	w.texture = ForestGround._white_tex
	w.texture_mode = Line2D.LINE_TEXTURE_TILE
	w.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	w.joint_mode = Line2D.LINE_JOINT_ROUND
	w.material = m
	add_child(w)

## Cattails and stones along the yard's side, a few stones in the water.
func _plants() -> void:
	var y := 130.0
	var i := 0
	while y < BOTTOM - 30.0:
		var h: int = absi(hash([i, "creek"]))
		var clear: bool = (y > 620.0 and y < 850.0) or (y > STREET.x - 30.0 and y < STREET.y + 60.0)
		if not clear:
			var x := mid(y)
			match h % 5:
				0, 1:
					_forest_sprite("reeds_%d" % ((h / 5) % 3), Vector2(x - 44.0, y), 0.42 + float(h % 13) / 100.0)
				2:
					_forest_sprite("rock_s_%d" % ((h / 5) % 6), Vector2(x - 51.0, y), 0.45)
				3:
					_forest_sprite("rock_s_%d" % ((h / 5) % 6), Vector2(x - 20.0 + float(h % 40), y), 0.5)
		y += 46.0 + float(h % 34)
		i += 1

func _forest_sprite(key: String, at: Vector2, size: float) -> void:
	var s: Sprite2D = CaveHill.forest_sprite("ground", key, at, size)
	s.name = "%s_%d" % [key, int(at.y)]
	if key.begins_with("reeds") and ForestGround._season() == 0:
		s.modulate = Color(0.86, 0.74, 0.58)      # winter-browned, as in the forest
	add_child(s)
	_snowy.append(s)

## One of build_yard_bridge.py's pictures; `z` = how high its middle was aimed.
func _sprite(key: String, at: Vector2, z: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.name = key.to_pascal_case()
	s.texture = load(DIR + key + ".png")
	s.offset.y = -z * sin(deg_to_rad(40.0)) * 100.0
	s.scale = Vector2.ONE * ART_PX
	s.position = at
	add_child(s)
	_snowy.append(s)
	return s

func _weather() -> void:
	var dust: ShaderMaterial = null
	if BreweryVenue.snow_today(self) > 0.0:
		dust = ShaderMaterial.new()
		dust.shader = load("res://scripts/forest/snow_dust.gdshader")
		dust.set_shader_parameter("amount", 0.6)
	for s in _snowy:
		(s as CanvasItem).material = dust
