# Can you get OUT of a drift? (user 2026-10-27: "once I go into a drift, I can't really get out of it")
#   Godot --headless --fixed-fps 60 --path . -s res://tools/_drift_exit_test.gd [-- cars=0,6,4] [-- trace]
# On the drag strip: floor it to 70 mph (entry=<mph>), hold the drift button with full lock + gas for 1 s (drift=<s>), then try
# ways out (each lets go of the drift button, which now ends the drift):
#   CATCH        — steer toward where the car is travelling with half throttle on (how you drive out of it)
#   COUNTERSTEER — the same, off the gas
#   LIFT         — let go of everything (wheel straight, off the gas)
#   HOLD         — keep the drift button + gas held, balancing ~35 deg of slide with the wheel (should SUSTAIN, bleeding speed)
#   KEEP         — let go of the drift button but stay on the gas and keep balancing (2026-10-31: the slide should CARRY on)
#   POWER        — let go of the drift button and floor it, steering the nose to where the car is going (drive out on full power)
#   FLOOR        — let go of the drift button, centre the wheel and floor it (no countersteer)
# Reports how long until the car is a normal grippy car again (drift mode off, slide < 8 deg).
extends SceneTree

const MPH := 0.44704
var _s = null
var _trace := false
var _entry_mph := 70.0
var _drift_s := 1.0       # seconds the drift button is held (drift=<s>)
var _hold_gain := -1.0     # hold=<gain> = fixed opposite lock instead of the balancing driver

func _initialize() -> void:
	_trace = "trace" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("hold="):
			_hold_gain = float(a.substr(5))
		if a.begins_with("entry="):
			_entry_mph = float(a.substr(6))
		if a.begins_with("drift="):
			_drift_s = float(a.substr(6))
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _release() -> void:
	for a in ["gas", "brake", "move_left", "move_right", "handbrake"]:
		Input.action_release(a)

func _steer(s: float) -> void:              # + = left (the van reads get_axis("move_right", "move_left"))
	Input.action_release("move_left"); Input.action_release("move_right")
	if s > 0.01:
		Input.action_press("move_left", clampf(s, 0.0, 1.0))
	elif s < -0.01:
		Input.action_press("move_right", clampf(-s, 0.0, 1.0))

## signed slide angle: + = travelling to the LEFT of where the nose points
func _slip(v) -> float:
	var f : Vector3 = -v.global_transform.basis.z
	f.y = 0.0
	var hv := Vector3(v.velocity.x, 0, v.velocity.z)
	if hv.length() < 1.0:
		return 0.0
	return f.normalized().signed_angle_to(hv.normalized(), Vector3.UP)

func _fresh(car: int):
	_release()
	_s._vehicle_index = car
	_s._spawn_van()
	await _wait(4)
	var v = _s._van
	v.vehicle.pallets.clear()
	v.refresh()
	await _wait(30)
	return v

