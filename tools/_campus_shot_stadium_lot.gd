# The stadium's white apron against its parking lots (user 2026-11-02: "the white and the parking lot keep meshing").
#   Godot --path . -s res://tools/_campus_shot_stadium_lot.gd     (needs a window)
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/45b38589-cb90-4669-86c0-787341fef3d9/scratchpad/"
var _s = null
var _cam : Camera3D = null
var _f := 0
var _shots : Array = []
var _i := 0

func _initialize() -> void:
	root.size = Vector2i(1600, 1000)
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)

func _process(_d: float) -> bool:
	_f += 1
	if _f == 50:
		_cam = Camera3D.new()
		_cam.fov = 68.0
		_cam.near = _s.cam_near
		_s.add_child(_cam)
		var sd = null
		for a in _s.plan_areas:
			if a.area_name == "Stadium": sd = a
		var lb : Vector3 = sd.poi["Bluffside Stadium Concessions"]["pos"]     # east face of the bowl, Lot B beyond
		_shots = [["sd_lotB_edge", lb + Vector3(20, 4.0, 60), lb + Vector3(15, 0, -20)],
			["sd_lotB_edge2", lb + Vector3(-3, 4.0, 70), lb + Vector3(-3, 0, 0)],
			["sd_main_edge", lb + Vector3(-190, 4.0, 90), lb + Vector3(-190, 0, 0)]]
		if _s._van: _s._van.visible = false
	if _f > 55 and _i < _shots.size():
		var s = _shots[_i]
		if (_f - 56) % 8 == 0:
			_cam.make_current()
			_cam.look_at_from_position(s[1], s[2], Vector3.UP)
		elif (_f - 56) % 8 == 6:
			root.get_texture().get_image().save_png(OUT + s[0] + ".png")
			print("[shot] ", s[0])
			_i += 1
	return _i >= _shots.size() and _f > 56
