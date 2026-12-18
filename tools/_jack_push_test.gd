extends SceneTree
# Headless check: grab jack, push forks under a pallet, lift, drive, lower.
func _initialize() -> void:
	_run.call_deferred()

func _find(n: Node, pred: Callable) -> Node:
	if pred.call(n): return n
	for c in n.get_children():
		var r = _find(c, pred)
		if r: return r
	return null

func _run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	for i in 30: await physics_frame
	var pm = root.get_node("PlayerMover")
	var scene = current_scene
	var jack = _find(scene, func(n): return n.has_method("push_and_steer"))
	var pallet = _find(scene, func(n): return n.has_method("is_empty") and n.has_method("load_cargo") and not n.is_being_moved and n.cargo_nodes.size() > 0)
	print("JACK=", jack, " PALLET=", pallet, " PLAYER=", pm.player)
	if jack == null or pallet == null or pm.player == null:
		print("RESULT: FAIL setup"); quit(1); return
	var axis = Vector2.UP.rotated(pallet.global_rotation)
	# Put the player 200 px back along the pallet's axis, jack between.
	pm.player.global_position = pallet.global_position - axis * 200.0
	jack.global_position = pallet.global_position - axis * 140.0
	for i in 3: await physics_frame
	pm._grab_jack(jack)
	print("heading=", jack.heading, " axis=", axis)
	var d0 = jack.global_position.distance_to(pallet.global_position)
	for i in 90:
		pm._walk_with_jack(axis)
		await physics_frame
		if (jack.global_position + jack.heading * jack.PALLET_CENTER).distance_to(pallet.global_position) < 10.0: break
	var d1 = (jack.global_position + jack.heading * jack.PALLET_CENTER).distance_to(pallet.global_position)
	print("fork-centre dist before=", d0, " after=", d1)
	pm._interact_with_jack()
	print("lifted=", jack.attached_pallet == pallet)
	var p0 = pallet.global_position
	for i in 30:
		pm._walk_with_jack(-axis)
		await physics_frame
	print("pallet moved with jack by ", p0.distance_to(pallet.global_position))
	pm._interact_with_jack()
	print("lowered=", jack.attached_pallet == null, " still holding=", jack.is_grabbed)
	var j0 = jack.global_position
	for i in 40:
		pm._walk_with_jack(-axis)
		await physics_frame
	var pulled = j0.distance_to(jack.global_position)
	print("pulled forks out by ", pulled, " kegs=", pallet.cargo_nodes.size())
	var ok = jack.attached_pallet == null and p0.distance_to(pallet.global_position) > 20.0 and pulled > 40.0
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0)
