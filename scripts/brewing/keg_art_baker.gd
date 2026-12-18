extends Node
## Bakes the driving/delivery toon keg (CargoLook.make_keg — ridged steel, ink outline,
## brand "tint") into 2D textures so the 2D brewery floor + pallets show the SAME keg.
##
## Two views per keg:  side  = upright keg seen from the front, tilted down a little so
##                             the top collar reads (used by BeerKeg's "Visual" rect)
##                     top   = straight down (used by the pallet top-view circles)
## Textures are cached per (size, view, brand colour). Rendering happens in a hidden
## SubViewport one keg per frame; callers get null until the bake lands and are called
## back. Headless runs never bake (callers keep their flat-colour fallback).

const LOOK := preload("res://scripts/logistics/cargo_look.gd")
const KEG_LOGO := preload("res://scripts/brewing/keg_logo.gd")

const IN2M := 0.0254
const HALF_R_IN := 16.125 * 0.5      # real half-barrel: 16 1/8" across
const SIXTEL_R_IN := 9.25 * 0.5      # real sixtel: 9 1/4" across
const KEG_H_IN := 23.38              # both are 23 3/8" tall
const SIDE_TILT_DEG := 20.0          # camera looks down this much = the brewery production view (FV / DE filter sprites)
const SIDE_PX := 192                 # rendered height of a side texture (≈5× a 37 px half-barrel)
const TOP_PX := 72                   # rendered size of a top texture
const MARGIN := 1.08                 # room for the ink hull around the silhouette
## Cap colour on an empty (unbranded) keg — the red Sanke cap the old top view drew.
const EMPTY_CAP := Color(0.75, 0.2, 0.15)

static var _inst: Node = null
static var _cache: Dictionary = {}     # key -> ImageTexture
static var _waiting: Dictionary = {}   # key -> Array[Callable]
static var _queue: Array = []          # job dictionaries
var _busy: bool = false


## Returns the baked texture, or null while it is still being made (cb fires when ready).
## brand = null → plain steel (empty keg); otherwise the keg is steel tinted to `brand`.
## logo = the beer's (unsimplified) logo design; it is simplified for keg size
## (KegLogo) and stuck on the belly facing the camera. {} = no logo.
static func request(half: bool, top: bool, brand: Variant, cb: Callable = Callable(),
		logo: Dictionary = {}) -> Texture2D:
	if DisplayServer.get_name() == "headless":
		return null
	var col_key: String = "plain"
	if brand is Color:
		var bc: Color = brand
		col_key = bc.to_html(false)
	var logo_key: String = "" if (logo.is_empty() or top) else str(str(logo).hash())
	var key: String = "%s|%s|%s|%s" % ["half" if half else "six", "top" if top else "side", col_key, logo_key]
	if _cache.has(key):
		return _cache[key]
	if not _waiting.has(key):
		_waiting[key] = []
		_queue.append({"key": key, "half": half, "top": top, "brand": brand,
			"logo": logo if logo_key != "" else {}, "logo_key": logo_key})
	if cb.is_valid():
		(_waiting[key] as Array).append(cb)
	_ensure_instance()
	return null


static func _ensure_instance() -> void:
	if _inst != null and is_instance_valid(_inst):
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	_inst = (load("res://scripts/brewing/keg_art_baker.gd") as GDScript).new()
	_inst.name = "KegArtBaker"
	tree.root.add_child.call_deferred(_inst)


static var _logo_cache: Dictionary = {}   # logo key -> ImageTexture (keg-size sticker)

## The keg-size sticker for a logo design: simplified, rasterized, flattened (KegLogo).
func _logo_texture(design: Dictionary, key: String) -> Texture2D:
	if _logo_cache.has(key):
		return _logo_cache[key]
	var raw: ImageTexture = await LiveryLogoLibrary.rasterize(KEG_LOGO.simplify(design))
	var tex: Texture2D = null
	if raw != null:
		var img: Image = raw.get_image()
		if img != null and not img.is_empty():
			tex = KEG_LOGO.finish_image(img)
	_logo_cache[key] = tex
	return tex


func _process(_dt: float) -> void:
	if _busy or _queue.is_empty():
		return
	_bake(_queue.pop_front())


