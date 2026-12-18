# _slot_picker_check.gd — opens the REAL title screen → Load Game, checks every
# save slot has a button (incl. Slot 6 "KO-test"), screenshots the picker, then
# presses Slot 6 and checks the KO-test brew gets staged. Doesn't modify saves.
#   Godot --path . -s res://tools/_slot_picker_check.gd -- <out.png>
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
	change_scene_to_file("res://scenes/title_screen.tscn")
	for i in range(20):
		await process_frame
	var picker = current_scene.find_child("SlotPicker", true, false)
	_check(picker != null, "title screen has the slot picker")
	if picker == null:
		quit(1)
		return
	picker.open("load")
	for i in range(5):
		await process_frame
	var ss = root.get_node("SaveSystem")
	var btns: Array = picker.slot_buttons
	_check(btns.size() == int(ss.MAX_SLOTS), "%d slot buttons for %d slots" % [btns.size(), int(ss.MAX_SLOTS)])
	var last: Button = btns[btns.size() - 1]
	_check(last.is_visible_in_tree() and "KO-test" in last.text, "Slot 6 shows: '%s'" % last.text)
	_check(not last.disabled, "Slot 6 can be loaded")
	if out != "":
		var img := root.get_texture().get_image()
		print("SAVE %s -> %s" % [out, "OK" if img and img.save_png(out) == OK else "ERR"])
	last.pressed.emit()          # click Slot 6
	for i in range(100):
		await process_frame
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
		break
	_check(bm != null and bool(bm.is_brewing) and int(bm.current_step) == int(bm.BrewStep.WHIRLPOOL),
		"clicking Slot 6 → Pale Ale staged at WHIRLPOOL")
	print("slot_picker_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
