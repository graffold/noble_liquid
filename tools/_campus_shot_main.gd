# In-game stills of MAIN STREET inside the campus zone (needs a window):
#   Godot --path . -s res://tools/_campus_shot_main.gd
extends "res://tools/_campus_shot.gd"

func _street_view(name: String, tag: String, back: float, side: float, h: float) -> Array:
	var m = _scene.main_st
	var out : Vector3 = m.poi[name]["out"]
	var front : Vector3 = m.to_global(m.poi[name]["pos"])
	var along := Vector3(-out.z, 0.0, out.x)
	return [tag, front + out * back + along * side + Vector3(0, h, 0), front + Vector3(0, 5.0, 0), 62.0]

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var m = _scene.main_st
		var c : Vector3 = m.to_global(Vector3(m.bbox.get_center().x, 0, m.bbox.get_center().y))
		_shots = [
			["main_game_aerial", c + Vector3(-200, 260, 160), c, 50.0],
			["main_game_from_campus", Vector3(_scene._w(515, 520).x, 30.0, _scene._w(515, 520).y), c, 60.0],
			_street_view("Campus Pub", "main_game_pub", 11.0, 14.0, 2.0),
			_street_view("The Bluffside", "main_game_theatre", 11.0, -14.0, 2.0),
			_street_view("The Vault", "main_game_vault", 11.0, 14.0, 2.0),
			_street_view("Main St Market", "main_game_market", 11.0, -14.0, 2.0),
			_street_view("Stadium Beer Depot", "main_game_depot", 13.0, 14.0, 2.5),
			_street_view("Olson's Corner Market", "main_game_olson", 11.0, -12.0, 2.0),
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
