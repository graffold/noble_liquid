# baseline: an empty window. Godot --path . -s res://tools/_perf_empty.gd
extends SceneTree
var _f := 0
var _t0 := 0
func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var c := Camera3D.new(); root.add_child(c); c.current = true
func _process(_d: float) -> bool:
	_f += 1
	if _f == 30: _t0 = Time.get_ticks_usec()
	if _f == 330:
		print("[perf] empty window: %.1f ms/frame, vsync %d, gpu %s" % [(Time.get_ticks_usec() - _t0) / 300000.0, DisplayServer.window_get_vsync_mode(), RenderingServer.get_video_adapter_name()])
		return true
	return false
