# dirt_lesson_test.gd: headless. Dirt driving: the slide, the four surfaces, and the whole lesson driven by a bot.
# Run: godot --headless --path <project> --script res://scripts/tests/dirt_lesson_test.gd
extends SceneTree

const FAST := 4                     # run the clock this much faster, with the physics step unchanged
var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _drive(gas: float, steer: float) -> void:
	for a in ["gas", "brake", "move_left", "move_right"]:
		Input.action_release(a)
	if gas > 0.0:
		Input.action_press("gas", gas)
	elif gas < 0.0:
		Input.action_press("brake", -gas)
	if steer < 0.0:
		Input.action_press("move_left", -steer)
	elif steer > 0.0:
		Input.action_press("move_right", steer)

func _ticks(n: int) -> void:
	for i in n:
		await physics_frame

## Get to speed on open ground, lift off and steer; returns [widest slide in degrees, slide after driving out,
## slide while holding it on the gas].
func _corner(stage, rally: bool, on_dirt: bool, loose: String) -> Array:
	var van = stage._van
	stage.set_physics_process(false)
	van.position = Vector3(-300, 0.6, 300)
	van.rotation = Vector3.ZERO
	van.velocity = Vector3(0, 0, -20)
	van.rally = rally
	van.on_dirt = on_dirt
	van.on_grass = false
	van.loose = loose
	_drive(1.0, 0.0)
	await _ticks(60)
	var widest := 0.0
	_drive(0.0, 0.9)
	for i in 50:
		await physics_frame
		widest = maxf(widest, van.slip_deg)
	_drive(1.0, 0.6)
	await _ticks(40)
	var held : float = van.slip_deg
	_drive(1.0, 0.0)
	await _ticks(150)
	return [widest, van.slip_deg, held]

func _run() -> void:
	await process_frame
	Engine.time_scale = FAST
	Engine.physics_ticks_per_second *= FAST
	Engine.max_physics_steps_per_frame = 64
	var stage = load("res://scenes/dirt_lesson.tscn").instantiate()
	root.add_child(stage)
	current_scene = stage
	await _ticks(30)

	print("- the slide -")
	var road : Array = await _corner(stage, true, false, "dirt")
	var old : Array = await _corner(stage, false, true, "dirt")
	var dirt : Array = await _corner(stage, true, true, "dirt")
	print("  slide: road %.0f, dirt elsewhere %.0f, rally dirt %.0f degrees" % [road[0], old[0], dirt[0]])
	_check(dirt[0] > 15.0 and dirt[0] < 75.0, "lifting off and steering on dirt starts a slide you can hold")
	_check(dirt[0] > road[0] + 8.0, "the same corner on tarmac doesn't slide like that")
	_check(dirt[2] > 12.0, "on the gas with some steering the slide holds (%.0f degrees)" % dirt[2])
	_check(dirt[1] < 8.0, "gas and a straight wheel drive out of it (%.0f degrees left)" % dirt[1])

	print("- the lesson -")
	stage.set_physics_process(true)
	stage._spawn_van()
	stage.done.clear()
	var van = stage._van
	var jumps := [0]
	van.jumped.connect(func(): jumps[0] += 1)
	var surfaces := {}
	var off := 0
	var t := 0
	var furthest := 0.0
	while (furthest < stage.length - 60.0 or stage.progress > 60.0) and t < 60 * 150:
		t += 1
		furthest = maxf(furthest, stage.progress)
		var fwd : Vector3 = -van.global_transform.basis.z
		var speed : float = Vector2(van.velocity.x, van.velocity.z).length()
		var i : int = stage._index_at(stage.progress + 7.0 + speed * 0.55)
		var to : Vector2 = stage._line[i] - Vector2(van.position.x, van.position.z)
		var turn : float = Vector2(fwd.x, fwd.z).angle_to(to)
		_drive(1.0 if speed < 17.0 - 9.0 * minf(absf(turn), 1.0) else -0.3, clampf(turn * 2.2, -1.0, 1.0))
		if absf(turn) > 0.22 and speed > 10.0 and van.slip_deg < 28.0:       # lift off and throw it in
			_drive(0.0, signf(turn))
		await physics_frame
		surfaces[van.loose] = true
		off += int(van.on_grass)
	print("  %.0f m, %d s of game time, %d%% of it off the road" % [stage.length, t / 60, 100 * off / t])
	_check(t < 60 * 150, "a bot drives the whole loop (got to %.0f m)" % furthest)
	_check(surfaces.size() == 4, "it crosses dirt, gravel, mud and water")
	_check(jumps[0] >= 1, "it takes the jump")
	_check(off < t / 5, "the road can be followed")

	for l in stage.LESSONS:
		if l["do"] != "":
			_check(stage.done.has(l["do"]), "%s is ticked off by doing it" % l["name"])

	print("- back on the road -")
	_drive(0.0, 0.0)
	stage.progress = 200.0
	van.position = Vector3(-90, 1, 90)
	stage._reset_car()
	_check(Vector2(van.position.x, van.position.z).distance_to(stage._line[stage._index_at(200.0)]) < 0.1, "R / Y puts the car back where it left the road")
	print("DIRT LESSON: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)
