# Car parked across a steep slope (needs a window):  Godot --path . -s res://tools/_campus_shot_tilt.gd
extends "res://tools/_campus_shot.gd"
var _spot := Vector3.ZERO
var _down := Vector2.ZERO
func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var space = _scene.get_world_3d().direct_space_state
		var best := 0.0
		for gx in range(-60, 61):
			for gz in range(-60, 61):
				var x := gx * 6.0; var z := gz * 6.0
				var g := Vector2(_scene._hworld(x + 4, z) - _scene._hworld(x - 4, z), _scene._hworld(x, z + 4) - _scene._hworld(x, z - 4)) / 8.0
				if g.length() < best or g.length() > 0.45:
					continue
				var ok := true
				for o in [Vector2(0, 0), Vector2(8, 0), Vector2(-8, 0), Vector2(0, 8), Vector2(0, -8)]:
					var r = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x + o.x, 200, z + o.y), Vector3(x + o.x, -50, z + o.y)))
					if not r or absf(r.position.y - _scene._hworld(x + o.x, z + o.y)) > 0.15:
						ok = false
				if ok:
					best = g.length(); _spot = Vector3(x, _scene._hworld(x, z), z); _down = -g.normalized()
		var across : float = atan2(-_down.y, _down.x)                # heading ACROSS the slope
		_scene._spawn_van(_spot, across)
		print("[shot] slope %.0f%%" % (best * 100.0))
	if _f == 120:
		var side := Vector3(_down.x, 0, _down.y)
		_shots = [["g_tilt_side", _spot + side * 9.0 + Vector3(0, 1.0, 0) + Vector3(-_down.y, 0, _down.x) * 3.0, _spot + Vector3(0, 0.8, 0), 55.0],
				  ["g_tilt_front", _spot + Vector3(-_down.y, 0, _down.x) * 9.0 + Vector3(0, 1.2, 0), _spot + Vector3(0, 0.8, 0), 55.0]]
		_f = 10
		_i = 0
	if _shots.size() and _f >= 10 and _i < _shots.size():
		if (_f - 10) % 12 == 0:
			var s = _shots[_i]
			_aim(s[1], s[2], s[3])
		elif (_f - 10) % 12 == 8:
			var img := root.get_texture().get_image()
			img.save_png(OUT + _shots[_i][0] + ".png")
			print("[shot] ", _shots[_i][0])
			_i += 1
	return _shots.size() > 0 and _i >= _shots.size()
