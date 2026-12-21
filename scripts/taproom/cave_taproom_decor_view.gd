# cave_taproom_decor_view.gd — draws the placed cave-stone / copper taproom pieces with
# their Blender art (tools/blender/build_cave_decor_assets.py → assets/taproom/cave_decor/):
#   * a BAR TOP (hammered_copper_bar_top, slate inlay or the veined marble flight rail) that
#     replaces the counter's top surface: laid exactly over the bar art's top, from one end
#     of the counter to the other, so it grows with the bar. The serving station's mat and
#     brace rails still draw on top of it.
#   * the cave rock mosaic — a floor runner under the bar stools
#   * raw quartz & copper accents — a copper draft tower on the bar top + backlit quartz
#     sconces on the bar front between the stools
#
# Lives in TaproomBarArt right after its bar sprite, so it turns with the room
# (TaproomView) and draws over the counter but under the bar plants, stools and guests.
extends Node2D
class_name CaveTaproomDecorView

const ART_DIR := "res://assets/taproom/cave_decor/"
const ART_SCALE := 0.5                 # art is rendered at 2 image px per game px
# Where the bar art draws the counter's TOP (game px from the counter's front-centre floor
# point, the point TaproomBarArt anchors the bar sprite on). Measured on
# assets/taproom/bar/bar_<style>.png (open view) and bar_<style>_side.png (closed view).
const FRONT_TOP_BACK_Y := -50.4        # open view: back edge of the top
const FRONT_TOP_FRONT_Y := -34.4       # open view: front edge (the slab's lip hangs below)
const SIDE_LIFT := -37.5               # closed view: the top sits this far up-screen
const SIDE_FRONT_X := -6.9             # closed view: front (customer) edge of the top
const SIDE_BACK_X := 28.6              # closed view: back (bartender) edge
const OVERHANG := 1.5                  # the top runs a hair past both ends of the counter
const MOSAIC_GAP := 2.0                # floor runner starts this far in front of the counter
const SCONCE_Y := -15.0                # open view: sconce plate on the bar's front face
const TOWER_GAP := 22.0                # draft tower: this far left of the serving station
const BAR_HALF_FALLBACK := 250.0

var _meta: Dictionary = {}
var _floor: Node2D        # room space: the mosaic runner turns with the floor
var _upr: Node2D          # upright on screen at the counter's front point: top, tower, sconces
var _glow: Node2D         # additive halo behind each quartz sconce
var _glow_tex: Texture2D
var _texs: Dictionary = {}


