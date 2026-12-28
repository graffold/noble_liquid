# tank_view_test.gd — user 12-28: "when the player gets bigger tanks the view angle changes
# to more and more overhead". Checks the steps (50 / 100 BBL), that a view is never lost,
# the setting, the save, and that everything on a tank follows its picture.
# Also: no box with a cross on the tanks any more.
# Run: godot --headless --path <project> --script res://scripts/tests/tank_view_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_go()

func _toast() -> bool:
	var t := root.get_node_or_null("GameToast")
	return t != null and not t.is_queued_for_deletion()

func _drop_toast() -> void:
	if root.get_node_or_null("GameToast"):
		root.get_node("GameToast").free()

func _wait(sec: float) -> void:
	await create_timer(sec).timeout

func _go() -> void:
	await process_frame
	var V = load("res://scripts/brewing/tank_view.gd")
	V.set_choice(V.AUTO, false)
	V.reset()
	_check(V.stage_for(5) == 0 and V.stage_for(49) == 0 and V.stage_for(50) == 1 \
		and V.stage_for(99) == 1 and V.stage_for(100) == 2 and V.stage_for(250) == 2, "50 BBL and 100 BBL bring the next view")

	var world := Node2D.new()
	root.add_child(world)
	current_scene = world
	var fv: Node2D = _tank("fermentor_tank.gd", 5.0, "vertical", Vector2(200, 200))
	await _wait(1.0)
	_check(V.lean == 1.0 and not _toast(), "small tanks: the full view, no message")
	var full: Rect2 = _body(fv)
	var port0: Vector2 = fv.art_cip_ports()["port"]
	var valve0: Vector2 = fv.art_valve_local()

	var lying := _tank("fermentor_tank.gd", 100.0, "horizontal", Vector2(900, 200))
	await _wait(0.8)
	_check(V.unlocked == 0, "a lying tank does not tip the view")
	var flat: Rect2 = _body(lying)

	var bt := _tank("bright_tank.gd", 50.0, "", Vector2(500, 200))
	await _wait(2.2)
	_check(V.unlocked == 1 and is_equal_approx(V.lean, V.LEANS[1]), "first 50 BBL tank (a bright tank): halfway")
	_check(_toast(), "and the player is told")
	_drop_toast()
	var big := _tank("fermentor_tank.gd", 100.0, "vertical", Vector2(1400, 200))
	await _wait(2.2)
	_check(V.unlocked == 2 and is_equal_approx(V.lean, V.LEANS[2]), "first 100 BBL tank: mostly overhead")
	_check(_toast(), "and the player is told again")
	_drop_toast()

	var tipped: Rect2 = _body(fv)
	_check(tipped.position.y > full.position.y + 5.0 and tipped.size.y < full.size.y, "the small tank is tipped too, and its click box with it")
	_check(is_equal_approx(tipped.position.x, full.position.x) and is_equal_approx(tipped.size.x, full.size.x), "but is no narrower")
	_check(fv.art_cip_ports()["port"].y > port0.y, "the CIP port came down with its pipe")
	_check(fv.art_valve_local() == valve0, "the hose connection stays put on the floor")
	_check(_body(lying) == flat, "the lying tank looks as before")
	for t in [fv, bt, big]:
		var m: ShaderMaterial = t.get_node("TankArt").material
		_check(is_equal_approx(float(m.get_shader_parameter("lean")), V.lean), "  %s's picture is tipped" % t.name)
	_check(float(lying.get_node("TankArt").material.get_shader_parameter("lean")) == 1.0, "  the lying one's is not")

	# selling the big tanks doesn't take the view away
	big.free()
	bt.free()
	await _wait(0.8)
	_check(V.stage() == 2, "selling the big tank keeps the view")

	# the setting
	V.set_choice(0, false)
	await _wait(2.0)
	_check(V.lean == 1.0 and _body(fv).is_equal_approx(full), "Settings can bring the full fronts back, exactly as they were")
	V.set_choice(V.AUTO, false)

	# the save
	var d: Dictionary = JSON.parse_string(JSON.stringify(V.get_save_data()))
	V.reset()
	_check(V.stage() == 0 and V.lean == 1.0, "a new game starts at the full view")
	V.load_save_data(d)
	_check(V.stage() == 2 and is_equal_approx(V.lean, V.LEANS[2]), "a loaded game comes back at its view")
	big = _tank("fermentor_tank.gd", 100.0, "vertical", Vector2(1400, 200))
	V.load_save_data({})
	_drop_toast()
	await _wait(0.9)
	_check(V.unlocked == 2 and not _toast(), "a save from before this gets its view without a message")

	# no more boxes with a cross
	var valve = load("res://scripts/brewing/tank_valve.gd").new()
	_check(not valve.plain_box, "tanks draw no box with a cross")
	valve.free()
	V.reset()
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _tank(script: String, bbl: float, lie: String, at: Vector2) -> Node2D:
	var t: Node2D = load("res://scripts/brewing/" + script).new()
	t.name = "%s_%d" % [script.get_basename(), int(at.x)]
	t.set("capacity_bbl", bbl)
	if lie != "":
		t.set("orientation", lie)
	t.position = at
	var body := ColorRect.new()
	body.name = "Visual"
	body.position = Vector2(-30, -40)
	body.size = Vector2(60, 80)
	t.add_child(body)
	current_scene.add_child(t)
	return t

func _body(t: Node2D) -> Rect2:
	var v: ColorRect = t.get_node("Visual")
	return Rect2(v.position, v.size)
