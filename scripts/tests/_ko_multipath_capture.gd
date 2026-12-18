# _ko_multipath_capture.gd — builds a branching KO network in the REAL brewery
# (kettle → tee → FV 1 branch / FV 2 branch / drain branch, real hoses + FV
# inlet valves), runs an in-world knockout and captures each valve scenario.
# Run WITHOUT --headless:
#   Godot --path <proj> -s res://scripts/tests/_ko_multipath_capture.gd -- <out_dir>
extends SceneTree

var parts: Dictionary = {}

func _init() -> void:
	_run.call_deferred()

func _shot(path: String) -> void:
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [path, "OK" if img != null and img.save_png(path) == OK else "ERR"])

## Seat `b` so its port `bi` sits just past `a`'s port `ai`, then connect them.
func _attach(a, ai: int, b, bi: int, gap: Vector2) -> void:
	var ap: Vector2 = a.to_global(a._get_port_positions()[ai])
	var bp: Vector2 = b._get_port_positions()[bi]
	b.global_position = ap + gap - bp
	if not a.connect_port(ai, b, bi):
		a.ports[ai]["connected_to_part"] = b
		b.ports[bi]["connected_to_part"] = a

func _hose(scn: Node, src, src_valve, tgt, tgt_valve, pts: PackedVector2Array):
	var h = load("res://scripts/brewing/hose_ground.gd").new()
	h.source_owner = src
	h.source_valve = src_valve
	h.target_owner = tgt
	h.target_valve = tgt_valve
	h.path_points = pts
	scn.add_child(h)
	return h

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	change_scene_to_file("res://scenes/main.tscn")
	await create_timer(2.5).timeout
	var scn := current_scene
	for n in root.find_children("*", "CanvasLayer", true, false):
		var sc = n.get_script()
		if sc != null and "naming" in String(sc.resource_path):
			n.queue_free()
			var ms = root.get_node_or_null("MenuStack")
			if ms and ms.has_method("pop"):
				ms.pop()
	paused = false

	var kettle = load("res://scripts/brewing/heat_exchanger.gd").find_ko_vessel(self)
	var fvs: Array = []
	for n in scn.find_children("FV*", "", true, false):
		if n.get_script() != null and "fermentor_tank" in String(n.get_script().resource_path):
			fvs.append(n)
	fvs.sort_custom(func(a, b): return a.global_position.x < b.global_position.x)
	if kettle == null or fvs.size() < 2:
		print("need kettle + 2 FVs (got %s, %d)" % [str(kettle), fvs.size()]); quit(1); return
	var fv1 = fvs[0]
	var fv2 = fvs[1]
	var kv = kettle.get_node_or_null("OutputValve")
	var fv1_in = fv1.get_node_or_null("FrontValve")
	var fv2_in = fv2.get_node_or_null("FrontValve")
	print("kettle %s  FV1 %s  FV2 %s" % [str(kettle.global_position), str(fv1.global_position), str(fv2.global_position)])

	# ── Parts ──
	var maker = load("res://scripts/brewing/pipe_part.gd").new()
	maker.part_key = "pipe_3ft"
	scn.add_child(maker)
	var specs := {"P0": "pipe_3ft", "T1": "t_fitting", "VA": "butterfly_valve", "PA": "pipe_3ft",
		"PM": "pipe_3ft", "T2": "t_fitting", "VB": "butterfly_valve", "PB": "pipe_3ft",
		"VC": "butterfly_valve", "DR": "drain_hose"}
	for k in specs:
		var p = maker._create_part_by_key(specs[k])
		p.part_key = specs[k]
		scn.add_child(p)
		parts[k] = p
	maker.queue_free()
	await process_frame
	# Header runs left along the walkway between the brewhouse and the FVs.
	var header_y: float = (kettle.global_position.y + fv1.global_position.y) * 0.5 + 10.0
	parts["P0"].global_position = Vector2(kettle.global_position.x - 40.0, header_y)
	var L := Vector2(-6, 0)
	_attach(parts["P0"], 0, parts["T1"], 1, L)          # header heads LEFT toward FV 1
	_attach(parts["T1"], 0, parts["VA"], 1, L)
	_attach(parts["VA"], 0, parts["PA"], 1, L)
	_attach(parts["T1"], 2, parts["PM"], 0, Vector2(0, 6))
	_attach(parts["PM"], 1, parts["T2"], 0, Vector2(6, 0))
	_attach(parts["T2"], 1, parts["VB"], 0, Vector2(6, 0))
	_attach(parts["VB"], 1, parts["PB"], 0, Vector2(6, 0))
	_attach(parts["T2"], 2, parts["VC"], 0, Vector2(0, 6))
	_attach(parts["VC"], 1, parts["DR"], 0, Vector2(6, 0))
	for k in ["VA", "VB", "VC"]:
		parts[k].is_open = false
	parts["DR"].is_open = true

	# ── Hoses: kettle → P0, PA → FV 1 inlet, PB → FV 2 inlet ──
	var p0_in: Vector2 = parts["P0"].to_global(parts["P0"]._get_port_positions()[1])
	var k_out: Vector2 = kv.global_position if kv else kettle.global_position
	_hose(scn, kettle, kv, parts["P0"], null, PackedVector2Array([k_out, Vector2(k_out.x, p0_in.y), p0_in]))
	var pa_end: Vector2 = parts["PA"].to_global(parts["PA"]._get_port_positions()[0])
	var f1p: Vector2 = fv1_in.global_position if fv1_in else fv1.global_position
	_hose(scn, parts["PA"], null, fv1, fv1_in, PackedVector2Array([pa_end, Vector2(f1p.x, pa_end.y), f1p]))
	var pb_end: Vector2 = parts["PB"].to_global(parts["PB"]._get_port_positions()[1])
	var f2p: Vector2 = fv2_in.global_position if fv2_in else fv2.global_position
	_hose(scn, parts["PB"], null, fv2, fv2_in, PackedVector2Array([pb_end, Vector2(pb_end.x + 10, pb_end.y), Vector2(pb_end.x + 10, f2p.y - 30), Vector2(f2p.x, f2p.y - 30), f2p]))
	await process_frame

	for tv in [kv, fv1_in, fv2_in]:
		if tv:
			tv.attach_hose(null)          # as the game does when a hose clamps on

	# ── Camera over the whole network ──
	var cam = root.get_viewport().get_camera_2d()
	var player = scn.find_child("Player", true, false)
	if player:
		player.global_position = Vector2(kettle.global_position.x + 260, header_y + 40)
	await process_frame
	if cam:
		cam.zoom = Vector2(2.6, 2.6)
		cam.global_position = Vector2((fv1.global_position.x + kettle.global_position.x) * 0.5 + 10, header_y + 85)
		cam.reset_smoothing()

	# Before any knockout: valves must already show X (shut) / green handle (open)
	parts["VA"].is_open = true
	parts["VA"].queue_redraw()
	if cam:
		cam.zoom = Vector2(2.6, 2.6)
		cam.reset_smoothing()
	await create_timer(0.8).timeout
	_shot(out + "/mp_0_before_ko.png")
	parts["VA"].is_open = false

	# ── In-world knockout over the network ──
	var all_parts: Array = []
	for k in ["P0", "T1", "VA", "PA", "PM", "T2", "VB", "PB", "VC", "DR"]:
		all_parts.append(parts[k])
	var ko = load("res://scripts/brewing/knockout_minigame.gd").new()
	ko.name = "KnockoutMinigame"
	ko.world_mode = true
	root.add_child(ko)
	await process_frame
	ko.start({"yeast_name": "Pacific Hoppy", "style_name": "IPA", "recipe_name": "Multipath",
		"boil_volume_bbl": 5.0, "wort_srm": 6.0, "pathway_mode": true, "pathway_parts": all_parts,
		"pathway_valve_parts": [parts["VA"], parts["VB"], parts["VC"], parts["DR"]],
		"vessel_valve_node": kv, "drain_part": parts["DR"], "bk_vessel": kettle})
	ko.toggle_closeup()      # keep the brewery clear for the shots
	ko._on_start_pressed()
	ko._on_pump_wheel_turned(0.6)
	ko._on_cold_wheel_turned(0.3)          # under-cooled to start → HOT (steam)
	ko._on_glycol_handle_turned(0.0)
	print("links: %d" % ko.get("_fv_links").size())
	for tnk in [kettle, fv1, fv2]:
		var vv = tnk.get_node_or_null("Visual")
		print("%s Visual %s %s vis=%s" % [str(tnk.name), str(vv.position) if vv else "-", str(vv.size) if vv else "-", str(vv.visible) if vv else "-"])

	await create_timer(1.0).timeout
	_shot(out + "/mp_1_all_shut.png")
	parts["VA"]._toggle_valve()                       # open FV 1 branch
	await create_timer(4.0).timeout                   # past push-out
	_shot(out + "/mp_2_fv1_hot.png")
	ko._on_cold_wheel_turned(1.0)            # dial in → ON TARGET (✓)
	ko._on_glycol_handle_turned(0.233)
	await create_timer(3.5).timeout
	_shot(out + "/mp_2_fv1_on_target.png")
	parts["VB"]._toggle_valve()                       # also open FV 2 branch → split
	await create_timer(1.0).timeout
	_shot(out + "/mp_3_split.png")
	parts["VA"]._toggle_valve()                       # shut FV 1 branch → FV 2 only
	await create_timer(1.0).timeout
	_shot(out + "/mp_4_fv2.png")
	if fv2_in:
		fv2_in.toggle_open()                          # shut FV 2's inlet valve
	await create_timer(1.0).timeout
	_shot(out + "/mp_5_fv2_inlet_shut.png")
	if fv2_in:
		fv2_in.toggle_open()
	parts["VC"]._toggle_valve()                       # open the drain branch
	await create_timer(1.0).timeout
	_shot(out + "/mp_6_drain.png")
	parts["VC"]._toggle_valve()
	ko._on_glycol_handle_turned(0.8)          # over-chilled → TOO COLD (frost)
	await create_timer(3.5).timeout
	_shot(out + "/mp_7_fv2_too_cold.png")
	ko._on_glycol_handle_turned(0.233)
	await create_timer(6.0).timeout
	_shot(out + "/mp_8_levels_late.png")
	if cam:
		cam.global_position = kettle.global_position + Vector2(0, 10)
		cam.reset_smoothing()
	await create_timer(0.6).timeout
	_shot(out + "/mp_9_kettle_draining.png")
	quit(0)
