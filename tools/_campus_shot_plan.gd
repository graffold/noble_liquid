# In-game stills of the 2026-11 Heights re-layout (Union Hill, the stadium, the campus stops, the edge) — needs a
# window:  Godot --path . -s res://tools/_campus_shot_plan.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/45b38589-cb90-4669-86c0-787341fef3d9/scratchpad/"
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
	_cam.near = 0.5                                  # the game's tuned near clip (road_render_tuning.json)
	_scene.add_child(_cam)

func _aim(pos: Vector3, at: Vector3, fov: float) -> void:
	_cam.position = pos
	_cam.fov = fov
	_cam.look_at(at, Vector3.UP)
	_cam.current = true

func _area(n: String):
	for a in _scene.plan_areas:
		if a.area_name == n:
			return a
	return null

func _street(a, name: String, tag: String, back: float, side: float, h: float) -> Array:
	var out : Vector3 = a.poi[name]["out"]
	var front : Vector3 = a.poi[name]["pos"]
	var along := Vector3(-out.z, 0.0, out.x)
	return [tag, front + out * back + along * side + Vector3(0, h, 0), front + Vector3(0, 4.0, 0), 62.0]

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var uh = _area("Union Hill")
		var sd = _area("Stadium")
		var cp = _area("Campus")
		var uc : Vector3 = Vector3(uh.bbox.get_center().x, 0, uh.bbox.get_center().y)
		var sc : Vector3 = Vector3(sd.bbox.get_center().x, 0, sd.bbox.get_center().y)
		var con : Vector3 = sd.poi["Bluffside Stadium Concessions"]["pos"]
		_shots = [
			["plan_aerial", Vector3(-250, 1350, 900), Vector3(-150, 0, 150), 55.0],
			["plan_uh_aerial", uc + Vector3(80, 230, 260), uc, 50.0],
			_street(uh, "Circle Market", "plan_uh_circle", 16.0, 12.0, 2.2),
			_street(uh, "The Steeple Tavern", "plan_uh_tavern", 16.0, -12.0, 2.2),
			_street(uh, "Parkside Bakehouse", "plan_uh_bakery", 18.0, 14.0, 2.2),
			["plan_sd_aerial", sc + Vector3(160, 210, 260), sc + Vector3(40, 0, 0), 50.0],
			["plan_sd_rotunda", con + Vector3(-235, 6, -40), con + Vector3(-140, 14, 0), 60.0],
			_street(sd, "Bluffside Stadium Concessions", "plan_sd_concessions", 30.0, 10.0, 3.0),
			_street(cp, "Student Union Dock", "plan_cp_dock", 22.0, 10.0, 3.0),
			_street(cp, "Campus Farmers' Market", "plan_cp_market", 22.0, -10.0, 3.0),
			["fix_church", _church_view(uh)[0], _church_view(uh)[1], 62.0],
			["fix_roundabout", Vector3(-690, 6.0, 392), Vector3(-716, 1.5, 356), 62.0],
			["fill_campus_nw", Vector3(-470, 22, -150), Vector3(-511, 2, -232), 62.0],
			["fill_campus_drive", Vector3(-300, 21, 300), Vector3(-358, 12, 231), 62.0],
			["fill_edge_north", Vector3(150, 8, -330), Vector3(240, 2, -396), 62.0],
			["fix_uh_low", uc + Vector3(-20, 60, 200), uc, 55.0],
			["fix_admissions", _pad_view("Admissions")[0], _pad_view("Admissions")[1], 62.0],
			["fix_dining", _pad_view("Dining Commons")[0], _pad_view("Dining Commons")[1], 62.0],
			["fix_stadium_lot", con + Vector3(-60, 5.0, 150), con + Vector3(-60, 0, 20), 62.0],
		]
	if _f >= 10 and _i < _shots.size():
		if (_f - 10) % 14 == 0:
			var s = _shots[_i]
			_aim(s[1], s[2], s[3])
		elif (_f - 10) % 14 == 10:
			var img := root.get_texture().get_image()
			img.save_png(OUT + _shots[_i][0] + ".png")
			print("[shot] ", _shots[_i][0])
			_i += 1
	return _i >= _shots.size() and _f > 12

func _church_view(uh) -> Array:
	var bb : Rect2 = uh.bbox
	for b in uh.data["boxes"]:
		pass
	# the church green is at the south of Union Hill: look north at it from down the long road
	var plan : Dictionary = _scene._plan
	var g : Array = plan["union_hill"]["green"]
	var c := Vector2.ZERO
	for p in g:
		c += Vector2(p[0], p[1])
	c /= g.size()
	var y : float = _scene._hworld(c.x, c.y)
	return [Vector3(c.x + 25, y + 5.0, c.y + 70), Vector3(c.x, y + 4.0, c.y - 10)]

func _pad_view(name: String) -> Array:
	var pad : Dictionary = _scene._pads[name]
	var c := Vector2.ZERO
	var n := 0
	for poly in pad["polys"]:
		for q in poly:
			c += _scene._w(q.x, q.y)
			n += 1
	c /= n
	var best := Vector2.ZERO
	var bd := 1e9
	for sg in _scene._segs:
		var q2 := Geometry2D.get_closest_point_to_segment(c, sg[0], sg[1])
		if q2.distance_to(c) < bd and q2.distance_to(c) > 25.0:
			bd = q2.distance_to(c)
			best = q2
	var away := (best - c).normalized()
	var cam := best + away * 30.0
	var y : float = _scene._hworld(cam.x, cam.y)
	return [Vector3(cam.x, y + 5.0, cam.y), Vector3(c.x, _scene._hworld(c.x, c.y) + 3.0, c.y)]
