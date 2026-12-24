# Stills of one delivery car, empty and with a packed pallet (needs a window):
#   Godot --path . -s res://tools/_car_shot.gd -- car=SLIV out=<dir>/ [views=fq,rq] [load=1]
extends SceneTree

const VIEWS := {   # [camera, looks at] — car space: nose = -Z, right = +X
	"fq": [Vector3(4.6, 2.1, -5.0), Vector3(0, 0.55, 0)],
	"fl": [Vector3(-4.6, 1.2, -5.0), Vector3(0, 0.6, 0)],
	"rq": [Vector3(4.4, 2.6, 5.2), Vector3(0, 0.55, 0.3)],
	"side": [Vector3(7.4, 1.0, 0.2), Vector3(0, 0.66, 0.2)],
	"left": [Vector3(-7.4, 1.0, 0.2), Vector3(0, 0.66, 0.2)],
	"front": [Vector3(0, 0.9, -6.6), Vector3(0, 0.6, 0)],
	"rear": [Vector3(0, 1.3, 6.8), Vector3(0, 0.6, 0)],
	"low": [Vector3(2.4, 0.45, 5.2), Vector3(0, 0.5, 1.0)],
	"top": [Vector3(1.6, 6.5, 2.5), Vector3(0, 0.4, 0.2)],
	"chase": [Vector3(0, 5.0, 6.5), Vector3(0, 0.5, -2.5)],
}
var _car := "SLIV"
var _out := "user://"
var _views: Array = ["fq", "rq", "side", "rear"]
var _load := false

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("car="): _car = a.substr(4)
		elif a.begins_with("out="): _out = a.substr(4)
		elif a.begins_with("views="): _views = Array(a.substr(6).split(","))
		elif a == "load=1": _load = true
	root.size = Vector2i(1280, 720)
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color(0.62, 0.70, 0.78)
	we.environment.sky = Sky.new()             # chrome and clear coat reflect it
	we.environment.sky.sky_material = ProceduralSkyMaterial.new()
	we.environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color(0.75, 0.80, 0.90)
	we.environment.ambient_light_energy = 0.4
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 40, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(60, 60)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.44, 0.47)
	ground.material_override = gm
	world.add_child(ground)
	var van = load("res://scripts/logistics/car_display.gd").make(world, _car)
	if van == null:
		push_error("no such car: " + _car)
		quit(1)
		return
	if _load:
		var ps = load("res://scripts/logistics/pallet_stack.gd").new()
		for kind in ["keg_half_full", "can_case_full"]:     # fill it right up, kegs then cases
			var it = ps.find_spot(kind)
			while it != null:
				it.brand_id = "Haze Craze"
				ps.items.append(it)
				it = ps.find_spot(kind)
		van.render_cargo(ps, {}, 0)
	var cam := Camera3D.new()
	cam.fov = 40.0
	world.add_child(cam)
	cam.make_current()
	for layer in root.find_children("*", "CanvasLayer", true, false):
		layer.visible = false                  # no clock over the picture
	for v in _views:
		cam.look_at_from_position(VIEWS[v][0], VIEWS[v][1])
		cam.fov = 60.0 if v == "chase" else 34.0
		for i in 4:
			await process_frame
		root.get_texture().get_image().save_png("%s%s_%s%s.png" % [_out, _car.to_lower().replace(" ", "_"), v, "_loaded" if _load else ""])
	quit()
