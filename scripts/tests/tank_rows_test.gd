# tank_rows_test.gd — user 12-28, laying out rows of tanks:
#   a) a line shows when a tank lines up with a row; nothing snaps, spacing is yours
#   b) a tank can be turned to face north (its back shows), and stays that way in a save
#   c) the south-most tank covers the one behind it, whatever order they were bought in
#   d) a gap you leave is a gap you can walk, and E / clicks go to the right tank
# Run: godot --headless --path <project> --script res://scripts/tests/tank_rows_test.gd
extends SceneTree

var _fails := 0
var _scene: Node
var _br: Node
var _vmm: Node
var VF

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_go()

func _tank(id: int, bbl: int, at: Vector2, form := "normal"):
	var dims: Dictionary = VF.horizontal_dims(bbl) if form == "h" else VF.fermentor_dims(bbl, form)
	var t = VF.create_fermentor(id, float(bbl), at, dims)
	_br.add_child(t)
	return t

## Stand the tank with its footprint's top-left corner at `p`.
func _stand(t, p: Vector2) -> void:
	t.global_position += p - t.footprint_rect_global().position

func _go() -> void:
	await process_frame
	_scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(_scene)
	current_scene = _scene
	for i in 40:
		await process_frame
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	VF = load("res://scripts/brewing/vessel_factory.gd")
	_vmm = root.get_node("VesselMoveManager")
	_br = _scene.find_child("Brewery", true, false)
	load("res://scripts/tests/_tank_layouts.gd").clear_hall(_br)
	await process_frame
	await _draw_order()
	await _guides()
	await _facing()
	await _walking()
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _draw_order() -> void:
	print("— c) the tank in front covers the one behind —")
	var TF = load("res://scripts/brewing/tank_floor.gd")
	var small = _tank(501, 5, Vector2(400, 700))        # bought FIRST, stands in FRONT
	var big = _tank(502, 100, Vector2(400, 500))
	_stand(big, Vector2(400, 500))
	_stand(small, Vector2(420, 610))
	await process_frame
	var order: Array = TF.draw_list(_br)
	_check(order.find(small) > order.find(big), "small tank to the south is painted over the big one")
	_check(big.get_node("FrontValve").z_index == 0 and big.get_node("TankShadow").z_index < 0,
		"the back tank's valve and floor shadow don't show through the front one")
	var tree_order: Array = _br.get_children()
	_check(tree_order.find(small) < tree_order.find(big), "…without shuffling the real list of tanks (saves, menus)")
	_stand(small, Vector2(420, 380))
	order = TF.draw_list(_br)
	_check(order.find(small) < order.find(big), "move it behind and it's covered instead")
	var at: Vector2 = big.global_position
	_check(TF.front_most_at(self, at) == big, "a click where they overlap goes to the one you see")
	var base = _tank(503, 30, Vector2(800, 600), "h")
	var up = _tank(504, 30, Vector2(800, 500), "h")
	var behind = _tank(505, 30, Vector2(800, 400))
	up.set_stack_below(base)
	base.restack_from_base()
	_stand(behind, base.footprint_rect_global().position + Vector2(40, -90))
	order = TF.draw_list(_br)
	_check(order.find(behind) < order.find(base) and order.find(base) < order.find(up),
		"a rack: bottom, then top, and both over the tank behind")
	var pl: Node2D = _scene.find_child("Player", true, false)
	pl.global_position = Vector2(base.global_position.x, base.footprint_rect_global().position.y - 40)
	for i in 3:
		await process_frame
	_check(base.z_index == 1 and up.z_index == 1, "walk behind a rack and every level of it covers you")
	for t in [small, big, base, up, behind]:
		t.free()

func _guides() -> void:
	print("— a) line-up lines, not snapping —")
	var a = _tank(511, 30, Vector2(200, 600))
	var b = _tank(512, 30, Vector2(200, 600))
	_stand(a, Vector2(100, 600))
	_stand(b, Vector2(200, 600))
	var big = _tank(513, 100, Vector2(600, 900))
	var off: Vector2 = big.global_position - big.footprint_rect_global().position
	var fh: float = big.footprint_rect_global().size.y
	var row_y: float = a.footprint_rect_global().end.y
	_vmm.start_move(big)
	# 12 px too far south of level: line shows, tank stays under the mouse
	var p := Vector2(420, row_y + 12 - fh) + off
	_vmm._update_ghost_position(p)
	var g = _vmm._guides
	_check(g != null and not g.row.is_empty(), "near a row its line shows")
	_check(is_equal_approx(float(g.row["at"]), row_y), "different sizes line up by their fronts")
	_check(_vmm._ghost_root.global_position.is_equal_approx(p), "the tank isn't pulled to it")
	_vmm._update_ghost_position(Vector2(420, row_y + 200) + off)
	_check(g.row.is_empty(), "far from any row: no line")
	p = Vector2(437, row_y + 3 - fh) + off
	_vmm._update_ghost_position(p)
	_check(absf(g._foot.end.y - row_y) < 0.01, "within a hair of the line it's exactly level")
	_check(absf(_vmm._ghost_root.global_position.x - p.x) < 0.01, "and the gap along the row is still yours")
	_vmm._try_place(p)
	_check(not _vmm.is_moving and absf(big.footprint_rect_global().end.y - row_y) < 0.01, "it's set down level with the row")
	_check(not is_instance_valid(g) or g.is_queued_for_deletion(), "the lines go away")
	var PG = load("res://scripts/core/placement_guides.gd")
	var gaps: Array = PG.gaps(Rect2(100, 100, 50, 50), [Rect2(170, 100, 50, 50), Rect2(100, 160, 50, 50)])
	_check(gaps.size() == 2 and gaps[0]["walk"] and not gaps[1]["walk"], "20 px reads as a walkway, 10 px as too tight")
	_vmm.start_move(b)
	var bo: Vector2 = _vmm._original_pos - Vector2(200, 600)
	_check(not _vmm._is_placement_valid(Vector2(130, 600) + bo), "tanks can't share floor")
	_check(_vmm._is_placement_valid(Vector2(a.footprint_rect_global().end.x + 6, 600) + bo), "but can stand nearly shell to shell")
	_vmm.cancel_move()
	for t in [a, b, big]:
		t.free()

