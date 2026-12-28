# fest_grounds.gd — the festival outside the host brewery (FEST DAY).
#
# Tents where the brewers pour, the judges' table, a stage with a band, tables,
# string lights, and a crowd that queues, orders, drinks and talks about it. Lines
# are honest: the better a beer is, the more people want it, so a look round tells
# you who's strong today. Anyone holding YOUR beer wears a gold tag; ask them about it.
#
# Every fest is dressed for its host (BreweryVenue): emblem, colours, its own props.
# Warm months: the front lot. Cold months: a heated marquee over the lot, or inside if
# the host's taproom is big enough (venue_for).
#
# Local coordinates: (0,0) = the host's front door, y runs down to the gate. In the
# taproom ("hall") it's the middle of the north wall and y runs down to the front door.
#   var g := FestGrounds.new(); g.setup(scene); world.add_child(g)
# Walk-up places are in `stations`; focus() says what the player would use now.
#
# When YOU host (`home`) it's your lot: your colour, logo and FestLook designs, a host desk
# instead of a host's tent, and little jobs (`chores`) that pop up for you to sort out.
class_name FestGrounds
extends BreweryVenue

const HALF_W := 1010.0
const DEPTH := 1240.0
const MAX_BUBBLES := 7
const LOT := {
	"host": Vector2(-170, 240), "mine": Vector2(170, 240),
	"booths": [Vector2(-410, 240), Vector2(410, 240), Vector2(-650, 240), Vector2(650, 240), Vector2(-890, 240), Vector2(890, 240), Vector2(-890, 880), Vector2(-650, 880)],
	"food": Vector2(-410, 880), "judges": Vector2(-190, 880), "stage": Vector2(610, 890), "board": Vector2(118, 1190), "buyer": Vector2(-225, 1150),
	"tables": [["hightop", -890, 470], ["picnic", -650, 520], ["hightop", -395, 470], ["picnic", -215, 620], ["hightop", 215, 470], ["picnic", 400, 600],
		["hightop", 650, 470], ["picnic", 890, 570], ["hightop", -890, 680], ["hightop", -400, 700], ["hightop", 650, 660], ["hightop", 210, 1100],
		["picnic", -420, 1120], ["hightop", -700, 1120], ["hay", 930, 1215], ["hay", -905, 1090]],
	"aisles": [-770.0, -530.0, 0.0, 530.0, 770.0], "lanes": [335.0, 775.0], "crossings": [-770.0, -530.0, 0.0],   # crossings = gaps between the lower tents
	"south": 890.0, "south_lane": 950.0, "crowd": 60, "row": 11, "half": HALF_W, "depth": DEPTH, "paths": [310.0, 950.0],
	"poles": [Vector2(-530, 400), Vector2(-90, 400), Vector2(90, 400), Vector2(530, 400), Vector2(-530, 760), Vector2(-90, 760), Vector2(90, 760), Vector2(530, 760)],
	"flags": [Vector2(-90, 1010), Vector2(90, 1010), Vector2(-480, 1235), Vector2(480, 1235), Vector2(-770, 1235), Vector2(720, 1235)],
	"dressing": [Vector2(-590, 1235), Vector2(420, 1120), Vector2(260, 860)],
	"heaters": [Vector2(-770, 430), Vector2(-300, 380), Vector2(300, 380), Vector2(770, 430), Vector2(-530, 640), Vector2(530, 640), Vector2(-560, 1110), Vector2(330, 1010)],
	"extras": [Vector2(-560, 1165), Vector2(520, 1150), Vector2(-780, 610), Vector2(240, 760)]}
## Your own lot after building additions took some of it: one row of brewers, the stage closer.
const YARD := {
	"host": Vector2(-170, 240), "mine": Vector2(170, 240),
	"booths": [Vector2(-410, 240), Vector2(410, 240), Vector2(-650, 240), Vector2(650, 240), Vector2(-890, 240), Vector2(890, 240)],
	"food": Vector2(-650, 700), "judges": Vector2(-380, 700), "stage": Vector2(610, 710), "board": Vector2(118, 850), "buyer": Vector2(-225, 830),
	"tables": [["hightop", -890, 500], ["hightop", -650, 500], ["hightop", -410, 500], ["hightop", 215, 500], ["hightop", 890, 500], ["picnic", 925, 700],
		["hightop", -890, 700], ["hightop", -840, 860], ["hightop", 230, 680]],
	"aisles": [-770.0, -530.0, 0.0, 530.0, 770.0], "lanes": [335.0, 585.0], "crossings": [-770.0, -530.0, 0.0],
	"south": 712.0, "south_lane": 780.0, "crowd": 46, "row": 11, "half": HALF_W, "depth": 880.0, "paths": [310.0, 790.0],
	"poles": [Vector2(-530, 400), Vector2(-90, 400), Vector2(90, 400), Vector2(530, 400), Vector2(-530, 660), Vector2(-90, 660), Vector2(90, 660), Vector2(340, 660)],
	"flags": [Vector2(-90, 760), Vector2(90, 760), Vector2(-420, 872), Vector2(960, 872)],
	"dressing": [Vector2(-700, 872)],
	"heaters": [Vector2(-770, 430), Vector2(-300, 380), Vector2(300, 380), Vector2(770, 430), Vector2(-230, 610), Vector2(330, 850)],
	"extras": [Vector2(-300, 600), Vector2(560, 870)]}
