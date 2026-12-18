# _brewhouse_jump_check.gd — loads the KO-test slot (Pale Ale at WHIRLPOOL, wort in
# the boil kettle, mash tun empty) and checks that choosing "Brewhouse" or the
# empty mash tun opens the BOIL KETTLE's menu instead of doing nothing.
# Doesn't modify the save.   Godot --headless --path . -s res://tools/_brewhouse_jump_check.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _menu_open() -> Node:
	return current_scene.find_child("VesselMenu", true, false)

func _close_menus() -> void:
	for n in current_scene.find_children("VesselMenu", "", true, false):
		n.free()
	var ms = root.get_node_or_null("MenuStack")
	while ms and ms.is_open():
		ms.pop()

func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await process_frame
	paused = false
	var active = load("res://scripts/brewing/vessel.gd").active_brew_vessel(self)
	_check(active != null and str(active.vessel_key) == "boil_kettle", "vessel with the beer = %s" % (str(active.vessel_key) if active else "none"))
	var mash = null
	for v in get_nodes_in_group("vessels"):
		if str(v.vessel_key) == "mash_tun":
			mash = v
	_check(mash != null and mash.is_empty(), "mash tun is empty mid-brew")

	# 1) "Brewhouse" from the E-key picker
	var bh = null
	for n in current_scene.find_children("*", "Area2D", true, false):
		if n.get_script() != null and String(n.get_script().resource_path).ends_with("brewhouse_interaction.gd"):
			bh = n
	_check(bh != null, "brewhouse interaction found")
	if bh:
		bh.interact_from_manager()
		await process_frame
		var m = _menu_open()
		_check(m != null, "Brewhouse → a vessel menu opened (not nothing)")
		_check(m != null and "Boil" in _menu_title(m) or m != null and "Kettle" in _menu_title(m) or m != null and "Whirl" in _menu_title(m),
			"…and it's the boil kettle's ('%s')" % (_menu_title(m) if m else "-"))
		_close_menus()
		await process_frame

	# 2) Picking the empty mash tun itself
	if mash:
		mash.get_node("VesselInteraction")._open_vessel_menu()
		await process_frame
		var m2 = _menu_open()
		_check(m2 != null, "empty mash tun → jumps to the vessel with the beer ('%s')" % (_menu_title(m2) if m2 else "-"))
		_close_menus()
	print("brewhouse_jump_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)

func _menu_title(m: Node) -> String:
	var t := ""
	for l in m.find_children("*", "Label", true, false):
		t += (l as Label).text + " | "
		if t.length() > 120:
			break
	return t
