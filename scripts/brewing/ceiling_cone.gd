# ceiling_cone.gd — the conical BOTTOM of an outdoor roof tank, hanging through the
# tank-farm cellar ceiling. Pairs with the roof-mounted cylinder (roof_cut) above:
# the cylinder stands on the deck outside, its cone drops into the cellar and ends
# in a racking/butterfly valve the player hooks a hose to.
#
# Uses VesselSilhouette style "ceiling_cone" for the look and the shared occlusion
# hole material so it turns transparent while the player walks under/behind it.
extends StaticBody2D
class_name CeilingCone

## Which roof tank this cone belongs to (matches the outdoor tank's id). -1 = decor.
@export var tank_id: int = -1
## Cone top diameter in tiles + how far it hangs, in feet (see VesselSilhouette).
@export var footprint_tiles: float = 4.5
@export var cone_len_ft: float = 9.0
@export var body_color: Color = Color(0.70, 0.73, 0.78)

var _feet_local_y: float = 120.0
var _hole_mat: ShaderMaterial = null
var _cached_player: Node2D = null

func _ready() -> void:
	add_to_group("ceiling_cones")
	_apply()

func _apply() -> void:
	var r := VesselSilhouette.build(self, {
		"style": "ceiling_cone",
		"footprint_tiles": footprint_tiles,
		"cone_len_ft": cone_len_ft,
		"body_color": body_color,
	})
	_feet_local_y = float(r["feet_local_y"])
	_hole_mat = r["hole_mat"]

func _process(_delta: float) -> void:
	_cached_player = VesselSilhouette.update_occlusion(self, _cached_player, _feet_local_y, _hole_mat)
