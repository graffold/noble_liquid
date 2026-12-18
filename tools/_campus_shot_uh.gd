# Stills of University Hall in the driving zone (needs a window):  Godot --path . -s res://tools/_campus_shot_uh.gd
extends "res://tools/_campus_shot.gd"

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var uh : Vector2 = _scene._w(452.0, 362.0)
		var y : float = _scene._hworld(uh.x, uh.y)
		_shots = [
			["g_univ_front", Vector3(uh.x + 45, y + 18, uh.y + 75), Vector3(uh.x, y + 8, uh.y), 50.0],
			["g_univ_aerial", Vector3(uh.x, y + 150, uh.y + 40), Vector3(uh.x, y, uh.y), 45.0],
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
