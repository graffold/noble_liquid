# ko_multipath_test.gd — headless: an in-world knockout through a REAL branching
# network, flipping valves on the fly and checking every outcome.
#
#   Kettle ─[OutputValve]─ P0 ─ T1 ─┬─ VA ─ PA ═hose═[FV1 inlet]─ FV #1
#                                   └─ PM ─ T2 ─┬─ VB ─ PB ═hose═[FV2 inlet]─ FV #2
#                                               └─ VC ─ DRAIN
#   (VA / VB / VC = butterfly valves, ═hose═ = ground hose, [..] = TankValve)
#
# Run: godot --headless --path <project> --script scripts/tests/ko_multipath_test.gd
extends SceneTree

var _fails := 0
var ko = null
var parts: Dictionary = {}
var hoses: Dictionary = {}
var fv1 = null
var fv2 = null
var fv1_in = null
var fv2_in = null
var kettle_valve = null

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _settle() -> void:
	for i in range(4):
		await process_frame

func _st(key: String) -> String:
	return String(parts[key].get_meta("ko_state", "?"))

func _hs(key: String) -> String:
	return String(hoses[key].get_meta("ko_state", "?"))

func _active_ids() -> Array:
	var out: Array = []
	for f in ko.active_fvs:
		out.append(int(f.tank_id))
	out.sort()
	return out

func _click(n) -> void:
	# A real left-click on the valve: parts toggle via their click handler,
	# TankValves via theirs (KO badge → toggle, not a menu).
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	if n is TankValve:
		n._on_input_event(null, ev, 0)
	else:
		n._toggle_valve()

