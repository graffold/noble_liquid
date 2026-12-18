# Stills of the newest campus buildings in the driving zone (needs a window):  Godot --path . -s res://tools/_campus_shot2.gd
extends "res://tools/_campus_shot.gd"

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var w = func(mx, my): return _scene._w(mx, my)
		var bh : Vector2 = w.call(601.0, 300.0); var pd : Vector2 = w.call(611.0, 322.0)
		var ob : Vector2 = w.call(613.5, 452.4); var en : Vector2 = w.call(587.0, 455.0)
		var fh : Vector2 = w.call(570.5, 520.0); var wc : Vector2 = w.call(515.0, 527.5)
		_shots = [
			["g_boathouse", Vector3(pd.x + 20, -1.0, pd.y + 25), Vector3(bh.x, -1.0, bh.y), 55.0],
			["g_pond_aerial", Vector3(pd.x, 140, pd.y + 120), Vector3(pd.x, -3, pd.y - 10), 50.0],
			["g_se_aerial", Vector3(ob.x - 40, 260, ob.y + 260), Vector3(en.x, 0, en.y + 60), 55.0],
			["g_welcome", Vector3(wc.x + 30, 4.0, wc.y + 110), Vector3(wc.x, 3.0, wc.y), 50.0],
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
