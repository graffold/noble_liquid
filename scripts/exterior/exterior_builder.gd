# exterior_builder.gd — builds the brewery exterior as 3D block-out geometry from a
# plan (style + name + claimed expansion squares). Ported from the approved
# exterior mockup. Building-local metres: x east from the outside_base left edge,
# z south from its top edge, y up. brewery_exterior.gd renders the result through
# the game's sprite projection.
class_name ExteriorBuilder
extends RefCounted

const PXM := 54.7
const C := 100.0 / PXM            # one SiteGrid square in metres
const TPROJ := 2.6                # taproom cross-gable projection past the south wall

var m := ExteriorMesh.new()
var root: Node3D
var st: Dictionary
var style_key: String
var name_text: String
var base: Rect2                   # outside_base in world px
var BW: float
var BD: float
var squares: Dictionary = {}      # Vector2i -> wall type
var open_floors: Dictionary = {}  # Vector2i -> floor Color, seen where a square has no walls yet
var core_c0: int; var core_c1: int; var core_r0: int; var core_r1: int
var collisions: Array[Rect2] = [] # world-px rects for protrusions (cross-gable, dock)
var max_h := 0.0
var min_z := 0.0
var max_z := 0.0
var min_x := 0.0
var max_x := 0.0
# night pass: glass glows, lamps light up, warm spill at the entrances
var night := false
var glass_key := "glass"
var _lights := 0
# ground-shadow mask (rendered in its own pass on render layer 2)
var sh := ExteriorMesh.new()
## Ground shift per metre of height for the sun direction (40, -60, -60) in the
## scaled world (x ×1, y ×0.739, z ×2) — keep in sync with brewery_exterior.gd.
const SUN_OFF := Vector2(0.493, -0.37)

# ── coordinates ─────────────────────────────────────────────────────────────
func lx(px: float) -> float: return (px - base.position.x) / PXM
func lz(py: float) -> float: return (py - base.position.y) / PXM
func cell_x0(c: Vector2i) -> float: return lx(c.x * 100.0)
func cell_z0(c: Vector2i) -> float: return lz(c.y * 100.0)
func is_core(c: Vector2i) -> bool: return c.x >= core_c0 and c.x <= core_c1 and c.y >= core_r0 and c.y <= core_r1
func is_bld(c: Vector2i) -> bool: return is_core(c) or squares.has(c)

func _grow(x: float, z: float, h: float = 0.0) -> void:
	min_x = minf(min_x, x); max_x = maxf(max_x, x)
	min_z = minf(min_z, z); max_z = maxf(max_z, z)
	max_h = maxf(max_h, h)

# ── entry ───────────────────────────────────────────────────────────────────
func build(p_root: Node3D, p_style: String, p_name: String, p_base: Rect2, p_squares: Dictionary, p_night: bool = false) -> void:
	root = p_root
	night = p_night
	glass_key = "glow" if night else "glass"
	style_key = p_style
	st = ExteriorStyles.get_style(p_style)
	name_text = p_name.strip_edges() if p_name.strip_edges() != "" else "Liquid Bliss"
	base = p_base
	squares = p_squares
	BW = base.size.x / PXM
	BD = base.size.y / PXM
	core_c0 = int(round(base.position.x / 100.0)); core_c1 = int(round(base.end.x / 100.0)) - 1
	core_r0 = int(round(base.position.y / 100.0)); core_r1 = int(round(base.end.y / 100.0)) - 1
	min_x = 0.0; max_x = BW; min_z = 0.0; max_z = BD
	_build_core()
	for c in squares:
		_build_square(c, String(squares[c]))
	_build_south_facade()
	m.emit(root)
	if not night and not sh.is_empty():
		sh.emit(root, 2)

func _omni(pos: Vector3, energy: float, rng: float) -> void:
	if _lights >= 16:
		return
	_lights += 1
	var L := OmniLight3D.new()
	L.light_color = Color.html("#ffc47a")
	L.light_energy = energy
	L.omni_range = rng
	L.omni_attenuation = 1.6
	L.position = pos
	root.add_child(L)

# ── generic barn mass (walls + roof slabs + trim), like the mockup's mass() ─
static func profile(type: String, s: float, e: float, r: float) -> PackedVector2Array:
	var h := s / 2.0
	match type:
		"gambrel":
			return PackedVector2Array([Vector2(-h, e), Vector2(-h + s * 0.17, e + r * 0.62), Vector2(0, e + r), Vector2(h - s * 0.17, e + r * 0.62), Vector2(h, e)])
		"monitor":
			return PackedVector2Array([Vector2(-h, e), Vector2(-s * 0.2, e + r * 0.42), Vector2(-s * 0.2, e + r * 0.7), Vector2(0, e + r), Vector2(s * 0.2, e + r * 0.7), Vector2(s * 0.2, e + r * 0.42), Vector2(h, e)])
		"barrel":
			var a := PackedVector2Array()
			for i in 17:
				var t := PI * (1.0 - i / 16.0)
				a.append(Vector2(h * cos(t), e + r * sin(t)))
			return a
		_:
			return PackedVector2Array([Vector2(-h, e), Vector2(0, e + r), Vector2(h, e)])

static func frame(ridge: String, cx: float, cz: float) -> Transform3D:
	if ridge == "x":
		return Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(cx, 0, cz))
	return Transform3D(Basis(), Vector3(cx, 0, cz))

func mass(o: Dictionary) -> void:
	var F: Transform3D = frame(o.ridge, o.cx, o.cz)
	var top: PackedVector2Array = o.top
	var s: float = o.s
	var length: float = o.len
	var y0: float = o.get("y0", 0.0)
	var poly := PackedVector2Array([Vector2(-s / 2.0, y0)])
	poly.append_array(top)
	poly.append(Vector2(s / 2.0, y0))
	var wall: Array = o.wall
	m.prism("t:" + String(wall[0]), poly, length, F, "wall", float(wall[1]))
	var hull_pts: Array = []
	for p in poly:
		hull_pts.append(F * Vector3(p.x, p.y, -length / 2))
		hull_pts.append(F * Vector3(p.x, p.y, length / 2))
	sh.shadow_hull(hull_pts, SUN_OFF)
	if o.has("wains"):
		var w: Array = o.wains
		var wp := PackedVector2Array([Vector2(-s / 2 - 0.08, 0), Vector2(s / 2 + 0.08, 0), Vector2(s / 2 + 0.08, w[2]), Vector2(-s / 2 - 0.08, w[2])])
		m.prism("t:" + String(w[0]), wp, length + 0.16, F, "wall", float(w[1]))
	var oh: float = o.get("oh", 0.6)
	var th := 0.22
	var last := top.size() - 2
	var rmode := "roofX" if o.ridge == "x" else "roofZ"
	var roof: Array = o.roof
	var trim_key: String = o.get("trim_key", "c:" + String(o.trim))
	var fw: float = o.get("fw", 0.3)
	for i in top.size() - 1:
		var p := top[i]; var q := top[i + 1]
		var dx := q.x - p.x; var dy := q.y - p.y
		var L := sqrt(dx * dx + dy * dy); var ang := atan2(dy, dx)
		if absf(dx) < 1e-3:
			# monitor clerestory: a glazed band with black mullions
			m.box_xf(glass_key, F * Transform3D(Basis(), Vector3(p.x, (p.y + q.y) / 2, 0)), Vector3(0.14, L, length - 0.8))
			var z := -length / 2 + 1.0
			while z < length / 2:
				m.box_xf("c:#1b1b1b", F * Transform3D(Basis(), Vector3(p.x, (p.y + q.y) / 2, z)), Vector3(0.2, L, 0.12))
				z += 2.4
			continue
		var e0 := oh if i == 0 else 0.04
		var e1 := oh if i == last else 0.04
		var seg := F * Transform3D(Basis(Vector3(0, 0, 1), ang), Vector3(p.x + dx / 2, p.y + dy / 2, 0))
		m.box_xf("t:" + String(roof[0]), seg * Transform3D(Basis(), Vector3((e1 - e0) / 2, th / 2, 0)), Vector3(L + e0 + e1, th, length + 2 * oh), rmode, float(roof[1]))
		if fw > 0:
			for zz in o.get("gable_ends", [-1, 1]):
				var zc: float = float(zz) * (length / 2 + oh)
				m.box_xf(trim_key, seg * Transform3D(Basis(), Vector3((e1 - e0) / 2, th - fw / 2 + 0.02, zc)), Vector3(L + e0 + e1, fw, 0.16))
		if o.get("ribs", false):
			var z := -length / 2 + 1.2
			while z <= length / 2 - 1:
				m.box_xf("c:#26292c", seg * Transform3D(Basis(), Vector3(0, th + 0.08, z)), Vector3(L + 0.08, 0.16, 0.24))
				z += 3.3
	if o.get("ridge_cap", true):
		var pk := 0
		for i in top.size():
			if top[i].y > top[pk].y:
				pk = i
		m.box_xf(String(o.get("cap_key", trim_key)), F * Transform3D(Basis(), Vector3(top[pk].x, top[pk].y + th + 0.1, 0)), Vector3(0.5, 0.28, length + 2 * oh))
	if fw > 0 and o.get("eave_trim", true):
		for end in [0, 1]:
			var p := top[top.size() - 1] if end == 1 else top[0]
			var sx := 1.0 if end == 1 else -1.0
			m.box_xf(trim_key, F * Transform3D(Basis(), Vector3(p.x + sx * oh * 0.9, p.y - 0.1, 0)), Vector3(0.16, minf(fw, 0.4), length + 2 * oh))
	# concrete foundation plinth round the base
	if y0 == 0.0 and o.get("plinth", true):
		m.box_xf("c:#8a8780:0.9", F * Transform3D(Basis(), Vector3(0, 0.22, 0)), Vector3(s + 0.16, 0.44, length + 0.16))
	# gutters along both eaves + downspouts at the front corners
	if o.get("gutters", o.get("eave_trim", true)) and absf(top[0].y - top[top.size() - 1].y) < 0.01:
		var gk := "c:" + String(st.get("gutter", "#4c5257")) + ":0.45"
		var e: float = top[0].y
		for end in [0, 1]:
			if o.ridge == "x" and end == 0:
				continue                         # north eave faces away from the camera: no gutter bar on the roofline
			var sx := 1.0 if end == 1 else -1.0
			var gx: float = sx * (s / 2.0 + oh * 0.9 + 0.1)
			m.box_xf(gk, F * Transform3D(Basis(), Vector3(gx, e - 0.22, 0)), Vector3(0.18, 0.16, length + 2 * oh))
		var spots: Array = []
		if o.ridge == "x":
			for zz in [-1.0, 1.0]:
				spots.append(Vector2(s / 2.0 + 0.12, zz * (length / 2.0 - 0.3)))   # south side (+u = world south)
		else:
			for sx in [-1.0, 1.0]:
				spots.append(Vector2(sx * (s / 2.0 + 0.12), length / 2.0 - 0.3))  # front corners of a gable-front mass
		for sp in spots:
			var v: Vector2 = sp
			m.box_xf(gk, F * Transform3D(Basis(), Vector3(v.x, (e - 0.2) / 2.0, v.y)), Vector3(0.12, e - 0.2, 0.12))
			m.box_xf(gk, F * Transform3D(Basis(), Vector3(v.x + 0.08 * signf(v.x), 0.12, v.y)), Vector3(0.28, 0.1, 0.16))
	for p in top:
		max_h = maxf(max_h, p.y + 0.5)