static func ensure(host: Node) -> CaveTaproomDecorView:
	var taproom := host.get_node_or_null("World/Taproom")
	if taproom == null:
		taproom = host
	var art := taproom.get_node_or_null("TaproomBarArt")
	var parent: Node = art if art else taproom
	var existing := parent.get_node_or_null("CaveTaproomDecorView") as CaveTaproomDecorView
	if existing:
		existing.refresh()
		return existing
	var view := CaveTaproomDecorView.new()
	view.name = "CaveTaproomDecorView"
	parent.add_child(view)
	var bar := parent.get_node_or_null("BarSprite")
	if bar:
		parent.move_child(view, bar.get_index() + 1)   # over the counter, under plants + stools
	return view


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # like the bar art
	var f := FileAccess.open(ART_DIR + "cave_decor_meta.json", FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			_meta = m
	_floor = Node2D.new()
	_floor.name = "CaveMosaic"
	add_child(_floor)
	_floor.draw.connect(_draw_floor)
	_upr = Node2D.new()
	_upr.name = "CaveBarPieces"
	_upr.z_index = 1
	_upr.add_to_group("room_upright")
	add_child(_upr)
	_upr.draw.connect(_draw_upright)
	_glow = Node2D.new()
	_glow.name = "QuartzGlow"
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_upr.add_child(_glow)
	_glow.draw.connect(_draw_glow)
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.82, 0.55, 0.55))
	grad.set_color(1, Color(1.0, 0.70, 0.40, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	_glow_tex = gt
	var gm := get_node_or_null("/root/GameManager")
	if gm:
		if gm.has_signal("cave_decor_changed"):
			gm.cave_decor_changed.connect(refresh)
		if gm.has_signal("bar_style_changed"):
			gm.bar_style_changed.connect(func(_s): refresh())
		if gm.has_signal("serving_slots_changed"):         # station width moves the sconces
			gm.serving_slots_changed.connect(func(_n): refresh())
	var tv := get_node_or_null("/root/TaproomView")
	if tv and tv.has_signal("view_swapped"):
		tv.view_swapped.connect(func(_t): refresh())
	refresh()


func refresh() -> void:
	if _upr == null:
		return
	_load_art()
	_upr.position = _front()
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		_upr.rotation = tv.room_upright_rot()
	_floor.queue_redraw()
	_upr.queue_redraw()
	_glow.queue_redraw()


# ── geometry ─────────────────────────────────────────────────────────────────
func _taproom() -> Node:
	var p := get_parent()
	return p.get_parent() if p and p.name == "TaproomBarArt" else p


func _counter() -> Node2D:
	var t := _taproom()
	return t.get_node_or_null("BarCounter") as Node2D if t else null


## Counter front-centre floor point (room px) — TaproomBarArt's bar sprite anchor.
func _front() -> Vector2:
	var c := _counter()
	return (c.position if c else Vector2(1600, 230)) + Vector2(0.0, 15.0)


## Room x of the counter's two ends, read off the counter itself so a longer bar works.
func _bar_span() -> Vector2:
	var c := _counter()
	if c == null:
		return Vector2(1600 - BAR_HALF_FALLBACK, 1600 + BAR_HALF_FALLBACK)
	var vis := c.get_node_or_null("Visual") as Control
	if vis:
		var x0: float = c.position.x + vis.position.x
		return Vector2(x0, x0 + vis.size.x)
	return Vector2(c.position.x - BAR_HALF_FALLBACK, c.position.x + BAR_HALF_FALLBACK)


func _quarters() -> int:
	var tv := get_node_or_null("/root/TaproomView")
	return int(tv.room_screen_quarters()) if tv else 0


## Room point → the upright pieces' local space (screen-aligned, origin at the front point).
func _to_upr(room_pt: Vector2) -> Vector2:
	return (room_pt - _front()).rotated(float(_quarters()) * PI * 0.5)


## Art is loaded up front (refresh) and only looked up while drawing: a texture loaded for
## the first time inside a draw callback comes out blank white (GL Compatibility).
func _tex(key: String) -> Texture2D:
	return _texs.get(key) as Texture2D


func _load_art() -> void:
	var keys: Array = ["mosaic_floor", "tower_copper", "sconce_quartz"]
	for item_id in CaveTaproomDecor.catalog_ids():
		keys.append("top_%s_front" % item_id)
		keys.append("top_%s_side" % item_id)
	for key in keys:
		var p := ART_DIR + String(key) + ".png"
		if not _texs.has(key) and ResourceLoader.exists(p):
			_texs[key] = load(p)


func _bar_top_id() -> String:
	return CaveTaproomDecor.placed_in_slot("bar_top")


# ── drawing ──────────────────────────────────────────────────────────────────
func _draw_upright() -> void:
	var span := _bar_span()
	var side := _quarters() % 2 == 1
	var top := _bar_top_id()
	if top != "":
		if side:
			_draw_top_side(top, span)
		else:
			_draw_top_front(top, span)
	if CaveTaproomDecor.is_placed("raw_quartz_copper_accents"):
		if not side:
			for p in _sconce_spots(span):
				_draw_sprite("sconce_quartz", p)
		_draw_sprite("tower_copper", _tower_spot(span, side))


func _draw_glow() -> void:
	if not CaveTaproomDecor.is_placed("raw_quartz_copper_accents") or _quarters() % 2 == 1:
		return
	for p in _sconce_spots(_bar_span()):
		var c: Vector2 = p + Vector2(0, -6)
		_glow.draw_texture_rect(_glow_tex, Rect2(c - Vector2(16, 16), Vector2(32, 32)), false)


## The cave rock mosaic: a floor runner along the counter, under the stools.
func _draw_floor() -> void:
	if not CaveTaproomDecor.is_placed("cave_rock_mosaic"):
		return
	var tex := _tex("mosaic_floor")
	var m: Dictionary = _meta.get("mosaic_floor", {})
	if tex == null or m.is_empty():
		return
	var span := _bar_span()
	var y0 := _front().y + MOSAIC_GAP
	var top := y0 - float(m["north_y"]) * ART_SCALE
	_strip_x(_floor, tex, m, span.x + 2.0, span.y - 2.0, top, tex.get_height() * ART_SCALE)


## Open view: the top drawn over the bar sprite's top band, end to end.
func _draw_top_front(item_id: String, span: Vector2) -> void:
	var key := "top_%s_front" % item_id
	var tex := _tex(key)
	var m: Dictionary = _meta.get(key, {})
	if tex == null or m.is_empty():
		return
	var fy := _front().y
	var a := _to_upr(Vector2(span.x - OVERHANG, fy)).x
	var b := _to_upr(Vector2(span.y + OVERHANG, fy)).x
	var sy := (FRONT_TOP_FRONT_Y - FRONT_TOP_BACK_Y) / (float(m["front_y"]) - float(m["back_y"]))
	var y_top := FRONT_TOP_BACK_Y - float(m["back_y"]) * sy
	_strip_x(_upr, tex, m, minf(a, b), maxf(a, b), y_top, tex.get_height() * sy)


## Closed view: the counter runs down the screen; the top is seen from straight above.
func _draw_top_side(item_id: String, span: Vector2) -> void:
	var key := "top_%s_side" % item_id
	var tex := _tex(key)
	var m: Dictionary = _meta.get(key, {})
	if tex == null or m.is_empty():
		return
	var fy := _front().y
	var e0 := _to_upr(Vector2(span.x - OVERHANG, fy)).y + SIDE_LIFT
	var e1 := _to_upr(Vector2(span.y + OVERHANG, fy)).y + SIDE_LIFT
	# which side of the screen the bartender's edge is on (the bar sprite flips with it)
	var back_dir := signf(_to_upr(_front() + Vector2(0, -30)).x)
	if back_dir == 0.0:
		back_dir = 1.0
	var fx_t := SIDE_FRONT_X * back_dir
	var bx_t := SIDE_BACK_X * back_dir
	var fx_i := float(m["front_x"])
	var bx_i := float(m["back_x"])
	var sx := (bx_t - fx_t) / (bx_i - fx_i)
	_upr.draw_set_transform(Vector2(fx_t - fx_i * sx, 0.0), 0.0, Vector2(sx, 1.0))
	_strip_y(_upr, tex, m, minf(e0, e1), maxf(e0, e1), 0.0, float(tex.get_width()))
	_upr.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_sprite(key: String, at: Vector2) -> void:
	var tex := _tex(key)
	var m: Dictionary = _meta.get(key, {})
	if tex == null or m.is_empty():
		return
	var anc: Array = m.get("anchor", [0, 0])
	var size := Vector2(tex.get_width(), tex.get_height()) * ART_SCALE
	_upr.draw_texture_rect(tex, Rect2(at - Vector2(float(anc[0]), float(anc[1])) * ART_SCALE, size), false)


## Quartz sconces on the bar front, one between each pair of open stools.
func _sconce_spots(span: Vector2) -> Array:
	var xs: Array = []
	var t := _taproom()
	if t:
		for n in t.get_children():
			if n is ColorRect and String(n.name).begins_with("Stool") and String(n.name) != "StoolsInfo":
				var r := n as ColorRect
				var cx: float = r.position.x + r.size.x * 0.5
				if ServingStation.seat_open(cx):
					xs.append(cx)
	xs.sort()
	var out: Array = []
	var fy := _front().y
	for i in range(xs.size() - 1):
		var mx: float = (float(xs[i]) + float(xs[i + 1])) * 0.5
		if mx > span.x + 8.0 and mx < span.y - 8.0:
			out.append(Vector2(_to_upr(Vector2(mx, fy)).x, SCONCE_Y))
	return out


## The copper draft tower stands on the bar top just beside the serving station, where
## the bartender pours.
func _tower_spot(span: Vector2, side: bool) -> Vector2:
	var tx := clampf(minf(span.y, ServingStation.x0()) - TOWER_GAP, span.x + 16.0, span.y - 16.0)
	var p := _to_upr(Vector2(tx, _front().y))
	if side:
		var back_dir := signf(_to_upr(_front() + Vector2(0, -30)).x)
		return Vector2((SIDE_FRONT_X + SIDE_BACK_X) * 0.5 * (back_dir if back_dir != 0.0 else 1.0), p.y + SIDE_LIFT)
	return Vector2(p.x, (FRONT_TOP_BACK_Y + FRONT_TOP_FRONT_Y) * 0.5 + 1.0)


# ── strips: left end + repeated middle period + right end, stretched to any length ──
## Along x from a to b (local px), image rows mapped to [y, y + h).
func _strip_x(ci: CanvasItem, tex: Texture2D, m: Dictionary, a: float, b: float, y: float, h: float) -> void:
	var P := float(m["period"])
	var X0 := float(m["x0"])
	var X1 := float(m["x1"])
	var W := float(tex.get_width())
	var H := float(tex.get_height())
	var target := (b - a) / ART_SCALE                    # wanted strip length in image px
	var mid := target - 2.0 * P
	if mid < P * 0.5:                                    # a very short bar: squeeze it whole
		var k := (b - a) / (X1 - X0)
		ci.draw_texture_rect_region(tex, Rect2(a - X0 * k, y, W * k, h), Rect2(0, 0, W, H))
		return
	var n := maxi(1, roundi(mid / P))
	var tw := mid / n * ART_SCALE
	var x := a - X0 * ART_SCALE
	ci.draw_texture_rect_region(tex, Rect2(x, y, (X0 + P) * ART_SCALE, h), Rect2(0, 0, X0 + P, H))
	x += (X0 + P) * ART_SCALE
	for i in n:
		ci.draw_texture_rect_region(tex, Rect2(x, y, tw, h), Rect2(X0 + 2.0 * P, 0, P, H))
		x += tw
	ci.draw_texture_rect_region(tex, Rect2(x, y, (W - X1 + P) * ART_SCALE, h), Rect2(X1 - P, 0, W - X1 + P, H))


## Along y from a to b (local px), image columns mapped to [x, x + w) (in image px when a
## draw transform scales x, as the closed-view top does).
func _strip_y(ci: CanvasItem, tex: Texture2D, m: Dictionary, a: float, b: float, x: float, w: float) -> void:
	var P := float(m["period"])
	var Y0 := float(m["y0"])
	var Y1 := float(m["y1"])
	var W := float(tex.get_width())
	var H := float(tex.get_height())
	var target := (b - a) / ART_SCALE
	var mid := target - 2.0 * P
	if mid < P * 0.5:
		var k := (b - a) / (Y1 - Y0)
		ci.draw_texture_rect_region(tex, Rect2(x, a - Y0 * k, w, H * k), Rect2(0, 0, W, H))
		return
	var n := maxi(1, roundi(mid / P))
	var th := mid / n * ART_SCALE
	var y := a - Y0 * ART_SCALE
	ci.draw_texture_rect_region(tex, Rect2(x, y, w, (Y0 + P) * ART_SCALE), Rect2(0, 0, W, Y0 + P))
	y += (Y0 + P) * ART_SCALE
	for i in n:
		ci.draw_texture_rect_region(tex, Rect2(x, y, w, th), Rect2(0, Y0 + 2.0 * P, W, P))
		y += th
	ci.draw_texture_rect_region(tex, Rect2(x, y, w, (H - Y1 + P) * ART_SCALE), Rect2(0, Y1 - P, W, H - Y1 + P))
