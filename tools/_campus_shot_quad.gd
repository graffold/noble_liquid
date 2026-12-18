# Stills of the re-laid-out hilltop (2026-10-06):  Godot --path . -s res://tools/_campus_shot_quad.gd
extends "res://tools/_campus_shot.gd"

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var w = func(mx, my): return _scene._w(mx, my)
		var s : Vector2 = w.call(456.0, 366.0)
		var y : float = _scene._hworld(s.x, s.y)
		var hh : Vector2 = w.call(490.0, 397.0)
		var dn : Vector2 = w.call(469.0, 412.0)
		var gw : Vector2 = w.call(499.0, 357.0)
		_shots = [
			["g_quad_aerial", Vector3(gw.x + 60, y + 90, gw.y + 110), Vector3(gw.x, y - 3, gw.y), 50.0],
			["g_quad_ground", Vector3(gw.x + 30, y + 0.5, gw.y + 45), Vector3(gw.x, y - 1, gw.y), 65.0], ["g_paths_ground", Vector3(s.x - 10, y - 2, s.y + 140), Vector3(s.x + 40, y - 4, s.y + 60), 65.0],
		]
	if _f >= 10 and _i < _shots.size():
		if (_f - 10) % 12 == 0:
			var sh = _shots[_i]
			_aim(sh[1], sh[2], sh[3])
		elif (_f - 10) % 12 == 8:
			var img := root.get_texture().get_image()
			img.save_png(OUT + _shots[_i][0] + ".png")
			print("[shot] ", _shots[_i][0])
			_i += 1
	return _i >= _shots.size() and _f > 12
