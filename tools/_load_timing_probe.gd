extends SceneTree
# Where opening main.tscn spends its time: threaded load, then each node's _ready
# (gap before its `ready` signal), then the first frames after.
var _t0 := 0
var _phase := 0
var _last_us := 0
var _gaps: Array = []
var _frame_t := 0
func _initialize() -> void:
	_t0 = Time.get_ticks_msec()
	ResourceLoader.load_threaded_request("res://scenes/main.tscn")
func _on_ready(n: Node) -> void:
	var now := Time.get_ticks_usec()
	_gaps.append([now - _last_us, str(n.get_path()) if n.is_inside_tree() else n.name, n.get_script().resource_path.get_file() if n.get_script() else ""])
	_last_us = now
func _hook(n: Node) -> void:
	n.ready.connect(_on_ready.bind(n), CONNECT_ONE_SHOT)
	for c in n.get_children():
		_hook(c)
func _process(_d: float) -> bool:
	if _phase == 0:
		var st := ResourceLoader.load_threaded_get_status("res://scenes/main.tscn")
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			var ps: PackedScene = ResourceLoader.load_threaded_get("res://scenes/main.tscn")
			print("LOADED at %d ms" % (Time.get_ticks_msec() - _t0))
			var n := ps.instantiate()
			_hook(n)
			var t2 := Time.get_ticks_msec()
			_last_us = Time.get_ticks_usec()
			root.add_child(n)
			print("add_child total: %d ms" % (Time.get_ticks_msec() - t2))
			_gaps.sort_custom(func(a, b): return a[0] > b[0])
			for i in 20:
				print("  %6d ms  %s  %s" % [_gaps[i][0] / 1000, _gaps[i][1], _gaps[i][2]])
			_phase = 1
			_frame_t = Time.get_ticks_msec()
		return false
	var now := Time.get_ticks_msec()
	print("frame %d: %d ms" % [_phase, now - _frame_t])
	_frame_t = now
	_phase += 1
	return _phase > 6
