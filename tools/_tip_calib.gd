# Tipping calibration on flat campus ground:  Godot --headless --path . -s res://tools/_tip_calib.gd
# Each car: build speed in a straight line, then full lock for 3 s. Prints the peak and
# steady lateral load (m/s^2) and the tip risk, EMPTY and with a 1300 lb (4 BBL) load
# packed LOW and TALL — an empty car must never tip; a tall load on a high bed should.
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

var _s = null

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.skip_dressing = true
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _release() -> void:
	for a in ["gas", "brake", "move_left", "move_right", "handbrake"]:
		if InputMap.has_action(a):
			Input.action_release(a)

func _slope(x: float, z: float) -> float:
	return Vector2(_s._hworld(x + 1.0, z) - _s._hworld(x - 1.0, z), _s._hworld(x, z + 1.0) - _s._hworld(x, z - 1.0)).length() * 0.5

func _run() -> void:
	await _wait(5)
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var spot := Vector3.ZERO
	var best := 99.0
	for t in 6000:
		var x := rng.randf_range(-300, 300); var z := rng.randf_range(-300, 300)
		var worst := 0.0
		for dx in [-40.0, 0.0, 40.0]:
			for dz in [-40.0, 0.0, 40.0]:
				worst = maxf(worst, _slope(x + dx, z + dz))
		if worst < best:
			best = worst; spot = Vector3(x, _s._hworld(x, z), z)
	print("flat spot ", spot, " worst slope ", best)
	var cars := [0, 1, 4, 6, 7, 8, 9]   # Velvet, Gale, All Purpose, Zeta, Mid-Knight, Vector, Tsunami
	for car in cars:
		for load in [["empty", -1.0], ["low", 0.12], ["tall", 0.75]]:
			_release()
			_s._vehicle_index = car
			_s._spawn_van(spot, 0.0)
			await _wait(3)
			var v = _s._van
			if load[1] >= 0.0:
				v.vehicle.add_pallet(FakePallet.new(1300.0, load[1]))
				v.refresh()
			await _wait(20)
			Input.action_press("gas")
			await _wait(90)                       # ~1.5 s run-up
			Input.action_press("move_left")
			var peak := 0.0; var sum := 0.0; var n := 0; var pr := 0.0; var spills := 0
			var cb := func(_s2): spills += 1
			v.load_spilled.connect(cb)
			for f in 180:
				await physics_frame
				peak = maxf(peak, v.lat_accel); pr = maxf(pr, v.tip_risk)
				if f > 60:
					sum += v.lat_accel; n += 1
			_release()
			var hv : Vector3 = v.velocity; hv.y = 0.0
			print("%-18s %-5s  lat peak %5.1f  steady %5.1f m/s2 | tip peak %4.2f | spills %d | stab %.2f" % [
				v.vehicle.spec().display_name, load[0], peak, sum / maxf(n, 1), pr, spills, v._h.get("ssf", 0.0)])
	print("[CALIB] DONE")
	quit()