func _bake(job: Dictionary) -> void:
	_busy = true
	var half: bool = job["half"]
	var top: bool = job["top"]
	var r: float = (HALF_R_IN if half else SIXTEL_R_IN) * IN2M
	var h: float = KEG_H_IN * IN2M

	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	# Same light rig as the delivery packing view (pallet_stack_view.gd).
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.70)
	env.ambient_light_energy = 0.6     # a touch darker than the packer so the toon shade band reads at 2D size
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(35), 0)
	sun.light_energy = 1.0
	vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-30), deg_to_rad(-140), 0)
	fill.light_energy = 0.5
	vp.add_child(fill)

	var brand: Variant = job["brand"]
	var logo_tex: Texture2D = null
	if not (job["logo"] as Dictionary).is_empty():
		logo_tex = await _logo_texture(job["logo"], job["logo_key"])
	if str(job.get("kind", "keg")) == "case":
		_build_case(vp, job, logo_tex)
		await _finish_bake(vp, job)
		return
	var sticker: Dictionary = {"texture": logo_tex} if logo_tex != null else {}
	var keg: Node3D
	if brand is Color:
		var bc: Color = brand
		keg = LOOK.make_keg(r, h, bc, "tint", sticker)
	else:
		keg = LOOK.make_keg(r, h, EMPTY_CAP, "plain", sticker)
	# turn a handle hole toward the viewer — or face the logo square on
	keg.rotation.y = 0.0 if logo_tex != null else deg_to_rad(28.0)
	vp.add_child(keg)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	if top:
		var span: float = 2.0 * r * MARGIN
		vp.size = Vector2i(TOP_PX, TOP_PX)
		cam.size = span
		cam.position = Vector3(0, h * 2.0, 0)
		cam.look_at_from_position(cam.position, Vector3.ZERO, Vector3(0, 0, -1))
	else:
		var t: float = deg_to_rad(SIDE_TILT_DEG)
		var proj_h: float = (h * cos(t) + 2.0 * r * sin(t)) * MARGIN
		var proj_w: float = 2.0 * r * MARGIN
		vp.size = Vector2i(maxi(int(ceil(SIDE_PX * proj_w / proj_h)), 8), SIDE_PX)
		cam.size = proj_h
		var dir := Vector3(0, sin(t), cos(t))
		cam.look_at_from_position(dir * 3.0, Vector3.ZERO, Vector3.UP)
	cam.near = 0.05
	cam.far = 10.0
	cam.current = true
	await _finish_bake(vp, job)


## Render `vp` (already holding lights, piece and camera), cache + call back.
func _finish_bake(vp: SubViewport, job: Dictionary) -> void:
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var tex: ImageTexture = null
	var img: Image = vp.get_texture().get_image()
	if img != null and not img.is_empty():
		img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	vp.queue_free()

	var key: String = job["key"]
	var cbs: Array = _waiting.get(key, [])
	_waiting.erase(key)
	if tex != null:
		_cache[key] = tex
		for cb in cbs:
			if (cb as Callable).is_valid():
				(cb as Callable).call()
	_busy = false


## Side-texture size in INCHES (projected, incl. the ink margin) — multiply by px/inch.
static func side_size_in(half: bool) -> Vector2:
	var r: float = HALF_R_IN if half else SIXTEL_R_IN
	var t: float = deg_to_rad(SIDE_TILT_DEG)
	return Vector2(2.0 * r, KEG_H_IN * cos(t) + 2.0 * r * sin(t)) * MARGIN

## How far ABOVE the keg's base centre the side texture's centre sits (inches).
static func side_center_above_base_in() -> float:
	return KEG_H_IN * 0.5 * cos(deg_to_rad(SIDE_TILT_DEG))


# ═════════════════════════════════════════════════════════════════════════════
#  CASES — the delivery van's cardboard case (CargoLook.make_case), brand-tinted,
#  with the beer's keg-size logo on the top flap.
#
#  Drawn for the brewery's pallet convention: across = ART_PX_PER_IN (64 px = 48"),
#  depth = CASE_DEPTH_PX_PER_IN (true proportions), height = cos(tilt)·k.
#  The case is stretched along its depth before the 20° ortho shot so its top face
#  covers exactly its footprint on the deck → rows sit flush, stacks read solid.
# ═════════════════════════════════════════════════════════════════════════════
const ART_PX_PER_IN := 64.0 / 48.0
## Same scale as across (user 2026-11-06: at the deck's 90 px / 40" depth scale a case top
## came out 1.7× too deep, so one long-side-in case read as 2-3 cases run together).
## The load is centred on the deck and leaves some wood showing front and back.
const CASE_DEPTH_PX_PER_IN := 64.0 / 48.0
const CASE_PX_PER_IN_HI := 6.0      # render resolution (≈4.5× the 2D scale)

