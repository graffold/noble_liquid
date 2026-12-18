# _parts_style_capture.gd — builds several plumbing setups on the REAL tanks of
# a fresh brewery and screenshots each one in every proposed part style
# (PartsStylePreview). Nothing is saved.
#   Godot --path . -s res://tools/_parts_style_capture.gd -- <out_dir>
extends SceneTree

var scn: Node
var maker = null
var made: Array = []

func _init() -> void:
	_run.call_deferred()

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [path, "OK" if img != null and img.save_png(path) == OK else "ERR"])

func _new(key: String, rot_deg: float = 0.0):
	var p = maker._create_part_by_key(key)
	p.part_key = key
	scn.add_child(p)
	p.rotation_degrees = rot_deg
	made.append(p)
	return p

## Move `p` so its port `pi` sits exactly on `target`.
func _seat(p, pi: int, target: Vector2) -> void:
	p.global_position += target - p.to_global(p._get_port_positions()[pi])

## Hang `b` (port bi) off `a` (port ai) and link them.
func _join(a, ai: int, b, bi: int) -> void:
	_seat(b, bi, a.to_global(a._get_port_positions()[ai]))
	if not a.connect_port(ai, b, bi):
		a.ports[ai]["connected_to_part"] = b
		b.ports[bi]["connected_to_part"] = a
		a.ports[ai]["is_occupied"] = true
		b.ports[bi]["is_occupied"] = true

## Root part on a tank's bottom valve.
func _on_tank(tank: Node, p, pi: int) -> void:
	var v: Vector2 = _tank_valve(tank)
	_seat(p, pi, v + Vector2(0, 8))
	p.set_meta("attach_pos", v)
	p.set_meta("attach_port", pi)
	p.ports[pi]["is_occupied"] = true

