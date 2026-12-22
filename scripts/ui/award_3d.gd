# award_3d.gd
# A trophy or medal as a real 3D model that can turn round (AwardWinScreen spins it), with
# an engraved back: GOLD / SILVER / BRONZE, the beer that won it, the event and the year.
#   var a := Award3D.make("Czech FEST", "Won", "Czeck is in the Mail", 2)   # null = no model
#   add_child(a); a.angle = PI      # 0 = front, PI = back; draw a.get_texture()
# Models + where the engraving fits: tools/blender/awards/spin_models.py -> assets/awards/3d/.
extends SubViewport
class_name Award3D

const DIR := "res://assets/awards/3d/"
const FONT := "res://assets/fonts/AlfaSlabOne-Regular.ttf"
## The trophy models are saved in gold: [bright metal, dark metal] for the other two.
const METAL := {"Silver": [Color("#e4e8ee"), Color("#7d858f")], "Bronze": [Color("#d08a4c"), Color("#7a4320")]}
const INK := {"Gold": Color("#5c3208"), "Silver": Color("#343a44"), "Bronze": Color("#3d1c0a")}
const PX := 64                      # font size the text is measured at
const LINE := 1.12                  # line spacing

var angle := 0.0:
	set(v):
		angle = v
		if _turn:
			_turn.rotation.y = v
var lines: Array = []               # the engraved lines, top to bottom (tests read this)

var _turn: Node3D
var _metal := "Gold"

static func model_path(event: String) -> String:
	return DIR + LiveryAwardStamps.slug(event) + ".glb"

static func make(event: String, medal: String, beer: String, year: int) -> Award3D:
	if AwardArt.art_id(event, medal) == "" or not ResourceLoader.exists(model_path(event)):
		return null
	var a := Award3D.new()
	a._build(event, medal, beer, year)
	return a

func _build(event: String, medal: String, beer: String, year: int) -> void:
	size = Vector2i(720, 900)
	transparent_bg = true
	own_world_3d = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_metal = medal if METAL.has(medal) else "Gold"       # winning a FEST is first place: gold
	var cup := AwardArt.is_cup(event)
	_turn = Node3D.new()
	add_child(_turn)
	var model: Node3D = (load(model_path(event)) as PackedScene).instantiate()
	_turn.add_child(model)
	if cup:
		if METAL.has(_metal):
			_recolor(model)
		model.add_child((load(DIR + "rosette_%s.glb" % _metal.to_lower()) as PackedScene).instantiate())
	var box := _bounds(model)
	model.position = -box.get_center()
	model.position.x = 0.0                                # turns about its own middle
	model.position.z = 0.0
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "backs.json"))
	var back: Dictionary = all[LiveryAwardStamps.slug(event)]
	if cup:
		_plate(model, back, "%s · YEAR %d" % [_metal.to_upper(), year], beer)      # (the cup's name is on the front)
	elif back.has("paths"):                               # a pretzel: the writing follows the dough
		var on := {"beer": beer, "event": event.to_upper(), "year": "YEAR %d" % year, "metal": _metal.to_upper()}
		for k in ["metal", "beer", "event", "year"]:
			_along(model, back["paths"][k], float(back["z"]) - 0.004, on[k], 0.3 if k == "beer" else 0.17)
	else:
		_engrave(model, back["rows"], float(back["z"]) - 0.004, _metal.to_upper(), beer, [event.to_upper(), "YEAR %d" % year])
	_studio(box, cup)

