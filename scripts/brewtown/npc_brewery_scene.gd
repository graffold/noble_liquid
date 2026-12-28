# npc_brewery_scene.gd — root of scenes/npc_brewery.tscn: ONE scene that builds
# whichever rival brewery you drove to (FestHosts.visiting), straight from
# NpcBreweryCatalog: rooms at their real footprints, the brewhouse + cellar in
# the brewery's own tank paint, the taproom in its bar style (plus custom floors
# / bar tops), the head brewer, and the bar where you talk business (sell malt &
# hops, see their fests). Walk out the front door to go back outside.
#
# Coordinates: 1 build square = 100 px (= 1.83 m, same as the player's site grid).
class_name NpcBreweryScene
extends Node2D

const SQ := 100.0
const WALL := 16.0
const WALL_FACE := 70.0           # north walls show a face this tall (3/4 view)
const DOOR_W := 110.0
const OUTSIDE_SCENE := "res://scenes/outside.tscn"
const OUTSIDE_SPAWN := Vector2(1750, 1180)
const BAR_DIR := "res://assets/taproom/bar/"
const BARREL_PXM := 400.0
const GAME_PXM := 50.0 / 0.9144
const MISMATCH := ["#7fa37a", "#c87a46", "#d3a83a", "#5f86a8"]   # Odd Chirping's odd tanks
const BARTOPS := {
	"copper": Color("#c4703a"), "zinc": Color("#9aa3a8"),
	"quartz": Color("#f1efe9"), "rose_gold": Color("#d9a08a"),
}

var entry: Dictionary = {}
var rooms: Dictionary = {}          # name → Rect2 (px): brewery / taproom / annex
var outdoor_annex := false
var door_pos := Vector2.ZERO        # front door (centre of the gap, on the south wall)
var bar_spot := Vector2.ZERO        # stand here + E to talk business
var placed: Array = []              # NpcTankProp nodes (tests / screenshots read this)
var overflow := 0                   # items that didn't fit their room (should be 0)
var tight_rows := 0            # rooms where tank rows had to squeeze (art overlaps the row behind)
var brewer_npc: Node2D = null

var _world: Node2D
var _walls: StaticBody2D
var _hud: Label
var _prompt: Label
var _bar_meta: Dictionary = {}
var _screen_open := false
## FEST DAY (user 12-15): you came for the fest this brewery hosts today.
var fest_mode := false
var fest_ui: FestDayUI = null
var skipping := false             # fast-forwarding to the awards
var grounds: FestGrounds = null      # the festival (front lot, heated marquee, or the taproom itself)
var garden: BreweryGarden = null     # the everyday beer garden out front
var home := false                    # it's YOUR lot: you host today's FEST
var spot_kind := ""                  # home: "lot", "yard" (small lot) or "taproom" (FestVenues)
var in_hall := false                 # fest held inside the taproom
var _focus: Dictionary = {}          # what E would use right now (fest)
var attendee_npcs: Array = []       # other brewers at the fest (tests read this)

func _ready() -> void:
	_world = get_node_or_null("World")
	if _world == null:
		_world = Node2D.new()
		_world.name = "World"
		add_child(_world)
	_world.y_sort_enabled = true
	var fh = get_node_or_null("/root/FestHosts")
	var want := str(fh.visiting) if fh else ""
	home = want == HomeBrewery.ID
	if home:
		_ready_home()
		return
	entry = NpcBreweryCatalog.by_name(want)
	if entry.is_empty():
		entry = NpcBreweryCatalog.all()[0]
	_load_bar_meta()
	var fdy = get_node_or_null("/root/FestDay")
	fest_mode = fdy != null and fdy.is_visiting(str(entry["name"]))
	in_hall = fest_mode and FestGrounds.venue_for(entry, int(get_node("/root/TimeManager").month)) == "hall"
	build()
	if not fest_mode:
		garden = BreweryGarden.new()
		garden.setup(entry)
		garden.position = door_pos
		_world.add_child(garden)
	if fest_mode:
		_build_fest()
		_open_fest_ui.call_deferred("")
	_place_player.call_deferred()
	_clamp_camera.call_deferred()

# ── Your own lot ──────────────────────────────────────────────────────────────


## You host: your real building behind the festival, and nothing of the NPC interior.
func _ready_home() -> void:
	entry = HomeBrewery.entry()
	fest_mode = true
	var fdy = get_node("/root/FestDay")
	fdy.start_hosting()
	spot_kind = fdy.hosting_spot()["kind"]
	if spot_kind == "taproom":
		_ready_home_taproom()
		return
	door_pos = Vector2(FestVenues.DOOR.x, FestVenues.front_y())      # rooms you built out in front push the fest forward
	var base := ExpansionDefs.outside_base("brewery")
	var grid = get_node_or_null("/root/SiteGrid")
	if grid:
		for cell in grid.claimed_squares("brewery"):
			base = base.merge(grid.out_cell_rect(cell))
	rooms["taproom"] = base
	var ext := BreweryExterior.new()
	ext.drive_camera = false
	ext.process_mode = Node.PROCESS_MODE_ALWAYS     # the welcome panel pauses the game: still finish drawing it, then freeze
	_world.add_child(ext)
	ext.z_index = -12                               # behind every tent and person
	ext._shadow.z_index = -13
	_build_fest()
	_build_exit()
	_build_hud()
	_open_fest_ui.call_deferred("")
	_place_player.call_deferred()
	_clamp_camera.call_deferred()

## The FEST inside your own taproom: your floor, wall, posters and bar. The tables are put
## away, and a curtain in your colour hides the brewhouse.
func _ready_home_taproom() -> void:
	in_hall = true
	var gm = get_node_or_null("/root/GameManager")
	entry["bar"] = str(gm.bar_style) if gm else "rustic"
	entry["trim"] = "#" + HomeBrewery.color().to_html(false)
	entry["taps"] = 8
	entry["seats"] = 0
	var t := Rect2(Vector2.ZERO, FestVenues.taproom_size())
	rooms["taproom"] = t
	door_pos = Vector2(t.get_center().x, t.end.y)
	_load_bar_meta()
	_walls = StaticBody2D.new()
	_world.add_child(_walls)
	_floor_poly(t.grow(1600.0), load("res://assets/brewery/floor/floor_flake_epoxy.png"), Color(0.2, 0.23, 0.24), 2.0, -24)   # the brewhouse, lights off
	_floor_poly(t, TaproomBarArt.floor_tex_for(entry["bar"]), Color.WHITE, 2.0)
	var wall := TextureRect.new()                   # your back wall, tiled as wide as the room
	wall.texture = TaproomBackWall.style_tex(entry["bar"])
	wall.stretch_mode = TextureRect.STRETCH_TILE
	wall.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	wall.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	wall.scale = Vector2(0.5, 0.5)
	wall.position = Vector2(0, -TaproomBackWall.WALL_H)
	wall.size = Vector2(t.size.x, TaproomBackWall.WALL_H) * 2.0
	wall.z_index = -7
	add_child(wall)
	var decor := TaproomWallDecor.new()             # your posters, trophies and signs, where you hung them
	decor.position = Vector2(t.get_center().x - (TaproomBackWall.X0 + TaproomBackWall.X1) * 0.5, -TaproomBackWall.FLOOR_LINE)
	decor.z_index = -6
	add_child(decor)
	_solid(Rect2(0, -40, t.size.x, 44))
	_solid(Rect2(-WALL, -40, WALL, t.size.y + 60))
	_solid(Rect2(t.end.x, -40, WALL, t.size.y + 60))
	_solid(Rect2(0, t.end.y, t.size.x * 0.5 - 65.0, 24))
	_solid(Rect2(t.size.x * 0.5 + 65.0, t.end.y, t.size.x * 0.5 - 65.0, 24))
	var drape := Node2D.new()
	drape.z_index = 5
	drape.position = Vector2(0, t.end.y)
	add_child(drape)
	drape.draw.connect(_draw_drape.bind(drape, t.size.x))
	for x in [-WALL, t.end.x]:
		var side := ColorRect.new()
		side.color = Color("#3a2c22")
		side.position = Vector2(x, -TaproomBackWall.WALL_H)
		side.size = Vector2(WALL, t.size.y + TaproomBackWall.WALL_H + 46.0)
		side.z_index = -5
		add_child(side)
	_build_taproom()
	_build_fest()
	_build_exit()
	_build_hud()
	_open_fest_ui.call_deferred("")
	_place_player.call_deferred()
	_clamp_camera.call_deferred()

