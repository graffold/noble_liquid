# wrong_yeast_test.gd — a yeast that doesn't suit the style costs points (user 12-28): what the
# yeast menu picks reaches the beer score, and so does the yeast in a recipe that staff brew.
# Run: godot --headless --path . --script res://scripts/tests/wrong_yeast_test.gd
extends SceneTree

const KEY := "yeast_substitution_penalty"
var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[YEAST] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _run() -> void:
	await process_frame
	var BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	var YD = load("res://scripts/data/yeast_database.gd")
	var BSD = load("res://scripts/data/beer_style_database.gd")
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene

	# ── every substitute on the menu costs points, and a worse one costs more ──
	var off: Array = []
	for s in BSD.all_styles():
		var d := {"target_style": s.style_name, "actual_abv": (s.abv_min + s.abv_max) / 2.0, "actual_ibu": (s.ibu_min + s.ibu_max) / 2.0,
			"actual_srm": (s.srm_min + s.srm_max) / 2.0, "body_score": (s.sweetness_min + s.sweetness_max) / 2.0, "mash_time_min": 60,
			"mash_temp_f": MashCalculator.ideal_mash_temp_for_style(s.sweetness_min, s.sweetness_max)}
		var right: float = BQC.score(BQC.batch_from_data(d)).total_score
		for y in YD.all_yeasts():
			var pen: float = YD.brew_penalty({"style": s.style_name, "yeast": y.display_name})
			var lost: float = right - BQC.score(BQC.batch_from_data(d.merged({KEY: pen}))).total_score
			var menu: float = BSD.get_yeast_penalty(s.style_name, y.family)
			if not is_equal_approx(pen, menu if menu >= 0.0 else YD.UNSUITED_PENALTY) or absf(lost - pen * 24.0) > 0.05:
				off.append("%s with %s: %.2f, %.1f points" % [s.style_name, y.display_name, pen, lost])
	for o in off:
		print("[YEAST]      ", o)
	_check(off.is_empty(), "every style and yeast: 0.05 costs 1.2 points, 0.20 costs 4.8, one that can't brew it 12")
	_check(YD.brew_penalty({"style": "American IPA", "yeast": "Pacific Hoppy", "yeast_name": "Fogbreak"}) == 0.15, "the yeast that was pitched counts, not the recipe's")
	_check(YD.brew_penalty({"style": "Saison", "yeast": "Farmhouse"}) == 0.0 and YD.brew_penalty({}) == 0.0, "a yeast or style the game doesn't know costs nothing")

	# ── picked in the real yeast menu → brewed → in the tank → out of it ──────
	var inv = root.get_node("IngredientInventory")
	for y in YD.all_yeasts():
		inv.set(y.inventory_var, 0)
	inv.fogbreak_packets = 1
	var stub := GDScript.new()      # the menu, minus the mash-in minigame it opens next
	stub.source_code = "extends \"res://scripts/ui/brewhouse_menu.gd\"\nfunc _ready() -> void:\n\tpass\nfunc _launch_mash_in(_r: Dictionary) -> void:\n\tpass\n"
	stub.reload()
	var menu_node = stub.new()
	scene.add_child(menu_node)
	var recipe := {"name": "Hop Boat", "style": "American IPA", "yeast": "Pacific Hoppy", "abv": 6.0, "bbl": 5.0}
	menu_node._launch_yeast_selection(recipe)
	await process_frame
	var confirm: Array = scene.find_children("*", "Button", true, false).filter(func(b): return b.text == "Confirm & Mash In")
	_check(confirm.size() == 1, "the yeast menu opened")
	if confirm.size() == 1:
		confirm[0].pressed.emit()
	_check(recipe.get("yeast_name") == "Fogbreak" and recipe.get(KEY) == 0.15, "picking Fogbreak for an American IPA is written on the brew")
	_check((await _brew(scene, recipe)).get(KEY) == 0.15, "…and the finished beer remembers it")

	# ── brews that never saw that menu, or were saved before the fix ──────────
	var staff := {"name": "Staff Wheat", "style": "Hefeweizen", "yeast": "Pub Classic", "abv": 5.0, "bbl": 5.0, "true_to_brand": 90.0}
	_check((await _brew(scene, staff)).get(KEY) == YD.UNSUITED_PENALTY, "staff brew a hefeweizen with English yeast: it costs points")
	_check((await _brew(scene, staff.merged({"yeast": "Bavarian Wheat"}, true))).get(KEY) == 0.0, "…with the right yeast it doesn't")
	var old := {"name": "Old Save", "style": "Berliner Weisse", "yeast": "Old Country Lager", "yeast_name": "Pacific Hoppy", "yeast_penalty": 0.15, "abv": 3.5, "bbl": 5.0}
	_check((await _brew(scene, old)).get(KEY) == 0.15, "a brew from an old save gets the points its menu showed")

	print("[YEAST] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)

## Knocks this brew out into a fermenter, then takes the finished beer out of it.
func _brew(scene: Node, recipe: Dictionary) -> Dictionary:
	var bm = load("res://scripts/brewing/brewhouse_manager.gd").new()
	var tank = load("res://scripts/brewing/fermentor_tank.gd").new()
	scene.add_child(bm)
	scene.add_child(tank)
	await process_frame
	bm.is_brewing = true
	bm.active_recipe = recipe.duplicate(true)
	bm._finish_brew(tank)
	tank.state = tank.FermentorState.READY
	var out: Dictionary = tank.transfer_to_filter().get("batch_data", {})
	bm.queue_free()
	tank.queue_free()
	return out
