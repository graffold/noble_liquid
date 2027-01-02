# parked_cars.gd — your real cars, standing still in the yard: the 3D cars from the drive, with
# their own paint, lights and upgrades, drawn once in the yard's view and shown as one picture.
#   var p := ParkedCars.new(); add_child(p); p.park(["Velvet Bubble"])
# They stand side by side, noses toward you, the middle of the row at this node.
class_name ParkedCars
extends Node2D

const PXM := 54.7                    # yard pixels per metre (BreweryExterior)
const LOOK := 1.0018                 # radians down: floor 1:1, a metre up = 35 px, like the Blender art
const SPACING := 2.3                 # metres from one car to the next (build_yard.py's bays)
const SHARP := 2.0
const DRAW_FRAMES := 6               # one drawn frame can get lost in a scene change (BreweryExterior)

var spacing := SPACING
var _vp: SubViewport = null
var _pic: Sprite2D = null
var _parked := ""
var _frames := 0

func park(names: Array) -> void:
	var now := "%s %s" % [names, names.map(func(n): return [DeliveryRoutes.car_paint.get(n), DeliveryRoutes.car_upgrades.get(n)])]
	if now == _parked:
		return
	_parked = now
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_vp = null
	if names.is_empty():
		return
	var wide: float = spacing * names.size() + 1.0
	var tall := 8.0
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.size = Vector2i(roundi(wide * PXM * SHARP), roundi(tall * PXM * SHARP * sin(LOOK)))
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_light()
	for i in names.size():
		var spot := Node3D.new()
		spot.position.x = (i - (names.size() - 1) * 0.5) * spacing
		_vp.add_child(spot)
		_shade(spot)
		var car := CarDisplay.make(spot, str(names[i]))
		if car != null:
			car.rotation.y = PI          # the cars are built facing away from us
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = wide
	cam.rotation.x = -LOOK
	cam.position = Vector3(0, sin(LOOK), cos(LOOK)) * 20.0
	_vp.add_child(cam)
	cam.make_current()
	_pic = Sprite2D.new()
	_pic.texture = _vp.get_texture()
	_pic.scale = Vector2(1.0, 1.0 / sin(LOOK)) / SHARP
	add_child(_pic)
	_frames = DRAW_FRAMES

func _process(_delta: float) -> void:
	if _frames > 0:
		_frames -= 1
		if _frames == 0 and _vp != null:
			_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _light() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.80, 0.86, 0.95)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52), deg_to_rad(-38), 0)
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.light_energy = 0.9
	_vp.add_child(sun)

## The soft shadow under a car (real ones can't land on see-through ground).
func _shade(spot: Node3D) -> void:
	var m := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(2.7, 5.4)
	m.mesh = q
	m.position = Vector3(0.12, 0.01, -0.1)
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = """shader_type spatial;
render_mode unshaded, blend_mix;
void fragment() {
	vec2 e = smoothstep(vec2(0.0), vec2(0.24, 0.12), 0.5 - abs(UV - 0.5));
	ALBEDO = vec3(0.0);
	ALPHA = 0.5 * e.x * e.y;
}"""
	m.material_override = sm
	spot.add_child(m)