## Inside the taproom: the host pours at their own bar, fewer tents, everyone closer.
const HALL := {
	"host": Vector2(0, 165), "mine": Vector2(370, 190),
	"booths": [Vector2(-370, 190), Vector2(570, 190), Vector2(-570, 190), Vector2(-590, 700), Vector2(-395, 700)],
	"food": Vector2(-200, 700), "judges": Vector2(-430, 960), "stage": Vector2(415, 710), "board": Vector2(130, 1150), "buyer": Vector2(-150, 1110),
	"tables": [["hightop", -560, 430], ["hightop", -240, 430], ["hightop", 200, 400], ["hightop", 430, 400], ["hightop", -330, 545], ["hightop", 640, 400],
		["hightop", -215, 1080], ["hightop", 300, 1100], ["hightop", 560, 1100]],
	"aisles": [-450.0, 20.0, 540.0], "lanes": [300.0, 595.0], "crossings": [20.0], "south": 715.0, "south_lane": 765.0, "crowd": 42, "row": 7,
	"half": 700.0, "depth": 1200.0, "signs": [Vector2(-560, 1175), Vector2(210, 1185)], "flags": [Vector2(-90, 1010), Vector2(90, 1010)],
	"dressing": [Vector2(-625, 975)], "planters": [Vector2(-660, 1185), Vector2(660, 1185)], "wires": [250.0, 560.0, 880.0]}
## Inside YOUR taproom, tables put away: you pour at your own bar. Fitted to the room's
## width by _taproom_layout (the bigger it is, the more brewers get a tent).
const TAPROOM := {
	"host": Vector2(-508, 615), "mine": Vector2(0, 165),
	"booths": [Vector2(-335, 190), Vector2(335, 190), Vector2(-505, 190), Vector2(505, 190)],
	"food": Vector2(-330, 615), "judges": Vector2(-168, 480), "stage": Vector2(345, 625), "board": Vector2(92, 765), "buyer": Vector2(-150, 745),
	"tables": [["hightop", -550, 430], ["hightop", -330, 420], ["hightop", 160, 430], ["hightop", 335, 400], ["hightop", 545, 425], ["hightop", -400, 745], ["hightop", -555, 760]],
	"aisles": [-420.0, 60.0, 420.0], "lanes": [300.0, 500.0], "crossings": [60.0], "south": 632.0, "south_lane": 695.0, "crowd": 30, "row": 6,
	"half": 600.0, "depth": 800.0, "signs": [], "flags": [Vector2(-450, 790)],
	"dressing": [], "planters": [Vector2(-255, 785), Vector2(575, 785)], "wires": [230.0, 520.0], "line": 4}
const HALL_RIVALS := 5

var stations: Array = []          # {kind, brewery, at (local), label}
var guests: Array = []            # FestGuest
var brewers: Array = []           # the other brewers' NPCs, in tent order
var tents: Dictionary = {}        # brewery ("You" = yours) → {at, line, style, color, pull, serve}
var spots: Array = []             # {at, look, by}: places to stand with a beer
var venue := "lot"                # lot (warm) / tent (cold: heated marquee) / hall (cold, in a big taproom)
var _lay: Dictionary = LOT
var half_w := HALF_W              # this layout's ground: half its width, and front to back
var depth := DEPTH
var home := false                 # you're the host
var chores: Array = []            # open jobs: stations with kind "chore"
var gathered := false             # everyone's at the stage for the awards

var _scene                        # NpcBreweryScene
var _fd
var _judge_t := 3.0
var _chore_t := 6.0
var _tag: Label
var _tally: Label

func setup(scene) -> void:
	_scene = scene
	entry = scene.entry
	home = str(entry.get("id", "")) == HomeBrewery.ID
	venue = venue_for(entry, int(scene.get_node("/root/TimeManager").month))
	if home and scene.spot_kind == "taproom":
		venue = "hall"
		_lay = _taproom_layout(FestVenues.taproom_size().x)
	elif home and scene.spot_kind == "yard":
		_lay = YARD
	elif venue == "hall":
		_lay = HALL
	half_w = _lay["half"]
	depth = _lay["depth"]

## A wider taproom spreads the tents out, and from 1400 px fits two more brewers.
static func _taproom_layout(width: float) -> Dictionary:
	var l: Dictionary = TAPROOM.duplicate(true)
	var out := (width - TAPROOM["half"] * 2.0) * 0.5
	if out <= 0.0:
		return l
	l["half"] = width * 0.5
	for k in ["host", "food", "stage"]:
		l[k].x += out * 0.6 * signf(l[k].x)
	for k in ["planters", "signs"]:
		for i in l[k].size():
			if absf(l[k][i].x) > 400.0:          # the ones against the side walls
				l[k][i].x += out * signf(l[k][i].x)
	if out >= 100.0:
		var x := 675.0 + (out - 100.0) * 0.5
		l["booths"].append_array([Vector2(-x, 190), Vector2(x, 190)])
		l["tables"].append_array([["hightop", -x, 430], ["hightop", x, 430]])
		l["crowd"] = 40
	return l