## Pipe-and-drape in your colour across the open side of the room, parted at the way out.
func _draw_drape(c: Node2D, w: float) -> void:
	var col := HomeBrewery.color()
	var x := 0.0
	while x < w - 1.0:
		if absf(x + 10.0 - w * 0.5) > 66.0:
			var k := int(x / 20.0) % 3
			c.draw_rect(Rect2(x, 0, 20, 46), [col, col.darkened(0.16), col.lightened(0.08)][k])
			c.draw_rect(Rect2(x, 0, 3, 46), col.darkened(0.32))
			c.draw_circle(Vector2(x + 10, 46), 10.0, [col, col.darkened(0.16), col.lightened(0.08)][k])
		x += 20.0
	for side in [Rect2(0, -4, w * 0.5 - 66, 6), Rect2(w * 0.5 + 66, -4, w * 0.5 - 66, 6)]:
		c.draw_rect(side, Color("#c9a24a"))

## Save a new tent or banner design from the host desk, and see it go up.
func design_look(piece: String) -> void:
	_screen_open = true
	FestLook.open_editor(piece, self, func(saved: bool):
		_screen_open = false
		if saved:
			get_node("/root/FestMorning").go_home_fest())

# ── Layout ────────────────────────────────────────────────────────────────────

func _sq(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1])) * SQ

func _layout() -> void:
	var bs := _sq(entry["brewery"])
	var ts := _sq(entry["taproom"])
	var lay := str(entry.get("layout", "side"))
	match lay:
		"glass_front":
			var w := maxf(bs.x, ts.x)
			rooms["brewery"] = Rect2(Vector2((w - bs.x) * 0.5, 0), bs)
			rooms["taproom"] = Rect2(Vector2((w - ts.x) * 0.5, bs.y), ts)
		"glass_box":
			rooms["taproom"] = Rect2(Vector2.ZERO, ts)
			rooms["brewery"] = Rect2(Vector2((ts.x - bs.x) * 0.5, SQ * 1.6), bs)
		_:   # side / window: taproom east of the brewery, south walls flush
			rooms["brewery"] = Rect2(Vector2.ZERO, bs)
			rooms["taproom"] = Rect2(Vector2(bs.x, bs.y - ts.y), ts)
	var an: Dictionary = entry.get("annex", {})
	if not an.is_empty():
		var asz := _sq(an["size"])
		var b: Rect2 = rooms["brewery"]
		rooms["annex"] = Rect2(Vector2(b.position.x - asz.x, b.end.y - asz.y), asz)
		outdoor_annex = str(an.get("kind", "")) == "tank_yard"

func bounds() -> Rect2:
	var r: Rect2 = rooms["taproom"]
	for k in rooms:
		r = r.merge(rooms[k])
	return r

# ── Build ─────────────────────────────────────────────────────────────────────

func build() -> void:
	_layout()
	_walls = StaticBody2D.new()
	_walls.name = "Walls"
	_world.add_child(_walls)
	_build_floors()
	_build_walls()
	_build_brewery()
	if rooms.has("annex"):
		_build_annex()
	_build_taproom()
	_spawn_brewer()
	_build_exit()
	_build_hud()

func _floor_poly(r: Rect2, tex: Texture2D, tint: Color, tex_scale: float, z: int = -20) -> Polygon2D:
	var p := Polygon2D.new()
	p.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	p.color = tint
	if tex:
		p.texture = tex
		p.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		p.texture_scale = Vector2(tex_scale, tex_scale)
	p.z_index = z
	add_child(p)          # outside World: floors never y-sort over anything
	return p

func _build_floors() -> void:
	var b := bounds()
	# the lot around the building
	_floor_poly(b.grow(600.0), null, Color("#3b3f38"), 1.0, -30)
	var epoxy: Texture2D = load("res://assets/brewery/floor/floor_flake_epoxy.png")
	_floor_poly(rooms["brewery"], epoxy, Color(str(entry.get("floor", "#a0a4a8"))), 2.0)
	if rooms.has("annex"):
		if outdoor_annex:
			_floor_poly(rooms["annex"], null, Color("#55595c"), 1.0)
		else:
			_floor_poly(rooms["annex"], epoxy, Color(str(entry.get("floor", "#a0a4a8"))).darkened(0.25), 2.0)
	var t: Rect2 = rooms["taproom"]
	var custom: Dictionary = entry.get("custom", {})
	match str(custom.get("floor", "")):
		"slate":
			_floor_poly(t, null, Color("#1d1f22"), 1.0)
			_slate_grid(t)
		"concrete":
			_floor_poly(t, epoxy, Color("#c3c5c4"), 3.0)
		"terrazzo":
			_floor_poly(t, epoxy, Color("#ece2cf"), 1.0)
		_:
			_floor_poly(t, TaproomBarArt.floor_tex_for(str(entry.get("bar", "pub"))), Color.WHITE, 2.0)

## Black slate: big staggered tiles, each a slightly different charcoal.
func _slate_grid(r: Rect2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(entry["id"]))
	var tw := 60.0
	var th := 40.0
	var row := 0
	var y := r.position.y
	while y < r.end.y:
		var x := r.position.x - (tw * 0.5 if row % 2 == 1 else 0.0)
		while x < r.end.x:
			var cell := Rect2(Vector2(x, y), Vector2(tw, th)).intersection(r).grow(-1.0)
			if cell.size.x > 2.0 and cell.size.y > 2.0:
				var v := rng.randf_range(0.10, 0.17)
				_floor_poly(cell, null, Color(v, v * 1.03, v * 1.08), 1.0, -19)
			x += tw
		y += th
		row += 1

func _solid(r: Rect2) -> void:
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = r.size
	cs.shape = rs
	cs.position = r.get_center()
	_walls.add_child(cs)

func _wall_color() -> Color:
	return Color(str(entry.get("wall", "#777777")))

func _trim_color() -> Color:
	return Color(str(entry.get("trim", "#cccccc")))

