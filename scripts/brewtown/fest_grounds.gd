# fest_grounds.gd — the festival outside the host brewery (FEST DAY).
#
# Tents where the brewers pour, the judges' table, a stage with a band, tables,
# string lights, and a crowd that queues, orders, drinks and talks about it. Lines
# are honest: the better a beer is, the more people want it, so a look round tells
# you who's strong today. Anyone holding YOUR beer wears a gold tag; ask them about it.
#
# Local coordinates: (0,0) = the host's front door, y runs down to the gate.
#   var g := FestGrounds.new(); g.setup(scene); world.add_child(g)
# Walk-up places are in `stations`; focus() says what the player would use now.
# (Hosting your own FEST can use the same grounds.)
class_name FestGrounds
extends Node2D

const HALF_W := 1010.0
const DEPTH := 1240.0
const GATE := Vector2(0, 1060)
const ART := "res://assets/fest/"
const CROWD := 60
const MAX_BUBBLES := 7
const HOST_AT := Vector2(-170, 240)
const MINE_AT := Vector2(170, 240)
const BOOTHS := [Vector2(-410, 240), Vector2(410, 240), Vector2(-650, 240), Vector2(650, 240), Vector2(-890, 240), Vector2(890, 240),
	Vector2(-890, 880), Vector2(-650, 880)]
const FOOD_AT := Vector2(-410, 880)
const JUDGES_AT := Vector2(-190, 880)
const STAGE_AT := Vector2(610, 890)
const TABLES := [["hightop", -890, 470], ["picnic", -650, 520], ["hightop", -395, 470], ["picnic", -215, 620], ["hightop", 215, 470], ["picnic", 400, 600],
	["hightop", 650, 470], ["picnic", 890, 570], ["hightop", -890, 680], ["hightop", -400, 700], ["hightop", 650, 660], ["hightop", 210, 1100],
	["picnic", -420, 1120], ["hightop", -700, 1120], ["hay", 930, 1215], ["hay", -905, 1090]]
const AISLES := [-770.0, -530.0, 0.0, 530.0, 770.0]
const LANES := [335.0, 775.0]
const CROSSINGS := [-770.0, -530.0, 0.0]      # gaps between the lower tents
const POLES := [Vector2(-530, 400), Vector2(-90, 400), Vector2(90, 400), Vector2(530, 400), Vector2(-530, 760), Vector2(-90, 760), Vector2(90, 760), Vector2(530, 760)]

var stations: Array = []          # {kind, brewery, at (local), label}
var guests: Array = []            # FestGuest
var brewers: Array = []           # the other brewers' NPCs, in tent order
var tents: Dictionary = {}        # brewery ("You" = yours) → {at, line, style, color, pull, serve}
var spots: Array = []             # {at, look, by}: places to stand with a beer
var gathered := false             # everyone's at the stage for the awards

var _meta: Dictionary = {}
var _scene                        # NpcBreweryScene
var _looks: Array = []
var _fd
var _judge_t := 3.0
var _tag: Label
var _solid: StaticBody2D
var _tally: Label
var _lights: Array = []

func setup(scene) -> void:
	_scene = scene
	y_sort_enabled = true

func _ready() -> void:
	_fd = get_node("/root/FestDay")
	_meta = JSON.parse_string(FileAccess.get_file_as_string(ART + "fest_meta.json"))
	_solid = StaticBody2D.new()
	add_child(_solid)
	_build_ground()
	_build_edges()
	_build_tents()
	_build_places()
	_build_tables()
	_build_lights()
	_build_crowd()
	_tag = _label("", Vector2.ZERO, 15, Color(1.0, 0.88, 0.5))
	_tag.z_index = 60
	_tag.visible = false

# ── Building ──────────────────────────────────────────────────────────────────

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

func _is_winter() -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	return tm != null and tm.season_for_month(int(tm.month)) == tm.Season.WINTER

