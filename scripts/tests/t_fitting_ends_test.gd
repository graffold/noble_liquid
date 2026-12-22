# t_fitting_ends_test.gd — user 12-18: "player needs to be able to turn [the T]
# so that each one of the 3 ends can go on the tank or part … right now it only
# flips it but not changing the connecting point".
# Run: godot --headless --path <project> --script scripts/tests/t_fitting_ends_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

## Spawn a T the way the builder does: hung by `end` off something whose line
## leaves in `outward`, with the builder data `data`. Returns the T.
func _spawn_t(TF, PB, builder, end: int, data: Dictionary, outward_owner: Node2D, anchor: Vector2, parent_nodes: Array, scene: Node) -> Node2D:
	var t = TF.new()
	data["child_port_idx"] = end
	t.orientation = TF.orientation_facing(end, -builder._outward_dir(data, parent_nodes, anchor), PB._turn_pick(data))
	scene.add_child(t)
	var pp: Array = t._get_port_positions()
	t.global_position = anchor - pp[end]
	return t

func _run() -> void:
	await process_frame
	var TF = load("res://scripts/brewing/t_fitting.gd")
	var PB = load("res://scripts/ui/parts_builder_3d.gd")
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var names := ["A", "B", "C"]

	print("— every end can face every way —")
	var ok_all := true
	for end in 3:
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var seen := {}
			for pick in 2:
				var o: int = TF.orientation_facing(end, d, pick)
				if not (TF.ORIENT_DIRS[o][end] as Vector2).is_equal_approx(d):
					ok_all = false
				seen[o] = true
			if seen.size() != 2:
				ok_all = false
	_check(ok_all, "each of A / B / C can face up, down, left or right — two ways round each")

	print("— on a TANK valve (bottom of the tank) —")
	var tank := Node2D.new()
	scene.add_child(tank)
	tank.global_position = Vector2(400, 300)
	var builder = PB.new()            # not added to the tree — only its placement math is used
	builder.source_vessel = tank
	var valve := Vector2(400, 360)
	var shapes := {}
	for end in 3:
		var t = _spawn_t(TF, PB, builder, end, { "parent_graph_idx": -1, "spin_rad": 0.0,
				"spin_default": PI if end == 1 else 0.0 }, tank, valve, [], scene)
		var pp: Array = t._get_port_positions()
		var mate_w: Vector2 = t.global_position + pp[end]
		var to_tank: Vector2 = (pp[end] as Vector2).normalized()
		_check(mate_w.distance_to(valve) < 0.5 and to_tank.is_equal_approx(Vector2.UP),
			"hung by %s: that end sits ON the valve and points up into the tank" % names[end])
		_check(t.global_position.y > valve.y, "…and the T hangs BELOW the valve, not inside the tank")
		var sig := ""
		for p in pp:
			sig += "%d,%d;" % [roundi((p as Vector2).x), roundi((p as Vector2).y)]
		shapes[sig] = true
	_check(shapes.size() == 3, "A, B and C give three DIFFERENT T's on the tank (was: A and B looked the same — 'only flips')")

	print("— the Turn swaps the side —")
	var t0 = _spawn_t(TF, PB, builder, 0, { "parent_graph_idx": -1, "spin_rad": 0.0, "spin_default": 0.0 }, tank, valve, [], scene)
	var t1 = _spawn_t(TF, PB, builder, 0, { "parent_graph_idx": -1, "spin_rad": PI, "spin_default": 0.0 }, tank, valve, [], scene)
	_check(t0.orientation != t1.orientation and (TF.ORIENT_DIRS[t0.orientation][0] as Vector2).is_equal_approx(TF.ORIENT_DIRS[t1.orientation][0]),
		"hung by A, a half turn puts the branch on the other side (same end on the tank)")

	print("— on another PART (a pipe end pointing right) —")
	var pipe = TF.new()
	pipe.orientation = 0                 # stand-in parent: its B end points RIGHT
	scene.add_child(pipe)
	pipe.global_position = Vector2(100, 600)
	var ppp: Array = pipe._get_port_positions()
	var pend: Vector2 = pipe.global_position + ppp[1]
	for end in 3:
		var t = _spawn_t(TF, PB, builder, end, { "parent_graph_idx": 0, "parent_port_idx": 1, "spin_rad": 0.0, "spin_default": 0.0 },
				null, pend, [pipe], scene)
		var pp: Array = t._get_port_positions()
		_check((pp[end] as Vector2).normalized().is_equal_approx(Vector2.LEFT) and t.global_position.x > pend.x,
			"hung by %s off a part: that end faces back at it and the T carries on to the right" % names[end])

	print("— 3D preview: by A vs by B start on opposite sides —")
	var w3 := Node3D.new()
	root.add_child(w3)
	var ind = load("res://scripts/ui/port_indicator_3d.gd").new() if ResourceLoader.exists("res://scripts/ui/port_indicator_3d.gd") else null
	if ind == null:
		for c in ProjectSettings.get_global_class_list():
			if str(c["class"]) == "PortIndicator3D":
				ind = load(str(c["path"])).new()
	w3.add_child(ind)
	ind.position = Vector3(0, -1, 0)
	ind.port_direction = Vector3(0, -1, 0)
	builder._selected_port = ind
	var tdef = PartsDatabase.get_part_by_key("t_fitting")
	var dB: float = builder._default_spin_for(tdef, 1)
	var m = Part3DModel.create_model("t_fitting")
	builder._pose_model_on_port(m, ind, 0, 0.0)
	var ba: Vector3 = m.basis * m.port_directions[2]
	builder._pose_model_on_port(m, ind, 1, dB)
	var bb: Vector3 = m.basis * m.port_directions[2]
	m.free()
	_check(ba.dot(bb) < -0.5, "in the builder, hung by B shows the branch on the other side from A (dot %.2f)" % ba.dot(bb))

	builder.free()
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
