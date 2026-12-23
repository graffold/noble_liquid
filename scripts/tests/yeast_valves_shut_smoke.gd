# yeast_valves_shut_smoke.gd — "if all valves are closed a message should
# tell the player that and let them know that before they leave the cave"
# (user 12-23). With every yeast vent valve shut:
#   - shutting the last one says so (a toast);
#   - walking into the cave exit asks first: Stay puts them back inside,
#     Leave anyway goes (and isn't asked again until a valve changes);
#   - with any valve open, the exit just lets them out.
extends SceneTree

var _fails := 0

func _init() -> void:
	_run.call_deferred()

func _ok(c: bool, what: String) -> void:
	if not c:
		_fails += 1
		printerr("FAIL: ", what)
	else:
		print("ok: ", what)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _button(layer: Node, text: String) -> Button:
	for b in layer.find_children("*", "Button", true, false):
		if (b as Button).text == text:
			return b
	return null

## Wait out PlayerMover's door cooldown (set after a load, and whenever a node
## such as a toast is added to the root).
func _door_ready(pm) -> void:
	var t0 := Time.get_ticks_msec()
	while float(pm.get("_door_cooldown")) > 0.0 and Time.get_ticks_msec() - t0 < 3000:
		await process_frame

func _run() -> void:
	await process_frame
	var cs = root.get_node("/root/CaveState")
	var lr = root.get_node("/root/LessonRunner")
	var ci = root.get_node("/root/CraftingInventory")
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})
	lr.flags["yeast_vents_unlocked"] = true
	lr.completed["brad_wren_yeast_vents"] = true
	var first := {}
	for cid in cs.cavern_count():
		if int(cs._cavern_defs()[cid]["row"]) != CaveState.ENTRY_ROW:
			continue
		var p: Array = cs.shortest_pathway_to_cavern(cid)
		if p.is_empty():
			continue
		for c in p:
			cs.force_hollow(c)
		for off in CaveState.NEIGHBOR_OFFSETS:
			var n: Vector3i = p[-1] + off
			if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == cid:
				cs.force_hollow(n)
				cs.check_discovery(n.x, n.y, n.z)
				if first.is_empty():
					first = {"cid": cid, "inside": n}
				break
	_ok(not cs.all_yeast_valves_shut(), "no yeast valves yet: nothing to warn about")
	ci.add("pipe", 200)
	var plan: Dictionary = cs.plan_yeast_route(int(first.cid))
	cs.lay_or_queue_yeast_route(plan, int(plan.cost))
	var valves: Array = cs.yeast_valve_cells()
	_ok(valves.size() >= 1, "the yeast line has a valve (%d)" % valves.size())
	_ok(not cs.all_yeast_valves_shut(), "valves open: not all shut")
	var dummy := Node.new()
	root.add_child(dummy)
	current_scene = dummy
	change_scene_to_file("res://scenes/cave.tscn")
	await _frames(30)
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	_ok(ctrl.leave_warning() == "", "valves open: the exit doesn't ask")
	for v in valves:
		cs.set_valve_percent(v.x, v.y, v.z, 0, cs.LAYER_VENT)
	await _frames(2)
	_ok(cs.all_yeast_valves_shut(), "every yeast valve shut")
	_ok(ctrl._yeast_all_shut, "the cave noticed the last valve shut")
	var toast = root.get_node_or_null("GameToast")
	var toast_text := ""
	if toast:
		for l in toast.find_children("*", "Label", true, false):
			toast_text += (l as Label).text
	_ok("valves are shut" in toast_text, "a message says so: '%s'" % toast_text)
	_ok(ctrl.leave_warning() != "", "the exit will ask")
	# walk into the exit
	var pm = root.get_node("/root/PlayerMover")
	var player: Node2D = ctrl._player_node()
	var door = current_scene.find_child("ExitDoor", true, false)
	_ok(door != null and pm.player == player, "the cave's exit door and the player")
	door._on_body_entered(player)          # just arrived (door cooldown): no question, no leaving
	await _frames(2)
	_ok(ctrl.get_node_or_null("LeaveCavePrompt") == null and current_scene.name == "Cave", "just after arriving the exit is quiet")
	await _door_ready(pm)
	door._on_body_entered(player)
	await _frames(3)
	var prompt = ctrl.get_node_or_null("LeaveCavePrompt")
	_ok(prompt != null, "walking into the exit asks first")
	_ok(current_scene.name == "Cave", "and the player is still in the cave")
	var stay := _button(prompt, "Stay") if prompt else null
	_ok(stay != null and _button(prompt, "Leave anyway") != null, "Stay / Leave anyway buttons")
	if stay:
		stay.pressed.emit()
	await _frames(3)
	_ok(ctrl.get_node_or_null("LeaveCavePrompt") == null, "Stay closes the question")
	_ok(player.global_position.distance_to(door.global_position) >= 60.0, "Stay steps them back inside, off the door")
	var c: Vector3i = ctrl._cell3(ctrl.world_to_uv(player.global_position).x, ctrl.world_to_uv(player.global_position).y)
	_ok(cs.is_hollow(c.x, c.y, c.z), "onto open floor")
	_ok(not root.get_node("/root/MenuStack").is_open(), "no menu left open")
	# a valve opened part way: no question
	cs.set_valve_percent(valves[0].x, valves[0].y, valves[0].z, 40, cs.LAYER_VENT)
	await _frames(2)
	_ok(ctrl.leave_warning() == "", "one valve open: the exit doesn't ask")
	cs.set_valve_percent(valves[0].x, valves[0].y, valves[0].z, 0, cs.LAYER_VENT)
	await _frames(2)
	# Leave anyway
	await _door_ready(pm)
	door._on_body_entered(player)
	await _frames(3)
	prompt = ctrl.get_node_or_null("LeaveCavePrompt")
	_ok(prompt != null, "shut again: it asks again")
	var go := _button(prompt, "Leave anyway") if prompt else null
	if go:
		go.pressed.emit()
	for i in 120:
		await process_frame
		if current_scene == null or current_scene.name != "Cave":
			break
	_ok(current_scene != null and current_scene.name != "Cave", "Leave anyway leaves the cave (%s)" % (current_scene.name if current_scene else "none"))
	print("yeast_valves_shut_smoke: %s" % ("PASS" if _fails == 0 else "%d FAIL" % _fails))
	quit(0 if _fails == 0 else 1)
