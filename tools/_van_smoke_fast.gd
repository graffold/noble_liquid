# Smoke test: drive the van for a few seconds in a driving scene; prints position, air time, tilt.
#   Godot --headless --path . -s res://tools/_van_smoke.gd -- res://scenes/<scene>.tscn
extends SceneTree
var _s = null
var _f := 0
var _air := 0
var _maxtilt := 0.0
var _maxlift := 0.0
var _y0 := 0.0
func _initialize() -> void:
	var path : String = OS.get_cmdline_user_args()[0]
	_s = load(path).instantiate()
	root.add_child(_s)
func _find_van(n: Node):
	if n.get_script() and str(n.get_script().resource_path).ends_with("delivery_van_3d.gd"):
		return n
	for c in n.get_children():
		var r = _find_van(c)
		if r: return r
	return null
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f == 5 and _s.has_method("_on_pack_cancelled"):
		_s._on_pack_cancelled()
	elif _f == 5 and _s.get("_van") == null and _s.has_method("_begin_drive"):
		_s._begin_drive()
	var v = _s.get("_van")
	if v == null:
		if _f > 600:
			print("[smoke] no van found"); return true
		return false
	if _f == 20: Input.action_press("gas")
	if _f == 400 and "jump" in OS.get_cmdline_user_args():
		v.launch(1.0)
		print("[smoke] ramp launch at f400")
	if _f > 20:
		if not v._ground_ok: _air += 1
		_maxtilt = maxf(_maxtilt, maxf(absf(v._pitch), absf(v._roll)))
		if _f == 399: _y0 = v.global_position.y
		if _f > 400: _maxlift = maxf(_maxlift, v.global_position.y - _y0)
		if _f > 400 and _f % 10 == 0: print("   f%d rise %.2f  vy %.1f  ground_ok %s  pitch %.1f" % [_f, v.global_position.y - _y0, v.velocity.y, v._ground_ok, rad_to_deg(v._pitch)])
	if _f % 100 == 0:
		print("[smoke] f%d pos %s speed %.1f pitch %.1f roll %.1f" % [_f, str(v.global_position.snapped(Vector3(0.1, 0.1, 0.1))), Vector2(v.velocity.x, v.velocity.z).length(), rad_to_deg(v._pitch), rad_to_deg(v._roll)])
	if _f == 560:
		Input.action_release("gas")
		print("[smoke] done: airborne frames %d / 400, max tilt %.1f deg, peak rise after f400 %.2f m" % [_air, rad_to_deg(_maxtilt), _maxlift])
		return true
	return false
