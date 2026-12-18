# Render a few stills of the Bluffside College driving zone (needs a window, not --headless):
#   Godot --path . -s res://tools/_campus_shot.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/25eef25a-92f1-4ffb-b336-041c2d9491c7/scratchpad/"
var _scene = null
var _cam : Camera3D = null
var _f : int = 0
var _shots : Array = []
var _i : int = 0

func _initialize() -> void:
	root.size = Vector2i(1600, 1000)
	_scene = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_scene)
	_cam = Camera3D.new()
	_cam.far = 4000.0
	_scene.add_child(_cam)

func _aim(pos: Vector3, at: Vector3, fov: float) -> void:
	_cam.position = pos
	_cam.fov = fov
	_cam.look_at(at, Vector3.UP)
	_cam.current = true

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var w = func(mx, my): return _scene._w(mx, my)
		var uh = w.call(452.0, 362.0); var lib = w.call(507.0, 318.0); var th = w.call(394.0, 358.0); var ch = w.call(397.0, 418.0)
		var vp : Vector3 = _scene._van.position
		_shots = [
			["campus_aerial", Vector3(0, 520, 620), Vector3(0, 0, -40), 50.0],
			
			
			
			["campus_van", Vector3(vp.x + 14, vp.y + 6, vp.z + 18), vp + Vector3(0, 1, 0), 60.0],
		]
	if _f >= 10 and _i < _shots.size():
		if (_f - 10) % 12 == 0:
			var s = _shots[_i]
			_aim(s[1], s[2], s[3])
		elif (_f - 10) % 12 == 8:
			var img := root.get_texture().get_image()
			img.save_png(OUT + _shots[_i][0] + ".png")
			print("[shot] ", _shots[_i][0])
			_i += 1
	return _i >= _shots.size() and _f > 12
