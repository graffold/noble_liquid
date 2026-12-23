# cave_vent_ducts_smoke.gd — the yeast vents drawn as air duct (user 12-22:
# "it doenst go to the vent mainfold see how it stops instead of going up to
# it", "make vents look like airvents", "the blower in the cave"). Checks:
#   - a laid yeast line gets a feed duct through the cave mouth that ends in
#     the square under the Cave Entrance Manifold, pointing up into it;
#   - yeast squares draw as duct art, not the thin pipe;
#   - the blower sits on the manifold, its plain box hidden, and runs with the vents.
extends SceneTree

var _fails := 0

func _init() -> void:
	_run.call_deferred()

func _ok(c: bool, what: String) -> void:
	if not c:
		_fails += 1
		printerr("FAIL: ", what)
	else:
		print("ok: ", what)

## Keep the player at `pos` for `secs` of game time (the fade runs on time, not frames).
func _hold(player: Node2D, pos: Vector2, secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		player.global_position = pos
		await process_frame

## An offset into the duct square's empty side, clear of the 22 px duct (the
## player's own box is 28 × 52): across a straight run, toward the wall.
func _beside(mk: Node2D) -> Vector2:
	var names := ""
	for ch in mk.get_children():
		if ch is Sprite2D and ch.texture:
			names += ch.texture.resource_path.get_file() + " "
	if "duct_stub_n" in names or "duct_stub_s" in names:
		return Vector2(-26, 0) if not ("duct_stub_w" in names) else Vector2(26, 0)
	return Vector2(0, -26 - 16) if not ("duct_stub_n" in names) else Vector2(0, 26 + 30)

func _run() -> void:
	await process_frame
	var cs = root.get_node("/root/CaveState")
	var lr = root.get_node("/root/LessonRunner")
	var al = root.get_node("/root/CaveAirline")
	var ci = root.get_node("/root/CraftingInventory")
	cs.load_save_data({"seed": 1000, "layout": cs.LAYOUT_VERSION})
	lr.flags["yeast_vents_unlocked"] = true
	lr.completed["brad_wren_yeast_vents"] = true
	var first := {}
	for cid in cs.cavern_count():
		if int(cs._cavern_defs()[cid]["row"]) != CaveState.ENTRY_ROW:
			continue
		var p: Array = cs.shortest_pathway_to_cavern(cid)
		if p.is_empty():
			continue
		for c in p:
			cs.force_hollow(c)
		for off in CaveState.NEIGHBOR_OFFSETS:
			var n: Vector3i = p[-1] + off
			if cs.is_cavern_cell(n.x, n.y, n.z) and cs.cavern_id_at(n.x, n.y, n.z) == cid:
				cs.force_hollow(n)
				cs.check_discovery(n.x, n.y, n.z)
				if first.is_empty():
					first = {"cid": cid, "inside": n}
				break
	_ok(not first.is_empty(), "a floor-1 cavern to pipe")
	ci.add("pipe", 200)
	var plan: Dictionary = cs.plan_yeast_route(int(first.cid))
	_ok(bool(plan.ok), "shortest route planned")
	cs.lay_or_queue_yeast_route(plan, int(plan.cost))
	var dummy := Node.new()
	root.add_child(dummy)
	current_scene = dummy
	change_scene_to_file("res://scenes/cave.tscn")
	for i in 30:
		await process_frame
	var ctrl = get_first_node_in_group("pad_right_stick_camera")
	var mcell: Vector3i = ctrl.manifold_cell()
	_ok(cs.is_entrance_pocket(mcell.x, mcell.y, mcell.z), "manifold square is in the cave mouth: %s" % mcell)
	var feed: Dictionary = ctrl.vent_feed_cells()
	var end: Vector3i = mcell + Vector3i(0, 0, -1)
	_ok(feed.has(end) and (feed[end] as Array).has(Vector3i(0, 0, 1)), "feed duct ends under the manifold, pointing up into it")
	_ok(feed.has(plan.attach), "feed duct starts where the yeast line meets the cave mouth: %s" % [plan.attach])
	# every feed square joins its neighbours both ways (one unbroken duct)
	var joined := true
	for c in feed:
		for d in feed[c]:
			var n: Vector3i = c + d
			if n == mcell:
				continue
			if feed.has(n):
				joined = joined and (feed[n] as Array).has(-d)
			else:
				joined = joined and cs.pipe_part_at(n.x, n.y, n.z, cs.LAYER_VENT) != -1
	_ok(joined, "feed duct is one unbroken run")
	var feed_nodes: int = 0
	for n in ctrl._vent_feed_visuals:
		if is_instance_valid(n):
			feed_nodes += 1
	_ok(feed_nodes == feed.size(), "a duct drawn on every feed square (%d)" % feed_nodes)
	# a yeast square on the route draws duct sprites
	var sample: Vector3i = plan.cells[plan.cells.size() / 2]["cell"]
	var uv: Vector2i = ctrl._uv_of(sample)
	var mk = ctrl._vent_visuals.get(uv)
	var sprites := 0
	if mk:
		for ch in mk.get_children():
			if ch is Sprite2D and ch.texture != null:
				sprites += 1
	_ok(sprites >= 1, "yeast square %s drawn as duct art (%d sprites)" % [sample, sprites])
	var mf = current_scene.find_child("CaveEntranceManifold", true, false)
	var bl = mf.get_node_or_null("VentBlower") if mf else null
	_ok(bl != null, "blower on the Cave Entrance Manifold")
	var vbox = mf.get_node_or_null("V") if mf else null
	_ok(vbox == null or not vbox.visible, "the plain manifold box is hidden")
	_ok(bl != null and not bl.running, "blower idle while the vents are off")
	ci.add("cave_battery", 3)
	_ok(al.turn_on(), "vents turn on")
	for i in 5:
		await process_frame
	_ok(bl != null and bl.running, "blower runs with the vents")
	# see-through when the player is behind it
	var player: Node2D = ctrl._player_node()
	if player is CharacterBody2D:
		(player as CharacterBody2D).velocity = Vector2.ZERO
	await _hold(player, ctrl.uv_to_world_center(uv), 0.6)
	_ok(mk != null and float(mk.get_meta("vent_alpha", 1.0)) < 0.5, "duct fades with the player behind it (a=%.2f)" % (float(mk.get_meta("vent_alpha", 1.0)) if mk else -1.0))
	await _hold(player, ctrl.uv_to_world_center(uv) + Vector2(0, 64 * 3), 0.6)
	_ok(mk != null and float(mk.get_meta("vent_alpha", 1.0)) > 0.99, "duct comes back once they step out (a=%.2f)" % (float(mk.get_meta("vent_alpha", 1.0)) if mk else -1.0))
	await _hold(player, ctrl.uv_to_world_center(uv) + _beside(mk), 0.6)
	_ok(mk != null and float(mk.get_meta("vent_alpha", 1.0)) > 0.99, "standing beside the duct in its square doesn't fade it (a=%.2f)" % (float(mk.get_meta("vent_alpha", 1.0)) if mk else -1.0))
	await _hold(player, bl.global_position, 0.6)
	_ok(float(bl.get_meta("vent_alpha", 1.0)) < 0.5, "blower fades with the player behind it (a=%.2f)" % float(bl.get_meta("vent_alpha", 1.0)))
	# valve readouts: big, plain, and solid when the duct fades
	var valve := Vector3i(-99999, 0, 0)
	for e in plan.cells:
		if int(e["part"]) == 3:
			valve = e["cell"]
	_ok(valve.x != -99999, "the route has a valve")
	if valve.x != -99999:
		cs.set_valve_percent(valve.x, valve.y, valve.z, 60, cs.LAYER_VENT)
		for i in 3:
			await process_frame
		var vuv: Vector2i = ctrl._uv_of(valve)
		var vm = ctrl._vent_visuals.get(vuv)
		var ro = vm.get_node_or_null("ValveReadout") if vm else null
		var lbl: Label = ro.get_node_or_null("Value") if ro else null
		_ok(lbl != null and lbl.text == "60%", "valve readout says 60%% (%s)" % (lbl.text if lbl else "none"))
		_ok(lbl != null and lbl.get_theme_font_size("font_size") >= 22, "readout type is big enough to read at a glance")
		var cap: Label = ro.get_node_or_null("Caption") if ro else null
		_ok(cap != null and cap.text == "YEAST VENT", "the readout names its pipe (%s)" % (cap.text if cap else "none"))
		_ok(ro != null and String(ro.get_meta("readout_style", "")) == "yeast", "the yeast vent valve uses the brass plate layout")
		cs.set_valve_percent(valve.x, valve.y, valve.z, 0, cs.LAYER_VENT)
		for i in 3:
			await process_frame
		vm = ctrl._vent_visuals.get(vuv)
		ro = vm.get_node_or_null("ValveReadout") if vm else null
		lbl = ro.get_node_or_null("Value") if ro else null
		_ok(lbl != null and lbl.text == "SHUT", "a shut valve reads SHUT (%s)" % (lbl.text if lbl else "none"))
		ctrl._vent_snoozed[int(first.cid)] = ctrl._vent_today()   # "Not now" to the cavern's vent prompt (it pauses)
		await _hold(player, ctrl.uv_to_world_center(vuv), 0.6)
		_ok(ro != null and ro.modulate.a > 0.99 and float(vm.get_meta("vent_alpha", 1.0)) < 0.5, "readout stays solid while the duct fades round the player")
	await _sharing_check(ctrl, plan, first)
	print("cave_vent_ducts_smoke: %s" % ("PASS" if _fails == 0 else "%d FAIL" % _fails))
	quit(0 if _fails == 0 else 1)


## User 12-23: "they all need to be able to share a square" and "easy for the
## player to know which pipe is which". An air pipe laid in a yeast vent's
## square: both draw, in their own lanes, each keeps working, and the square
## names both.
func _sharing_check(ctrl, plan: Dictionary, first: Dictionary) -> void:
	var cs = root.get_node("/root/CaveState")
	for e in plan.cells:
		var c: Vector3i = e["cell"]
		if int(e["part"]) == 3:
			cs.set_valve_percent(c.x, c.y, c.z, 100, cs.LAYER_VENT)
	var spot := Vector3i(-99999, 0, 0)
	for e in plan.cells:
		var c: Vector3i = e["cell"]
		if int(e["part"]) == 0 and c.y == ctrl.current_floor() and not cs.is_piped(c.x, c.y, c.z):
			spot = c
			break
	_ok(spot.x != -99999, "found a yeast vent square for an air pipe")
	if spot.x == -99999:
		return
	var vent_ports: Array = cs.ports_at(spot.x, spot.y, spot.z, cs.LAYER_VENT)
	var piped_before: bool = cs.is_cavern_piped(int(first.cid))
	var placed: bool = cs.place_pipe_part(spot.x, spot.y, spot.z, 3, vent_ports)
	_ok(placed, "an air pipe valve goes into the yeast vent's square")
	cs.set_pipe_role(spot.x, spot.y, spot.z, "airflow")
	for i in 3:
		await process_frame
	_ok(cs.pipe_part_at(spot.x, spot.y, spot.z, cs.LAYER_VENT) == 0, "the yeast vent is still there")
	_ok(cs.pipe_layers_at(spot.x, spot.y, spot.z).size() == 2, "the square holds both pipes")
	_ok(cs.is_cavern_piped(int(first.cid)) == piped_before, "the yeast vent still blows its cavern")
	cs.set_valve_percent(spot.x, spot.y, spot.z, 0)
	_ok(cs.is_cavern_piped(int(first.cid)) == piped_before, "shutting the air pipe's valve leaves the yeast vent alone")
	_ok(cs.valve_percent(spot.x, spot.y, spot.z, cs.LAYER_VENT) == 100, "the vent has no valve of its own changed")
	for i in 3:
		await process_frame
	var uv: Vector2i = ctrl._uv_of(spot)
	var vm = ctrl._vent_visuals.get(uv)
	var am = ctrl._pipe_visuals.get(uv)
	_ok(vm != null and am != null and is_instance_valid(vm) and is_instance_valid(am), "both pipes are drawn in the square")
	if vm and am:
		var centre: Vector2 = ctrl.uv_to_world_center(uv)
		_ok(vm.position.distance_to(centre) < 1.0, "the yeast vent runs down the middle")
		_ok(am.position.distance_to(centre) > 15.0, "the air pipe runs in its own lane (%s)" % str(am.position - centre))
		var spr: Sprite2D = null
		for ch in am.get_children():
			if ch is Sprite2D and spr == null:
				spr = ch
		var blue: Color = CavePipeRoles.color_for_role("airflow")
		_ok(spr != null and spr.modulate.is_equal_approx(blue), "the air pipe uses its own art, painted air blue")
		var ro = am.get_node_or_null("ValveReadout")
		var cap: Label = ro.get_node_or_null("Caption") if ro else null
		var val: Label = ro.get_node_or_null("Value") if ro else null
		_ok(cap != null and cap.text == "AIR PIPE" and val != null and val.text == "SHUT", "the air valve's plate says AIR PIPE · SHUT")
		var vro = vm.get_node_or_null("ValveReadout")
		_ok(ro != null and String(ro.get_meta("readout_style", "")) == "air" and ro.get_node_or_null("Gauge") != null, "the air valve has its own tag layout, with a tall gauge")
		var air_sb: StyleBoxFlat = ro.get_theme_stylebox("panel") if ro else null
		_ok(air_sb != null and air_sb.border_color.is_equal_approx(blue) and air_sb.corner_radius_top_left >= 20, "the air tag is round-ended and framed in air blue")
	var leg = ctrl.get("_pipe_legend")
	_ok(leg != null and leg.visible, "the pipe legend shows once there are pipes")
	if leg:
		var rows: Array = []
		for k in ["yeast", "air", "water"]:
			if leg.find_child("Legend_" + k, true, false) != null:
				rows.append(k)
		_ok(rows.size() == 3, "the legend has a row each for yeast vent, air pipe, water pipe (%s)" % str(rows))
		var air_row = leg.find_child("Legend_air", true, false)
		var air_spr: Array = air_row.find_children("*", "Sprite2D", true, false) if air_row else []
		_ok(not air_spr.is_empty(), "the legend shows the real air pipe art")
	var txt: String = ctrl.pipes_here_text(spot)
	_ok(txt.find("Yeast vent") >= 0 and txt.find("Air pipe") >= 0, "standing there names both pipes: %s" % txt)
	# the menu: one for each pipe, with a switch between them
	ctrl.open_pipe_menu(spot)
	_ok(ctrl._pipe_menu_layer == cs.LAYER_VENT, "the square's menu opens on the yeast vent first")
	var found_switch := false
	for b in ctrl._pipe_menu.find_children("*", "Button", true, false):
		if (b as Button).text.find("air pipe") >= 0:
			found_switch = true
			(b as Button).pressed.emit()
			break
	_ok(found_switch and ctrl._pipe_menu_layer == cs.LAYER_AIR, "a button switches the menu to the air pipe")
	ctrl.close_pipe_menu()
	cs.remove_pipe_part(spot.x, spot.y, spot.z)
	_ok(cs.pipe_part_at(spot.x, spot.y, spot.z, cs.LAYER_VENT) == 0 and not cs.is_piped(spot.x, spot.y, spot.z), "taking the air pipe out leaves the yeast vent")
