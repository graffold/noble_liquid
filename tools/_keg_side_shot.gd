# Side + 3/4 view of one CargoLook half-barrel on a plain backdrop (needs a window):
#   Godot --path . -s res://tools/_keg_side_shot.gd -- out=<dir>
extends SceneTree

const LOOK := preload("res://scripts/logistics/cargo_look.gd")
var OUT := "user://"
var _f : int = 0
var _cam : Camera3D

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(900, 700)
	var w := Node3D.new()
	root.add_child(w)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.85, 0.86, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.62)
	we.environment = env
	w.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	w.add_child(sun)
	var r : float = 16.125 * 0.5 * 0.0254
	var h : float = 23.38 * 0.0254
	var k := LOOK.make_keg(r, h, Color(0.9, 0.75, 0.2))
	k.position = Vector3(-0.3, 0, 0)
	w.add_child(k)
	var k2 := LOOK.make_keg(9.25 * 0.5 * 0.0254, h, Color(0.9, 0.75, 0.2))
	k2.position = Vector3(0.25, 0, 0)
	w.add_child(k2)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = 0.85
	_cam.position = Vector3(0, 0, 2)
	w.add_child(_cam)
	_cam.make_current()

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 10:
		root.get_texture().get_image().save_png(OUT + "keg_side.png")
		_cam.position = Vector3(0, 0.7, 1.6)
		_cam.look_at(Vector3.ZERO, Vector3.UP)
	if _f == 16:
		root.get_texture().get_image().save_png(OUT + "keg_34.png")
		return true
	return false
