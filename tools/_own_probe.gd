extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_s)
func _process(_d: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	for mp in [Vector2(604.3, 308.0), Vector2(604.3, 312.0)]:
		var i : int = int((mp.x - _s._x0) / _s._step)
		var j : int = int((mp.y - _s._y0) / _s._step)
		for dj in [0, 1]:
			for di in [0, 1]:
				var k : int = (j + dj) * _s._n + (i + di)
				print("node map (%.0f,%.0f)  h=%.2f  owner=%s" % [_s._x0 + (i + di) * _s._step, _s._y0 + (j + dj) * _s._step, _s._H[k], _s._owner.get(k, "-")])
	print("Theatre pad ", _s._pads["Theatre & Music Hall"]["h"], "  Dining pad ", _s._pads["Dining Commons"]["h"])
	return true