func _ready() -> void:
	_fd = get_node("/root/FestDay")
	_begin()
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

## Where a host holds its fest: only the really big taprooms can take it indoors.
static func venue_for(e: Dictionary, month: int) -> String:
	if not is_cold(month):
		return "lot"
	var t: Array = e.get("taproom", [0, 0])
	return "hall" if int(t[0]) >= 14 and int(t[1]) >= 12 and str(e.get("layout", "")) == "glass_front" else "tent"

func _build_ground() -> void:
	if home and venue != "hall":                    # your real land all round, and a terrace to the building
		_home_land()
	var paths := [Rect2(-62, 12, 124, depth + 60.0)]
	for y in _lay.get("paths", []):
		paths.append(Rect2(-half_w + 40, y - 48, half_w * 2.0 - 80, 96))
	match venue:
		"hall":       # a runner in the host's colour from the door to the bar
			var c := _accent()
			_poly(Rect2(-58, 215, 116, depth - 215 + (90 if home else 0)), "", c.darkened(0.7), -13)
			_poly(Rect2(-52, 215, 104, depth - 215 + (90 if home else 0)), EPOXY, c.lerp(Color("#3a2a26"), 0.62), -13, 2.0)
		"tent":       # a wooden floor laid over the snow
			if not home:
				_ground(Rect2(-half_w - 420, 12, half_w * 2.0 + 840, depth + 420.0))
			_poly(Rect2(-half_w, 12, half_w * 2.0, depth + 20.0), load("res://scripts/taproom/taproom_bar_art.gd").floor_tex_for("rustic").resource_path, Color(0.92, 0.88, 0.84), -17, 2.0)
			var c2 := _accent().lerp(Color("#6b5a4a"), 0.35)
			for r in paths:
				_poly(r.intersection(Rect2(-half_w, 12, half_w * 2.0, depth + 60.0)), EPOXY, Color(c2, 0.72), -16, 2.0)
		_:
			if home:
				_lawn(Rect2(-half_w, 12, half_w * 2.0, depth + 20.0))
			else:
				_ground(Rect2(-half_w - 420, 12, half_w * 2.0 + 840, depth + 420.0))   # runs on past the fence
			_paths(paths)

## The lawn inside your fence: mown flat and dry, whatever the rest of the land is doing.
func _lawn(r: Rect2) -> void:
	var lawn := _ground_shader(r, -17)
	if venue == "home":           # your own grass, in the yard's season colours
		load("res://scripts/farming/watershed_view.gd").season_look(lawn, ForestGround._season())

## Everything round the festival looks like it did this morning: your own hills, creek and
## puddles (or snow), the drive, the parking and the street, closed off for the day.
func _home_land() -> void:
	var land := Node2D.new()
	land.position = -position                       # outside.tscn coordinates
	land.z_index = -19
	add_child(land)
	var grass := ColorRect.new()
	grass.name = "Grass"
	grass.position = Vector2(60, -2400)
	grass.size = Vector2(4400, 5400)
	land.add_child(grass)
	var paved := Color(0.26, 0.24, 0.20)
	var road := Color(0.32, 0.32, 0.36)
	for p in [[Rect2(220, 420, 1760, 200), paved], [Rect2(1400, 440, 100, 530), road], [Rect2(1200, 970, 1000, 420), road],
			[Rect2(60, 1400, 4400, 60), road], [Rect2(60, 1428, 4400, 4), Color(0.85, 0.8, 0.2)]]:
		var c := ColorRect.new()
		c.position = p[0].position
		c.size = p[0].size
		c.color = p[1]
		land.add_child(c)
	var ground: Node2D = load("res://scripts/farming/watershed_view.gd").new()      # finds "../Grass" itself
	land.add_child(ground)
	_paths([Rect2(-1540, -14 + minf(-200.0, HomeBrewery.FRONT_Y - position.y), 2080, 26 + maxf(200.0, position.y - HomeBrewery.FRONT_Y))])
	var street := 1430.0 - position.y
	if street > 40.0 and street < depth:            # "road closed" where the street meets the festival
		for x in [-half_w - 70.0, half_w + 70.0]:
			var b := Node2D.new()
			b.position = Vector2(x, street + 26.0)
			b.draw.connect(func():
				for px in [-22.0, 18.0]:
					b.draw_rect(Rect2(px, -34, 5, 36), Color("#6b6e72"))
				for i in 6:
					b.draw_rect(Rect2(-33 + i * 11, -36, 11, 14), Color("#d8443a") if i % 2 else Color("#f4f1ea")))
			add_child(b)
			_label("Street closed: FEST", Vector2(x, street - 26.0), 11)

