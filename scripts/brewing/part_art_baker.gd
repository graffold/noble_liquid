class_name PartArtBaker
extends Node
## PartArtBaker — plumbing parts in the SAME look as the brewery kegs
## (cargo_look.gd steel + ink, keg_art_baker.gd camera): each part is built as
## real 3D geometry straight from its 2D port positions, then baked to a 2D
## sprite at the production view (20° tilt, orthographic), so it lines up with
## the game's port links exactly.
##   request(kind, ports_px, state, extra) → Texture2D or null (cb when ready)
## Geometry units = screen px at zoom 1; rendered RES× for crisp zooming.

const LOOK := preload("res://scripts/logistics/cargo_look.gd")
const TILT_DEG := 20.0
const RES := 4.0

const PIPE_R := 2.3
const FERRULE_R := 3.3
const RUBBER := Color(0.13, 0.12, 0.12)
const BREW_HOSE := Color(0.55, 0.20, 0.14)
const OPEN_GRIP := Color(0.30, 0.68, 0.25)
const SHUT_GRIP := Color(0.85, 0.20, 0.18)
const WORT := Color(0.86, 0.55, 0.16)

static var _inst: Node = null
static var _cache: Dictionary = {}
static var _waiting: Dictionary = {}
static var _queue: Array = []
var _busy := false


## kind = part_key; ports_px = the part's ports relative to its centre, ALREADY
## rotated (screen px); state = "open" / "shut" / "wort" / ""; extra = optional
## {"tank": Vector2} (a stub up to the tank valve). Returns {tex, half} or {}.
static func request(kind: String, ports_px: Array, state: String, extra: Dictionary = {},
		cb: Callable = Callable()) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {}
	var pk: Array = []
	for p in ports_px:
		pk.append("%d,%d" % [roundi(p.x), roundi(p.y)])
	var key: String = "%s|%s|%s|%s|%s%s" % [kind, state, ";".join(pk), str(extra.get("tank", "")),
			"w" if extra.get("welded", false) else "", "a" if extra.get("auto", false) else ""]
	if _cache.has(key):
		return _cache[key]
	if not _waiting.has(key):
		_waiting[key] = []
		_queue.append({"key": key, "kind": kind, "ports": ports_px, "state": state, "extra": extra})
	if cb.is_valid():
		(_waiting[key] as Array).append(cb)
	if _inst == null or not is_instance_valid(_inst):
		var tree := Engine.get_main_loop() as SceneTree
		_inst = (load("res://scripts/brewing/part_art_baker.gd") as GDScript).new()
		_inst.name = "PartArtBaker"
		_inst.process_mode = Node.PROCESS_MODE_ALWAYS   # menus pause the game; icons still bake
		tree.root.add_child.call_deferred(_inst)
	return {}


func _process(_dt: float) -> void:
	if _busy or _queue.is_empty():
		return
	_bake(_queue.pop_front())


# ── materials ────────────────────────────────────────────────────────────────

static var _mats: Dictionary = {}

static func _ink() -> StandardMaterial3D:
	if not _mats.has("ink"):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = LOOK.INK
		m.cull_mode = BaseMaterial3D.CULL_FRONT
		m.grow = true
		m.grow_amount = 0.55
		_mats["ink"] = m
	return _mats["ink"]

static func _toon(name: String, col: Color, metal: float = 0.0, rough: float = 0.6) -> StandardMaterial3D:
	if not _mats.has(name):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		m.specular_mode = BaseMaterial3D.SPECULAR_TOON
		m.metallic = metal
		m.roughness = rough
		m.next_pass = _ink()
		_mats[name] = m
	return _mats[name]

## Open-valve bar: bright and self-lit, still ink-outlined.
static func _glow_green() -> StandardMaterial3D:
	if not _mats.has("glow_green"):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.45, 1.0, 0.35)
		m.next_pass = _ink()
		_mats["glow_green"] = m
	return _mats["glow_green"]