## A wall run from a to b (axis-aligned) with optional gaps [[from, to], ...]
## along it. glass = see-through partition.
func _wall_run(a: Vector2, b: Vector2, gaps: Array = [], glass := false, north_face := false) -> void:
	var horiz := absf(a.y - b.y) < 0.5
	var s := minf(a.x, b.x) if horiz else minf(a.y, b.y)
	var e := maxf(a.x, b.x) if horiz else maxf(a.y, b.y)
	var cuts: Array = []
	var cur := s
	gaps.sort_custom(func(p, q): return float(p[0]) < float(q[0]))
	for g in gaps:
		if float(g[0]) > cur:
			cuts.append([cur, float(g[0])])
		cur = maxf(cur, float(g[1]))
	if cur < e:
		cuts.append([cur, e])
	for c in cuts:
		var r: Rect2
		if horiz:
			r = Rect2(Vector2(c[0], a.y - WALL * 0.5), Vector2(float(c[1]) - float(c[0]), WALL))
		else:
			r = Rect2(Vector2(a.x - WALL * 0.5, c[0]), Vector2(WALL, float(c[1]) - float(c[0])))
		_solid(r)
		var vis := ColorRect.new()
		vis.position = r.position
		vis.size = r.size
		vis.color = Color(0.75, 0.9, 1.0, 0.35) if glass else _wall_color().darkened(0.35)
		vis.z_index = -5
		add_child(vis)
		if north_face and horiz and not glass:
			var face := ColorRect.new()
			face.position = Vector2(r.position.x, r.position.y - WALL_FACE)
			face.size = Vector2(r.size.x, WALL_FACE)
			face.color = _wall_color()
			face.z_index = -6
			add_child(face)
			var band := ColorRect.new()
			band.position = Vector2(r.position.x, r.position.y - 14.0)
			band.size = Vector2(r.size.x, 8.0)
			band.color = _trim_color()
			band.z_index = -6
			add_child(band)
		elif glass and horiz:
			var mull := ColorRect.new()          # a top rail so the glass reads as a wall
			mull.position = Vector2(r.position.x, r.position.y - 4.0)
			mull.size = Vector2(r.size.x, 3.0)
			mull.color = Color(0.85, 0.88, 0.9, 0.8)
			mull.z_index = -5
			add_child(mull)

func _build_walls() -> void:
	var t: Rect2 = rooms["taproom"]
	var b: Rect2 = rooms["brewery"]
	var lay := str(entry.get("layout", "side"))
	door_pos = Vector2(t.get_center().x, t.end.y)
	var front_gap := [[door_pos.x - DOOR_W * 0.5, door_pos.x + DOOR_W * 0.5]]
	match lay:
		"glass_box":
			# the big room
			_wall_run(t.position, Vector2(t.end.x, t.position.y), [], false, true)
			_wall_run(Vector2(t.position.x, t.end.y), t.end, front_gap)
			_wall_run(t.position, Vector2(t.position.x, t.end.y))
			_wall_run(Vector2(t.end.x, t.position.y), t.end)
			# the glass box (door on its south side)
			var bd := b.get_center().x
			_wall_run(b.position, Vector2(b.end.x, b.position.y), [], true)
			_wall_run(Vector2(b.position.x, b.end.y), b.end, [[bd - DOOR_W * 0.5, bd + DOOR_W * 0.5]], true)
			_wall_run(b.position, Vector2(b.position.x, b.end.y), [], true)
			_wall_run(Vector2(b.end.x, b.position.y), b.end, [], true)
		"glass_front":
			_wall_run(b.position, Vector2(b.end.x, b.position.y), [], false, true)
			_wall_run(b.position, Vector2(b.position.x, b.end.y))
			_wall_run(Vector2(b.end.x, b.position.y), b.end)
			# shared wall: glass, with a staff door at the west end
			var sx0 := maxf(b.position.x, t.position.x)
			var sx1 := minf(b.end.x, t.end.x)
			_wall_run(Vector2(t.position.x, t.position.y), Vector2(t.end.x, t.position.y),
				[[sx0 + 20.0, sx0 + 20.0 + DOOR_W]], true)
			_wall_run(Vector2(t.position.x, t.end.y), t.end, front_gap)
			_wall_run(t.position, Vector2(t.position.x, t.end.y))
			_wall_run(Vector2(t.end.x, t.position.y), t.end)
			if sx1 < t.end.x - 1.0 or sx0 > t.position.x + 1.0:
				pass   # the taproom's north wall run above already covers the overhang
		_:
			_wall_run(b.position, Vector2(b.end.x, b.position.y), [], false, true)
			_wall_run(Vector2(b.position.x, b.end.y), b.end)
			# west wall of the brewery (doorway to the annex if there is one)
			var west_gaps: Array = []
			if rooms.has("annex"):
				var a: Rect2 = rooms["annex"]
				west_gaps = [[a.get_center().y - DOOR_W * 0.5, a.get_center().y + DOOR_W * 0.5]]
			_wall_run(b.position, Vector2(b.position.x, b.end.y), west_gaps, outdoor_annex and false)
			# shared brewery|taproom wall: glass for a "window" brewery, else solid; door near the south
			var dy := t.end.y - DOOR_W * 0.5 - 30.0
			_wall_run(Vector2(b.end.x, b.position.y), Vector2(b.end.x, b.end.y),
				[[dy - DOOR_W * 0.5, dy + DOOR_W * 0.5]], lay == "window")
			# taproom
			_wall_run(t.position, Vector2(t.end.x, t.position.y), [], false, true)
			_wall_run(Vector2(t.position.x, t.end.y), t.end, front_gap)
			_wall_run(Vector2(t.end.x, t.position.y), t.end)
	if rooms.has("annex"):
		var a2: Rect2 = rooms["annex"]
		if outdoor_annex:
			_fence(a2)
		else:
			_wall_run(a2.position, Vector2(a2.end.x, a2.position.y), [], false, true)
			_wall_run(Vector2(a2.position.x, a2.end.y), a2.end)
			_wall_run(a2.position, Vector2(a2.position.x, a2.end.y))
		if str(entry.get("layout", "side")) != "side" and str(entry.get("layout", "side")) != "window":
			pass

## Chain-link fence round an outdoor tank yard (still solid).
func _fence(r: Rect2) -> void:
	for seg in [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.position.x, r.end.y), r.end],
			[r.position, Vector2(r.position.x, r.end.y)]]:
		var a: Vector2 = seg[0]
		var c: Vector2 = seg[1]
		var horiz := absf(a.y - c.y) < 0.5
		var rr := Rect2(Vector2(minf(a.x, c.x), a.y - 3.0), Vector2(absf(c.x - a.x), 6.0)) if horiz \
			else Rect2(Vector2(a.x - 3.0, minf(a.y, c.y)), Vector2(6.0, absf(c.y - a.y)))
		_solid(rr)
		var vis := ColorRect.new()
		vis.position = rr.position
		vis.size = rr.size
		vis.color = Color(0.7, 0.72, 0.74, 0.8)
		vis.z_index = -5
		add_child(vis)

# ── Tanks ─────────────────────────────────────────────────────────────────────

func _paint() -> Dictionary:
	return NpcBreweryCatalog.paint_for(entry)

func _odd_paint(i: int) -> Dictionary:
	var c := Color(str(MISMATCH[i % MISMATCH.size()]))
	var p := _paint()
	p["body"] = {"c": [c.r, c.g, c.b], "f": NpcBreweryCatalog.F_GLOSS}
	return p

