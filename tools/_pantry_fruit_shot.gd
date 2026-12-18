# tools/_pantry_fruit_shot.gd — the OG's pantry room (user 11-26): stocked shelves
# (ripe + green fruit, a banana shelf glowing its warning), a dug-out tile
# with a new shelf, and the shelf menu. Never saves.
#   godot --path . res://tools/_pantry_fruit_shot.tscn -- <out.png>
extends Node

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://pantry_shot.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var cs = get_node("/root/CaveState")
	var pan = get_node("/root/PantryState")
	var carry = get_node("/root/CarryState")
	var ci = get_node("/root/CraftingInventory")
	var lr = get_node("/root/LessonRunner")
	lr.completed.erase("theo_mythical_still")   # no Theo popup in the shot
	cs.load_save_data({"seed": 424242})
	cs.discover_spring()
	pan.reset()
	pan.visited = true
	ci.add("plank", 20); ci.add("beam", 10)
	pan.dig(Vector2i(7, 8)); pan.build(Vector2i(7, 8), "shelf")
	pan.dig(Vector2i(4, 10))
	carry.reset()
	carry.switch_to("basket")
	var ks: Array = pan.shelf_keys()
	carry.add("blackberries", 20.0); carry.add("wild_strawberries", 20.0); carry.add("rhubarb", 20.0); pan.store_lots_at(ks[0], carry.lots)
	carry.add("sugarcane", 30.0); carry.add("mangoes", 20.0, true); carry.add("spruce_tips", 10.0); pan.store_lots_at(ks[1], carry.lots)
	carry.add("bananas", 10.0); pan.store_lots_at(Pantry.tkey(Vector2i(7, 8)), carry.lots)
	carry.add("cherries", 20.0)
	var cc = get_node("/root/CaveCellarState")
	var rc: Vector3i = pan.rack_cell(pan.rack_tiles()[0])
	cc.racks[CaveAging.key(rc)] = [{"style": "bourbon", "star": 3, "jars": 20, "start_day": 1, "proof": 120.0, "last_wiped": 1, "samples": 0}, {"style": "bourbon", "star": 3, "jars": 20, "start_day": 1, "proof": 120.0, "last_wiped": 1, "samples": 0}, {"style": "applejack", "star": 4, "jars": 20, "start_day": 1, "proof": 120.0, "last_wiped": 1, "samples": 0}]
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/pantry.tscn")
	for i in 30:
		await tree.process_frame
	await _shot(out)
	for s in tree.current_scene.find_children("*", "Area2D", true, false):
		if str(s.get("kind")) == "shelf" and s.get("tile") == Pantry.untkey(ks[1]):
			s.interact_from_manager()
			break
	for i in 10:
		await tree.process_frame
	await _shot(out.replace(".png", "_shelf.png"))
	tree.quit()