# ── small helpers ───────────────────────────────────────────────────────────
func box(key: String, x: float, y: float, z: float, w: float, h: float, d: float, mode: String = "wall", tile: float = 3.0) -> void:
	m.box(key, Vector3(x, y, z), Vector3(w, h, d), mode, tile)

func grid(x: float, zf: float, b: float, w: float, h: float, cols: int, rows: int, col: String, bw: float = 0.14) -> void:
	var key := col if col.begins_with("c:") else "c:" + col
	var z := zf + 0.08
	for i in cols + 1:
		box(key, x - w / 2 + w * i / cols, b + h / 2, z, bw, h + bw, 0.1)
	for j in rows + 1:
		box(key, x, b + h * j / rows, z, w + bw, bw, 0.1)

func win(x: float, zf: float, b: float, w: float, h: float, cols: int, rows: int, col: String, bw: float = 0.14) -> void:
	box(glass_key, x, b + h / 2, zf + 0.03, w, h, 0.06)
	grid(x, zf, b, w, h, cols, rows, col, bw)
	if b < 0.3:
		return                                      # storefronts/doors: no sill
	# sill
	var sill := gold() if style_key == "deco" else "c:" + String(st.get("sill", "#d9d3c6")) + ":0.7"
	box(sill, x, b - 0.05, zf + 0.12, w + 0.3, 0.09, 0.22)
	# shutters on the smaller windows (rustic, pub)
	var sh_col: String = st.get("shutter", "")
	if sh_col != "" and w <= 2.0 and h <= 2.2:
		var sw := w * 0.48
		for s in [-1.0, 1.0]:
			var sx: float = x + s * (w / 2.0 + sw / 2.0 + 0.08)
			box("c:" + sh_col + ":0.6", sx, b + h / 2.0, zf + 0.07, sw, h + 0.1, 0.06)
			box("c:" + Color.html(sh_col).darkened(0.3).to_html(false).insert(0, "#") + ":0.6", sx, b + h / 2.0, zf + 0.105, 0.05, h * 0.8, 0.02)
			for yy in [b + h * 0.25, b + h * 0.75]:
				box("c:" + Color.html(sh_col).darkened(0.3).to_html(false).insert(0, "#") + ":0.6", sx, yy, zf + 0.105, sw * 0.8, 0.05, 0.02)
	# window boxes with flowers (pub, rustic, barrel)
	if st.get("flowers", false):
		box("c:#6b4a2e:0.8", x, b - 0.27, zf + 0.2, w + 0.1, 0.3, 0.32)
		var cols_f := ["#c23b4a", "#f2c14e", "#e9e2f2", "#d95d8c", "#4f8a2b"]
		var nf := int(w / 0.16)
		for i in nf:
			var fx := x - w / 2.0 + (i + 0.5) * w / nf
			var fc: String = cols_f[(i * 7 + int(x * 3.0)) % cols_f.size()]
			box("c:#3f7a2a:0.9", fx, b - 0.06, zf + 0.22, 0.14, 0.14, 0.2)
			if i % 2 == 0:
				box("c:" + fc + ":0.8", fx, b + 0.04, zf + 0.25, 0.1, 0.1, 0.1)

func lamp(x: float, y: float, z: float) -> void:
	box("c:#1a1a1a", x, y, z + 0.18, 0.28, 0.4, 0.3)
	if night:
		box("bulb", x, y - 0.25, z + 0.2, 0.2, 0.08, 0.2)
		_omni(Vector3(x, y - 0.4, z + 0.7), 1.2, 5.0)

func gold() -> String:
	return "c:" + ExteriorStyles.GOLD + ":0.35"

func label(text: String, color: String, center: Vector3, w: float, h: float, basis: Basis = Basis()) -> void:
	var lb := Label3D.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(st.fonts)
	lb.font = f
	lb.text = text
	lb.font_size = 128
	lb.outline_size = 0
	lb.modulate = Color.html(color)
	lb.double_sided = true
	lb.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	lb.shaded = night               # at night only what the lamps light shows up
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 128).x
	var th := 128.0 * 1.15
	lb.pixel_size = minf(w / maxf(tw, 1.0), h / th)
	lb.transform = Transform3D(basis, center)
	root.add_child(lb)

func sign_board(x: float, y: float, z: float, w: float, h: float, text: String, fg: String, bg: String = "", d: float = 0.12) -> void:
	if bg != "":
		box("c:" + bg + ":0.6", x, y + h / 2, z + d / 2, w, h, d)
	label(text, fg, Vector3(x, y + h / 2, z + d + 0.03), w * 0.92, h * 0.8)

# ── doors ───────────────────────────────────────────────────────────────────
func door(kind: String, x: float, z: float, w: float, h: float, gap: float = 0.0) -> void:
	var parts := kind.split(":", true, 1)
	var k := parts[0]
	var arg := parts[1] if parts.size() > 1 else ""
	if k == "roll":
		box("c:#1d1d1d", x, h / 2 + 0.05, z + 0.04, w + 0.4, h + 0.3, 0.08)
		box("t:slats" + (":" + arg if arg != "" else ""), x, h / 2, z + 0.1, w, h, 0.06, "wall", 1.5)
		return
	if k == "barnX":
		var tc := "c:" + String(ExteriorStyles.STYLES.rustic.trim)
		for s in [-1.0, 1.0]:
			var dx: float = x + s * (w / 4 + gap / 2)
			box("t:barnwood", dx, h / 2, z + 0.12, w / 2, h, 0.14, "wall", 3.2)
			box(tc, dx, h - 0.12, z + 0.22, w / 2, 0.22, 0.06); box(tc, dx, 0.12, z + 0.22, w / 2, 0.22, 0.06)
			box(tc, dx - w / 4 + 0.11, h / 2, z + 0.22, 0.22, h, 0.06); box(tc, dx + w / 4 - 0.11, h / 2, z + 0.22, 0.22, h, 0.06)
			m.bar(tc, Vector3(dx - w / 4 + 0.2, 0.2, z + 0.23), Vector3(dx + w / 4 - 0.2, h - 0.2, z + 0.23), 0.2, 0.06)
			m.bar(tc, Vector3(dx - w / 4 + 0.2, h - 0.2, z + 0.23), Vector3(dx + w / 4 - 0.2, 0.2, z + 0.23), 0.2, 0.06)
		box("c:#222222", x, h + 0.15, z + 0.12, w + gap + 0.6, 0.16, 0.12)
		return
	if k == "deco":
		var em := "c:#1f6a50:0.3"
		box("c:#121212", x, (h + w / 2) / 2, z + 0.04, w + 0.6, h + w / 2 + 0.3, 0.08)
		for s in [-1.0, 1.0]:
			var dx: float = x + s * w / 4
			box(em, dx, h / 2, z + 0.12, w / 2 - 0.08, h, 0.1)
			box(gold(), dx, h - 0.1, z + 0.19, w / 2 - 0.08, 0.12, 0.03); box(gold(), dx, 0.1, z + 0.19, w / 2 - 0.08, 0.12, 0.03)
			box(gold(), dx, h * 0.55, z + 0.19, w / 2 - 0.08, 0.1, 0.03)
			box(gold(), dx - s * (w / 4 - 0.1), h / 2, z + 0.19, 0.1, h, 0.03); box(gold(), dx + s * (w / 4 - 0.12), h / 2, z + 0.19, 0.1, h, 0.03)
			box(glass_key, dx, h * 0.78, z + 0.17, w / 2 - 0.6, h * 0.32, 0.04)
			box(gold(), x + s * 0.16, h * 0.5, z + 0.2, 0.08, 0.5, 0.06)
		m.disc(glass_key, Vector3(x, h + 0.02, z + 0.09), w / 2 - 0.05, 0.0, PI)
		for a in range(15, 166, 30):
			var r := deg_to_rad(a)
			m.bar(gold(), Vector3(x, h + 0.02, z + 0.13), Vector3(x + cos(r) * (w / 2 - 0.1), h + 0.02 + sin(r) * (w / 2 - 0.1), z + 0.13), 0.06, 0.04)
		m.ring(gold(), Vector3(x, h + 0.02, z + 0.14), w / 2 - 0.08, w / 2 + 0.06, 0.0, PI)
		return
	if k == "pair":
		box("c:#1d1d1d", x, h / 2 + 0.05, z + 0.04, w + 0.3, h + 0.2, 0.08)
		var dark := Color.html(arg).darkened(0.2).to_html(false)
		for s in [-1.0, 1.0]:
			var dx: float = x + s * w / 4
			box("c:" + arg + ":0.5", dx, h / 2, z + 0.11, w / 2 - 0.05, h, 0.1)
			box(glass_key, dx, h * 0.72, z + 0.17, w / 2 - 0.5, h * 0.32, 0.03)
			box("c:#" + dark + ":0.5", dx, h * 0.28, z + 0.17, w / 2 - 0.5, h * 0.32, 0.03)
			box("c:#c9a14a:0.3", x + s * 0.14, h * 0.5, z + 0.18, 0.07, 0.45, 0.05)
		return
	# plain coloured door
	box("c:#1d1d1d", x, h / 2 + 0.05, z + 0.04, w + 0.3, h + 0.2, 0.08)
	box("c:" + kind + ":0.5", x, h / 2, z + 0.11, w, h, 0.1)
	box(glass_key, x, h * 0.72, z + 0.17, w * 0.6, h * 0.32, 0.03)
	box("c:#111111", x, h / 2, z + 0.17, 0.04, h, 0.04)