func _tank_valve(tank: Node) -> Vector2:
	var first = null
	for c in tank.get_children():
		if c is TankValve:
			if first == null:
				first = c
			if c.valve_id == "bottom_cone":
				return c.global_position
	return first.global_position if first else (tank as Node2D).global_position + Vector2(0, 40)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	change_scene_to_file("res://scenes/main.tscn")
	await create_timer(2.5).timeout
	scn = current_scene
	for n in root.find_children("*", "CanvasLayer", true, false):
		var sc = n.get_script()
		if sc != null and "naming" in String(sc.resource_path):
			n.queue_free()
			var ms = root.get_node_or_null("MenuStack")
			if ms and ms.has_method("pop"):
				ms.pop()
	paused = false
	await process_frame

	var fvs: Array = []
	for n in get_nodes_in_group("fermentor_tanks"):
		fvs.append(n)
	fvs.sort_custom(func(a, b): return a.global_position.x < b.global_position.x)
	var bbts: Array = []
	for n in get_nodes_in_group("bright_tanks"):
		bbts.append(n)
	bbts.sort_custom(func(a, b): return a.global_position.x < b.global_position.x)
	print("FVs %d  BBTs %d" % [fvs.size(), bbts.size()])
	for f in fvs:
		print("  %s at %s valve %s" % [f.name, str(f.global_position), str(_tank_valve(f))])

	maker = load("res://scripts/brewing/pipe_part.gd").new()
	maker.part_key = "pipe_3ft"
	scn.add_child(maker)
	await process_frame

	# Tanks sit only 100 px apart, so every setup hangs DOWN under its tank
	# (rotation 90: a part's port 0 points up, port 1 down; a tee's branch left).

	# ── 1) FV 1: yeast harvest — TEE: down → valve → keg coupler, left → valve → drain ──
	var t1 = _new("t_fitting", 90)
	_on_tank(fvs[0], t1, 0)
	var v1d = _new("butterfly_valve", 90)
	_join(t1, 1, v1d, 0)
	var k1 = _new("keg_coupler")
	_join(v1d, 1, k1, 0)
	var v1l = _new("butterfly_valve")
	_join(t1, 2, v1l, 1)
	var d1 = _new("drain_hose")
	_join(v1l, 0, d1, 0)
	v1d.is_open = true
	v1l.is_open = false

	# ── 2) FV 2: KO in — CROSS: down sight glass → valve → hose, left drain, right yeast keg ──
	var x2 = _new("cross_fitting")
	_on_tank(fvs[1], x2, 0)
	var sg2 = _new("sight_glass_part", 90)
	_join(x2, 2, sg2, 0)
	var v2s = _new("butterfly_valve", 90)
	_join(sg2, 1, v2s, 0)
	var h2 = _new("brew_hose", 90)
	_join(v2s, 1, h2, 0)
	var v2w = _new("butterfly_valve")
	_join(x2, 3, v2w, 1)
	var d2 = _new("drain_hose")
	_join(v2w, 0, d2, 0)
	var v2e = _new("butterfly_valve")
	_join(x2, 1, v2e, 0)
	var k2 = _new("keg_coupler")
	_join(v2e, 1, k2, 0)
	v2s.is_open = true
	sg2.set_meta("preview_liquid", "wort")
	v2w.is_open = false
	v2e.is_open = false

	# ── 3) FV 3: transfer out — TEE: down → valve → pipe → hose, left → valve → drain ──
	var t3 = _new("t_fitting", 90)
	_on_tank(fvs[2], t3, 0)
	var v3d = _new("butterfly_valve", 90)
	_join(t3, 1, v3d, 0)
	var p3 = _new("pipe_3ft", 90)
	_join(v3d, 1, p3, 0)
	var h3 = _new("brew_hose", 90)
	_join(p3, 1, h3, 0)
	var v3l = _new("butterfly_valve")
	_join(t3, 2, v3l, 1)
	var d3 = _new("drain_hose")
	_join(v3l, 0, d3, 0)
	v3d.is_open = false
	v3l.is_open = false

	# ── 4) FV 4: complex — CROSS: down glass/valve/hose, left drain, right valve → TEE → 2 kegs ──
	var x4 = _new("cross_fitting")
	_on_tank(fvs[3], x4, 0)
	var sg4 = _new("sight_glass_part", 90)
	_join(x4, 2, sg4, 0)
	var v4s = _new("butterfly_valve", 90)
	_join(sg4, 1, v4s, 0)
	var h4 = _new("brew_hose", 90)
	_join(v4s, 1, h4, 0)
	var v4w = _new("butterfly_valve")
	_join(x4, 3, v4w, 1)
	var d4 = _new("drain_hose")
	_join(v4w, 0, d4, 0)
	var v4e = _new("butterfly_valve")
	_join(x4, 1, v4e, 0)
	var t4b = _new("t_fitting", 0)
	_join(v4e, 1, t4b, 0)
	var v4a = _new("butterfly_valve", 90)
	_join(t4b, 2, v4a, 0)
	var k4a = _new("keg_coupler")
	_join(v4a, 1, k4a, 0)
	var v4b = _new("butterfly_valve")
	_join(t4b, 1, v4b, 0)
	var k4b = _new("keg_coupler")
	_join(v4b, 1, k4b, 0)
	v4s.is_open = true
	v4w.is_open = false
	v4e.is_open = true
	v4a.is_open = true
	v4b.is_open = false

	# ── 5) BBT 1: keg filling — valve down → TEE → two valves → two couplers ──
	if bbts.size() > 0:
		var vb = _new("butterfly_valve", 90)
		_on_tank(bbts[0], vb, 0)
		var tb = _new("t_fitting", 180)   # branch UP into the valve
		_join(vb, 1, tb, 2)   # branch up into the valve
		var vbl = _new("butterfly_valve")
		_join(tb, 0, vbl, 1)
		var kbl = _new("keg_coupler")
		_join(vbl, 0, kbl, 0)
		var vbr = _new("butterfly_valve")
		_join(tb, 1, vbr, 0)
		var kbr = _new("keg_coupler")
		_join(vbr, 1, kbr, 0)
		vb.is_open = true
		vbl.is_open = true
		vbr.is_open = false
	maker.queue_free()
	for p in made:
		p.queue_redraw()
	await process_frame

	var prev = load("res://scripts/brewing/parts_style_preview.gd").new()
	scn.add_child(prev)
	var cam: Camera2D = root.get_viewport().get_camera_2d()
	var player = scn.find_child("Player", true, false)

	var row_c: Vector2 = (fvs[0].global_position + fvs[3].global_position) * 0.5
	var shots: Array = [
		# [name, center, zoom]
		["floor", row_c + Vector2(0, 60), 1.0],
		["fv1_tee_yeast", _tank_valve(fvs[0]) + Vector2(0, 30), 2.6],
		["fv2_cross_ko", _tank_valve(fvs[1]) + Vector2(0, 40), 2.6],
		["fv4_complex", _tank_valve(fvs[3]) + Vector2(25, 40), 2.4],
	]
	if bbts.size() > 0:
		shots.append(["bbt1_keg_fill", _tank_valve(bbts[0]) + Vector2(0, 30), 2.6])
	for s in shots:
		var modes: Array = ["current"]    # "current" = the game's own part drawing, no overlay
		for m in modes:
			if str(m).begins_with("toon"):
				prev.compact = m != "toon_long"
				prev.valve_style = "lever" if m == "toon_long" else str(m).trim_prefix("toon_")
				prev.set_mode("toon")
			else:
				prev.set_mode(m)
			prev.focus = Vector2.INF
			# the camera follows the player: park the player on the shot centre
			if player:
				player.global_position = s[1]
				player.visible = false
			if scn.has_method("set_ko_view"):
				scn.set_ko_view(true, s[2])
			if cam:
				cam.offset = Vector2.ZERO
			await create_timer(2.5 if str(m).begins_with("toon") else 0.9).timeout
			if cam:
				cam.reset_smoothing()
			await process_frame
			await _shot("%s/%s__%s.png" % [out, s[0], m])
	quit(0)
