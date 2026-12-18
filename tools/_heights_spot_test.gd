# tools/_heights_spot_test.gd — driving past a Heights photo spot unlocks it (user 12-17).
# Windowed: godot --path . res://tools/_heights_spot_test.tscn
extends Node

func _ready() -> void:
	await get_tree().process_frame
	var sm = get_node("/root/SocialMediaState")
	sm.found_spots = []
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/heights2.tscn")
	for i in 240:
		await tree.process_frame
	var h2 := tree.current_scene
	var van = h2.get("_van")
	print("locked before: railyard=", sm.spot_locked("railyard"), " campus=", sm.spot_locked("campus"))
	van.global_position = Vector3(-500.0, van.global_position.y + 2.0, -335.0)
	van.velocity = Vector3.ZERO
	await tree.create_timer(1.2).timeout
	var rd = h2.get_node_or_null("NhRouteDriver")
	print("after depot: found=", sm.found_spots, "  flash=", rd.get("_flash") if rd else "?")
	print("CHECK %s rail yard found by driving" % ("PASS" if "railyard" in sm.found_spots else "FAIL"))
	print("CHECK %s campus still locked" % ("PASS" if sm.spot_locked("campus") else "FAIL"))
	await RenderingServer.frame_post_draw
	tree.root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + "/spot_found.png" if OS.get_cmdline_user_args().size() > 0 else "user://spot_found.png")
	tree.quit()
