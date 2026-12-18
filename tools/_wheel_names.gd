extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f == 5:
		_s._vehicle_index = 9
		_s._spawn_van()
	if _f == 10:
		Input.action_press("gas")
	if _f == 100:
		for sw in _s._van._spin_wheels:
			var wn : Node3D = sw["node"]
			print("[w] ", wn.name, " parent ", wn.get_parent().name, " local ", _s._van.to_local(wn.global_position).snapped(Vector3(0.01,0.01,0.01)), " axis ", sw["axis"], " r ", snappedf(sw["r"], 0.01), " sgn ", sw["sgn"], " ang ", snappedf(sw["ang"], 0.01))
		return true
	return false
