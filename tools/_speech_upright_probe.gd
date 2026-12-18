extends SceneTree
# Probe (12-11): is a guest's order bubble upright on screen in the turned taproom?
func _initialize() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	for i in 40:
		await process_frame
	var gm = root.get_node("/root/GameManager")
	gm.enter_taproom()
	for i in 20:
		await process_frame
	var tv = root.get_node("/root/TaproomView")
	var plr := get_first_node_in_group("player") as Node2D
	plr.global_position = Vector2(1700, 420)
	tv.set_turned(true, false)
	for i in 10:
		await process_frame
	var sp := current_scene.find_child("CustomerSpawner", true, false)
	print("spawner ", sp)
	sp._spawn_customer()
	for i in 30:
		await process_frame
	var cam := root.get_viewport().get_camera_2d()
	print("cam rot ", cam.global_rotation if cam else -99.0, " tv.angle ", tv.angle)
	for c in get_nodes_in_group("customers"):
		var sb: Label = c.get_node_or_null("SpeechBubble")
		print("paused ", paused, " state ", c.get("_state"), " pos ", (c as Node2D).global_position)

		c._show_speech("🍺 Porter?")
		await process_frame
		print("cust parent ", c.get_parent().name, " (", c.get_parent().get_class(), ") cust grot ", (c as Node2D).global_rotation,
			" bubble grot ", sb.get_global_transform().get_rotation(), " → on screen ", sb.get_global_transform().get_rotation() - (cam.global_rotation if cam else 0.0),
			" font ", sb.get_theme_font_size("font_size"))
	quit()
