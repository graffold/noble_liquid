# car_lights.gd — custom headlight colours and underglow, on any delivery car.
#
# DeliveryVan3D makes one for every imported model and hands it the car's saved look
# (DeliveryRoutes.car_paint[car]), which can hold:
#   "headlight": "#rrggbb"   the front lamps and fog lamps, a halo round each, and a pool of
#                            that colour on the road ahead. Missing = the lamps it left the factory with.
#   "underglow": "#rrggbb"   light spilling out from under the car. Missing = no underglow.
#
# The glow is drawn, not a real light: every map is in daylight, where a real light would hardly show.
extends Node3D

## The ready-made colours (name, colour). Any other colour works too.
const COLORS := [["White", "#ffffff"], ["Red", "#ff2020"], ["Orange", "#ff7a10"], ["Yellow", "#ffe020"],
	["Green", "#28f040"], ["Teal", "#10e8b8"], ["Light blue", "#50d0ff"], ["Blue", "#2050ff"],
	["Purple", "#9a30ff"], ["Pink", "#ff40b0"]]

const GROUP := "car_glow"            # every glow mesh is in it (a see-through car hides them)
const SPILL := 1.1                   # how far underglow reaches past the car, metres
const BEAM := 4.5                    # how far headlight colour reaches down the road, metres
const LAMP_SPREAD := 0.28            # lamp pieces closer than this share one halo, metres
const FADE_HEIGHT := 1.6             # in a jump the glow is gone by this height, metres

