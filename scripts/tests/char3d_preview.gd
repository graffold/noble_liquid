# Phase-1 real-time-3D character: a low-poly humanoid assembled from shaped
# primitives, tinted from a CharacterAppearance, lit + captured from a 3/4 ortho
# view via a SubViewport (same architecture we'll use in-game). Preview only.
#   Godot --path <proj> -s res://scripts/tests/char3d_preview.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/char3d_preview.png"

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var looks := [
		CharacterAppearance.new(),
		NpcAppearances.look_for("Farmer Otis"),
		NpcAppearances.look_for("Dashiell 'Dash' Okonkwo"),
	]
	var cells: Array = []
	for lk in looks:
		cells.append(await _capture(lk))
	# compose row
	var pad := 16
	var cw := 0; var ch := 0
	for c in cells:
		cw = maxi(cw, c.get_width()); ch = maxi(ch, c.get_height())
	var canvas := Image.create(pad + cells.size() * (cw + pad), pad * 2 + ch, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0.13, 0.13, 0.15, 1.0))
	var x := pad
	for c in cells:
		canvas.blend_rect(c, Rect2i(0, 0, c.get_width(), c.get_height()), Vector2i(x, pad))
		x += cw + pad
	print("SAVE -> %s" % ["OK" if canvas.save_png(OUT) == OK else "ERR"])
	quit(0)


func _capture(app: CharacterAppearance) -> Image:
	var vp := SubViewport.new()
	vp.size = Vector2i(220, 360)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	# lighting: key from top-front-left + soft ambient (matte, low-poly facets read)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, -35, 0)
	light.light_energy = 1.25
	vp.add_child(light)
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0, 0, 0, 0)
	e.ambient_light_color = Color(0.5, 0.52, 0.6)
	e.ambient_light_energy = 0.55
	we.environment = e
	vp.add_child(we)

	var body := _build(app)
	vp.add_child(body)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.5
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(2.2, 1.35, 3.2), Vector3(0, 0.95, 0), Vector3.UP)
	cam.current = true

	for i in 6:
		await process_frame
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


# ── procedural humanoid (~4 heads tall, sturdy) ──────────────────────────────
func _build(app: CharacterAppearance) -> Node3D:
	var root3 := Node3D.new()
	var skin := app.skin_color
	var shirt := app.shirt_color
	var pants := app.pants_color
	var shoe := app.shoe_color
	var hair := app.hair_color
	var apron := app.apron_color

	# legs
	_box(root3, Vector3(0.20, 0.72, 0.26), Vector3(-0.14, 0.36, 0), pants)
	_box(root3, Vector3(0.20, 0.72, 0.26), Vector3(0.14, 0.36, 0), pants)
	# boots
	_box(root3, Vector3(0.24, 0.16, 0.34), Vector3(-0.14, 0.08, 0.03), shoe)
	_box(root3, Vector3(0.24, 0.16, 0.34), Vector3(0.14, 0.08, 0.03), shoe)
	# hips
	_box(root3, Vector3(0.52, 0.22, 0.30), Vector3(0, 0.83, 0), pants)
	# torso (tapered up via two stacked boxes)
	_box(root3, Vector3(0.58, 0.34, 0.32), Vector3(0, 1.08, 0), shirt)
	_box(root3, Vector3(0.64, 0.30, 0.34), Vector3(0, 1.36, 0), shirt)
	# apron panel (front of torso) if worn
	if app.outfit == "apron" or app.outfit == "chefapron" or app.outfit == "bibapron":
		_box(root3, Vector3(0.40, 0.52, 0.04), Vector3(0, 1.18, 0.18), apron)
	# shoulders/arms (skin — sleeveless read; fine for phase 1)
	_box(root3, Vector3(0.18, 0.56, 0.22), Vector3(-0.42, 1.20, 0), skin)
	_box(root3, Vector3(0.18, 0.56, 0.22), Vector3(0.42, 1.20, 0), skin)
	# hands
	_box(root3, Vector3(0.18, 0.16, 0.22), Vector3(-0.42, 0.88, 0), skin)
	_box(root3, Vector3(0.18, 0.16, 0.22), Vector3(0.42, 0.88, 0), skin)
	# neck
	_box(root3, Vector3(0.20, 0.12, 0.20), Vector3(0, 1.58, 0), skin)
	# head
	_box(root3, Vector3(0.44, 0.46, 0.42), Vector3(0, 1.86, 0), skin)
	# hair cap
	_box(root3, Vector3(0.48, 0.20, 0.46), Vector3(0, 2.06, 0), hair)
	_box(root3, Vector3(0.48, 0.16, 0.10), Vector3(0, 1.96, -0.18), hair)  # back
	# beard
	if app.facial_hair != "none" and app.body != "fem":
		_box(root3, Vector3(0.40, 0.18, 0.10), Vector3(0, 1.70, 0.18), app.effective_beard_color())
	return root3


func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.95
	m.metallic = 0.0
	mi.material_override = m
	parent.add_child(mi)