func _drift_then(v, mode: String) -> Dictionary:
	Input.action_press("gas")
	var t := 0.0
	while Vector2(v.velocity.x, v.velocity.z).length() < _entry_mph * MPH and t < 30.0:
		_steer(clampf(-1.5 * wrapf(v.rotation.y, -PI, PI), -1.0, 1.0))
		await physics_frame
		t += 1.0 / 60.0
	var entry_mph : float = Vector2(v.velocity.x, v.velocity.z).length() / MPH
	Input.action_press("handbrake")
	_steer(1.0)
	await _wait(int(_drift_s * 60.0))
	if mode != "hold":
		Input.action_release("handbrake")     # letting go of the drift button ends the drift
	var kick_mph : float = Vector2(v.velocity.x, v.velocity.z).length() / MPH
	var nose0 : float = v.rotation.y
	if mode == "catch":
		Input.action_press("gas", 0.5)          # catch it with a bit of throttle on (how you drive out of a drift)
	elif mode == "power" or mode == "floor":
		Input.action_press("gas")               # floor it and drive out
	elif mode != "hold" and mode != "keep":
		Input.action_release("gas")
	var peak := 0.0
	var out_t := -1.0
	t = 0.0
	while t < 6.0:
		var sl : float = _slip(v)
		peak = maxf(peak, absf(sl))
		if mode == "countersteer" or mode == "catch" or mode == "power":
			_steer(clampf(sl * 2.5, -1.0, 1.0))     # point the nose where you're going
		elif mode == "hold" or mode == "keep":
			if _hold_gain < 0.0:     # hold=bal: a driver balancing ~35 deg of slide (steer into it when it straightens, catch it when it deepens)
				_steer(clampf(-signf(sl) * 3.0 * (deg_to_rad(35.0) - absf(sl)), -1.0, 1.0))
			else:
				_steer(clampf(sl * _hold_gain, -1.0, 1.0))     # on the gas, a little opposite lock: keep it sideways
		else:
			_steer(0.0)
		await physics_frame
		t += 1.0 / 60.0
		if _trace and int(t * 60.0) % 6 == 0:
			print("    t %.2f slip %+.0f deg  yaw %+.2f  drift %s catch %.2f hold %.2f  mph %.0f  at x %.0f z %.0f" % [t, rad_to_deg(sl), v._yaw_rate, v._drift_active, v._catch_amt, v._drift_hold, Vector2(v.velocity.x, v.velocity.z).length() / MPH, v.global_position.x, v.global_position.z])
		if not v._drift_active and absf(_slip(v)) < deg_to_rad(8.0):
			out_t = t
			break
		if (mode == "hold" and t >= 3.0) or (mode == "keep" and t >= 2.0):     # keep runs off the strip after ~2.5 s
			break
	_release()
	return {"entry": entry_mph, "kick": kick_mph, "peak": rad_to_deg(peak), "out": out_t,
		"mph": Vector2(v.velocity.x, v.velocity.z).length() / MPH, "nose": rad_to_deg(absf(wrapf(v.rotation.y - nose0, -PI, PI)))}

func _run() -> void:
	await _wait(5)
	_s._on_pack_cancelled()
	await _wait(5)
	_s._toggle_drag()
	await _wait(10)
	# the strip's low side walls are only 11 m off the centre line — a real slide reaches them. Clear them so
	# this measures the car, not the wall.
	for w in get_nodes_in_group("wall"):
		if w is Node3D and absf((w as Node3D).global_position.x - 175.0) > 9.0 and absf((w as Node3D).global_position.x - 175.0) < 13.0:
			w.queue_free()
	await _wait(2)
	var cars : Array = [0, 6, 4]    # Velvet Bubble (RWD), Zeta-GRM (FWD), All Purpose (AWD)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("cars="):
			cars = Array(a.substr(5).split(",")).map(func(x): return int(x))
	print("car                 exit          | entry |   after the drift     | peak slide | back to normal after | exit mph (kept) | nose turned")
	var worst := 0.0
	var modes : Array = ["keep"] if "only_keep" in OS.get_cmdline_user_args() else ["power", "floor", "catch", "countersteer", "lift", "hold", "keep"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("modes="):
			modes = Array(a.substr(6).split(","))
	for car in cars:
		for mode in modes:
			var v = await _fresh(car)
			var r : Dictionary = await _drift_then(v, mode)
			if mode != "hold" and mode != "keep":
				worst = maxf(worst, 99.0 if r["out"] < 0.0 else r["out"])
			print("%-18s  %-13s | %4.0f  | %8.0f mph          | %7.0f deg | %s | %4.0f (%3.0f%%)" % [v.vehicle.spec().display_name if mode == "power" else "",
				mode, r["entry"], r["kick"], r["peak"], (("%6.2f s" % r["out"]) if r["out"] >= 0.0 else "  STUCK (6 s+)") if mode != "hold" and mode != "keep" else (("held %s s+ (%.0f deg)" % ["2" if mode == "keep" else "3", rad_to_deg(absf(_slip(v)))]) if r["out"] < 0.0 else "lost it at %.2f s" % r["out"]), r["mph"], 100.0 * r["mph"] / maxf(r["entry"], 1.0)] + "  | %4.0f deg" % r["nose"])
	print("worst exit: %s" % ("STUCK" if worst > 50.0 else "%.2f s" % worst))
	quit()