func _build_ground() -> void:
	var lawn := Rect2(-HALF_W - 420, 12, HALF_W * 2.0 + 840, DEPTH + 420.0)   # runs on past the fence
	var grass := "res://assets/forest/floors/floor_meadow.png"
	var path := "res://assets/brewery/floor/floor_flake_epoxy.png"
	var walk := Color("#c9ad7d")
	if _is_winter():
		_poly(lawn, "", Color("#dfe6ea"), -18)
		_poly(lawn, grass, Color(1, 1, 1, 0.13), -18, 2.0)
		walk = Color("#a99a86")
	else:
		_poly(lawn, grass, Color.WHITE, -18, 2.0)
	for r in [Rect2(-62, 12, 124, DEPTH + 60.0), Rect2(-HALF_W + 40, 262, HALF_W * 2.0 - 80, 96), Rect2(-HALF_W + 40, 902, HALF_W * 2.0 - 80, 96)]:
		_poly(r.grow(5), "", walk.darkened(0.25), -17)
	for r in [Rect2(-62, 12, 124, DEPTH + 60.0), Rect2(-HALF_W + 40, 262, HALF_W * 2.0 - 80, 96), Rect2(-HALF_W + 40, 902, HALF_W * 2.0 - 80, 96)]:
		_poly(r, path, walk, -16, 2.0)

## Fence all round (a gap at the host's door and at the gate).
func _build_edges() -> void:
	var fence := Node2D.new()
	fence.z_index = -15
	add_child(fence)
	fence.draw.connect(func():
		var wood := Color("#7a5230")
		for x in [-HALF_W, HALF_W]:
			fence.draw_rect(Rect2(x - 3, 20, 6, DEPTH + 30), wood)
		for y in [DEPTH + 26, DEPTH + 40]:
			fence.draw_rect(Rect2(-HALF_W, y, HALF_W - 130, 5), wood)
			fence.draw_rect(Rect2(130, y, HALF_W - 130, 5), wood)
		var x := -HALF_W
		while x <= HALF_W:
			if absf(x) >= 129.0:
				fence.draw_rect(Rect2(x - 4, DEPTH + 14, 8, 42), wood.lightened(0.12))
			x += 88.0)
	_block(Rect2(-HALF_W - 20, 0, 20, DEPTH + 60))
	_block(Rect2(HALF_W, 0, 20, DEPTH + 60))
	_block(Rect2(-HALF_W, -8, HALF_W - 55, 16))
	_block(Rect2(55, -8, HALF_W - 55, 16))
	_block(Rect2(-HALF_W, DEPTH + 30, HALF_W - 130, 20))
	_block(Rect2(130, DEPTH + 30, HALF_W - 130, 20))
	var arch := _prop("arch", Vector2(0, DEPTH + 40), _accent())
	_label(str(_fd.fest), Vector2(0, -125), 24, Color(1, 0.97, 0.88), arch)
	arch.z_index = 6          # you walk in under it
	for x in [-135.0, 135.0]:
		_block(Rect2(x - 12, DEPTH + 24, 24, 16))
	for p in [Vector2(-300, 1235), Vector2(300, 1235)]:
		_prop("planter", p, Color.WHITE, Vector2(36, 16))

func _accent() -> Color:
	return Color(str(_scene.entry.get("trim", "#c8503c"))) if _scene else Color("#c8503c")

## A tent cloth colour that still reads as a colour next to the cream stripes.
static func tent_color(e: Dictionary, i: int) -> Color:
	var c := Color(str(e.get("trim", "#c8503c")))
	if c.s < 0.25:
		c = Color(["#b5443a", "#2f7d78", "#d08a2e", "#4f6fa8", "#6b8f3c", "#8a4f86", "#c2603a", "#3f7f9e", "#a83f5c"][i % 9])
	c.v = clampf(c.v, 0.45, 0.85)
	return c

func _add_tent(brewery: String, at: Vector2, color: Color, title: String, style: String, quality: float) -> Node2D:
	_prop("kegs", at + Vector2(62, -72))
	var t := _prop("tent", at, color, Vector2(176, 62))
	_label(title, Vector2(0, -212), 15, Color(1, 0.97, 0.88), t)
	var srm := 6.0
	var st = BeerStyleDatabase.get_style(style)
	if st:
		srm = (st.srm_min + st.srm_max) * 0.5
	tents[brewery] = {"at": at, "line": [], "style": style, "color": load("res://scripts/taproom/bar_pint_rail.gd")._srm_to_color(srm),
		"quality": quality, "pull": pow(clampf((quality - 55.0) / 20.0, 0.25, 2.2), 1.6), "serve": randf_range(0.5, 3.0), "node": t}
	return t