func loading_dock(kind: String, x: float, zf: float, wall_h: float) -> void:
	if kind == "deco":
		var dh := 1.1; var w := 3.8; var h := minf(3.6, wall_h - dh - 0.7)
		box("t:concrete", x, dh / 2, zf + 0.6, w + 1.6, dh, 1.2, "wall", 4.0)
		box("c:#2a2a2a", x, dh + 0.03, zf + 0.6, w + 1.6, 0.06, 1.2)
		for s in [-1.0, 1.0]:
			box("c:#111111", x + s * (w / 2 - 0.3), 0.6, zf + 1.25, 0.5, 0.55, 0.16)
		for i in 4:
			box("t:concrete", x + w / 2 + 1.3, 0.14 + i * 0.27, zf + 1.5 - i * 0.3, 0.9, 0.28, 0.3, "wall", 4.0)
		box("c:#141414", x, dh + h / 2, zf + 0.04, w + 0.7, h + 0.5, 0.08)
		box("t:decoSteel", x, dh + h / 2, zf + 0.1, w, h, 0.06, "wall", 3.0)
		box(gold(), x, dh + h + 0.12, zf + 0.16, w + 0.5, 0.14, 0.06)
		box(gold(), x - w / 2 - 0.18, dh + h / 2, zf + 0.16, 0.14, h + 0.3, 0.06); box(gold(), x + w / 2 + 0.18, dh + h / 2, zf + 0.16, 0.14, h + 0.3, 0.06)
		var cy := dh + h + 0.55
		for i in 3:
			var ww := w + 1.6 - i * 0.8; var dd := 0.55 - i * 0.15
			box("c:#141414", x, cy + i * 0.2, zf + dd / 2, ww, 0.18, dd)
			box(gold(), x, cy + i * 0.2, zf + dd + 0.01, ww, 0.05, 0.03)
		label("DOCK", "#e0bd5c", Vector3(x, dh + h + 0.36, zf + 0.22), 2.0, 0.32)
		lamp(x - w / 2 - 0.9, dh + h - 0.3, zf); lamp(x + w / 2 + 0.9, dh + h - 0.3, zf)
		_collide_local(x - (w + 1.6) / 2, zf, x + w / 2 + 1.75, zf + 1.6)
		return
	# modern: big drive-in full-view glass door in a signal-blue surround
	var w2 := 5.2; var h2 := minf(3.9, wall_h - 0.55)
	var acc := "c:" + String(st.get("accent", "#2f6fae")) + ":0.45"
	box(acc, x, h2 / 2 + 0.15, zf + 0.06, w2 + 0.9, h2 + 0.45, 0.12)
	box("c:#b9c7cf:0.2", x, h2 / 2, zf + 0.13, w2, h2, 0.06)
	grid(x, zf + 0.08, 0.0, w2, h2, 4, 5, "#1f2326", 0.12)
	box("c:#f1f1ee:0.6", x, minf(h2 + 0.6, wall_h - 0.1), zf + 0.4, w2 + 3, 0.14, 0.8)
	for s in [-1.0, 1.0]:
		box("c:#e3b52b:0.5", x + s * (w2 / 2 + 0.75), 0.5, zf + 0.25, 0.22, 1.0, 0.22)

func prod_door(x: float, zf: float, wall_h: float) -> void:
	var p: String = st.prod
	if p == "dock_deco": loading_dock("deco", x, zf, wall_h)
	elif p == "dock_modern": loading_dock("modern", x, zf, wall_h)
	elif p == "barnX": door("barnX", x, zf, 4.4, minf(4.2, wall_h - 0.6))
	else: door(p, x, zf, 3.2, minf(4.2, wall_h - 0.6))

func enter_door(x: float, zf: float, wall_h: float) -> void:
	if st.enter == "deco":
		door("deco", x, zf, 2.0, minf(3.0, wall_h - 1.4))
	else:
		door(st.enter, x, zf, 1.9, minf(3.1, wall_h - 0.6))
	lamp(x, minf(3.8, wall_h - 0.2), zf)
	if night:
		_omni(Vector3(x, 1.6, zf + 1.4), 1.6, 6.0)

func _collide_local(x0: float, z0: float, x1: float, z1: float) -> void:
	collisions.append(Rect2(base.position.x + x0 * PXM, base.position.y + z0 * PXM, (x1 - x0) * PXM, (z1 - z0) * PXM))
	_grow(x0, z1); _grow(x1, z1)

# ── the core barn + taproom front ───────────────────────────────────────────
var _tx0: float; var _tx1: float; var _tcx: float; var _zf: float

func south_z(col: int) -> float:
	# the building's south edge in this column: the core, pushed out by any squares in front of it
	var r := core_r1
	while is_bld(Vector2i(col, r + 1)):
		r += 1
	return lz((r + 1) * 100.0)

func _build_core() -> void:
	var e: float = st.e; var r: float = st.r
	var top := profile(st.roof, BD, e, r)
	var trim_key := gold() if style_key == "deco" else "c:" + String(st.trim)
	var core := {"cx": BW / 2, "cz": BD / 2, "s": BD, "len": BW, "ridge": "x", "top": top, "wall": st.wall,
		"roof": st.roof_tex, "trim": st.trim, "trim_key": trim_key, "fw": st.fw, "ribs": st.get("ribs", false)}
	if st.has("wains"): core["wains"] = st.wains
	mass(core)
	# taproom cross-gable, aligned to the grid (cols 15..21 of the outside grid)
	_tx0 = lx(1500.0); _tx1 = lx(2200.0); _tcx = (_tx0 + _tx1) / 2.0
	var tspan := _tx1 - _tx0
	var front := BD
	for col in range(15, 22):
		front = maxf(front, south_z(col))
	_zf = front + TPROJ
	var ctype: String = st.get("cross_roof", st.roof)
	var rc := r * tspan / BD * 1.15
	var ctop := profile(ctype, tspan, e, rc)
	var cz0 := 7.5
	var cross := {"cx": _tcx, "cz": (cz0 + _zf) / 2, "s": tspan, "len": _zf - cz0, "ridge": "z", "top": ctop, "wall": st.wall,
		"roof": st.roof_tex, "trim": st.trim, "trim_key": trim_key, "fw": st.fw, "ribs": st.get("ribs", false), "gable_ends": [1]}
	if st.has("wains"): cross["wains"] = st.wains
	mass(cross)
	_collide_local(_tx0, front, _tx1, _zf)
	if night:   # warm light spilling out of the taproom glass onto the sidewalk
		_omni(Vector3(_tcx, 1.8, _zf + 1.6), 2.2, 9.0)
	call("_facade_" + style_key, _zf, e, rc)
	# cupolas
	if st.get("cupola", false):
		var ry := e + r
		for x in [9.0, _tcx]:
			box("c:" + String(st.trim), x, ry + 0.7, BD / 2, 1.9, 1.6, 1.9)
			for k in 3:
				box("c:#777777", x, ry + 0.35 + k * 0.35, BD / 2 + 0.96, 1.5, 0.1, 0.04)
			m.cone("c:#3b3c3e", Vector3(x, ry + 1.5, BD / 2), 1.6, 1.5)
			box("c:#222222", x, ry + 3.6, BD / 2, 0.06, 1.6, 0.06)
			box("c:#222222", x, ry + 3.9, BD / 2, 0.9, 0.25, 0.04)
		max_h = maxf(max_h, e + r + 4.5)
	_roof_name(top)
	_core_details(top)

## Height (m) of the roof over one building square: its highest edge, so a deck clears the slope.
func roof_over(c: Vector2i) -> float:
	if squares.has(c):
		var hd := square_heights(c, squares[c])
		return float(hd.hf) if hd.masonry else float(hd.hi)
	var top := profile(st.roof, BD, st.e, st.r)
	var best: float = st.e
	for k in 5:
		var u := clampf(cell_z0(c) + C * k / 4.0 - BD / 2, top[0].x, top[top.size() - 1].x)
		for i in top.size() - 1:
			if u >= top[i].x and u <= top[i + 1].x and top[i + 1].x > top[i].x:
				best = maxf(best, lerpf(top[i].y, top[i + 1].y, (u - top[i].x) / (top[i + 1].x - top[i].x)))
	return best

func _roof_name(top: PackedVector2Array) -> void:
	var best := -1; var best_dx := 0.0
	for i in top.size() - 1:
		var p := top[i]; var q := top[i + 1]
		if q.x > 0 and q.y < p.y and q.x - p.x > best_dx:
			best = i; best_dx = q.x - p.x
	var p: Vector2; var q: Vector2
	if st.roof == "barrel":
		var h := BD / 2
		p = Vector2(h * cos(1.15), st.e + st.r * sin(1.15)); q = Vector2(h * cos(0.45), st.e + st.r * sin(0.45))
	elif best >= 0:
		p = top[best]; q = top[best + 1]
	else:
		return
	var ang := atan2(q.y - p.y, q.x - p.x)
	var n := Vector2(-sin(ang), cos(ang))
	var off := 0.75 if st.roof == "barrel" else 0.3
	var mid := (p + q) / 2 + n * off
	var slen := p.distance_to(q)
	# local frame of the slope (core ridge runs along x; profile u maps to world z)
	var up_slope := Vector3(0, p.y - q.y, p.x - q.x).normalized()   # towards the ridge
	var normal := Vector3(1, 0, 0).cross(up_slope).normalized()
	var b := Basis(Vector3(1, 0, 0), up_slope, normal)
	label(name_text.to_upper(), st.letter, Vector3(10.25, mid.y, BD / 2 + mid.x), 17.0, slen * 0.6, b)

# ── per-style taproom fronts ────────────────────────────────────────────────
func _facade_rustic(zf: float, e: float, _rc: float) -> void:
	var t: String = st.trim
	win(_tcx, zf, 0.0, 4.4, 3.4, 2, 3, t, 0.16)
	door("barnX", _tcx, zf, 6.0, 3.9, 4.6)
	sign_board(_tcx, 4.3, zf, 7.2, 0.95, name_text, "#2b2b2b", t)
	win(_tcx, zf, e + 0.5, 1.6, 1.6, 2, 2, t, 0.14)
	lamp(_tcx, e + 2.5, zf); lamp(_tcx - 5.4, 3.2, zf); lamp(_tcx + 5.4, 3.2, zf)

func _facade_industrial(zf: float, e: float, _rc: float) -> void:
	box("c:#141414", _tcx, 2.25, zf + 0.04, 5.6, 4.5, 0.08)
	win(_tcx, zf, 0.0, 5.0, 4.2, 4, 5, "#1b1b1b", 0.12)
	box("c:#1d1d1d:0.5", _tcx, 4.95, zf + 0.2, 8.0, 0.7, 0.4)
	label(name_text.to_upper(), "#e3e6e8", Vector3(_tcx, 4.95, zf + 0.42), 7.2, 0.5)
	win(_tcx, zf, e + 0.6, 4.6, 1.1, 4, 1, "#1b1b1b", 0.1)
	lamp(_tcx - 4.6, 3.4, zf); lamp(_tcx + 4.6, 3.4, zf)

func _facade_pub(zf: float, e: float, _rc: float) -> void:
	var gr := "#1f4a37"
	m.ring("c:#b3ac9f", Vector3(_tcx, 2.8, zf + 0.06), 1.3, 1.75, 0.0, PI)
	box("c:" + gr + ":0.5", _tcx, 1.4, zf + 0.08, 2.6, 2.8, 0.14)
	box("c:#123023", _tcx, 1.4, zf + 0.17, 0.06, 2.8, 0.02)
	m.disc(glass_key, Vector3(_tcx, 2.8, zf + 0.07), 1.3, 0.0, PI)
	box("c:#c9a14a:0.3", _tcx - 0.25, 1.3, zf + 0.18, 0.12, 0.12, 0.06); box("c:#c9a14a:0.3", _tcx + 0.25, 1.3, zf + 0.18, 0.12, 0.12, 0.06)
	win(_tcx - 4.2, zf, 0.6, 1.5, 1.8, 2, 3, gr, 0.14); win(_tcx + 4.2, zf, 0.6, 1.5, 1.8, 2, 3, gr, 0.14)
	sign_board(_tcx, 4.4, zf, 6.0, 0.9, name_text, "#e8c96a", gr)
	win(_tcx - 1.6, zf, e + 0.4, 1.2, 1.5, 2, 2, "#e8dfc9", 0.12); win(_tcx + 1.6, zf, e + 0.4, 1.2, 1.5, 2, 2, "#e8dfc9", 0.12)
	lamp(_tcx - 2.1, 2.9, zf); lamp(_tcx + 2.1, 2.9, zf)

