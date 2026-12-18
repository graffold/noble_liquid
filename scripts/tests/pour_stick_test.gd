extends SceneTree
# Weigh malt / weigh hops on a pad: EITHER stick up speeds the pour, down slows
# it, and pushing them doesn't also move the menu highlight or the pad cursor.
var fails := 0

func _frames(n: int) -> void:
	for i in n: await process_frame
func _axis(ax: int, v: float) -> void:
	var e := InputEventJoypadMotion.new(); e.axis = ax; e.axis_value = v
	Input.parse_input_event(e)
func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1

func _hold(ax: int, v: float, frames: int) -> void:
	_axis(ax, v); await _frames(frames); _axis(ax, 0.0); await _frames(2)

func _check(label: String, mg: Node) -> void:
	print("=== ", label)
	var pad = root.get_node("/root/PadUI")
	await _frames(3)
	mg._phase = mg.Phase.SCALE_POUR
	var focus_before = root.gui_get_focus_owner()
	var s0: float = mg._current_pour_speed
	await _hold(JOY_AXIS_LEFT_Y, -1.0, 12)
	var s1: float = mg._current_pour_speed
	_ok("left stick up speeds the pour (%.2f -> %.2f)" % [s0, s1], s1 > s0)
	await _hold(JOY_AXIS_RIGHT_Y, 1.0, 12)
	var s2: float = mg._current_pour_speed
	_ok("right stick down slows it (%.2f -> %.2f)" % [s1, s2], s2 < s1)
	await _hold(JOY_AXIS_RIGHT_Y, -1.0, 12)
	var s3: float = mg._current_pour_speed
	_ok("right stick up speeds it (%.2f -> %.2f)" % [s2, s3], s3 > s2)
	await _hold(JOY_AXIS_LEFT_Y, 1.0, 12)
	_ok("left stick down slows it (%.2f -> %.2f)" % [s3, mg._current_pour_speed], mg._current_pour_speed < s3)
	_ok("right stick didn't grab the pad cursor", not pad._cursor_mode)
	_ok("sticks didn't move the menu highlight", root.gui_get_focus_owner() == focus_before)
	mg.queue_free(); await _frames(3)

func _init() -> void:
	await process_frame
	root.get_node("/root/PadUI").using_pad = true
	var s := Node.new(); root.add_child(s); current_scene = s
	var wg = load("res://scripts/brewing/weigh_grain_minigame.gd").new()
	s.add_child(wg)
	wg._scale_target_lbs = 100.0
	await _check("weigh malt", wg)
	var wh = load("res://scripts/brewing/weigh_hops_minigame.gd").new()
	s.add_child(wh)
	await _check("weigh hops", wh)
	print("=== pour on either stick: %d fail(s)" % fails)
	quit(fails)
