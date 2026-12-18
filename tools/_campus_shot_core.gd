# Stills of the re-laid-out hilltop (2026-10-06):  Godot --path . -s res://tools/_campus_shot_core.gd
extends "res://tools/_campus_shot.gd"

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var w = func(mx, my): return _scene._w(mx, my)
		var s : Vector2 = w.call(456.0, 366.0)
		var y : float = _scene._hworld(s.x, s.y)
		var hh : Vector2 = w.call(490.0, 397.0)
		var dn : Vector2 = w.call(469.0, 412.0)
		var gw : Vector2 = w.call(400.0, 360.0)
		_shots = [
			["g_core_aerial", Vector3(s.x + 40, y + 260, s.y + 250), Vector3(s.x + 15, y - 10, s.y + 20), 50.0],
			["g_core_walk", Vector3(s.x + 70, y + 4, s.y + 95), Vector3(s.x, y + 6, s.y), 60.0],
			["g_core_history", Vector3(s.x + 10, y + 3, s.y + 50), Vector3(hh.x, y, hh.y), 60.0],
			["g_core_west", Vector3(gw.x - 90, y - 10, gw.y + 40), Vector3(gw.x + 40, y - 6, gw.y - 10), 60.0],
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
