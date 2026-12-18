extends SceneTree
# Forklift parked inside cold storage → roof should ghost like on foot.
func _initialize() -> void:
	_run.call_deferred()
func _find_roof(n: Node) -> Node:
	if n.get_script() != null and str(n.get_script().resource_path).ends_with("cold_room_art.gd") and n.get("layer") == "roof":
		return n
	for c in n.get_children():
		var r = _find_roof(c)
		if r: return r
	return null
func _run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	for i in 30: await physics_frame
	paused = false
	var pm = root.get_node("PlayerMover")
	var roof = _find_roof(current_scene)
	var fork = current_scene.find_child("Forklift1", true, false)
	print("roof=", roof, " fork=", fork, " room=", roof.room if roof else null)
	pm._enter_forklift(fork)
	await physics_frame
	fork.global_position = roof.room.get_center()
	for i in 60: await process_frame
	var a_in = roof._roof_a
	fork.global_position = roof.room.position + Vector2(-300, roof.room.size.y * 0.5)
	for i in 60: await process_frame
	var a_out = roof._roof_a
	print("roof alpha inside=", a_in, " outside=", a_out, " player still at ", pm.player.global_position)
	print("RESULT: ", "PASS" if a_in < 0.3 and a_out > 0.9 else "FAIL")
	quit(0)
