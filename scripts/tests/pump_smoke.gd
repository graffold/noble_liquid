# pump_smoke.gd — pump wear + seal/gasket maintenance (PumpState, all pumps).
# Checks: normal wear per use; deadheading cooks the seal much faster; a seal
# past 70% leaks a puddle; a failed pump runs the wort pump at half flow and
# blocks a CIP; replacing the seal needs a Pump Seal, the gaskets need 2 Gaskets,
# both take game time and can't be done while running; the real WortPump routes
# deadhead damage into PumpState and migrates old saves; the Pump Seal recipe
# exists; the service menu opens; save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/pump_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[PUMP] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	var ps = root.get_node("/root/PumpState")
	var inv = root.get_node("/root/CraftingInventory")
	var tm = root.get_node("/root/TimeManager")
	ps.reset()
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var world := Node2D.new()
	world.name = "World"
	scene.add_child(world)
	await process_frame

	# ── wear ──────────────────────────────────────────────────────────────────
	ps.add_use_wear("wort_pump")
	_check(is_equal_approx(ps.seal("wort_pump"), 2.0) and is_equal_approx(ps.gasket("wort_pump"), 1.5), "one brew: seal 2%, gaskets 1.5%")
	var brews_to_leak: int = int(ceil(ps.LEAK_AT / 2.0))
	_check(brews_to_leak == 35, "normal wear alone: ~35 brews before the seal leaks")
	ps.reset()
	ps.add_deadhead("wort_pump", 6.0 * 5.0)   # 5 s of full deadhead
	_check(is_equal_approx(ps.seal("wort_pump"), 30.0) and is_equal_approx(ps.gasket("wort_pump"), 10.5),
			"5 s deadhead = 30% seal (15 brews' worth), gaskets 10.5%")
	ps.add_use_wear("cip_pump", 2.0)
	_check(is_equal_approx(ps.seal("cip_pump"), 2.0), "CIP pump: normal wear only (1% seal per cycle)")
	ps.add_seal_hit("de_filter_1", ps.BLOWOUT_SEAL_HIT)
	_check(is_equal_approx(ps.seal("de_filter_1"), 10.0), "DE filter blowout jolts its pump seal")

	# ── leak + failure ───────────────────────────────────────────────────────
	ps.set_wear("wort_pump", 69.0, 0.0)
	var n0: int = get_nodes_in_group("messes").size()
	ps.add_use_wear("wort_pump", 1.0, Vector2(400, 400))
	await process_frame
	_check(ps.is_leaking("wort_pump") and get_nodes_in_group("messes").size() == n0 + 1, "seal past 70% leaks a puddle after a run")
	_check(ps.flow_mult("wort_pump") == 1.0, "leaking pump still pumps full flow")
	ps.set_wear("wort_pump", 100.0, 0.0)
	_check(ps.is_failed("wort_pump") and ps.flow_mult("wort_pump") == 0.5, "failed wort pump = half flow")
	ps.set_wear("cip_pump", 0.0, 100.0)
	var cs = root.get_node("/root/CipSupplies")
	var cc: Dictionary = cs.can_cip(null)
	_check(not bool(cc.ok) and str(cc.reason).find("failed") >= 0, "failed CIP pump (gaskets) blocks a CIP")

	# ── maintenance ──────────────────────────────────────────────────────────
	var kits0: int = inv.get_count("seal_gasket_kit")
	if kits0 > 0:
		inv.remove("seal_gasket_kit", kits0)
	ps.set_wear("wort_pump", 80.0, 40.0)
	_check(ps.service("wort_pump").find("Seal & Gasket Kit") >= 0, "no Seal & Gasket Kit → can't service")
	inv.add("seal_gasket_kit", 1)
	_check(ps.service("wort_pump", true).find("brewing") >= 0, "brewhouse pump: not while brewing")
	var t0: float = float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)
	_check(ps.service("wort_pump") == "" and ps.seal("wort_pump") == 0.0 and ps.gasket("wort_pump") == 0.0
			and inv.get_count("seal_gasket_kit") == 0, "one kit replaces seals AND gaskets")
	var t1: float = float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)
	_check(absf((t1 - t0) - ps.SERVICE_MINUTES) < 1.0, "took %d game minutes" % int(t1 - t0))
	var rec = CraftingRecipeDatabase.find_recipe("metal", "seal_gasket_kit")
	_check(rec != null and int((rec.inputs as Dictionary).get("gasket", 0)) == 3, "Seal & Gasket Kit recipe at the metal shop")
	inv.add("seal_gasket_kit", kits0)

	# ── "in use" covers the whole brew day ───────────────────────────────────
	var BM := GDScript.new()
	BM.source_code = "extends Node\nvar is_brewing := false\nvar auto_brew_active := false\nvar current_step := -1\n"
	BM.reload()
	var bm: Node = BM.new()
	bm.add_to_group("brewhouse_manager")
	scene.add_child(bm)

	# ── the real WortPump ────────────────────────────────────────────────────
	ps.reset()
	var WP = load("res://scripts/brewing/wort_pump.gd")
	var wp = WP.new()
	var vis := ColorRect.new()
	vis.name = "Visual"
	wp.add_child(vis)
	world.add_child(wp)
	await process_frame
	wp.add_deadhead_damage(12.0)
	_check(is_equal_approx(ps.seal("wort_pump"), 12.0) and is_equal_approx(wp.pump_damage, 12.0), "WortPump deadhead → PumpState seal")
	wp.add_use_wear(1.0)
	_check(is_equal_approx(ps.seal("wort_pump"), 14.0), "WortPump normal wear per brew")
	ps.reset()
	wp.load_save_data({"equipment_id": "wort_pump", "pump_damage": 55.0})
	_check(is_equal_approx(ps.seal("wort_pump"), 55.0), "old save: pump_damage becomes seal wear")
	_check(wp.is_in_group("pumps") and wp.pump_id() == "wort_pump", "WortPump is in the pumps group")
	_check(not wp.is_running(), "no brew → wort pump can be serviced")
	bm.current_step = 0      # transfer malt — first stage of the brew day
	_check(wp.is_running(), "transfer malt (first stage) → in use")
	bm.current_step = 3      # lauter
	bm.is_brewing = true
	_check(wp.is_running(), "lauter → in use")
	bm.current_step = -1
	bm.is_brewing = false
	bm.auto_brew_active = true
	_check(wp.is_running(), "staff brew day → in use")
	bm.auto_brew_active = false
	wp.open_pump_service()
	await process_frame
	var menu = scene.get_node_or_null("PumpServiceMenu")
	_check(menu != null, "service menu opens")
	if menu:
		menu._close()

	# ── save ─────────────────────────────────────────────────────────────────
	ps.set_wear("de_filter_2", 33.0, 44.0)
	var data: Dictionary = JSON.parse_string(JSON.stringify(ps.get_save_data()))
	ps.reset()
	ps.load_save_data(data)
	_check(is_equal_approx(ps.seal("de_filter_2"), 33.0) and is_equal_approx(ps.gasket("de_filter_2"), 44.0), "wear survives save/load")

	ps.reset()
	print("[PUMP] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
