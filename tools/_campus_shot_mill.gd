# In-game stills of the Mill District inside the campus zone (needs a window):
#   Godot --path . -s res://tools/_campus_shot_mill.gd
extends "res://tools/_campus_shot.gd"

func _street_view(name: String, tag: String, back: float, side: float, h: float) -> Array:
	var m = _scene.mill
	var out : Vector3 = m.poi[name]["out"]
	var front : Vector3 = m.to_global(m.poi[name]["pos"])
	var along := Vector3(-out.z, 0.0, out.x)
	return [tag, front + out * back + along * side + Vector3(0, h, 0), front + Vector3(0, 5.0, 0), 62.0]

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		var m = _scene.mill
		var c : Vector3 = m.to_global(Vector3(m.bbox.get_center().x, 0, m.bbox.get_center().y))
		_shots = [
			["mill_game_aerial", c + Vector3(-60, 260, 330), c, 50.0],
			["mill_game_from_campus", _scene._w(512, 300).x * Vector3(1, 0, 0) + Vector3(0, 40, _scene._w(512, 300).y), c, 60.0],
			_street_view("The Millworks", "mill_game_row", 12.0, 16.0, 2.0),
			_street_view("The Warehouse", "mill_game_warehouse", 12.0, -16.0, 2.0),
			_street_view("The Lot", "mill_game_lot", 14.0, 10.0, 2.5),
			_street_view("The Spark Plug", "mill_game_spark", 4.0, -14.0, 2.0),
		]
		var n := 0
		var per := {}
		for bx in m.data["boxes"]:                       # a few townhouse rows and brick lofts / warehouses
			var tg : String = str(bx["tag"])
			var kd : String = "townhouses" if tg.begins_with("townhouses") else ("loft" if tg.begins_with("loft") else ("warehouse" if tg.begins_with("warehouse") else ""))
			if kd == "" or int(per.get(kd, 0)) >= (3 if kd == "townhouses" else 2):
				continue
			if n >= 7: break
			var c3 : Vector3 = m.to_global(Vector3(bx["c"][0], 0.0, bx["c"][2]))
			var yaw : float = float(bx["yaw"])
			var ax := Vector3(cos(yaw), 0.0, -sin(yaw))            # along the frontage (Godot axes)
			var outv := Vector3(-ax.z, 0.0, ax.x)
			var d : float = float(bx["half"][2]) + 9.0
			var cam : Vector3 = c3 + outv * d + ax * 7.0
			var tgt : Vector3 = c3 + Vector3(0, 4.5, 0)
			# the frontage is on one of the two long sides: pick the side with nothing between camera and building
			var sp := root.get_world_3d().direct_space_state
			var q := PhysicsRayQueryParameters3D.create(cam + Vector3(0, 2, 0), tgt)
			var hit := sp.intersect_ray(q)
			if hit.is_empty() or (hit.position - tgt).length() > float(bx["half"][2]) + 1.5:
				cam = c3 - outv * d - ax * 7.0
			_shots.append(["mill_game_%s" % tg, cam + Vector3(0, 2.0, 0), tgt, 60.0])
			n += 1
			per[kd] = int(per.get(kd, 0)) + 1
	if _f >= 10 and _i < _shots.size():
		if (_f - 10) % 12 == 0:
			var s = _shots[_i]
			_aim(s[1], s[2], s[3])
		elif (_f - 10) % 12 == 8:
			root.get_texture().get_image().save_png(OUT + _shots[_i][0] + ".png")
			print("[shot] ", _shots[_i][0])
			_i += 1
	return _i >= _shots.size() and _f > 12
