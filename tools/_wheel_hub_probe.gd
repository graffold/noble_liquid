# Is each imported wheel's pivot at its hub? Prints pivot-vs-mesh-centre offset per car.
extends SceneTree
var _s = null
var _f := 0
var _car := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f % 20 == 5:
		var v = _s._van
		if v and not v._spin_wheels.is_empty():
			var offs : Array = []
			for sw in v._spin_wheels:
				var wn : Node3D = sw["node"]
				var ab : AABB = v._scene_aabb(wn, wn.global_transform)
				offs.append(snappedf((ab.get_center() - wn.global_position).length(), 0.01))
			print("[hub] car %d %s  r %.2f  pivot->mesh centre %s" % [_car, v.vehicle.spec().display_name if v.vehicle.spec().get("display_name") else "", v._spin_wheels[0]["r"], str(offs)])
		else:
			print("[hub] car %d: no spin wheels" % _car)
		_car += 1
		if _car >= 10:
			return true
		_s._vehicle_index = _car
		_s._spawn_van()
	return false