func _run() -> void:
	await process_frame
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene

	# ── Kettle with its outlet valve ──
	var kettle := Node2D.new()
	kettle.name = "Kettle"
	scene.add_child(kettle)
	kettle_valve = load("res://scripts/brewing/tank_valve.gd").new()
	kettle_valve.name = "OutputValve"
	kettle.add_child(kettle_valve)

	# ── Parts ──
	var maker = load("res://scripts/brewing/pipe_part.gd").new()
	maker.part_key = "pipe_3ft"
	scene.add_child(maker)
	var specs := {"P0": "pipe_3ft", "T1": "t_fitting", "VA": "butterfly_valve", "PA": "pipe_3ft",
		"PM": "pipe_3ft", "T2": "t_fitting", "VB": "butterfly_valve", "PB": "pipe_3ft",
		"VC": "butterfly_valve", "DR": "drain_hose"}
	var x := 0.0
	for k in ["P0", "T1", "VA", "PA", "PM", "T2", "VB", "PB", "VC", "DR"]:
		var p = maker._create_part_by_key(specs[k])
		p.part_key = specs[k]
		scene.add_child(p)
		p.position = Vector2(100 + x, 300)
		x += 60.0
		parts[k] = p
	maker.queue_free()
	await process_frame
	_check(parts["T1"].ports.size() == 3 and parts["DR"].ports.size() >= 1,
		"built a T-fitting (3 ports) and a drain hose part")

	var c := func(a: String, ai: int, b: String, bi: int):
		var ok: bool = parts[a].connect_port(ai, parts[b], bi)
		if not ok:
			print("  (manual link %s.%d ↔ %s.%d)" % [a, ai, b, bi])
			parts[a].ports[ai]["connected_to_part"] = parts[b]
			parts[b].ports[bi]["connected_to_part"] = parts[a]
	c.call("P0", 1, "T1", 0)
	c.call("T1", 1, "VA", 0)
	c.call("VA", 1, "PA", 0)
	c.call("T1", 2, "PM", 0)
	c.call("PM", 1, "T2", 0)
	c.call("T2", 1, "VB", 0)
	c.call("VB", 1, "PB", 0)
	c.call("T2", 2, "VC", 0)
	c.call("VC", 1, "DR", 0)

	# ── Fermentors with inlet valves, hosed to the branch ends ──
	var fv_script = load("res://scripts/brewing/fermentor_tank.gd")
	var tv_script = load("res://scripts/brewing/tank_valve.gd")
	var hose_script = load("res://scripts/brewing/hose_ground.gd")
	fv1 = fv_script.new()
	fv1.tank_id = 1
	fv2 = fv_script.new()
	fv2.tank_id = 2
	scene.add_child(fv1)
	scene.add_child(fv2)
	fv1.position = Vector2(300, 500)
	fv2.position = Vector2(600, 500)
	fv1_in = tv_script.new()
	fv1_in.valve_id = "racking_arm"
	fv1.add_child(fv1_in)
	fv2_in = tv_script.new()
	fv2_in.valve_id = "racking_arm"
	fv2.add_child(fv2_in)
	for pair in [["A", "PA", fv1, fv1_in], ["B", "PB", fv2, fv2_in]]:
		var h = hose_script.new()
		h.source_owner = parts[pair[1]]
		h.target_owner = pair[2]
		h.target_valve = pair[3]
		h.path_points = PackedVector2Array([parts[pair[1]].global_position, pair[2].global_position])
		scene.add_child(h)
		hoses[pair[0]] = h
	await process_frame

	# Everything shut except the kettle outlet + FV inlets
	for k in ["VA", "VB", "VC"]:
		parts[k].is_open = false
	parts["DR"].is_open = false
	kettle_valve.is_open = true
	fv1_in.is_open = true
	fv2_in.is_open = true

	# ── Start an in-world knockout over the whole network ──
	var all_parts: Array = []
	for k in ["P0", "T1", "VA", "PA", "PM", "T2", "VB", "PB", "VC", "DR"]:
		all_parts.append(parts[k])
	ko = load("res://scripts/brewing/knockout_minigame.gd").new()
	ko.name = "KnockoutMinigame"
	ko.world_mode = true
	root.add_child(ko)
	await process_frame
	ko.start({"yeast_name": "Pacific Hoppy", "style_name": "IPA", "recipe_name": "Multipath",
		"boil_volume_bbl": 5.0, "wort_srm": 6.0, "pathway_mode": true,
		"pathway_parts": all_parts,
		"pathway_valve_parts": [parts["VA"], parts["VB"], parts["VC"], parts["DR"]],
		"vessel_valve_node": kettle_valve, "drain_part": parts["DR"], "bk_vessel": kettle})
	await process_frame
	_check(ko.get("_fv_links").size() == 2, "found both fermentor links (%d)" % ko.get("_fv_links").size())
	var vp := root.get_viewport()
	_check(vp.physics_object_picking_sort and vp.physics_object_picking_first_only,
		"KO: clicks go to the topmost thing only (picking sorted)")
	_check(ko.get("_vis").get("_root_part") == parts["P0"], "flow starts at the kettle-side pipe")
	ko._on_start_pressed()
	ko._on_pump_wheel_turned(0.6)
	await _settle()

	print("— 1. every branch valve shut —")
	_check(int(parts["VA"].z_index) >= 50 and int(fv1_in.z_index) >= 50, "KO valves lifted above hoses/tanks for clicking (VA z=%d, FV1 inlet z=%d)" % [parts["VA"].z_index, fv1_in.z_index])
	_check(_active_ids().is_empty(), "no fermentor filling")
	_check(ko.get("_deadheading"), "pump is deadheading (nowhere to go)")
	_check(_st("VA") == "deadhead" and _st("P0") == "deadhead", "reached pipe pulses red (P0=%s VA=%s)" % [_st("P0"), _st("VA")])
	_check(_st("PA") == "blocked" and _st("PB") == "blocked", "pipes past shut valves are red (PA=%s PB=%s)" % [_st("PA"), _st("PB")])

	print("— 2. open VA → FV #1 —")
	_click(parts["VA"])
	await _settle()
	_check(_active_ids() == [1], "filling FV #1 only %s" % str(_active_ids()))
	_check(not ko.get("_deadheading"), "no deadhead")
	_check(_st("PA") == "flowing" and _hs("A") == "flowing", "branch A + hose flowing (PA=%s hose=%s)" % [_st("PA"), _hs("A")])
	_check(_st("PM") == "dead_leg" and _st("T2") == "dead_leg", "branch to the shut VB/VC is a dead leg (PM=%s T2=%s)" % [_st("PM"), _st("T2")])
	_check(_st("PB") == "blocked" and _hs("B") == "blocked", "past VB red, hose B red (PB=%s hose=%s)" % [_st("PB"), _hs("B")])
	_check(String(parts["VA"].get_meta("ko_valve", "")) == "open" and String(parts["VB"].get_meta("ko_valve", "")) == "closed",
		"VA shows ▲, VB shows X")
	_check("FV #1" in ko.get("_target_label").text, "HUD: '%s'" % ko.get("_target_label").text)

	print("— 3. close FV #1's inlet valve on the fly —")
	_click(fv1_in)
	await _settle()
	_check(not fv1_in.is_open, "FV #1 inlet shut by click")
	_check(_active_ids().is_empty(), "FV #1 no longer filling")
	_check(_st("PA") == "dead_leg" or _st("PA") == "deadhead", "branch A now dead-ends at the shut inlet (PA=%s)" % _st("PA"))
	_check(ko.get("_deadheading"), "deadhead — the only outlet is shut")
	_check(_hs("A") in ["blocked", "deadhead"], "hose A red (%s)" % _hs("A"))
	_click(fv1_in)
	await _settle()
	_check(_active_ids() == [1], "reopen inlet → FV #1 filling again")

	print("— 4. open VB too → split flow —")
	_click(parts["VB"])
	await _settle()
	_check(_active_ids() == [1, 2], "both FVs open %s" % str(_active_ids()))
	_check("SPLIT" in ko.get("_target_label").text, "HUD warns SPLIT")
	_check(fv1.get_node("KoFvMarker").mode == "split" and fv2.get_node("KoFvMarker").mode == "split", "both FVs marked SPLIT")
	var l0: float = ko.get("_lost_gal")
	ko._account_losses(10.0)
	_check(absf(float(ko.get("_lost_gal")) - l0 - 5.0) < 0.01, "half the wort lost to the split (%.1f gal)" % (float(ko.get("_lost_gal")) - l0))

	print("— 5. close VA → only FV #2 —")
	_click(parts["VA"])
	await _settle()
	_check(_active_ids() == [2], "filling FV #2 only %s" % str(_active_ids()))
	_check(_st("PA") == "blocked" and _hs("A") == "blocked", "branch A red again")
	_check(_st("PM") == "flowing" and _st("PB") == "flowing" and _hs("B") == "flowing", "branch B flowing end to end")
	_check(fv1.get_node("KoFvMarker").mode == "hooked" and fv2.get_node("KoFvMarker").mode == "filling", "markers: FV1 shut, FV2 FILLING")
	_check("FV #2" in ko.get("_target_label").text, "HUD names FV #2")

	print("— 6. open the drain branch too —")
	_click(parts["VC"])
	_click(parts["DR"])
	await _settle()
	_check(ko.get("_flow_to_drain"), "wort reaching the drain")
	_check(_active_ids() == [2], "still filling FV #2")
	var l1: float = ko.get("_lost_gal")
	ko._account_losses(10.0)
	_check(absf(float(ko.get("_lost_gal")) - l1 - 5.0) < 0.01, "drain takes half → lost (%.1f gal)" % (float(ko.get("_lost_gal")) - l1))
	_click(parts["VC"])
	await _settle()
	_check(not ko.get("_flow_to_drain"), "VC shut → drain branch stops")

	print("— 7. close the kettle outlet —")
	_click(kettle_valve)
	await _settle()
	_check(not kettle_valve.is_open and String(kettle_valve.get_meta("ko_valve", "")) == "closed", "kettle outlet shows X")
	_check(_active_ids().is_empty(), "nothing fills with the kettle shut")
	_check(not ko.get("_flow_to_fv") and not ko.get("_flow_to_drain"), "wort isn't moving")
	_click(kettle_valve)
	await _settle()
	_check(_active_ids() == [2], "reopen kettle → FV #2 again")

	print("— 8. tank levels: kettle drains, the filled FV rises —")
	_check(kettle.get_node_or_null("KoLevelGauge") != null and fv1.get_node_or_null("KoLevelGauge") != null
		and fv2.get_node_or_null("KoLevelGauge") != null, "level gauges on the kettle + both FVs")
	ko.set("_phase", 3)               # SCORING
	ko.set("_scoring_duration", 10.0)
	ko.set("_elapsed_sec", 0.0)
	await _settle()
	var k0: float = ko.kettle_gal()
	var f2_0: float = ko.fv_gallons(fv2)
	var f1_0: float = ko.fv_gallons(fv1)
	ko.set("_elapsed_sec", 5.0)       # halfway through scoring
	await _settle()
	var k1: float = ko.kettle_gal()
	var f2_1: float = ko.fv_gallons(fv2)
	_check(k1 < k0 - 25.0, "kettle level went DOWN (%.0f → %.0f gal)" % [k0, k1])
	_check(f2_1 > f2_0 + 25.0, "FV #2 (open path) went UP (%.0f → %.0f gal)" % [f2_0, f2_1])
	_check(absf(ko.fv_gallons(fv1) - f1_0) < 0.01, "FV #1 (valve shut) didn't change (%.0f gal)" % ko.fv_gallons(fv1))
	_check(absf((k0 - k1) - (f2_1 - f2_0)) < 1.0, "what left the kettle arrived in FV #2")
	var gauge = fv2.get_node("KoLevelGauge")
	_check(absf(gauge.gallons - f2_1) < 0.01 and gauge.active, "FV #2 gauge shows %.0f gal and is filling" % gauge.gallons)
	_check(absf(kettle.get_node("KoLevelGauge").gallons - k1) < 0.01, "kettle gauge shows %.0f gal" % k1)

	print("— 9. finish: the brew goes to the tank the path filled —")
	ko.set("_last_target_fv", fv2)
	ko._complete_knockout()
	await _settle()
	_check(ko.kettle_gal() < 0.5, "kettle empty at the end (%.1f gal)" % ko.kettle_gal())
	ko._on_close()
	await _settle()
	_check(fv2.get_node_or_null("KoFvMarker") == null and not parts["PB"].has_meta("ko_state")
		and not kettle_valve.has_meta("ko_valve") and not hoses["B"].has_meta("ko_state")
		and kettle.get_node_or_null("KoLevelGauge") == null and fv2.get_node_or_null("KoLevelGauge") == null,
		"all KO visuals (incl. level gauges) cleared after close")
	_check(not root.get_viewport().physics_object_picking_first_only, "picking setting restored after the KO")
	_check(int(parts["VA"].z_index) < 50 and int(fv1_in.z_index) < 50, "lifted valves dropped back after the KO")

	print("ko_multipath_test: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
