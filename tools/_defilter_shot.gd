# Close-up of the rendered DE filter art in the brewery (needs a window):
#   Godot --path . -s res://tools/_defilter_shot.gd -- out=<dir>
# Shot 1: player beside the filter. Shot 2: player standing behind it (see-through window).
extends SceneTree

var OUT := "user://"
var _scene = null
var _f := 0
var _cam: Camera2D = null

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
		current_scene = _scene   # occlusion looks the Player up via current_scene
		return false
	var de = _scene.find_child("DEFilter1", true, false) if _scene else null
	var pl = _scene.find_child("Player", true, false) if _scene else null
	if _f >= 30 and _f < 60:
		# new-game naming prompt pauses the game — clear it like menu_vis_bot does
		for c in root.find_children("*", "CanvasLayer", true, false):
			if c.get_script() != null \
					and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
				c.queue_free()
		var ms = root.get_node_or_null("MenuStack")
		if ms: ms._depth = 0
		paused = false
	match _f:
		40:
			if de == null:
				print("[defilter] DEFilter1 NOT FOUND"); return true
			print("[defilter] art=", de.get_node_or_null("FilterArt") != null,
				" col=", (de.get_node("Col").shape as RectangleShape2D).size,
				" click=", de.get_click_rect(), " visual=", de.get_node("Visual").position, de.get_node("Visual").size)
			if pl: pl.global_position = de.global_position + Vector2(70, 10)
			_cam = Camera2D.new(); _cam.zoom = Vector2(2.6, 2.6)
			de.get_parent().add_child(_cam)
			_cam.global_position = de.global_position + Vector2(0, -15)
			_cam.make_current()
		50:
			_shot("defilter_1_beside")
			if pl: pl.global_position = de.global_position + Vector2(-10, -40)
		60:
			print("[defilter] z when player behind=", de.z_index)
			_shot("defilter_2_behind")
			return true
	return false
