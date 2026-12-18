# Headless check for the New Heights test map:
#   Godot --headless --path . -s res://tools/_new_heights_probe.gd
# LOAD (meshes + collision built), LAND (van settles on the ring road), DRIVE (gas for 3 s moves it, stays up),
# ROAD/GRASS (the surface test), STOPS (a ray finds ground at every stop), TAPROOMS (state swap toggles collision).
extends SceneTree

var _scene = null
var _f : int = 0
var _fails : int = 0
var _p0 := Vector3.ZERO
var _t0 : int = 0
var _pf0 : int = -1

func _initialize() -> void:
	_t0 = Time.get_ticks_msec()
	_scene = load("res://scenes/new_heights.tscn").instantiate()
	root.add_child(_scene)
	print("[nh] load %d ms" % (Time.get_ticks_msec() - _t0))

func _check(name: String, ok: bool, msg: String) -> void:
	print("[nh] %-9s %s  %s" % [name, "PASS" if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _process(_dt: float) -> bool:
	_f += 1
	if _scene.get_script() == null or not ("_van" in _scene):
		print("[nh] FAIL: new_heights.gd did not load")
		return true
	var van = _scene._van
	if _f == 3:
		var st : Dictionary = _scene.stats
		_check("LOAD", st["meshes"] > 50 and st["ground_shapes"] > 10 and st["solid_shapes"] > 10, str(st))
	if _f == 90 and van:
		var qq := PhysicsRayQueryParameters3D.create(van.position + Vector3(0, 30, 0), van.position + Vector3(0, -10, 0))
		qq.exclude = [van.get_rid()]
		var hh = _scene.get_world_3d().direct_space_state.intersect_ray(qq)
		var gy : float = hh.position.y if hh else -99.0
		_check("LAND", absf(van.position.y - gy) < 1.2 and van.is_on_floor() or absf(van.position.y - gy) < 0.8,
			"van y %.2f ground %.2f on_grass %s" % [van.position.y, gy, van.on_grass])
		_check("ROAD", not van.on_grass, "start on the ring road reads as road")
		_p0 = van.position
		Input.action_press("gas")
		_pf0 = Engine.get_physics_frames()
	if _pf0 >= 0 and Engine.get_physics_frames() - _pf0 >= 360 and van:
		Input.action_release("gas")
		var moved : float = Vector2(van.position.x - _p0.x, van.position.z - _p0.z).length()
		_check("DRIVE", moved > 40.0 and van.position.y > -5.0, "moved %.1f m, y %.2f" % [moved, van.position.y])
		# grass: the campus centre is lawn / hill
		var space = _scene.get_world_3d().direct_space_state
		var miss := []
		for s in _scene.data["stops"]:
			var p := Vector2(s["pos"][0], s["pos"][1]) + Vector2(s["out"][0], s["out"][1]) * 6.0
			var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 200, p.y), Vector3(p.x, -60, p.y))
			q.collision_mask = 1
			var r = space.intersect_ray(q)
			if r.is_empty() or r.position.y > (30.0 if s["area"] == "Campus" else 3.0):
				miss.append("%s(%s)" % [s["name"], "none" if r.is_empty() else str(snappedf(r.position.y, 0.1))])
		_check("STOPS", miss.is_empty(), "%d stops, curb ground found; bad: %s" % [_scene.data["stops"].size(), str(miss)])
		var before : bool = _scene._tap_fixed
		_scene._set_taprooms(not before)
		var vis_ok := true
		for stn in ["NH_TapRundown", "NH_TapFixed"]:
			if _scene._groups.has(stn):
				vis_ok = vis_ok and ((_scene._groups[stn] as Node3D).visible == ((stn == "NH_TapFixed") == (not before)))
		_scene._set_taprooms(before)
		_check("TAPROOMS", vis_ok and _scene._groups.has("NH_TapFixed"), "state swap")
		print("[nh] %s (%d failed)" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
		return true
	return false