func _build_tents() -> void:
	var host: String = _fd.host
	var hr: Dictionary = _fd.row_of(host)
	_add_tent(host, HOST_AT, tent_color(_scene.entry if _scene else {}, 0), "%s  ·  host" % host, str(hr.get("style", "")), float(hr.get("est", 78.0)))
	_station("host", HOST_AT, "Talk to the host", host)
	if _scene:
		_scene.brewer_npc.global_position = to_global(HOST_AT + Vector2(-38, -46))
		_still(_scene.brewer_npc)
	var i := 0
	for nm in _fd.attendees:
		if str(nm) == host or i >= BOOTHS.size():
			continue
		var e := NpcBreweryCatalog.by_name(str(nm))
		var r: Dictionary = _fd.row_of(str(nm))
		_add_tent(str(nm), BOOTHS[i], tent_color(e, i + 1), str(nm), str(r.get("style", "")), float(r.get("est", 74.0)))
		_station("booth", BOOTHS[i], str(nm), str(nm))
		if _scene and not e.is_empty():
			var npc = _scene._spawn_person(e, to_global(BOOTHS[i] + Vector2(-38, -46)))
			if npc:
				_still(npc)
				brewers.append(npc)
		i += 1
	_build_my_tent()

## Your tent: a volunteer pours the beer you entered.
func _build_my_tent() -> void:
	var gm = get_node_or_null("/root/GameManager")
	var mine: Dictionary = _fd.my_entry()
	var bname := str(gm.get("brewery_name")) if gm and str(gm.get("brewery_name")) not in ["", "<null>"] else "Your brewery"
	var t := _add_tent("You", MINE_AT, Color("#d9a02e"), "★ %s ★" % bname, str(mine.get("style", "")), float(mine.get("quality", 0.0)))
	_station("mine", MINE_AT, "Your tent", "You")
	if mine.is_empty():
		tents.erase("You")
		_label("(you didn't bring a beer)", Vector2(0, -76), 12, Color(0.9, 0.86, 0.76), t)
		return
	tents["You"]["color"] = load("res://scripts/taproom/bar_pint_rail.gd")._srm_to_color(float(mine["srm"])) if float(mine["srm"]) > 0.0 else tents["You"]["color"]
	var helper := _person(_random_look(RandomNumberGenerator.new(), "bibapron"))
	helper.position = MINE_AT + Vector2(-38, -46)
	add_child(helper)
	_tally = _label("", Vector2(0, -190), 13, Color(1.0, 0.9, 0.55), t)
	_show_can(t, str(mine["brand"]))

## Your beer's own can or bottle on the counter, if it has a label.
func _show_can(tent: Node2D, brand: String) -> void:
	var liv := TaproomWallDecor.recipe_livery(brand)
	if liv.is_empty() or DisplayServer.get_name() == "headless":
		return
	var tex: Texture2D = await LiveryLogoLibrary.rasterize_container(liv, 220)
	if tex == null or not is_instance_valid(tent):
		return
	var s := Sprite2D.new()
	s.texture = tex
	s.scale = Vector2.ONE * 34.0 / tex.get_height()
	s.position = Vector2(66, -52)
	tent.add_child(s)

func _station(kind: String, at: Vector2, label: String, brewery := "") -> void:
	stations.append({"kind": kind, "brewery": brewery, "at": at + Vector2(0, 26), "label": label})