func _build_edges() -> void:
	if venue == "hall":
		_build_hall_decor()
		return
	var edge := Node2D.new()
	edge.z_index = -15
	add_child(edge)
	edge.draw.connect(_draw_marquee.bind(edge) if venue == "tent" else _draw_fence.bind(edge))
	_block(Rect2(-half_w - 20, 0, 20, depth + 60))      # a gap at the host's door and at the gate
	_block(Rect2(half_w, 0, 20, depth + 60))
	_block(Rect2(-half_w, -8, half_w - 55, 16))
	_block(Rect2(55, -8, half_w - 55, 16))
	_block(Rect2(-half_w, depth + 30, half_w - 130, 20))
	_block(Rect2(130, depth + 30, half_w - 130, 20))
	var arch := _gate_arch(Vector2(0, depth + 40), str(_fd.fest))
	arch.z_index = 6          # you walk in under it
	for x in [-135.0, 135.0]:
		_block(Rect2(x - 12, depth + 24, 24, 16))
	for p in [Vector2(-300, depth - 5), Vector2(300, depth - 5)]:
		_prop("planter", p, Color.WHITE, Vector2(36, 16))
	for p in _lay["flags"]:
		_flag(p)
	for p in _lay["dressing"]:
		_dressing(p)
	if venue == "tent":
		for p in _lay["heaters"]:
			_heater(p)
	else:
		_extras(_lay["extras"])

func _heater(at: Vector2) -> void:
	_prop("heater", at, Color.WHITE, Vector2(34, 16))
	var glow := Sprite2D.new()
	glow.texture = _glow_tex()
	glow.modulate = Color(1.0, 0.55, 0.2, 0.3)
	glow.position = at + Vector2(0, -60)
	glow.z_index = 7
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = add
	add_child(glow)
	var tw := glow.create_tween().set_loops()
	tw.tween_property(glow, "modulate:a", 0.2, randf_range(0.8, 1.4))
	tw.tween_property(glow, "modulate:a", 0.32, randf_range(0.8, 1.4))

func _draw_fence(c: Node2D) -> void:
	var wood := Color("#7a5230")
	for x in [-half_w, half_w]:
		c.draw_rect(Rect2(x - 3, 20, 6, depth + 30), wood)
	for y in [depth + 26, depth + 40]:
		c.draw_rect(Rect2(-half_w, y, half_w - 130, 5), wood)
		c.draw_rect(Rect2(130, y, half_w - 130, 5), wood)
	var x := -half_w
	while x <= half_w:
		if absf(x) >= 129.0:
			c.draw_rect(Rect2(x - 4, depth + 14, 8, 42), wood.lightened(0.12))
		x += 88.0

## Striped canvas sides with a scalloped edge, tied down round the wooden floor.
func _draw_marquee(c: Node2D) -> void:
	var a := _accent()
	var cream := Color("#f4ecda")
	var k := 0
	var y := 12.0
	while y < depth + 32.0:
		for x in [-half_w - 26.0, half_w]:
			c.draw_rect(Rect2(x, y, 26, 44), a if k % 2 else cream)
		k += 1
		y += 44.0
	for x in [-half_w, half_w - 9.0]:
		c.draw_rect(Rect2(x, 12, 9, depth + 20.0), Color(0, 0, 0, 0.22))      # shade at the foot of the wall
	k = 0
	var px := -half_w
	while px < half_w - 1.0:
		var w := half_w / 23.0
		var col := a if k % 2 else cream
		if absf(px + w * 0.5) > 66.0:                  # valance along the top, open at the front door
			c.draw_rect(Rect2(px, 8, w, 22), col)
			c.draw_circle(Vector2(px + w * 0.5, 30), w * 0.5, col)
		if absf(px + w * 0.5) > 132.0:                 # back wall either side of the gate
			c.draw_rect(Rect2(px, depth + 14, w, 44), col)
		k += 1
		px += w
	for x in [-half_w - 26.0, half_w + 26.0]:              # guy ropes
		for i in int((depth - 80.0) / 220.0) + 1:
			var p := Vector2(x, 80.0 + i * 220.0)
			var q := p + Vector2(46.0 * signf(x), 26.0)
			c.draw_line(p, q, Color("#8a7a5c"), 2.0)
			c.draw_circle(q, 4.0, Color("#5a4632"))

## Bunting on the walls, the host's sign everywhere, tables pushed back.
func _build_hall_decor() -> void:
	var a := _accent()
	var flags := Node2D.new()
	flags.z_index = 39
	add_child(flags)
	flags.draw.connect(func():
		var w := (half_w - 10.0) * 0.5
		for k in 4:
			var run := [Vector2(w * (k - 2), 18), Vector2(w * (k - 1), 18)]
			var n := 11
			var prev: Vector2 = run[0]
			for i in range(1, n + 1):
				var f := float(i) / n
				var q: Vector2 = (run[0] as Vector2).lerp(run[1], f) + Vector2(0, sin(f * PI) * 26.0)
				flags.draw_line(prev, q, Color("#cdb283"), 1.5)
				var m := (prev + q) * 0.5
				flags.draw_colored_polygon(PackedVector2Array([m + Vector2(-11, 0), m + Vector2(11, 0), m + Vector2(0, 20)]), [a, Color("#f4ecda"), Color("#f2c14e")][i % 3])
				prev = q)
	for p in _lay["signs"]:
		_signpost(p)
	for p in _lay["flags"]:
		_flag(p)
	for p in _lay["dressing"]:
		_dressing(p)
	for p in _lay["planters"]:
		_prop("planter", p, Color.WHITE, Vector2(36, 16))

