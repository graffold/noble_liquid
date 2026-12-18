# Stills of the graded walks round the Observatory knoll + Fieldhouse (2026-10-27). Godot --path . -s res://tools/_campus_shot_obs.gd
extends "res://tools/_campus_shot.gd"

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		_shots = [
			["obs_se", Vector3(372, 12, 290), Vector3(304, 8, 205), 60.0],
			["obs_sw", Vector3(236, 12, 280), Vector3(304, 8, 205), 60.0],
			["obs_air", Vector3(304, 110, 330), Vector3(304, 0, 215), 60.0],
			["field_air", Vector3(190, 110, 420), Vector3(190, 0, 320), 60.0],
		]
	if _f >= 10 and _i < _shots.size():
		if (_f - 10) % 12 == 0:
			var s = _shots[_i]
			_aim(s[1], s[2], s[3])
		elif (_f - 10) % 12 == 8:
			root.get_texture().get_image().save_png(OUT + _shots[_i][0] + ".png")
			print("[shot] ", _shots[_i][0])
			_i += 1
	return _i >= _shots.size() and _f > 12
