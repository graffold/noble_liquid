# Performance test on the 1/4-mile drag strip, real driving physics:
#   Godot --headless --fixed-fps 60 --path . -s res://tools/_perf_test.gd [-- starters]
# Every car x load, two runs each (a driver holds it straight with small corrections):
#   run 1: full throttle to 60 mph  → 0-60, then full brake → 60-0 distance
#   run 2: full throttle to 100 mph → 0-100, then full brake → 100-0 distance
#          ("no 100" if the car can't reach it on the strip; "WALL" if it ran out of road)
# Loads are a FakePallet (weight + where the weight sits in the stack).
extends SceneTree

class FakePallet:
	var w : float
	var h : float
	func _init(weight: float, height: float) -> void:
		w = weight; h = height
	func total_weight() -> float:
		return w
	func center_of_mass() -> Dictionary:
		return {"weight": w, "x_bias": 0.0, "y_bias": 0.0, "height": h}

const MPH := 0.44704
const LOADS := [["empty", 0.0, 0.0], ["2 BBL", 650.0, 0.20], ["4 BBL low", 1300.0, 0.12], ["4 BBL tall", 1300.0, 0.75], ["8 BBL full", 2580.0, 0.45]]
var _s = null
var _dt := 1.0 / 60.0

func _initialize() -> void:
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _release() -> void:
	for a in ["gas", "brake", "move_left", "move_right", "handbrake"]:
		if InputMap.has_action(a):
			Input.action_release(a)

func _fwd(v) -> float:
	var f : Vector3 = -v.global_transform.basis.z
	f.y = 0.0
	return v.velocity.dot(f.normalized())

## A driver holding it straight down the strip (small corrections, like a real person).
func _hold_line(v) -> void:
	var s : float = clampf(0.08 * (v.global_position.x - 175.0) - 1.5 * wrapf(v.rotation.y, -PI, PI), -1.0, 1.0)
	if s > 0.0:
		Input.action_release("move_right"); Input.action_press("move_left", s)
	else:
		Input.action_release("move_left"); Input.action_press("move_right", -s)

func _fresh(car: int, ld: Array):
	_release()
	_s._vehicle_index = car
	_s._spawn_van()
	await _wait(4)
	var v = _s._van
	v.vehicle.pallets.clear()                         # the track spawns cars with its own test load
	if ld[1] > 0.0:
		v.vehicle.add_pallet(FakePallet.new(ld[1], ld[2]))
	v.refresh()
	await _wait(40)                                   # settle on the springs
	return v

## Floor it to `target_mph` (or until the strip runs short), then stop. Returns {t, dist_ft, from_mph, wall}.
func _pull(v, target_mph: float) -> Dictionary:
	Input.action_press("gas")
	var t := 0.0; var hit := -1.0
	var start : Vector3 = v.global_position
	while t < 45.0:
		_hold_line(v)
		await physics_frame
		t += _dt
		if _fwd(v) >= target_mph * MPH:
			hit = t; break
		if start.distance_to(v.global_position) > 1320.0 * 0.3048 + 150.0:
			break
	Input.action_release("gas")
	var from_mph : float = _fwd(v) / MPH
	Input.action_press("brake")
	var b0 : Vector3 = v.global_position
	var bt := 0.0
	var prev : float = _fwd(v)
	var wall := false
	while _fwd(v) > 0.5 and bt < 25.0:
		_hold_line(v)
		await physics_frame
		bt += _dt
		var now : float = _fwd(v)
		if "dbg" in OS.get_cmdline_user_args() and target_mph < 70.0 and int(bt * 60.0) % 10 == 0:
			print("   [dbg] %s bt %.2f fwd %.2f vel %.2f decel %.1f dist %.1f grounded %s rotY %.3f" % [v.vehicle.spec().display_name, bt, now, Vector2(v.velocity.x, v.velocity.z).length(), (prev - now) / _dt, b0.distance_to(v.global_position), v._ground_ok, v.rotation.y])
		if prev - now > 30.0 * _dt * 9.81:           # > 3 g in one frame = hit something, not braking
			wall = true
		prev = now
	if v.global_position.z <= _s._drag_end_z() + 2.0:
		wall = true
	_release()
	return {"t": hit, "dist_ft": b0.distance_to(v.global_position) / 0.3048, "from_mph": from_mph, "wall": wall}

func _run() -> void:
	await _wait(5)
	_s._on_pack_cancelled()
	await _wait(5)
	_s._toggle_drag()
	await _wait(10)
	_dt = 1.0 / Engine.physics_ticks_per_second
	var cars : Array = range(_s.VDB.all_types().size())
	if "starters" in OS.get_cmdline_user_args():
		cars = [0, 6, 4]    # Velvet Bubble (RWD), Zeta-GRM (FWD), All Purpose (AWD)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("cars="):
			cars = Array(a.substr(5).split(",")).map(func(x): return int(x))
	print("car                 load        |  0-60 s |  60-0 ft | 0-100 s | 100-0 ft | spills")
	for car in cars:
		for ld in LOADS:
			var v = await _fresh(car, ld)
			var spills := [0]
			v.load_spilled.connect(func(_x): spills[0] += 1)
			var a : Dictionary = await _pull(v, 60.0)
			v = await _fresh(car, ld)
			v.load_spilled.connect(func(_x): spills[0] += 1)
			var b : Dictionary = await _pull(v, 100.0)
			var b_txt : String
			if b["t"] < 0.0:
				b_txt = "no 100 (%.0f mph top)" % b["from_mph"]
			else:
				b_txt = "%6.2f  | %5.0f%s" % [b["t"], b["dist_ft"], " WALL" if b["wall"] else ""]
			print("%-18s  %-11s | %6.2f  | %6.0f%s  | %s | %d" % [
				v.vehicle.spec().display_name if ld[0] == "empty" else "", ld[0],
				a["t"], a["dist_ft"], " WALL" if a["wall"] else "", b_txt, spills[0]])
	print("[PERF] DONE")
	quit()
