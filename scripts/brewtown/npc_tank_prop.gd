# npc_tank_prop.gd — a painted tank standing in an NPC brewery (display only).
#
# Uses the same Blender renders + TankPaint shader as the player's tanks:
#   kind "fermentor" → assets/fermentors/ (fv_N / fvs_N / fvh_N)
#   kind "tank"      → assets/tanks/      (bbt_N / bh_N_role)
#   kind "sour"      → assets/sour_equipment/ (foeder / coolship / blend_tank, unpainted)
# The node's origin is where the tank's feet meet the floor (so y-sort works).
# Adds a floor-footprint collider and cuts the walk-behind window when the
# player is behind it, like the real tanks. No brewing logic at all.
class_name NpcTankProp
extends Node2D

const GAME_PXM := 50.0 / 0.9144
const DIRS := {
	"fermentor": "res://assets/fermentors/",
	"tank": "res://assets/tanks/",
	"sour": "res://assets/sour_equipment/",
}
const METAS := {
	"fermentor": "fermentor_meta.json",
	"tank": "tank_meta.json",
	"sour": "sour_equipment_meta.json",
}
static var _meta_cache: Dictionary = {}

var kind := "fermentor"
var key := ""
var meta: Dictionary = {}
var art: Sprite2D = null
var mat: ShaderMaterial = null
var _player: Node2D = null

static func meta_for(p_kind: String) -> Dictionary:
	if not _meta_cache.has(p_kind):
		var d: Dictionary = {}
		var f := FileAccess.open(str(DIRS[p_kind]) + str(METAS[p_kind]), FileAccess.READ)
		if f:
			var j = JSON.parse_string(f.get_as_text())
			if j is Dictionary:
				d = j
		_meta_cache[p_kind] = d
	return _meta_cache[p_kind]

static func has_art(p_kind: String, p_key: String) -> bool:
	return meta_for(p_kind).has(p_key) and ResourceLoader.exists(str(DIRS[p_kind]) + p_key + "_idle.png")

## Nearest rendered size for a fermentor form ("fv" / "fvs" / "fvh").
static func fermentor_key(form: String, bbl: int) -> String:
	var sizes: Array = [5, 15, 30, 60, 120, 240] if form == "fvh" else [5, 15, 30, 50, 100, 250]
	var best: int = sizes[0]
	for s in sizes:
		if absi(int(s) - bbl) < absi(best - bbl):
			best = int(s)
	return "%s_%d" % [form, best]

static func bbt_key(bbl: int) -> String:
	var best := 5
	for s in [5, 15, 30, 50, 100, 250]:
		if absi(int(s) - bbl) < absi(best - bbl):
			best = int(s)
	return "bbt_%d" % best

static func _v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

func setup(p_kind: String, p_key: String, paint: Dictionary) -> bool:
	kind = p_kind
	key = p_key
	meta = meta_for(kind).get(key, {})
	if meta.is_empty():
		return false
	var dir: String = DIRS[kind]
	art = Sprite2D.new()
	art.name = "TankArt"
	art.centered = false
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art.texture = load(dir + key + "_idle.png")
	art.offset = -_v2(meta.get("anchor", [0, 0]))
	art.scale = Vector2(0.5, 0.5)
	add_child(art)
	if kind != "sour":
		mat = TankPaint.make_material()
		var passes := true
		for layer in ["lit", "metal", "mask"]:
			var lp := dir + "%s_%s.png" % [key, layer]
			if ResourceLoader.exists(lp):
				mat.set_shader_parameter("tex_" + layer, load(lp))
			else:
				passes = false
		var lq := dir + key + "_liquid.png"
		if ResourceLoader.exists(lq):
			mat.set_shader_parameter("tex_liquid", load(lq))
		mat.set_shader_parameter("has_passes", passes)
		mat.set_shader_parameter("see", 0.0)
		TankPaint.apply_meta(mat, meta)
		TankPaint.apply(mat, TankPaint.normalized(paint))
		art.material = mat
	_add_collider()
	return true

## Floor width of the tank in game px.
func foot_width() -> float:
	if meta.has("foot_m"):
		return float(meta["foot_m"]) * GAME_PXM
	return float(meta.get("w", 100.0)) * 0.5 * 0.7

## How deep (north-south) its floor box is, in game px.
func foot_depth() -> float:
	var d := float(meta.get("floor_depth_px", 0.0)) * 0.5
	return d if d > 0.0 else foot_width() * 0.55

## Visual height above the feet (for spacing rows).
func art_height() -> float:
	return float(_v2(meta.get("anchor", [0, 0])).y) * 0.5

func _add_collider() -> void:
	var body := StaticBody2D.new()
	body.name = "Foot"
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(foot_width() * 0.9, maxf(foot_depth() * 0.8, 12.0))
	cs.shape = rs
	cs.position = Vector2(0, -rs.size.y * 0.5)
	body.add_child(cs)
	add_child(body)

func _art_rect_global() -> Rect2:
	if art == null or art.texture == null:
		return Rect2()
	return Rect2(art.global_position + art.offset * art.scale, art.texture.get_size() * art.scale)

func _process(_delta: float) -> void:
	if mat == null:
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node2D
		if _player == null:
			return
	var behind := _player.global_position.y < global_position.y - 4.0
	if behind and _art_rect_global().grow(6.0).has_point(_player.global_position):
		mat.set_shader_parameter("hole_center", _player.global_position)
		mat.set_shader_parameter("hole_radius", VesselSilhouette.HOLE_RADIUS_PX)
	else:
		mat.set_shader_parameter("hole_radius", 0.0)
