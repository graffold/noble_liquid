# Tinted-steel kegs with the beer logo on the belly (needs a window):
#   Godot --path . -s res://tools/_keg_logo_shot.gd -- out=<dir>
# Top row: placeholder symbol logos (what recipe brands get today). Bottom row: a real image
# logo (the brewery's logo.svg standing in for a player-made livery logo), half barrel + sixtel,
# upright and on its side.
extends SceneTree

const LOOK := preload("res://scripts/logistics/cargo_look.gd")
const BEERS := [["Haze Craze", Color(0.96, 0.76, 0.18), "★", Color.BLACK],
	["Red Rocket", Color(0.78, 0.16, 0.12), "●", Color.WHITE],
	["Bluff Line Pils", Color(0.20, 0.58, 0.32), "■", Color.WHITE],
	["Night Shift Stout", Color(0.13, 0.11, 0.12), "▲", Color(0.95, 0.9, 0.75)]]
var OUT := "user://"
var _f : int = 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	var w := Node3D.new()
	root.add_child(w)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.86, 0.87, 0.89)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.62)
	we.environment = env
	w.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 25, 0)
	w.add_child(sun)
	var r : float = 16.125 * 0.5 * 0.0254
	var r6 : float = 9.25 * 0.5 * 0.0254
	var h : float = 23.38 * 0.0254
	for i in BEERS.size():
		var b : Array = BEERS[i]
		var k := LOOK.make_keg(r, h, b[1], "tint", {"symbol": b[2], "color": b[3]})
		k.position = Vector3((i - 1.5) * 0.52, 0.42, 0)
		w.add_child(k)
	var tex : Texture2D = load("res://assets/branding/logo.svg")
	var cols := [Color(0.96, 0.76, 0.18), Color(0.78, 0.16, 0.12), Color(0.20, 0.58, 0.32), Color(0.13, 0.11, 0.12)]
	var k1 := LOOK.make_keg(r, h, cols[1], "tint", {"texture": tex})
	k1.position = Vector3(-0.78, -0.36, 0)
	w.add_child(k1)
	var k2 := LOOK.make_keg(r6, h, cols[2], "tint", {"texture": tex})
	k2.position = Vector3(-0.26, -0.36, 0)
	w.add_child(k2)
	var k3 := LOOK.make_keg(r, h, cols[0], "tint", {"texture": tex})
	k3.position = Vector3(0.45, -0.44, 0)
	k3.rotation = Vector3(deg_to_rad(90), 0, 0)        # on its side, logo faces up
	w.add_child(k3)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 1.75
	cam.position = Vector3(0, 0.55, 2.4)
	cam.rotation_degrees = Vector3(-14, 0, 0)
	w.add_child(cam)
	cam.make_current()

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 10:
		root.get_texture().get_image().save_png(OUT + "keg_logos.png")
		return true
	return false