func _build_places() -> void:
	var c := _accent()
	var food := _prop("tent", FOOD_AT, Color("#c98a3a"), Vector2(176, 62))
	_label("🥨 Pretzels & water", Vector2(0, -212), 15, Color(1, 0.97, 0.88), food)
	_station("food", FOOD_AT, "Pretzels & water")
	var baker := _person(_random_look(RandomNumberGenerator.new(), "chefapron"))
	baker.position = FOOD_AT + Vector2(-38, -46)
	add_child(baker)
	for x in [-68.0, 0.0, 68.0]:                    # three judges behind their table
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%s|%d|judge%d" % [_fd.fest, _fd.year, int(x)])
		var j := _guest_node(FestTalk.new_guest(900, rng), _random_look(rng, "vest"))
		j.position = JUDGES_AT + Vector2(x, -44)
		j.add_to_group("fest_judges")
	var jt := _prop("judges", JUDGES_AT, c, Vector2(206, 40))
	_label("JUDGES", Vector2(0, -21), 12, Color(0.25, 0.16, 0.1), jt).add_theme_constant_override("outline_size", 0)
	_station("judges", JUDGES_AT, "The judges' table")
	var stage := _prop("stage", STAGE_AT, c, Vector2(446, 96))
	_label("🏆 %s 🏆" % _fd.fest, Vector2(0, -172), 26, Color(1, 0.97, 0.88), stage)
	_station("stage", STAGE_AT, "The stage")
	for i in 3:                                     # the band
		var m := _guest_node(FestTalk.new_guest(800 + i, RandomNumberGenerator.new()), _random_look(RandomNumberGenerator.new(), ["flannel", "tank", "overalls"][i]))
		remove_child(m)
		stage.add_child(m)
		m.position = [Vector2(-104, -62), Vector2(0, -58), Vector2(104, -62)][i]
		m.state = "watch"
		m.add_to_group("fest_band")
	var board := _prop("board", Vector2(118, 1190), Color.WHITE, Vector2(44, 18))
	_label("TODAY", Vector2(0, -56), 12, Color(0.95, 0.95, 0.9), board)
	_station("board", Vector2(118, 1190), "Festival guide")
	var buyer := _person(_random_look(RandomNumberGenerator.new(), "workjacket"))
	buyer.position = Vector2(-225, 1150)
	add_child(buyer)
	_label("📇 Bar buyer", buyer.position + Vector2(0, 32), 12)
	stations.append({"kind": "buyer", "brewery": "", "at": Vector2(-225, 1160), "label": "Talk to the bar buyer"})
	if _scene:                                      # inside: the host's own bar
		stations.append({"kind": "bar", "brewery": _fd.host, "at": to_local(_scene.bar_spot), "label": "The host's bar"})

func _build_tables() -> void:
	for t in TABLES:
		var at := Vector2(t[1], t[2])
		var kind: String = t[0]
		_prop(kind, at, Color.WHITE, {"hightop": Vector2(44, 26), "picnic": Vector2(122, 56), "hay": Vector2(80, 30)}[kind])
		var dx: float = {"hightop": 44.0, "picnic": 80.0, "hay": 58.0}[kind]
		var up: float = {"hightop": -52.0, "picnic": -92.0, "hay": -58.0}[kind]
		for o in [Vector2(-dx, -14), Vector2(dx, -14), Vector2(-14, 14), Vector2(18, up)]:
			spots.append({"at": at + o, "look": -o, "by": null, "kind": "table"})
	for i in 14:                                    # in front of the band
		spots.append({"at": STAGE_AT + Vector2(-180 + (i % 7) * 60 + (i / 7) * 24, 52 + (i / 7) * 46), "look": Vector2.UP, "by": null, "kind": "stage"})

func _build_lights() -> void:
	for p in POLES:
		_prop("pole", p, Color.WHITE, Vector2(16, 12))
	var wires := Node2D.new()
	wires.z_index = 40
	add_child(wires)
	var runs: Array = []
	for pair in [[0, 1], [2, 3], [4, 5], [6, 7], [1, 2], [5, 6], [0, 4], [3, 7], [1, 6], [2, 5]]:
		runs.append([POLES[pair[0]] + Vector2(0, -128), POLES[pair[1]] + Vector2(0, -128)])
	for x in [-1.0, 1.0]:
		runs.append([Vector2(530 * x, 272), Vector2(1000 * x, 250)])
		runs.append([Vector2(530 * x, 632), Vector2(1000 * x, 600)])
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
				wires.draw_circle(q, 7.0, Color(1.0, 0.85, 0.45, 0.22))
				wires.draw_circle(q, 3.0, Color(1.0, 0.93, 0.68)))
	var g := GradientTexture2D.new()                # warm pools of light after dark
	g.width = 256
	g.height = 256
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color.WHITE)
	g.gradient.set_color(1, Color(0, 0, 0, 0))
	for p in [Vector2(-650, 260), Vector2(0, 300), Vector2(650, 260), Vector2(-600, 800), Vector2(0, 760), Vector2(610, 860), Vector2(0, 1130)]:
		var l := PointLight2D.new()
		l.texture = g
		l.texture_scale = 4.2
		l.color = Color(1.0, 0.82, 0.55)
		l.position = p
		l.energy = 0.0
		add_child(l)
		_lights.append(l)