func _recolor(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(i)
			var k := ["gold", "golddark"].find(m.resource_name) if m else -1
			if k >= 0:
				var c := m.duplicate() as BaseMaterial3D
				c.albedo_color = METAL[_metal][k]
				mi.set_surface_override_material(i, c)

static func _bounds(n: Node3D) -> AABB:
	var out := AABB()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var t := Transform3D.IDENTITY
		var p: Node = mi
		while p != n:
			t = (p as Node3D).transform * t
			p = p.get_parent()
		var b: AABB = t * mi.get_aabb()
		out = b if out.size == Vector3.ZERO else out.merge(b)
	return out

# ── The engraving ─────────────────────────────────────────────────────────────

## A metal nameplate on the back of a trophy's plinth, deep enough to join a round one.
func _plate(model: Node3D, back: Dictionary, top: String, beer: String) -> void:
	var w: float = back["w"]
	var h: float = back["h"]
	var z: float = float(back["z"])
	for part in [[Vector3(w + 0.06, h + 0.06, 0.45), 0.195, METAL[_metal][1] if METAL.has(_metal) else Color("#a8691c")],
			[Vector3(w, h, 0.05), -0.02, METAL[_metal][0] if METAL.has(_metal) else Color("#ffc64d")]]:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = part[0]
		mi.mesh = b
		mi.material_override = _mat(part[2], 0.34)
		mi.position = Vector3(0, back["y"], z + part[1])
		model.add_child(mi)
	var rows: Array = []
	for i in 21:
		rows.append([float(back["y"]) + h * 0.94 * (i / 20.0 - 0.5), -w * 0.47, w * 0.47])
	_engrave(model, rows, z - 0.047, top, beer, [])

static func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 1.0
	m.roughness = rough
	return m

## Letters on the back, as big as fits inside its outline (`rows`): tries the name on one to
## three lines and a few ways of sharing the room, and keeps the one with the biggest name.
func _engrave(model: Node3D, rows: Array, z: float, top: String, beer: String, small: Array) -> void:
	var font := font_with_fallback()
	var best := {}
	var tail: Array = [small]
	if small.size() > 1:
		tail.append([" · ".join(small)])
	for n in 3:
		for head in [1.3, 0.9, 0.65]:
			for t in tail:
				for foot in [0.6, 0.42]:
					var ls: Array = [[top, head]]
					for part in wrap_name(beer, n + 1):
						ls.append([str(part), 1.0])
					for f in t:
						ls.append([f, foot])
					var got := fit(rows, ls, font)
					if not got.is_empty():
						var score: float = got["size"] * (0.7 + 0.3 * minf(head, 1.1)) * (0.85 + 0.25 * foot)
						if score > best.get("score", 0.0) * 1.04:
							best = got
							best["score"] = score
	lines = best.get("lines", [])
	for l in lines:
		_letters(model, l["text"], l["size"], font, Vector3(l["x"], l["y"], z), 0.0)

func _letters(model: Node3D, text: String, sz: float, font: Font, at: Vector3, tilt: float) -> void:
	var tm := TextMesh.new()
	tm.text = text
	tm.font = font
	tm.font_size = PX
	tm.pixel_size = sz / PX
	tm.depth = 0.02
	tm.curve_step = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = tm
	mi.material_override = _mat(INK[_metal], 0.5)
	mi.material_override.metallic = 0.4
	mi.transform = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.BACK, tilt), at)
	model.add_child(mi)

## One line of text letter by letter along a curve, in the middle of it, at most `big` tall.
func _along(model: Node3D, pts: Array, z: float, text: String, big: float) -> void:
	var font := font_with_fallback()
	var c := Curve2D.new()                                # seen from the back: x runs the other way
	for p in pts:
		c.add_point(Vector2(-p[0], p[1]))
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PX).x / PX
	var sz := minf(big, c.get_baked_length() * 0.97 / wide)
	lines.append({"text": text, "size": sz})
	var start := (c.get_baked_length() - wide * sz) * 0.5
	for i in text.length():
		var a := font.get_string_size(text.left(i), HORIZONTAL_ALIGNMENT_LEFT, -1, PX).x / PX * sz
		var b := font.get_string_size(text.left(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, PX).x / PX * sz
		if text[i] == " ":
			continue
		var mid := start + (a + b) * 0.5
		var p := c.sample_baked(mid)
		var d := c.sample_baked(mid + 0.06) - c.sample_baked(mid - 0.06)
		_letters(model, text[i], sz, font, Vector3(-p.x, p.y, z), d.angle())

static func font_with_fallback() -> Font:
	var f := FontVariation.new()
	f.base_font = load(FONT)
	f.fallbacks = [load("res://assets/fonts/Nunito-Variable.ttf")]        # letters the slab font hasn't got
	return f

## A name split over n lines, as evenly as its words allow.
static func wrap_name(s: String, n: int) -> Array:
	var words := Array(s.split(" ", false))
	if n <= 1 or words.size() < n:
		return [s]
	var best: Array = []
	var width := INF
	for cut in range(1, words.size() - n + 2):
		var rest := wrap_name(" ".join(words.slice(cut)), n - 1)
		var out: Array = [" ".join(words.slice(0, cut))] + rest
		var w := 0
		for l in out:
			w = maxi(w, str(l).length())
		if w < width:
			width = w
			best = out
	return best

## The biggest size (and best height) where every line stays inside the outline.
static func fit(rows: Array, ls: Array, font: Font) -> Dictionary:
	var total := 0.0
	var wide: Array = []
	for l in ls:
		total += l[1] * LINE
		wide.append(font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, PX).x / PX * l[1])
	var lo: float = rows[0][0]
	var hi: float = rows[-1][0]
	var mid := (lo + hi) * 0.5
	var sz := 0.36
	while sz > 0.03:
		var h := total * sz
		var found := {}
		var off := INF
		for i in 41:
			var top := lo + h + (hi - lo - h) * i / 40.0
			if h > hi - lo:
				break
			if absf(top - h * 0.5 - mid) >= off:           # nearest the middle wins
				continue
			var y := top
			var out: Array = []
			for k in ls.size():
				var lh: float = ls[k][1] * LINE * sz
				var a := -9.0
				var b := 9.0
				for r in rows:
					if r[0] <= y - lh * 0.12 and r[0] >= y - lh * 0.88:
						a = maxf(a, r[1])
						b = minf(b, r[2])
				var half := minf(-a, b)                      # every line sits on the medal's middle
				if half * 2.0 < wide[k] * sz or a < -8.0:
					break
				out.append({"text": ls[k][0], "size": ls[k][1] * sz, "x": 0.0, "y": y - lh * 0.5})
				y -= lh
			if out.size() == ls.size():
				found = {"size": sz, "lines": out}
				off = absf(top - h * 0.5 - mid)
		if not found.is_empty():
			return found
		sz *= 0.96
	return {}