## A tent of your own: printed with your design, or your colour and logo.
func _own_tent(at: Vector2, title: String) -> Node2D:
	var t := _prop("tent_print" if FestLook.has("tent") else "tent", at, HomeBrewery.color(), Vector2(176, 62))
	_label(title, Vector2(0, -212) if venue != "hall" else Vector2(0, -190), 15 if venue != "hall" else 11, Color(1, 0.97, 0.88), t)
	if FestLook.has("tent"):
		FestLook.dress(t, "tent")
	else:
		_emblem(HomeBrewery.entry(), Vector2(0, -152), 46.0, t)
	return t

func _add_tent(brewery: String, at: Vector2, color: Color, title: String, style: String, quality: float) -> Node2D:
	var t: Node2D
	if venue == "hall" and brewery == ("You" if home else _fd.host):          # they pour at their own bar
		t = Node2D.new()
		t.position = at
		add_child(t)
	elif brewery == "You":
		_prop("kegs", at + Vector2(62, -72))
		t = _own_tent(at, title)
	else:
		_prop("kegs", at + Vector2(62, -72))
		t = _prop("tent", at, color, Vector2(176, 62))
		_label(title, Vector2(0, -212) if venue != "hall" else Vector2(0, -190), 15 if venue != "hall" else 11, Color(1, 0.97, 0.88), t)
		_emblem(NpcBreweryCatalog.by_name(brewery), Vector2(0, -152), 46.0, t)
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
	if home:
		_own_tent(_lay["host"], "📋 Host desk")
		_station("desk", _lay["host"], "Your host desk")
		var helper := _person(_random_look(RandomNumberGenerator.new(), "vest"))
		helper.position = _lay["host"] + Vector2(-38, -46)
		add_child(helper)
	else:
		_build_host_tent(host, hr)
	var i := 0
	for nm in _fd.attendees:
		if str(nm) == host or i >= _lay["booths"].size():
			continue
		var e := NpcBreweryCatalog.by_name(str(nm))
		var r: Dictionary = _fd.row_of(str(nm))
		_add_tent(str(nm), _lay["booths"][i], house_color(e), str(nm), str(r.get("style", "")), float(r.get("est", 74.0)))
		_station("booth", _lay["booths"][i], str(nm), str(nm))
		if _scene and not e.is_empty():
			var npc = _scene._spawn_person(e, to_global(_lay["booths"][i] + Vector2(-38, -46)))
			if npc:
				_still(npc)
				brewers.append(npc)
		i += 1
	_build_my_tent()

func _build_host_tent(host: String, hr: Dictionary) -> void:
	_add_tent(host, _lay["host"], _accent(), "%s  ·  host" % host, str(hr.get("style", "")), float(hr.get("est", 78.0)))
	_station("host", _lay["host"], "Talk to the host", host)
	if _scene:
		_scene.brewer_npc.global_position = to_global(_lay["host"] + (Vector2(-38, -85) if venue == "hall" else Vector2(-38, -46)))
		_still(_scene.brewer_npc)