func _facade_modern(zf: float, e: float, rc: float) -> void:
	var s := _tx1 - _tx0
	var a0 := -s / 2 + 0.7; var a1 := s / 2 - 0.7; var apex := e + rc - 1.1
	var fr := "c:" + String(st.frame) + ":0.5"
	var gp := PackedVector2Array([Vector2(a0, 0), Vector2(a0, e - 0.25), Vector2(0, apex), Vector2(a1, e - 0.25), Vector2(a1, 0)])
	m.prism(glass_key, gp, 0.06, Transform3D(Basis(), Vector3(_tcx, 0, zf + 0.04)))
	for k in 5:
		var a := a0 + (a1 - a0) * k / 4.0
		var t := absf(a) / a1
		var h := e - 0.25 if k == 0 or k == 4 else minf(e - 0.25 + (apex - (e - 0.25)) * (1 - t), apex)
		box(fr, _tcx + a, h / 2, zf + 0.1, 0.16, h, 0.12)
	for b in [2.8, e - 0.25]:
		box(fr, _tcx, b, zf + 0.1, a1 - a0, 0.15, 0.12)
	m.bar(fr, Vector3(_tcx + a0, e - 0.25, zf + 0.1), Vector3(_tcx, apex, zf + 0.1), 0.2, 0.12)
	m.bar(fr, Vector3(_tcx + a1, e - 0.25, zf + 0.1), Vector3(_tcx, apex, zf + 0.1), 0.2, 0.12)
	box("c:" + String(st.accent) + ":0.4", _tcx - 1.3, 1.4, zf + 0.13, 1.5, 2.8, 0.06)
	box("c:#e8e8e8", _tcx - 1.85, 1.4, zf + 0.18, 0.06, 0.7, 0.05)
	lamp(_tcx - s / 2 + 0.3, 3.0, zf); lamp(_tcx + s / 2 - 0.3, 3.0, zf)
	sign_board(_tcx, e + 0.6, zf + 0.1, 5.0, 0.7, name_text, "#ffffff", String(st.accent))

func _facade_deco(zf: float, e: float, _rc: float) -> void:
	var blk := "c:#151515:0.45"
	win(_tcx, zf, 0.0, 5.2, 7.2, 4, 6, "#151515", 0.12)
	win(_tcx - 4.9, zf, 0.6, 1.3, 3.6, 2, 4, "#151515", 0.1); win(_tcx + 4.9, zf, 0.6, 1.3, 3.6, 2, 4, "#151515", 0.1)
	# big emerald-lacquer sliding barn doors with gold border + double X, on a black track
	var w := 6.5; var h := 6.1; var z := zf + 0.18
	for s in [-1.0, 1.0]:
		var dx: float = _tcx + s * w / 4; var lw := w / 2 - 0.06
		box("c:#155440:0.3", dx, h / 2, z, lw, h, 0.14)
		box(gold(), dx, h - 0.09, z + 0.09, lw, 0.16, 0.04); box(gold(), dx, 0.09, z + 0.09, lw, 0.16, 0.04); box(gold(), dx, h / 2, z + 0.09, lw, 0.12, 0.04)
		box(gold(), dx - lw / 2 + 0.08, h / 2, z + 0.09, 0.16, h, 0.04); box(gold(), dx + lw / 2 - 0.08, h / 2, z + 0.09, 0.16, h, 0.04)
		for half in [0.0, 1.0]:
			var y0: float = half * h / 2
			m.bar(gold(), Vector3(dx - lw / 2 + 0.15, y0 + 0.15, z + 0.1), Vector3(dx + lw / 2 - 0.15, y0 + h / 2 - 0.15, z + 0.1), 0.1, 0.04)
			m.bar(gold(), Vector3(dx - lw / 2 + 0.15, y0 + h / 2 - 0.15, z + 0.1), Vector3(dx + lw / 2 - 0.15, y0 + 0.15, z + 0.1), 0.1, 0.04)
		box(gold(), _tcx + s * 0.22, h * 0.45, z + 0.13, 0.08, 0.7, 0.06)
	box("c:#111111", _tcx, h + 0.22, z + 0.04, w + 1.2, 0.18, 0.12)
	# shallow portico: black posts with gold caps, beam with the name, sunburst pediment
	var pz := zf + 0.85
	for a in [-3.6, 3.6]:
		box(blk, _tcx + a, 3.3, pz, 0.42, 6.6, 0.42)
		box(gold(), _tcx + a, 6.62, pz, 0.62, 0.18, 0.62); box(gold(), _tcx + a, 0.1, pz, 0.62, 0.2, 0.62)
	box(blk, _tcx, 6.95, zf + 0.55, 8.2, 0.55, 1.1)
	box(gold(), _tcx, 6.7, zf + 1.11, 8.2, 0.06, 0.04)
	label(name_text, "#e0bd5c", Vector3(_tcx, 6.97, zf + 1.13), 6.2, 0.42)
	mass({"cx": _tcx, "cz": zf + 0.55, "s": 8.4, "len": 1.1, "ridge": "z", "y0": 7.22, "top": profile("gable", 8.4, 7.22, 2.3),
		"wall": ["bbBlack", 3.2], "roof": ["seam:#181818", 4.0], "trim": ExteriorStyles.GOLD, "trim_key": gold(), "fw": 0.18,
		"oh": 0.3, "eave_trim": false})
	_sunburst(Vector3(_tcx, 8.125, zf + 1.14))
	lamp(_tcx - 3.6, 4.6, pz + 0.1); lamp(_tcx + 3.6, 4.6, pz + 0.1)
	_collide_local(_tcx - 4.1, zf, _tcx + 4.1, zf + 1.2)

func _sunburst(center: Vector3) -> void:
	var img := Image.create(512, 160, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var g := Color.html("#d6b24e")
	for a in range(190, 351, 10):
		var r := deg_to_rad(a)
		for k in 150:
			var px := 256 + cos(r) * k; var py := 158 + sin(r) * k
			img.fill_rect(Rect2i(int(px) - 2, int(py) - 2, 5, 5).intersection(Rect2i(0, 0, 512, 160)), g)
	for yy in range(116, 160):
		var dy := 160 - yy
		var hw := int(sqrt(maxf(0.0, 44.0 * 44.0 - dy * dy)))
		img.fill_rect(Rect2i(256 - hw, yy, hw * 2, 1), g)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var q := QuadMesh.new()
	q.size = Vector2(6.4, 1.65)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = mat
	mi.position = center
	root.add_child(mi)

func _facade_barrel(zf: float, e: float, _rc: float) -> void:
	var bl := "c:#d9b77e:0.7"; var hoop := "c:#33373b:0.35"
	for y in [1.3, 4.2]:
		box(hoop, _tcx, y, zf + 0.03, _tx1 - _tx0, 0.3, 0.06)
	win(_tcx, zf, 0.0, 5.6, 4.8, 3, 3, "#d9b77e", 0.14)
	for a in [-3.2, 3.2]:
		box(bl, _tcx + a, 2.8, zf + 0.6, 0.42, 5.6, 0.42)
	box(bl, _tcx, 5.85, zf + 0.45, 7.6, 0.6, 1.0)
	label(name_text, "#3a2414", Vector3(_tcx, 5.85, zf + 0.97), 6.4, 0.42)
	var cy := e + 2.1
	m.disc(glass_key, Vector3(_tcx, cy, zf + 0.04), 1.25)
	for d in [-0.6, 0.0, 0.6]:
		box(bl, _tcx, cy + d, zf + 0.09, 2 * sqrt(1.25 * 1.25 - d * d), 0.12, 0.08)
	m.ring(hoop, Vector3(_tcx, cy, zf + 0.1), 1.18, 1.42)
	lamp(_tcx - 5.6, 3.0, zf); lamp(_tcx + 5.6, 3.0, zf)

# ── expansion squares ───────────────────────────────────────────────────────
## Direction away from the core ("W","E","N","S") and distance in squares.
func _square_dir(c: Vector2i) -> Array:
	var dxw := core_c0 - c.x; var dxe := c.x - core_c1
	var dzn := core_r0 - c.y; var dzs := c.y - core_r1
	var dx := maxi(dxw, dxe); var dz := maxi(dzn, dzs)
	if dx >= dz and dx > 0:
		return ["W" if dxw > 0 else "E", dx]
	return ["N" if dzn > 0 else "S", maxi(dz, 1)]

func square_heights(c: Vector2i, wall_type: String) -> Dictionary:
	var dd := _square_dir(c)
	var dir: String = dd[0]; var d: int = dd[1]
	var e: float = st.e
	var h0 := maxf(e - 0.2, 4.8) if dir == "S" else minf(e - 0.5, 5.2)
	var masonry := wall_type == "stone" or wall_type == "cinderblock"
	var hi := maxf(2.8, h0 - (d - 1) * 0.3)
	var lo := maxf(2.6, hi - 0.3)
	var hf := h0 if dir == "S" else minf(h0, 4.4)
	return {"dir": dir, "hi": hi, "lo": lo, "masonry": masonry, "hf": hf}

func _h_at(hd: Dictionary, x0: float, z0: float, x: float, z: float) -> float:
	if hd.masonry:
		return hd.hf
	var t := 0.0
	match hd.dir:
		"W": t = (x0 + C - x) / C
		"E": t = (x - x0) / C
		"N": t = (z0 + C - z) / C
		"S": t = (z - z0) / C
	return lerpf(hd.hi, hd.lo, clampf(t, 0.0, 1.0))

## A square whose walls haven't been picked: full-height plain white walls, no roof.
func _build_blank_square(c: Vector2i) -> void:
	var x0 := cell_x0(c); var z0 := cell_z0(c); var x1 := x0 + C; var z1 := z0 + C
	var hd := square_heights(c, ExpansionDefs.BLANK)
	_grow(x0, z0, hd.hi); _grow(x1, z1)
	var fl: Color = open_floors.get(c, ExpansionDefs.BLANK_COLOR)
	m.quad("c:#" + fl.to_html(false) + ":0.9", Vector3(x0, 0.05, z0), Vector3(x1, 0.05, z0), Vector3(x1, 0.05, z1), Vector3(x0, 0.05, z1), Vector3.UP, "wall", 1.0)
	var key := "c:#" + ExpansionDefs.BLANK_COLOR.to_html(false) + ":0.9"
	var corners := [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]
	for i in 4:
		var out: Vector2i = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)][i]
		if not is_bld(c + out):
			var a: Vector2 = corners[i]; var b: Vector2 = corners[(i + 1) % 4]
			m.wall_panel(key, a, b, _h_at(hd, x0, z0, a.x, a.y), _h_at(hd, x0, z0, b.x, b.y), 0.2, Vector2(out), 1.0)