# ── People ────────────────────────────────────────────────────────────────────

func _still(npc: Node) -> void:                    # behind a counter: no wandering, the tent does the talking
	npc.set("walk_speed", 0.0)
	npc.set("collision_mask", 0)                   # the counter would push them out into the line
	npc.set("collision_layer", 0)
	npc.set_process_unhandled_input(false)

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

## The crowd starts mid-festival: some in line, some drinking, some by the stage.
func _build_crowd() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in CROWD:
		var g := _guest_node(FestTalk.new_guest(i, rng), _random_look(rng))
		guests.append(g)
		g.arrived.connect(_on_arrived)
		g.talk_in = rng.randf_range(0.5, 8.0)
		if i % 5 < 3:
			_send_to_tent(g, _choose_tent(g))
			if g.booth != "":
				g.position = g._path[-1]
				g._path = []
		else:
			var b := _choose_tent(g)
			if b != "":
				_hand_beer(g, b, false)
			_send_to_spot(g, "stage" if i % 5 == 4 else "table")
			if g.spot >= 0:
				g.position = spots[g.spot]["at"]
				g._path = []
				g.timer = rng.randf_range(4.0, 16.0)
				g.fill = rng.randf_range(0.3, 1.0)

# ── Getting around ────────────────────────────────────────────────────────────

static func _near(x: float, xs: Array) -> float:
	var best: float = xs[0]
	for v in xs:
		if absf(v - x) < absf(best - x):
			best = v
	return best

## Walk between two spots along the paths, round the tents and tables.
static func route(a: Vector2, b: Vector2) -> Array:
	var south_a := a.y > 890.0
	var south_b := b.y > 890.0
	if south_a and south_b:
		return [b]
	if south_a != south_b:
		var gx := _near((a.x + b.x) * 0.5, CROSSINGS) + randf_range(-14, 14)
		var up := Vector2(gx, LANES[1])
		var down := Vector2(gx, 950.0)
		return ([down, up] + route(up, b)) if south_a else (route(a, up) + [down, b])
	var ax := _near(a.x, AISLES) + randf_range(-16, 16)
	var bx := _near(b.x, AISLES) + randf_range(-16, 16)
	if absf(a.y - b.y) < 40.0 and (a.y < 400.0 or a.y > 740.0):
		return [b]
	if absf(ax - bx) < 60.0:
		return [Vector2(ax, a.y), Vector2(ax, b.y), b]
	var lane: float = LANES[0] if a.y + b.y < LANES[0] + LANES[1] else LANES[1]
	lane += randf_range(-12, 12)
	return [Vector2(ax, a.y), Vector2(ax, lane), Vector2(bx, lane), Vector2(bx, b.y), b]

func _leave_spot(g: FestGuest) -> void:
	if g.spot >= 0:
		spots[g.spot]["by"] = null
	g.spot = -1

func _send_to_spot(g: FestGuest, kind: String) -> void:
	_leave_spot(g)
	var free: Array = []
	for i in spots.size():
		if spots[i]["by"] == null and spots[i]["kind"] == kind:
			free.append(i)
	if free.is_empty():
		if kind == "stage":
			_send_to_spot(g, "table")
		else:
			g.state = "drink"
			g.timer = 6.0
		return
	if kind == "table":                              # most people settle fairly close by
		free.sort_custom(func(p, q): return g.position.distance_to(spots[p]["at"]) < g.position.distance_to(spots[q]["at"]))
		free = free.slice(0, 9)
	var s: int = free[randi() % free.size()]
	g.spot = s
	spots[s]["by"] = g
	g.walk(route(g.position, spots[s]["at"]), "watch" if kind == "stage" else "drink")

