# Loads the player-character GLB at runtime (GLTFDocument) and renders it 3/4 to a
# PNG so we can see it. Run WITHOUT --headless (needs the GPU).
#   Godot --path <proj> -s res://scripts/tests/player_glb_preview.gd
extends SceneTree

const GLB := "C:/Users/lsosb/Desktop/viben liquid bliss/art work/3d NPC and charcture/player character/player-character GLB.glb"
const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/player_glb.png"

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(GLB, state)
	if err != OK:
		push_error("GLB load failed: %d" % err); quit(1); return
	var model := doc.generate_scene(state)
	if model == null:
		push_error("generate_scene null"); quit(1); return

	var vp := SubViewport.new()
	vp.size = Vector2i(420, 560)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -40, 0)
	light.light_energy = 1.3
	vp.add_child(light)
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.13, 0.13, 0.15)
	e.ambient_light_color = Color(0.55, 0.57, 0.62)
	e.ambient_light_energy = 0.55
	we.environment = e
	vp.add_child(we)
	vp.add_child(model)

	# frame via AABB of all meshes
	var aabb := _scene_aabb(model)
	print("AABB pos=%s size=%s" % [str(aabb.position), str(aabb.size)])
	var center := aabb.position + aabb.size * 0.5
	var radius := aabb.size.length() * 0.5
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(aabb.size.y, aabb.size.x) * 1.15
	vp.add_child(cam)
	var dir := Vector3(0.7, 0.45, 1.0).normalized()
	cam.look_at_from_position(center + dir * radius * 3.0, center, Vector3.UP)
	cam.current = true

	for i in 8:
		await process_frame
	var img := vp.get_texture().get_image()
	print("SAVE -> %s" % ["OK" if img != null and img.save_png(OUT) == OK else "ERR"])
	quit(0)


func _scene_aabb(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for c in _all_mesh_instances(n):
		var mi: MeshInstance3D = c
		var a: AABB = mi.global_transform * mi.get_aabb()
		if first:
			out = a; first = false
		else:
			out = out.merge(a)
	return out


func _all_mesh_instances(n: Node) -> Array:
	var r: Array = []
	if n is MeshInstance3D:
		r.append(n)
	for c in n.get_children():
		r.append_array(_all_mesh_instances(c))
	return r
