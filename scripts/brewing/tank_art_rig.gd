# tank_art_rig.gd — one Blender-rendered tank on a host node (bright tanks +
# brewhouse vessels; user 12-13 "BBT and brewhouses in the same style" as the FVs).
# Art: art work/fermentor 3d/build_bbt_brewhouse.py → assets/tanks/ + tank_meta.json
#   bbt_<bbl>          bright tank (5 15 30 50 100 250; nearest size scaled to the footprint)
#   bh_<bbl>_<role>    brewhouse vessel per brewhouse size + role
# Draws the idle render through shaders/tank_paint.gdshader (TankPaint: 3 zones ×
# colour × can finish) and fades it when the player walks behind, showing what's
# inside at its real level. The host keeps its own collision / clicks / logic.
class_name TankArtRig
extends RefCounted

const ART_DIR := "res://assets/tanks/"
const GAME_PXM := 50.0 / 0.9144              # game px per metre (1 tile = 3 ft)
const BBT_SIZES := [5, 15, 30, 50, 100, 250]
static var _meta_all: Dictionary = {}

var host: Node2D
var key := ""
var meta: Dictionary = {}
var k := 1.0                                  # art scale: host footprint ÷ model footprint
var feet_y := 0.0
var art: Sprite2D = null
var mat: ShaderMaterial = null
var see := 0.0
var see_force := -1.0                         # ≥ 0 pins the see-through (review shots / tests)
var min_see := 0.0                            # host floor for the fade (a BBT mid-CIP shows its spray)

static func meta_all() -> Dictionary:
	if _meta_all.is_empty():
		var f := FileAccess.open(ART_DIR + "tank_meta.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_meta_all = d
	return _meta_all

static func has_art(key: String) -> bool:
	return key != "" and meta_all().has(key) and ResourceLoader.exists(ART_DIR + key + "_idle.png")

## The bright-tank render closest to this capacity ("" = none).
static func bbt_key(capacity_bbl: float) -> String:
	var best: int = BBT_SIZES[0]
	for sz in BBT_SIZES:
		if absf(float(sz) - capacity_bbl) < absf(float(best) - capacity_bbl):
			best = sz
	var key := "bbt_%d" % best
	return key if has_art(key) else ""

static var _empty: ImageTexture = null
static func _empty_tex() -> ImageTexture:
	if _empty == null:
		var im := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		im.fill(Color(0, 0, 0, 0))
		_empty = ImageTexture.create_from_image(im)
	return _empty

static func _v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

## Build (or refresh) the art on `host`: footprint_px = the host's floor width;
## feet_local_y = where its feet meet the floor.
func setup(h: Node2D, art_key: String, footprint_px: float, feet_local_y: float, paint: Dictionary) -> void:
	host = h
	key = art_key
	meta = meta_all().get(key, {})
	feet_y = feet_local_y
	k = footprint_px / (float(meta.get("foot_m", 0.9144)) * GAME_PXM)
	art = host.get_node_or_null("TankArt") as Sprite2D
	if art == null:
		art = Sprite2D.new()
		art.name = "TankArt"
		art.centered = false
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		host.add_child(art)
	art.texture = load(ART_DIR + key + "_idle.png")
	art.offset = -_v2(meta.anchor)
	art.scale = Vector2.ONE * 0.5 * k
	art.position = Vector2(0, feet_y)
	art.visible = true
	if mat == null:
		mat = TankPaint.make_material()
	var passes := true
	for layer in ["lit", "metal", "mask"]:
		var lp := ART_DIR + "%s_%s.png" % [key, layer]
		if ResourceLoader.exists(lp):
			mat.set_shader_parameter("tex_" + layer, load(lp))
		else:
			passes = false
	# no contents layer (e.g. a brewhouse skid) → nothing shows through
	var lq := ART_DIR + key + "_liquid.png"
	mat.set_shader_parameter("tex_liquid", load(lq) if ResourceLoader.exists(lq) else _empty_tex())
	mat.set_shader_parameter("has_passes", passes)
	TankPaint.apply_meta(mat, meta)
	TankPaint.apply(mat, paint)
	art.material = mat
	TankView.apply(art, meta)

func set_paint(p: Dictionary) -> void:
	TankPaint.apply(mat, p)

func px_to_local(px: Vector2) -> Vector2:
	return Vector2(0, feet_y) + (px - _v2(meta.anchor)) * 0.5 * k

## The tank body (cylinder front) in host-local coords.
func body_rect() -> Rect2:
	var r := TankView.body_px(meta)
	var p0 := px_to_local(Vector2(r[0], r[1]))
	var p1 := px_to_local(Vector2(r[2], r[3]))
	return Rect2(p0, p1 - p0)

func floor_depth() -> float:
	return float(meta.get("floor_depth_px", 0.0)) * 0.5 * k

func outlet_local() -> Vector2:
	return px_to_local(_v2(meta.dump)) if meta.has("dump") else Vector2(0, feet_y)

func art_rect_global() -> Rect2:
	if art == null or art.texture == null:
		return Rect2()
	var seen := TankView.seen_rect(art)
	return Rect2(art.global_position + seen.position * art.scale, seen.size * art.scale)

## Per frame. behind = the player's feet are above the host's (the tank covers her).
## fill = contents as a fraction of the rated capacity; col = their colour;
## foam = a foam band at the top (0 = none). hole_mat: copy the walk-behind window
## from the host's own window material, else cut it here.
func tick(delta: float, player: Node2D, behind: bool, fill: float, col: Color, foam: float, hole_mat: ShaderMaterial = null) -> void:
	if mat == null or art == null:
		return
	var target := 0.0
	if behind and player != null and is_instance_valid(player) and art_rect_global().grow(6.0).has_point(player.global_position):
		target = 1.0
	target = maxf(target, min_see)
	if see_force >= 0.0:
		target = see_force
	see = move_toward(see, target, delta * 4.0)
	mat.set_shader_parameter("see", see)
	if hole_mat:
		mat.set_shader_parameter("hole_center", hole_mat.get_shader_parameter("hole_center"))
		mat.set_shader_parameter("hole_radius", hole_mat.get_shader_parameter("hole_radius"))
	elif behind and player != null and is_instance_valid(player):
		mat.set_shader_parameter("hole_center", player.global_position)
		mat.set_shader_parameter("hole_radius", VesselSilhouette.HOLE_RADIUS_PX)
	else:
		mat.set_shader_parameter("hole_radius", 0.0)
	if see > 0.0:
		mat.set_shader_parameter("fill_h", TankPaint.height_frac(meta.get("liquid", {}), fill))
		mat.set_shader_parameter("beer_col", Vector3(col.r, col.g, col.b))
		mat.set_shader_parameter("krausen", foam)
