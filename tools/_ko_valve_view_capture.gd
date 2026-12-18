# _ko_valve_view_capture.gd — READ-ONLY on the user's Slot 6 (never saves):
# a whole knockout run from the tank's Valve Control page (no floor view):
# water to the drain → wort → switch to the FV → dial the temp in (instant,
# colour changes) → done closes the page. Screenshots each step.
#   Godot --path . -s res://tools/_ko_valve_view_capture.gd -- <out_dir>
extends SceneTree

var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [path, "OK" if img != null and img.save_png(path) == OK else "ERR"])

## A real controller button press + release.
func _pad(btn: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = btn
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await process_frame

func _initialize() -> void:
	_run.call_deferred()

func _popup() -> Node:
	return current_scene.find_child("ValveManagerPopup", true, false)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = 5
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	paused = false
	# kettle → brew hose (as the player does)
	var bh = null
	for p in get_nodes_in_group("connectable_parts"):
		if p.part_key == "brew_hose":
			bh = p
	var free_port := -1
	for i in range(bh.ports.size()):
		if not bh.ports[i]["is_occupied"] and bh.ports[i].get("connected_to_part") == null:
			free_port = i
	var kettle = null
	for v in get_nodes_in_group("vessels"):
		if str(v.vessel_key) == "boil_kettle":
			kettle = v
	var drag = load("res://scripts/brewing/hose_drag.gd").new()
	drag.source_valve = kettle.get_node("OutputValve")
	drag.source_owner = kettle
	current_scene.add_child(drag)
	await process_frame
	drag._is_dragging = true
	drag.waypoints = [drag.source_valve.global_position]
	bh._connect_hose_to_port(drag, free_port)
	await _frames(5)
	# the valve that leads to the drain, and the FV's valve
	var drain_valve = null
	for p in get_nodes_in_group("connectable_parts"):
		if p.part_key == "butterfly_valve":
			for port in p.ports:
				var c = port.get("connected_to_part")
				if c != null and c.part_key == "drain_hose":
					drain_valve = p
	var fv4 = null
	for n in get_nodes_in_group("fermentor_tanks"):
		if int(n.get("tank_id")) == 4:
			fv4 = n
	var fv_valve = null
	for c in fv4.get_children():
		if c.has_method("toggle_open") and str(c.get("valve_id")) == "bottom_cone":
			fv_valve = c
	_ok(drain_valve != null and fv_valve != null, "found the drain valve and the FV valve")

	# ── launch the KO the real way ──
	var KM = load("res://scripts/brewing/knockout_minigame.gd")
	KM.dial_preset.clear()
	var bm = null
	for m in get_nodes_in_group("brewhouse_manager"):
		bm = m
	var vi = null
	for c in kettle.get_children():
		if c.has_method("_launch_knockout_minigame"):
			vi = c
	vi._launch_knockout_minigame(bm, kettle)
	await _frames(12)
	var ko = root.get_node_or_null("KnockoutMinigame")
	var pop = _popup()
	_ok(ko != null and pop != null, "Knock Out opens the FV's valve view (no floor view)")
	_ok(ko != null and not ko._hud.visible and not ko._closeup.visible, "floor HUD + HX panel are hidden")
	await create_timer(0.5).timeout
	await _shot(out + "/kv_1_ready.png")

	# ── water to the drain ──
	var kv = kettle.get_node("OutputValve")
	if not kv.is_open:
		kv.toggle_open()
	if not drain_valve.is_open:
		drain_valve._toggle_valve()
	for p in get_nodes_in_group("connectable_parts"):
		if p.part_key == "drain_hose" and not p.is_open:
			p._toggle_valve()             # the drain hose has its own on/off too
	if fv_valve.is_open:
		fv_valve.toggle_open()
	ko.set_dial("pump", 1.2)          # slow, so the turn is easy to see
	ko.press_start()
	await create_timer(0.6).timeout
	var liq: Dictionary = ko.line_liquid()
	_ok(str(liq.get("state")) == "Water", "start of push-out: WATER in the line (got '%s')" % str(liq.get("state")))
	await _shot(out + "/kv_2_water_to_drain.png")
	# wait for it to turn to wort (drain still open)
	var waited := 0.0
	while ko.ko_status()["phase"] == 1 and waited < 12.0:
		await create_timer(0.2).timeout
		waited += 0.2
		if str(ko.line_liquid().get("state")) == "Turning...":
			pass
	await create_timer(0.3).timeout
	liq = ko.line_liquid()
	_ok(str(liq.get("state")) == "Wort", "after push-out: WORT in the line")
	await _shot(out + "/kv_3_wort_at_drain.png")

	# ── switch to the FV ──
	drain_valve._toggle_valve()
	fv_valve.toggle_open()
	await create_timer(0.5).timeout
	await _shot(out + "/kv_4_wort_to_fv_hot.png")

	# ── dial the temp in: instant (no conveyor lag) ──
	var t0: float = ko.ko_status()["out_f"]
	ko.set_dial("cold", 3.0)
	await _frames(3)
	var t1: float = ko.ko_status()["out_f"]
	_ok(t0 - t1 > 20.0, "cold water open → temp drops right away (%.0f → %.0f°F)" % [t0, t1])
	var tgt: float = ko.ko_status()["target_f"]
	ko.set_dial("glycol", 0.0)
	var cw := 0.0
	while cw <= 3.0 and absf(ko.ko_status()["out_f"] - tgt) > 1.5:
		ko.set_dial("cold", cw)
		await _frames(2)
		cw += 0.02
	var tf: float = ko.ko_status()["out_f"]
	_ok(absf(tf - tgt) <= 2.0, "dialled onto the pitch temp (%.1f°F vs %.0f°F)" % [tf, tgt])
	await create_timer(0.5).timeout
	await _shot(out + "/kv_5_on_target.png")

	# ── finish ──
	waited = 0.0
	while not ko.is_complete() and waited < 60.0:
		await create_timer(0.5).timeout
		waited += 0.5
	_ok(ko.is_complete(), "knockout finished")
	await create_timer(0.4).timeout
	await _shot(out + "/kv_6_done.png")

	# ── "Reserve wort for yeast?" with a CONTROLLER only ──
	var prompt = root.get_node_or_null("WortReservePrompt")
	if prompt != null:
		await _frames(3)
		var fo = root.get_viewport().gui_get_focus_owner()
		_ok(fo != null and fo.text == "+1", "the dialog starts focused on +1 (got '%s')" % (fo.text if fo else "nothing"))
		for i in 3:
			await _pad(JOY_BUTTON_A)
		await _pad(JOY_BUTTON_DPAD_RIGHT)
		await _pad(JOY_BUTTON_A)
		var amt = null
		for l in prompt.find_children("*", "Label", true, false):
			if l.text.ends_with(" gal") and not l.text.begins_with("In reserve"):
				amt = l
		_ok(amt != null and amt.text == "8 gal", "A on +1 ×3, D-pad right, A on +5 → '%s'" % (amt.text if amt else "?"))
		await _shot(out + "/kv_7_reserve_pad.png")
		await _pad(JOY_BUTTON_DPAD_DOWN)
		fo = root.get_viewport().gui_get_focus_owner()
		_ok(fo != null and fo.text == "Reserve", "D-pad down → Reserve (got '%s')" % (fo.text if fo else "nothing"))
		await _pad(JOY_BUTTON_A)
		await _frames(4)
		_ok(root.get_node_or_null("WortReservePrompt") == null
			and is_equal_approx(float(bm.active_recipe.get("wort_reserved_gal", -1.0)), 8.0),
			"A on Reserve saves 8 gal and closes the dialog")
	else:
		print("  (no wort-reserve prompt this run)")
	ko.press_close()
	await _frames(8)
	_ok(_popup() == null, "Done closes the valve view with the knockout")
	print("ko_valve_view_capture: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