# ── Lights and camera ─────────────────────────────────────────────────────────

static var _sky: Sky = null

## A photo studio for the metal to reflect: warm walls and big soft lamps.
static func _studio_sky() -> Sky:
	if _sky:
		return _sky
	var img := Image.create(256, 128, false, Image.FORMAT_RGBAF)
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.28, 0.40, 0.53, 0.64, 1.0])
	ramp.colors = PackedColorArray([Color(1.0, 0.97, 0.9), Color(0.42, 0.38, 0.35), Color(1.0, 0.95, 0.86), Color(0.95, 0.86, 0.74), Color(0.34, 0.26, 0.19), Color(0.1, 0.07, 0.05)])
	for y in 128:
		for x in 256:
			var c := ramp.sample(y / 127.0) * 1.25
			for lamp in [[40, 34, 20, 16, 3.2], [110, 44, 9, 24, 2.2], [176, 30, 24, 13, 3.0], [232, 50, 8, 20, 1.8]]:
				var d := Vector2((x - lamp[0]) / float(lamp[2]), (y - lamp[1]) / float(lamp[3]))
				c += Color(1.0, 0.96, 0.9) * lamp[4] * smoothstep(1.2, 0.8, maxf(absf(d.x), absf(d.y)))
			img.set_pixel(x, y, Color(c, 1.0))
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = ImageTexture.create_from_image(img)
	_sky = Sky.new()
	_sky.sky_material = pano
	_sky.radiance_size = Sky.RADIANCE_SIZE_256
	return _sky

func _studio(box: AABB, cup: bool) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.sky = _studio_sky()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	for l in [[Vector3(-42, -38, 0), 0.9, Color(1, 0.95, 0.86)], [Vector3(-14, 48, 0), 0.35, Color(0.85, 0.92, 1)]]:
		var s := DirectionalLight3D.new()
		s.rotation_degrees = l[0]
		s.light_energy = l[1]
		s.light_color = l[2]
		add_child(s)
	var cam := Camera3D.new()
	cam.fov = 18.0
	var r := maxf(Vector2(box.position.x, box.position.z).length(), Vector2(box.end.x, box.end.z).length())
	var tall := maxf(box.size.y * (1.12 if cup else 1.05), r * 2.0 * size.y / size.x)
	var far := tall * 0.5 / tan(deg_to_rad(9.0)) + r * 0.5
	cam.position = Vector3(0, 0.2 if cup else 0.05, 1).normalized() * far
	cam.near = 1.0
	cam.far = far * 2.0
	add_child(cam)
	cam.look_at_from_position(cam.position, Vector3.ZERO)
