# Brewer's Desk styles in the real brewery (needs a window):
#   Godot --path . -s res://tools/_desk_styles_shot.gd -- out=<dir>
# Shoots desk_combo_<n>.png for 5 combos (desk n + computer n + radio n, live re-skin
# through GameManager) and desk_picker.png with the DeskStylePicker open.
extends SceneTree

var OUT := "user://"
var _scene = null
var _f := 0
var _desk: Node2D = null
var _cam: Camera2D = null
var _combo := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _shot(n: String) -> void:
	root.get_texture().get_image().save_png(OUT + n + ".png")
	print("[shot] ", n)

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		_scene = load("res://scenes/main.tscn").instantiate()
		root.add_child(_scene)
		current_scene = _scene
		return false
	if _f >= 30 and _f < 60:
		for c in root.find_children("*", "CanvasLayer", true, false):
			if c.get_script() != null \
					and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
				c.queue_free()
		var ms = root.get_node_or_null("MenuStack")
		if ms: ms._depth = 0
		paused = false
	if _f == 40:
		_desk = _scene.find_child("BrewersDesk", true, false)
		print("[desk] art=", _desk.get_node_or_null("DeskArt") != null)
		var pl = _scene.find_child("Player", true, false)
		if pl: pl.global_position = _desk.global_position + Vector2(0, 70)
		_cam = Camera2D.new()
		_cam.zoom = Vector2(4.0, 4.0)
		_scene.add_child(_cam)
		_cam.global_position = _desk.global_position + Vector2(0, -20)
		_cam.make_current()
	var gm = root.get_node_or_null("GameManager")
	# one combo every 10 frames from frame 50
	if _f >= 50 and _f < 100 and (_f - 50) % 10 == 0:
		var i: int = (_f - 50) / 10
		gm.desk_style = BrewersDeskArt.DESKS[i]
		gm.computer_style = BrewersDeskArt.COMPUTERS[i]
		gm.radio_style = BrewersDeskArt.RADIOS[i]
	if _f >= 50 and _f < 105 and (_f - 50) % 10 == 6:
		var i: int = (_f - 50) / 10
		_cam.make_current()
		_shot("desk_combo_%d" % (i + 1))
	if _f == 110:
		gm.desk_style = "oak"
		gm.computer_style = "modern"
		gm.radio_style = "tape"
		DeskStylePicker.open(_scene)
	if _f == 125:
		_shot("desk_picker")
		return true
	return false
