# brewhouse_art.gd
# A whole brewhouse rig drawn as ONE pre-rendered sprite (from the Blender model in
# art work/buildings 3d). The real Vessel nodes stay underneath for collision, clicks
# and brewing logic — they just hide their own silhouettes (Vessel.set_art_hidden).
# Node origin = the rig's floor line; depth ordering + the "player window" cutout
# reuse VesselSilhouette.update_occlusion so she shows through when behind the tanks.
class_name BrewhouseArt
extends Sprite2D

## Rendered rigs by brewhouse size: texture + the floor-centre pixel in that texture.
## Textures are rendered at 4× the game's 54.7 px/m, so they draw at scale 0.25.
const RIGS := {
	# mash_lid = the mash tun's lid in that texture: centre x, y + radius (MashCoverArt sits there)
	5: {"path": "res://assets/brewhouse/brewhouse_5bbl.png", "anchor": Vector2(371.5, 377.0), "mash_lid": Vector3(148.7, 155.7, 106.0)},
}
const RENDER_SCALE := 0.25

var _player: Node2D = null
var _hole_mat: ShaderMaterial = null
var _size := 5

static func has_art(size_bbl: int) -> bool:
	return RIGS.has(size_bbl) and ResourceLoader.exists(String(RIGS[size_bbl]["path"]))

## The mash tun's lid in this node's own space: centre x, y + radius.
func mash_lid() -> Vector3:
	var lid: Vector3 = RIGS[_size]["mash_lid"]
	return lid + Vector3(offset.x, offset.y, 0.0)

func setup(size_bbl: int) -> void:
	_size = size_bbl
	var rig: Dictionary = RIGS[size_bbl]
	texture = load(String(rig["path"]))
	centered = false
	offset = -Vector2(rig["anchor"])
	scale = Vector2(RENDER_SCALE, RENDER_SCALE)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _ready() -> void:
	_hole_mat = ShaderMaterial.new()
	_hole_mat.shader = VesselSilhouette.get_hole_shader()
	_hole_mat.set_shader_parameter("hole_soft", VesselSilhouette.HOLE_SOFT_PX)
	_hole_mat.set_shader_parameter("hole_min_alpha", VesselSilhouette.HOLE_MIN_ALPHA)
	_hole_mat.set_shader_parameter("hole_radius", 0.0)
	material = _hole_mat

func _process(_delta: float) -> void:
	_player = VesselSilhouette.update_occlusion(self, _player, 0.0, _hole_mat)
