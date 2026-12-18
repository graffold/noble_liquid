# Comparison sheet of every CargoLook keg brand style × a few beer colours (needs a window):
#   Godot --path . -s res://tools/_keg_styles_shot.gd -- out=<dir>
extends SceneTree

const LOOK := preload("res://scripts/logistics/cargo_look.gd")
const BEERS := [["Haze Craze", Color(0.96, 0.76, 0.18)], ["Red Rocket", Color(0.78, 0.16, 0.12)],
	["Bluff Line Pils", Color(0.20, 0.58, 0.32)], ["Night Shift Stout", Color(0.13, 0.11, 0.12)]]
const NAMES := {"stripe": "Stripe\n(now)", "tint": "Tinted\nsteel", "tint_collar": "Tint +\ncollar",
	"collar": "Painted\ncollar", "rings": "Painted\nrings", "sleeve": "Shrink\nsleeve", "tag": "Hang\ntag"}
var OUT := "user://"
var _f : int = 0
var _cam : Camera3D

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1800, 1100)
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
	var h : float = 23.38 * 0.0254
	var styles : Array = LOOK.KEG_STYLES
	var dx : float = 0.52
	var dy : float = 0.78
	for si in styles.size():
		var x : float = (si - (styles.size() - 1) * 0.5) * dx
		var hl := _label(NAMES.get(styles[si], styles[si]), 34)
		hl.position = Vector3(x, dy * 1.5 + 0.45, 0)
		w.add_child(hl)
		for bi in BEERS.size():
			var y : float = (1.5 - bi) * dy
			var k := LOOK.make_keg(r, h, BEERS[bi][1], styles[si])
			k.position = Vector3(x, y, 0)
			k.rotation.y = deg_to_rad(-60)       # turn so the tag / handle shows
			w.add_child(k)
	for bi in BEERS.size():
		var bl := _label(BEERS[bi][0], 36)
		bl.position = Vector3(-(styles.size() * 0.5) * dx - 0.12, (1.5 - bi) * dy, 0)
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		w.add_child(bl)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = 3.55
	_cam.position = Vector3(-0.15, 0.95, 4.0)
	_cam.rotation_degrees = Vector3(-12, 0, 0)
	w.add_child(_cam)
	_cam.make_current()

func _label(t: String, size: int) -> Label3D:
	var l := Label3D.new()
	l.text = t
	l.font_size = size
	l.pixel_size = 0.0025
	l.modulate = Color(0.1, 0.1, 0.12)
	l.outline_size = 0
	return l

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 10:
		root.get_texture().get_image().save_png(OUT + "keg_styles.png")
		return true
	return false
