# tools/_photo_sharp_test.gd — the camera's sharp-zoom cap + supersampled photos in
# the brewery and the forest, and the empty camera roll's how-to. KO-test save
# read-only; photos deleted.   godot --path . res://tools/_photo_sharp_test.tscn -- <out_dir>
extends Node

var _ids: Array = []

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _save(out: String, nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(nm + ".png"))

func _try(out: String, scene: String, nm: String) -> void:
	get_tree().change_scene_to_file(scene)
	await _frames(110)
	var cam := PhotoCamera.open(get_tree())
	await _frames(4)
	cam.call("_step_subject", 1)
	for i in 20:
		cam.call("_zoom_by", 1.25)            # mash "closer"
	await _frames(40)
	print("[sharp] %s max_zoom=%.2f zoom=%.2f note=%s" % [nm, float(cam.get("_max_zoom")), float(cam.get("_target_zoom")),
		(cam.get("_count_lbl") as Label).text])
	await _save(out, nm + "_max_zoom_view")
	var got: Array = []
	cam.shot_taken.connect(func(s): got.append(s))
	cam.call("_snap")
	await _frames(12)
	if not got.is_empty():
		_ids.append(int(got[0]["id"]))
		var img := Image.load_from_file(str(got[0]["path"]))
		print("[sharp] %s photo %dx%d" % [nm, img.get_width(), img.get_height()])
		img.save_png(out.path_join(nm + "_photo.png"))
	cam.call("_close")
	await _frames(3)

func _ready() -> void:
	var out := OS.get_user_data_dir()
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1500, 900)
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 5
	ss.load_game()
	ss.active_slot = -1
	get_node("/root/GameManager").is_new_game = false
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	var sm = get_node("/root/SocialMediaState")
	await _try(out, "res://scenes/main.tscn", "brewery")
	await _try(out, "res://scenes/forest.tscn", "forest")
	for id in _ids:
		sm.call("delete_shot", id)
	# the empty camera roll → the how-to
	var keep: Array = (sm.get("camera_roll") as Array).duplicate(true)
	sm.set("camera_roll", [])
	var p: Dictionary = PostPhoto.new_photo(PostPhoto.beer_info("Pale Ale"), "river", 18)
	var ed: CanvasLayer = load("res://scripts/ui/post_photo_editor.gd").new()
	ed.call("setup", p, sm, "The Heights")
	get_tree().root.add_child(ed)
	await _frames(10)
	ed.call("_open_roll", func(_s): pass)
	await _frames(10)
	await _save(out, "empty_roll_howto")
	sm.set("camera_roll", keep)
	print("[sharp] done → ", out)
	get_tree().quit()