# Both are pulled a touch toward the camera (same spot on screen), so the road or the bumper
# they lie on doesn't swallow them.
const GROUND_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 glow : source_color = vec4(0.0);
uniform vec4 beam : source_color = vec4(0.0);
uniform vec2 half_size = vec2(0.9, 2.2);
uniform vec2 lamps = vec2(-0.6, 0.6);                      // how far left and right they sit; 0 = none there
uniform float spill = 1.1;
uniform float reach = 4.5;
uniform float strength = 1.0;
varying vec2 p;
void vertex() {
	p = VERTEX.xz;
	POSITION = PROJECTION_MATRIX * vec4((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * 0.98, 1.0);
}
void fragment() {
	vec2 q = abs(p) - half_size + 0.35;                      // distance outside a rounded box
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - 0.35;
	float far = clamp(1.0 - max(d, 0.0) / spill, 0.0, 1.0);
	float under = glow.a * far * far * 0.9;
	float ahead = -half_size.y - p.y;
	float w = 0.28 + max(ahead, 0.0) * 0.22;
	float a = (p.x - lamps.x) / w;
	float b = (p.x - lamps.y) / w;
	float along = smoothstep(-0.1, 0.3, ahead) * clamp(1.0 - ahead / reach, 0.0, 1.0);
	float road = beam.a * min(exp(-a * a) * step(lamps.x, -0.01) + exp(-b * b) * step(0.01, lamps.y), 1.0) * along * 0.55;
	float total = under + road;
	ALBEDO = (glow.rgb * under + beam.rgb * road) / max(total, 0.001);
	ALPHA = clamp(total, 0.0, 0.9) * strength;
}
"""
const HALO_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec3 tint : source_color = vec3(1.0);
varying float facing;
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 nose = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz);
	facing = smoothstep(-0.1, 0.5, dot(nose, normalize(-at)));   // gone from the side and behind
	vec3 v = at + vec3(VERTEX.xy, 0.0);
	POSITION = PROJECTION_MATRIX * vec4(v * (1.0 - 0.25 / max(length(at), 1.0)), 1.0);
}
void fragment() {
	float r = clamp(1.0 - length(UV - 0.5) * 2.0, 0.0, 1.0);
	ALBEDO = mix(tint, vec3(1.0), r * r * r * 0.7);          // hot in the middle
	ALPHA = r * r * 0.7 * facing;
}
"""
static var _ground_shader: Shader = null
static var _halo_shader: Shader = null

var _lamps: Array = []               # [{ mesh, surface, factory material }]
var _halos: Array = []               # one MeshInstance3D per lamp
var _halo_mat: ShaderMaterial = null
var _ground: MeshInstance3D = null
var _ground_mat: ShaderMaterial = null
var _middle := 0.0                   # the model's middle, forward or back of the car's own

## model = the imported car, body = what it leans with, bounds = its size in body's space.
func setup(model: Node3D, body: Node3D, bounds: AABB) -> void:
	if _ground_shader == null:
		_ground_shader = Shader.new()
		_ground_shader.code = GROUND_CODE
		_halo_shader = Shader.new()
		_halo_shader.code = HALO_CODE
	_halo_mat = ShaderMaterial.new()
	_halo_mat.shader = _halo_shader
	var spots: Array = []            # [middle of a lamp, how many corners it has]
	_find_lamps(model, model.transform, spots)
	var lamps := Vector2.ZERO        # the outermost lamp each side (the Tsunami Turbo has only one: its turbo has the other's place)
	for s in spots:
		lamps = Vector2(minf(lamps.x, s[0].x), maxf(lamps.y, s[0].x))
		var halo := _glow_mesh(QuadMesh.new(), _halo_mat)
		halo.mesh.size = Vector2(0.75, 0.75)
		halo.position = s[0]
		body.add_child(halo)
		_halos.append(halo)
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = _ground_shader
	_ground_mat.render_priority = -2 # under the smoke, the halos and the glass
	var half := Vector2(bounds.size.x, bounds.size.z) * 0.5
	_ground_mat.set_shader_parameter("half_size", half)
	_ground_mat.set_shader_parameter("lamps", lamps)
	_ground_mat.set_shader_parameter("spill", SPILL)
	_ground_mat.set_shader_parameter("reach", BEAM)
	var plane := PlaneMesh.new()
	plane.size = Vector2(half.x + SPILL, half.y + BEAM) * 2.0
	_ground = _glow_mesh(plane, _ground_mat)
	_ground.position = Vector3(0.0, 0.03, 0.0)
	add_child(_ground)
	_middle = bounds.get_center().z
	follow_ground(0.0, Basis.IDENTITY)
	apply({})

func _glow_mesh(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group(GROUP)
	return mi

## Every headlight / fog lamp surface on the front half. (The same material on the back half is the
## reversing lamps: those stay white.)
func _find_lamps(node: Node, xform: Transform3D, spots: Array) -> void:
	if node is MeshInstance3D and node.mesh != null and (xform * node.get_aabb()).get_center().z < 0.0:
		for s in node.mesh.get_surface_count():
			var src: Material = node.mesh.surface_get_material(s)
			var nm: String = src.resource_name.to_lower() if src != null else ""
			if nm.contains("headlight") or nm.contains("foglight"):
				_lamps.append({ "mesh": node, "surface": s, "factory": node.get_surface_override_material(s) })
				for v in node.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					_add_corner(xform * v, spots)
	for c in node.get_children():
		if c is Node3D:
			_find_lamps(c, xform * c.transform, spots)

## Put one corner of a lamp with the lamp it belongs to.
func _add_corner(at: Vector3, spots: Array) -> void:
	for s in spots:
		if at.distance_to(s[0]) < LAMP_SPREAD:
			s[1] += 1
			s[0] += (at - s[0]) / s[1]
			return
	spots.append([at, 1])

## Wear a saved look (see the top of the file). Anything missing goes back to factory.
func apply(look: Dictionary) -> void:
	var lamp: bool = look.has("headlight")
	var tint := Color.from_string(str(look.get("headlight", "")), Color.WHITE)
	var painted := {}                # one new material per factory one
	for l in _lamps:
		var mat: Material = l["factory"]
		if lamp:
			if not painted.has(mat):
				var m := StandardMaterial3D.new()
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m.albedo_color = tint.lerp(Color.WHITE, 0.12)     # lit, so a shade brighter than its halo
				m.cull_mode = (mat as BaseMaterial3D).cull_mode if mat is BaseMaterial3D else BaseMaterial3D.CULL_DISABLED
				painted[mat] = m
			mat = painted[mat]
		l["mesh"].set_surface_override_material(l["surface"], mat)
	_halo_mat.set_shader_parameter("tint", tint)
	for h in _halos:
		h.visible = lamp
	var glow: bool = look.has("underglow")
	var under := Color.from_string(str(look.get("underglow", "")), Color.WHITE)
	_ground_mat.set_shader_parameter("beam", Color(tint, 1.0 if lamp else 0.0))
	_ground_mat.set_shader_parameter("glow", Color(under, 1.0 if glow else 0.0))
	_ground.visible = lamp or glow

## Keep the glow lying on the road: height = the car above the ground (INF = none below), tilt = the slope.
func follow_ground(height: float, tilt: Basis) -> void:
	height = clampf(height, 0.0, FADE_HEIGHT)
	_ground_mat.set_shader_parameter("strength", 1.0 - height / FADE_HEIGHT)
	basis = tilt
	position = tilt * Vector3(0.0, 0.0, _middle) - Vector3(0.0, height, 0.0)
