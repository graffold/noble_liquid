# Stills of roads / paths on steep ground (grass-through check). Godot --path . -s res://tools/_campus_shot_road.gd
extends "res://tools/_campus_shot.gd"

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		_shots = [
			["road_steep_a", Vector3(318, 16, 232), Vector3(334, 6, 246), 55.0],
			["road_steep_b", Vector3(-300, 24, 60), Vector3(-288, 14, 76), 55.0],
			["road_steep_c", Vector3(-64, 26, 88), Vector3(-50, 17, 98), 55.0],
			["road_ring_low", Vector3(300, 8, -312), Vector3(318, 1, -298), 55.0],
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
