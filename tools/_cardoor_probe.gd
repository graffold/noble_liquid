# Headless check of the parking-lot destination picker:  Godot --headless --path . -s res://tools/_cardoor_probe.gd
extends SceneTree

var _f : int = 0
var _door = null

func _initialize() -> void:
	var sc = load("res://scenes/outside.tscn").instantiate()
	root.add_child(sc)
	_door = sc.get_node_or_null("World/DeliveryVan/CarDoor")
	print("[probe] door script = ", _door.get_script().resource_path if _door else "MISSING")

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 3:
		_door._open_menu()
		var btns : Array = []
		for n in _door._layer.find_children("*", "Button", true, false):
			btns.append(n.text)
		print("[probe] menu open, paused=", paused, " buttons=", btns)
	if _f == 5:
		_door._close()
		print("[probe] closed, paused=", paused, " layer=", _door._layer)
		return true
	return false
