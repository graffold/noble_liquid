# brewery_venue.gd — shared kit for places a brewery sets up outside its door: the FEST
# (FestGrounds) and the everyday beer garden (BreweryGarden). Everything here is dressed
# for ONE brewery: its colour, its emblem sign, and props that suit the kind of place it is.
class_name BreweryVenue
extends Node2D

const ART := "res://assets/fest/"
const GRASS := "res://assets/forest/floors/floor_meadow.png"
const EPOXY := "res://assets/brewery/floor/floor_flake_epoxy.png"
## exterior style → [the prop it puts out, its solid footprint]
const DRESSING := {"industrial": ["spool", Vector2(140, 44)], "modern": ["cube", Vector2(96, 40)], "pub": ["barrels", Vector2(124, 46)],
	"barrel": ["barrels", Vector2(124, 46)], "deco": ["ropes", Vector2(176, 14)], "rustic": ["cart", Vector2(126, 50)]}
const WALKS := {"industrial": "#a9a8a4", "modern": "#c4c6c8", "pub": "#b98f68", "barrel": "#a98a63", "deco": "#8f8791", "rustic": "#c9ad7d"}

var entry: Dictionary = {}        # NpcBreweryCatalog entry of the host
var _meta: Dictionary = {}
var _solid: StaticBody2D
var _lights: Array = []

func _begin() -> void:
	y_sort_enabled = true
	_meta = JSON.parse_string(FileAccess.get_file_as_string(ART + "fest_meta.json"))
	_solid = StaticBody2D.new()
	add_child(_solid)

static func is_cold(month: int) -> bool:
	return month >= 11 or month <= 2

func _cold() -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	return tm != null and is_cold(int(tm.month))

func _accent() -> Color:
	return house_color(entry)

## The one colour a brewery uses for its cloth, flags and signs: its trim, or its wall if
## the trim is grey or cream, or (all grey) a colour of its own that never changes.
static func house_color(e: Dictionary) -> Color:
	if str(e.get("id", "")) == HomeBrewery.ID:       # you picked yours: use it as it is
		return HomeBrewery.color()
	var c := Color(str(e.get("trim", "#c8503c")))
	if c.s < 0.25:
		var w := Color(str(e.get("wall", "#808080")))
		c = w if w.s > 0.45 else Color({"some_last_name": "#46799c", "dangerous_irresponsible": "#c2512e", "somebody_elses": "#c98a2e"}.get(str(e.get("id", "")), "#2f7d78"))
	c.v = clampf(c.v, 0.5, 0.88)
	return c

func _style() -> String:
	return str(entry.get("exterior", "rustic"))

func _walk_color() -> Color:
	return Color(WALKS.get(_style(), "#c9ad7d"))

## The bulbs on the string lights: warm, leaning to the brewery's own colour.
func _bulb() -> Color:
	var a := _accent()
	return Color(1.0, 0.9, 0.62).lerp(Color.from_hsv(a.h, a.s, 1.0), 0.6 if a.s > 0.6 else 0.15)

func _prop(name: String, at: Vector2, tint := Color.WHITE, solid := Vector2.ZERO) -> Node2D:
	var n := Node2D.new()
	n.position = at
	var m: Dictionary = _meta[name]
	for suffix in ["", "_tint"]:
		if not ResourceLoader.exists(ART + name + suffix + ".png"):
			continue
		var s := Sprite2D.new()
		s.texture = load(ART + name + suffix + ".png")
		s.centered = false
		s.offset = -Vector2(float(m["anchor"][0]), float(m["anchor"][1]))
		s.scale = Vector2(0.5, 0.5)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		if suffix != "":
			s.name = "Cloth"
			s.modulate = tint
		n.add_child(s)
	add_child(n)
	if solid != Vector2.ZERO:
		_block(Rect2(at + Vector2(-solid.x * 0.5, -solid.y), solid))
	return n

func _block(r: Rect2) -> void:
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = r.size
	cs.shape = rs
	cs.position = r.get_center()
	_solid.add_child(cs)

