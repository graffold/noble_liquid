# tools/bake_barrel_art.gd — bakes the Blender barrels (assets/props/barrels/*.glb,
# from "art work/barrels 3d/build_barrels.py") into 2D sprites with the SAME toon
# look as the brewery kegs (KegArtBaker / CargoLook): toon-shaded oak + steel,
# black ink hull, the keg light rig, and the brewery's 20° production camera.
# Needs a window (a real renderer):
#   Godot --path . -s res://tools/bake_barrel_art.gd
# Writes assets/props/barrels/:
#   barrel_<gal>_end.png  lying on its side, head toward you (racks in the cave /
#                         pantry), seen from the 20° production camera
#   barrel_<gal>_top.png  lying, straight down from above (brewery steel racks)
#   cradle_end.png        the oak cradle the barrels lie on (same camera)
#   barrels.json          px per metre + sizes, so the game draws them to scale
extends SceneTree

const LOOK := preload("res://scripts/logistics/cargo_look.gd")
const DIR := "res://assets/props/barrels/"
const PX_PER_M := 400.0
const TILT_DEG := 20.0              # = KegArtBaker.SIDE_TILT_DEG
const MARGIN := 1.06
const SIZES := [5, 15, 53]

var _meta: Dictionary = {"px_per_m": PX_PER_M, "tilt_deg": TILT_DEG, "sprites": {}}

func _initialize() -> void:
	_run.call_deferred()

## Wood grain for the toon oak: streaks running the length of each stave (the
## stave UVs run v along the barrel) or blotchy end grain (heads, rims, leg tops).
## Light-to-dark greys multiplied into the toon colour, so the shading still reads.
var _grain_tex: Texture2D = null
var _end_tex: Texture2D = null

func _noise_tex(freq: Vector2, seed_i: int, lo: float, hi: float, octaves: int) -> NoiseTexture2D:
	var fn := FastNoiseLite.new()
	fn.seed = seed_i
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.fractal_octaves = octaves
	fn.frequency = 1.0
	var nt := NoiseTexture2D.new()
	nt.width = int(freq.x)
	nt.height = int(freq.y)
	nt.seamless = true
	nt.noise = fn
	var g := Gradient.new()
	g.set_color(0, Color(lo, lo, lo))
	g.set_color(1, Color(hi, hi, hi))
	nt.color_ramp = g
	return nt

func _grain() -> Texture2D:
	if _grain_tex == null:
		var fn := FastNoiseLite.new()
		fn.seed = 7
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.fractal_octaves = 4
		fn.frequency = 0.06
		var nt := NoiseTexture2D.new()
		nt.width = 256
		nt.height = 256
		nt.seamless = true
		nt.noise = fn
		var g := Gradient.new()
		g.set_color(0, Color(0.72, 0.72, 0.72))
		g.set_color(1, Color(1.0, 1.0, 1.0))
		nt.color_ramp = g
		_grain_tex = nt
	return _grain_tex

func _endgrain() -> Texture2D:
	if _end_tex == null:
		var fn := FastNoiseLite.new()
		fn.seed = 11
		fn.noise_type = FastNoiseLite.TYPE_CELLULAR
		fn.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		fn.frequency = 0.035
		var nt := NoiseTexture2D.new()
		nt.width = 256
		nt.height = 256
		nt.seamless = true
		nt.noise = fn
		var g := Gradient.new()
		g.set_color(0, Color(0.8, 0.8, 0.8))
		g.set_color(1, Color(1.0, 1.0, 1.0))
		nt.color_ramp = g
		_end_tex = nt
	return _end_tex

## Toon material for a GLB material name (bake order: surface material, then node name).
func _toon_for(name: String) -> Material:
	var n := name.to_lower()
	if n.begins_with("ink") or n.begins_with("cradleink"):
		return LOOK.ink()
	var col := Color(0.55, 0.33, 0.16)
	var tex: Texture2D = null
	var uv_scale := Vector3.ONE
	match n:
		"oak0": col = Color(0.56, 0.34, 0.16)
		"oak1": col = Color(0.51, 0.30, 0.14)
		"oak2": col = Color(0.60, 0.37, 0.18)
		"oak3": col = Color(0.48, 0.28, 0.13)
		"endgrain": col = Color(0.72, 0.51, 0.30)
		"head0": col = Color(0.70, 0.48, 0.27)
		"head1": col = Color(0.64, 0.43, 0.23)
		"head2": col = Color(0.74, 0.52, 0.30)
		"seam": col = Color(0.18, 0.10, 0.05)
		"stamp": col = Color(0.14, 0.08, 0.04)
		"rivet": col = Color(0.48, 0.46, 0.44)
		"bung": col = Color(0.44, 0.26, 0.11)
		"stain": col = Color(0.36, 0.19, 0.08)
		"cradle0": col = Color(0.50, 0.32, 0.16)
		"cradle1": col = Color(0.45, 0.29, 0.14)
		"hoop":
			var hm: StandardMaterial3D = LOOK._toon(Color(0.25, 0.24, 0.25))
			hm.metallic = 0.4
			hm.roughness = 0.4
			hm.cull_mode = BaseMaterial3D.CULL_DISABLED
			return hm
	if n.begins_with("oak") or n.begins_with("cradle0") or n.begins_with("cradle1"):
		tex = _grain()
		uv_scale = Vector3(1.0, 0.18, 1.0)      # stretch the noise along the stave → long grain streaks
	elif n.begins_with("head") or n == "endgrain":
		tex = _endgrain()
	var tm: StandardMaterial3D = LOOK._toon(col)
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED   # heads / chime walls seen from either side
	if tex:
		tm.albedo_texture = tex
		tm.uv1_scale = uv_scale
	return tm

