# tools/_cust_path_probe.gd — prints the customer route geometry (door, cold room, seats,
# blockers near the walkway) for the Taproom test save. Read-only.
extends Node
func _ready() -> void:
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 4
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in 60:
		await tree.process_frame
	var m := tree.current_scene
	var door = m.get_node_or_null("World/DoorToOutside")
	print("PROBE door ", door.global_position if door else null)
	print("PROBE cold_rect ", get_node("/root/SiteGrid").cold_rect)
	var cs = m.get_node_or_null("World/ColdStorage")
	if cs:
		for c in cs.get_children():
			if c is Control:
				print("PROBE cold ", c.name, " ", (c as Control).global_position, " ", (c as Control).size)
	for n in m.find_children("*", "", true, false):
		var nm := String(n.name).to_lower()
		if n is Node2D and (nm.contains("forklift") or nm.begins_with("wall") or nm.contains("door")):
			print("PROBE node ", n.get_path(), " ", (n as Node2D).global_position)
	print("PROBE groups forklift=", tree.get_nodes_in_group("forklift").size(), " pallet_jack=", tree.get_nodes_in_group("pallet_jacks").size())
	tree.quit()