func _facing() -> void:
	print("— b) back to back —")
	for spec in [[30, "normal"], [30, "stubby"], [30, "h"]]:
		var t = _tank(520, spec[0], Vector2(500, 700), spec[1])
		await process_frame
		await process_frame
		var front_tex: String = t.get_node("TankArt").texture.resource_path
		_vmm.start_move(t)
		var ev := InputEventKey.new()
		ev.keycode = KEY_R
		ev.pressed = true
		_vmm._input(ev)
		_check(t.facing == "north" and t.get_node("TankArt").texture.resource_path.contains("_back_"),
			"%s %s: R turns it round and shows its back" % spec)
		_check(not t.get_node("FrontValve").draw_marker, "  no valve on the back")
		var pad := InputEventJoypadButton.new()
		pad.button_index = JOY_BUTTON_Y
		pad.pressed = true
		_vmm._input(pad)
		_check(t.facing == "south" and t.get_node("TankArt").texture.resource_path == front_tex
			and t.get_node("FrontValve").draw_marker, "  pad Y turns it back again")
		_vmm._input(ev.duplicate())
		_vmm.cancel_move()
		_check(t.facing == "south", "  cancelling the move undoes the turn")
		t.set_facing("north")
		var data: Dictionary = t.get_save_data()
		t.free()
		var again = _tank(521, spec[0], Vector2(500, 700), spec[1])
		again.load_save_data(data)
		_check(again.facing == "north" and again.get_node("TankArt").texture.resource_path.contains("_back_"),
			"  a saved game remembers it")
		data.erase("facing")
		again.load_save_data(data)
		_check(again.facing == "south", "  an old save (no facing) faces south")
		again.free()
	var bbt = VF.create_bright_tank(530, 30.0, Vector2(500, 700), VF.bright_tank_dims(30))
	_br.add_child(bbt)
	bbt.set_facing("north")
	_check(bbt.front_dir == "north" and bbt.get_node("TankArt").texture.resource_path.contains("_back_"), "bright tanks turn too")
	bbt.free()

func _walking() -> void:
	print("— d) a gap you leave is a gap you can walk —")
	var pl: CharacterBody2D = _scene.find_child("Player", true, false)
	pl.set_physics_process(false)
	var a = _tank(541, 50, Vector2(400, 700))
	var b = _tank(542, 50, Vector2(400, 700))
	var w: float = a.footprint_rect_global().size.x
	for gap in [22.0, 14.0]:
		_stand(a, Vector2(300, 600))
		_stand(b, Vector2(300 + w + gap, 600))
		for i in 4:
			await physics_frame
		var x: float = 300 + w + gap * 0.5
		var through := not pl.test_move(Transform2D(0.0, Vector2(x, 780)), Vector2(0, -260))
		_check(through == (gap >= 20.0), "between two in a row, %d px gap: %s" % [int(gap), "she walks through" if through else "too tight"])
		_stand(b, Vector2(300, 600 + w + gap))
		for i in 4:
			await physics_frame
		var y: float = 600 + w + gap * 0.5 - 19.0
		through = not pl.test_move(Transform2D(0.0, Vector2(240, y)), Vector2(260, 0))
		_check(through == (gap >= 20.0), "between two rows, %d px gap: %s" % [int(gap), "she walks through" if through else "too tight"])
	_check(pl.test_move(Transform2D(0.0, Vector2(300 + w * 0.5, 540)), Vector2(0, 300)), "she still can't walk through a tank")
	_check(a.get_node("Col").shape.size.x == w and not a.get_node("Col").disabled, "the forklift still meets the full footprint")
	var VIM = load("res://scripts/brewing/tank_floor.gd")
	_stand(b, Vector2(300, 600 + w + 30))
	var mid := Vector2(300 + w * 0.5, 600 + w + 15 - 19)
	_check(VIM.faced(mid, Vector2.UP, [a, b]) == a and VIM.faced(mid, Vector2.DOWN, [a, b]) == b,
		"in the aisle, the tank she's looking at is the one E opens")
	a.free()
	b.free()