func _make_prop(kind: String, key: String, paint: Dictionary) -> NpcTankProp:
	if not NpcTankProp.has_art(kind, key):
		return null
	var p := NpcTankProp.new()
	if not p.setup(kind, key, paint):
		p.free()
		return null
	p.name = key
	return p

## Brewhouse vessel roles rendered for each size.
func _bh_roles(bh: int) -> Array:
	var size := 5
	for s in [5, 15, 30, 50, 100, 250]:
		if absi(int(s) - bh) < absi(size - bh):
			size = int(s)
	var out: Array = []
	var meta := NpcTankProp.meta_for("tank")
	for k in meta:
		var ks := str(k)
		if ks.begins_with("bh_%d_" % size):
			out.append(ks)
	out.sort()
	# mash first, kettle/boil after, skids last
	var order := ["mash", "lauter", "boil", "whirl", "holding", "skid"]
	out.sort_custom(func(x, y):
		var ix := 99
		var iy := 99
		for i in order.size():
			if ix == 99 and str(x).contains(order[i]): ix = i
			if iy == 99 and str(y).contains(order[i]): iy = i
		return ix < iy)
	return out

## Lay props out in a room: each GROUP starts its own row(s) (brewhouse, then
## fermentors, then brights + the rest); rows wrap west→east, are centred, and
## spread evenly down the room (minus `reserve_south` px kept clear at the
## south wall for pallets / barrels).
func _pack(r: Rect2, groups: Array, reserve_south := 0.0, margin := 46.0, gap := -1.0) -> void:
	if gap < 0.0:
		gap = float(entry.get("tank_gap", 30.0))
	var rows: Array = []        # [{items:[], w, d, tall}]
	for g in groups:
		var cur := {"items": [], "w": 0.0, "d": 0.0, "tall": 0.0}
		for p in g:
			if p == null:
				continue
			var w: float = p.foot_width()
			var add := w if (cur["items"] as Array).is_empty() else w + gap
			if float(cur["w"]) + add > r.size.x - margin * 2.0 and not (cur["items"] as Array).is_empty():
				rows.append(cur)
				cur = {"items": [], "w": 0.0, "d": 0.0, "tall": 0.0}
				add = w
			(cur["items"] as Array).append(p)
			cur["w"] = float(cur["w"]) + add
			cur["d"] = maxf(float(cur["d"]), p.foot_depth())
			cur["tall"] = maxf(float(cur["tall"]), p.art_height())
		if not (cur["items"] as Array).is_empty():
			rows.append(cur)
	if rows.is_empty():
		return
	# Tallest rows stand at the back (north), so nothing short hides behind a tall tank.
	rows.sort_custom(func(a, c): return float(a["tall"]) > float(c["tall"]))
	# Vertical: the first row's feet sit just clear of the north wall; the rest
	# share the leftover depth so aisles open up in a roomy brewery.
	var top := r.position.y + margin
	var bottom := r.end.y - margin * 0.5 - reserve_south
	var aisle_min := float(entry.get("aisle", 64.0))
	# Feet-to-feet step to each next row: roomy = the next row's tanks clear the
	# row behind (≈ their art height); tight = just its depth + an aisle.
	var steps_roomy: Array = []
	var steps_tight: Array = []
	for i in range(1, rows.size()):
		var d := float(rows[i]["d"])
		steps_tight.append(d + aisle_min)
		steps_roomy.append(maxf(d + aisle_min, float(rows[i]["tall"]) * 0.9))
	var need_roomy := float(rows[0]["d"])
	var need_tight := float(rows[0]["d"])
	for k in steps_roomy.size():
		need_roomy += float(steps_roomy[k])
		need_tight += float(steps_tight[k])
	var avail := bottom - top
	# Short room: blend each step between tight and roomy as far as the depth allows.
	var blend := 1.0
	if need_roomy > avail:
		blend = clampf((avail - need_tight) / maxf(1.0, need_roomy - need_tight), 0.0, 1.0)
		if blend < 0.5 and rows.size() > 1:
			tight_rows += 1
	var steps: Array = []
	var need := float(rows[0]["d"])
	for k in steps_roomy.size():
		var s := lerpf(float(steps_tight[k]), float(steps_roomy[k]), blend)
		steps.append(s)
		need += s
	var spare := avail - need
	if spare < 0.0:
		overflow += 1
		spare = 0.0
	# Don't stretch silly-far apart: cap the extra per aisle.
	var extra := 0.0
	if rows.size() > 1:
		extra = minf(spare / float(rows.size()), 120.0)
	var y := top + float(rows[0]["d"]) + extra * 0.25
	for i in rows.size():
		var row: Dictionary = rows[i]
		if i > 0:
			y += float(steps[i - 1]) + extra
		var x := r.get_center().x - float(row["w"]) * 0.5
		for p in row["items"]:
			var w: float = p.foot_width()
			p.position = Vector2(x + w * 0.5, y)
			_world.add_child(p)
			placed.append(p)
			x += w + gap

func _build_brewery() -> void:
	var paint := _paint()
	var odd := bool((entry.get("extras", {}) as Dictionary).get("mismatched", false))
	var bh_row: Array = []
	var fv_row: Array = []
	var props: Array = []
	for k in _bh_roles(int(entry["bh"])):
		bh_row.append(_make_prop("tank", k, paint))
	var i := 0
	for fv in entry.get("fv", []):
		for n in int(fv[2]):
			var key := NpcTankProp.fermentor_key(str(fv[0]), int(fv[1]))
			fv_row.append(_make_prop("fermentor", key, _odd_paint(i) if odd else paint))
			i += 1
	var bbt: Array = entry.get("bbt", [15, 1])
	for n in int(bbt[1]):
		props.append(_make_prop("tank", NpcTankProp.bbt_key(int(bbt[0])), paint))
	var ex: Dictionary = entry.get("extras", {})
	for n in int(ex.get("foeders", 0)):
		props.append(_make_prop("sour", "foeder", {}))
	for n in int(ex.get("blend_tank", 0)):
		props.append(_make_prop("sour", "blend_tank", {}))
	var b: Rect2 = rooms["brewery"]
	# Packaging lines first: they claim a band along the south side (with a
	# walking aisle against the wall so the doors stay reachable).
	var line_top := _build_pack_lines(b, props)
	var loose := int(ex.get("pallets", 0)) + int(ex.get("bottle_pallets", 0)) + int(ex.get("barrels", 0))
	var south := b.end.y - line_top
	if loose > 0:
		south += 120.0
	_pack(rooms["brewery"], [bh_row, fv_row, props], south)
	# loose stuff just north of the lines (or along the south wall): pallets, barrels
	var sx := b.position.x + 60.0
	var sy := line_top - 26.0
	for n in int(ex.get("pallets", 0)):
		sx = _flat_sprite("res://assets/sour_equipment/pallet_stack.png", "pallet_stack", Vector2(sx, sy), b) + 14.0
	for n in int(ex.get("bottle_pallets", 0)):
		sx = _flat_sprite("res://assets/sour_equipment/bottle_pallet.png", "bottle_pallet", Vector2(sx, sy), b) + 14.0
	if int(ex.get("barrels", 0)) > 0:
		_barrel_rack(Rect2(Vector2(sx, sy - 90.0), Vector2(b.end.x - sx - 40.0, 90.0)), int(ex["barrels"]))

# ── Packaging lines ───────────────────────────────────────────────────────────

