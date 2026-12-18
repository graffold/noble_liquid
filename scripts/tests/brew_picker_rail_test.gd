extends SceneTree
# Brew picker category rail: opens on the newest never-brewed recipe (Newest),
# else the flagship; LB/RB flip categories; Retire hides a recipe from every
# list but Retired.
var fails := 0

func _frames(n: int) -> void:
	for i in n: await process_frame
func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1
func _press(b: int) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = true
	Input.parse_input_event(e); await _frames(2)
	var u := InputEventJoypadButton.new(); u.button_index = b; u.pressed = false
	Input.parse_input_event(u); await _frames(2)

func _r(n: String, style: String) -> Dictionary:
	return {"name": n, "style": style, "grain_total_lbs": 300.0, "base_malt": "American 2-Row",
		"base_malt_pct": 100.0, "specialty_malts": [], "hops": []}

func _sel_name(menu, ov) -> String:
	var list: ItemList = ov.find_children("*", "ItemList", true, false)[0]
	var s := list.get_selected_items()
	return "" if s.is_empty() else list.get_item_text(s[0])

func _init() -> void:
	await process_frame
	root.get_node("/root/GameManager").is_new_game = false
	var lib = root.get_node("/root/RecipeLibrary")
	var bl = root.get_node("/root/BrewLog")
	lib.recipes = [_r("Old Pale", "American Pale Ale"), _r("Pumpkin Kick", "Pumpkin Ale"), _r("Fresh Rye", "Rye IPA")]
	bl.all_brews = [{"beer_name": "Old Pale"}, {"beer_name": "Pumpkin Kick"}]

	var menu = load("res://scripts/ui/brewhouse_menu.gd").new()
	root.add_child(menu)
	await _frames(3)

	var ov = menu._build_brew_picker(lib.recipes)
	menu.add_child(ov)
	await _frames(3)
	_ok("opens on Newest (cat=%s)" % menu._picker_cat, menu._picker_cat == "newest")
	_ok("never-brewed 'Fresh Rye' highlighted (%s)" % _sel_name(menu, ov), _sel_name(menu, ov).contains("Fresh Rye"))

	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	_ok("RB -> Seasonal (cat=%s)" % menu._picker_cat, menu._picker_cat == "seasonal")
	_ok("Seasonal holds Pumpkin Kick", menu._brew_cat_members(lib.recipes, "seasonal").size() >= 1)
	await _press(JOY_BUTTON_LEFT_SHOULDER)
	_ok("LB -> back to Newest", menu._picker_cat == "newest")

	# retire the selected one
	var retire: Button = null
	for b in ov.find_children("*", "Button", true, false):
		if b.text == "Retire Recipe": retire = b
	_ok("Retire button present", retire != null)
	if retire:
		retire.pressed.emit()
		await _frames(2)
		_ok("Fresh Rye flagged retired", bool(lib.recipes[2].get("retired", false)))
		_ok("gone from All", not menu._brew_cat_members(lib.recipes, "all").has(2))
		_ok("in Retired", menu._brew_cat_members(lib.recipes, "retired").has(2))
	ov.queue_free()
	await _frames(2)

	# everything brewed now -> no never-brewed recipe; falls back (flagship or top)
	bl.all_brews.append({"beer_name": "Fresh Rye"})
	var pick: int = menu._default_brew_pick(lib.recipes)
	_ok("all brewed -> falls back to a valid pick (%d)" % pick, pick >= 0 and pick < lib.recipes.size())

	print("RESULT: %s (%d fail)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)