## size_in = (width across the pallet, height, depth into the pallet) in inches.
## logo_on_side = true puts the logo on the FRONT face (bottle cases), else on the
## top flap (can cases).
static func request_case(size_in: Vector3, brand: Variant, cb: Callable = Callable(),
		logo: Dictionary = {}, logo_on_side: bool = false, depth_k: float = CASE_DEPTH_PX_PER_IN) -> Texture2D:
	if DisplayServer.get_name() == "headless":
		return null
	var col_key: String = "plain"
	if brand is Color:
		var bc: Color = brand
		col_key = bc.to_html(false)
	var logo_key: String = "" if logo.is_empty() else str(str(logo).hash())
	var key: String = "case|%s|%s|%s|%s|%.3f" % [str(size_in), col_key, logo_key, "side" if logo_on_side else "top", depth_k]
	if _cache.has(key):
		return _cache[key]
	if not _waiting.has(key):
		_waiting[key] = []
		_queue.append({"key": key, "kind": "case", "size_in": size_in, "brand": brand,
			"logo": logo, "logo_key": logo_key, "half": false, "top": false, "logo_side": logo_on_side,
			"depth_k": depth_k})
	if cb.is_valid():
		(_waiting[key] as Array).append(cb)
	_ensure_instance()
	return null

static func _case_depth_stretch(depth_k: float = CASE_DEPTH_PX_PER_IN) -> float:
	return depth_k / (sin(deg_to_rad(SIDE_TILT_DEG)) * ART_PX_PER_IN)

## Case texture size in 2D px (incl. ink margin).
static func case_size_px(size_in: Vector3, depth_k: float = CASE_DEPTH_PX_PER_IN) -> Vector2:
	var c: float = cos(deg_to_rad(SIDE_TILT_DEG))
	return Vector2(size_in.x * ART_PX_PER_IN,
		size_in.y * c * ART_PX_PER_IN + size_in.z * depth_k) * MARGIN

func _build_case(vp: SubViewport, job: Dictionary, logo_tex: Texture2D) -> void:
	var s_in: Vector3 = job["size_in"]
	var brand: Variant = job["brand"]
	var col: Color = Color(0.80, 0.66, 0.46)
	if brand is Color:
		col = brand
	var sz := Vector3(s_in.x, s_in.y, s_in.z) * IN2M
	var holder := Node3D.new()
	var depth_k: float = float(job.get("depth_k", CASE_DEPTH_PX_PER_IN))
	var stretch: float = _case_depth_stretch(depth_k)
	holder.scale = Vector3(1.0, 1.0, stretch)
	holder.add_child(LOOK.make_case(sz, col))
	if logo_tex != null and job.get("logo_side", false):
		# printed on the FRONT face (bottle cases) — the face is upright, so the depth
		# stretch doesn't touch it; just nudge it off the face along +Z
		var fit_w: float = s_in.x * 0.62
		var fit_h: float = s_in.y * 0.72
		var asp: float = float(logo_tex.get_width()) / maxf(float(logo_tex.get_height()), 1.0)
		var qh: float = minf(fit_h, fit_w / asp)
		var qm := QuadMesh.new()
		qm.size = Vector2(qh * asp, qh) * IN2M
		var qi := MeshInstance3D.new()
		qi.mesh = qm
		var qmat := StandardMaterial3D.new()
		qmat.albedo_texture = logo_tex
		qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qi.material_override = qmat
		qi.position.z = sz.z * 0.5 + 0.004 / stretch
		holder.add_child(qi)
	elif logo_tex != null:
		# sticker on the top flap; its depth is pre-shrunk so the stretch shows it square
		var l_in: float = minf(s_in.x, s_in.z) * 0.62
		var aspect: float = float(logo_tex.get_width()) / maxf(float(logo_tex.get_height()), 1.0)
		var lw: float = l_in * (aspect if aspect < 1.0 else 1.0)
		var lh: float = l_in / (aspect if aspect > 1.0 else 1.0)
		var pm := PlaneMesh.new()
		pm.size = Vector2(lw * IN2M, lh * IN2M * ART_PX_PER_IN / depth_k)
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		var m := StandardMaterial3D.new()
		m.albedo_texture = logo_tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = m
		mi.position.y = sz.y * 0.5 + 0.004
		holder.add_child(mi)
	vp.add_child(holder)
	var t: float = deg_to_rad(SIDE_TILT_DEG)
	var proj_h: float = (sz.y * cos(t) + sz.z * stretch * sin(t)) * MARGIN
	var proj_w: float = sz.x * MARGIN
	var px_h: int = maxi(int(ceil(proj_h / IN2M * CASE_PX_PER_IN_HI)), 8)
	vp.size = Vector2i(maxi(int(ceil(px_h * proj_w / proj_h)), 8), px_h)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = proj_h
	cam.near = 0.05
	cam.far = 10.0
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0, sin(t), cos(t)) * 3.0, Vector3.ZERO, Vector3.UP)
	cam.current = true
