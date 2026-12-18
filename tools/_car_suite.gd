# Car test suite on the Bluffside campus terrain:  Godot --headless --path . -s res://tools/_car_suite.gd
#   STEER   every car x 5 spawn headings: exactly the 2 FRONT wheels (car frame) turn when steering
#   SPIN    every car: all 4 wheels roll while driving
#   PARKED  20 slope spots x random headings: all 4 tyres touch, body tilt == ground tilt (not flat)
#   HILLS   8 different hills: drive down from a standstill; tyre gaps every frame (floating = fail)
#   POWER   FWD / RWD / AWD with front or rear wheels forced off the ground: push only from driven wheels on it
extends SceneTree

var _s = null
var _fails : Array = []

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.skip_dressing = "bare" in OS.get_cmdline_user_args()
	print("== terrain: %s" % ("BARE (no trees / poles / walls / boulders)" if _s.skip_dressing else "dressed"))
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _spawn(car: int, pos: Vector3, yaw: float):
	_s._vehicle_index = car
	_s._spawn_van(pos, yaw)
	await _wait(2)
	return _s._van

func _release_all() -> void:
	for a in ["gas", "brake", "move_left", "move_right", "handbrake"]:
		if InputMap.has_action(a):
			Input.action_release(a)

func _fail(msg: String) -> void:
	_fails.append(msg)
	print("   FAIL ", msg)

# tread gap of every wheel (hub - radius along the body's down) vs the terrain
func _gaps(v) -> Dictionary:
	var out := {}
	for sw in v._spin_wheels:
		var wn : Node3D = sw["node"]
		var c : Vector3 = wn.global_position
		var low : Vector3 = c - Vector3(0, float(sw["r"]), 0)          # tyre bottom straight below the hub
		var lp : Vector3 = v.to_local(c)
		var key : String = ("f" if lp.z < 0.0 else "r") + ("l" if lp.x < 0.0 else "r")
		out[key] = low.y - _s._hworld(low.x, low.z)
	return out

# terrain tilt under the car's four wheel spots (what the body SHOULD be)
func _terrain_tilt(v) -> Vector2:
	var b : Basis = v.global_transform.basis
	var o : Vector3 = v.global_position
	var hl : float = v._axle_len * 0.5
	var hw : float = v._track * 0.5
	var h := func(lx, lz): var p : Vector3 = o + b * Vector3(lx, 0, lz); return _s._hworld(p.x, p.z)
	var fl : float = h.call(-hw, -hl); var fr : float = h.call(hw, -hl); var rl : float = h.call(-hw, hl); var rr : float = h.call(hw, hl)
	return Vector2(atan2((fl + fr) * 0.5 - (rl + rr) * 0.5, hl * 2.0), atan2((fr + rr) * 0.5 - (fl + rl) * 0.5, hw * 2.0))

func _shape_kind(r: Dictionary) -> String:
	var co = r.get("collider")
	if co == null: return "none"
	var sh = co.shape_owner_get_owner(co.shape_find_owner(r["shape"]))
	if sh is CollisionShape3D and sh.shape:
		var c : String = sh.shape.get_class()
		return {"HeightMapShape3D": "terrain", "CylinderShape3D": "tree/pole", "SphereShape3D": "boulder", "BoxShape3D": "wall/seat-wall"}.get(c, c)
	return "?"

func _whats_under(v) -> Dictionary:
	var out := {}
	var space = _s.get_world_3d().direct_space_state
	for sw in v._spin_wheels:
		var c : Vector3 = sw["node"].global_position
		var q := PhysicsRayQueryParameters3D.create(c + Vector3(0, 1.0, 0), c - Vector3(0, 3.0, 0))
		q.exclude = [v.get_rid()]
		var r = space.intersect_ray(q)
		if r: out[_shape_kind(r)] = true
	for i in v.get_slide_collision_count():
		var col = v.get_slide_collision(i)
		var co = col.get_collider()
		if co: out["hit:" + _shape_kind({"collider": co, "shape": col.get_collider_shape_index()})] = true
	return out

