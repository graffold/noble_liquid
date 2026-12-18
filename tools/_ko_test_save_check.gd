# _ko_test_save_check.gd — loads the "KO-test" slot exactly like Load Game does and
# checks a boiled Pale Ale is staged at the WHIRLPOOL step. Doesn't modify the save.
# Windowed (for the screenshot):
#   Godot --path . -s res://tools/_ko_test_save_check.gd -- <out.png>
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	var ss = root.get_node("SaveSystem")
	var gm = root.get_node("GameManager")
	_check(int(ss.MAX_SLOTS) == 6, "6 save slots (KO-test is the last)")
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	_check(ss.slot_exists(ss.active_slot), "slot %d has a save" % (ss.active_slot + 1))
	ss.load_game()
	_check(ss.save_label == "KO-test", "slot label is '%s'" % ss.save_label)
	_check(ss.ko_test_pending, "load flags the KO-test staging")
	gm.is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await process_frame
	_check(not ss.ko_test_pending, "staging flag consumed once")
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
		break
	_check(bm != null, "brewhouse manager found")
	if bm:
		_check(bool(bm.is_brewing), "a brew is in progress")
		_check(int(bm.current_step) == int(bm.BrewStep.WHIRLPOOL), "at the WHIRLPOOL step (step %d)" % int(bm.current_step))
		_check(str(bm.active_recipe.get("style", "")) == "American Pale Ale", "it's a Pale Ale ('%s')" % str(bm.active_recipe.get("name", "")))
	var kettle = null
	for v in get_nodes_in_group("vessels"):
		if str(v.get("vessel_key")) == "boil_kettle":
			kettle = v
	_check(kettle != null and int(kettle.contents_type) != 0, "boil kettle holds the wort (contents '%s')" % (str(kettle.contents) if kettle else "-"))
	if out != "" and kettle:
		var cam = root.get_viewport().get_camera_2d()
		if cam:
			cam.global_position = kettle.global_position + Vector2(40, 60)
			cam.reset_smoothing()
		for i in range(30):
			await process_frame
		var img := root.get_texture().get_image()
		print("SAVE %s -> %s" % [out, "OK" if img and img.save_png(out) == OK else "ERR"])
	print("ko_test_save_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
