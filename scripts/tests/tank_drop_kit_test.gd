extends SceneTree
# Tank-drop kit + straight header (R.start/extend_header):
# every tank = branch valve → sight glass → (drop pipe) → T, header Ts all on
# one line, iso valve between tanks, dead-leg loss still works.
var fails := 0
func _ok(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond: fails += 1
func _frames(n: int) -> void:
	for i in n: await process_frame
func _linked(a, b) -> bool:
	for p in a.ports:
		if p.get("connected_to_part") == b:
			return true
	return false
func _tank(scene: Node, pos: Vector2, nm: String) -> Node2D:
	var t := Node2D.new(); t.name = nm; t.global_position = pos
	scene.add_child(t); t.add_to_group("fermentor_tanks")
	return t

var R = null
func _init() -> void:
	await process_frame
	R = load("res://scripts/brewing/pipe_auto_router.gd")
	var s := Node2D.new(); root.add_child(s); current_scene = s
	var a := _tank(s, Vector2(0, 0), "FV1")
	var b := _tank(s, Vector2(200, 0), "FV2")
	var c := _tank(s, Vector2(400, -60), "FV3")   # sits higher → needs a drop pipe

	var r1: Dictionary = R.start_header_at_tank(a)
	_ok(r1["ok"], "start header at FV1")
	var r2: Dictionary = R.extend_header_to_tank(r1["header_part"], r1["header_port"], b)
	_ok(r2["ok"], "extend to FV2")
	var r3: Dictionary = R.extend_header_to_tank(r2["header_part"], r2["header_port"], c)
	_ok(r3["ok"], "extend to FV3")
	await _frames(4)

	var ta = r1["header_part"]; var tb = r2["header_part"]; var tc = r3["header_part"]
	_ok(is_equal_approx(ta.global_position.y, tb.global_position.y) \
		and is_equal_approx(tb.global_position.y, tc.global_position.y),
		"all header Ts on one straight line (y=%s,%s,%s)" % [ta.global_position.y, tb.global_position.y, tc.global_position.y])

	for r in [r1, r2, r3]:
		var bv = null; var sg = null
		for p in r["parts"]:
			if p.has_meta("network_tank_boundary"): bv = p
			if p.part_key == "sight_glass_part": sg = p
		var t = r["header_part"]
		_ok(bv != null and sg != null, "%s drop has branch valve + sight glass" % t.get_meta("x", t.name))
		if bv and sg:
			_ok(_linked(bv, sg), "  branch valve ── sight glass wired")
			_ok(sg.global_position.y > bv.global_position.y and t.global_position.y > sg.global_position.y,
				"  order top→bottom: valve, glass, T")
	var has_drop_pipe := false
	for p in r3["parts"]:
		if p.part_key == "pipe_3ft": has_drop_pipe = true
	_ok(has_drop_pipe, "higher tank FV3 gets a drop pipe")
	var r2_drop := false
	for p in r2["parts"]:
		if p.part_key == "pipe_3ft": r2_drop = true
	_ok(not r2_drop, "level tank FV2 has no drop pipe")

	# Only the branch valve is attached_to the tank (solver source seed).
	var attached := 0
	for p in get_nodes_in_group("connectable_parts"):
		if p.has_meta("attached_to") and p.get_meta("attached_to") == a: attached += 1
	_ok(attached == 1, "exactly one part attached_to FV1 (got %d)" % attached)

	var net: Array = R.parts_on_tank(a)
	print("network parts: ", net.size())
	_ok(net.size() == 14, "whole network reachable from FV1 (14 parts, got %d)" % net.size())

	# Dead leg: FV1 → FV2. Iso valve past FV2 (r3 parts[0]) open vs closed.
	var iso23 = r3["parts"][0]
	iso23.is_open = true
	var loss_open: float = R.network_transfer_loss(a, b)
	iso23.is_open = false
	var loss_closed: float = R.network_transfer_loss(a, b)
	print("FV1→FV2 loss: iso open %.2f gal, closed %.2f gal" % [loss_open, loss_closed])
	_ok(loss_open > loss_closed, "closing the valve past FV2 saves beer")

	print("RESULT: %s (%d fail)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
