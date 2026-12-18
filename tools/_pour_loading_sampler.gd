extends Node
var _t := 0.0
var _next := 0.0
var _last_ms := 0
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_last_ms = Time.get_ticks_msec()
func _process(d: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_ms > 150:
		print("  FREEZE %d ms at t=%.2f" % [now - _last_ms, _t])
	_last_ms = now
	_t += d
	var ld: Node = null
	for c in get_tree().root.get_children():
		if c is NLPourLoading:
			ld = c
	if _t >= _next:
		_next += 0.25
		if ld and ld._glass:
			print("t=%.2f  fill target %.2f  shown %.2f  head %.0f" % [_t, ld._glass.fill, ld._glass._shown_fill, ld._glass._head_h])
		else:
			print("t=%.2f  (loading screen gone) scene=%s" % [_t, get_tree().current_scene.name if get_tree().current_scene else "-"])
	if _t > 9.0:
		get_tree().quit()