func _build_square(c: Vector2i, wall_type: String) -> void:
	if wall_type == ExpansionDefs.BLANK:
		_build_blank_square(c)
		return
	var tex: Array = st.walls.get(wall_type, st.walls.wood)
	var wkey := "t:" + String(tex[0]); var wtile := float(tex[1])
	var hd := square_heights(c, wall_type)
	var x0 := cell_x0(c); var z0 := cell_z0(c); var x1 := x0 + C; var z1 := z0 + C
	_grow(x0, z0); _grow(x1, z1)
	var sq_h: float = (float(hd.hf) + 0.7) if hd.masonry else float(hd.hi) + 0.2
	var sq_pts: Array = []
	for px in [x0, x1]:
		for pz in [z0, z1]:
			sq_pts.append(Vector3(px, 0.0, pz)); sq_pts.append(Vector3(px, sq_h, pz))
	sh.shadow_hull(sq_pts, SUN_OFF)
	var corners := [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]
	# perimeter walls (edges whose neighbour isn't building)
	var edges := [[Vector2i(0, -1), 0, 1, Vector2(0, -1)], [Vector2i(1, 0), 1, 2, Vector2(1, 0)], [Vector2i(0, 1), 3, 2, Vector2(0, 1)], [Vector2i(-1, 0), 0, 3, Vector2(-1, 0)]]
	var para := 0.7 if hd.masonry else 0.0
	for ed in edges:
		if is_bld(c + (ed[0] as Vector2i)):
			continue
		var a: Vector2 = corners[ed[1]]; var b: Vector2 = corners[ed[2]]
		var ha := _h_at(hd, x0, z0, a.x, a.y) + para; var hb := _h_at(hd, x0, z0, b.x, b.y) + para
		m.wall_panel(wkey, a, b, ha, hb, 0.2, ed[3], wtile)
		if hd.masonry:
			var cap := "c:#a39d90" if wall_type == "stone" else "c:#7f7d78"
			var o: Vector2 = ed[3]
			var mid := (a + b) / 2 - o * 0.1
			var along := (b - a)
			box(cap, mid.x, ha + 0.04, mid.y, absf(along.x) + 0.24, 0.08, absf(along.y) + 0.24)
		# a slim post at each square boundary so the 1.8 m squares read
		if (ed[3] as Vector2).y >= 0:
			box("c:#2a2a2a:0.7", a.x, ha / 2, a.y + (ed[3] as Vector2).y * 0.05, 0.12, ha, 0.12)
		# concrete plinth along the outside wall
		var po: Vector2 = ed[3]
		var pm := (a + b) / 2.0 + po * 0.04
		box("c:#8a8780:0.9", pm.x, 0.2, pm.y, absf(b.x - a.x) + 0.12, 0.4, absf(b.y - a.y) + 0.12)
	if hd.masonry:
		m.quad("t:gravel", Vector3(x0, hd.hf + 0.02, z0), Vector3(x1, hd.hf + 0.02, z0), Vector3(x1, hd.hf + 0.02, z1), Vector3(x0, hd.hf + 0.02, z1), Vector3.UP, "wall", 4.0)
		if (c.x + c.y) % 3 == 0:
			box("c:#7d848a:0.5", x0 + C * 0.5, hd.hf + 0.5, z0 + C * 0.5, 1.0, 0.9, 1.0)
		max_h = maxf(max_h, hd.hf + 1.5)
	else:
		# shed roof slab, overhanging only where the square is on the outside
		var oh := 0.35; var th := 0.2
		var ex0 := x0 - (oh if not is_bld(c + Vector2i(-1, 0)) else 0.0)
		var ex1 := x1 + (oh if not is_bld(c + Vector2i(1, 0)) else 0.0)
		var ez0 := z0 - (oh if not is_bld(c + Vector2i(0, -1)) else 0.0)
		var ez1 := z1 + (oh if not is_bld(c + Vector2i(0, 1)) else 0.0)
		var rt: Array = tex if wall_type == "steel" else st.add_roof
		var rkey := "t:" + String(rt[0]); var rtile := float(rt[1])
		var mode := "roofX" if hd.dir == "N" or hd.dir == "S" else "roofZ"
		var pts := [Vector2(ex0, ez0), Vector2(ex1, ez0), Vector2(ex1, ez1), Vector2(ex0, ez1)]
		var tops: Array[Vector3] = []; var bots: Array[Vector3] = []
		for p in pts:
			var h := _h_at(hd, x0, z0, p.x, p.y) + th
			tops.append(Vector3(p.x, h, p.y)); bots.append(Vector3(p.x, h - th, p.y))
		m.quad(rkey, tops[0], tops[1], tops[2], tops[3], Vector3.UP, mode, rtile)
		m.quad(rkey, bots[0], bots[1], bots[2], bots[3], Vector3.DOWN, mode, rtile)
		for i in 4:
			var j := (i + 1) % 4
			m.quad("c:#2a2a2a", bots[i], bots[j], tops[j], tops[i], Vector3.UP, "wall", 1.0)
		max_h = maxf(max_h, hd.hi + 0.5)

# ── south facade: ENTER, dock, windows, man door (core or the squares in front) ─
func _build_south_facade() -> void:
	var e: float = st.e
	# wall height of whatever forms the south face in a column
	var face_h := func(col: int) -> float:
		var zf := south_z(col)
		if absf(zf - BD) < 0.01:
			return e
		var c := Vector2i(col, int(round((base.position.y + zf * PXM) / 100.0)) - 1)
		if squares.get(c, "") == ExpansionDefs.BLANK:
			return 0.0             # nothing to hang a window on
		var hd := square_heights(c, String(squares.get(c, "wood")))
		return hd.hf if hd.masonry else hd.lo
	var door_x := lx(1100.0)
	var door_col := 11
	var dock_x := 5.2
	var dock_col := int(floor((base.position.x + dock_x * PXM) / 100.0))
	enter_door(door_x, south_z(door_col), maxf(face_h.call(door_col), 3.7))   # the way in stands even before the walls do
	prod_door(dock_x, south_z(dock_col), maxf(face_h.call(dock_col), 3.7))
	var skip := [dock_col - 1, dock_col, dock_col + 1, door_col]
	for col in range(core_c0, 15):
		if col in skip:
			continue
		var zf := south_z(col)
		var h: float = face_h.call(col)
		var cx := lx(col * 100.0 + 50.0)
		if absf(zf - BD) < 0.01:
			if col == 8 or col == 13:
				win(cx, zf, 2.0, 1.8, minf(1.8, e - 2.6), 2, 2, st.frame, 0.12)
		elif h <= 0.0:
			continue
		elif col == 9:
			door(st.enter if st.enter != "deco" else "#1f6a50", cx, zf, 1.0, minf(2.2, h - 0.6))
			lamp(cx, minf(2.7, h - 0.2), zf)
		elif col % 2 == 0:
			win(cx, zf, 1.1, 1.3, minf(1.9, h - 1.9), 1, 2, st.frame, 0.12)
	_front_planting(dock_x, dock_col)

# ── farm outbuildings: malt house + hop pelletizer ──────────────────────────
## Builds a small farm building on `p_rect` (world px footprint) in the brewery's
## style. Local metres: x east from the rect's left edge, z south from its top.
##   malt_house : gabled hall + square malt kiln tower (pyramid roof, louvred vent)
##   pelletizer : hop barn + round oast tower (cone roof, white cowl)
## Identity options (malt vs hops at a glance), each on/off:
##   roof  : big "MALT"/"HOPS" + icon painted on the south roof slope
##   color : barley-gold / hop-green doors, plaque and a coloured awning
##   props : malt = grain sacks + grain elevator leg; hops = bines up the wall,
##           hop bales, pellet packs
##   blade : hanging sign with the icon, jutting out by the door
##   smoke : puffs from the kiln vent / oast cowl (a static stand-in for "running")
var idf: Dictionary = {}
var _hop_kind := false
var _hall_e := 3.6
var _hall_r := 2.0
var _hall_x1 := 0.0
var _door_x := 0.0
var _vent := Vector3.ZERO

func build_outbuilding(p_root: Node3D, p_style: String, p_kind: String, p_rect: Rect2, p_night: bool = false, p_flags: Dictionary = {}) -> void:
	root = p_root
	night = p_night
	glass_key = "glow" if night else "glass"
	style_key = p_style
	st = ExteriorStyles.get_style(p_style)
	base = p_rect
	BW = base.size.x / PXM
	BD = base.size.y / PXM
	min_x = 0.0; max_x = BW; min_z = 0.0; max_z = BD; max_h = 0.0
	idf = p_flags
	_hop_kind = p_kind == "pelletizer"
	_sour_kind = p_kind == "sour_warehouse"
	_still_kind = p_kind == "distillery"
	if _still_kind:
		_distillery()
	elif _sour_kind:
		_sour_warehouse()
	elif _hop_kind:
		_pelletizer()
	else:
		_malt_house()
	_identity_extras()
	m.emit(root)
	if not night and not sh.is_empty():
		sh.emit(root, 2)

## Farm-hall ridge cap: a darker shade of the roof itself (not a black bar).
func _ridge_key() -> String:
	var rk: String = String((st.roof_tex as Array)[0])
	var i := rk.find("#")
	var col := Color.html(rk.substr(i)) if i >= 0 else Color.html("#7d858c")
	return "c:#" + col.darkened(0.3).to_html(false) + ":0.6"

func _out_roof_type() -> String:
	return st.roof if st.roof in ["gambrel", "barrel"] else "gable"

## Gabled hall across the whole footprint depth, ridge running east-west.
func _out_hall(x0: float, x1: float, e: float) -> float:
	var r := BD * (0.62 if st.roof == "steep" else 0.4)
	var trim_key := gold() if style_key == "deco" else "c:" + String(st.trim)
	var hall := {"cx": (x0 + x1) / 2.0, "cz": BD / 2.0, "s": BD, "len": x1 - x0, "ridge": "x",
		"top": profile(_out_roof_type(), BD, e, r), "wall": st.wall, "roof": st.roof_tex, "trim": st.trim,
		"trim_key": trim_key, "fw": minf(float(st.fw), 0.3), "oh": 0.4, "ribs": st.get("ribs", false), "cap_key": _ridge_key()}
	if st.has("wains"):
		var w: Array = st.wains
		hall["wains"] = [w[0], w[1], minf(float(w[2]), 1.2)]
	mass(hall)
	_hall_e = e; _hall_r = r; _hall_x1 = x1
	return r

func _accent() -> String:
	if _still_kind:
		return "#a8562f"          # copper
	if _sour_kind:
		return "#7a4f8f"          # plum: the sour program
	return "#5b9a32" if _hop_kind else "#c9a23a"