const LINE_AISLE := 120.0     # walkway between the lines and the south wall
const LINE_GAP := 30.0        # between two stacked lines

## The real canning / bottling line art (PackagingLineArt), at the highest tier
## the brewhouse earns that still fits the room, running with this brewery's
## colours. Returns the y of the top of the packaging band (b.end.y if none).
## "bottle750" adds the sour 750 ml bottler to `props` instead (packed with tanks).
func _build_pack_lines(b: Rect2, props: Array) -> float:
	var y_floor := b.end.y - LINE_AISLE
	var top := b.end.y
	for kind in entry.get("pack", []):
		if str(kind) == "bottle750":
			props.append(_make_prop("sour", "bottler750", {}))
			continue
		var lt := PackagingLineSpec.CAN if str(kind) == "can" else PackagingLineSpec.BOTTLE
		var tier := PackagingLineSpec.max_tier_for_brewhouse(lt, int(entry["bh"]))
		var rr := Rect2()
		while tier >= 0:
			rr = _line_reserved(lt, tier)
			if rr.size.x <= b.size.x - 60.0:
				break
			tier -= 1
		if tier < 0:
			overflow += 1
			continue
		# centre the whole cell (pads included) across the room, bottom on y_floor
		var centre := Vector2(b.get_center().x - rr.get_center().x, y_floor - rr.end.y)
		if centre.y + rr.position.y < b.position.y + 200.0:
			overflow += 1
			continue
		_add_line(lt, tier, centre)
		top = centre.y + rr.position.y
		y_floor = top - LINE_GAP
	return top

func _line_reserved(lt: int, tier: int) -> Rect2:
	var half := PackagingLineSpec.size_px(lt, tier) * 0.5
	var pc := PackagingLineSpec.pad_counts(lt, tier)
	var lc := PackagingLineSpec.lane_counts(lt, tier)
	return PackagingLineSpec.reserved_rect(half, lc.x + lc.y > 0, pc.y, pc.x)

var lines: Array = []          # PackagingLineArt nodes (tests read this)

func _add_line(lt: int, tier: int, at: Vector2) -> void:
	var cell := Node2D.new()
	cell.name = "PackLine%d" % lines.size()
	cell.position = at
	_world.add_child(cell)
	var art := PackagingLineArt.new()
	art.setup(lt, tier)
	art.brand_color = _trim_color()
	var name_txt := str(entry["name"]).split(" ")[0].to_upper()
	art.set_beer_design({"container": LiveryDesign.ContainerType.CAN_12, "finish": LiveryDesign.Finish.GLOSS,
		"glass": LiveryDesign.GlassColor.BROWN, "base_color": "#" + _trim_color().to_html(false),
		"lid_color": "#" + _wall_color().to_html(false), "crown_color": "#" + _trim_color().to_html(false),
		"elements": [LiveryDesign.new_text(name_txt, 34.0)]})
	var half := PackagingLineSpec.size_px(lt, tier) * 0.5
	var pc := PackagingLineSpec.pad_counts(lt, tier)
	art.in_pads = PackagingLineSpec.in_pad_offsets(half, pc.x)
	art.out_pads = PackagingLineSpec.out_pad_offsets(half, pc.y)
	var lc := PackagingLineSpec.lane_counts(lt, tier)
	art.in_lane = PackagingLineSpec.in_lane_offsets(half, lc.x, pc.x)
	art.out_lane = PackagingLineSpec.out_lane_offsets(half, lc.y, pc.y)
	art.running = true
	art.demo_cases_per_s = 0.5      # display only: cases keep landing on the end pads
	cell.add_child(art)
	lines.append(art)
	# a full pallet of empties waiting on each start pad / infeed slot
	var empties := can_stack_script if lt == PackagingLineSpec.CAN else bottle_stack_script
	for p in art.in_pads + art.in_lane:
		_empties_pallet(cell, p, empties)
	# the machine itself is solid; the pads stay walkable
	var body := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = half * 2.0
	cs.shape = rs
	body.add_child(cs)
	cell.add_child(body)

const can_stack_script := preload("res://scripts/brewing/can_stack_view.gd")
const bottle_stack_script := preload("res://scripts/brewing/bottle_stack_view.gd")

## A static wood pallet (the real deck + front-face renders) loaded with empties.
func _empties_pallet(parent: Node2D, at: Vector2, view_script: Script) -> void:
	var pal := Node2D.new()
	pal.position = at
	pal.z_index = 2
	parent.add_child(pal)
	var top := TextureRect.new()
	top.texture = load("res://assets/brewery/pallet/pallet_top.png")
	top.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	top.stretch_mode = TextureRect.STRETCH_SCALE
	top.size = Vector2(64, 90)
	top.position = Vector2(-32, -45)
	pal.add_child(top)
	var face := TextureRect.new()
	face.texture = load("res://assets/brewery/pallet/pallet_front.png")
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_SCALE
	face.size = Vector2(64, 7)
	face.position = Vector2(-32, 45)
	pal.add_child(face)
	var v: Node2D = view_script.new()
	pal.add_child(v)

## A plain sour-gear sprite (pallets) with its feet at pos. Returns its east edge x.
func _flat_sprite(path: String, key: String, pos: Vector2, room: Rect2) -> float:
	var meta: Dictionary = NpcTankProp.meta_for("sour").get(key, {})
	if meta.is_empty() or not ResourceLoader.exists(path):
		return pos.x
	var w := float(meta.get("w", 200)) * 0.5
	if pos.x + w > room.end.x - 30.0:
		overflow += 1
		return pos.x
	var s := Sprite2D.new()
	s.texture = load(path)
	s.centered = false
	var anc: Array = meta.get("anchor", [0, 0])
	s.offset = -Vector2(float(anc[0]), float(anc[1]))
	s.scale = Vector2(0.5, 0.5)
	s.position = pos + Vector2(float(anc[0]) * 0.5, 0)
	_world.add_child(s)
	return pos.x + w

## Barrels on their sides in racks, 2 high, filling rect r (row by row).
func _barrel_rack(r: Rect2, count: int) -> void:
	var tex_path := "res://assets/props/barrels/barrel_53_end.png"
	if not ResourceLoader.exists(tex_path) or count <= 0:
		return
	var tex: Texture2D = load(tex_path)
	var sc := GAME_PXM / BARREL_PXM
	var bw := tex.get_width() * sc
	var bh := tex.get_height() * sc
	var per_row := maxi(1, int((r.size.x) / (bw + 4.0)))
	var placed_n := 0
	var y := r.position.y + bh * 2.0
	while placed_n < count and y <= r.end.y + 1.0:
		var rack := Node2D.new()          # one y-sorted rack per row
		rack.position = Vector2(r.position.x, y)
		_world.add_child(rack)
		for c in per_row:
			for level in 2:
				if placed_n >= count:
					break
				var s := Sprite2D.new()
				s.texture = tex
				s.scale = Vector2(sc, sc)
				s.centered = false
				s.position = Vector2(c * (bw + 4.0), -bh * (level + 1) + level * 6.0)
				s.z_index = level
				rack.add_child(s)
				placed_n += 1
		var body := StaticBody2D.new()
		var cs := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.size = Vector2(minf(per_row, ceili(float(count) / 2.0)) * (bw + 4.0), 18.0)
		cs.shape = rs
		cs.position = Vector2(rs.size.x * 0.5, -9.0)
		body.add_child(cs)
		rack.add_child(body)
		y += bh * 2.0 + 56.0
	if placed_n < count:
		overflow += 0   # a full barrel room just shows what fits — fine

