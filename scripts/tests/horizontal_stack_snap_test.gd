# horizontal_stack_snap_test.gd — user 12-21: "the tanks have spots for a new
# tank's feet to go, I want this to be a snap in feature, like our pallets. so if
# a player wants to stack a horizontal tank, it clicks into the perfect spot."
# Run: godot --headless --path <project> --script scripts/tests/horizontal_stack_snap_test.gd
extends SceneTree

var _fails := 0
var _f := 0
var _scene: Node = null

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		_scene = load("res://scenes/main.tscn").instantiate()
		root.add_child(_scene)
		current_scene = _scene
		return false
	if _f >= 30 and _f < 40:
		for c in root.find_children("*", "CanvasLayer", true, false):
			if c.get_script() != null \
					and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
				c.queue_free()
		var ms = root.get_node_or_null("MenuStack")
		if ms: ms._depth = 0
		paused = false
	if _f == 40:
		_run()
		print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
		quit(0 if _fails == 0 else 1)
	return false

func _run() -> void:
	var VF = load("res://scripts/brewing/vessel_factory.gd")
	var vmm = root.get_node("VesselMoveManager")
	var br = _scene.find_child("Brewery", true, false)
	var hd = VF.horizontal_dims(30)
	var base = VF.create_fermentor(301, 30.0, Vector2(500, 600), hd)
	br.add_child(base)
	var mover = VF.create_fermentor(302, 30.0, Vector2(850, 600), hd)
	br.add_child(mover)
	var odd = VF.create_fermentor(303, 120.0, Vector2(250, 900), VF.horizontal_dims(120))
	br.add_child(odd)
	var pitch: float = mover.stack_pitch_px()
	var spot: Vector2 = base.global_position - Vector2(0, pitch)
	print("— a horizontal tank dragged near a matching tank —")
	vmm.start_move(mover)
	# Cursor a little off the exact spot (to the right and low): it should still grab.
	var near := spot + Vector2(30, 20)
	vmm._update_ghost_position(near)
	var g: Node2D = vmm._ghost_root
	_check(g != null and g.global_position.is_equal_approx(spot),
		"the ghost clicks onto the exact saddle spot (%s), not the cursor (%s)" % [g.global_position if g else "none", near])
	_check(vmm._snap_target == base, "it knows which tank it's seated on")
	_check(vmm._hint_label != null and vmm._hint_label.text.begins_with("✓ Snapped"),
		"the hint says it snapped")
	print("— moving away lets go —")
	vmm._update_ghost_position(Vector2(900, 1000))
	_check(vmm._snap_target == null and g.global_position.is_equal_approx(Vector2(900, 1000)),
		"far from any stack the ghost follows the cursor again")
	print("— a different-size tank never snaps —")
	vmm._update_ghost_position(odd.global_position - Vector2(0, pitch))
	_check(vmm._snap_target == null, "a 30 BBL won't seat on a 120 BBL")
	print("— setting it down (controller A places at the ghost) —")
	vmm._update_ghost_position(near)
	vmm._try_place(vmm._ghost_root.global_position)
	_check(mover.stack_below() == base, "the tank is now stacked on the base")
	_check(mover.global_position.is_equal_approx(spot),
		"it sits exactly where the ghost showed (%s)" % mover.global_position)
	_check(not vmm.is_moving, "the move finished")
	print("— a mouse click near (not on) the spot also stacks —")
	var third = VF.create_fermentor(304, 30.0, Vector2(1000, 900), hd)
	br.add_child(third)
	vmm.start_move(third)
	var spot2: Vector2 = mover.global_position - Vector2(0, pitch)
	vmm._update_ghost_position(spot2 + Vector2(-25, 15))
	vmm._try_place(spot2 + Vector2(-25, 15))
	_check(third.stack_below() == mover and third.global_position.is_equal_approx(spot2),
		"third tank seats on top of the second (3 high)")
	print("— a full stack (3 high) takes no more —")
	var fourth = VF.create_fermentor(305, 30.0, Vector2(1000, 1000), hd)
	br.add_child(fourth)
	vmm.start_move(fourth)
	vmm._update_ghost_position(third.global_position - Vector2(0, pitch))
	_check(vmm._snap_target == null, "no snap onto a 3-high stack")
	vmm.cancel_move()
