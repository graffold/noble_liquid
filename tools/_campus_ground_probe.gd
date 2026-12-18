# Does the visible ground == the collision ground, and does the car stay on it downhill?
#   Godot --headless --path . -s res://tools/_campus_ground_probe.gd
extends SceneTree

var _s = null
var _f := 0
var _max_gap := 0.0
var _sum_gap := 0.0
var _n_gap := 0

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)

func _physics_process(_d: float) -> bool:
	_f += 1
	if _f == 3:
		# 1) visual/road height (_hworld) vs physics ray at random points
		var space = _s.get_world_3d().direct_space_state
		var rng := RandomNumberGenerator.new(); rng.seed = 7
		var worst := 0.0
		for k in 400:
			var x := rng.randf_range(-500, 500)
			var z := rng.randf_range(-500, 500)
			var r = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 300, z), Vector3(x, -100, z)))
			if r and absf(r.normal.y) > 0.9:                  # terrain, not a wall
				worst = maxf(worst, absf(r.position.y - _s._hworld(x, z)))
		print("[ground] worst visual-vs-collision mismatch over 400 pts = %.3f m" % worst)
		# 2) put the car at the top of the hill pointing down the steepest way
		var best := Vector3.ZERO
		for x in range(-300, 301, 10):
			for z in range(-300, 301, 10):
				var h : float = _s._hworld(x, z)
				if h > best.y and not _s._on_road(Vector2(x, z)) == false:
					best = Vector3(x, h, z)
		var g := Vector2(_s._hworld(best.x + 3, best.z) - _s._hworld(best.x - 3, best.z), _s._hworld(best.x, best.z + 3) - _s._hworld(best.x, best.z - 3))
		var down := -g.normalized() if g.length() > 0.001 else Vector2(1, 0)
		_s._spawn_van(best, atan2(-down.x, -down.y))
		print("[ground] drive start at %s heading downhill %s" % [best, down])
	if _f == 40:
		Input.action_press("gas")
	if _f > 40 and _f < 400:
		var v = _s._van
		var gap : float = v.position.y - _s._hworld(v.position.x, v.position.z)
		_max_gap = maxf(_max_gap, gap)
		_sum_gap += gap; _n_gap += 1
		if _f % 60 == 0:
			print("[ground] f%d  speed %.0f mph  height above ground %.2f m" % [_f, Vector3(v.velocity.x, 0, v.velocity.z).length() * 2.237, gap])
	if _f == 400:
		Input.action_release("gas")
		print("[ground] downhill run: max gap %.2f m, mean %.2f m" % [_max_gap, _sum_gap / maxf(_n_gap, 1)])
		return true
	return false
