# still_pad_and_forage_smoke.gd — user 11-26:
#  1) the still's mash bill on a controller: the pad can reach the Corn "+",
#     and pressing it keeps the highlight on "+" (the body rebuilds each press);
#  2) forest fruit: standing on a spot shows "Press [E] to pick up Apples (20 lb)"
#     ([A] on a pad), picking hides the spot + prompt and adds the fruit.
# Run:  Godot --headless --path . -s res://scripts/tests/still_pad_and_forage_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[STILLPAD] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _key(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await _frames(2)
	var u := InputEventAction.new()
	u.action = action
	u.pressed = false
	Input.parse_input_event(u)
	await _frames(2)

func _focus_fk() -> String:
	var f: Control = root.gui_get_focus_owner()
	return str(f.get_meta("fk", "")) if f != null else "<none>"

func _run() -> void:
	var ms = root.get_node("/root/MoonshineState")
	var lr = root.get_node("/root/LessonRunner")
	var inv = root.get_node("/root/CraftingInventory")
	var pu = root.get_node("/root/PadUI")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	ms.reset()
	ms.still_found = true
	ms.still_fixed = true
	ms.cave_water_piped = true
	ms.cave_pump = true
	ms.cave_pump_charge = 100.0
	ms.add_off_books("corn", 50.0)
	ms.add_off_books("malt", 8.0)
	change_scene_to_file("res://scenes/forest.tscn")
	await _frames(40)
	var forest = current_scene

	# ── 1) still mash bill on a pad ─────────────────────────────────────────
	var still = forest.find_child("MoonshineStill", true, false)
	_check(still != null, "the still is in the forest")
	still.interact_from_manager()
	await _frames(6)
	var body: Control = still.get("_body")
	var plus: Button = null
	for c in body.find_children("*", "Button", true, false):
		if str(c.get_meta("fk", "")) == "plus:corn":
			plus = c
	_check(plus != null and not plus.disabled, "Corn has a working + button")
	# pad route: from the recipe buttons, D-pad down then right reaches a + / −
	var mixed: Button = null
	for c in body.find_children("*", "Button", true, false):
		if str(c.get_meta("fk", "")) == "recipe:mixed":
			mixed = c
	mixed.grab_focus()
	await _frames(2)
	await _key("ui_down")
	var after_down := _focus_fk()
	_check(after_down.begins_with("minus:") or after_down.begins_with("plus:"), "D-pad down from the recipe lands on a row's −/+ (%s)" % after_down)
	if after_down.begins_with("minus:"):
		await _key("ui_right")
	var on := _focus_fk()
	_check(on.begins_with("plus:"), "D-pad right reaches the + (%s)" % on)
	# make sure we're on corn's +
	plus.grab_focus()
	await _frames(2)
	for i in 3:
		await _key("ui_accept")
	var bill: Dictionary = still.get("_bill")
	_check(float(bill.get("corn", 0.0)) > 0.0, "pressing A on + adds corn (%.0f lb)" % float(bill.get("corn", 0.0)))
	_check(_focus_fk() == "plus:corn", "the highlight stays on Corn's + after each press (%s)" % _focus_fk())
	var lb_before: float = float(bill.get("corn", 0.0))
	await _key("ui_left")
	_check(_focus_fk() == "minus:corn", "D-pad left goes to Corn's − (%s)" % _focus_fk())
	await _key("ui_accept")
	_check(float((still.get("_bill") as Dictionary).get("corn", 0.0)) < lb_before, "A on − takes corn back out")
	_check(_focus_fk() == "minus:corn", "highlight stays on − too")
	still._close()
	await _frames(3)

	# ── 2) forest fruit pickup prompt (apples fruit in fall, a quarter a pick) ─
	var tm = root.get_node("/root/TimeManager")
	tm.month = 10
	tm.current_season = FruitDB.FALL
	var apple = null
	for n in forest.find_children("Forage*", "Area2D", true, false):
		if str(n.get("yield_var")) == "apples":
			apple = n
			break
	_check(apple != null, "there's an apple tree in the forest")
	root.get_node("/root/ForestState").patches.erase(apple.patch_id)
	apple._refresh_visual()
	var player = forest.find_child("Player", true, false)
	var prompt: Label = apple.get_node("PickPrompt")
	_check(not prompt.visible, "no prompt while you're away")
	apple._on_body_entered(player)
	await _frames(2)
	_check(prompt.visible, "standing on it shows the prompt")
	var ptxt: String = str(prompt.get_meta("_kb_text", prompt.text))
	_check(prompt.text.contains("pick Apples (10 lb") or ptxt.contains("pick Apples (10 lb"),
			"prompt names the fruit + a quarter of the crop: '%s'" % prompt.text)
	_check(pu.pad_prompt("Press [E] to pick Apples (10 lb)") == "Press [A] to pick Apples (10 lb)", "on a pad it says Press [A]")
	var carry = root.get_node("/root/CarryState")
	carry.reset()
	var before: int = int(carry.carried_of("apples"))
	apple.interact_from_manager()
	await _frames(2)
	_check(prompt.visible, "the tree still has fruit, so the prompt stays")
	_check(int(carry.carried_of("apples")) == before + 10, "10 lb (¼ of the tree) go into your basket")
	_check(is_equal_approx(apple.patch_left(), 30.0), "30 lb left on the tree")
	apple._on_body_exited(player)

	print("[STILLPAD] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
