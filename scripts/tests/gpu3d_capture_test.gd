# Linchpin test: render a lit 3D box inside an isolated SubViewport (its own 3D
# world) and capture THAT to a PNG — the exact architecture the in-game character
# will use. Run WITHOUT --headless.
#   Godot --path <proj> -s res://scripts/tests/gpu3d_capture_test.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/gpu3d_test.png"

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(256, 384)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -40, 0)
	light.light_energy = 1.3
	vp.add_child(light)

	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.45, 0.25)
	box.material_override = m
	box.rotation_degrees = Vector3(0, 30, 0)
	vp.add_child(box)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.2
	vp.add_child(cam)                       # in tree FIRST
	cam.look_at_from_position(Vector3(2, 1.6, 3), Vector3.ZERO, Vector3.UP)
	cam.current = true

	for i in 8:
		await process_frame

	var img := vp.get_texture().get_image()
	if img == null:
		push_error("GPU CAPTURE FAILED: null image"); quit(1); return
	var err := img.save_png(OUT)
	print("GPU CAPTURE: %s  size=%dx%d" % ["OK" if err == OK else "SAVE_ERR", img.get_width(), img.get_height()])
	quit(0)