## Your tent: a volunteer pours the beer you entered.
func _build_my_tent() -> void:
	var mine: Dictionary = _fd.my_entry()
	var t := _add_tent("You", _lay["mine"], HomeBrewery.color(), "★ %s ★" % HomeBrewery.brewery_name(), str(mine.get("style", "")), float(mine.get("quality", 0.0)))
	_station("mine", _lay["mine"], "Your tent", "You")
	if mine.is_empty():
		tents.erase("You")
		_label("(you didn't bring a beer)", Vector2(0, -76), 12, Color(0.9, 0.86, 0.76), t)
		return
	tents["You"]["entry"] = mine      # ours to keep: loading a save clears FestDay while the crowd is still here
	tents["You"]["color"] = load("res://scripts/taproom/bar_pint_rail.gd")._srm_to_color(float(mine["srm"])) if float(mine["srm"]) > 0.0 else tents["You"]["color"]
	var helper := _person(_random_look(RandomNumberGenerator.new(), "bibapron"))
	helper.position = _lay["mine"] + (Vector2(-38, -85) if venue == "hall" and home else Vector2(-38, -46))
	add_child(helper)
	_tally = _label("", Vector2(0, -190) if venue != "hall" else Vector2(0, -174), 13, Color(1.0, 0.9, 0.55), t)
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
	if home:
		_own_tent(_lay["food"], "🥨 Pretzels & water")
	else:
		var food := _prop("tent", _lay["food"], Color("#c98a3a"), Vector2(176, 62))
		_label("🥨 Pretzels & water", Vector2(0, -212), 15, Color(1, 0.97, 0.88), food)
	_station("food", _lay["food"], "Pretzels & water")
	var baker := _person(_random_look(RandomNumberGenerator.new(), "chefapron"))
	baker.position = _lay["food"] + Vector2(-38, -46)
	add_child(baker)
	for x in [-68.0, 0.0, 68.0]:                    # three judges behind their table
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%s|%d|judge%d" % [_fd.fest, _fd.year, int(x)])
		var j := _guest_node(FestTalk.new_guest(900, rng), _random_look(rng, "vest"))
		j.position = _lay["judges"] + Vector2(x, -44)
		j.add_to_group("fest_judges")
	var jt := _prop("judges", _lay["judges"], c, Vector2(206, 40))
	_label("JUDGES", Vector2(0, -21), 12, Color(0.25, 0.16, 0.1), jt).add_theme_constant_override("outline_size", 0)
	_station("judges", _lay["judges"], "The judges' table")
	var stage := _prop("stage", _lay["stage"], c, Vector2(446, 96))
	if _mine("stage"):
		FestLook.dress(stage, "stage")
		_label(str(_fd.fest), Vector2(0, -226), 20, Color(1, 0.97, 0.88), stage)
	else:
		_label(str(_fd.fest), Vector2(-120, -160), 22, Color(1, 0.97, 0.88), stage)
		_emblem(entry, Vector2(120, -146), 66.0, stage)
	_station("stage", _lay["stage"], "The stage")
	for i in 3:                                     # the band
		var m := _guest_node(FestTalk.new_guest(800 + i, RandomNumberGenerator.new()), _random_look(RandomNumberGenerator.new(), ["flannel", "tank", "overalls"][i]))
		remove_child(m)
		stage.add_child(m)
		m.position = [Vector2(-104, -62), Vector2(0, -58), Vector2(104, -62)][i]
		m.state = "watch"
		m.add_to_group("fest_band")
	var board := _prop("board", _lay["board"], Color.WHITE, Vector2(44, 18))
	_label("TODAY", Vector2(0, -56), 12, Color(0.95, 0.95, 0.9), board)
	_station("board", _lay["board"], "Festival guide")
	var buyer := _person(_random_look(RandomNumberGenerator.new(), "workjacket"))
	buyer.position = _lay["buyer"]
	add_child(buyer)
	_label("📇 Bar buyer", buyer.position + Vector2(0, 32), 12)
	stations.append({"kind": "buyer", "brewery": "", "at": _lay["buyer"] + Vector2(0, 10), "label": "Talk to the bar buyer"})
	if _scene and not home:                         # inside: the host's own bar
		stations.append({"kind": "bar", "brewery": _fd.host, "at": to_local(_scene.bar_spot), "label": "The host's bar"})

func _build_tables() -> void:
	for t in _lay["tables"]:
		var at := Vector2(t[1], t[2])
		var kind: String = t[0]
		_prop(kind, at, Color.WHITE, {"hightop": Vector2(44, 26), "picnic": Vector2(122, 56), "hay": Vector2(80, 30)}[kind])
		var dx: float = {"hightop": 44.0, "picnic": 80.0, "hay": 58.0}[kind]
		var up: float = {"hightop": -52.0, "picnic": -92.0, "hay": -58.0}[kind]
		for o in [Vector2(-dx, -14), Vector2(dx, -14), Vector2(-14, 14), Vector2(18, up)]:
			spots.append({"at": at + o, "look": -o, "by": null, "kind": "table"})
	for i in 14:                                    # in front of the band
		spots.append({"at": _lay["stage"] + Vector2(-180 + (i % 7) * 60 + (i / 7) * 24, 52 + (i / 7) * 46), "look": Vector2.UP, "by": null, "kind": "stage"})

func _build_lights() -> void:
	var runs: Array = []
	if venue == "hall":
		for y in _lay["wires"]:
			runs.append([Vector2(5 - half_w, y), Vector2(0, y - 30)])
			runs.append([Vector2(0, y - 30), Vector2(half_w - 5, y)])
		_wires(runs)
		_light_pools([Vector2(-400, 250), Vector2(400, 250), Vector2(-350, depth * 0.67), Vector2(400, depth * 0.67)])
		return
	for p in _lay["poles"]:
		_prop("pole", p, Color.WHITE, Vector2(16, 12))
	for pair in [[0, 1], [2, 3], [4, 5], [6, 7], [1, 2], [5, 6], [0, 4], [3, 7], [1, 6], [2, 5]]:
		runs.append([_lay["poles"][pair[0]] + Vector2(0, -128), _lay["poles"][pair[1]] + Vector2(0, -128)])
	for x in [-1.0, 1.0]:
		runs.append([Vector2(530 * x, 272), Vector2(1000 * x, 250)])
		runs.append([Vector2(530 * x, 632), Vector2(1000 * x, 600)])
	_wires(runs)
	_light_pools([Vector2(-650, 260), Vector2(0, 300), Vector2(650, 260), Vector2(-600, depth * 0.65), Vector2(0, depth * 0.61), Vector2(610, depth * 0.69), Vector2(0, depth * 0.91)])

# ── People ────────────────────────────────────────────────────────────────────

