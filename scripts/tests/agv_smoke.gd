# agv_smoke.gd — the auto forklift (AGV) serving an auto pallet cell.
# A 50 BBL can line (auto cell) with two full case pallets on its outfeed and a
# pallet of empty cans out in the brewery. The AGV must:
#   • carry both full pallets into the cold box, the 2nd STACKED on the 1st,
#   • bring the empties pallet onto the line's infeed conveyor,
#   • then go back to its dock.
# Also checks beer-pallet stacking rules + that stack links survive save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/agv_smoke.gd
extends SceneTree

var fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print("[AGV] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1


func _line(node_name: String, lt: int):
	var pl = load("res://scripts/brewing/packaging_line.gd").new()
	pl.name = node_name
	pl.line_name = node_name
	pl.line_type_export = lt
	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.size = Vector2(170, 100)
	pl.add_child(vis)
	var col := CollisionShape2D.new()
	col.name = "Col"
	col.shape = RectangleShape2D.new()
	pl.add_child(col)
	var lbl := Label.new()
	lbl.name = "Label"
	pl.add_child(lbl)
	return pl


func _case_pallet(P, at: Vector2, beer: String):
	var p = P.new()
	current_scene.add_child(p)
	p.global_position = at
	p.load_cargo("can_cases_full", 100)
	p.set_meta("packaged_beer_data", {"recipe_name": beer, "package_type": "can"})
	return p


func _run() -> void:
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var fm = root.get_node("/root/FixtureMover")
	fm.packaging_lines = {}
	fm.agvs = []
	var sg = root.get_node("/root/SiteGrid")
	var cold: Rect2 = sg.cold_box_rect()
	var P = load("res://scripts/logistics/pallet.gd")

	# ── Beer pallet stacking rules ──
	var a = _case_pallet(P, Vector2(200, 200), "Pale")
	var b = _case_pallet(P, Vector2(400, 200), "Pale")
	var e = P.new()
	host.add_child(e)
	e.load_cargo("empty_cans_bulk", 100)
	await process_frame
	_check(a.can_take_beer_stack(b), "a case pallet can take another case pallet on top")
	_check(not a.can_take_beer_stack(e), "empties can't be stacked on beer")
	b.stack_on(a)
	_check(b.stacked_on == a and a.stacked_above == b and a.top_of_stack() == b, "stacked: b sits on a")
	var c = _case_pallet(P, Vector2(600, 200), "Pale")
	_check(not b.can_take_beer_stack(c) and not a.can_take_beer_stack(c), "beer stacks max 2 high")
	var sd: Dictionary = b.get_save_data()
	_check(str(sd.get("stacked_on", "")) == str(a.name), "stack link is saved")
	b.unstack_from_below()
	_check(b.stacked_on == null and a.stacked_above == null, "unstack clears both links")
	for p in [a, b, c, e]:
		p.queue_free()
	await process_frame

	# ── Auto cell + AGV ──
	var line = _line("AutoCanLine", 0)
	line.position = Vector2(500, 760)
	host.add_child(line)
	await process_frame
	line.apply_upgrade(2)
	for i in 3:
		await process_frame
	_check(line.is_automated(), "50 BBL can line has an auto cell")
	var outs: Array = line._lanes.filter(func(l): return l.is_output)
	var ins: Array = line._lanes.filter(func(l): return not l.is_output)
	var f1 = _case_pallet(P, line.global_position + outs[0].offset, "Pale")
	var f2 = _case_pallet(P, line.global_position + outs[1].offset, "Pale")
	var empties = P.new()
	empties.name = "EmptyCansPallet"
	host.add_child(empties)
	empties.global_position = Vector2(200, 1100)
	empties.load_cargo("empty_cans_bulk", 7800)
	for i in 6:
		await physics_frame
	_check(line._on_lane(f1) and line._on_lane(f2), "two full pallets sitting on the outfeed conveyor")

	fm.agvs = [[900.0, 1100.0]]
	var AF = load("res://scripts/logistics/auto_forklift.gd")
	AF.ensure_fleet(self)
	await process_frame
	var agvs := get_nodes_in_group("auto_forklifts")
	_check(agvs.size() == 1, "fleet spawned 1 auto forklift from FixtureMover")
	var agv = agvs[0] if agvs.size() > 0 else null

	var done := false
	for i in 60 * 40:   # up to ~40 s of physics
		await physics_frame
		var in_cold: bool = cold.has_point(f1.global_position) and cold.has_point(f2.global_position)
		var fed: bool = ins[0].pallet == empties or line._seated_slot(empties) != null
		if in_cold and fed and not f1.is_being_moved and not f2.is_being_moved and agv.state == 0:
			done = true
			break
	_check(cold.has_point(f1.global_position) and cold.has_point(f2.global_position), "both full pallets are in the cooler")
	var stacked: bool = (f2.stacked_on == f1) or (f1.stacked_on == f2)
	_check(stacked, "the second pallet is stacked on the first (2 high)")
	_check(ins[0].pallet == empties or line._seated_slot(empties) != null, "empties delivered to the infeed (and fed onto the empties pad)")
	_check(not line._on_lane(f1) and not line._on_lane(f2), "outfeed conveyor cleared")
	_check(done, "AGV finished both jobs (%s)" % (agv.status_text if agv else "-"))
	for i in 60 * 10:
		await physics_frame
		if agv.global_position.distance_to(agv.dock) < 4.0:
			break
	_check(agv.global_position.distance_to(agv.dock) < 4.0, "AGV parked back at its dock")
	_check(fm.get_save_data().has("agvs"), "AGVs saved with FixtureMover")

	print("[AGV] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(fail)
