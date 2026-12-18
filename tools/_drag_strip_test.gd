# Drag strip self-test: teleport to the strip, stage, full throttle through the 1/4 mile,
# then brake to a stop; prints the timing board.
#   Godot --headless --path . -s res://tools/_drag_strip_test.gd
extends SceneTree
var _s = null
var _f := 0
var _phase := 0
var _settle := 0
func _initialize() -> void:
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f == 5:
		_s._on_pack_cancelled()
	if _f == 10:
		_s._toggle_drag()
	var v = _s.get("_van")
	if v == null or _f < 10:
		return false
	match _phase:
		0:
			if _s._drag_state == 1:
				_settle += 1
				if _settle > 30:
					print("[drag] staged at z=%.2f" % v.position.z)
					Input.action_press("gas")
					_phase = 1
		1:
			if _s._drag_state == 3:
				Input.action_release("gas")
				Input.action_press("brake")
				_phase = 2
		2:
			if not _s._brk_on and _s._brk_result.find("->") >= 0:
				Input.action_release("brake")
				print(_s._drag_lbl.text)
				print("[drag] stopped at z=%.1f (end wall z=%.1f), on_grass=%s" % [v.position.z, _s._drag_end_z() - 19.0, v.on_grass])
				return true
	if _f > 60 * 120:
		print("[drag] TIMEOUT phase=%d state=%d z=%.1f" % [_phase, _s._drag_state, v.position.z])
		print(_s._drag_lbl.text)
		return true
	return false
