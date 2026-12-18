# Handling-pad test (real driving physics, an autopilot driver):
#   Godot --headless --fixed-fps 60 --path . -s res://tools/_handling_test.gd [-- all] [cars=0,6]
# Starters by default (Velvet Bubble, Zeta-GRM, All Purpose) x loads (empty / 4 BBL low / 4 BBL tall / 8 BBL):
#   SKIDPAD   speed ramps up on the 200 ft circle until the car can't hold the lane → max cornering g
#   SLALOM    entry 25..60 mph → fastest run with no cones hit (and its time)
#   LANE CHG  entry 25..60 mph, off the gas at the entry gate (ISO) → fastest clean pass
#   HAIRPIN   45 mph approach, hard brake INSIDE the box mid-turn → held it / spun, off-lane, exit mph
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
const LOADS := [["empty", 0.0, 0.0], ["4 BBL low", 1300.0, 0.12], ["4 BBL tall", 1300.0, 0.75], ["8 BBL full", 2580.0, 0.45]]
var _s = null
var _pad = null
var _dt := 1.0 / 60.0
var _spills := 0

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

func _speed(v) -> float:
	return Vector2(v.velocity.x, v.velocity.z).length()

## Pure-pursuit steering toward a look-ahead point on the line + a speed controller.
## brake_force > 0 forces that much brake (ignores the speed target).
func _drive(v, line: Array, i_hint: int, v_target: float, brake_force: float = 0.0) -> int:
	var p : Vector3 = v.global_position
	var bi := i_hint
	var bd := INF
	for i in range(maxi(i_hint - 5, 0), mini(i_hint + 60, line.size())):
		var d : float = Vector2(p.x - line[i].x, p.z - line[i].z).length_squared()
		if d < bd:
			bd = d; bi = i
	var look : float = maxf(4.0, _speed(v) * 0.38)
	var ti := bi
	var acc := 0.0
	while ti < line.size() - 1 and acc < look:
		acc += Vector2(line[ti + 1].x - line[ti].x, line[ti + 1].z - line[ti].z).length()
		ti += 1
	var to : Vector3 = line[ti] - p
	to.y = 0.0
	var f : Vector3 = -v.global_transform.basis.z
	f.y = 0.0
	var ang : float = f.normalized().signed_angle_to(to.normalized(), Vector3.UP)   # + = target to the LEFT
	var s : float = clampf(ang * 2.6, -1.0, 1.0)
	if s > 0.0:
		Input.action_release("move_right"); Input.action_press("move_left", s)
	else:
		Input.action_release("move_left"); Input.action_press("move_right", -s)
	if brake_force > 0.0:
		Input.action_release("gas"); Input.action_press("brake", brake_force)
	else:
		var e : float = v_target - _speed(v)
		if e >= 0.0:
			Input.action_release("brake"); Input.action_press("gas", clampf(e * 0.6, 0.0, 1.0))
		else:
			Input.action_release("gas")
			if e < -0.8:
				Input.action_press("brake", clampf(-e * 0.3, 0.0, 1.0))
			else:
				Input.action_release("brake")
	return bi

## Resample a polyline to ~1 m spacing (smooth pursuit + a usable progress index).
func _dense(pts: Array) -> Array:
	var out : Array = []
	for k in pts.size() - 1:
		var a : Vector3 = pts[k]
		var b : Vector3 = pts[k + 1]
		var n : int = maxi(int(a.distance_to(b)), 1)
		for j in n:
			out.append(a.lerp(b, float(j) / float(n)))
	out.append(pts[pts.size() - 1])
	return out

func _fresh(car: int, ld: Array, station: int):
	_release()
	_s._vehicle_index = car
	_pad.select(station)
	var sp : Dictionary = _pad.spawn_for(station)
	_s._start = sp["pos"]
	_s._start_yaw = sp["yaw"]
	_s._spawn_van()
	await _wait(4)
	var v = _s._van
	v.vehicle.pallets.clear()
	if ld[1] > 0.0:
		v.vehicle.add_pallet(FakePallet.new(ld[1], ld[2]))
	v.refresh()
	_spills = 0
	v.load_spilled.connect(func(_x): _spills += 1)
	await _wait(30)
	return v

# ── SKIDPAD: ramp the speed until the lane can't be held ──
func _skidpad(car: int, ld: Array) -> String:
	var v = await _fresh(car, ld, 1)
	var line : Array = _pad.ideal_line(1)
	line = line + line + line + line + line + line          # many laps
	var i := 0
	var tgt := 8.0
	var best_g := 0.0
	var max_tip := 0.0
	var t := 0.0
	var out_t := 0.0
	while t < 140.0:
		i = _drive(v, line, i, tgt)
		if i > line.size() - 80:
			i -= 361 * 2                                     # wrap back two laps (same circle)
		await physics_frame
		t += _dt
		var rel : Vector3 = v.global_position - _pad.SKID_C
		var off : float = absf(Vector2(rel.x, rel.z).length() - _pad.SKID_R)
		if off <= _pad.SKID_LANE:
			var sp : float = _speed(v)
			best_g = maxf(best_g, sp * sp / _pad.SKID_R / 9.81)
			out_t = 0.0
		else:
			out_t += _dt
			if out_t > 1.5 and t > 8.0:
				break                                        # can't hold the lane any more
		max_tip = maxf(max_tip, v.tip_risk)
		if t > 6.0:
			tgt += 0.12 * _dt * 6.0                          # ramp the target speed ~0.7 mph/s
	_release()
	return "%.2f g @ %2.0f mph · tip %3d%% · spills %d" % [best_g, sqrt(best_g * 9.81 * _pad.SKID_R) / MPH, int(max_tip * 100.0), _spills]

