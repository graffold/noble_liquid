# Pictures of the sky over both driving maps, from the car and looking round (needs a window):
#   Godot --fixed-fps 60 --path . -s res://tools/_clouds_shot.gd -- <out dir> [only=heights2]
extends SceneTree

func _initialize() -> void:
	var out := "user://clouds"
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.substr(5)
		else:
			out = a
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1280, 720)
	await process_frame
	for map in ["heights2", "maple_meadows"]:
		if only != "" and only != map:
			continue
		var s = load("res://scenes/%s.tscn" % map).instantiate()
		root.add_child(s)
		RenderingServer.render_loop_enabled = false      # nothing to see while the car settles; needs --fixed-fps
		for i in 90:
			await physics_frame
		RenderingServer.render_loop_enabled = true
		await _snap("%s/%s_car.png" % [out, map])
		for layer in root.find_children("*", "CanvasLayer", true, false):
			layer.visible = false
		var cam := Camera3D.new()
		cam.near = 0.5
		cam.far = 4000.0
		cam.fov = 70.0
		s.add_child(cam)
		cam.current = true
		cam.position = s._van.global_position + Vector3(0, 7, 0)
		for i in 4:
			cam.rotation = Vector3(deg_to_rad(12), i * TAU / 4.0, 0)
			await _snap("%s/%s_%d.png" % [out, map, i])
		s.queue_free()
		await process_frame
	quit()

func _snap(path: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