func _still(npc: Node) -> void:                    # behind a counter: no wandering, the tent does the talking
	npc.set("walk_speed", 0.0)
	npc.set("collision_mask", 0)                   # the counter would push them out into the line
	npc.set("collision_layer", 0)
	npc.set_process_unhandled_input(false)

## The crowd starts mid-festival: some in line, some drinking, some by the stage.
func _build_crowd() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in int(_lay["crowd"]):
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

## The table someone stands at: { at, side } (side: front / side / behind), or {}.
func _table_at(p: Vector2) -> Dictionary:
	for t in _lay["tables"]:
		var d := p - Vector2(t[1], t[2])
		if absf(d.x) < 90.0 and d.y > -100.0 and d.y < 20.0:
			return {"at": Vector2(t[1], t[2]), "side": "front" if d.y > 0.0 else ("behind" if d.y < -40.0 else "side")}
	return {}

## Step clear of the table you're at, so you can walk along a row (`across`) or up/down.
func _step_out(p: Vector2, across: bool) -> Vector2:
	var t := _table_at(p)
	if t.is_empty():
		return p
	if across and t["side"] == "side":
		return Vector2(p.x, t["at"].y + 20.0)
	if not across and t["side"] == "front":
		return Vector2(t["at"].x + (-88.0 if p.x <= t["at"].x else 88.0), p.y)
	return p

## Walk between two spots along the paths, round the tents and tables.
func route(a: Vector2, b: Vector2) -> Array:
	var south_a: bool = a.y > _lay["south"]
	var south_b: bool = b.y > _lay["south"]
	var walk: float = _lay["south_lane"] + randf_range(-8, 8)
	if south_a and south_b:
		if a.distance_to(b) < 45.0:
			return [b]
		var oa := _step_out(a, false)
		var ob := _step_out(b, false)
		return [oa, Vector2(oa.x, walk), Vector2(ob.x, walk), ob, b]
	if south_a != south_b:
		var gx := _near((a.x + b.x) * 0.5, _lay["crossings"]) + randf_range(-14, 14)
		var up := Vector2(gx, _lay["lanes"][1])
		var down := Vector2(gx, walk)
		var s := _step_out(a if south_a else b, false)
		var out := [s, Vector2(s.x, walk), down] if south_a else [down, Vector2(s.x, walk), s, b]
		return (out + [up] + route(up, b)) if south_a else (route(a, up) + out)
	var na := _step_out(a, true)
	var nb := _step_out(b, true)
	var ax := _near(a.x, _lay["aisles"]) + randf_range(-16, 16)
	var bx := _near(b.x, _lay["aisles"]) + randf_range(-16, 16)
	if absf(a.y - b.y) < 40.0 and (a.y < _lay["lanes"][0] + 65.0 or a.y > _lay["lanes"][1] - 35.0):
		return [b]
	if absf(ax - bx) < 60.0:
		return [na, Vector2(ax, na.y), Vector2(ax, nb.y), nb, b]
	var lane: float = _lay["lanes"][0] if a.y + b.y < _lay["lanes"][0] + _lay["lanes"][1] else _lay["lanes"][1]
	lane += randf_range(-12, 12)
	return [na, Vector2(ax, na.y), Vector2(ax, lane), Vector2(bx, lane), Vector2(bx, nb.y), nb, b]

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
		if n >= int(_lay.get("line", 6)):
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
	var score := FestTalk.rate(g.info, t["entry"] if b == "You" else {"brand": b, "quality": t["quality"]})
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

# ── Hosting: little jobs ──────────────────────────────────────────────────────
# Up to 3 at a time, one of each kind a day. They wait for you: nothing goes wrong if you
# take your time.

const MAX_CHORES := 3

func _chore(kind: String) -> Dictionary:
	var hot: Array = _lay["tables"]
	match kind:
		"keg":
			var i := randi() % maxi(1, mini(_fd.attendees.size(), _lay["booths"].size()))
			return {"at": _lay["booths"][i] + Vector2(62, 34), "label": "Swap %s's empty keg" % _fd.attendees[i], "done": "Fresh keg on! %s raises a glass to you." % _fd.attendees[i]}
		"judges":
			return {"at": _lay["judges"] + Vector2(60, 34), "label": "Bring the judges clean glasses", "done": "\"Ah, perfect timing,\" says a judge."}
		"food":
			return {"at": _lay["food"] + Vector2(60, 34), "label": "Carry out a tray of hot pretzels", "done": "The whole line cheers for pretzels."}
		"band":
			return {"at": _lay["stage"] + Vector2(-150, 34), "label": "Fix the buzzing speaker", "done": "The buzz is gone and the band sounds great."}
		"table":
			return {"at": Vector2(hot[2][1], hot[2][2]) + Vector2(0, 34), "label": "Wipe down a sticky table", "done": "Clean as a whistle. Someone sits down right away."}
		"hat":
			return {"at": Vector2(hot[6][1], hot[6][2]) + Vector2(0, 34), "label": "Pick up a lost hat", "done": "You find the owner by the pretzels. Big smile!"}
		"gate":
			return {"at": Vector2(-84, depth - 35.0), "label": "Stamp hands at the gate", "done": "\"Welcome in!\" The line at the gate moves again."}
		_:
			return {"at": _lay["poles"][3] + Vector2(-30, 36) if venue != "hall" else Vector2(half_w - 40.0, 330.0), "label": "Top up the heater" if venue == "tent" else "Plug the lights back in",
				"done": "Toasty again." if venue == "tent" else "The lights flicker on and everyone says ooooh."}

