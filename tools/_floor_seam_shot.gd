# tools/_floor_seam_shot.gd — the brewery-epoxy / taproom-wood seam with the "Taproom
# test" save (read-only). Shoots the long seam below the cold room and its top corner.
#   godot --path . res://tools/_floor_seam_shot.tscn -- <out_dir>
extends Node

const SLOT := 4

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	var cam := Camera2D.new()
	main.add_child(cam)
	for shot in [["seam_mid", Vector2(1135, 700), 2.0], ["seam_corner", Vector2(1135, 380), 3.0]]:
		cam.global_position = shot[1]
		cam.zoom = Vector2(shot[2], shot[2])
		cam.make_current()
		for i in range(6):
			await tree.process_frame
		tree.root.get_texture().get_image().save_png(out + shot[0] + ".png")
		print("[shot] ", shot[0])
	tree.quit()
