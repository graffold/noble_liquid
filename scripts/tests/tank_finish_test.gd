# Tank finishes know each tank's real shape (TankPaint.apply_meta):
#   Godot --headless --path . --script res://scripts/tests/tank_finish_test.gd
extends SceneTree

var _fails := 0

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL: ", what)

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var tp = load("res://scripts/brewing/tank_paint.gd")
	var metas := {}
	for path in ["res://assets/fermentors/fermentor_meta.json", "res://assets/tanks/tank_meta.json"]:
		metas.merge(JSON.parse_string(FileAccess.get_file_as_string(path)))
	var radius := {}
	for key: String in metas:
		var m: ShaderMaterial = tp.make_material()
		tp.apply_meta(m, metas[key])
		var r: Variant = m.get_shader_parameter("radius_px")
		_check(r != null and float(r) > 20.0, "%s has a shell radius (%s)" % [key, r])
		_check(m.get_shader_parameter("lying") == key.begins_with("fvh_"), "%s upright / lying" % key)
		radius[key] = float(r) if r != null else 0.0
	_check(radius["fv_250"] > radius["fv_5"] * 1.5, "a 250 BBL tank is wider than a 5")
	var bare: ShaderMaterial = tp.make_material()
	tp.apply_meta(bare, {})       # no shape known: keeps the shader's defaults
	_check(bare.get_shader_parameter("radius_px") == null, "empty meta changes nothing")
	print("tank_finish_test: ", "PASS" if _fails == 0 else "%d FAILED" % _fails)
	quit(1 if _fails > 0 else 0)