func _next_chore() -> void:
	if chores.size() >= MAX_CHORES or gathered or not _fd.ceremony.is_empty():
		return
	var free: Array = _fd.CHORES.filter(func(k): return not _fd.host_did("chore:" + k) and not chores.any(func(c): return c["id"] == k))
	if free.is_empty():
		return
	var id: String = free.pick_random()
	var c := _chore(id)
	c.merge({"kind": "chore", "id": id, "brewery": ""})
	var mark := Node2D.new()
	mark.position = c["at"]
	mark.z_index = 55
	var bob := Node2D.new()
	bob.draw.connect(func():
		bob.draw_colored_polygon(PackedVector2Array([Vector2(-7, -44), Vector2(7, -44), Vector2(0, -32)]), Color("#f2c14e"))
		bob.draw_circle(Vector2(0, -58), 18.0, Color("#3a2614"), true, -1.0, true)
		bob.draw_circle(Vector2(0, -58), 16.0, Color("#f2c14e"), true, -1.0, true)
		bob.draw_rect(Rect2(-2.5, -68, 5, 12), Color("#3a2614"))
		bob.draw_circle(Vector2(0, -51), 2.8, Color("#3a2614"), true, -1.0, true))
	mark.add_child(bob)
	add_child(mark)
	var tw := bob.create_tween().set_loops()
	tw.tween_property(bob, "position:y", -7.0, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(bob, "position:y", 0.0, 0.5).set_trans(Tween.TRANS_SINE)
	c["mark"] = mark
	chores.append(c)

## You sorted it out.
func finish_chore(c: Dictionary) -> void:
	if not c in chores or not _fd.host_do("chore:" + str(c["id"])):
		return
	chores.erase(c)
	c["mark"].queue_free()
	_chore_t = minf(_chore_t, 5.0)
	var l := _label("✔ " + str(c["done"]), c["at"] + Vector2(0, -84), 16, Color(0.72, 0.95, 0.6))
	l.z_index = 60
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y - 26.0, 2.6)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.8).set_delay(1.8)
	tw.tween_callback(l.queue_free)

## Your welcome speech: the whole lot joins in.
func cheer() -> void:
	for i in guests.size():
		if i % 5 == 0:
			guests[i].say(FestTalk.pick(["Cheers!", "Woooo!", "Hooray!", "🎉", "Good to be here!"]), 2.6)

func rush(n: int) -> void:                          # you're pouring: word gets round
	var free := guests.filter(func(g): return g.booth == "" and g.cup_from != "You")
	free.shuffle()
	for g in free.slice(0, n):
		if tents.has("You") and tents["You"]["line"].size() < 8:
			_send_to_tent(g, "You")

## Awards: everybody to the stage.
func gather(you_won: bool) -> void:
	gathered = true
	for c in chores:
		c["mark"].queue_free()
	chores.clear()
	for i in guests.size():
		var g: FestGuest = guests[i]
		_leave_line(g)
		_leave_spot(g)
		g.walk(route(g.position, _lay["stage"] + Vector2(-30.0 * _lay["row"] + (i % int(_lay["row"])) * 58 + (i / int(_lay["row"])) * 18, 48 + (i / int(_lay["row"])) * 44)), "watch")
		g.talk_in = randf_range(0.5, 9.0)
		g.set_meta("cheer", FestTalk.CHEER_YOU if you_won else FestTalk.CHEER)

# ── Every frame ───────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_update_lights()
	if _tally:
		_tally.text = "%d poured  ·  %d liked it" % [_fd.booth["poured"], _fd.booth["liked"]]
	if home:
		_chore_t -= delta
		if _chore_t <= 0.0:
			_chore_t = randf_range(9.0, 16.0)
			_next_chore()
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
			g.say(FestTalk.pick(FestTalk.ORDER) % (str(t["entry"]["brand"]) if b == "You" else str(t["style"])), 1.8)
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
		return FestTalk.pick(FestTalk.BANTER_COLD if _cold() and randf() < 0.3 else FestTalk.BANTER)
	if best == "You":
		return FestTalk.pick(FestTalk.ABOUT_YOU) % str(tents["You"]["entry"]["brand"])
	return FestTalk.pick(FestTalk.ABOUT_OTHERS) % best

# ── What the player can use ───────────────────────────────────────────────────

## { kind:"guest", guest } / a station / {} — whatever is closest to the player.
func focus(player_at: Vector2) -> Dictionary:
	var p := to_local(player_at)
	var best := {}
	var bd := INF
	for c in chores:                                # a job in reach comes first
		if p.distance_to(c["at"]) < 74.0:
			return c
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