func _build_annex() -> void:
	var an: Dictionary = entry["annex"]
	var a: Rect2 = rooms["annex"]
	var props: Array = []
	for fv in an.get("fv", []):
		for n in int(fv[2]):
			props.append(_make_prop("fermentor", NpcTankProp.fermentor_key(str(fv[0]), int(fv[1])), _paint()))
	for n in int(an.get("coolship", 0)):
		props.append(_make_prop("sour", "coolship", {}))
	for n in int(an.get("foeders", 0)):
		props.append(_make_prop("sour", "foeder", {}))
	var used_bottom := a.position.y
	if not props.is_empty():
		_pack(a, [props], 160.0 if int(an.get("barrels", 0)) > 0 else 0.0)
		for p in placed:
			if a.has_point(p.position):
				used_bottom = maxf(used_bottom, p.position.y)
	if int(an.get("barrels", 0)) > 0:
		var top := used_bottom + 30.0 if used_bottom > a.position.y else a.position.y + 30.0
		_barrel_rack(Rect2(Vector2(a.position.x + 40.0, top), Vector2(a.size.x - 80.0, a.end.y - top - 30.0)), int(an["barrels"]))
	var lbl := _world_label({"barrel_room": "Barrel room", "coolship_loft": "Coolship loft & foeders",
		"tank_yard": "Tank yard"}.get(str(an.get("kind", "")), ""), Vector2(a.position.x + 20.0, a.position.y + 6.0), 14)
	lbl.z_index = -4

# ── Taproom ───────────────────────────────────────────────────────────────────

func _load_bar_meta() -> void:
	var f := FileAccess.open(BAR_DIR + "bar_meta.json", FileAccess.READ)
	if f:
		var j = JSON.parse_string(f.get_as_text())
		if j is Dictionary:
			_bar_meta = j

func _bar_sprite(key: String, pos: Vector2, sc: float, solid_size := Vector2.ZERO) -> Sprite2D:
	var path := BAR_DIR + key + ".png"
	if not ResourceLoader.exists(path) or not _bar_meta.has(key):
		return null
	var m: Dictionary = _bar_meta[key]
	var s := Sprite2D.new()
	s.texture = load(path)
	s.centered = false
	s.offset = -Vector2(float(m["anchor"][0]), float(m["anchor"][1]))
	s.scale = Vector2(sc, sc)
	s.position = pos
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_world.add_child(s)
	if solid_size != Vector2.ZERO:
		var body := StaticBody2D.new()
		var cs := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.size = solid_size
		cs.shape = rs
		cs.position = Vector2(0, -solid_size.y * 0.5)
		body.add_child(cs)
		s.add_child(body)
		body.scale = Vector2(1.0 / sc, 1.0 / sc)
	return s

func _build_taproom() -> void:
	var t: Rect2 = rooms["taproom"]
	var style := str(entry.get("bar", "pub"))
	var lay := str(entry.get("layout", "side"))
	var custom: Dictionary = entry.get("custom", {})
	# The bar: along the north side of the taproom (south of the brewery box for glass_box).
	var bar_y := t.position.y + 120.0
	var bar_x := t.get_center().x
	if lay == "glass_box":
		var b: Rect2 = rooms["brewery"]
		bar_y = b.end.y + 150.0
	var bm: Dictionary = _bar_meta.get("bar_" + style, {"w": 1000})
	var room_w := t.size.x - 80.0
	var sc := minf(0.5, room_w / float(bm.get("w", 1000)))
	var bar_w := float(bm.get("w", 1000)) * sc
	_bar_sprite("bar_" + style, Vector2(bar_x, bar_y), sc, Vector2(bar_w * 0.98, 26.0))
	if custom.has("bartop"):
		var top := ColorRect.new()          # the custom bar top: a slab over the counter
		top.size = Vector2(bar_w * 0.97, 9.0)
		top.position = Vector2(bar_x - top.size.x * 0.5, bar_y - float(bm.get("h", 110)) * sc + 2.0)
		top.color = BARTOPS.get(str(custom["bartop"]), Color.WHITE)
		var sheen := ColorRect.new()
		sheen.size = Vector2(top.size.x, 2.0)
		sheen.color = Color(1, 1, 1, 0.35)
		top.add_child(sheen)
		var holder := Node2D.new()            # y-sorts with the bar, drawn just over it
		holder.position = Vector2(0, bar_y + 0.5)
		top.position.y -= holder.position.y
		holder.add_child(top)
		_world.add_child(holder)
	# Back bar: tap count on the wall behind (small labelled strip).
	var taps := int(entry.get("taps", 8))
	var backbar := ColorRect.new()
	backbar.size = Vector2(minf(bar_w * 0.9, taps * 16.0 + 20.0), 10.0)
	backbar.position = Vector2(bar_x - backbar.size.x * 0.5, bar_y - 90.0 * minf(1.0, sc * 2.0))
	backbar.color = Color(0.82, 0.82, 0.84)
	backbar.z_index = -4
	add_child(backbar)
	for k in taps:
		var h := ColorRect.new()
		h.size = Vector2(5, 14)
		h.position = backbar.position + Vector2(10.0 + k * (backbar.size.x - 20.0) / maxf(1.0, taps - 1), -12.0)
		h.color = _trim_color()
		h.z_index = -4
		add_child(h)
	# Stools in front of the bar.
	var stool_m: Dictionary = _bar_meta.get("stool_" + style, {})
	var n_stools := clampi(int(bar_w / 46.0), 2, 12)
	for k in n_stools:
		var sx := bar_x - bar_w * 0.5 + (k + 0.5) * bar_w / n_stools
		if not stool_m.is_empty():
			_bar_sprite("stool_" + style, Vector2(sx, bar_y + 34.0), 0.5)
	bar_spot = Vector2(bar_x + bar_w * 0.5 - 30.0, bar_y + 70.0)
	# Tables + 4 chairs each, on a grid over the whole room, kept off the bar,
	# the glass brewery box, the bar spot and the front-door lane.
	var keep_out: Array = [
		Rect2(Vector2(bar_x - bar_w * 0.5 - 40.0, bar_y - 130.0), Vector2(bar_w + 80.0, 230.0)),
		Rect2(Vector2(door_pos.x - DOOR_W, t.end.y - 200.0), Vector2(DOOR_W * 2.0, 200.0)),
	]
	if lay == "glass_box":
		keep_out.append((rooms["brewery"] as Rect2).grow(70.0))
	var want := 0 if in_hall else int(ceil(float(entry.get("seats", 20)) / 4.0))     # tables make way for the fest
	var cell := Vector2(170.0, 150.0)
	var inner := Rect2(t.position + Vector2(50.0, 70.0), t.size - Vector2(100.0, 110.0))
	var cols := maxi(1, int(inner.size.x / cell.x))
	var rows_n := maxi(0, int(inner.size.y / cell.y))
	var made := 0
	# fill from the south (the door end) up, so small rooms still get tables by the door
	for r in range(rows_n - 1, -1, -1):
		for c in cols:
			if made >= want:
				break
			var cx := inner.position.x + (c + 0.5) * inner.size.x / cols
			var cy := inner.position.y + (r + 0.5) * inner.size.y / rows_n + 30.0
			var foot := Rect2(Vector2(cx - 70.0, cy - 60.0), Vector2(140.0, 110.0))
			var blocked := false
			for k in keep_out:
				if (k as Rect2).intersects(foot):
					blocked = true
					break
			if blocked:
				continue
			_table_set(style, Vector2(cx, cy))
			made += 1
	if home:
		return
	_world_label("%d taps · %d seats" % [taps, int(entry.get("seats", 0))], Vector2(t.position.x + 16.0, t.position.y + 8.0), 12).z_index = -4

