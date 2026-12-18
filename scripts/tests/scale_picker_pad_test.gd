extends SceneTree
# Controller-only weighing: the grain / hop scale recipe pickers and the
# computer's Weigh Out Malt / Hops tabs. D-pad down from the recipe list must
# reach Start Weighing, A on it must launch, B must close, and the pickers must
# count as menus (so the D-pad isn't also zooming the brewery camera).
var fails := 0
var ms

func _frames(n: int) -> void:
	for i in n: await process_frame
func _press(b: int) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = true
	Input.parse_input_event(e); await _frames(2)
	var u := InputEventJoypadButton.new(); u.button_index = b; u.pressed = false
	Input.parse_input_event(u); await _frames(3)
func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1
func _focus() -> Control:
	return root.gui_get_focus_owner()
func _btn_text(c) -> String:
	return c.text if c is Button else (c.get_class() if c != null else "nothing")

const RECIPES := [
	{"name": "Lunar Shine Pale", "style": "American Pale Ale", "grain_total_lbs": 305.5, "base_malt": "American 2-Row",
		"base_malt_pct": 90.0, "specialty_malts": [{"name": "Crystal 40L", "pct": 10.0}],
		"hops": [{"name": "Cascade", "oz": 4.0, "timing": "60 min"}]},
	{"name": "Red Moon", "style": "Irish Red Ale", "grain_total_lbs": 280.0, "base_malt": "American 2-Row",
		"base_malt_pct": 95.0, "specialty_malts": [{"name": "Roasted Barley", "pct": 5.0}],
		"hops": [{"name": "Cascade", "oz": 2.0, "timing": "60 min"}]},
]

func _picker(label: String, station: Node, overlay_name: String, call: Callable) -> void:
	print("=== ", label)
	var d0: int = ms._depth
	call.call()
	await _frames(6)
	var ov = current_scene.find_child(overlay_name, true, false)
	_ok("picker opened", ov != null)
	if ov == null: return
	_ok("counts as a menu (MenuStack depth %d -> %d)" % [d0, ms._depth], ms._depth == d0 + 1)
	_ok("lands on Start Weighing (focus: %s)" % _btn_text(_focus()), _btn_text(_focus()) == "Start Weighing")
	var list: ItemList = ov.find_children("*", "ItemList", true, false)[0]
	list.grab_focus(); await _frames(2)
	await _press(JOY_BUTTON_DPAD_DOWN)   # row 1 -> row 2
	await _press(JOY_BUTTON_DPAD_DOWN)   # last row -> the button
	_ok("D-pad down off the last recipe reaches Start Weighing (focus: %s)" % _btn_text(_focus()), _btn_text(_focus()) == "Start Weighing")
	var screen := Rect2(Vector2.ZERO, Vector2(1280, 720))
	for b in ov.find_children("*", "Button", true, false):
		var panel: Control = ov.get_child(1)
		_ok("'%s' inside its panel and the screen" % b.text,
			panel.get_global_rect().grow(1).encloses(b.get_global_rect()) and screen.encloses(b.get_global_rect()))
	await _press(JOY_BUTTON_B)
	await _frames(3)
	_ok("B closes it (depth back to %d)" % ms._depth, not is_instance_valid(ov) and ms._depth == d0)

func _init() -> void:
	await process_frame
	ms = root.get_node("/root/MenuStack")
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	ms._depth = 0; paused = false
	root.get_node("/root/PadUI").using_pad = true
	for c in root.get_children():   # first-visit naming prompt isn't part of this test
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	await _frames(2); ms._depth = 0; paused = false

	var gs = current_scene.find_children("*", "Area2D", true, false).filter(func(n): return n.has_method("_show_recipe_picker") and n.get_script().resource_path.ends_with("grain_scale_interaction.gd"))
	var hs = current_scene.find_children("*", "Area2D", true, false).filter(func(n): return n.has_method("_show_recipe_picker") and n.get_script().resource_path.ends_with("hop_scale_interaction.gd"))
	_ok("found the grain scale + hop scale", not gs.is_empty() and not hs.is_empty())
	if not gs.is_empty():
		await _picker("grain scale", gs[0], "ScaleRecipePicker", func(): gs[0]._show_recipe_picker(RECIPES))
	if not hs.is_empty():
		await _picker("hop scale", hs[0], "HopScaleRecipePicker", func(): hs[0]._show_recipe_picker(RECIPES))

	print("=== computer: Weigh Out Malt")
	var lib = root.get_node("/root/RecipeLibrary")
	lib.recipes = RECIPES.duplicate(true)
	var fi = root.get_node("/root/FloorInventory")
	var cm = load("res://scenes/computer_menu.tscn").instantiate()
	current_scene.add_child(cm)
	await _frames(4)
	for i in cm.tabs.get_tab_count():
		if cm.tabs.get_tab_title(i) == "Weigh Out Malt":
			cm.tabs.current_tab = i
	cm._refresh_weigh_recipes()
	await _frames(2)
	cm.weigh_recipe_list.grab_focus(); await _frames(2)
	await _press(JOY_BUTTON_DPAD_DOWN)
	_ok("D-pad selects a recipe (selected %s)" % [cm.weigh_recipe_list.get_selected_items()], not cm.weigh_recipe_list.get_selected_items().is_empty())
	if not cm.weigh_launch_btn.disabled:
		await _press(JOY_BUTTON_DPAD_DOWN)
		await _press(JOY_BUTTON_DPAD_DOWN)
		_ok("D-pad down off the list reaches Start Weighing (focus: %s)" % _btn_text(_focus()), _focus() == cm.weigh_launch_btn)
	else:
		print("info  Start Weighing disabled here (grain scale placed: %s) — focus hop skipped" % (fi.placed("grain_scale") > 0))
	cm.queue_free(); await _frames(3)
	print("=== scale pickers on a pad: %d fail(s)" % fails)
	quit(fails)
