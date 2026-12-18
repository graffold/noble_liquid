# tools/_style_picker_shot.gd — screenshot of the taproom style picker (new-game version)
# over the Taproom test save, then picks "pub" and checks GameManager.bar_style.
#   godot --path . res://tools/_style_picker_shot.tscn -- <out.png>
extends Node

func _ready() -> void:
	var out := "user://style_picker.png"
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 4
	ss.load_game()
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var p := TaproomStylePicker.open(tree.current_scene, true)
	for i in range(30):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	p._choose("pub")
	print("bar_style after pick = ", gm.bar_style)
	tree.quit()
