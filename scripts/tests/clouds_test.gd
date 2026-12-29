# clouds_test.gd: headless. Both driving maps have clouds in a sky you can see, near enough for the car's camera.
# Run: godot --headless --path <project> --script res://scripts/tests/clouds_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	for map in ["heights2", "maple_meadows"]:
		var s = load("res://scenes/%s.tscn" % map).instantiate()
		root.add_child(s)
		for i in 3:
			await process_frame
		var clouds : MeshInstance3D = s.get_node_or_null("Clouds")
		_check(clouds != null and clouds.mesh != null, "%s has clouds" % map)
		if clouds != null and clouds.mesh != null:
			var put : Array = clouds.mesh.surface_get_arrays(0)
			var at : PackedVector3Array = put[Mesh.ARRAY_VERTEX]
			var spread : PackedFloat32Array = put[Mesh.ARRAY_CUSTOM0]
			var cam : Camera3D = s._van.get("_camera")
			var near_enough := true
			var above := true
			for i in at.size():
				near_enough = near_enough and at[i].length() + absf(spread[i * 3]) < cam.far
				above = above and at[i].y > 0.0
			_check(clouds.mesh.get_surface_count() == 1 and at.size() >= 20 * 6, "%s: %d clouds, drawn in one go" % [map, at.size() / 6.0])
			_check(near_enough, "%s: the car's camera sees that far" % map)
			_check(above, "%s: they are all above the horizon" % map)
			_check(clouds.material_override.get_shader_parameter("sheet") != null, "%s: the cloud pictures load" % map)
		for n in s.get_children():
			if n is WorldEnvironment:
				_check(n.environment.fog_sky_affect == 0.0, "%s: the haze doesn't hide the sky" % map)
		s.queue_free()
		await process_frame
	print("clouds_test: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)