func _clear_spot(x: float, z: float, r: float) -> bool:
	# nothing but terrain in a box r x r round the spot, from the ground up (buildings, trees, poles, walls, boulders)
	var space = _s.get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(r * 2.0, 6.0, r * 2.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(Basis(), Vector3(x, _s._hworld(x, z) + 3.4, z))
	q.collision_mask = 1
	for hit in space.intersect_shape(q, 32):
		if _shape_kind(hit) != "terrain":
			return false
	return true

func _slope(x: float, z: float) -> Vector2:
	return Vector2(_s._hworld(x + 3, z) - _s._hworld(x - 3, z), _s._hworld(x, z + 3) - _s._hworld(x, z - 3)) / 6.0

func _run() -> void:
	await _wait(5)
	var ncars : int = 10
	var rng := RandomNumberGenerator.new(); rng.seed = 11
	var flat := Vector3.ZERO
	for t in 4000:                                                     # a flat, open spot for steer / spin / power
		var x := rng.randf_range(-300, 300); var z := rng.randf_range(-300, 300)
		if _slope(x, z).length() < 0.015 and _clear_spot(x, z, 25.0) and _clear_spot(x, z - 30.0, 10.0):
			flat = Vector3(x, _s._hworld(x, z), z); break

	# ── STEER + SPIN ─────────────────────────────────────────────────────────
	print("== STEER / SPIN (10 cars x 5 headings)")
	var steer_bad := 0
	for car in ncars:
		for yaw in [0.0, PI / 2, PI, -PI / 2, 0.65]:
			var v = await _spawn(car, flat, yaw)
			await _wait(10)
			var base := {}
			for sw in v._spin_wheels:
				var ax : Vector3 = v.global_transform.basis.inverse() * (sw["node"].global_transform.basis * sw["axis"])
				base[sw["node"]] = atan2(ax.x, ax.z)
			Input.action_press("move_left")
			await _wait(40)
			var turned : Array = []
			for sw in v._spin_wheels:
				var ax2 : Vector3 = v.global_transform.basis.inverse() * (sw["node"].global_transform.basis * sw["axis"])
				var d : float = absf(angle_difference(base[sw["node"]], atan2(ax2.x, ax2.z)))
				d = minf(d, absf(PI - d))                                   # an axle has no direction
				if d > deg_to_rad(5.0):
					var lp : Vector3 = v.to_local(sw["node"].global_position)
					turned.append(("F" if lp.z < 0.0 else "R") + ("L" if lp.x < 0.0 else "R"))
			_release_all()
			turned.sort()
			if turned != ["FL", "FR"]:
				steer_bad += 1
				_fail("steer: car %d (%s) heading %.0f deg turned %s" % [car, v.vehicle.spec().display_name, rad_to_deg(yaw), str(turned)])
		# spin: drive 1.5 s, every wheel must have rolled
		var v2 = await _spawn(car, flat, 0.0)
		await _wait(10)
		var prev := {}
		var turned := {}
		for sw in v2._spin_wheels:
			prev[sw["node"]] = float(sw["ang"]); turned[sw["node"]] = 0.0
		Input.action_press("gas")
		for f in 90:                                                   # add up the roll every frame (the angle wraps at 360)
			await physics_frame
			for sw in v2._spin_wheels:
				turned[sw["node"]] += absf(angle_difference(prev[sw["node"]], float(sw["ang"])))
				prev[sw["node"]] = float(sw["ang"])
		_release_all()
		var still := 0
		for sw in v2._spin_wheels:
			if turned[sw["node"]] < 3.0: still += 1
		if v2._spin_wheels.size() < 4 or still > 0:
			_fail("spin: car %d has %d wheels, %d not rolling" % [car, v2._spin_wheels.size(), still])
	print("   steer: %d / 50 bad    (spin checked on all 10 cars)" % steer_bad)
	if "steeronly" in OS.get_cmdline_user_args():
		print("== RESULT: %s" % ("ALL PASS" if _fails.is_empty() else "%d FAILS" % _fails.size()))
		quit()
		return

	# ── PARKED ON SLOPES ─────────────────────────────────────────────────────
	print("== PARKED on slopes (20 spots, random headings, car 0)")
	var spots : Array = []
	for t in 6000:
		var x := rng.randf_range(-420, 420); var z := rng.randf_range(-420, 420)
		var sl := _slope(x, z).length()
		if sl > 0.08 and sl < 0.45 and _clear_spot(x, z, 8.0):
			spots.append(Vector3(x, _s._hworld(x, z), z))
			if spots.size() >= 20: break
	var park_bad := 0
	var worst_gap := 0.0; var worst_tilt := 0.0
	for p in spots:
		var v = await _spawn(0, p, rng.randf_range(0, TAU))
		Input.action_press("brake")                                   # hold it (a 40% slope rolls otherwise)
		await _wait(80)
		_release_all()
		var g := _gaps(v)
		var mg := 0.0
		for k in g: mg = maxf(mg, absf(g[k]))
		var tt := _terrain_tilt(v)
		var te : float = maxf(absf((v._pitch - v._pin) - tt.x), absf((v._roll - v._rin) - tt.y))
		var contacts : int = 0
		for k in v._contact: contacts += int(v._contact[k])
		worst_gap = maxf(worst_gap, mg); worst_tilt = maxf(worst_tilt, te)
		var sl := _slope(p.x, p.z).length()
		if mg > 0.12 or te > deg_to_rad(2.5) or contacts < 4:
			park_bad += 1
			_fail("under=" + str(_whats_under(v).keys()) + "  parked: slope %.0f%%  gaps %s  tilt err %.1f deg  contacts %d  (pitch %.1f roll %.1f vs ground %.1f %.1f)" % [sl * 100, str(g.values().map(func(q): return snappedf(q, 0.01))), rad_to_deg(te), contacts, rad_to_deg(v._pitch), rad_to_deg(v._roll), rad_to_deg(tt.x), rad_to_deg(tt.y)])
	print("   parked: %d / %d bad, worst tyre gap %.2f m, worst tilt error %.1f deg" % [park_bad, spots.size(), worst_gap, rad_to_deg(worst_tilt)])

	# ── DRIVING DOWN HILLS ───────────────────────────────────────────────────
	print("== HILLS: driving down 8 different hills (cars 0, 1, 3, 6 = RWD/AWD/RWD/FWD mix)")
	var hills : Array = []
	for t in 20000:
		var x := rng.randf_range(-400, 400); var z := rng.randf_range(-400, 400)
		var g := _slope(x, z)
		if g.length() < 0.10: continue
		var d := -g.normalized()
		var ok := _clear_spot(x, z, 6.0)
		var drop := 0.0
		for k in range(1, 9):                                           # a 64 m run that keeps going down, no buildings
			var px : float = x + d.x * 8.0 * k; var pz : float = z + d.y * 8.0 * k
			if not ok or not _clear_spot(px, pz, 4.0) or _s._hworld(px, pz) > _s._hworld(x + d.x * 8.0 * (k - 1), z + d.y * 8.0 * (k - 1)) + 0.2:
				ok = false; break
		if ok:
			var far := true
			for hh in hills: far = far and Vector2(hh[0].x - x, hh[0].z - z).length() > 90.0
			if far:
				hills.append([Vector3(x, _s._hworld(x, z), z), atan2(-d.x, -d.y), g.length()])
				if hills.size() >= (10 if "allcars" in OS.get_cmdline_user_args() else 8): break
	var hill_bad := 0
	var cars : Array = range(10) if "allcars" in OS.get_cmdline_user_args() else [0, 1, 3, 6]
	for hi in hills.size():
		var hh : Array = hills[hi]
		var car : int = cars[hi % cars.size()]
		var v = await _spawn(car, hh[0], hh[1])
		await _wait(30)
		Input.action_press("gas")
		var seen := {}
		var scrape := 0
		var frames := 0; var float_frames := 0; var air_frames := 0; var max_gap := 0.0; var max_air := 0.0; var max_te := 0.0
		for f in 240:
			await physics_frame
			var wu := _whats_under(v)
			for kk in wu: seen[kk] = true
			if wu.has("hit:terrain"): scrape += 1
			var g := _gaps(v)
			var lo := 99.0; var hi_g := -99.0
			for k in g: lo = minf(lo, g[k]); hi_g = maxf(hi_g, g[k])
			if ("trace=%d" % hi) in OS.get_cmdline_user_args() and f >= 33 and f < 60:
				var det := []
				for sw in v._spin_wheels:
					var c : Vector3 = sw["node"].global_position
					var lp : Vector3 = v.to_local(c)
					det.append("%s%s z%.2f hubY-gnd %.2f r %.2f" % ["f" if lp.z < 0 else "r", "l" if lp.x < 0 else "r", lp.z, c.y - _s._hworld(c.x, c.z), float(sw["r"])])
				print("      W f%d pitch %.1f tgt %.1f terr %.1f  rays F %.2f R %.2f (vs car %.2f) axle %.2f  %s" % [f, rad_to_deg(v._pitch), rad_to_deg(v._pitch_tgt), rad_to_deg(v._terr_pitch), v._front_y, v._rear_y, v.global_position.y, v._axle_len, str(det)])
			if ("trace=%d" % hi) in OS.get_cmdline_user_args() and f < 60 and f % 3 == 0:
				var tt0 := _terrain_tilt(v)
				print("      A f%3d %3.0f mph  pitch %5.1f (ground %5.1f)  gaps %s  contact %s  ok %s  car-ground %.2f  vy %.1f  scrape %s" % [f, Vector2(v.velocity.x, v.velocity.z).length() * 2.237,
					rad_to_deg(v._pitch - v._pin), rad_to_deg(tt0.x), str(g.values().map(func(q): return snappedf(q, 0.01))), str(v._contact.values().map(func(q): return int(q))), v._ground_ok, v.global_position.y - v._ground_y, v.velocity.y, _whats_under(v).has("hit:terrain")])
			if lo > 0.15:                                                    # all four off the ground = a jump
				air_frames += 1; max_air = maxf(max_air, lo)
				continue
			frames += 1
			max_gap = maxf(max_gap, hi_g)
			if hi_g > 0.15: float_frames += 1                                # touching, but a wheel hangs
			var tt := _terrain_tilt(v)
			if ("trace=%d" % hi) in OS.get_cmdline_user_args() and f % 6 == 0:
				print("      f%3d %3.0f mph  pitch %5.1f (ground %5.1f)  roll %5.1f (ground %5.1f)  gaps %s  contact %s  ok %s  car-ground %.2f  scrape %s" % [f, Vector2(v.velocity.x, v.velocity.z).length() * 2.237,
					rad_to_deg(v._pitch - v._pin), rad_to_deg(tt.x), rad_to_deg(v._roll - v._rin), rad_to_deg(tt.y), str(g.values().map(func(q): return snappedf(q, 0.01))),
					str(v._contact.values().map(func(q): return int(q))), v._ground_ok, v.global_position.y - v._ground_y, _whats_under(v).has("hit:terrain")])
			max_te = maxf(max_te, maxf(absf((v._pitch - v._pin) - tt.x), absf((v._roll - v._rin) - tt.y)))
		_release_all()
		var spd : float = Vector2(v.velocity.x, v.velocity.z).length() * 2.237
		var line := "hill %d (%s, slope %.0f%%): %d frames grounded, max tyre gap %.2f m, %d frames a tyre hung >15 cm, tilt err %.1f deg, airborne %d frames (max %.2f m), end %.0f mph, body scraped the ground %d frames, met %s" % [
			hi, v.vehicle.spec().display_name, hh[2] * 100, frames, max_gap, float_frames, rad_to_deg(max_te), air_frames, max_air, spd, scrape, str(seen.keys())]
		if float_frames > 6 or air_frames > 12:
			hill_bad += 1
			_fail(line)
		else:
			print("   ok   " + line)
	print("   hills: %d / %d bad" % [hill_bad, hills.size()])

	# ── DRIVETRAIN POWER ─────────────────────────────────────────────────────
	print("== POWER: speed after 1.2 s of gas with wheels forced off the ground")
	var reps := {}
	for car in ncars:
		var vt = _s.VDB.at(car)
		var dv = load("res://scripts/logistics/delivery_vehicle.gd").new(vt.display_name)
		var dtn : String = dv.spec().drivetrain
		if not reps.has(dtn): reps[dtn] = car
	for dtn in ["FWD", "RWD", "AWD"]:
		if not reps.has(dtn):
			print("   (no %s car in the garage)" % dtn); continue
		var res := {}
		for case in ["all on", "fronts off", "rears off"]:
			var v = await _spawn(reps[dtn], flat, 0.0)
			await _wait(20)
			v.debug_contact = {} if case == "all on" else ({"fl": false, "fr": false} if case == "fronts off" else {"rl": false, "rr": false})
			Input.action_press("gas")
			await _wait(72)
			_release_all()
			res[case] = Vector2(v.velocity.x, v.velocity.z).length() * 2.237
		var full : float = maxf(res["all on"], 0.1)
		var fo : float = res["fronts off"] / full; var ro : float = res["rears off"] / full
		print("   %s (%s): all on %.0f mph, fronts off %.0f mph (%.0f%%), rears off %.0f mph (%.0f%%)" % [dtn, _s._van.vehicle.spec().display_name, res["all on"], res["fronts off"], fo * 100, res["rears off"], ro * 100])
		var want : Array = {"FWD": [0.0, 1.0], "RWD": [1.0, 0.0], "AWD": [0.5, 0.5]}[dtn]
		if absf(fo - want[0]) > 0.15 or absf(ro - want[1]) > 0.15:
			_fail("power: %s fronts-off %.0f%% (want %.0f%%), rears-off %.0f%% (want %.0f%%)" % [dtn, fo * 100, want[0] * 100, ro * 100, want[1] * 100])

	print("== RESULT: %s" % ("ALL PASS" if _fails.is_empty() else "%d FAILS" % _fails.size()))
	quit()