func _rim_mat() -> Material:
	var rim := StandardMaterial3D.new()   # flat ink ring round the heads, seen from both sides
	rim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim.albedo_color = LOOK.INK
	rim.cull_mode = BaseMaterial3D.CULL_DISABLED
	return rim

func _apply_toon(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var node_name := str(mi.name).to_lower()
		if node_name.begins_with("inkrim"):
			mi.material_override = _rim_mat()
		elif node_name.begins_with("ink") or node_name.begins_with("cradleink"):
			mi.material_override = LOOK.ink()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mi.mesh:
			for i in mi.mesh.get_surface_count():
				var sm: Material = mi.mesh.surface_get_material(i)
				var mname: String = sm.resource_name if sm else node_name
				mi.set_surface_override_material(i, _toon_for(mname))
	for c in n.get_children():
		_apply_toon(c)

func _aabb(n: Node, xf: Transform3D = Transform3D.IDENTITY) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [[n, xf]]
	while not stack.is_empty():
		var e: Array = stack.pop_back()
		var node: Node = e[0]
		var t: Transform3D = e[1]
		if node is Node3D:
			t = t * (node as Node3D).transform
		if node is MeshInstance3D:
			var b: AABB = t * (node as MeshInstance3D).get_aabb()
			out = b if first else out.merge(b)
			first = false
		for c in node.get_children():
			stack.append([c, t])
	return out

func _rig(vp: SubViewport) -> void:
	# Same light rig as KegArtBaker (and the delivery packing view).
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.70)
	env.ambient_light_energy = 0.6
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(35), 0)
	vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-30), deg_to_rad(-140), 0)
	fill.light_energy = 0.5
	vp.add_child(fill)

## Render `model` (already posed) from a view: "end" = the 20° production camera
## looking along -Z, "top" = straight down. Saves the PNG, returns its size.
func _bake(model: Node3D, view: String, out_name: String) -> void:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_rig(vp)
	vp.add_child(model)
	var box := _aabb(model)
	var c := box.get_center()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	var w: float
	var h: float
	if view == "top":
		w = box.size.x
		h = box.size.z
		cam.look_at_from_position(c + Vector3(0, 5, 0), c, Vector3(0, 0, -1))
	else:
		var t := deg_to_rad(TILT_DEG)
		w = box.size.x
		h = box.size.y * cos(t) + box.size.z * sin(t)
		var dir := Vector3(0, sin(t), cos(t))
		cam.look_at_from_position(c + dir * 5.0, c, Vector3.UP)
	w *= MARGIN
	h *= MARGIN
	vp.size = Vector2i(int(ceil(w * PX_PER_M)), int(ceil(h * PX_PER_M)))
	cam.size = h
	cam.near = 0.05
	cam.far = 20.0
	cam.current = true
	root.add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var path := ProjectSettings.globalize_path(DIR + out_name + ".png")
	img.save_png(path)
	_meta.sprites[out_name] = {"w": img.get_width(), "h": img.get_height()}
	print("baked ", out_name, " ", img.get_size())
	vp.queue_free()

func _load(path: String) -> Node3D:
	var ps: PackedScene = load(path)
	var n: Node3D = ps.instantiate()
	_apply_toon(n)
	return n

func _run() -> void:
	await process_frame
	for gal in SIZES:
		var glb := DIR + "barrel_%d.glb" % gal
		# lying on its side, head toward the camera, bung up (GLB is upright along +Y)
		var a := _load(glb)
		a.rotation = Vector3(deg_to_rad(90), 0, 0)
		var holder := Node3D.new()
		holder.add_child(a)
		await _bake(holder, "end", "barrel_%d_end" % gal)
		var b := _load(glb)
		b.rotation = Vector3(deg_to_rad(90), 0, 0)
		var holder2 := Node3D.new()
		holder2.add_child(b)
		await _bake(holder2, "top", "barrel_%d_top" % gal)
	var cr := _load(DIR + "cradle.glb")
	var holder3 := Node3D.new()
	holder3.add_child(cr)
	await _bake(holder3, "end", "cradle_end")
	var f := FileAccess.open(ProjectSettings.globalize_path(DIR + "barrels.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(_meta, "\t"))
	f.close()
	print("done")
	quit()