var tables: Array = []              # table centres (fest-day attendees sit at them)

func _table_set(style: String, at: Vector2) -> void:
	tables.append(at)
	_bar_sprite("chair_%s_back" % style, at + Vector2(0, -26), 0.5)
	_bar_sprite("table_" + style, at, 0.5, Vector2(56, 22))
	_bar_sprite("chair_%s_faceright" % style, at + Vector2(-48, 4), 0.5)
	_bar_sprite("chair_%s_faceleft" % style, at + Vector2(48, 4), 0.5)
	_bar_sprite("chair_%s_front" % style, at + Vector2(0, 30), 0.5)

# ── People ────────────────────────────────────────────────────────────────────

func _spawn_brewer() -> void:
	brewer_npc = _spawn_person(entry, bar_spot + Vector2(-90.0, 10.0))

## A catalog brewery's brewer standing at pos (council look or catalog look).
func _spawn_person(e: Dictionary, pos: Vector2) -> Node2D:
	var who := str(e.get("brewer", ""))
	var npc: Node2D = null
	if bool(e.get("council", false)) and NpcAppearances.has(who):
		npc = NpcAppearances.spawn(who, _world, pos)
	else:
		var scene: PackedScene = load("res://scenes/npcs/npc_brewer.tscn")
		if scene:
			npc = scene.instantiate()
			npc.set("npc_name", who)
			_world.add_child(npc)
			npc.global_position = pos
			var look := NpcBreweryCatalog.look_for(e)
			var vis := npc.get_node_or_null("Visual") as AnimatedSprite2D
			if look and vis:
				vis.sprite_frames = CharacterBuilder.build_frames(look)
				vis.offset = CharacterBuilder.SPRITE_OFFSET
				vis.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				var ss := float(npc.get("sprite_scale")) if npc.get("sprite_scale") != null else 2.0
				vis.scale = Vector2(ss, ss)
				if vis.sprite_frames.has_animation("idle_down"):
					vis.play("idle_down")
	if npc:
		var lines: Array = e.get("greeting", [])
		if not lines.is_empty() and (not bool(e.get("council", false)) or (npc.get("dialogue") as Array).size() <= 3):
			npc.set("dialogue", lines.duplicate())
	return npc

# ── Exit, player, camera, HUD ─────────────────────────────────────────────────

func _build_exit() -> void:
	if home and in_hall:
		_exit_area(door_pos + Vector2(0, 62.0))
		_world_label("⬇ Exit, out to your lot", door_pos + Vector2(-76.0, 14.0), 12).z_index = 6
		return
	if home:
		for at in [Vector2(0, grounds.depth + 90.0), Vector2(0, -26)]:     # the gate, and your own front door
			_exit_area(door_pos + at)
		_world_label("⬇ Exit, back to your lot", _exit_pos() + Vector2(-80.0, 28.0), 12).z_index = -4
		_world_label("⬆ Into your brewery", door_pos + Vector2(-66.0, 14.0), 12).z_index = -4
		return
	var mat := ColorRect.new()
	mat.size = Vector2(DOOR_W, 26.0)
	mat.position = door_pos + Vector2(-DOOR_W * 0.5, 4.0)
	mat.color = _trim_color().darkened(0.2)
	mat.z_index = -15
	add_child(mat)
	_exit_area(_exit_pos() + Vector2(0, 40.0))
	_world_label("⬇ Exit — back to the lot", _exit_pos() + Vector2(-80.0, 28.0), 12).z_index = -4
	# The sign over the door.
	var sign := _world_label(str(entry["name"]), Vector2(door_pos.x - 200.0, door_pos.y - 44.0), 18)
	sign.custom_minimum_size = Vector2(400, 0)
	sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign.add_theme_color_override("font_color", _trim_color().lightened(0.2))
	sign.z_index = -4

func _exit_area(at: Vector2) -> void:
	var exit := Area2D.new()
	exit.name = "ExitDoor"
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(DOOR_W, 30.0)
	cs.shape = rs
	exit.add_child(cs)
	exit.position = at
	exit.body_entered.connect(_on_exit_body)
	_world.add_child(exit)

func _world_label(text: String, pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.92, 0.9, 0.84))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	add_child(l)
	return l

## The way out: the garden gate, the festival gate, or the door when the fest is indoors.
func _exit_pos() -> Vector2:
	if in_hall:
		return door_pos
	return door_pos + Vector2(0, ((grounds.depth if grounds else FestGrounds.DEPTH) if fest_mode else BreweryGarden.DEPTH) + 50.0)

func player_spawn() -> Vector2:
	if in_hall:
		return door_pos + Vector2(0, -70.0)
	return door_pos + (Vector2(0, grounds.depth - 240.0) if grounds else Vector2(0, BreweryGarden.DEPTH - 90.0))

func _player() -> Node2D:
	var p := get_tree().get_first_node_in_group("player") as Node2D
	return p if p else find_child("Player", true, false) as Node2D

## Run `cb` after `frames` frames. Not `await`: if the scene is left in the
## meantime, Godot drops a signal connection to a freed node by itself, where
## a resumed await errors ("class instance is gone").
func _after_frames(frames: int, cb: Callable) -> void:
	if frames <= 0:
		cb.call()
		return
	get_tree().process_frame.connect(_after_frames.bind(frames - 1, cb), CONNECT_ONE_SHOT)

func _place_player() -> void:
	_after_frames(3, _place_player_now)     # PlayerMover places the player a frame after load

func _place_player_now() -> void:
	var pl := _player()
	if pl:
		pl.global_position = player_spawn()
	if home:                                    # the welcome panel pauses the game: don't leave the camera on the roof
		_after_frames(1, _settle_cameras)

func _settle_cameras() -> void:
	for cam in get_tree().root.find_children("*", "Camera2D", true, false):
		(cam as Camera2D).reset_smoothing()
		(cam as Camera2D).force_update_scroll()

func _clamp_camera() -> void:
	_after_frames(2, _clamp_camera_now)

func _clamp_camera_now() -> void:
	var r := bounds()
	if garden:
		r = r.merge(Rect2(door_pos.x - garden.half_w, door_pos.y, garden.half_w * 2.0, BreweryGarden.DEPTH - 100.0))
	elif grounds and not in_hall:
		r = r.merge(Rect2(door_pos.x - grounds.half_w, door_pos.y, grounds.half_w * 2.0, grounds.depth - 100.0))
	r = r.grow(220.0)
	if home and not in_hall:                    # stay with the festival: the farm and the neighbours are further out
		r.position.x = door_pos.x - grounds.half_w - 170.0
		r.size.x = grounds.half_w * 2.0 + 340.0
	r.position.y -= WALL_FACE
	for cam in get_tree().root.find_children("*", "Camera2D", true, false):
		var c := cam as Camera2D
		c.limit_left = int(r.position.x)
		c.limit_top = int(r.position.y)
		c.limit_right = int(r.end.x)
		c.limit_bottom = int(r.end.y)