func _out_door(x: float, w: float, h: float) -> void:
	_door_x = x
	if idf.get("color", false):
		door("pair:" + _accent(), x, BD, w, h)
		# coloured awning over the door: reads from above as a bright band
		box("c:" + _accent() + ":0.6", x, h + 0.35, BD + 0.35, w + 0.8, 0.12, 0.7)
		box("c:" + Color.html(_accent()).darkened(0.35).to_html(false).insert(0, "#") + ":0.6", x, h + 0.25, BD + 0.71, w + 0.8, 0.22, 0.04)
		lamp(x, minf(h + 0.55, 3.3), BD)
		if night:
			_omni(Vector3(x, 1.5, BD + 1.2), 1.4, 5.5)
		return
	if st.enter == "deco":
		door("deco", x, BD, w * 0.8, h - 0.4)
	else:
		door("pair:" + String(st.enter), x, BD, w, h)
	lamp(x, minf(h + 0.55, 3.3), BD)
	if night:
		_omni(Vector3(x, 1.5, BD + 1.2), 1.4, 5.5)

func _plaque(x: float, y: float, w: float, h: float, text: String, z: float) -> void:
	if idf.get("color", false):
		sign_board(x, y, z, w, h, text, "#ffffff" if (_hop_kind or _sour_kind or _still_kind) else "#2a1e08", _accent())
		return
	var bg := "#141414" if style_key in ["deco", "modern", "barrel"] else "#2a2a2a"
	if style_key == "modern":
		bg = String(st.accent)
	sign_board(x, y, z, w, h, text, String(st.letter) if style_key != "modern" else "#ffffff", bg)

func _malt_house() -> void:
	var e := 3.6
	var r := _out_hall(0.0, BW, e)
	# square malt kiln rising through the east end of the roof
	var stone: Array = st.get("kiln_wall", st.walls.stone)
	var ks := minf(2.7, BD - 1.6)
	var kcx := BW - 0.25 - ks / 2.0; var kcz := BD - ks / 2.0 - 0.05   # front corner: keeps the tall top off the brewery walkway
	var kh := e + r + 1.4
	box("t:" + String(stone[0]), kcx, kh / 2.0, kcz, ks, kh, ks, "wall", float(stone[1]))
	box("c:#e3ddd0:0.8", kcx, kh - 0.25, kcz, ks + 0.12, 0.2, ks + 0.12)          # pale string course under the cap
	var pts: Array = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			pts.append(Vector3(kcx + sx * ks / 2, 0, kcz + sz * ks / 2)); pts.append(Vector3(kcx + sx * ks / 2, kh + 3.2, kcz + sz * ks / 2))
	sh.shadow_hull(pts, SUN_OFF)
	# steep pyramid cap in a contrasting metal (copper / slate / zinc / gold seam …)
	var kr: Array = st.get("kiln_roof", st.roof_tex)
	var cap_h := 2.4
	box("c:#2a2a2a:0.6", kcx, kh + 0.04, kcz, ks + 0.5, 0.1, ks + 0.5)            # eave band
	m.cone("t:" + String(kr[0]), Vector3(kcx, kh + 0.08, kcz), ks * 0.8, cap_h)
	# the kiln cowl: a white louvred lantern with its own little cap and a finial
	var cy := kh + cap_h * 0.6
	var cw := 1.15
	box("c:#f2efe6:0.7", kcx, cy + 0.5, kcz, cw, 1.0, cw)
	for k in 4:
		box("c:#3a3530", kcx, cy + 0.16 + k * 0.22, kcz + cw / 2.0 + 0.01, cw * 0.8, 0.07, 0.03)
		box("c:#3a3530", kcx + cw / 2.0 + 0.01, cy + 0.16 + k * 0.22, kcz, 0.03, 0.07, cw * 0.8)
	m.cone("t:" + String(kr[0]), Vector3(kcx, cy + 1.0, kcz), cw * 0.85, 0.7)
	box("c:#1d1d1d", kcx, cy + 1.95, kcz, 0.05, 0.6, 0.05)
	m.sphere("c:#b8902f:0.4", Vector3(kcx, cy + 2.28, kcz), 0.1, 8, 4)
	max_h = maxf(max_h, cy + 2.45)
	_vent = Vector3(kcx, cy + 1.15, kcz)
	# louvred vents along the malting-floor ridge (west of the kiln)
	for vx in [0.9, 2.1, 3.3]:
		var vy := e + r + 0.2
		box("c:#f2efe6:0.7", vx, vy + 0.2, BD / 2.0, 0.6, 0.42, 0.6)
		box("c:#3a3530", vx, vy + 0.2, BD / 2.0 + 0.31, 0.46, 0.06, 0.02)
		box("c:#3a3530", vx, vy + 0.1, BD / 2.0 + 0.31, 0.46, 0.06, 0.02)
		m.cone("t:" + String(kr[0]), Vector3(vx, vy + 0.41, BD / 2.0), 0.5, 0.28)
	_hall_x1 = kcx - ks / 2.0 - 0.75   # roof paint stays west of the kiln AND the grain elevator pipe
	if idf.get("props", false):
		# grain elevator leg up the kiln's west side, spouting into the kiln top
		var lx0 := kcx - ks / 2.0 - 0.3
		box("c:#9aa3a8:0.45", lx0, (kh + 0.8) / 2.0, BD - 0.35, 0.36, kh + 0.8, 0.36)
		box("c:#7d868c:0.45", lx0, 0.5, BD - 0.2, 0.8, 1.0, 0.7)            # boot / hopper
		m.bar("c:#9aa3a8:0.45", Vector3(lx0, kh + 0.7, BD - 0.35), Vector3(kcx - 0.3, kh + 0.2, BD - 0.6), 0.22, 0.22)
		# grain sacks on a pallet between the door and the plaque
		box("c:#8a6a42:0.8", 3.2, 0.08, BD + 0.55, 1.5, 0.16, 1.0)
		var sack := "c:#c2a574:0.95"
		for i in 3:
			box(sack, 2.7 + i * 0.5, 0.34, BD + 0.55, 0.46, 0.36, 0.8)
		for i in 2:
			box(sack, 2.95 + i * 0.5, 0.7, BD + 0.55, 0.46, 0.34, 0.75)
		box("c:#7a5a2a", 3.2, 0.9, BD + 0.55, 0.06, 0.06, 0.8)
	# south face: name plaque, double doors, a window by the kiln
	var dx := lx(686.0)
	_plaque(3.2, 1.8, 1.8, 0.5, "MALT HOUSE", BD)
	_out_door(dx, 2.0, 2.8)
	win(kcx, BD + 0.05, 2.2, 1.0, 1.1, 1, 2, String(st.frame), 0.1)
	box("c:#2a2a2a", kcx, 0.9, BD + 0.08, 1.2, 1.6, 0.08)   # kiln stoke hatch

func _pelletizer() -> void:
	var e := 3.4
	var hall_x1 := BW - 2.65
	var rh := _out_hall(0.0, hall_x1, e)
	# hop-barn ridge ventilator: a raised louvred strip with its own little roof
	var ry := e + rh + 0.18
	var vlen := hall_x1 - 0.8
	box("c:#f2efe6:0.7", hall_x1 / 2.0, ry + 0.25, BD / 2.0, vlen, 0.5, 0.7)
	for k in 3:
		box("c:#3a3530", hall_x1 / 2.0, ry + 0.1 + k * 0.14, BD / 2.0 + 0.36, vlen - 0.2, 0.05, 0.02)
	var vtop := profile("gable", 1.0, ry + 0.5, 0.3)
	var kr: Array = st.get("kiln_roof", st.roof_tex)
	mass({"cx": hall_x1 / 2.0, "cz": BD / 2.0, "s": 1.0, "len": vlen + 0.2, "ridge": "x", "y0": ry + 0.5, "top": vtop, "wall": st.wall,
		"roof": kr, "trim": "#2a2a2a", "fw": 0.0, "oh": 0.12, "eave_trim": false, "gutters": false, "plinth": false, "ridge_cap": false})
	# round oast tower (hop kiln) with a cone roof and a white cowl
	var block: Array = st.walls.cinderblock
	var rad := 1.3
	var ocx := BW - rad - 0.05; var ocz := BD / 2.0
	var th := 4.6
	m.cylinder("t:" + String(block[0]), Vector3(ocx, 0, ocz), rad, th, 28, false, float(block[1]))
	m.cylinder("c:#2a2a2a:0.6", Vector3(ocx, th - 0.05, ocz), rad + 0.3, 0.12, 28, true)   # eave band
	m.cone_roof("t:" + String(kr[0]), Vector3(ocx, th + 0.07, ocz), rad + 0.25, 3.0, float(kr[1]))
	var pts: Array = []
	for i in 12:
		var a := TAU * i / 12.0
		pts.append(Vector3(ocx + cos(a) * rad, 0, ocz + sin(a) * rad))
	pts.append(Vector3(ocx, th + 3.9, ocz))
	sh.shadow_hull(pts, SUN_OFF)
	# cowl: white drum + hood turned to the wind, with a little vane
	var cy := th + 2.75
	# cowl in the cone's own material: a short drum, a pointed cap and a hood that turns
	# its open mouth away from the wind, so it reads as part of the roof
	var ck := "t:" + String(kr[0])
	m.cylinder(ck, Vector3(ocx, cy - 0.2, ocz), 0.34, 0.55, 16, false, float(kr[1]))
	m.cylinder("c:#2a2a2a:0.6", Vector3(ocx, cy + 0.33, ocz), 0.4, 0.08, 16, true)
	m.cone_roof(ck, Vector3(ocx, cy + 0.41, ocz), 0.42, 0.5, float(kr[1]), 16)
	box(ck, ocx + 0.3, cy + 0.12, ocz, 0.36, 0.42, 0.5, "wall", float(kr[1]))
	box("c:#1d1d1d", ocx + 0.49, cy + 0.1, ocz, 0.02, 0.32, 0.38)                # hood mouth
	box("c:#1d1d1d", ocx, cy + 1.08, ocz, 0.04, 0.4, 0.04)                     # vane post
	box("c:#1d1d1d", ocx - 0.18, cy + 1.22, ocz, 0.36, 0.04, 0.04)             # vane arm
	box("c:#1d1d1d", ocx - 0.36, cy + 1.22, ocz, 0.04, 0.2, 0.14)              # vane
	max_h = maxf(max_h, cy + 1.5)
	_vent = Vector3(ocx + 0.55, cy + 0.15, ocz)
	# south face: doors into the hop barn, a plaque on the oast, a small window
	var dx := lx(1144.0)
	_out_door(dx, 2.0, 2.6)
	_plaque(ocx, 2.4, 2.0, 0.42, "HOP PELLETIZER", ocz + rad + 0.25)
	win(hall_x1 - 0.48, BD, 1.0, 0.6, 1.2, 1, 2, String(st.frame), 0.1)
	if idf.get("props", false):
		# hop bines climbing strings up the hall front, west of the door
		for sx in [0.2, 0.5, 0.8]:
			box("c:#6b5a3a", sx, e / 2.0, BD + 0.06, 0.03, e - 0.2, 0.03)
			var y := 0.35
			var k := 0
			while y < e - 0.3:
				var off := 0.09 if k % 2 == 0 else -0.09
				box("c:#3f7a26:0.9", sx + off, y, BD + 0.1, 0.24, 0.2, 0.06)
				if k % 3 == 1:
					box("c:#a9d46a:0.9", sx - off, y - 0.12, BD + 0.12, 0.12, 0.16, 0.08)
				y += 0.32; k += 1
		# hop bales + a pallet of pellet packs in front of the oast
		for i in 2:
			box("c:#c4ab7c:0.95", ocx - 0.75 + i * 0.85, 0.4, BD + 0.5, 0.78, 0.8, 0.78)
			box("c:#4f8a2b:0.8", ocx - 0.75 + i * 0.85, 0.4, BD + 0.9, 0.79, 0.14, 0.02)
		box("c:#8a6a42:0.8", ocx + 0.95, 0.08, BD + 0.5, 0.9, 0.16, 0.8)
		for i in 2:
			for j in 2:
				box("c:#c3c9ce:0.35", ocx + 0.75 + i * 0.4, 0.3 + j * 0.24, BD + 0.5, 0.36, 0.22, 0.6)
				box("c:#4f8a2b:0.6", ocx + 0.75 + i * 0.4, 0.3 + j * 0.24, BD + 0.81, 0.36, 0.07, 0.01)

