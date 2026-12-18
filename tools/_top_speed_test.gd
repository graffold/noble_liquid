# Top-speed / pull check (user 2026-10-31: "struggling to get over 60 mph, ~120 should be top")
#   Godot --headless --fixed-fps 60 --path . -s res://tools/_top_speed_test.gd [-- cars=0,6,4] [-- secs=40]
# Floors each car (empty and as spawned) down the drag strip's run-out and prints time to 60/80/100/120 and the speed reached.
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

func _spd(v) -> float:
	return Vector2(v.velocity.x, v.velocity.z).length() / MPH

func _run() -> void:
	await _wait(5)
	_s._on_pack_cancelled()
	await _wait(5)
	_s._toggle_drag()
	await _wait(10)
	# open road: clear every wall so a long pull is not cut short
	for w in get_nodes_in_group("wall"):
		w.queue_free()
	var cars : Array = range(11)
	var secs := 40.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("cars="):
			cars = Array(a.substr(5).split(",")).map(func(x): return int(x))
		if a.begins_with("secs="):
			secs = float(a.substr(5))
	print("car               load     lb   | cap mph | 0-60   0-80   0-100  0-120 | mph after %.0f s" % secs)
	for car in cars:
		for empty in [true, false]:
			for a in ["gas", "brake", "move_left", "move_right", "handbrake"]:
				Input.action_release(a)
			_s._vehicle_index = car
			_s._spawn_van()
			await _wait(4)
			var v = _s._van
			if empty:
				v.vehicle.pallets.clear()
				v.refresh()
			await _wait(30)
			var marks := {60.0: -1.0, 80.0: -1.0, 100.0: -1.0, 120.0: -1.0}
			Input.action_press("gas")
			var t := 0.0
			while t < secs:
				Input.action_release("move_left"); Input.action_release("move_right")
				var yaw : float = wrapf(v.rotation.y, -PI, PI)
				if yaw > 0.01: Input.action_press("move_right", clampf(yaw * 1.5, 0.0, 1.0))
				elif yaw < -0.01: Input.action_press("move_left", clampf(-yaw * 1.5, 0.0, 1.0))
				await physics_frame
				t += 1.0 / 60.0
				for m in marks:
					if marks[m] < 0.0 and _spd(v) >= m:
						marks[m] = t
			Input.action_release("gas")
			var f := func(x): return "%5.1f " % x if x >= 0.0 else "  -   "
			print("%-16s  %-6s %5.0f | %6.0f  | %s %s %s %s | %5.0f" % [v.vehicle.spec().display_name, "empty" if empty else "loaded",
				v._h.get("total_weight", 0.0), v._h["top_speed"] / MPH, f.call(marks[60.0]), f.call(marks[80.0]), f.call(marks[100.0]), f.call(marks[120.0]), _spd(v)])
	quit()