func _on_exit_body(body: Node) -> void:
	if body != _player():
		return
	var fdy = get_node_or_null("/root/FestDay")
	if fest_mode and skipping:                                 # the awards are seconds away
		return
	# FEST DAY: off before the awards? Offer to hold them now.
	if fest_mode and fdy and fdy.active and fdy.ceremony.is_empty():
		_open_fest_ui("leave")
		return
	# Too drunk to drive home — pay for a ride or sober up first.
	if fest_mode and not home and fdy and fdy.is_drunk():      # (at home you can walk)
		_open_fest_ui("drunk")
		return
	_leave()

func _leave() -> void:
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.has_method("go_to"):
		var grid = get_node_or_null("/root/SiteGrid")
		pm.go_to(OUTSIDE_SCENE, grid.outside_exit_spawn("brewery") if home and grid else OUTSIDE_SPAWN)
	else:
		get_tree().change_scene_to_file(OUTSIDE_SCENE)

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 15)
	_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_hud.add_theme_constant_override("outline_size", 5)
	var water := NpcBreweryCatalog.water_name(entry)
	if not water.to_lower().contains("water"):
		water += " water"
	if home:
		layer.add_child(_hud)
		return
	_hud.text = "%s  ·  %s\n%d BBL brewhouse  ·  %s  ·  %s" % [
		str(entry["name"]), str(entry.get("borough", "")), int(entry["bh"]), water, str(entry["brewer"])]
	layer.add_child(_hud)
	_prompt = Label.new()
	_prompt.add_theme_font_size_override("font_size", 16)
	_prompt.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_prompt.add_theme_constant_override("outline_size", 5)
	_prompt.text = "E / A — talk business at the bar (sell malt & hops, their fests)"
	_prompt.visible = false
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.position = Vector2(-260, -60)
	layer.add_child(_prompt)
	# bar spot marker on the floor
	var mark := ColorRect.new()
	mark.size = Vector2(60, 6)
	mark.position = bar_spot + Vector2(-30, 10)
	mark.color = Color(1.0, 0.85, 0.45, 0.55)
	mark.z_index = -14
	add_child(mark)

func _near_bar() -> bool:
	var pl := _player()
	return pl != null and pl.global_position.distance_to(bar_spot) < 80.0

func _process(_delta: float) -> void:
	if grounds:
		var pl := _player()
		_focus = grounds.focus(pl.global_position) if pl and not _screen_open and fest_ui == null else {}
		grounds.show_focus(_focus)
		var fdy = get_node_or_null("/root/FestDay")
		_check_awards(fdy)
		if home:
			_hud.text = _home_hud(fdy)
			return
		_hud.text = "%s  ·  hosted by %s\n%s" % [fdy.fest, fdy.host,
			"The awards are done. Head out through the gate when you're ready." if not fdy.ceremony.is_empty() else
			_awards_line(fdy)]
	elif _prompt:
		_prompt.visible = _near_bar() and not _screen_open and fest_ui == null

func _home_hud(fdy) -> String:
	var t := "Your %s  ·  %s  ·  hosting bonus +%d%%\n" % [fdy.fest, fdy.host_mood(), roundi(fdy.host_bonus() * 100.0)]
	if not fdy.ceremony.is_empty():
		return t + "The awards are done. What a day!"
	t += _awards_line(fdy)
	for c in grounds.chores:
		t += "\n❗ " + str(c["label"])
	return t

func _unhandled_input(event: InputEvent) -> void:
	if _screen_open or fest_ui != null or skipping or not event.is_action_pressed("interact"):
		return
	if fest_mode:
		if not _focus.is_empty():
			get_viewport().set_input_as_handled()
			use_place(_focus)
		return
	if not _near_bar():
		return
	get_viewport().set_input_as_handled()
	if brewer_npc and brewer_npc.has_method("ask_birding") and brewer_npc.ask_birding():
		return   # first things first: what's "gone birding"?
	open_business()

# ── FEST DAY ──────────────────────────────────────────────────────────────────

## The festival fills the lot in front of the building: tents, stage, crowd.
func _build_fest() -> void:
	var tm := get_node("/root/TimeManager")           # no midnight in the middle of the party
	var fdy := get_node("/root/FestDay")
	tm.hold_min = fdy.AWARDS_MIN
	if not fdy.awards_ahead():
		fdy.called = true                             # you came in the evening: no hurry, start them when you like
	tree_exiting.connect(func():
		tm.hold_min = -1.0
		tm.end_skip())
	grounds = FestGrounds.new()
	grounds.setup(self)
	var t: Rect2 = rooms["taproom"]
	grounds.position = Vector2(t.get_center().x, t.position.y) if in_hall else door_pos
	_world.add_child(grounds)
	attendee_npcs = grounds.brewers

func _awards_line(fdy) -> String:
	if skipping:
		return "⏩ The afternoon flies by…"
	return "Buzz: %s  ·  %s" % [fdy.buzz_state(), "Awards at 5:00 PM" if fdy.awards_ahead() else "The awards are waiting for you"]

## You've seen it all: the afternoon flies by, then it's straight to the awards.
func skip_to_awards() -> void:
	var fdy := get_node("/root/FestDay")
	skipping = true
	get_node("/root/TimeManager").skip_to(fdy.AWARDS_MIN, fdy.SKIP_SEC)

## 5 PM: "Everyone to the stage!" (once; not while you're in the middle of something).
func _check_awards(fdy) -> void:
	if fdy.called or fdy.awards_ahead() or not fdy.tour_done or not fdy.ceremony.is_empty() or fest_ui != null or _screen_open:
		return
	fdy.called = true
	_open_fest_ui("")
	fest_ui.place = grounds.stations.filter(func(s): return s["kind"] == "stage")[0]
	if skipping:
		skipping = false
		get_node("/root/TimeManager").end_skip()
		fest_ui._awards()
	else:
		fest_ui.open_mode("ready")

## E at a tent, the stage, the judges … or a person in the crowd.
func use_place(place: Dictionary) -> void:
	if place["kind"] == "chore":
		grounds.finish_chore(place)
		return
	_open_fest_ui("")
	fest_ui.open_place(place)

## Open the fest panel (tour on arrival, action menu, "drunk" at the door).
func _open_fest_ui(start_mode: String) -> void:
	if fest_ui != null:
		if start_mode != "":
			fest_ui.open_mode(start_mode)
		return
	fest_ui = FestDayUI.new()
	fest_ui.scene = self
	add_child(fest_ui)
	if start_mode != "":
		fest_ui.open_mode(start_mode)
	fest_ui.tree_exited.connect(func(): fest_ui = null)
	fest_ui.leave_requested.connect(func(_paid): _leave.call_deferred())

## The bar menu: BrewersScreen's single-brewery page.
func open_business() -> Node:
	var ps: PackedScene = load("res://scenes/brewers_screen.tscn")
	if ps == null:
		return null
	var scr = ps.instantiate()
	scr.open_brewery(str(entry["name"]), true)
	add_child(scr)
	_screen_open = true
	scr.closed.connect(func(): _screen_open = false)
	scr.tree_exited.connect(func(): _screen_open = false)
	return scr
