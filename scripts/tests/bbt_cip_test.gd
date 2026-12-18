# bbt_cip_test.gd — headless: a bright tank runs the full background CIP like an FV.
# caustic (game time) → rinse wait → sani → finished: tank empty + clean, registry
# cleared; BBT registry ids don't collide with FV ids; pump binds to the BBT;
# fields survive save/load; spray fx appears/disappears with the phase.
# Run: godot --headless --path <project> --script scripts/tests/bbt_cip_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _mk_bbt(id: int) -> Node2D:
	var t = load("res://scripts/brewing/bright_tank.gd").new()
	for nm in ["Visual", "Label"]:
		var c: Control = ColorRect.new() if nm == "Visual" else Label.new()
		c.name = nm
		t.add_child(c)
	t.tank_id = id
	t.capacity_bbl = 15.0
	return t

func _run() -> void:
	await process_frame
	var cs = root.get_node("CipSupplies")
	cs.active_cips.clear()
	cs.cip_clock_credit = 0.0

	var bbt = _mk_bbt(1)
	root.add_child(bbt)
	bbt.state = 3                # KICKED, dirty
	bbt.is_clean = false
	bbt.pints_remaining = 3.0
	await process_frame
	_check(bbt.cip_reg_id() == 1001, "BBT 1 registry id = 1001 (FV 1 keeps 1)")
	_check(cs.reg_id(bbt) == 1001, "CipSupplies.reg_id(BBT) = 1001")
	_check(bbt.get_node_or_null("CipFx") == null, "no fx while idle")

	# A real pump cart beside it binds to the BBT, not to an FV with the same tank_id.
	var cart = load("res://scripts/brewing/cip_pump_cart.gd").new()
	cart.name = "CipPump"
	root.add_child(cart)
	cart.global_position = bbt.global_position + Vector2(-60, 40)
	_check(bool(cs.can_cip(bbt).get("ok", false)), "can CIP the BBT with the pump in reach (%s)" % cs.can_cip(bbt).get("reason", ""))

	bbt.start_cip_caustic(20, { "required_minutes": 20, "sprayball": "rotary" })
	await process_frame
	_check(bbt.cip_phase == "caustic_running", "caustic running")
	_check(cs.active_cips.has(1001), "registry has the BBT under 1001")
	_check(int(cart.bound_tank_id()) == 1001 and cart.bound_tank() == bbt, "pump bound to the BBT")
	_check(bbt.get_node_or_null("CipFx") != null, "spray fx shown while running")
	_check(not bbt.can_take_filter_run({}), "can't take beer mid-CIP")

	cs.cip_clock_credit += 25.0          # 25 game-min pass
	bbt.resolve_cip_timer()
	_check(bbt.cip_phase == "caustic_done", "caustic done after its time → rinse wait")

	# save / load round trip mid-CIP
	var sd: Dictionary = bbt.get_save_data()
	var b2 = _mk_bbt(7)          # its own id: its deferred registry sync must not touch BBT 1
	root.add_child(b2)
	b2.load_save_data(JSON.parse_string(JSON.stringify(sd)))
	_check(b2.cip_phase == "caustic_done" and int(b2.cip_inputs.get("required_minutes", 0)) == 20, "CIP state survives save/load")
	await process_frame
	_check(cs.active_cips.has(1007), "loaded tank re-registers itself (1007)")
	b2.cip_phase = "idle"
	b2._sync_cip_registry()
	b2.queue_free()

	bbt.start_cip_sani(10, true)
	_check(bbt.cip_phase == "sani_running", "sani running")
	cs.cip_clock_credit += 12.0
	bbt.resolve_cip_timer()
	await process_frame
	await process_frame
	_check(bbt.cip_phase == "idle", "finished → idle")
	_check(bbt.state == 0 and bbt.pints_remaining == 0.0, "tank emptied (EMPTY, 0 pints)")
	_check(bbt.is_clean, "tank clean after a full CIP (band %s)" % bbt.last_cip_band)
	_check(not cs.active_cips.has(1001), "registry cleared")
	_check(not bbt.last_cip_result.is_empty(), "result kept for the popup")
	_check(bbt.get_node_or_null("CipFx") == null or bbt.get_node("CipFx").is_queued_for_deletion(), "fx removed when idle")

	cs.active_cips.clear()
	cs.cip_clock_credit = 0.0
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
