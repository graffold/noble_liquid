# _ko_debug_dump_check.gd — loads the KO-test slot (READ-ONLY), asks the KO
# prereq with no hose so the diagnostic file gets written, prints it.
extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = 5
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	for i in range(100):
		await process_frame
	var bm = get_nodes_in_group("brewhouse_manager")[0]
	print("prereq: ", bm.check_prereq(bm.BrewStep.KNOCKOUT))
	var f := FileAccess.open("user://ko_debug.txt", FileAccess.READ)
	print("DUMP>>>\n", f.get_as_text() if f else "NO FILE")
	quit()
