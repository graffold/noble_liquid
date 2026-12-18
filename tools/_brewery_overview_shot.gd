# Wide shot of the brewery floor (tanks / brewhouse / filter) for art + lighting review (needs a window):
#   Godot --path . -s res://tools/_brewery_overview_shot.gd -- out=<dir> [zoom=1.4] [at=300,420]
extends SceneTree

var OUT := "user://"
var ZOOM := 1.4
var AT := Vector2(300, 420)
var _scene = null
var _f := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): OUT = a.substr(4)
		elif a.begins_with("zoom="): ZOOM = float(a.substr(5))
		elif a.begins_with("at="):
			var p := a.substr(3).split(",")
			AT = Vector2(float(p[0]), float(p[1]))
	root.size = Vector2i(1600, 900)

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
		var pl = _scene.find_child("Player", true, false)
		if pl: pl.global_position = Vector2(700, 650)
		var cam := Camera2D.new()
		cam.zoom = Vector2(ZOOM, ZOOM)
		_scene.add_child(cam)
		cam.global_position = AT
		cam.make_current()
	if _f == 55:
		root.get_texture().get_image().save_png(OUT + "brewery_overview.png")
		print("[shot] brewery_overview")
		return true
	return false