# ── sour warehouse ──────────────────────────────────────────────────────────
var _sour_kind := false

## Long hall (the barrel house) with a louvred COOLSHIP LOFT along the ridge: real
## coolship rooms sit up under the roof behind slatted louvres so the night air
## blows across the open pan. The cave air line comes up out of the ground at the
## east gable, through a blower, and into the wall. Plum doors + plaque.
func _sour_warehouse() -> void:
	var e := 4.0
	var r := _out_hall(0.0, BW, e)
	# coolship loft: louvred monitor on the ridge over the west half
	var ry := e + r - 0.05
	var x0 := 0.9
	var x1 := minf(BW * 0.55, BW - 1.2)
	var vlen := x1 - x0
	var vcx := (x0 + x1) / 2.0
	var vh := 1.6
	var vd := 1.9
	box("c:#1c1b1d", vcx, ry + vh / 2.0, BD / 2.0, vlen, vh, vd)            # dark loft behind the slats
	var nslat := 6
	for k in nslat:                                      # white louvre slats, both long sides
		for sgn in [1.0, -1.0]:
			box("c:#f0ebe0:0.7", vcx, ry + 0.18 + k * (vh - 0.3) / float(nslat - 1), BD / 2.0 + sgn * (vd / 2.0 + 0.03), vlen - 0.2, 0.11, 0.07)
	var bays := maxi(2, int(vlen / 1.6))
	for i in bays + 1:                                   # posts between the louvre bays
		var px: float = x0 + 0.05 + (vlen - 0.1) * float(i) / float(bays)
		box("c:#2a2a2a", px, ry + vh / 2.0, BD / 2.0 + vd / 2.0 + 0.07, 0.12, vh, 0.08)
	var ltop := profile("gable", vd + 0.3, ry + vh, 0.5)
	mass({"cx": vcx, "cz": BD / 2.0, "s": vd + 0.3, "len": vlen + 0.3, "ridge": "x", "y0": ry + vh, "top": ltop, "wall": st.wall,
		"roof": st.roof_tex, "trim": "#2a2a2a", "fw": 0.0, "oh": 0.08, "eave_trim": false, "gutters": false, "plinth": false, "ridge_cap": false})
	max_h = maxf(max_h, ry + vh + 0.6)
	_vent = Vector3(vcx, ry + vh * 0.55, BD / 2.0 + vd / 2.0 + 0.1)   # steam / cave mist leaves through the slats
	var pts: Array = []
	for sx in [x0, x1]:
		for sz in [BD / 2.0 - vd / 2.0, BD / 2.0 + vd / 2.0]:
			pts.append(Vector3(sx, 0, sz)); pts.append(Vector3(sx, ry + vh + 0.6, sz))
	sh.shadow_hull(pts, SUN_OFF)
	# cave air line on the east gable: blower box on a pad, galvanized duct up and in
	var gx := BW + 0.55
	var gz := BD * 0.6
	box("c:#a7adb1:0.6", gx, 0.06, gz, 1.3, 0.12, 1.1)                  # concrete pad
	box("c:#2f4f62:0.5", gx, 0.55, gz, 0.95, 0.85, 0.8)                 # blower housing (cave blue)
	box("c:#1d1d1d", gx, 0.6, gz + 0.41, 0.6, 0.55, 0.02)               # fan guard
	for k in 4:
		box("c:#9aa3a8:0.45", gx, 0.38 + k * 0.13, gz + 0.425, 0.58, 0.03, 0.01)
	box("c:#e5b31a:0.5", gx - 0.33, 0.25, gz + 0.45, 0.28, 0.3, 0.12)     # battery box
	var gal := "c:#9aa3a8:0.45"
	m.bar(gal, Vector3(gx, 0.95, gz), Vector3(gx, 3.1, gz), 0.36, 0.36)
	m.bar(gal, Vector3(gx + 0.18, 3.1, gz), Vector3(BW - 0.05, 3.1, gz), 0.36, 0.36)
	for yy in [1.6, 2.4]:
		box("c:#7d868c:0.45", gx, yy, gz, 0.4, 0.05, 0.4)                  # duct bands
	m.bar("c:#7d868c:0.45", Vector3(gx, 0.95, gz - 0.3), Vector3(gx, -0.05, gz - 0.3), 0.3, 0.3)   # down to the cave pipe
	_collide_local(BW, gz - 0.6, gx + 0.7, gz + 0.6)
	max_x = maxf(max_x, gx + 0.7)
	# south face: wide plum doors, plaque above, two small high windows
	var dxw: float = float(idf.get("door_x", base.position.x + base.size.x / 2.0))
	var dx := lx(dxw)
	_out_door(dx, 2.6, 3.0)
	_plaque(dx, 3.55, 2.9, 0.48, "SOUR WAREHOUSE", BD)
	for wx in [dx - 3.2, dx + 3.2]:
		if wx > 0.8 and wx < BW - 0.8:
			win(wx, BD, 2.4, 1.0, 0.8, 2, 1, String(st.frame), 0.1)
	if idf.get("props", false):
		# a rack of oak barrels west of the door (on their sides, heads facing you)
		var bx0 := dx - 2.4
		box("c:#3b3f43:0.5", bx0, 0.06, BD + 0.75, 1.9, 0.12, 0.95)       # steel rack base
		for row in 2:
			for i in 3:
				var cxp: float = bx0 - 0.6 + float(i) * 0.6 + (0.3 if row == 1 else 0.0)
				if row == 1 and i == 2:
					continue
				var cy: float = 0.42 + float(row) * 0.56
				m.bar("c:#7a4b2a:0.8", Vector3(cxp, cy, BD + 0.3), Vector3(cxp, cy, BD + 1.2), 0.56, 0.56)
				m.bar("c:#1d1d1d", Vector3(cxp, cy, BD + 0.45), Vector3(cxp, cy, BD + 0.5), 0.6, 0.6)
				m.bar("c:#1d1d1d", Vector3(cxp, cy, BD + 1.0), Vector3(cxp, cy, BD + 1.05), 0.6, 0.6)
				box("c:#a5763f:0.8", cxp, cy, BD + 1.205, 0.46, 0.46, 0.01)    # barrel head
		_collide_local(bx0 - 1.0, BD + 0.25, bx0 + 1.0, BD + 1.25)

# ── identity extras (malt vs hops) ──────────────────────────────────────────
func _icon_quad(kind: String, center: Vector3, size: float, basis: Basis) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ExteriorIcons.get_icon(kind)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = mat
	mi.transform = Transform3D(basis, center)
	root.add_child(mi)

# ── distillery ──────────────────────────────────────────────────────────────
var _still_kind := false

## A hall with a tall glass still tower on the east end, so the copper column shows from the yard.
func _distillery() -> void:
	var tw := 2.3
	var e := 3.5
	var hall_x1 := BW - tw - 0.1
	var r := _out_hall(0.0, hall_x1, e)
	var cx := BW - tw / 2.0; var cz := BD - tw / 2.0 - 0.05
	var th := e + r + 1.5
	var frame := String(st.frame)
	# the back of the tower is solid; its front and sides are glass between posts
	var stone: Array = st.get("kiln_wall", st.walls.stone)
	box("t:" + String(stone[0]), cx, 0.5, cz, tw, 1.0, tw, "wall", float(stone[1]))
	box("t:" + String(stone[0]), cx, th / 2.0, cz - tw / 2.0 + 0.1, tw, th, 0.2, "wall", float(stone[1]))
	var cu := "c:#d98a52:0.3"
	if night:
		cu = "c:#ffb070:0.3"
		_omni(Vector3(cx, 2.4, cz + 0.4), 2.2, 6.0)
	m.cylinder("c:#c9ced2:0.3", Vector3(cx - 0.1, 1.0, cz), 0.62, 0.9, 24, true)     # the kettle
	m.cylinder(cu, Vector3(cx - 0.1, 1.9, cz), 0.24, th - 2.5, 20, true)            # the column
	var y := 2.2
	while y < th - 0.7:
		m.cylinder("c:#8a4a28:0.4", Vector3(cx - 0.1, y, cz), 0.3, 0.07, 20, true)      # a ring for every plate
		y += 0.42
	m.bar(cu, Vector3(cx - 0.1, th - 0.6, cz), Vector3(cx + 0.65, th - 0.6, cz), 0.1, 0.1)
	m.bar(cu, Vector3(cx + 0.65, th - 0.6, cz), Vector3(cx + 0.65, 1.1, cz), 0.12, 0.12)
	for sx in [-1.0, 1.0]:                               # posts and glazing bars
		box("c:" + frame, cx + sx * (tw / 2.0 - 0.07), th / 2.0, cz + tw / 2.0 - 0.07, 0.14, th, 0.14)
	for k in 5:
		box("c:" + frame, cx, 1.0 + k * (th - 1.05) / 4.0, cz + tw / 2.0 - 0.04, tw, 0.09, 0.08)
		box("c:" + frame, cx + tw / 2.0 - 0.04, 1.0 + k * (th - 1.05) / 4.0, cz, 0.08, 0.09, tw)
	box("c:" + frame, cx, th / 2.0 + 0.4, cz + tw / 2.0 - 0.04, 0.07, th - 0.8, 0.07)
	# a copper cap and a vent
	box("c:#2a2a2a:0.6", cx, th + 0.04, cz, tw + 0.35, 0.1, tw + 0.35)
	m.cone("c:#b56a3c:0.4", Vector3(cx, th + 0.09, cz), tw * 0.82, 1.3)
	m.cylinder("c:#8a4a28:0.4", Vector3(cx, th + 1.0, cz), 0.16, 0.7, 14, true)
	max_h = maxf(max_h, th + 1.8)
	_vent = Vector3(cx, th + 1.75, cz)
	var pts: Array = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			pts.append(Vector3(cx + sx * tw / 2.0, 0, cz + sz * tw / 2.0)); pts.append(Vector3(cx + sx * tw / 2.0, th + 0.6, cz + sz * tw / 2.0))
	sh.shadow_hull(pts, SUN_OFF)
	_hall_x1 = cx - tw / 2.0 - 0.2
	# south face: copper doors, the plaque, a window
	_out_door(lx(base.position.x + 115.0), 2.0, 2.7)
	_plaque(hall_x1 - 1.05, 2.55, 1.9, 0.46, "DISTILLERY", BD)
	win(hall_x1 - 1.05, BD, 0.95, 1.3, 1.1, 2, 2, frame, 0.1)
	if idf.get("props", false):
		for i in 3:                                      # barrels by the wall
			var bx := hall_x1 - 1.75 + i * 0.62
			m.cylinder("c:#8a5a32:0.8", Vector3(bx, 0.0, BD + 0.45), 0.27, 0.82, 18, true)
			for yy in [0.12, 0.38, 0.62]:
				m.cylinder("c:#2a2a2a:0.5", Vector3(bx, yy, BD + 0.45), 0.285, 0.05, 18, true)
		_collide_local(hall_x1 - 2.1, BD, hall_x1 - 0.2, BD + 0.75)