# ── SLALOM / LANE CHANGE: fastest clean entry speed ──
func _gates(car: int, ld: Array, station: int) -> String:
	var line : Array = _dense(_pad.ideal_line(station))
	var key : String = "slalom" if station == 2 else "lane"
	var best := ""
	var best_mph := 0.0
	var worst_tip := 0.0
	var spills_total := 0
	for mph in [25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 55.0, 60.0]:
		var v = await _fresh(car, ld, station)
		_pad.results.erase(key)
		var i := 0
		var t := 0.0
		var entered := false
		while t < 40.0:
			var coast : bool = station == 3 and v.global_position.z <= _pad.LC_Z0
			if coast:
				entered = true
			i = _drive(v, line, i, (0.0 if coast else mph * MPH))
			if coast:
				Input.action_release("gas"); Input.action_release("brake")   # ISO: off the gas through the test
			await physics_frame
			t += _dt
			if _pad.results.has(key) or i >= line.size() - 2:
				break
		_release()
		var r : Dictionary = _pad.results.get(key, {})
		spills_total += _spills
		if r.is_empty():
			continue
		worst_tip = maxf(worst_tip, r["max_tip"])
		if r["cones"] == 0 and r["spills"] == 0:
			best_mph = mph
			best = "clean @ %2.0f mph in %.2f s" % [r["entry_mph"], r["time_s"]]
	if best == "":
		best = "never clean"
	return "%-26s · tip %3d%% · spills %d" % [best, int(worst_tip * 100.0), spills_total]

# ── HAIRPIN: fast approach, brake hard inside the box, see if it holds ──
func _hairpin(car: int, ld: Array) -> String:
	var v = await _fresh(car, ld, 4)
	_pad.results.erase("hairpin")
	var line : Array = _pad.ideal_line(4)
	var i := 0
	var t := 0.0
	while t < 40.0:
		var in_box : bool = i >= _pad._hp_turn_i and i <= _pad._hp_brake_end_i
		var past_box : bool = i > _pad._hp_brake_end_i
		var tgt : float = 45.0 * MPH
		if past_box:
			tgt = 22.0 * MPH
		# trail-brake: hard on the brakes INSIDE the box, easing off as it reaches ~25 mph
		var bf : float = clampf((_speed(v) - 25.0 * MPH) / (6.0 * MPH), 0.0, 1.0) if in_box else 0.0
		i = _drive(v, line, i, tgt, bf)
		await physics_frame
		t += _dt
		if _pad.results.has("hairpin") or i >= line.size() - 2:
			break
	_release()
	var r : Dictionary = _pad.results.get("hairpin", {})
	if r.is_empty():
		return "did not finish (left the course)"
	return "in %2.0f → min %2.0f → out %2.0f mph · %s · off-lane %d · tip %3d%% · spills %d" % [
		r["entry_mph"], r["min_mph"], r["exit_mph"], "SPUN" if r["spun"] else "held", r["off_lane"], int(r["max_tip"] * 100.0), r["spills"]]

func _run() -> void:
	await _wait(5)
	_s._on_pack_cancelled()
	await _wait(10)
	_pad = _s._pad
	_dt = 1.0 / Engine.physics_ticks_per_second
	var cars : Array = [0, 6, 4]
	var args := OS.get_cmdline_user_args()
	if "all" in args:
		cars = range(_s.VDB.all_types().size())
	for a in args:
		if a.begins_with("cars="):
			cars = Array(a.substr(5).split(",")).map(func(x): return int(x))
	for car in cars:
		print("\n== %s (%s, pallet %.0f in up)" % [_s.VDB.at(car).display_name, _s.VDB.at(car).drivetrain, DeliveryVehicle.bed_floor_m(_s.VDB.at(car)) / 0.0254])
		for ld in LOADS:
			print("  %-10s SKIDPAD  %s" % [ld[0], await _skidpad(car, ld)])
			print("  %-10s SLALOM   %s" % ["", await _gates(car, ld, 2)])
			print("  %-10s LANE CHG %s" % ["", await _gates(car, ld, 3)])
			print("  %-10s HAIRPIN  %s" % ["", await _hairpin(car, ld)])
	print("\n[HANDLING] DONE")
	quit()
