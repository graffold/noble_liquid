# recipe_plans_smoke.gd — "Bottle release" / "Coolship" on a recipe (both modes), the
# friendly note, and the wax top on big bottles only.
# Run:  Godot --headless --path . -s res://scripts/tests/recipe_plans_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[PLANS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _pick(p, style: String) -> void:
	for i in p.style_dropdown.item_count:
		if p.style_dropdown.get_item_text(i) == style:
			p.style_dropdown.select(i)
			p.style_dropdown.item_selected.emit(i)

func _editor():
	for c in current_scene.get_children():
		if c.get_script() and String(c.get_script().resource_path).ends_with("livery_editor.gd") and not c.is_queued_for_deletion():
			return c
	return null

func _run() -> void:
	root.get_node("/root/SaveSystem").active_slot = -1
	var home := Node2D.new()
	root.add_child(home)
	current_scene = home
	await _frames(2)
	var lib = root.get_node("/root/RecipeLibrary")
	var scene = load("res://scenes/recipe_creation.tscn")
	for mode in ["easy", "advanced"]:
		var p = scene.instantiate()
		p.set_brewhouse(5)
		p.load_recipe({"mode": mode, "name": "Plan " + mode})
		current_scene.add_child(p)
		await _frames(3)
		_check(not p.release_check.button_pressed and not p._plan_note.visible, mode + ": nothing ticked, no note")
		_pick(p, "American Pale Ale")
		p.release_check.button_pressed = true
		await _frames(1)
		_check(p._plan_note.visible and "you do you" in p._plan_note.text, mode + ": ordinary beer gets a friendly word (%s)" % p._plan_note.text)
		_check(not p.save_button.disabled, mode + ": and can still be saved")
		_check(p.plan_note("Imperial Stout", 9.5, true, false) == "" and p.plan_note("Barrel-Aged Sour", 6.0, true, false) == "",
				mode + ": big or sour beers don't")       # (styles a new brewer hasn't learned yet)
		p.coolship_check.button_pressed = true
		await _frames(1)
		_check("Outside Transfer Panel" in p._plan_note.text, mode + ": coolship says what to do on brew day")
		p.save_button.pressed.emit()
		await _frames(3)
		var r: Dictionary = lib.recipes[-1]
		_check(r["bottle_release"] and r["coolship"], mode + ": saved with the recipe")

		# The label opens on a big bottle, dipped.
		var ed = _editor()
		_check(ed != null and ed.design.container == 3 and ed.design.has_wax(), mode + ": label starts on a waxed 22oz")
		_check(ed._wax_row.visible and not ed._crown_row.visible, "wax colour instead of the crown")
		ed.design.container = 2
		ed._refresh_container_dependent()
		_check(not ed.design.has_wax() and not ed._wax_check.visible and not ed._wax_row.visible and ed._crown_row.visible, "no wax on a 12oz")
		ed.design.container = 3
		ed._refresh_container_dependent()
		ed.design.wax_color = Color("#224488")
		ed._on_save()
		await _frames(2)
		_check(bool(r["livery"]["waxed"]) and str(r["livery"]["wax_color"]).begins_with("224488"), "wax colour saved on the label")

		var again = scene.instantiate()
		again.load_recipe(r)
		current_scene.add_child(again)
		await _frames(3)
		_check(again.release_check.button_pressed and again.coolship_check.button_pressed, mode + ": still ticked when you open it again")
		again._on_close_pressed()
		await _frames(2)
	var RD = load("res://scripts/taproom/release_day.gd")
	var styles: Array = root.get_node("/root/TaproomEventsState").available_styles()
	var i: int = RD.closest_style("Imperial Stout", styles)
	_check(i >= 0 and RD.style_matches(str(styles[i]), {"target_style": "Imperial Stout"}), "the Planner starts on its style (%s)" % (styles[i] if i >= 0 else "none"))
	var tex = load("res://assets/livery/containers/bottle22_wax_tint.png")
	_check(tex != null and tex.get_size() == load("res://assets/livery/containers/bottle22_metal.png").get_size(), "wax lines up with the bottle")
	print("[PLANS] %s" % ("PASS" if fail == 0 else "FAIL — %d problem(s)" % fail))
	quit(1 if fail else 0)
