# release_midday_smoke.gd — bottle release step 4: moving the belts while people wait,
# the "line ends here" sign, and swapping pallets.
# Run:  Godot --headless --path . -s res://scripts/tests/release_midday_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	# Waits below count frames, so every frame is a tenth of a second of play.
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[MIDDAY] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _pallet(nm: String, at: Vector2, cases: int):
	var p = load("res://scripts/logistics/pallet.gd").new()
	p.name = nm
	p.position = at
	current_scene.get_node("World/Brewery").add_child(p)
	p.load_cargo("bottle_cases_full", cases)
	p.set_meta("packaged_beer_data", {"recipe_name": "Test Stout", "target_style": "stout", "total_score": 60.0, "cases_count": cases})
	return p

func _corner(q, off: Vector2) -> bool:
	q.point_to(q.front_spot() + off + Vector2(0, 28))
	return q.add_corner()

func _mouse(button: int, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = true
	e.position = root.get_final_transform() * root.get_canvas_transform() * at
	Input.parse_input_event(e)

## Everyone's happy to wait, and nobody new unless we say so.
func _calm(rd) -> void:
	for g in rd.line:
		g.patience = 10000.0

func _run() -> void:
	seed(11)
	var gm = root.get_node("/root/GameManager")
	var tes = root.get_node("/root/TaproomEventsState")
	root.get_node("/root/SaveSystem").active_slot = -1
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			root.get_node("/root/MenuStack").pop()
	paused = false
	tes.bottle_release = {"style": "stout", "day": root.get_node("/root/TimeManager").total_day_count(), "limit": 2}
	tes.events_changed.emit()
	await _frames(3)
	var t = get_first_node_in_group("folding_table")
	for g in ["pallets", "packaging_lines", "fermentor_tanks", "bright_tanks", "filters", "swing_panels"]:
		for n in get_nodes_in_group(g):
			if n is Node2D:
				n.global_position = Vector2(-5000, -5000)
	get_first_node_in_group("release_station").global_position = Vector2(-4000, -4000)
	t.global_position = Vector2(600, 500)
	var a = _pallet("MidA", Vector2(600, 390), 4)
	var far = _pallet("MidB", Vector2(1500, 300), 1)
	for i in 4:
		await physics_frame
	var q = t.queue
	q.start_editing()
	_check(_corner(q, Vector2(0, 240)), "one run of belts")
	q.stop_editing()
	gm.current_state = gm.GameState.PLAYING
	gm.enter_taproom()
	await _frames(5)
	var rd = get_first_node_in_group("release_day")
	if rd != null:
		rd.finished.disconnect(current_scene._show_release_recap)     # no recap card in the way
	t.set_price(1)
	_check(rd.open_sales() == "", "sales open")
	rd._arrivals.clear()
	for i in 12:
		rd._arrivals.append(0.0)
	await _frames(3)
	_calm(rd)
	await _frames(250)
	_check(rd.line.size() == 12 and rd.line.all(func(g): return g.at_spot()), "12 people in line")

	# ── Busier: more belts while they wait ──
	var room0: int = q.capacity()
	var old: PackedVector2Array = q.corners()
	var where: Array = rd.line.map(func(g): return g.global_position)
	q.start_editing(true)
	_check(_corner(q, Vector2(96, 240)) and _corner(q, Vector2(96, 0)) and _corner(q, Vector2(240, 0)), "belts can go up mid-sale")
	await _frames(5)
	_check(q.corners() == old and rd.line.map(func(g): return g.global_position) == where, "nobody moves until you're done")
	q.stop_editing()
	_check(q.corners().size() == 5 and q.capacity() > room0, "then the new belts are up, with more room (%d → %d)" % [room0, q.capacity()])
	# Judge each step by the time that frame really took, not by a fixed px limit:
	# on a busy machine one frame can be twice as long, so a normal walk covers twice
	# the ground. A guest never goes faster than their walk speed; a teleport does.
	var walk_speed: float = rd.line[0].LINE_SPEED
	var fastest := 0.0       # px per second of game time
	var biggest := 0.0       # px in one frame, for the message
	var last := {}
	var front_moved := false
	for i in 200:
		for g in rd.line:
			last[g] = g.global_position
		# `process_frame` fires before nodes' _process, so this frame's delta is the
		# one the guests are about to move with (time_scale already applied).
		var dt: float = root.get_process_delta_time()
		await process_frame
		for g in rd.line:
			if last.has(g) and dt > 0.0:
				var step: float = last[g].distance_to(g.global_position)
				biggest = maxf(biggest, step)
				fastest = maxf(fastest, step / dt)
		front_moved = front_moved or rd.line[0].global_position.distance_to(q.front_spot()) > 1.0
	_check(fastest <= walk_speed * 1.1, "they walk over, nobody teleports (%.0f px/s at most, walk is %.0f; %.1f px a step)" % [fastest, walk_speed, biggest])
	_check(not front_moved, "the person at the table stays put")
	_check(rd.line.all(func(g): return g.at_spot() and g.global_position.distance_to(q.point_at(g.line_d)) < 1.0), "everyone's back in place on the new line")
	_check(rd.can_serve() and rd.serve_next() > 0, "and you can go on selling")

	# ── A pallet dropped in the way ──
	var tail_at: Vector2 = q.point_at(q.total() * 0.75)
	var path0: PackedVector2Array = q._pts
	var c = _pallet("InTheWay", tail_at + Vector2(0, 28), 1)
	c.set_meta("packaged_beer_data", {"recipe_name": "Other", "target_style": "ipa"})
	await _frames(20)
	_check(q._pts != path0, "the way to the door goes round something put down on it")
	c.queue_free()
	await _frames(20)

	# ── Quieter: fewer belts than people's room → the back waits outside ──
	var n0: int = rd.line.size()
	q.start_editing(true)
	for i in 8:
		q.undo_corner()
	q.stop_editing()
	_check(not q.has_belts(), "belts taken away mid-sale")
	await _frames(3)
	_check(rd.line.size() == mini(n0, rd.room_in_line()) and rd.line.size() + rd.outside() == n0, "nobody lost: %d in line, %d outside" % [rd.line.size(), rd.outside()])

	# ── The sign ──
	_calm(rd)
	rd._arrivals.clear()
	await _frames(250)
	q.start_sign()
	var pick = rd.line[4]
	q.point_to(pick.global_position)
	_check(q.sign_pick() == pick, "points at the person nearest")
	_mouse(MOUSE_BUTTON_RIGHT, pick.global_position)
	await _frames(2)
	_check(not q.placing_sign and not rd.sign_up(), "right-click backs out")
	var behind: int = rd.line.size() - 5
	var drinkers: int = rd.line.slice(5).filter(func(g): return g.customer_type != 6 and g.customer_type != 5).size()
	q.start_sign()
	_mouse(MOUSE_BUTTON_LEFT, pick.global_position)
	await _frames(2)
	_check(rd.sign_up() and rd.line.size() == 5 and rd.line[4] == pick, "a click puts the sign behind them; %d behind are sent off" % behind)
	_check(rd._sign.global_position.distance_to(q.point_at(5 * 46.0)) < 1.0, "it stands at the end of the line")
	rd._arrivals.append_array([rd._t, rd._t, rd._t])
	await _frames(250)
	_check(rd.line.size() == 5 and rd.outside() == 0, "nobody new joins")
	_check(int(tes.bottle_release.get("to_taproom", 0)) > 0, "late people have a pint instead (%d)" % int(tes.bottle_release.get("to_taproom", 0)))
	rd.serve_next()
	await _frames(20)
	_check(rd._sign.global_position.distance_to(q.point_at(4 * 46.0)) < 1.0, "the sign moves up with the line")
	rd.take_down_sign()
	rd._arrivals.append(rd._t)
	await _frames(3)
	_check(not rd.sign_up() and rd.line.size() == 5, "sign down: people can join again")

	# ── Swapping pallets ──
	_calm(rd)
	while a.cargo_qty > 0:
		a.take_case()
	tes.bottle_release["loose"] = 1
	await _frames(150)
	_check(rd.selling and rd.can_serve(), "one bottle on the table, pallet empty, still open")
	_check(t._on_show() == 1, "the table shows exactly what's left")
	rd.line[0].wants = 2
	_check(rd.serve_next() == 0 and rd.line[0].wants == 2, "short of an order: warned, they wait")
	a.global_position = Vector2(-3000, -3000)
	far.global_position = Vector2(600, 390)
	for i in 4:
		await physics_frame
	rd._cooldown = 0.0
	_check(rd.serve_next() == 2 and rd.pallet == far, "next pallet brought over: full order")
	# Last of everything: a miscount in front of the sign goes home, not to the bar.
	while far.cargo_qty > 0:
		far.take_case()
	tes.bottle_release["loose"] = 1
	await _frames(40)
	rd.put_up_sign(rd.line[1])
	await _frames(20)
	var went: Array = rd.line.slice(1)
	rd.line[0].wants = 1
	rd._cooldown = 0.0
	rd.serve_next()
	_check(not rd.selling and int(tes.bottle_release["missed"]) == 1, "sold out: the one you miscounted misses out")
	_check(went.size() == 1 and not went[0].to_bar and went[0].step == 2, "and goes home")
	_check(not rd.sign_up(), "sign's put away")
	await _frames(300)
	_check(get_nodes_in_group("release_guests").is_empty(), "everyone finds the way out")
	print("[MIDDAY] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