## Soft green halo behind the open bar (no outline).
static func _halo() -> StandardMaterial3D:
	if not _mats.has("halo"):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.45, 1.0, 0.35, 0.35)
		_mats["halo"] = m
	return _mats["halo"]

static func _steel() -> StandardMaterial3D:
	return _toon("steel", Color(0.80, 0.82, 0.85), 0.35, 0.35)

static func _glass() -> StandardMaterial3D:
	if not _mats.has("glass"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.75, 0.88, 0.95, 0.35)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mats["glass"] = m
	return _mats["glass"]


# ── geometry helpers (units = screen px) ─────────────────────────────────────

## 2D port (screen px, y down) → 3D point on the plane facing the camera.
static func _p3(p: Vector2) -> Vector3:
	return Vector3(p.x, -p.y / cos(deg_to_rad(TILT_DEG)), 0.0)

static func _cyl(root: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var len: float = a.distance_to(b)
	if len < 0.01:
		return
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = len
	m.radial_segments = 16
	m.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	var y: Vector3 = (b - a) / len
	var x: Vector3 = y.cross(Vector3.FORWARD)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z: Vector3 = x.cross(y).normalized()
	mi.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	root.add_child(mi)

## Welded (HardPipe): no clamp, just a low bead where the two ends were joined.
static var _welding := false

static func _ferrule(root: Node3D, at: Vector3, dir: Vector3) -> void:
	if _welding:
		_cyl(root, at - dir * 0.5, at + dir * 0.5, PIPE_R + 0.35, _toon("weld_bead", Color(0.50, 0.48, 0.52), 0.3, 0.5))
		return
	_cyl(root, at - dir * 0.9, at + dir * 0.9, FERRULE_R, _steel())

static func _ball(root: Node3D, at: Vector3, r: float, mat: Material) -> void:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 16
	m.rings = 8
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = at
	root.add_child(mi)

static func _box(root: Node3D, center: Vector3, size: Vector3, basis: Basis, mat: Material) -> void:
	var m := BoxMesh.new()
	m.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.transform = Transform3D(basis, center)
	root.add_child(mi)


# ── part builders ────────────────────────────────────────────────────────────

func _build(job: Dictionary) -> Node3D:
	var root := Node3D.new()
	_welding = job["extra"].get("welded", false)
	var kind: String = job["kind"]
	var state: String = job["state"]
	var ports: Array = []
	for p in job["ports"]:
		ports.append(_p3(p))
	var o := Vector3.ZERO
	var axis: Vector3 = ((ports[1] - ports[0]) as Vector3).normalized() if ports.size() >= 2 else Vector3.RIGHT
	match kind:
		"butterfly_valve":
			for p in ports:
				_cyl(root, o, p, PIPE_R, _steel())
				_ferrule(root, p, ((p - o) as Vector3).normalized())
			# state = "open:<style>" / "shut:<style>"
			var bits: PackedStringArray = state.split(":")
			var is_open: bool = bits[0] == "open"
			var vstyle: String = bits[1] if bits.size() > 1 else "lever"
			var sc: Color = OPEN_GRIP if is_open else SHUT_GRIP
			var sname: String = "grip_open" if is_open else "grip_shut"
			# wafer body between the ferrules, stem toward the viewer
			_cyl(root, o - axis * 1.6, o + axis * 1.6, 4.6, _steel())
			if vstyle in ["collar", "combo"]:
				# bright colour band round the body
				_cyl(root, o - axis * 0.9, o + axis * 0.9, 5.4, _toon(sname, sc))
			var stem_top := Vector3(0, 0, 5.0)
			_cyl(root, o, stem_top, 0.9, _toon("steel_dark", Color(0.42, 0.44, 0.48)))
			# disc direction: ALONG the pipe = open, ACROSS = shut (how brewers read it)
			if job["extra"].get("auto", false):
				_actuator(root, axis)
			var hd: Vector3 = axis if is_open else Vector3(-axis.y, axis.x, 0).normalized()
			# never point down: lower parts draw in front and would hide it
			if (not is_open and hd.y < 0.0) or hd.y < -0.5:
				hd = -hd
			var bas := Basis(hd, Vector3.BACK.cross(hd).normalized(), Vector3.BACK)
			if vstyle.begins_with("x_"):
				_x_handle(root, axis, is_open, vstyle)
			elif vstyle == "window":
				# round position indicator on the stem; its bar shows the disc
				_cyl(root, stem_top, stem_top + Vector3(0, 0, 1.2), 5.6, _steel())
				_cyl(root, stem_top + Vector3(0, 0, 1.0), stem_top + Vector3(0, 0, 1.6), 4.6,
					_toon("dial_face", Color(0.95, 0.94, 0.90)))
				_box(root, stem_top + Vector3(0, 0, 1.9), Vector3(8.4, 2.4, 0.8), bas, _toon(sname, sc))
			else:
				var lever_len := 16.0
				_box(root, stem_top + hd * lever_len * 0.5, Vector3(lever_len, 2.6, 1.4), bas, _steel())
				var grip_mat: Material = _toon(sname, sc) if vstyle in ["lever", "combo"] \
					else _toon("grip_black", Color(0.16, 0.16, 0.17))
				_box(root, stem_top + hd * lever_len * 0.72, Vector3(lever_len * 0.56, 4.4, 2.6), bas, grip_mat)
				if vstyle == "tag" and not is_open:
					# red lockout tag hanging off the lever end
					var tip: Vector3 = stem_top + hd * lever_len * 0.95 + Vector3(0, 0, 1.6)
					_cyl(root, tip, tip + Vector3(2.0, -3.0, 0), 0.4, _toon("steel_dark", Color(0.42, 0.44, 0.48)))
					_box(root, tip + Vector3(2.6, -7.5, 0), Vector3(6.0, 8.0, 0.6), Basis(), _toon("grip_shut", SHUT_GRIP))
					_box(root, tip + Vector3(2.6, -6.4, 0.35), Vector3(6.1, 1.4, 0.2), Basis(),
						_toon("dial_face", Color(0.95, 0.94, 0.90)))
				_ball(root, stem_top, 2.0, _steel())
		"sight_glass_part":
			var a: Vector3 = ports[0]
			var b: Vector3 = ports[1]
			_ferrule(root, a, -axis)
			_ferrule(root, b, axis)
			var ga: Vector3 = a + axis * 1.4
			var gb: Vector3 = b - axis * 1.4
			if state == "wort":
				_cyl(root, ga, gb, 2.6, _toon("wort", WORT, 0.0, 0.2))
			_cyl(root, ga, gb, 3.4, _glass())
			var n := Vector3(-axis.y, axis.x, 0).normalized()
			for off in [n * 3.6, -n * 3.6, Vector3(0, 0, 3.6)]:
				_cyl(root, ga + off, gb + off, 0.5, _steel())
		"t_fitting", "cross_fitting", "manifold_4", "elbow_90":
			for p in ports:
				_cyl(root, o, p, PIPE_R, _steel())
				_ferrule(root, p, ((p - o) as Vector3).normalized())
			_ball(root, o, PIPE_R * 1.25, _steel())
		"keg_coupler":
			var top: Vector3 = ports[0]
			_ferrule(root, top, Vector3.UP)
			_cyl(root, top, o, 1.6, _steel())
			_cyl(root, o + Vector3(0, 2.5, 0), o - Vector3(0, 2.5, 0), 3.2, _toon("steel_dark", Color(0.42, 0.44, 0.48)))
			_box(root, o + Vector3(3.5, 2.8, 0), Vector3(6.0, 1.2, 1.2), Basis(), _steel())
			# NO keg baked under it any more (user 12-18: each coupler showed a fake keg
			# "come off the pallet" while the real coupled kegs filled on the pallet).
			# KegCoupler draws a hose to the REAL keg it's clamped onto instead.
		"drain_hose":
			var top2: Vector3 = ports[0]
			_ferrule(root, top2, Vector3.UP)
			var floor_pt: Vector3 = o - Vector3(0, 16.0, 0)
			_cyl(root, top2, o, 2.0, _toon("rubber", RUBBER))
			_cyl(root, o, floor_pt + Vector3(0, 1.0, 3.0), 2.0, _toon("rubber", RUBBER))
			# floor drain grate the hose drops into
			_box(root, floor_pt + Vector3(0, -1.0, 3.0), Vector3(11.0, 1.0, 9.0), Basis(),
				_toon("grate", Color(0.25, 0.27, 0.30), 0.3, 0.4))
		"brew_hose":
			var hc := _toon("brewhose", BREW_HOSE, 0.0, 0.5)
			_cyl(root, ports[0], ports[1], 2.8, hc)
			_ferrule(root, ports[0], -axis)
			_ferrule(root, ports[1], axis)
		_:
			for i in range(ports.size()):
				var p: Vector3 = ports[i]
				_cyl(root, o, p, PIPE_R, _steel())
				_ferrule(root, p, ((p - o) as Vector3).normalized())
	if (job["extra"] as Dictionary).has("tank"):
		# stub up into the tank's valve + a clamp ring at the tank
		var tp: Vector3 = _p3(job["extra"]["tank"])
		var near: Vector3 = ports[int(job["extra"].get("port", 0))]
		_cyl(root, near, tp, PIPE_R, _steel())
		_ferrule(root, tp, ((tp - near) as Vector3).normalized())
	return root


## An automatic valve's works: a can on the side of the valve that the handle doesn't use.
func _actuator(root: Node3D, axis: Vector3) -> void:
	var down := Vector3(-axis.y, axis.x, 0).normalized()
	if down.y > 0.01 or (absf(down.y) <= 0.01 and down.x < 0.0):
		down = -down
	_cyl(root, Vector3.ZERO, down * 6.0, 1.2, _toon("steel_dark", Color(0.42, 0.44, 0.48)))
	_cyl(root, down * 6.0, down * 14.0, 4.2, _toon("actuator", Color(0.16, 0.36, 0.52)))
	_cyl(root, down * 14.0, down * 15.6, 3.2, _steel())
	_ball(root, down * 10.0 + Vector3(0, 0, 4.2), 1.1, _toon("grip_open", OPEN_GRIP))


func _bake(job: Dictionary) -> void:
	_busy = true
	var piece := _build(job)
	var ext := 8.0
	for p in job["ports"]:
		ext = maxf(ext, (p as Vector2).length() + 8.0)
	if (job["extra"] as Dictionary).has("tank"):
		ext = maxf(ext, (job["extra"]["tank"] as Vector2).length() + 8.0)
	match str(job["kind"]):
		"keg_coupler":
			ext = maxf(ext, 14.0)      # just the coupler head now (no keg under it)
		"drain_hose":
			ext = maxf(ext, 26.0)
		"butterfly_valve":
			ext = maxf(ext, 21.0)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var px: int = int(ceil(ext * 2.0 * RES))
	vp.size = Vector2i(px, px)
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
	vp.add_child(piece)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = ext * 2.0
	var t: float = deg_to_rad(TILT_DEG)
	cam.look_at_from_position(Vector3(0, sin(t), cos(t)) * 200.0, Vector3.ZERO, Vector3.UP)
	cam.near = 1.0
	cam.far = 400.0
	cam.current = true
	vp.add_child(cam)
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	var out: Dictionary = {}
	if img != null and not img.is_empty():
		img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()
		out = {"tex": ImageTexture.create_from_image(img), "half": ext}
	vp.queue_free()
	var key: String = job["key"]
	_cache[key] = out
	for cb in _waiting.get(key, []):
		if (cb as Callable).is_valid():
			(cb as Callable).call()
	_waiting.erase(key)
	_busy = false


## Red X when SHUT, green line along the pipe when OPEN — no dial, no circle.
## Variants: x_big (chunky), x_slim (thin), x_lever (steel shafts, coloured
## grip ends), x_flat (painted flat on the valve body, nothing sticks out).
func _x_handle(root: Node3D, axis: Vector3, is_open: bool, vstyle: String) -> void:
	var n := Vector3(-axis.y, axis.x, 0).normalized()
	var L := 15.0
	var T := 3.2
	var z := 5.0
	match vstyle:
		"x_slim":
			L = 11.0
			T = 2.0
			z = 4.5
		"x_lever":
			L = 16.0
			T = 1.5
		"x_flat":
			L = 9.5
			T = 2.0
			z = 4.9
	var c := Vector3(0, 0, z)
	var red := _toon("grip_shut", SHUT_GRIP)
	var green := _toon("grip_open", OPEN_GRIP)
	if vstyle.begins_with("x_glow") or vstyle == "x_pulse":
		if not is_open:
			for d in [(axis + n).normalized(), (axis - n).normalized()]:
				_box(root, c, Vector3(15.0, 3.2, 1.4), Basis(d, Vector3.BACK.cross(d).normalized(), Vector3.BACK), red)
			_ball(root, c + Vector3(0, 0, 0.4), 2.2, _steel())
			return
		# OPEN: a bright, self-lit green bar with a soft halo — pops off grey steel
		var up: Vector3 = n if n.y >= 0.0 else -n
		if vstyle == "x_glow_up":
			c += up * 6.5           # lifted off the pipe line, on a short stem
			_cyl(root, Vector3(0, 0, z), c, 0.9, _steel())
		var bas := Basis(axis, Vector3.BACK.cross(axis).normalized(), Vector3.BACK)
		_box(root, c - Vector3(0, 0, 0.6), Vector3(22.0, 9.0, 0.4), bas, _halo())
		_box(root, c, Vector3(18.0, 4.0, 1.6), bas, _glow_green())
		return
	var dirs: Array = [axis] if is_open else [(axis + n).normalized(), (axis - n).normalized()]
	var thick: float = 0.5 if vstyle == "x_flat" else 1.4
	for d in dirs:
		var bas := Basis(d, Vector3.BACK.cross(d).normalized(), Vector3.BACK)
		if vstyle == "x_lever":
			_box(root, c, Vector3(L, T, 1.2), bas, _steel())
			for s in [-1.0, 1.0]:
				_box(root, c + d * s * L * 0.38, Vector3(L * 0.26, 3.8, 2.4), bas, green if is_open else red)
		else:
			_box(root, c, Vector3(L, T, thick), bas, green if is_open else red)
	if vstyle != "x_flat":
		_ball(root, c + Vector3(0, 0, 0.4), T * 0.55 + 0.4, _steel())


## Menu picture of a part (parts lists): the same toon art as in the brewery,
## built from the part's own ports. Returns null until baked (cb fires then).
static func icon(key: String, cb: Callable = Callable()) -> Texture2D:
	if DisplayServer.get_name() == "headless":
		return null
	if not _icon_ports.has(key):
		var p: ConnectablePart = ConnectablePart.create_part(key)
		var pts: Array = []
		if p != null:
			p.part_key = key
			pts = p._get_port_positions()
			p.free()
		_icon_ports[key] = pts
	var pts2: Array = _icon_ports[key]
	if pts2.is_empty():
		return null
	var state: String = "open:x_glow_up" if key == "butterfly_valve" else ""
	if _icon_tex.has(key):
		return _icon_tex[key]
	var art: Dictionary = request(key, pts2, state, {}, cb)
	if art.is_empty():
		return null
	# crop to the part itself (the brewery sprite has room around it)
	var img: Image = (art["tex"] as Texture2D).get_image()
	if img.is_compressed() or img.has_mipmaps():
		img.clear_mipmaps()
	var r: Rect2i = img.get_used_rect().grow(6).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var side: int = maxi(r.size.x, r.size.y)
	var sq := Image.create(side, side, false, Image.FORMAT_RGBA8)
	sq.blit_rect(img, r, Vector2i((side - r.size.x) / 2, (side - r.size.y) / 2))
	sq.generate_mipmaps()
	var t := ImageTexture.create_from_image(sq)
	_icon_tex[key] = t
	return t

static var _icon_ports: Dictionary = {}
static var _icon_tex: Dictionary = {}