func _choose_tent(g: FestGuest) -> String:
	var total := 0.0
	var w: Dictionary = {}
	for b in tents:
		var n: int = tents[b]["line"].size()
		if n >= 6:
			continue
		w[b] = float(tents[b]["pull"]) * (0.45 if g.tried.has(b) and g.tried[b] < 7.0 else 1.0) * (1.0 - n * 0.1)
		total += w[b]
	var roll := randf() * total
	for b in w:
		roll -= w[b]
		if roll <= 0.0:
			return b
	return "" if w.is_empty() else str(w.keys()[0])

func _line_pos(b: String, i: int) -> Vector2:
	return tents[b]["at"] + Vector2(8.0 * (1 if i % 2 else -1), 20.0 + i * 31.0)

func _send_to_tent(g: FestGuest, b: String) -> void:
	if b == "":
		_send_to_spot(g, "table")
		return
	_leave_spot(g)
	_leave_line(g)
	g.put_down()
	g.booth = b
	tents[b]["line"].append(g)
	g.walk(route(g.position, _line_pos(b, tents[b]["line"].size() - 1)), "line")

func _leave_line(g: FestGuest) -> void:
	if g.booth != "":
		tents[g.booth]["line"].erase(g)
		_close_up(g.booth)
	g.booth = ""

func _close_up(b: String) -> void:                  # everyone takes a step forward
	var line: Array = tents[b]["line"]
	for i in line.size():
		var q: FestGuest = line[i]
		if q.state == "line":
			q.walk([_line_pos(b, i)], "line")
		elif q.state == "walk" and not q._path.is_empty():
			q._path[-1] = _line_pos(b, i)

func _on_arrived(g: FestGuest) -> void:
	match g.state:
		"line":
			g.face(Vector2.UP)
		"drink":
			g.timer = randf_range(10.0, 19.0)
			g.face(spots[g.spot]["look"] if g.spot >= 0 else Vector2.DOWN)
		"watch":
			g.timer = randf_range(14.0, 28.0)
			g.face(Vector2.UP)

func _hand_beer(g: FestGuest, b: String, count := true) -> void:
	var t: Dictionary = tents[b]
	g.take_beer(b, str(t["style"]), t["color"])
	var score := FestTalk.rate(g.info, _fd.my_entry() if b == "You" else {"brand": b, "quality": t["quality"]})
	g.tried[b] = score
	if b == "You":
		_fd.note_pour(int(g.info["id"]), score)
	if count:
		_leave_line(g)

## Ask someone to go and try your beer.
func invite(g: FestGuest) -> bool:
	if not tents.has("You"):
		return false
	_send_to_tent(g, "You")
	return true

func rush(n: int) -> void:                          # you're pouring: word gets round
	var free := guests.filter(func(g): return g.booth == "" and g.cup_from != "You")
	free.shuffle()
	for g in free.slice(0, n):
		if tents.has("You") and tents["You"]["line"].size() < 8:
			_send_to_tent(g, "You")

## Awards: everybody to the stage.
func gather(you_won: bool) -> void:
	gathered = true
	for i in guests.size():
		var g: FestGuest = guests[i]
		_leave_line(g)
		_leave_spot(g)
		g.walk(route(g.position, STAGE_AT + Vector2(-330 + (i % 11) * 58 + (i / 11) * 18, 48 + (i / 11) * 44)), "watch")
		g.talk_in = randf_range(0.5, 9.0)
		g.set_meta("cheer", FestTalk.CHEER_YOU if you_won else FestTalk.CHEER)