func _label(text: String, at: Vector2, px: int, col := Color(0.97, 0.94, 0.86), parent: Node = self) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.03, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(400, 0)
	l.position = at - Vector2(200, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _poly(r: Rect2, tex: String, col: Color, z: int, sc := 1.0) -> void:
	var p := Polygon2D.new()
	p.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	p.color = col
	if tex != "":
		p.texture = load(tex)
		p.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		p.texture_scale = Vector2(sc, sc)
	p.z_index = z
	add_child(p)

## A brewery's round picture sign, `px` across, centred on `at`.
func _emblem(e: Dictionary, at: Vector2, px: float, parent: Node = self) -> Sprite2D:
	var path := ART + "emblem_%s.png" % str(e.get("id", ""))
	if not ResourceLoader.exists(path):
		return null
	var s := Sprite2D.new()
	s.texture = load(path)
	s.scale = Vector2.ONE * px / (s.texture.get_width() * 0.97)
	s.position = at
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(s)
	if str(e.get("id", "")) == HomeBrewery.ID:       # blank plaque, rim in your colour, your logo on it
		var rim := Sprite2D.new()
		rim.texture = load(ART + "emblem_player_tint.png")
		rim.texture_filter = s.texture_filter
		rim.modulate = HomeBrewery.color()
		s.add_child(rim)
		HomeBrewery.dress_plaque(s, s.texture.get_width() * 0.485)
	return s

## The brewery's emblem and name on a post.
func _signpost(at: Vector2, with_name := false) -> void:
	var n := _prop("signpost", at, Color.WHITE, Vector2(66, 18))
	_emblem(entry, Vector2(0, -136), 88.0, n)
	if with_name:
		_label(str(entry.get("name", "")), Vector2(0, -206), 16, _accent().lerp(Color(1, 0.97, 0.88), 0.75), n)

func _flag(at: Vector2) -> void:
	var n := _prop("flag", at, _accent(), Vector2(26, 12))
	if _mine("flag"):
		FestLook.dress(n, "flag")
	else:
		_emblem(entry, Vector2(21, -96), 32.0, n)

## Your place, and you designed this piece yourself (FestLook)?
func _mine(piece: String) -> bool:
	return str(entry.get("id", "")) == HomeBrewery.ID and FestLook.has(piece)

## The gate: the brewery's name, the fest, the emblem on top. Your own gate sign replaces the name.
func _gate_arch(at: Vector2, fest_name: String) -> Node2D:
	var arch := _prop("arch", at, _accent())
	if _mine("arch"):
		FestLook.dress(arch, "arch")
		_label(fest_name, Vector2(0, -88), 15, Color(1, 0.92, 0.72), arch)
	else:
		_label(str(entry.get("name", "")), Vector2(0, -131), 19, Color(1, 0.97, 0.88), arch)
		_label(fest_name, Vector2(0, -107), 13, Color(1, 0.92, 0.72), arch)
	_emblem(entry, Vector2(0, -176), 76.0, arch)
	return arch

func _dressing(at: Vector2) -> void:
	var d: Array = DRESSING.get(_style(), DRESSING["rustic"])
	_prop(d[0], at, _accent(), d[1])

## What only this brewery would have out: chickens, picnic blankets …
func _extras(places: Array) -> void:
	match str(entry.get("id", "")):
		"odd_chirping":
			for i in places.size() * 2:
				var c := _prop("chicken", places[i % places.size()] + Vector2(randf_range(-60, 60), randf_range(-24, 24)))
				c.scale.x = -1.0 if randf() < 0.5 else 1.0
				_peck(c)
		"barn_again":
			for i in places.size():
				_blanket(places[i], [Color("#b5443a"), Color("#3f6d7a"), Color("#d08a2e")][i % 3])

func _peck(c: Node2D) -> void:
	var home := c.position
	var tw := c.create_tween().set_loops()
	for i in 5:
		var to := home + Vector2(randf_range(-55, 55), randf_range(-24, 24))
		tw.tween_interval(randf_range(0.6, 3.0))
		tw.tween_callback(func(): c.scale.x = -1.0 if to.x < c.position.x else 1.0)
		tw.tween_property(c, "position", to, randf_range(0.6, 1.5))
		for k in 2:
			tw.tween_property(c, "rotation", 0.35, 0.1)
			tw.tween_property(c, "rotation", 0.0, 0.14)

func _blanket(at: Vector2, col: Color) -> void:
	var n := Node2D.new()
	n.position = at
	n.z_index = -14
	n.draw.connect(func():
		n.draw_rect(Rect2(-58, -36, 116, 72), Color(0, 0, 0, 0.18))
		for x in 8:
			for y in 5:
				n.draw_rect(Rect2(-60 + x * 15, -39 + y * 15, 15, 15), Color("#f5eedd") if (x + y) % 2 else col))
	add_child(n)

func _wires(runs: Array) -> void:
	var wires := Node2D.new()
	wires.z_index = 40
	add_child(wires)
	var bulb := _bulb()
	wires.draw.connect(func():
		for r in runs:
			var a: Vector2 = r[0]
			var b: Vector2 = r[1]
			var n := maxi(6, int(a.distance_to(b) / 34.0))
			var pts := PackedVector2Array()
			for k in n + 1:
				var f := float(k) / n
				pts.append(a.lerp(b, f) + Vector2(0, sin(f * PI) * minf(44.0, a.distance_to(b) * 0.1)))
			wires.draw_polyline(pts, Color(0.16, 0.12, 0.1, 0.85), 1.5, true)
			for k in range(1, n):
				var q := pts[k] + Vector2(0, 4)
				wires.draw_circle(q, 7.0, Color(bulb, 0.22))
				wires.draw_circle(q, 3.0, bulb.lightened(0.35)))

func _glow_tex() -> GradientTexture2D:
	var g := GradientTexture2D.new()
	g.width = 256
	g.height = 256
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color.WHITE)
	g.gradient.set_color(1, Color(0, 0, 0, 0))
	return g

