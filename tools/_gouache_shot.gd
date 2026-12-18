# Stills of the 3D brewery with the gouache look (needs a window, not --headless):
#   Godot --path . -s res://tools/_gouache_shot.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/c4f36b05-29cc-4bf4-a0d1-a4fe7de536ce/scratchpad/gouache3d/game_"
var _scene: Node = null
var _f := 0
var _i := 0
# [name, distance, pitch deg, yaw deg, body index, gouache on]
var _shots := [
	["og", 7.5, -36.0, 18.0, 2, true],
	["close", 3.2, -18.0, 40.0, 2, true],
	["close_female", 3.2, -18.0, 40.0, 3, true],
	["og_realistic", 7.5, -36.0, 18.0, 2, false],
]

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	_scene = load("res://scenes/brewery_3d.tscn").instantiate()
	root.add_child(_scene)

func _rig() -> Node:
	return _scene.find_child("CameraRig", true, false)

func _player() -> Node:
	return _scene.find_child("Player3D", true, false)

func _process(_dt: float) -> bool:
	_f += 1
	if _f < 20 or _i >= _shots.size():
		return _i >= _shots.size() and _f > 20
	var s = _shots[_i]
	var step := (_f - 20) % 40
	if step == 0:
		var want: bool = s[5]
		if GouacheLook.enabled != want:
			GouacheLook.enabled = want
			_scene.call("_apply_gouache")
		_player().call("_load_body", s[4])
		var rig := _rig()
		for k in [["distance", s[1]], ["_dist_target", s[1]], ["pitch", deg_to_rad(s[2])], ["_pitch_target", deg_to_rad(s[2])], ["yaw", deg_to_rad(s[3])]]:
			rig.set(k[0], k[1])
	elif step == 36:
		var img := root.get_texture().get_image()
		img.save_png(OUT + s[0] + ".png")
		print("[shot] ", s[0])
		_i += 1
	return false
