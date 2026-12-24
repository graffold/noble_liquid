# forest_season.gd — how it FEELS outdoors in each season (one "ForestSeason" node in
# the forest's World, built by forest_scene_controller; the brewery yard uses the same
# one through yard_season.gd, so the two always match):
#   winter  — cold blue light; on a snow day snow falls and lies on everything
#   spring  — fresh light, blossom petals on the breeze
#   summer  — warm light, drifting motes by day, fireflies after dark
#   fall    — golden light, leaves coming down
# The ground colours, bare / blossoming / turning trees and the ice are ForestGround
# and TreeArt; this adds the light, the air and the snow on top.
extends Node2D

const WINTER := 0
const SPRING := 1
const SUMMER := 2
const FALL := 3
## Light over the whole wood, by TimeManager.Season.
const LIGHT: Array = [Color(0.92, 0.97, 1.06), Color(1.0, 1.03, 0.98), Color(1.05, 1.01, 0.93), Color(1.06, 0.97, 0.88)]
const SNOW_ON_THINGS := 0.75
const SNOW_GROUND := Color(0.95, 0.94, 0.91)
const SNOWY_SCRIPTS: Array = ["forest_mountains.gd", "still_valley.gd"]
const AREA := Vector2(640, 400)        # half the patch of air round the camera (covers the widest walking zoom)
const HIDE_BELOW_ZOOM := 1.0           # up on a lookout you're above it all
const ABOVE_TREES := 40

var season: int = SUMMER
var snowy := false
## How much wider this place's camera sees than the forest's: the air is scaled up by it,
## so flakes and leaves look the same size on screen.
var view_scale := 1.0
var _air: CPUParticles2D = null

func setup(world: Node2D, p_season: int, p_snowy: bool, p_view_scale: float = 1.0) -> void:
	name = "ForestSeason"
	season = clampi(p_season, 0, 3)
	view_scale = p_view_scale
	snowy = p_snowy
	z_index = ABOVE_TREES
	world.modulate = LIGHT[season]
	if snowy:
		_snow_on_things(world)
	_build_air()

## Trees, ground plants, rocks, bridges, trails and the mountains get a coat of snow.
## Things you can pick stay clear, so they're still easy to spot.
func _snow_on_things(world: Node2D) -> void:
	var bare := world.get_node_or_null("Floor") as ColorRect   # shows through round the mountains + the still
	if bare:
		bare.color = SNOW_GROUND
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/forest/snow_dust.gdshader")
	mat.set_shader_parameter("amount", SNOW_ON_THINGS)
	var flat := mat.duplicate() as ShaderMaterial   # the drawn (not baked) hills: dark flat greens
	flat.set_shader_parameter("cover", 0.6)
	for n in world.find_children("*", "Node2D", true, false):
		if _script_file(n) in SNOWY_SCRIPTS:
			_coat(n, flat)
		elif n is TreeArt or n is TrailArt or n is ForestGround or n is HiddenTaproomSpot or str(n.name) == "GroundArt":
			_coat(n, mat)

static func _script_file(n: Node) -> String:
	var s: Script = n.get_script()
	return s.resource_path.get_file() if s else ""

func _coat(n: Node, mat: ShaderMaterial) -> void:
	if n is Label:
		return
	if n is CanvasItem and (n as CanvasItem).material == null:
		(n as CanvasItem).material = mat
	for c in n.get_children():
		_coat(c, mat)

# ── what's in the air ────────────────────────────────────────────────────────
func _build_air() -> void:
	if season == WINTER and not snowy:
		return
	_air = CPUParticles2D.new()
	_air.name = "Air"
	_air.local_coords = false
	_air.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_air.emission_rect_extents = AREA * view_scale
	_air.gravity = Vector2.ZERO
	_air.spread = 20.0
	_air.angle_max = 360.0
	var ramp := Gradient.new()      # fade in and out: nothing pops
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.15, 0.8, 1.0])
	_air.color_ramp = ramp
	match season:
		WINTER:
			_fill(170, 5.0, Vector2(0.25, 1.0), 45.0, 85.0, _dot(), 0.25, 0.6, [Color(0.97, 0.98, 1.0, 0.9)])
		SPRING:
			_fill(26, 8.0, Vector2(1.0, 0.55), 22.0, 45.0, _leaf(), 0.35, 0.6, [Color(1.0, 0.86, 0.91), Color(1.0, 0.95, 0.96)])
			_air.angular_velocity_max = 90.0
		SUMMER:
			_fill(26, 7.0, Vector2(1.0, -0.3), 5.0, 16.0, _dot(), 0.2, 0.4, [Color(1.0, 0.96, 0.75, 0.6)])
			_air.spread = 180.0
		FALL:
			_fill(34, 7.0, Vector2(0.6, 1.0), 30.0, 60.0, _leaf(), 0.7, 1.15,
					[Color(0.85, 0.42, 0.12), Color(0.93, 0.67, 0.2), Color(0.66, 0.27, 0.12)])
			_air.angular_velocity_min = -120.0
			_air.angular_velocity_max = 120.0
	_air.preprocess = _air.lifetime
	add_child(_air)

func _fill(amount: int, life: float, dir: Vector2, v0: float, v1: float, tex: Texture2D, s0: float, s1: float, cols: Array) -> void:
	_air.amount = amount
	_air.lifetime = life
	_air.direction = dir
	_air.initial_velocity_min = v0 * view_scale
	_air.initial_velocity_max = v1 * view_scale
	_air.texture = tex
	_air.scale_amount_min = s0 * view_scale
	_air.scale_amount_max = s1 * view_scale
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	g.colors = PackedColorArray(cols)
	var off := PackedFloat32Array()
	for i in cols.size():
		off.append(float(i) / cols.size())
	g.offsets = off
	_air.color_initial_ramp = g

## A soft round flake / mote.
static func _dot() -> Texture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)])
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 16
	t.height = 16
	return t

## A small pointed leaf / petal with a darker midrib.
static func _leaf() -> Texture2D:
	var im := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var u := (x + 0.5) / 8.0 - 1.0
			var v := absf((y + 0.5) / 8.0 - 1.0)
			var edge := (1.0 - u * u) * 0.55 - v
			var shade := 0.78 if v < 0.12 else 1.0
			im.set_pixel(x, y, Color(shade, shade, shade, clampf(edge * 8.0, 0.0, 1.0)))
	return ImageTexture.create_from_image(im)

func _process(_delta: float) -> void:
	if _air == null:
		return
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	global_position = cam.get_screen_center_position()
	_air.visible = cam.zoom.x * view_scale >= HIDE_BELOW_ZOOM
	if season == SUMMER:             # motes by day → fireflies after dark
		var dnc = get_node_or_null("/root/DayNightCycle")
		var night: float = float(dnc.night_amount()) if dnc and dnc.has_method("night_amount") else 0.0
		_air.modulate = Color.WHITE.lerp(Color(2.4, 3.0, 0.9, 1.6), night)
