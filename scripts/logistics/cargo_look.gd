extends RefCounted
## Toon cargo pieces for the delivery cars: ridged steel kegs and textured cardboard
## cases, both with a black ink outline (inverted hull) like the cars.
## Each make_*() returns a Node3D centred on its own origin, keg standing along +Y.

const INK := Color(0.02, 0.02, 0.04)

# ── shared materials (built once) ────────────────────────────────────────────
static var _steel : StandardMaterial3D
static var _steel_dark : StandardMaterial3D
static var _ink : StandardMaterial3D
static var _tape : StandardMaterial3D
static var _card_tex : ImageTexture
static var _keg_meshes : Dictionary = {}      # "r|h" -> [shade ArrayMesh, outline ArrayMesh]
static var _case_mats : Dictionary = {}       # color html -> StandardMaterial3D

static func _toon(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_TOON
	m.roughness = 0.6
	return m

static func steel() -> StandardMaterial3D:
	if _steel == null:
		_steel = _toon(Color(0.80, 0.82, 0.85))
		_steel.metallic = 0.35
		_steel.roughness = 0.35            # a toon highlight band, reads as brushed steel
	return _steel

static func steel_dark() -> StandardMaterial3D:
	if _steel_dark == null:
		_steel_dark = _toon(Color(0.42, 0.44, 0.48))
	return _steel_dark

## Flat unshaded ink, front faces culled: put on a slightly bigger copy = outline.
static func ink() -> StandardMaterial3D:
	if _ink == null:
		_ink = StandardMaterial3D.new()
		_ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ink.albedo_color = INK
		_ink.cull_mode = BaseMaterial3D.CULL_FRONT
	return _ink

static func tape() -> StandardMaterial3D:
	if _tape == null:
		_tape = _toon(Color(0.86, 0.74, 0.52))
		_tape.roughness = 0.25
	return _tape


# ═════════════════════════════════════════════════════════════════════════════
#  KEG — a lathe-turned shell: chimes top + bottom, two rolling rings, dished top
# ═════════════════════════════════════════════════════════════════════════════

## Profile as (radius fraction of R, height fraction of H), bottom centre → top centre.
## Modelled on a real stainless half-barrel (Schäfer-style): a gently BARRELLED body (widest
## at the middle, easing in toward both ends — never pinched like an hourglass), two round
## rolling rings set in toward the middle, a weld seam, a slimmer rolled bottom chime, and a
## tall top chime collar with a rolled lip (the handle holes are cut into it in make_keg).
const BELLY_Y := 0.48        # widest point of the barrel
const BELLY_R := 0.972
const BELLY_K := 0.31        # how fast the wall eases in away from the belly
const RING_LO := 0.32        # rolling ring centres
const RING_HI := 0.63
const RING_HH := 0.035       # ring half-height
const RING_OUT := 0.028      # how far a ring stands proud of the wall
const GROOVE_Y := 0.745      # groove under the top chime collar
const COLLAR_R := 0.945
static var _profile : Array = []

## Barrel wall radius (fraction of R) at height fraction y.
static func wall_r(y: float) -> float:
	return BELLY_R - BELLY_K * (y - BELLY_Y) * (y - BELLY_Y)

static func _keg_profile() -> Array:
	if not _profile.is_empty():
		return _profile
	var p : Array = []
	p.append(Vector2(0.00, 0.045)); p.append(Vector2(0.80, 0.045))            # bottom dish
	p.append(Vector2(0.87, 0.000)); p.append(Vector2(0.91, 0.000))            # chime foot
	_arc(p, Vector2(0.91, 0.012), 0.012, -90.0, 0.0)                           # rolled foot edge
	p.append(Vector2(0.922, 0.070))                                            # bottom chime wall
	p.append(Vector2(0.905, 0.082))                                            # chime → body crease
	_wall(p, 0.095, RING_LO - RING_HH)                                         # lower body eases out
	_ring(p, RING_LO)                                                          # lower rolling ring
	_wall(p, RING_LO + RING_HH, 0.495)                                         # belly
	p.append(Vector2(wall_r(0.5) - 0.008, 0.500))                              # weld seam
	_wall(p, 0.505, RING_HI - RING_HH)
	_ring(p, RING_HI)                                                          # upper rolling ring
	_wall(p, RING_HI + RING_HH, GROOVE_Y - 0.008)                              # upper body eases in
	p.append(Vector2(COLLAR_R - 0.025, GROOVE_Y)); p.append(Vector2(COLLAR_R - 0.025, GROOVE_Y + 0.010))   # groove
	p.append(Vector2(COLLAR_R, GROOVE_Y + 0.018)); p.append(Vector2(COLLAR_R, 0.975))   # tall top chime collar
	_arc(p, Vector2(COLLAR_R - 0.018, 0.980), 0.018, 0.0, 180.0)               # rolled top lip
	p.append(Vector2(COLLAR_R - 0.04, 0.960)); p.append(Vector2(0.85, 0.940)) # inside of the collar
	p.append(Vector2(0.80, 0.925)); p.append(Vector2(0.20, 0.920)); p.append(Vector2(0.00, 0.920))   # dished top
	_profile = p
	return p

## Barrel wall points from y0 to y1 (inclusive) following wall_r.
static func _wall(p: Array, y0: float, y1: float) -> void:
	var n : int = maxi(int(ceil((y1 - y0) / 0.04)), 1)
	for i in n + 1:
		var y : float = lerpf(y0, y1, float(i) / n)
		p.append(Vector2(wall_r(y), y))

## A round rolling ring bulging out of the barrel wall, centred at height `cy`.
static func _ring(p: Array, cy: float) -> void:
	for i in range(1, 8):
		var a : float = PI * i / 8.0
		var y : float = cy - cos(a) * RING_HH
		p.append(Vector2(wall_r(y) + sin(a) * RING_OUT, y))

static func _arc(p: Array, c: Vector2, rad: float, a0: float, a1: float, sy: float = 1.0) -> void:
	for i in range(1, 5):
		var a : float = deg_to_rad(lerpf(a0, a1, i / 4.0))
		p.append(c + Vector2(cos(a) * rad, sin(a) * rad * sy))

const KEG_SIDES := 32
const CREASE_DOT := 0.6     # adjacent profile segments sharper than ~53° keep a hard edge

# Paintable zones = surfaces of the keg body mesh (so a brand style can colour just one part).
const ZONE_BODY   := 0      # plain wall, bottom chime, dished top
const ZONE_RINGS  := 1      # the two rolling rings
const ZONE_COLLAR := 2      # outside + rolled lip of the top chime (handles)
const ZONE_BELLY  := 3      # wall between the two rings (where a shrink sleeve goes)
const ZONE_COUNT  := 4

## Which zone a profile point (R/H fractions) belongs to.
static func _zone(p: Vector2) -> int:
	if p.y > GROOVE_Y and p.x > 0.88:
		return ZONE_COLLAR
	if absf(p.y - RING_LO) < RING_HH or absf(p.y - RING_HI) < RING_HH:
		return ZONE_RINGS
	if p.y > RING_LO + RING_HH and p.y < RING_HI - RING_HH:
		return ZONE_BELLY
	return ZONE_BODY

## Keg brand looks (see make_keg). "tint" is the in-game default.
const KEG_STYLES := ["stripe", "tint", "tint_collar", "collar", "rings", "sleeve", "tag"]
static var _tints : Dictionary = {}

## Stainless steel tinted toward a brand colour (anodised / powder-tint look) — still has
## the steel highlight, just coloured, so it never reads as flat paint.
static func tinted_steel(col: Color, amount: float = 0.45) -> StandardMaterial3D:
	var key := "%s|%0.2f" % [col.to_html(), amount]
	if _tints.has(key):
		return _tints[key]
	var m := _toon(Color(0.80, 0.82, 0.85).lerp(col, amount))
	m.metallic = 0.45
	m.roughness = 0.30
	_tints[key] = m
	return m

static func _keg_mesh_pair(r: float, h: float) -> Array:
	var key := "%0.4f|%0.4f" % [r, h]
	if _keg_meshes.has(key):
		return _keg_meshes[key]
	var pts : Array = []
	for p in _keg_profile():
		pts.append(Vector2(p.x * r, (p.y - 0.5) * h))
	# per-segment 2D outward normals
	var seg_n : Array = []
	for i in pts.size() - 1:
		var d : Vector2 = pts[i + 1] - pts[i]
		seg_n.append(Vector2(d.y, -d.x).normalized())
	# shading normals: smooth across gentle bends (round rings read as polished steel),
	# hard across creases (chime edges, grooves). One surface per paintable ZONE_*.
	var prof : Array = _keg_profile()
	var shade := ArrayMesh.new()
	var sts : Array = []
	for z in ZONE_COUNT:
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts.append(s)
	for i in pts.size() - 1:
		var na : Vector2 = seg_n[i]
		var nb : Vector2 = seg_n[i]
		if i > 0 and (seg_n[i - 1] as Vector2).dot(seg_n[i]) > CREASE_DOT:
			na = ((seg_n[i - 1] as Vector2) + seg_n[i]).normalized()
		if i < seg_n.size() - 1 and (seg_n[i + 1] as Vector2).dot(seg_n[i]) > CREASE_DOT:
			nb = ((seg_n[i + 1] as Vector2) + seg_n[i]).normalized()
		var mid : Vector2 = ((prof[i] as Vector2) + prof[i + 1]) * 0.5
		_lathe_strip(sts[_zone(mid)], pts[i], pts[i + 1], na, nb)
	for s in sts:
		(s as SurfaceTool).commit(shade)
	# outline hull: smooth (averaged) normals so the grown shell has no cracks at the ridges
	var outline := ArrayMesh.new()
	var so := SurfaceTool.new()
	so.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grow : float = r * 0.045
	var gp : Array = []
	for i in pts.size():
		var n : Vector2 = Vector2.ZERO
		if i > 0: n += seg_n[i - 1]
		if i < seg_n.size(): n += seg_n[i]
		n = n.normalized()
		var q : Vector2 = pts[i] + n * grow
		q.x = maxf(q.x, 0.0) if pts[i].x > 0.0 else 0.0
		gp.append(q)
	for i in gp.size() - 1:
		_lathe_strip(so, gp[i], gp[i + 1], seg_n[i], seg_n[i])
	so.commit(outline)
	_keg_meshes[key] = [shade, outline]
	return _keg_meshes[key]

static func _lathe_strip(st: SurfaceTool, a: Vector2, b: Vector2, na: Vector2, nb: Vector2) -> void:
	for k in KEG_SIDES:
		var t0 : float = TAU * k / KEG_SIDES
		var t1 : float = TAU * (k + 1) / KEG_SIDES
		var c0 := Vector3(cos(t0), 0, sin(t0))
		var c1 := Vector3(cos(t1), 0, sin(t1))
		var a0 := Vector3(c0.x * a.x, a.y, c0.z * a.x)
		var a1 := Vector3(c1.x * a.x, a.y, c1.z * a.x)
		var b0 := Vector3(c0.x * b.x, b.y, c0.z * b.x)
		var b1 := Vector3(c1.x * b.x, b.y, c1.z * b.x)
		var n_a0 := Vector3(c0.x * na.x, na.y, c0.z * na.x)
		var n_a1 := Vector3(c1.x * na.x, na.y, c1.z * na.x)
		var n_b0 := Vector3(c0.x * nb.x, nb.y, c0.z * nb.x)
		var n_b1 := Vector3(c1.x * nb.x, nb.y, c1.z * nb.x)
		# wound so the outward side is the front face
		st.set_normal(n_a0); st.add_vertex(a0)
		st.set_normal(n_b1); st.add_vertex(b1)
		st.set_normal(n_b0); st.add_vertex(b0)
		st.set_normal(n_a0); st.add_vertex(a0)
		st.set_normal(n_a1); st.add_vertex(a1)
		st.set_normal(n_b1); st.add_vertex(b1)

## A real-looking keg (radius/height in metres) standing along +Y, centred.
## The plastic dust cap on the coupler always wears `brand_col`; `style` (one of KEG_STYLES)
## picks how else the brand shows:
##   stripe      painted stripe under the top chime
##   tint        the whole keg is brand-tinted stainless (the game's look — user pick 11-01)
##   tint_collar tinted stainless + a solid painted top chime
##   collar      bare steel, top chime painted (like a coloured plastic keg collar)
##   rings       bare steel, both rolling rings painted
##   sleeve      bare steel, a printed shrink sleeve between the rings
##   tag         bare steel, a brand-coloured card tag hung from a handle
## `logo` = {texture: Texture2D (the player's real logo), symbol: String, color: Color}
## (texture wins; symbol is the placeholder) — stuck on the belly, front and back.
static func make_keg(r: float, h: float, brand_col: Color, style: String = "tint", logo: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Keg"
	var pair : Array = _keg_mesh_pair(r, h)
	var paint := _toon(brand_col)
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = pair[0]
	var base : StandardMaterial3D = tinted_steel(brand_col) if style.begins_with("tint") else steel()
	for z in ZONE_COUNT:
		body.set_surface_override_material(z, base)
	match style:
		"tint_collar", "collar":
			body.set_surface_override_material(ZONE_COLLAR, paint)
		"rings":
			body.set_surface_override_material(ZONE_RINGS, paint)
		"sleeve":
			body.set_surface_override_material(ZONE_BELLY, paint)
	root.add_child(body)
	var hull := MeshInstance3D.new()
	hull.mesh = pair[1]
	hull.material_override = ink()
	hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(hull)
	if style == "tag":
		root.add_child(_keg_tag(r, h, brand_col))
	if not logo.is_empty():
		for ang in [0.0, PI]:                          # front + back (the handles are at ±X)
			var lg : Node3D = _keg_logo(r, h, logo, ang)
			if lg != null:
				root.add_child(lg)
	if style != "stripe":
		_keg_details(root, r, h, paint)
		return root
	# painted stripe on the plain wall between the upper rolling ring and the top chime
	var band := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	var band_y : float = (RING_HI + RING_HH + GROOVE_Y) * 0.5
	var band_h : float = 0.030
	bc.top_radius = r * (wall_r(band_y + band_h * 0.5) + 0.004)    # follows the barrel taper
	bc.bottom_radius = r * (wall_r(band_y - band_h * 0.5) + 0.004)
	bc.height = h * band_h
	bc.radial_segments = KEG_SIDES
	bc.rings = 1
	band.mesh = bc
	band.material_override = paint
	band.position.y = (band_y - 0.5) * h
	root.add_child(band)
	_keg_details(root, r, h, paint)
	return root

## Ink panel lines, handle holes, drain slot and the coupler + brand cap (every style).
static func _keg_details(root: Node3D, r: float, h: float, paint: Material) -> void:
	# ink panel lines where the rolling rings meet the wall, in the collar groove, and at the bottom chime
	var lines : Array = [
		Vector2(wall_r(RING_LO - RING_HH), RING_LO - RING_HH), Vector2(wall_r(RING_LO + RING_HH), RING_LO + RING_HH),
		Vector2(wall_r(RING_HI - RING_HH), RING_HI - RING_HH), Vector2(wall_r(RING_HI + RING_HH), RING_HI + RING_HH),
		Vector2(COLLAR_R - 0.025, GROOVE_Y + 0.005), Vector2(0.905, 0.082)]
	for lv in lines:
		var fy : float = lv.y
		var ln := MeshInstance3D.new()
		var tm := TorusMesh.new()
		var t : float = r * 0.010
		var lr : float = r * lv.x
		tm.inner_radius = lr - t
		tm.outer_radius = lr + t
		tm.rings = KEG_SIDES
		tm.ring_segments = 4
		ln.mesh = tm
		ln.material_override = _slot_mat()
		ln.position.y = (fy - 0.5) * h
		root.add_child(ln)
	# rounded handle holes cut through the top chime collar (opposite sides), plus the
	# little drain slot in the bottom chime — flattened capsules lying along the wall
	for sgn in [-1.0, 1.0]:
		root.add_child(_hole(r * 0.60, h * 0.042, Vector3(sgn * r * COLLAR_R, (0.885 - 0.5) * h, 0.0), false))
	root.add_child(_hole(r * 0.20, h * 0.011, Vector3(0.0, (0.040 - 0.5) * h, r * 0.920), true))
	# spear / coupler: steel neck + brand-coloured plastic dust cap, sunk in the dished top
	var neck := MeshInstance3D.new()
	var nc := CylinderMesh.new()
	nc.top_radius = r * 0.17
	nc.bottom_radius = r * 0.19
	nc.height = h * 0.035
	nc.radial_segments = 16
	neck.mesh = nc
	neck.material_override = steel_dark()
	neck.position.y = (0.920 + 0.0175 - 0.5) * h
	root.add_child(neck)
	var cap := MeshInstance3D.new()
	var cc := CylinderMesh.new()
	cc.top_radius = r * 0.20
	cc.bottom_radius = r * 0.22
	cc.height = h * 0.03
	cc.radial_segments = 16
	cap.mesh = cc
	cap.material_override = paint
	cap.position.y = (0.955 + 0.015 - 0.5) * h
	root.add_child(cap)
	# ink ring around the cap so it pops like the cars' panel lines
	var cap_ink := MeshInstance3D.new()
	var ci := CylinderMesh.new()
	ci.top_radius = r * 0.235
	ci.bottom_radius = r * 0.255
	ci.height = h * 0.036
	ci.radial_segments = 16
	cap_ink.mesh = ci
	cap_ink.material_override = ink()
	cap_ink.position.y = cap.position.y
	root.add_child(cap_ink)

const LOGO_Y      := 0.475     # sticker centre (H fraction) — on the belly, between the rings
const LOGO_MAX_H  := 0.225     # tallest the sticker gets (H fraction; the belly is 0.24)
const LOGO_MAX_W  := 0.95      # widest, as arc length in R
static var _logo_mats : Dictionary = {}

## The beer's logo stuck on the belly, facing +Z then turned `ang` about the keg axis.
## A real logo texture becomes a sticker that wraps the curve; a placeholder symbol is
## a flat stencilled glyph. Null when the logo dict has neither.
static func _keg_logo(r: float, h: float, logo: Dictionary, ang: float) -> Node3D:
	var tex = logo.get("texture")
	var sym : String = str(logo.get("symbol", ""))
	if tex == null and sym == "":
		return null
	var holder := Node3D.new()
	holder.name = "Logo"
	holder.rotation.y = ang
	var rr : float = r * (wall_r(LOGO_Y) + 0.010)
	if tex is Texture2D:
		var t2 : Texture2D = tex
		var aspect : float = float(t2.get_width()) / maxf(float(t2.get_height()), 1.0)
		var lh : float = h * LOGO_MAX_H
		var lw : float = lh * aspect
		if lw > r * LOGO_MAX_W:
			lw = r * LOGO_MAX_W
			lh = lw / aspect
		var mi := MeshInstance3D.new()
		mi.mesh = _curved_patch(rr, (LOGO_Y - 0.5) * h, lw, lh)
		mi.material_override = _logo_mat(t2)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)
	else:
		var l := Label3D.new()
		l.text = sym
		l.font_size = 128
		l.pixel_size = h * 0.24 / 128.0         # the glyph fills ~70% of its font box
		l.modulate = logo.get("color", Color.WHITE)
		l.outline_size = 10
		l.outline_modulate = INK
		l.double_sided = false
		l.position = Vector3(0.0, (LOGO_Y - 0.5) * h, r * (wall_r(LOGO_Y) + 0.035))
		holder.add_child(l)
	return holder

static func _logo_mat(tex: Texture2D) -> StandardMaterial3D:
	var key := tex.get_instance_id()
	if _logo_mats.has(key):
		return _logo_mats[key]
	var m := _toon(Color.WHITE)
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_logo_mats[key] = m
	return m

## A strip of cylinder (radius `rr`) centred on +Z at height `cy`: `w` arc-length wide,
## `hgt` tall, UV 0..1 left→right / top→bottom as seen from outside.
static func _curved_patch(rr: float, cy: float, w: float, hgt: float) -> ArrayMesh:
	var cols := 12
	var half : float = w * 0.5 / rr
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in cols:
		var u0 : float = float(i) / cols
		var u1 : float = float(i + 1) / cols
		var a0 : float = lerpf(-half, half, u0)
		var a1 : float = lerpf(-half, half, u1)
		var n0 := Vector3(sin(a0), 0, cos(a0))
		var n1 := Vector3(sin(a1), 0, cos(a1))
		var t0 := n0 * rr + Vector3(0, cy + hgt * 0.5, 0)
		var b0 := n0 * rr + Vector3(0, cy - hgt * 0.5, 0)
		var t1 := n1 * rr + Vector3(0, cy + hgt * 0.5, 0)
		var b1 := n1 * rr + Vector3(0, cy - hgt * 0.5, 0)
		for v in [[t0, n0, Vector2(u0, 0)], [b1, n1, Vector2(u1, 1)], [b0, n0, Vector2(u0, 1)],
				[t0, n0, Vector2(u0, 0)], [t1, n1, Vector2(u1, 0)], [b1, n1, Vector2(u1, 1)]]:
			st.set_normal(v[1])
			st.set_uv(v[2])
			st.add_vertex(v[0])
	return st.commit()

## A brand-coloured card keg tag on a string, hanging from the +X handle down the wall.
static func _keg_tag(r: float, h: float, col: Color) -> Node3D:
	var tag := Node3D.new()
	tag.name = "Tag"
	var top_y : float = (0.865 - 0.5) * h
	var th : float = h * 0.17
	var tw : float = r * 0.36
	var x : float = r * (wall_r(0.80) + 0.04)
	var card := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(r * 0.015, th, tw)
	card.mesh = cm
	card.material_override = _toon(col)
	card.position = Vector3(x, top_y - th * 0.5 - h * 0.02, 0.0)
	tag.add_child(card)
	var edge := MeshInstance3D.new()
	var em := BoxMesh.new()
	em.size = cm.size + Vector3(0.004, 0.006, 0.006)
	edge.mesh = em
	edge.material_override = ink()
	edge.position = card.position
	tag.add_child(edge)
	var strip := MeshInstance3D.new()                  # white write-on panel across the card
	var sm := BoxMesh.new()
	sm.size = Vector3(r * 0.017, th * 0.22, tw * 0.86)
	strip.mesh = sm
	strip.material_override = _toon(Color(0.96, 0.95, 0.90))
	strip.position = card.position + Vector3(0.0, -th * 0.18, 0.0)
	tag.add_child(strip)
	var string := MeshInstance3D.new()                 # loop through the handle hole
	var sc := CylinderMesh.new()
	sc.top_radius = r * 0.008
	sc.bottom_radius = sc.top_radius
	sc.height = h * 0.05
	sc.radial_segments = 6
	string.mesh = sc
	string.material_override = _slot_mat()
	string.position = Vector3(x - r * 0.01, top_y - h * 0.005, 0.0)
	tag.add_child(string)
	tag.rotation.y = deg_to_rad(8.0)                   # hangs a little skew
	return tag

## A dark rounded slot (flattened capsule) lying flat on the keg wall at `pos`, its long
## axis running around the keg. `on_z` = the slot sits on the ±Z side instead of ±X.
static func _hole(length: float, tall: float, pos: Vector3, on_z: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = tall * 0.5
	cm.height = maxf(length, tall)
	cm.radial_segments = 16
	cm.rings = 4
	mi.mesh = cm
	mi.material_override = _slot_mat()
	mi.position = pos
	if on_z:
		mi.rotation = Vector3(0, 0, deg_to_rad(90))   # long axis along X, thin along Z
		mi.scale = Vector3(1, 1, 0.25)
	else:
		mi.rotation = Vector3(deg_to_rad(90), 0, 0)   # long axis along Z, thin along X
		mi.scale = Vector3(0.25, 1, 1)
	return mi

## Repaint a piece's main body (keg steel / case cardboard) — e.g. red for an invalid spot.
static func tint(piece: Node3D, mat: Material) -> void:
	var body := piece.get_node_or_null("Body") as MeshInstance3D
	if body != null:
		body.material_override = mat

static var _slot : StandardMaterial3D
static func _slot_mat() -> StandardMaterial3D:
	if _slot == null:
		_slot = StandardMaterial3D.new()
		_slot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_slot.albedo_color = Color(0.08, 0.08, 0.10)
	return _slot


# ═════════════════════════════════════════════════════════════════════════════
#  CASE — corrugated cardboard, brand-printed, taped, inked edges
# ═════════════════════════════════════════════════════════════════════════════

## Cardboard texture laid out for BoxMesh's 3×2 UV atlas: fibre grain, flute
## ripple, scuffs, and darker worn edges on every face. Greyish-white so the
## brand colour tints it.
static func card_texture() -> ImageTexture:
	if _card_tex != null:
		return _card_tex
	var cell := 96
	var img := Image.create(cell * 3, cell * 2, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7341
	var noise := FastNoiseLite.new()
	noise.seed = 19
	noise.frequency = 0.09
	var scuff := FastNoiseLite.new()
	scuff.seed = 4
	scuff.frequency = 0.035
	for y in img.get_height():
		for x in img.get_width():
			var cx : int = x % cell
			var cy : int = y % cell
			var v : float = 0.90
			v += noise.get_noise_2d(x * 0.6, y * 2.2) * 0.10           # stretched fibre grain
			v += sin(float(cx) * 0.95) * 0.035                         # flute ripple under the liner
			v += (rng.randf() - 0.5) * 0.08                            # paper speckle
			var s : float = scuff.get_noise_2d(x, y)
			if s > 0.42:
				v -= (s - 0.42) * 0.8                                  # scuffs / handling marks
			var edge : int = mini(mini(cx, cell - 1 - cx), mini(cy, cell - 1 - cy))
			if edge < 9:
				v -= (9 - edge) * 0.03                                 # worn, darker edges
			if edge < 2:
				v = 0.30                                               # crisp ink edge line
			v = clampf(v, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v * 0.985, v * 0.96))
	img.generate_mipmaps()
	_card_tex = ImageTexture.create_from_image(img)
	return _card_tex

static func case_material(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if _case_mats.has(key):
		return _case_mats[key]
	var m := _toon(col.lerp(Color(0.80, 0.66, 0.46), 0.18))   # a little kraft shows through the print
	m.albedo_texture = card_texture()
	m.roughness = 0.9
	_case_mats[key] = m
	return m

## A cardboard case of `size` (metres, X × Y × Z), centred. The tape runs along the
## longer of X/Z over the top seam and down both ends.
static func make_case(size: Vector3, brand_col: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Case"
	var box := MeshInstance3D.new()
	box.name = "Body"
	var bm := BoxMesh.new()
	bm.size = size
	box.mesh = bm
	box.material_override = case_material(brand_col)
	root.add_child(box)
	var hull := MeshInstance3D.new()
	var hm := BoxMesh.new()
	var g : float = 0.006
	hm.size = size + Vector3(g, g, g) * 2.0
	hull.mesh = hm
	hull.material_override = ink()
	hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(hull)
	var along_x : bool = size.x >= size.z
	var tw : float = minf(size.x, size.z) * 0.20
	var tt : float = 0.0025
	var top := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(size.x + tt * 2.0, tt, tw) if along_x else Vector3(tw, tt, size.z + tt * 2.0)
	top.mesh = tm
	top.material_override = tape()
	top.position.y = size.y * 0.5 + tt * 0.5
	root.add_child(top)
	var drop : float = minf(size.y * 0.45, 0.06)
	for sgn in [-1.0, 1.0]:
		var end := MeshInstance3D.new()
		var em := BoxMesh.new()
		em.size = Vector3(tt, drop, tw) if along_x else Vector3(tw, drop, tt)
		end.mesh = em
		end.material_override = tape()
		var off : float = (size.x if along_x else size.z) * 0.5 + tt * 0.5
		end.position = Vector3(sgn * off, size.y * 0.5 - drop * 0.5, 0.0) if along_x else Vector3(0.0, size.y * 0.5 - drop * 0.5, sgn * off)
		root.add_child(end)
	# flap seam: the two long top flaps meet down the middle and the tape runs ALONG
	# that gap (it seals the fold you open), so the seam is a thin ink line showing
	# through the centre of the tape, the full length of the case
	var seam := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(size.x * 0.98, 0.001, 0.004) if along_x else Vector3(0.004, 0.001, size.z * 0.98)
	seam.mesh = sm
	seam.material_override = _slot_mat()
	seam.position.y = size.y * 0.5 + tt + 0.0006
	root.add_child(seam)
	return root
