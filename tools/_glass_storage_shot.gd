# tools/_glass_storage_shot.gd — the taproom glass storage in every bar style, with the
# "Taproom test" save's real glass inventory (read-only):
#   godot --path . res://tools/_glass_storage_shot.tscn -- <out_dir>
# Shoots gs_<style>.png (close-up) and prints how many glasses are on show.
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
	var fi = get_node("/root/FloorInventory")
	var counts := {}
	for g in FloorItemsDatabase.items_in_category(FloorItemsDatabase.Category.GLASSWARE):
		counts[g.inventory_var] = fi.in_storage(g.inventory_var)
	print("[gs] stock=", counts)
	var gs := main.get_node("World/Taproom/GlassStorage") as Node2D
	var cam := Camera2D.new()
	main.add_child(cam)
	cam.global_position = gs.global_position + Vector2(0, 34)
	cam.zoom = Vector2(6, 6)
	var gm = get_node("/root/GameManager")
	for st in TaproomBarArt.STYLES:
		gm.bar_style = st
		cam.make_current()
		for i in range(8):
			await tree.process_frame
		var art = gs.get_node("StorageArt")
		print("[gs] ", st, " shown=", art.shown_count())
		tree.root.get_texture().get_image().save_png(out + "gs_" + st + ".png")
	cam.global_position = gs.global_position + Vector2(-200, 120)
	cam.zoom = Vector2(2.2, 2.2)
	gm.bar_style = "pub"
	for i in range(8):
		await tree.process_frame
	tree.root.get_texture().get_image().save_png(out + "gs_wide.png")
	tree.quit()
