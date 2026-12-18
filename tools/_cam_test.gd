# The chase camera must never sit inside a building:  Godot --headless --path . -s res://tools/_cam_test.gd
# For every POI in both districts: park the car with its tail 2.5 m from the building front (camera would be behind
# it, i.e. inside the wall), let the camera settle, then check the camera point is not inside any solid and that the
# line from the car to the camera is clear.
extends SceneTree
var _s = null

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.skip_dressing = true
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n: await physics_frame

func _run() -> void:
	await _wait(5)
	var bad := 0; var n := 0
	for d in [_s.mill, _s.main_st]:
		if d == null: continue
		for name in d.poi:
			var out : Vector3 = d.poi[name]["out"]
			var front : Vector3 = d.to_global(d.poi[name]["pos"])
			var p : Vector3 = front + out * 2.6                 # on the sidewalk / kerb, tail to the building
			_s._spawn_van(p + Vector3(0, 0.8, 0), atan2(-out.x, -out.z))   # facing the street
			await _wait(60)
			var cam : Camera3D = _s._van._camera
			var cp : Vector3 = cam.global_position
			var sp : PhysicsDirectSpaceState3D = _s._van.get_world_3d().direct_space_state
			var pq := PhysicsPointQueryParameters3D.new()
			pq.position = cp; pq.collision_mask = 1; pq.exclude = [_s._van.get_rid()]
			var inside : bool = not sp.intersect_point(pq).is_empty()
			var rq := PhysicsRayQueryParameters3D.create(_s._van.global_position + Vector3.UP * 1.6, cp)
			rq.exclude = [_s._van.get_rid()]; rq.collision_mask = 1
			var blocked : bool = not sp.intersect_ray(rq).is_empty()
			n += 1
			if inside or blocked:
				bad += 1
				print("[cam]   BAD %-22s inside=%s blocked=%s cam %s" % [name, inside, blocked, str(cp.round())])
	print("[cam] %d spots, %d with the camera in a wall" % [n, bad])
	print("[cam] RESULT: %s" % ("ALL PASS" if bad == 0 else "FAIL"))
	quit(0 if bad == 0 else 1)
