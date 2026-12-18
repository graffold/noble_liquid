# Frame-time profile while the car drives flat out through the zone (needs a window — this is about rendering):
#   Godot --path . -s res://tools/_perf_drive.gd [-- route=mill|main|campus] [-- nomill] [-- noshadow]
# Teleports the van onto a district street pointing down it, holds gas, and every frame records the frame time.
# Prints average / 1% low fps, every hitch > 33 ms with where the car was, and the render monitors.
extends SceneTree
var _s = null
var _f := 0
var _times : Array = []
var _hitches : Array = []
var _last := 0
var _route := "main"
var _legs : Array = []
var _leg := 0
var _leg_f := 0

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var a := OS.get_cmdline_user_args()
	for x in a:
		if x.begins_with("route="): _route = x.substr(6)
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	if "nomill" in a: _s.with_mill = false
	root.add_child(_s)
	if "noshadow" in a:
		for n in _s.find_children("*", "DirectionalLight3D", true, false): n.shadow_enabled = false

func _legs_for() -> Array:
	var out : Array = []
	var d = _s.main_st if _route == "main" else _s.mill
	if _route == "campus" or d == null:
		var c : Vector2 = _s._w(_s._cx, _s._cy)
		return [[Vector3(c.x - 150, 0, c.y + 175), Vector3(1, 0, 0)]]
	for name in d.poi:
		var out_v : Vector3 = d.poi[name]["out"]
		var p : Vector3 = d.poi_curb(name, 4.0)
		out.append([p, Vector3(-out_v.z, 0, out_v.x)])
	return out

func _process(_dt: float) -> bool:
	_f += 1
	var now := Time.get_ticks_usec()
	if _f == 5:
		_legs = _legs_for()
		_start_leg()
	if _f > 30 and _last > 0:
		var ms : float = (now - _last) / 1000.0
		_times.append(ms)
		if ms > 34.0 and _hitches.size() < 40:
			var vp : Vector3 = _s._van.global_position
			_hitches.append("f%d leg%d: %.0f ms at %s, %.0f mph" % [_leg_f, _leg, ms, str(vp.round()), Vector3(_s._van.velocity.x, 0, _s._van.velocity.z).length() * 2.237])
	_last = now
	_leg_f += 1
	if _f > 30 and _leg_f > 360:
		_leg += 1
		if _leg >= mini(_legs.size(), 4):
			_report()
			return true
		_start_leg()
	return false

func _start_leg() -> void:
	_leg_f = 0
	var L : Array = _legs[_leg % _legs.size()]
	var p : Vector3 = L[0]; var dir : Vector3 = L[1]
	_s._spawn_van(p + Vector3(0, 0.6, 0) - dir * 60.0, atan2(-dir.x, -dir.z))
	Input.action_press("gas")
	var cam := Camera3D.new()
	_s._van.add_child(cam)
	cam.position = Vector3(0, 3.0, 7.5)
	cam.look_at_from_position(cam.position, Vector3(0, 1.2, -8), Vector3.UP)
	cam.far = 1500.0
	cam.current = true

func _report() -> void:
	Input.action_release("gas")
	var t : Array = _times.duplicate(); t.sort()
	var avg : float = 0.0
	for x in t: avg += x
	avg /= maxf(t.size(), 1)
	var p99 : float = t[int(t.size() * 0.99)] if t.size() > 0 else 0.0
	print("[perf] route %s: %d frames, avg %.1f ms (%.0f fps), 99th pct %.1f ms (%.0f fps), worst %.1f ms, hitches>33ms: %d" % [
		_route, t.size(), avg, 1000.0 / avg, p99, 1000.0 / maxf(p99, 0.01), t[t.size() - 1], _hitches.size()])
	print("[perf] draw calls %d, objects %d, primitives %d, video mem %.0f MB" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	print("[perf] gpu: %s, window %s, vsync %d" % [RenderingServer.get_video_adapter_name(), str(root.size), DisplayServer.window_get_vsync_mode()])
	print("[perf] physics %.2f ms/frame, process %.2f ms" % [Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
	for h in _hitches.slice(0, 30): print("[perf]   hitch ", h)