func _identity_extras() -> void:
	var icon := "still" if _still_kind else "sour" if _sour_kind else ("hop" if _hop_kind else "barley")
	if idf.get("roof", false):
		_roof_paint(icon)
	if idf.get("blade", false):
		var x := _door_x + 1.3
		var top := _hall_e - 0.35
		box("c:#1d1d1d", x, top + 0.05, BD + 0.3, 0.05, 0.05, 0.62)        # iron bracket
		box("c:#1d1d1d", x - 0.45, top - 0.12, BD + 0.55, 0.03, 0.3, 0.03)
		box("c:#1d1d1d", x + 0.45, top - 0.12, BD + 0.55, 0.03, 0.3, 0.03)
		var frame := _accent() if idf.get("color", false) else String(st.frame)
		box("c:" + frame + ":0.6", x, top - 0.75, BD + 0.55, 1.2, 1.0, 0.06)
		box("c:#f3ead6:0.7", x, top - 0.75, BD + 0.585, 1.04, 0.84, 0.02)
		_icon_quad(icon, Vector3(x, top - 0.75, BD + 0.6), 0.84, Basis())
	if idf.get("smoke", false) and not night:
		var col := Color.html("#d8dccf") if _hop_kind else Color.html("#eadfc6")
		var puffs := [[0.0, 0.5, 0.0, 0.38], [0.45, 1.2, -0.1, 0.5], [1.05, 1.9, -0.2, 0.62], [1.8, 2.5, -0.3, 0.72]]
		for i in puffs.size():
			var p: Array = puffs[i]
			var sm := SphereMesh.new()
			sm.radius = p[3]; sm.height = p[3] * 2.0
			sm.radial_segments = 16; sm.rings = 8
			var mat := StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(col.r, col.g, col.b, 0.55 - i * 0.1)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			var mi := MeshInstance3D.new()
			mi.mesh = sm
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = _vent + Vector3(p[0], p[1], p[2])
			root.add_child(mi)
		max_h = maxf(max_h, _vent.y + 3.3)

## "MALT" / "HOPS" + icon painted big on the hall's south roof slope.
func _roof_paint(icon: String) -> void:
	var top := profile(_out_roof_type(), BD, _hall_e, _hall_r)
	var best := -1; var best_dx := 0.0
	for i in top.size() - 1:
		var p := top[i]; var q := top[i + 1]
		if q.x > 0 and q.y < p.y and q.x - p.x > best_dx:
			best = i; best_dx = q.x - p.x
	if best < 0:
		return
	var p := top[best]; var q := top[best + 1]
	if _out_roof_type() == "barrel":
		var h := BD / 2.0
		p = Vector2(h * cos(1.15), _hall_e + _hall_r * sin(1.15)); q = Vector2(h * cos(0.4), _hall_e + _hall_r * sin(0.4))
	var ang := atan2(q.y - p.y, q.x - p.x)
	var n2 := Vector2(-sin(ang), cos(ang))
	var off := 0.6 if _out_roof_type() == "barrel" else 0.3
	var mid := (p + q) / 2.0 + n2 * off
	var slen := p.distance_to(q)
	var up_slope := Vector3(0, p.y - q.y, p.x - q.x).normalized()
	var normal := Vector3(1, 0, 0).cross(up_slope).normalized()
	var b := Basis(Vector3(1, 0, 0), up_slope, normal)
	var avail := _hall_x1 - 0.6
	var s := minf(slen * 0.78, minf(1.7, avail * 0.42))
	var y := mid.y; var z := BD / 2.0 + mid.x
	_icon_quad(icon, Vector3(0.3 + s / 2.0, y, z) + normal * 0.02, s, b)
	var tw := avail - s - 0.15
	var col := "#f0a878" if _still_kind else "#d2b0e6" if _sour_kind else ("#a6dc6c" if _hop_kind else "#f2c85a")
	var word := "SPIRITS" if _still_kind else "SOUR" if _sour_kind else ("HOPS" if _hop_kind else "MALT")
	label(word, col, Vector3(0.3 + s + 0.15 + tw / 2.0, y, z) + normal * 0.03, tw, slen * 0.55, b)

# ── building details: roof stack + vents, front planting, kegs ──────────────
## Height of a barn profile's roof surface at across-position u.
static func _roof_y(top: PackedVector2Array, u: float) -> float:
	for i in top.size() - 1:
		var p := top[i]; var q := top[i + 1]
		if u >= minf(p.x, q.x) and u <= maxf(p.x, q.x) and absf(q.x - p.x) > 1e-4:
			return lerpf(p.y, q.y, (u - p.x) / (q.x - p.x))
	return top[0].y

func _core_details(top: PackedVector2Array) -> void:
	var steel := "c:#c3c9ce:0.3"
	# brewhouse exhaust stack: stainless, through the north slope, with a rain cap
	var su := -2.2
	var sx := 5.5
	var ry := _roof_y(top, su)
	var sz := BD / 2.0 + su
	var stack_top := maxf(ry + 2.6, float(st.e) + float(st.r) + 1.2)
	m.cylinder(steel, Vector3(sx, ry - 0.3, sz), 0.34, stack_top - ry + 0.3, 16, false)
	m.cylinder("c:#9aa2a8:0.35", Vector3(sx, ry - 0.05, sz), 0.55, 0.22, 16, true)   # roof flashing collar
	for k in 3:
		var a := TAU * k / 3.0
		box("c:#7d858c", sx + cos(a) * 0.28, stack_top + 0.18, sz + sin(a) * 0.28, 0.05, 0.36, 0.05)
	m.cone(steel, Vector3(sx, stack_top + 0.34, sz), 0.62, 0.28, 16, 0.0)          # rain cap
	sh.shadow_hull([Vector3(sx - 0.34, 0, sz), Vector3(sx + 0.34, 0, sz), Vector3(sx, stack_top + 0.6, sz)], SUN_OFF)
	max_h = maxf(max_h, stack_top + 0.8)
	# mushroom vents just south of the ridge
	for vx in [12.0, 17.5, 30.0]:
		var vu := 1.0
		var vy := _roof_y(top, vu)
		var vz := BD / 2.0 + vu
		m.cylinder("c:#5d6368:0.5", Vector3(vx, vy - 0.1, vz), 0.16, 0.55, 10, false)
		m.sphere("c:#6b7177:0.5", Vector3(vx, vy + 0.5, vz), 0.3, 10, 5, 0.55)

func _front_planting(dock_x: float, dock_col: int) -> void:
	# flower/shrub beds under the core's front windows (only where the core IS the front)
	for col in [8, 13]:
		var zf := south_z(col)
		if absf(zf - BD) > 0.01:
			continue
		var cx := lx(col * 100.0 + 50.0)
		var bw := 2.4; var bd := 0.7
		box("c:#7d7a73:0.9", cx, 0.12, zf + bd / 2.0 + 0.05, bw + 0.16, 0.24, bd + 0.12)      # edging
		box("c:#3b2a1c:1.0", cx, 0.2, zf + bd / 2.0 + 0.05, bw, 0.1, bd)                     # mulch
		for k in 4:
			var px := cx - bw / 2.0 + 0.32 + k * (bw - 0.64) / 3.0
			var shade := 0.9 + 0.2 * float(k % 2)
			m.sphere("c:" + Color(0.24 * shade, 0.45 * shade, 0.22 * shade).to_html(false).insert(0, "#") + ":0.9", Vector3(px, 0.45, zf + 0.38), 0.32, 10, 6, 0.85)
			if st.get("flowers", false) and k % 2 == 1:
				m.sphere("c:#d95d8c:0.8", Vector3(px + 0.12, 0.7, zf + 0.55), 0.09, 6, 4)
		_collide_local(cx - bw / 2.0 - 0.1, zf, cx + bw / 2.0 + 0.1, zf + bd + 0.15)
	# potted trees flanking the taproom front
	var pot := "c:#2a2a2a:0.5" if style_key in ["modern", "deco", "industrial"] else "c:#a0522d:0.8"
	for s in [-1.0, 1.0]:
		var px: float = _tcx + s * 4.55
		var pz := _zf + 0.5
		if style_key == "modern":
			box("c:#9a9a96:0.8", px, 0.35, pz, 0.7, 0.7, 0.7)
		else:
			m.cylinder(pot, Vector3(px, 0.0, pz), 0.36, 0.62, 14, true)
			if style_key == "deco":
				m.cylinder(gold(), Vector3(px, 0.56, pz), 0.38, 0.06, 14, true)
		box("c:#4a3426", px, 0.95, pz, 0.08, 0.7, 0.08)
		m.sphere("c:#3d6b38:0.9", Vector3(px, 1.55, pz), 0.55, 12, 7, 0.95)
		_collide_local(px - 0.4, _zf, px + 0.4, pz + 0.4)
	# a stack of kegs west of the loading door
	var kz := south_z(dock_col) + 0.4
	var kx := dock_x - 4.3
	if kx > 0.5:
		var keg := "c:#8d959c:0.35"
		for k in 3:
			m.cylinder(keg, Vector3(kx - 0.48 + k * 0.48, 0.0, kz), 0.22, 0.58, 12, true)
		for k in 2:
			m.cylinder(keg, Vector3(kx - 0.24 + k * 0.48, 0.6, kz), 0.22, 0.58, 12, true)
		_collide_local(kx - 0.8, kz - 0.35, kx + 0.8, kz + 0.3)
