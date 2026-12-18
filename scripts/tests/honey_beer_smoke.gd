# honey_beer_smoke.gd — honey into a fermenting beer (user 12-03): 82 °Bx wild
# honey lifts the OG in real Plato terms, barely moves the FG, adds ABV; logged.
# Run: godot --headless --path <project> --script scripts/tests/honey_beer_smoke.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _run() -> void:
	var t = load("res://scripts/brewing/fermentor_tank.gd").new()
	root.add_child(t)
	t.current_bbl = 7.0
	t.og_plato = 12.9
	t.fg_plato = 3.2
	t.actual_abv = (12.9 - 3.2) * 0.516
	t.batch_data = {"og_plato": 12.9, "fg_plato": 3.2}
	t.state = t.FermentorState.READY
	_check(t.honey_block_reason() != "", "no honey once the beer's done (%s)" % t.honey_block_reason())
	t.state = t.FermentorState.FERMENTING
	_check(t.honey_block_reason() == "", "honey goes in while it's fermenting")

	var abv0: float = t.actual_abv
	var p: Dictionary = t.honey_preview(50.0)
	# 7 bbl ≈ 1840 lb of 12.9 °P wort; 50 lb of 82 °Bx honey → ~ +1.8 °P
	_check(float(p.d_plato) > 1.5 and float(p.d_plato) < 2.1, "50 lb honey in 7 bbl ≈ +%.2f °P" % float(p.d_plato))
	_check(absf(float(p.fg) - 3.2) < 0.2, "FG barely moves (%.2f °P) — honey ferments out" % float(p.fg))
	t.add_honey(50.0)
	_check(is_equal_approx(t.og_plato, float(p.og)) and t.actual_abv > abv0 + 0.8, "OG %.1f °P, ABV %.1f%% → %.1f%%" % [t.og_plato, abv0, t.actual_abv])
	_check(t.batch_data.get("honey_additions", []).size() == 1 and is_equal_approx(float(t.batch_data.honey_lbs), 50.0), "logged in the batch (50 lb)")
	_check(is_equal_approx(float(t.batch_data.og_plato), t.og_plato), "batch OG updated")

	# flavor: a honey note on the batch, fermenter-strength
	var fp: Dictionary = t.batch_data.get("flavor_profile", {})
	_check(float(fp.get("honey", 0.0)) >= FlavorProfile.PERCEPTION_THRESHOLD, "fermenter honey adds a honey note you can taste (%.2f)" % float(fp.get("honey", 0.0)))
	_check(float(fp.get("floral", 0.0)) > 0.0, "…with a floral edge")
	_check(str(t.batch_data.honey_additions[0].stage) == "fermenter", "logged as a fermenter addition")

	# whirlpool honey rides on the brew → applied at KO, weaker aroma than the fermenter
	var t3 = load("res://scripts/brewing/fermentor_tank.gd").new()
	root.add_child(t3)
	t3.start_fermentation({"name": "Honey Blonde", "abv": 5.0, "attenuation": 0.75, "bbl": 7.0,
			"flavor_profile": {"bready": 0.4}, "flavor_body": 0.6, "honey_whirlpool_lbs": 50.0})
	var plain_og: float = 5.0 / (0.75 * 0.516)
	_check(t3.og_plato > plain_og + 1.5 and t3.actual_abv > 5.8, "whirlpool honey: OG %.1f → %.1f °P, ABV %.1f%% at KO" % [plain_og, t3.og_plato, t3.actual_abv])
	_check(is_equal_approx(t3.current_plato, t3.og_plato), "the tank starts at the honeyed OG")
	var wp: Dictionary = t3.batch_data.get("flavor_profile", {})
	_check(float(wp.get("honey", 0.0)) > 0.0 and float(wp.get("honey", 0.0)) < float(fp.get("honey", 0.0)), "whirlpool honey note %.2f < fermenter %.2f (heat drives aroma off)" % [float(wp.get("honey", 0.0)), float(fp.get("honey", 0.0))])
	_check(float(wp.get("bready", 0.0)) == 0.4, "the recipe's own notes stay")
	_check(float(t3.batch_data.flavor_body) < 0.6, "honey thins the body a touch (%.2f)" % float(t3.batch_data.flavor_body))
	_check(str(t3.batch_data.honey_additions[0].stage) == "whirlpool", "logged as a whirlpool addition")
	t3.queue_free()

	# pure honey check: 1 lb honey into almost nothing → ~82 °P
	var t2 = load("res://scripts/brewing/fermentor_tank.gd").new()
	root.add_child(t2)
	t2.current_bbl = 0.1
	t2.og_plato = 0.0
	t2.fg_plato = 0.0
	var big: Dictionary = t2.honey_preview(100000.0)
	_check(absf(float(big.og) - 82.0) < 1.0, "honey on its own reads ~82 °P (%.1f)" % float(big.og))

	# the shared popup: builds, previews, takes honey from storage
	var host := Node.new()
	root.add_child(host)
	current_scene = host
	var ci = root.get_node_or_null("CraftingInventory")
	ci.counts["honey"] = 20
	var got: Array = [0]
	var pop = load("res://scripts/brewing/honey_add_popup.gd").open(host, "Add Honey — test", "blurb",
		func(lbs: int) -> String: return "preview %d" % lbs,
		func(lbs: int) -> void: got[0] = lbs)
	await process_frame
	_check(pop._preview.text == "preview 10" and pop._amount == 10, "popup opens at 10 lb with a preview")
	pop._set_amount(25)
	_check(pop._amount == 20, "can't pick more than you've got (20 lb)")
	pop._do_add()
	_check(got[0] == 20 and ci.get_count("honey") == 0, "Add takes the honey from storage and hands it over")
	ci.counts.erase("honey")

	t.queue_free()
	t2.queue_free()
	if _fails > 0:
		push_error("honey_beer_smoke FAILED (%d)" % _fails)
		print("FAILED (%d failures)" % _fails)
		quit(1)
	else:
		print("ALL PASSED")
		quit(0)
