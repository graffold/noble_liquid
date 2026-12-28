# car_windows.gd — tinted windows for a delivery car.
#
# DeliveryVan3D makes one per car and passes it the car's paint job (DeliveryRoutes.car_paint[car]),
# which can hold:
#   "window_shade": id      how dark the tint is (SHADES). None = factory glass.
#   "window_tint": "#rrggbb"  its colour. None = smoke black. Only shows once there is a shade.
#   "window_shine": id      how much the glass reflects (SHINES). None = factory glass.
extends RefCounted

## id -> [name, how much of what's behind the glass it hides]
const SHADES := { "light": ["Light", 0.5], "medium": ["Medium", 0.68], "dark": ["Dark", 0.84], "limo": ["Limo", 0.97] }
## id -> [name, how strong the reflection is]
const SHINES := { "flat": ["Flat", 0.0], "glossy": ["Glossy", 0.12], "mirror": ["Mirror", 0.85] }
const SMOKE := "#08090b"
const LIFT := 0.006                  # custom see-through glass sits this far out (m), so the window frame behind can't poke through
const COLORS := [["Bronze", "#8a5228"], ["Gold", "#e0a020"], ["Orange", "#ff7a10"], ["Red", "#e01818"], ["Pink", "#ff40b0"],
	["Purple", "#8a2be8"], ["Blue", "#2050ff"], ["Light blue", "#50c8ff"], ["Teal", "#10d0b0"], ["Green", "#28c840"]]

# The game's skies are too plain to show up in glass, so the reflection is drawn: bright sky, a dark
# skyline, and streaks that slide across as the car turns. Lit like everything else, so it dims at night.
const REFLECTION_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_lambert, specular_disabled;
uniform vec3 tint : source_color = vec3(1.0);
uniform float strength = 0.3;
uniform float lift = 0.0;
void vertex() {
	VERTEX += NORMAL * lift;
}
void fragment() {
	vec3 r = normalize((INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz);
	float wave = r.y + 0.05 * sin(atan(r.x, r.z) * 3.0);     // hills on the horizon
	float sky = mix(1.1, 0.5, smoothstep(0.0, 0.8, wave));
	float ground = mix(0.2, 0.55, smoothstep(0.0, 0.6, -wave));
	float slant = fract((wave + r.x * 0.35) * 1.6);          // a wide streak and a thin one, over and over
	float streak = smoothstep(0.30, 0.32, slant) * (1.0 - smoothstep(0.44, 0.46, slant))
			+ smoothstep(0.50, 0.51, slant) * (1.0 - smoothstep(0.54, 0.55, slant));
	streak *= smoothstep(0.0, 0.06, wave);                   // only on what faces the sky
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);   // glass mirrors more at a glancing angle
	ALBEDO = tint * mix(ground, sky, smoothstep(-0.02, 0.02, wave)) + vec3(0.5) * streak;
	ALPHA = clamp(strength + 0.35 * edge + 0.3 * streak, 0.0, 0.95);
	ROUGHNESS = 1.0;
}
"""
static var _reflection: Shader = null

var _panes: Array = []               # [{ mesh, surface, factory material }]
var _streaks: Array = []             # the same, for the white shine drawn on the factory glass

## Find the glass on an imported car whose factory look is already on.
func setup(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		for s in node.mesh.get_surface_count():
			var src: Material = node.mesh.surface_get_material(s)
			var nm: String = src.resource_name.to_lower() if src != null else ""
			var part := { "mesh": node, "surface": s, "factory": node.get_active_material(s) }
			if nm.ends_with("glass_shine"):
				_streaks.append(part)
			elif nm.ends_with("glass"):
				_panes.append(part)
	for c in node.get_children():
		setup(c)

func apply(look: Dictionary) -> void:
	var shade: float = SHADES.get(str(look.get("window_shade", "")), ["", 0.0])[1]
	var shine: String = str(look.get("window_shine", ""))
	var tint := Color.from_string(str(look.get("window_tint", SMOKE)), Color(SMOKE))
	var custom: bool = shade > 0.0 or SHINES.has(shine)
	_wear(_panes, custom, func(m: StandardMaterial3D): _tint_pane(m, tint, shade, shine))
	_wear(_streaks, custom, func(m: StandardMaterial3D): _fade_streaks(m, shade, shine))

## Put a changed copy of each part's factory material on it, or the factory one itself.
func _wear(parts: Array, custom: bool, change: Callable) -> void:
	var made := {}                   # one new material per factory one
	for p in parts:
		var mat: Material = p["factory"]
		if custom and mat is StandardMaterial3D:
			if not made.has(mat):
				made[mat] = mat.duplicate()
				change.call(made[mat])
			mat = made[mat]
		p["mesh"].set_surface_override_material(p["surface"], mat)

static func _tint_pane(m: StandardMaterial3D, tint: Color, shade: float, shine: String) -> void:
	var solid: bool = m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED     # no cabin behind it, and its shine is drawn on top
	m.grow = not solid
	m.grow_amount = LIFT
	if shade > 0.0:
		if solid:
			m.albedo_color = m.albedo_color.lerp(tint.lerp(Color.BLACK, shade * 0.8), shade)
		else:
			m.albedo_color = Color(tint.lerp(Color.BLACK, shade * 0.6), maxf(shade, m.albedo_color.a))
	if shine == "flat":
		m.roughness = 0.9
		m.metallic_specular = 0.1
	elif SHINES.has(shine):
		if _reflection == null:
			_reflection = Shader.new()
			_reflection.code = REFLECTION_CODE
		var r := ShaderMaterial.new()
		r.shader = _reflection
		r.render_priority = 1        # over the tint
		r.set_shader_parameter("lift", 0.0 if solid else LIFT)
		var coloured: bool = shine == "mirror" and shade > 0.0 and tint.v > 0.2     # only mirror film colours what it reflects
		r.set_shader_parameter("tint", tint.lerp(Color.WHITE, 0.25) if coloured else Color(0.80, 0.86, 0.92))
		r.set_shader_parameter("strength", SHINES[shine][1])
		m.next_pass = r

static func _fade_streaks(m: StandardMaterial3D, shade: float, shine: String) -> void:
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a *= 0.0 if SHINES.has(shine) else 1.0 - shade * 0.7     # shiny glass has its own