## Warm pools of light; they come up after dark.
func _light_pools(at: Array, size := 4.2) -> void:
	var g := _glow_tex()
	for p in at:
		var l := PointLight2D.new()
		l.texture = g
		l.texture_scale = size
		l.color = Color(1.0, 0.82, 0.55).lerp(_bulb(), 0.3)
		l.position = p
		l.energy = 0.0
		add_child(l)
		_lights.append(l)

func _update_lights() -> void:
	var dn = get_node_or_null("/root/DayNightCycle")
	var dark: float = dn.night_amount() if dn else 0.0
	for l in _lights:
		l.energy = dark * 0.5

func _ground(r: Rect2) -> void:
	if _cold():
		_ground_shader(r, -18, 1.0)
	else:
		_poly(r, GRASS, Color.WHITE, -18, 2.0)

## The outside map's own ground, flat and dry. snow: -1 = whatever today's weather is, 0 to 1.
func _ground_shader(r: Rect2, z: int, snow := -1.0) -> ShaderMaterial:
	var c := ColorRect.new()
	c.position = r.position
	c.size = r.size
	c.z_index = z
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color(0.4, 0.0, 0.0))
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/outside_ground.gdshader")
	m.set_shader_parameter("data_tex", ImageTexture.create_from_image(img))
	m.set_shader_parameter("grid_size", Vector2.ONE)
	m.set_shader_parameter("rect_origin", r.position)
	m.set_shader_parameter("rect_size", r.size)
	m.set_shader_parameter("snow", snow_today(self) if snow < 0.0 else snow)
	c.material = m
	add_child(c)
	return m

static func snow_today(n: Node) -> float:
	var wm = n.get_node_or_null("/root/WeatherManager")
	return 1.0 if wm and int(wm.condition) == int(wm.Condition.SNOW) else 0.0

func _paths(rects: Array) -> void:
	var walk := _walk_color()
	if _cold():
		walk = walk.lerp(Color("#9a9ea3"), 0.4)
	for r in rects:
		_poly(r.grow(5), "", walk.darkened(0.25), -17)
	for r in rects:
		_poly(r, EPOXY, walk, -16, 2.0)

# ── People ────────────────────────────────────────────────────────────────────

func _random_look(rng: RandomNumberGenerator, outfit := "") -> CharacterAppearance:
	if rng.seed == 0 or outfit in ["bibapron", "chefapron", "workjacket", "flannel", "tank", "overalls"]:
		rng.randomize()
	var a := CharacterAppearance.new()
	var one := func(list: Array): return list[rng.randi() % list.size()]
	a.body = one.call(["masc", "fem"])
	a.skin_color = Color(one.call(["#f2d3b8", "#e8b07f", "#cf9a63", "#c68a5a", "#8d5a34", "#5c3520"]))
	a.hairstyle = one.call(["short", "long", "ponytail", "bun", "afro", "braids", "sidepart", "dreads", "bob", "pixie", "wavy", "messy", "fade", "curls", "buzz", "locs", "bald"])
	a.hat = one.call(["none", "none", "none", "none", "beanie", "flatcap", "brewcap", "bandana"])
	a.facial_hair = one.call(["none", "stubble", "mustache", "goatee", "full"]) if a.body == "masc" else "none"
	a.accessory = one.call(["none", "none", "none", "glasses", "shades", "earring", "freckles"])
	a.hair_color = Color(one.call(["#241d1b", "#4a2a15", "#6b3f22", "#b5561f", "#d9b36a", "#9a9a9a", "#2aa39a", "#a83f5c"]))
	a.outfit = outfit if outfit != "" else one.call(["tee", "striped", "flannel", "tank", "hoodie", "blouse", "printshirt", "henley", "overalls"])
	a.shirt_color = Color(one.call(["#a8433f", "#3f6d7a", "#4e6b3c", "#d08a2e", "#6b4a86", "#e2d3b0", "#2f3b52", "#c2603a", "#5f86a8", "#d98ca0"]))
	a.accent_color = Color(one.call(["#f5efe0", "#e8b04a", "#22252b", "#c7b48c"]))
	a.pants_color = Color(one.call(["#3c4552", "#22252b", "#6b6252", "#3a5464", "#7a5a3c"]))
	a.shoe_color = Color(one.call(["#4a3526", "#241b12", "#d9d4c8"]))
	return a

func _person(look: CharacterAppearance) -> AnimatedSprite2D:
	var v := AnimatedSprite2D.new()
	v.sprite_frames = CharacterBuilder.build_frames(look)
	v.offset = CharacterBuilder.SPRITE_OFFSET
	v.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	v.scale = Vector2(2, 2)
	v.play("idle_down")
	return v

func _guest_node(info: Dictionary, look: CharacterAppearance) -> FestGuest:
	var g := FestGuest.new()
	g.setup(info, look, CharacterBuilder.build_frames(look))
	add_child(g)
	return g
