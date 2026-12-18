# tools/_pump_shot.gd — screenshot of the pump service menu (wort pump, worn seal) in the "Taproom test" save.
# mid-walk (inspector + check marks) and the report card. Adds a spill on the
# walkway + a keg left out so there's something to write up. Read-only (never saves).
#   godot --path . res://tools/_pump_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _ready() -> void:
	var out := "user://inspection_shot.png"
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
	var st = get_node("/root/InspectionState")
	var ps = get_node("/root/PumpState")
	ps.set_wear("wort_pump", 76.0, 31.0)
	get_node("/root/CraftingInventory").add("seal_gasket_kit", 1)
	var wp = tree.get_first_node_in_group("pumps")
	for p in tree.get_nodes_in_group("pumps"):
		if p.has_method("flow_mult"):
			wp = p
	print("pumps: ", tree.get_nodes_in_group("pumps").map(func(p): return p.pump_id()))
	wp.open_pump_service()
	for i in range(20):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	tree.quit()
