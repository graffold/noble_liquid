# Real 3D VOXEL character: build a voxel volume from the existing front/side art,
# render it as GPU cubes (MultiMesh) with directional light + real cast shadows in
# a SubViewport, 3/4 ortho view. This is the "chunky voxel" target style.
#   Godot --path <proj> -s res://scripts/tests/voxel3d_preview.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/voxel3d_preview.png"

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var looks := [
		{"name": "Brad", "app": NpcAppearances.look_for("Brad")},
		{"name": "Player", "app": CharacterAppearance.new()},
		{"name": "Dash", "app": NpcAppearances.look_for("Dashiell 'Dash' Okonkwo")},
	]
	var cells: Array = []
	for e in looks:
		cells.append(await _capture(e["app"]))
	var pad := 8
	var cw := 0; var ch := 0
	for c in cells:
		cw = maxi(cw, c.get_width()); ch = maxi(ch, c.get_height())
	var canvas := Image.create(pad + cells.size() * (cw + pad), pad * 2 + ch, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0.54, 0.55, 0.58, 1.0))   # grey studio bg like the reference
	var x := pad
	for c in cells:
		canvas.blend_rect(c, Rect2i(0, 0, c.get_width(), c.get_height()), Vector2i(x, pad))
		x += cw + pad
	print("SAVE -> %s" % ["OK" if canvas.save_png(OUT) == OK else "ERR"])
	quit(0)


func _capture(app: CharacterAppearance) -> Image:
	CharacterBuilder.volume_shading = false
	var front: Image = CharacterBuilder.preview_texture(app, "front").get_image()
	var side: Image = CharacterBuilder.preview_texture(app, "side").get_image()
	CharacterBuilder.volume_shading = true
	var w := front.get_width()
	var h := front.get_height()

	# depth per row from the side silhouette (flattened + capped)
	var depth: Array = []; depth.resize(h)
	for y in h:
		var d := 0
		for x in side.get_width():
			if side.get_pixel(x, y).a > 0.0: d += 1
		depth[y] = clampi(int(round(d * 0.5)), 3, 9)

	# collect voxels (grid pos + colour), feet at y=0, centred in x/z
	var vox: Array = []
	for y in h:
		var dz: int = depth[y]
		for x in w:
			var c := front.get_pixel(x, y)
			if c.a <= 0.0: continue
			for z in range(-dz / 2, -dz / 2 + dz):
				vox.append({"p": Vector3(x - w / 2.0, float(h - y), float(z)), "c": c})
	if vox.is_empty():
		return Image.create(8, 8, false, Image.FORMAT_RGBA8)

	# ── SubViewport 3D scene ──
	var vp := SubViewport.new()
	vp.size = Vector2i(300, 460)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0, 0, 0, 0)
	e.ambient_light_color = Color(0.55, 0.57, 0.62)
	e.ambient_light_energy = 0.5
	we.environment = e
	vp.add_child(we)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, -38, 0)
	light.light_energy = 1.35
	light.shadow_enabled = true
	vp.add_child(light)

	# ground shadow catcher (transparent-ish plane that still receives shadow)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(200, 200)
	ground.mesh = pm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.54, 0.55, 0.58)
	ground.material_override = gmat
	ground.position = Vector3(0, -0.01, 0)
	vp.add_child(ground)

	# voxels as one MultiMesh (per-instance colour), casting shadows
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new(); box.size = Vector3.ONE
	mm.mesh = box
	mm.instance_count = vox.size()
	for i in vox.size():
		mm.set_instance_transform(i, Transform3D(Basis(), vox[i]["p"]))
		mm.set_instance_color(i, vox[i]["c"])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var vmat := StandardMaterial3D.new()
	vmat.vertex_color_use_as_albedo = true
	vmat.roughness = 0.9
	mmi.material_override = vmat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	vp.add_child(mmi)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(h) * 1.15
	vp.add_child(cam)
	var center := Vector3(0, float(h) * 0.5, 0)
	cam.look_at_from_position(center + Vector3(h * 0.7, h * 0.35, h * 0.9), center, Vector3.UP)
	cam.current = true

	for i in 8:
		await process_frame
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img
