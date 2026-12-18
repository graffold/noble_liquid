# Screenshot: player touching FV 2 with FV 3 beside it presses interact → FV 1's real
# menu opens and FV 2 glows (user 12-08). Doesn't save. Windowed:
#   Godot --path . --resolution 1280x720 -s res://tools/_which_one_shot.gd -- <out.png>
extends SceneTree
func _init() -> void:
	await process_frame
	change_scene_to_file("res://scenes/main.tscn")
	for i in 40: await process_frame
	for l in root.find_children("*", "CanvasLayer", true, false):
		if l.get_script() != null and "naming" in l.get_script().resource_path: l.queue_free()
	await process_frame
	var ms = root.get_node("/root/MenuStack"); ms._depth = 0; paused = false
	var vim = root.get_node("/root/VesselInteractionManager")
	var tanks: Array = get_nodes_in_group("fermentor_tanks")
	var player = current_scene.find_child("Player", true, false)
	var ra: Rect2 = vim._owner_solid_rect(tanks[1])
	player.global_position = Vector2(ra.end.x + 6.0, ra.end.y + 6.0)
	for i in 90: await physics_frame
	print("SHOT nearby: ", vim._nearby.map(func(e): return e["label"]))
	var e := InputEventAction.new(); e.action = "interact"; e.pressed = true
	Input.parse_input_event(e)
	for i in 3: await process_frame
	var u := InputEventAction.new(); u.action = "interact"; u.pressed = false
	Input.parse_input_event(u)
	for i in 30: await process_frame
	print("SHOT depth=", ms._depth, " picker=", root.get_node_or_null("VesselPicker") != null)
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	print("SHOT saved")
	quit()
