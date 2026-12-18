# Stills of the campus wall (needs a window):  Godot --path . -s res://tools/_campus_shot_wall.gd
extends "res://tools/_campus_shot.gd"
func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var L : Array = _scene._wall_line
		var cum := [0.0]
		for i in L.size(): cum.append(cum[i] + (L[(i + 1) % L.size()] - L[i]).length())
		var cen : Vector2 = _scene._w(_scene._cx, _scene._cy)
		var g : Array = _scene.wall_gaps[1]
		var p : Vector2 = _scene._wall_point(cum, (g[0] + g[1]) * 0.5)
		var out : Vector2 = (p - cen).normalized()
		var side := Vector2(-out.y, out.x)
		var y : float = _scene._hworld(p.x, p.y)
		var q : Vector2 = _scene._wall_point(cum, g[1] + 40.0)
		var qy : float = _scene._hworld(q.x, q.y)
		_shots = [
			["g_wall_gate", Vector3(p.x + out.x * 34 + side.x * 6, y + 3, p.y + out.y * 34 + side.y * 6), Vector3(p.x, y + 5.0, p.y), 55.0], ["g_wall_gate_in", Vector3(p.x - out.x * 26 - side.x * 5, y + 2.5, p.y - out.y * 26 - side.y * 5), Vector3(p.x, y + 5.0, p.y), 55.0],
			["g_wall_run", Vector3(q.x + out.x * 9 - side.x * 4, qy + 2.0, q.y + out.y * 9 - side.y * 4), Vector3(q.x - side.x * 25, qy + 1.0, q.y - side.y * 25), 60.0],
			["g_wall_aerial", Vector3(p.x + out.x * 120, y + 110, p.y + out.y * 120), Vector3(p.x - out.x * 20, y, p.y - out.y * 20), 55.0],
		]
	if _f >= 10 and _i < _shots.size():
		if (_f - 10) % 12 == 0:
			var s = _shots[_i]
			_aim(s[1], s[2], s[3])
		elif (_f - 10) % 12 == 8:
			var img := root.get_texture().get_image()
			img.save_png(OUT + _shots[_i][0] + ".png")
			print("[shot] ", _shots[_i][0])
			_i += 1
	return _i >= _shots.size() and _f > 12
