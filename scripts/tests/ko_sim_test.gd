# ko_sim_test.gd — headless: knockout heat-exchanger model + in-world KO wiring.
#  * two-stage HX: water then glycol, sequential (never averaged/mixed)
#  * conveyor delay: a tweak reaches the outlet only after the wort travels
#    through the plates; later tweaks do NOT reset earlier ones (arrive in order)
#  * faster pump = shorter lag; parcels already inside speed up with the pump
#  * the KO minigame builds its HX view and runs frames without script errors
# Run: godot --headless --path <project> --script scripts/tests/ko_sim_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _advance(sim, secs: float) -> void:
	var steps: int = int(round(secs / 0.01))
	for i in range(steps):
		sim.step(0.01)

func _run() -> void:
	await process_frame
	var Sim = load("res://scripts/brewing/knockout_sim.gd")

	# ── Two-stage solve ─────────────────────────────────────────────────────
	var s = Sim.new()
	s.cold_water_temp_f = 55.0
	s.pump = 0.5
	s.water = 1.0
	s.glycol = 0.0
	var water_only: float = float(s.solve_now()["out_f"])
	s.glycol = 0.5
	var both: Dictionary = s.solve_now()
	_check(absf(float(both["stage1_f"]) - water_only) < 0.001,
		"stage 1 (water) result is unchanged by glycol (no mixing): %.1f" % water_only)
	_check(float(both["out_f"]) < water_only, "glycol stage cools further after water (%.1f < %.1f)" % [float(both["out_f"]), water_only])
	s.water = 0.0
	s.glycol = 0.0
	_check(absf(float(s.solve_now()["out_f"]) - 200.0) < 0.001, "no coolant → wort leaves at 200°F")
	s.water = 1.0
	s.glycol = 0.5
	var bal: Dictionary = s.solve_now()
	_check(float(bal["water_out_f"]) > 55.0 and float(bal["glycol_out_f"]) > 28.0,
		"coolants warm up on their own lines (water %.0f°, glycol %.0f°)" % [float(bal["water_out_f"]), float(bal["glycol_out_f"])])

	# ── Conveyor delay ──────────────────────────────────────────────────────
	var c = Sim.new()
	c.cold_water_temp_f = 55.0
	c.pump = 1.0          # transit 1.5 s
	c.water = 1.0
	c.reset(200.0)
	_advance(c, 5.0)
	var steady_a: float = c.outlet_temp_f
	_check(absf(steady_a - float(c.solve_now()["out_f"])) < 0.5, "settles to the solve value (%.1f)" % steady_a)
	_check(not c.change_incoming(), "nothing incoming once settled")

	c.glycol = 0.3        # tweak 1
	var target_1: float = float(c.solve_now()["out_f"])
	c.step(0.01)
	_check(c.change_incoming(), "tweak → change on the way")
	_advance(c, 0.5)
	_check(absf(c.outlet_temp_f - steady_a) < 0.5, "0.5 s after tweak 1 the outlet hasn't moved yet (%.1f)" % c.outlet_temp_f)
	c.glycol = 0.7        # tweak 2 at t=0.5 — must NOT reset tweak 1
	var target_2: float = float(c.solve_now()["out_f"])
	_advance(c, 1.6)      # t = 2.1: tweak 1 has arrived (1.5 s), tweak 2 not yet (needs 2.0 + smoothing)
	_check(absf(c.outlet_temp_f - target_1) < 2.0,
		"t=2.1 s: outlet shows tweak 1 (%.1f ≈ %.1f) — not reset by tweak 2" % [c.outlet_temp_f, target_1])
	_advance(c, 1.5)
	_check(absf(c.outlet_temp_f - target_2) < 0.5, "then tweak 2 arrives in order (%.1f ≈ %.1f)" % [c.outlet_temp_f, target_2])

	# ── Pump speed sets the lag ─────────────────────────────────────────────
	var slow = Sim.new()
	slow.pump = 0.25
	var fast = Sim.new()
	fast.pump = 1.0
	_check(slow.transit_sec() > fast.transit_sec() * 3.5,
		"faster pump = shorter lag (%.1fs vs %.1fs)" % [fast.transit_sec(), slow.transit_sec()])
	# Parcels already in the pipe speed up when the pump does: a cold slug made
	# at slow pump reaches the outlet within ~2 s once the pump goes to 100%,
	# while at slow pump it's still on its way (6 s trip).
	var mins: Array = []
	for speed_up in [false, true]:
		var sp = Sim.new()
		sp.cold_water_temp_f = 55.0
		sp.pump = 0.25        # 6 s transit
		sp.water = 1.0
		sp.reset(200.0)
		_advance(sp, 12.0)
		sp.glycol = 1.0       # cold slug starts entering
		_advance(sp, 1.0)
		if speed_up:
			sp.pump = 1.0
		var lo: float = sp.outlet_temp_f
		for i in range(300):  # watch 3 s
			sp.step(0.01)
			lo = minf(lo, sp.outlet_temp_f)
		mins.append(lo)
	_check(float(mins[1]) < float(mins[0]) - 5.0,
		"speeding up the pump brings an in-flight change in sooner (coldest seen %.1f vs %.1f)" % [float(mins[1]), float(mins[0])])

	# ── Pump stopped → conveyor frozen ──────────────────────────────────────
	var fz = Sim.new()
	fz.pump = 0.0
	fz.water = 1.0
	fz.reset(200.0)
	_advance(fz, 3.0)
	_check(absf(fz.outlet_temp_f - 200.0) < 0.01, "pump off → outlet doesn't change")
	_check(fz.ribbon(10).size() == 10, "ribbon samples")

	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene

	# ── In-world pathway overlay on REAL parts ──────────────────────────────
	var valve = load("res://scripts/brewing/inline_valve.gd").new()
	valve.part_key = "butterfly_valve"
	var pipe = load("res://scripts/brewing/pipe_part.gd").new()
	pipe.part_key = "pipe_3ft"
	scene.add_child(valve)
	scene.add_child(pipe)
	valve.position = Vector2(100, 100)
	pipe.position = Vector2(160, 100)
	await process_frame
	valve.connect_port(1, pipe, 0)
	valve.is_open = true
	var vis = load("res://scripts/ui/visual_valve_manager.gd").new()
	scene.add_child(vis)
	vis.setup([valve, pipe], [valve], "BK", null)
	var ov = load("res://scripts/brewing/ko_pathway_overlay.gd").new()
	scene.add_child(ov)
	ov.setup([valve, pipe], vis, null, 8.0)
	ov.update_state(true, 68.0, 68.0, false, false)
	await process_frame
	_check(valve.has_meta("ko_state") and pipe.has_meta("ko_state"),
		"overlay tags real parts (valve=%s, pipe=%s)" % [str(valve.get_meta("ko_state", "")), str(pipe.get_meta("ko_state", ""))])
	_check(String(valve.get_meta("ko_valve", "")) == "open", "open valve gets the ▲ badge")
	valve.is_open = false
	ov.update_state(true, 68.0, 68.0, false, false)
	await process_frame
	_check(String(valve.get_meta("ko_valve", "")) == "closed", "closed valve gets the X badge")
	_check(String(pipe.get_meta("ko_state", "")) == "blocked", "pipe past a closed valve shows red/blocked (%s)" % str(pipe.get_meta("ko_state", "")))
	ov.update_state(false, 68.0, 68.0, false, true)
	await process_frame
	ov.queue_free()
	await process_frame
	_check(not valve.has_meta("ko_state"), "overlay cleans up when KO ends")

	# ── KO minigame builds + runs with the new sim (no script errors) ───────
	var KO = load("res://scripts/brewing/knockout_minigame.gd")
	var ko = KO.new()
	root.add_child(ko)
	await process_frame
	ko.start({"yeast_name": "Pacific Hoppy", "style_name": "IPA", "recipe_name": "Test",
		"boil_volume_bbl": 5.0, "wort_srm": 6.0})
	_check(ko.get("_hx_view") != null, "KO panel has the HX ribbon view")
	ko._on_start_pressed()
	ko._on_pump_wheel_turned(0.6)
	ko._on_cold_wheel_turned(1.0)
	for i in range(30):
		await process_frame
	_check(ko.get("_incoming_label") != null, "KO panel has the change-on-the-way banner")
	ko._set_brewery_view(true)
	_check(not ko.get("_panel").visible, "View pipes hides the panel")
	ko._set_brewery_view(false)

	# ── Heat Exchanger fixture: draws live from the running KO, Use is safe ──
	ko.name = "KnockoutMinigame"
	var hx = load("res://scripts/brewing/heat_exchanger.gd").new()
	hx.name = "HeatExchanger"
	scene.add_child(hx)
	await process_frame
	_check(hx._live_sim() != null, "HX reads the live knockout sim")
	hx.queue_redraw()
	await process_frame
	paused = false
	hx.use()   # no brew at KNOCKOUT → toast, no crash
	_check(root.get_node_or_null("KnockoutMinigame") == ko, "HX Use with nothing to knock out doesn't open a second KO")
	hx.queue_free()
	ko.queue_free()
	await process_frame
	await process_frame

	# ── In-world knockout (world_mode): live brewery, target FV from the parts ──
	var fv_script = load("res://scripts/brewing/fermentor_tank.gd")
	var fv1 = fv_script.new()
	fv1.tank_id = 7
	var fv2 = fv_script.new()
	fv2.tank_id = 8
	scene.add_child(fv1)
	scene.add_child(fv2)
	await process_frame
	valve.is_open = true
	var Hose = load("res://scripts/brewing/hose_ground.gd")
	var fv_inlet = load("res://scripts/brewing/tank_valve.gd").new()   # FV #7's inlet valve
	fv_inlet.valve_id = "racking_arm"
	fv1.add_child(fv_inlet)
	var ko_hose = Hose.new()                         # pipe → FV #7 inlet valve (on the KO network)
	ko_hose.source_owner = pipe
	ko_hose.target_owner = fv1
	ko_hose.target_valve = fv_inlet
	ko_hose.path_points = PackedVector2Array([Vector2(180, 100), Vector2(260, 140), Vector2(300, 200)])
	scene.add_child(ko_hose)
	var other_hose = Hose.new()                      # FV #7 → FV #8 (NOT part of the KO)
	other_hose.source_owner = fv1
	other_hose.target_owner = fv2
	other_hose.path_points = PackedVector2Array([Vector2(300, 200), Vector2(400, 200)])
	scene.add_child(other_hose)
	var wko = KO.new()
	wko.name = "KnockoutMinigame"
	wko.world_mode = true
	root.add_child(wko)
	await process_frame
	wko.start({"yeast_name": "Pacific Hoppy", "style_name": "IPA", "recipe_name": "World",
		"boil_volume_bbl": 5.0, "wort_srm": 6.0, "pathway_mode": true,
		"pathway_parts": [valve, pipe], "pathway_valve_parts": [valve], "bk_vessel": null})
	await process_frame
	_check(not paused, "in-world KO does NOT pause the brewery")
	_check(not wko.get("_panel").visible and wko.get("_hud").visible, "full-screen panel hidden, HUD strip shown")
	_check(wko.is_closeup_open(), "HX close-up opens at the start")
	wko.toggle_closeup()
	_check(not wko.is_closeup_open(), "close-up toggles closed (fixture click / E)")
	_check(wko.get("_fv_links").size() == 1, "found the FV linked to the pathway (%d)" % wko.get("_fv_links").size())
	wko._on_start_pressed()
	wko._on_pump_wheel_turned(0.6)
	for i in range(5):
		await process_frame
	_check(wko.active_fvs.size() == 1 and wko.active_fvs[0] == fv1, "open valve → filling FV #7")
	_check("FV #7" in wko.get("_target_label").text, "HUD names the target: '%s'" % wko.get("_target_label").text)
	_check(fv1.get_node_or_null("KoFvMarker") != null, "FILLING marker floats over FV #7")
	_check(String(ko_hose.get_meta("ko_state", "")) == "flowing", "hose pipe → FV #7 shows beer flowing (%s)" % str(ko_hose.get_meta("ko_state", "")))
	_check(not other_hose.has_meta("ko_state"), "unrelated FV → FV hose is left alone")
	# The FV inlet valve the hose is clamped to: visible + clickable on the fly
	_check(String(fv_inlet.get_meta("ko_valve", "")) == "open", "FV inlet valve shows the open ▲ badge")
	_check(fv_inlet.get_node_or_null("KoBadgeShape") != null, "badge has its own click target")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var menu_opened := [false]
	fv_inlet.valve_clicked.connect(func(_v): menu_opened[0] = true)
	fv_inlet._on_input_event(null, click, 0)
	for i in range(3):
		await process_frame
	_check(not fv_inlet.is_open and String(fv_inlet.get_meta("ko_valve", "")) == "closed", "click closes the FV valve → X")
	_check(not menu_opened[0], "the click toggled the valve instead of opening a menu")
	_check(wko.active_fvs.is_empty(), "FV valve shut → not filling FV #7")
	_check(String(ko_hose.get_meta("ko_state", "")) in ["blocked", "deadhead"],
		"hose into a shut valve goes red (%s — pump on, nowhere to go)" % str(ko_hose.get_meta("ko_state", "")))
	fv_inlet._on_input_event(null, click, 0)
	for i in range(3):
		await process_frame
	_check(fv_inlet.is_open and wko.active_fvs.size() == 1, "click again → open, filling FV #7 again")
	valve.is_open = false
	for i in range(3):
		await process_frame
	_check(wko.active_fvs.is_empty(), "valve shut → not filling any FV")
	_check(String(ko_hose.get_meta("ko_state", "")) == "blocked", "valve shut → that hose goes red (%s)" % str(ko_hose.get_meta("ko_state", "")))
	valve.is_open = true
	pipe.ports[0]["connected_to_part"] = valve
	# Second FV hosed onto the same pipe → split flow loses beer
	wko.set("_fv_links", [{"fmt": fv1, "part": pipe}, {"fmt": fv2, "part": pipe}])
	for i in range(3):
		await process_frame
	_check(wko.active_fvs.size() == 2, "two FVs open → split flow")
	var lost0: float = wko.get("_lost_gal")
	wko._account_losses(10.0)
	_check(absf(float(wko.get("_lost_gal")) - lost0 - 5.0) < 0.01, "split flow loses half the wort (%.1f gal)" % (float(wko.get("_lost_gal")) - lost0))
	_check("SPLIT" in wko.get("_target_label").text, "HUD warns about the split")
	wko._on_close()
	await process_frame
	await process_frame
	_check(fv1.get_node_or_null("KoFvMarker") == null, "markers cleared when the KO closes")
	_check(not ko_hose.has_meta("ko_state"), "hose tint cleared when the KO closes")
	_check(not fv_inlet.has_meta("ko_valve") and fv_inlet.get_node_or_null("KoBadgeShape") == null,
		"valve badge + click target removed after the KO (clicks open menus again)")

	print("ko_sim_test: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