# ── Every frame ───────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	var dn = get_node_or_null("/root/DayNightCycle")
	var dark: float = dn.night_amount() if dn else 0.0
	for l in _lights:
		l.energy = dark * 0.5
	if _tally:
		_tally.text = "%d poured  ·  %d liked it" % [_fd.booth["poured"], _fd.booth["liked"]]
	var talking := 0
	for g in guests:
		if g.is_talking():
			talking += 1
	if not gathered:
		_serve(delta)
	for g in guests:
		_live(g, delta, talking)
	_judge_t -= delta
	if _judge_t <= 0.0:
		_judge_t = randf_range(4.0, 8.0)
		var js := get_tree().get_nodes_in_group("fest_judges" if randf() < 0.5 else "fest_band")
		if not js.is_empty():
			var who: FestGuest = js[randi() % js.size()]
			who.say(FestTalk.pick(FestTalk.JUDGE) if who.is_in_group("fest_judges") else FestTalk.pick(["♪", "♪ ♫", "♫ ♪ ♫"]), 2.2)

func _serve(delta: float) -> void:
	for b in tents:
		var t: Dictionary = tents[b]
		if t["line"].is_empty() or t["line"][0].state != "line":
			continue
		var g: FestGuest = t["line"][0]
		var before: float = t["serve"]
		t["serve"] = before - delta
		if before > 1.7 and t["serve"] <= 1.7:      # orders, then the beer comes
			g.say(FestTalk.pick(FestTalk.ORDER) % (str(_fd.my_entry()["brand"]) if b == "You" else str(t["style"])), 1.8)
		if t["serve"] <= 0.0:
			t["serve"] = randf_range(4.0, 7.5)
			_hand_beer(g, b)
			_send_to_spot(g, "stage" if randf() < 0.25 else "table")

func _live(g: FestGuest, delta: float, talking: int) -> void:
	if gathered:
		g.talk_in -= delta
		if g.talk_in <= 0.0 and talking < MAX_BUBBLES + 3 and g.state == "watch":
			g.talk_in = randf_range(5.0, 14.0)
			g.say(FestTalk.pick(g.get_meta("cheer", FestTalk.CHEER)))
		return
	if g.state != "drink" and g.state != "watch":
		return
	g.timer -= delta
	if g.cup_from != "":
		var full := g.fill > 0.93
		g.sip(delta / 26.0)
		if full and g.fill <= 0.93:                 # first sip: the truth comes out
			var s: float = g.tried.get(g.cup_from, 6.0)
			if talking < MAX_BUBBLES + 2:
				g.say(FestTalk.reaction(s))
			g.talk_in = randf_range(6.0, 11.0)
	g.talk_in -= delta
	if g.talk_in <= 0.0:
		g.talk_in = randf_range(8.0, 18.0)
		if talking < MAX_BUBBLES:
			g.say(_chatter(g))
	if g.timer <= 0.0:
		_send_to_tent(g, _choose_tent(g))

func _chatter(g: FestGuest) -> String:
	if g.state == "watch":
		return FestTalk.pick(FestTalk.STAGE)
	var best := ""
	for b in g.tried:
		if g.tried[b] >= 7.0 and (best == "" or g.tried[b] > g.tried[best]):
			best = b
	if best == "" or randf() < 0.5:
		return FestTalk.pick(FestTalk.BANTER)
	if best == "You":
		return FestTalk.pick(FestTalk.ABOUT_YOU) % str(_fd.my_entry()["brand"])
	return FestTalk.pick(FestTalk.ABOUT_OTHERS) % best

# ── What the player can use ───────────────────────────────────────────────────

## { kind:"guest", guest } / a station / {} — whatever is closest to the player.
func focus(player_at: Vector2) -> Dictionary:
	var p := to_local(player_at)
	var best := {}
	var bd := INF
	for s in stations:
		var d := p.distance_to(s["at"])
		if d < (110.0 if s["kind"] == "stage" else 78.0) and d - 22.0 < bd:
			bd = d - 22.0
			best = s
	for g in guests:
		var d2: float = p.distance_to(g.position)
		if d2 < 58.0 and d2 < bd:
			bd = d2
			best = {"kind": "guest", "guest": g, "at": g.position, "label": "Talk to %s%s" % [g.info["name"], ", drinking your beer" if g.cup_from == "You" else ""]}
	return best

func show_focus(f: Dictionary) -> void:
	_tag.visible = not f.is_empty()
	if f.is_empty():
		return
	_tag.text = "[E / A]  %s" % f["label"]
	var up := 26.0 if f["kind"] == "guest" else 40.0
	_tag.position = Vector2(f["at"]) + Vector2(-200.0, up)
