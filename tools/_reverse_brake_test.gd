# Reverse pull-away + braking check (user 2026-10-31: "reverse is slow to get moving", "brakes need to slow faster")
#   Godot --headless --fixed-fps 60 --path . -s res://tools/_reverse_brake_test.gd [-- cars=0,6,4]
# For each car, empty and as spawned (with its load): hold brake from a standstill for 3 s and log reverse mph,
# then floor it to 60 mph and brake to a stop (feet).
extends SceneTree

const MPH := 0.44704
var _s = null

func _initialize() -> void:
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _release() -> void:
	for a in ["gas", "brake", "move_left", "move_right", "handbrake"]:
		Input.action_release(a)

func _spd(v) -> float:
	return Vector2(v.velocity.x, v.velocity.z).length() / MPH

func _fresh(car: int, empty: bool):
	_release()
	_s._vehicle_index = car
	_s._spawn_van()
	await _wait(4)
	var v = _s._van
	if empty:
		v.vehicle.pallets.clear()
		v.refresh()
	await _wait(30)
	return v

func _run() -> void:
	await _wait(5)
	_s._on_pack_cancelled()
	await _wait(5)
	_s._toggle_drag()
	await _wait(10)
	var cars : Array = [0, 6, 4]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("cars="):
			cars = Array(a.substr(5).split(",")).map(func(x): return int(x))
	for car in cars:
		for empty in [true, false]:
			var v = await _fresh(car, empty)
			var line := "%-16s %-6s %5.0f lb | reverse mph @0.5/1/2/3 s:" % [v.vehicle.spec().display_name, "empty" if empty else "loaded", v._h.get("total_weight", 0.0)]
			Input.action_press("brake")
			var t := 0
			for mark in [30, 60, 120, 180]:
				await _wait(mark - t)
				t = mark
				line += " %4.1f" % _spd(v)
			_release()
			await _wait(120)
			v = await _fresh(car, empty)
			Input.action_press("gas")
			var n := 0
			while _spd(v) < 60.0 and n < 1800:
				await physics_frame
				n += 1
			var p0 : Vector3 = v.global_position
			Input.action_release("gas")
			Input.action_press("brake")
			n = 0
			while v.velocity.dot(-v.global_transform.basis.z) > 0.5 and n < 1200:
				await physics_frame
				n += 1
			var ft : float = Vector2(v.global_position.x - p0.x, v.global_position.z - p0.z).length() * 3.28084
			_release()
			print(line + " | 60-0: %.0f ft (brake %.1f m/s2)" % [ft, v._h["brake_decel"]])
	quit()
