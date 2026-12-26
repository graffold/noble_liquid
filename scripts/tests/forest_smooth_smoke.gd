# forest_smooth_smoke.gd — walking in the forest is smooth, and you can zoom out a bit
# (user 12-22: "forest view is choppy … glitching out every time i move", "player should
# be able to zoom out but not that much (i want them to explore)").
# Checks: player drawn between physics ticks with no pixel snapping, put back on leaving;
# the hints keep up with the player every frame; far plants / settled trees don't redraw
# or process; a step only redraws the worn ground near it; wheel + D-pad down zoom out to
# the limit and back; a lookout still takes over the camera and hands your zoom back.
# Run:  Godot --headless --path . -s res://scripts/tests/forest_smooth_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[SMOOTH] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _wheel(button: int, times: int) -> void:
	for i in times:
		var e := InputEventMouseButton.new()
		e.button_index = button as MouseButton
		e.pressed = true
		root.push_input(e)

func _pad_down() -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = JOY_BUTTON_DPAD_DOWN
	e.pressed = true
	root.push_input(e)

func _run() -> void:
	for i in 3:
		await process_frame
	paused = false
	var gs0 = root.get_node_or_null("/root/GraphicsSettings")
	if gs0 != null and gs0.has_method("reset_for_test"):
		gs0.reset_for_test()
	var ts = root.get_node("/root/TrailState")
	ts.reset()
	var snap0: bool = root.snap_2d_transforms_to_pixel
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	await create_timer(0.6).timeout
	paused = false
	var world: Node = forest.get_node("World")
	var player := world.get_node("Player") as Node2D
	var cam: Camera2D = root.get_camera_2d()

	# ── smooth walking ──────────────────────────────────────────────────────
	_check(physics_interpolation and not root.snap_2d_transforms_to_pixel, "the forest draws between physics ticks, unsnapped")
	_check(player.is_physics_interpolated() and cam.is_physics_interpolated(), "…for the player and their camera")
	_check(not world.is_physics_interpolated(), "…but not for things that move themselves every frame")
	var hint: Label = world.get_node("MapHint")
	Input.action_press("move_down")
	var worst := 0.0
	var start := player.global_position
	for i in 40:
		await process_frame
		worst = maxf(worst, (hint.position - Vector2(-90, -78)).distance_to(player.global_position))
	Input.action_release("move_down")
	_check(player.global_position.distance_to(start) > 20.0, "(the player walked)")
	_check(worst < 12.0, "the hint keeps up with the player (%.1f px behind at worst)" % worst)

	# ── nothing far away is busy ────────────────────────────────────────────
	await create_timer(0.5).timeout
	var near := 0
	var plants := 0
	for n in world.find_children("*", "Node2D", true, false):
		if n.get("_near") != null:
			plants += 1
			near += int(bool(n._near))
	_check(plants > 100 and near < plants / 4, "only plants near you animate (%d of %d)" % [near, plants])
	var fading: int = forest._tree_arts.filter(func(a): return is_instance_valid(a) and a.is_processing()).size()
	_check(fading < 10, "trees rest once they've finished fading (%d busy)" % fading)

	# ── worn ground redraws in pieces ───────────────────────────────────────
	for i in 60:
		ts.wear[Trails.cell_key(Vector2i(20 + i, 60))] = 80.0
	ts.wear_changed.emit()
	await process_frame
	await process_frame
	var wl = world.get_node("WearLayer")
	_check(wl._chunks.size() >= 4, "worn ground is split into chunks (%d)" % wl._chunks.size())
	var drawn: Array = []
	for ch in wl._chunks:
		(wl._chunks[ch] as Node2D).draw.connect(func(): drawn.append(ch))
	ts.wear_changed_at.emit(Trails.cell_center(Vector2i(24, 60)))
	await process_frame
	await process_frame
	_check(drawn.has(WearLayer.chunk_of(Vector2i(24, 60))) and drawn.size() < wl._chunks.size(), "a step redraws only the ground round it (%d of %d)" % [drawn.size(), wl._chunks.size()])

	# ── a little zoom ───────────────────────────────────────────────────────
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, 20)
	await create_timer(0.9).timeout
	_check(is_equal_approx(cam.zoom.x, forest.FOREST_ZOOM_MIN), "the wheel zooms out, only so far (%.2f)" % cam.zoom.x)
	_wheel(MOUSE_BUTTON_WHEEL_UP, 20)
	await create_timer(0.9).timeout
	_check(is_equal_approx(cam.zoom.x, forest.FOREST_ZOOM), "…and back in (%.2f)" % cam.zoom.x)
	_pad_down()
	_pad_down()
	await create_timer(0.9).timeout
	_check(is_equal_approx(cam.zoom.x, forest.FOREST_ZOOM_MIN), "D-pad down steps out")

	# ── the lookouts still own the big view ─────────────────────────────────
	var MTN = load("res://scripts/forest/forest_mountains.gd")
	var back := player.global_position
	player.global_position = MTN.LOOKOUTS["north"]["pos"]
	await create_timer(1.6).timeout
	_check(is_equal_approx(cam.zoom.x, MTN.LOOKOUT_ZOOM), "a summit pulls right back (%.2f)" % cam.zoom.x)
	_wheel(MOUSE_BUTTON_WHEEL_UP, 3)
	player.global_position = back
	await create_timer(2.0).timeout
	_check(is_equal_approx(cam.zoom.x, forest.FOREST_ZOOM_MIN), "back down, it's the zoom you'd picked (%.2f)" % cam.zoom.x)
	_pad_down()
	await create_timer(0.9).timeout
	_check(is_equal_approx(cam.zoom.x, forest.FOREST_ZOOM), "D-pad down again comes back in")

	forest.queue_free()
	await process_frame
	await process_frame
	var gs = root.get_node_or_null("/root/GraphicsSettings")
	var want_smooth: bool = gs == null or bool(gs.smooth_motion)
	if want_smooth:
		_check(not root.snap_2d_transforms_to_pixel, "leaving the forest keeps Smooth motion snapping off")
	else:
		_check(not physics_interpolation and root.snap_2d_transforms_to_pixel == snap0, "leaving the forest puts the drawing back how it was")
	ts.reset()
	print("[SMOOTH] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail else 0)
