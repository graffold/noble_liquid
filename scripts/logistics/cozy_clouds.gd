# cozy_clouds.gd: puffy clouds drifting round the sky of a driving map. Add one to the map and it does the rest: it finds
# the map's sun (so the bright side of each cloud faces it) and the colour the sky has at the horizon.
# The clouds are pictures rendered in Blender (tools/blender/build_clouds.py), all drawn as ONE mesh to keep it quick.
class_name CozyClouds
extends MeshInstance3D

const FAR : float = 2800.0               # the driving cameras see 4000 m
## Bands of sky, from the horizon up:
## [how many, lowest and highest (degrees up), narrowest and widest (degrees across), haze, turns per hour, which pictures]
const BANDS := [
	[17, 1.5, 5.0, 10.0, 19.0, 0.42, 1.0, [1, 3, 5, 4, 7]],
	[11, 8.0, 17.0, 20.0, 32.0, 0.12, 1.0, [0, 2, 1, 4, 3, 6]],
	[7, 25.0, 40.0, 24.0, 38.0, 0.0, 2.0, [5, 3, 0, 7, 1]],
]

func _ready() -> void:
	name = "Clouds"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)     # the shader moves it with the camera: never cull it
	_build.call_deferred()                                        # once the map has set its sun and sky


func _build() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/cozy_clouds.gdshader")
	mat.render_priority = Material.RENDER_PRIORITY_MIN            # behind every other see-through thing
	mat.set_shader_parameter("sheet", load("res://assets/maps/clouds.png"))
	var sun_at := Vector3.BACK
	for n in get_parent().get_children():
		if n is DirectionalLight3D:
			sun_at = n.basis.z
			mat.set_shader_parameter("light", Color.WHITE.lerp(n.light_color, 0.35))
		elif n is WorldEnvironment and n.environment.sky and n.environment.sky.sky_material is ProceduralSkyMaterial:
			mat.set_shader_parameter("haze", n.environment.sky.sky_material.sky_horizon_color)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGB_FLOAT)
	for band in BANDS:
		var first : int = rng.randi() % 8
		for i in int(band[0]):
			var round_at : float = (i + rng.randf_range(-0.3, 0.3)) * TAU / int(band[0])
			var up : float = deg_to_rad(rng.randf_range(band[1], band[2]))
			var half : float = FAR * tan(deg_to_rad(rng.randf_range(band[3], band[4])) / 2.0)
			var pics : Array = band[7]
			_cloud(st, Vector3(sin(round_at) * cos(up), sin(up), cos(round_at) * cos(up)), half,
				pics[(first + i) % pics.size()], sun_at, Vector2(band[5], band[6]))
	mesh = st.commit()
	material_override = mat


## One cloud. `out` points at the middle of its flat bottom; the shader spreads the corners out from there.
func _cloud(st: SurfaceTool, out: Vector3, half: float, pic: int, sun_at: Vector3, extra: Vector2) -> void:
	var right := out.cross(Vector3.UP).normalized()
	var u := Vector2(0.0, 1.0) if right.dot(sun_at) < 0.0 else Vector2(1.0, 0.0)      # the pictures are lit from the left
	var cell := Vector2(pic % 2, floorf(pic / 2.0))
	var corner := func(x: float, y: float) -> void:
		st.set_uv(Vector2((cell.x + lerpf(u.x, u.y, x)) / 2.0, (cell.y + 1.0 - y) / 4.0))
		st.set_uv2(extra)
		st.set_custom(0, Color(half * (x * 2.0 - 1.0), half * y, 0.0))
		st.add_vertex(out * FAR)
	for c in [[0, 0], [0, 1], [1, 1], [0, 0], [1, 1], [1, 0]]:
		corner.call(float(c[0]), float(c[1]))
