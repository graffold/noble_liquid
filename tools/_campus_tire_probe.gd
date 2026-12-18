# Do all 4 tyres sit on the ground? Parks the car on slopes round the campus (several headings), lets it settle,
# then measures the gap between each wheel's lowest point and the terrain under it (+ = floating, - = sunk), and the
# body's pitch/roll vs the slope. Then a downhill drive, sampled every frame.
#   Godot --headless --path . -s res://tools/_campus_tire_probe.gd
extends SceneTree

var _s = null
var _f := 0
var _spots : Array = []
var _i := 0
var _t0 := 0
var _gaps : Array = []          # per-sample max |gap| of the 4 wheels
var _worst := 0.0
var _phase := "static"
var _drive_gaps : Array = []

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)

func _wheel_gaps(v) -> Array:
	var out : Array = []
	for sw in v._spin_wheels:
		var wn : Node3D = sw["node"]
		var c : Vector3 = wn.global_position                  # the hub (pivot == mesh centre on every car)
		# lowest point of the tyre = hub minus radius along the car's 'down' (body tilt included)
		var down : Vector3 = -(v._body.global_transform.basis.y.normalized())
		var low : Vector3 = c + down * float(sw["r"])
		out.append(low.y - _s._hworld(low.x, low.z))
	return out

func _physics_process(_d: float) -> bool:
	_f += 1
	if _f == 3:
		var rng := RandomNumberGenerator.new(); rng.seed = 5
		var space = _s.get_world_3d().direct_space_state
		var tries := 0
		while _spots.size() < 20 and tries < 4000:
			tries += 1
			var x := rng.randf_range(-420, 420); var z := rng.randf_range(-420, 420)
			var h : float = _s._hworld(x, z)
			var gx : float = (_s._hworld(x + 4, z) - _s._hworld(x - 4, z)) / 8.0
			var gz : float = (_s._hworld(x, z + 4) - _s._hworld(x, z - 4)) / 8.0
			var slope := Vector2(gx, gz).length()
			if slope < 0.07:
				continue
			var clear := true                                  # no building / tree / wall within 8 m
			for o in [Vector2(0, 0), Vector2(8, 0), Vector2(-8, 0), Vector2(0, 8), Vector2(0, -8)]:
				var r = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x + o.x, 200, z + o.y), Vector3(x + o.x, -50, z + o.y)))
				if not r or absf(r.position.y - _s._hworld(x + o.x, z + o.y)) > 0.15:
					clear = false
			if clear:
				_spots.append([Vector3(x, h, z), rng.randf_range(0, TAU), slope])
		print("[tyres] %d test spots on slopes" % _spots.size())
	if _phase == "static" and _f >= 5:
		if _i >= _spots.size():
			_report("parked on slopes", _gaps)
			_phase = "drive"
			var best : Array = _spots[0]
			for sp in _spots:
				if sp[2] > best[2]: best = sp
			var p : Vector3 = best[0]
			var g := Vector2(_s._hworld(p.x + 3, p.z) - _s._hworld(p.x - 3, p.z), _s._hworld(p.x, p.z + 3) - _s._hworld(p.x, p.z - 3))
			var down := -g.normalized()
			_s._spawn_van(p, atan2(-down.x, -down.y))
			_t0 = _f
			return false
		if _f == 5 or _f - _t0 == 100:
			if _f != 5:
				var v = _s._van
				var gs : Array = _wheel_gaps(v)
				var mx := 0.0
				for g in gs: mx = maxf(mx, absf(g))
				_gaps.append(mx)
				var sp : Array = _spots[_i - 1]
				if mx > 0.25:
					print("   spot %d slope %.0f%%: wheel gaps %s  pitch %.1f roll %.1f deg" % [_i - 1, sp[2] * 100.0, str(gs.map(func(q): return snappedf(q, 0.01))), rad_to_deg(v._pitch), rad_to_deg(v._roll)])
			if _i < _spots.size():
				_s._spawn_van(_spots[_i][0], _spots[_i][1])
				_t0 = _f
				_i += 1
	elif _phase == "drive":
		var v = _s._van
		if _f - _t0 == 30:
			Input.action_press("gas")
		if _f - _t0 > 40 and _f - _t0 < 400 and v._ground_ok:
			var gs : Array = _wheel_gaps(v)
			var mx := 0.0
			for g in gs: mx = maxf(mx, absf(g))
			_drive_gaps.append(mx)
			if (_f - _t0) % 40 == 0:
				print("   drive f%d gaps %s  pitch %.1f roll %.1f  L-R ground %.2f  side_pull %.2f" % [_f - _t0, str(gs.map(func(q): return snappedf(q, 0.01))), rad_to_deg(v._pitch), rad_to_deg(v._roll), v._left_y - v._right_y, v._h["side_pull"]])
		if _f - _t0 == 400:
			Input.action_release("gas")
			_report("driving downhill (grounded frames)", _drive_gaps)
			return true
	return false

func _report(label: String, arr: Array) -> void:
	if arr.is_empty():
		print("[tyres] %s: no samples" % label)
		return
	var s := 0.0; var mx := 0.0; var bad := 0
	for g in arr:
		s += g; mx = maxf(mx, g)
		if g > 0.15: bad += 1
	print("[tyres] %s: %d samples, worst wheel gap %.2f m, mean %.2f m, %d samples with a wheel off by >15 cm" % [label, arr.size(), mx, s / arr.size(), bad])
