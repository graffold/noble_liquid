extends Node2D
class_name TaproomLights
## Open-hours taproom lighting (user 11-09): "the lights should be on around the tables
## but things like the workshops and forklift should be in the dark — adding tables
## also adds lights". While the taproom is OPEN:
##   • a dim evening base over the whole taproom (cold room excluded)
##   • a warm pool of light over every table (group "taproom_tables" — so a new table
##     brings its own light), along the bar + stools, and across the back-bar taps
## Everything outside the pools (workshops, forklift, pallet jack…) stays dark.
## Rebuilds itself when tables / taps are added, moved or removed.

const TAPROOM := Rect2(1150, 20, 940, 1180)   # x end 2090: incl. the back wall face (TaproomBackWall)
const DIM := Color(0.04, 0.05, 0.10, 0.55)    # same as the brewery's "closed side" dim
const POOL := Color(1.0, 0.80, 0.48)
const TABLE_R := 150.0     # big enough that neighbouring tables' pools overlap (user 11-09)
const BAR_R := 120.0
const TAP_R := 85.0

var _open := false
var _sig := ""
var _dim: Array = []
var _pools: Array = []
static var _glow_tex: Texture2D = null

static func ensure(main: Node) -> TaproomLights:
	var world := main.get_node_or_null("World")
	if world == null:
		return null
	var tl := world.get_node_or_null("TaproomLights") as TaproomLights
	if tl == null:
		tl = TaproomLights.new()
		tl.name = "TaproomLights"
		world.add_child(tl)
	return tl

func set_open(open: bool) -> void:
	_open = open
	if not open:              # closing mid-intro: drop the light-up
		if _intro_tween and _intro_tween.is_valid():
			_intro_tween.kill()
		if is_instance_valid(_intro):
			_intro.queue_free()
		_intro = null
	_sig = ""                 # force a rebuild
	_refresh()

func _ready() -> void:
	var t := Timer.new()
	t.wait_time = 1.0
	t.autostart = true
	t.timeout.connect(_refresh)
	add_child(t)
	var tv := get_node_or_null("/root/TaproomView")
	if tv and tv.has_signal("lights_up"):
		tv.lights_up.connect(play_lights_up)


# ── Opening: the lights come on one by one ───────────────────────────────────
# After the opening swing the room sits under an extra dark cover; each light spot
# is punched through it in order — taps along the wall (north → south, i.e. left to
# right on the turned screen), then the glass shelf + sink, then the bar, then the
# tables from the tap wall outwards. Some lights catch with a little flicker. Then
# the cover lifts and the normal open lighting (islands above) is what's left.
const INTRO_COVER := Color(0.02, 0.02, 0.04, 0.72)
const INTRO_FADE := 0.24      # one light coming on
const INTRO_STEP_TAP := 0.09
const INTRO_STEP_BAR := 0.07
const INTRO_STEP_TABLE := 0.11
const INTRO_GAP := 0.14       # pause between groups
const INTRO_LIFT := 0.45      # cover fading away at the end
const INTRO_MAX := 64

const _INTRO_SHADER := """
shader_type canvas_item;
uniform int count = 0;
uniform vec4 spots[64];     // xy = centre, z = radius, w = how lit (0..1)
uniform vec4 cover : source_color = vec4(0.0, 0.0, 0.0, 0.7);
varying vec2 pos;
void vertex() { pos = VERTEX; }
void fragment() {
	float lit = 0.0;
	for (int i = 0; i < 64; i++) {
		if (i >= count) { break; }
		vec4 s = spots[i];
		float d = distance(pos, s.xy) / s.z;
		lit = max(lit, (1.0 - smoothstep(0.35, 1.0, d)) * s.w);
	}
	COLOR = vec4(cover.rgb, cover.a * (1.0 - lit));
}
"""

var _intro: Node2D = null
var _intro_tween: Tween = null
var _intro_spots: Array = []     # [centre, radius, delay, flicker]
var _intro_end := 0.0

## Ordered light spots for the intro: [[centre (intro-local), radius, delay, flicker]].
func _intro_order() -> Array:
	var tree := get_tree()
	var scene := tree.current_scene
	var taps: Array = []
	for t in tree.get_nodes_in_group("tap_handles"):
		if t is Node2D and TAPROOM.has_point((t as Node2D).global_position):
			taps.append((t as Node2D).to_global(Vector2(0, 10)))
	taps.sort_custom(func(a, b): return a.y < b.y)
	var fixtures: Array = []
	for nm in ["Dishwasher", "GlassStorage"]:
		var fx := scene.get_node_or_null("World/Taproom/" + nm) as Node2D
		if fx:
			fixtures.append(fx.global_position)
	var bar_pts: Array = []
	var bar := scene.get_node_or_null("World/Taproom/BarCounter") as Node2D
	if bar:
		var x := -220.0
		while x <= 220.0:
			bar_pts.append(bar.to_global(Vector2(x, 15.0)))
			x += 110.0
	bar_pts.sort_custom(func(a, b): return a.y < b.y)
	var tables: Array = []
	for t in tree.get_nodes_in_group("taproom_tables"):
		if t is Node2D and TAPROOM.has_point((t as Node2D).global_position):
			tables.append((t as Node2D).global_position)
	# nearest the tap wall (east, big x) first; a row at a time, north → south
	tables.sort_custom(func(a, b):
		var ra := roundi(-a.x / 80.0)
		var rb := roundi(-b.x / 80.0)
		return a.y < b.y if ra == rb else ra < rb)
	var out: Array = []
	var d := 0.0
	var i := 0
	for p in taps:
		out.append([to_local(p), TAP_R * 1.25, d, i % 3 == 1])
		d += INTRO_STEP_TAP
		i += 1
	d += INTRO_GAP
	for p in fixtures:
		out.append([to_local(p), BAR_R * 1.2, d, false])
		d += INTRO_STEP_BAR
	for p in bar_pts:
		out.append([to_local(p), BAR_R * 1.3, d, false])
		d += INTRO_STEP_BAR
	d += INTRO_GAP
	for p in tables:
		out.append([to_local(p), TABLE_R * 1.25, d, i % 4 == 2])
		d += INTRO_STEP_TABLE
		i += 1
	if out.size() > INTRO_MAX:
		out.resize(INTRO_MAX)
	return out

## How lit one spot is at intro time t.
static func _spot_amount(t: float, delay: float, flicker: bool) -> float:
	var x := (t - delay) / INTRO_FADE
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	if flicker:   # catch, stutter, hold
		if x < 0.3:
			return x / 0.3
		if x < 0.5:
			return 0.25
		return lerpf(0.25, 1.0, (x - 0.5) / 0.5)
	return x * x * (3.0 - 2.0 * x)

func play_lights_up() -> void:
	if not _open:
		return
	if _intro_tween and _intro_tween.is_valid():
		_intro_tween.kill()
	if is_instance_valid(_intro):
		_intro.queue_free()
	_intro_spots = _intro_order()
	if _intro_spots.is_empty():
		return
	var last: Array = _intro_spots[_intro_spots.size() - 1]
	_intro_end = float(last[2]) + INTRO_FADE
	_intro = Node2D.new()
	_intro.name = "TaproomLightsIntro"
	_intro.z_index = 101            # over the open-hours dim (100)
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = _INTRO_SHADER
	mat.shader = sh
	mat.set_shader_parameter("cover", INTRO_COVER)
	_intro.material = mat
	var cold := _cold_rect()
	_intro.draw.connect(func():
		for r in _rect_minus(TAPROOM, cold):    # the walk-in's lights are always on
			_intro.draw_rect(r, Color.WHITE))
	add_child(_intro)
	_set_intro_time(0.0)
	_intro_tween = create_tween()
	_intro_tween.tween_method(_set_intro_time, 0.0, _intro_end + 0.15, _intro_end + 0.15)
	_intro_tween.tween_method(func(a: float): mat.set_shader_parameter("cover", Color(INTRO_COVER, INTRO_COVER.a * a)),
			1.0, 0.0, INTRO_LIFT).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_intro_tween.tween_callback(func():
		if is_instance_valid(_intro):
			_intro.queue_free()
		_intro = null)

func _set_intro_time(t: float) -> void:
	if not is_instance_valid(_intro):
		return
	var arr: Array = []
	for s in _intro_spots:
		var c: Vector2 = s[0]
		arr.append(Vector4(c.x, c.y, float(s[1]), _spot_amount(t, float(s[2]), bool(s[3]))))
	while arr.size() < INTRO_MAX:
		arr.append(Vector4(0, 0, 1, 0))
	var mat := _intro.material as ShaderMaterial
	mat.set_shader_parameter("spots", arr)
	mat.set_shader_parameter("count", _intro_spots.size())

## True while the opening light-up is still playing (tests).
func intro_playing() -> bool:
	return is_instance_valid(_intro)

static func _glow() -> Texture2D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.55, Color(1, 1, 1, 0.55))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 128
		gt.height = 128
		_glow_tex = gt
	return _glow_tex

const SOFT := 48
static var _soft_tex: Texture2D = null

## White square with wide feathered edges (nine-patch) for the seating-area wash.
static func _soft_rect() -> Texture2D:
	if _soft_tex == null:
		var n := SOFT * 2 + 2
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var e: float = clampf(minf(minf(x, n - 1 - x), minf(y, n - 1 - y)) / float(SOFT), 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, e * e * (3.0 - 2.0 * e)))
		_soft_tex = ImageTexture.create_from_image(img)
	return _soft_tex

## Light spots right now: [[pos, radius], …]
func _spots() -> Array:
	var out: Array = []
	# tables: every Table<N> body under the taproom (tag them so placed tables count too)
	var tr := get_tree().current_scene.get_node_or_null("World/Taproom")
	if tr:
		for n in tr.get_children():
			if n is StaticBody2D and String(n.name).begins_with("Table") and not n.is_in_group("taproom_tables"):
				n.add_to_group("taproom_tables")
	for t in get_tree().get_nodes_in_group("taproom_tables"):
		if t is Node2D and TAPROOM.has_point((t as Node2D).global_position):
			out.append([(t as Node2D).global_position, TABLE_R])
	var bar := get_tree().current_scene.get_node_or_null("World/Taproom/BarCounter") as Node2D
	if bar:   # bar top + stools, a pool every 100 px along the counter
		var x := -220.0   # along the counter in its own (room) frame — the room is turned
		while x <= 220.0:
			out.append([bar.to_global(Vector2(x, 15.0)), BAR_R])
			x += 110.0
	# staff fixtures: glass storage, glass sink (user 11-09: "light goes to the wall")
	for nm in ["GlassStorage", "Dishwasher"]:
		var fx := get_tree().current_scene.get_node_or_null("World/Taproom/" + nm) as Node2D
		if fx:
			out.append([fx.global_position, BAR_R])
	for t in get_tree().get_nodes_in_group("tap_handles"):
		# patio container taps are outside (PatioArea) — the dim/pools are indoors only
		if t is Node2D and TAPROOM.has_point((t as Node2D).global_position):
			out.append([(t as Node2D).to_global(Vector2(0, 10)), TAP_R])
	# back-wall decor: every poster / sign / chalkboard gets its own wash (TaproomWallDecor)
	if tr:
		out.append_array(TaproomWallDecor.light_spots(tr as Node2D))
	return out

func _cold_rect() -> Rect2:
	var sg := get_node_or_null("/root/SiteGrid")
	if sg and sg.get("cold_rect") is Array and (sg.cold_rect as Array).size() == 4:
		var c: Array = sg.cold_rect
		return Rect2(float(c[0]) - 10, float(c[1]) - 10, float(c[2]) + 20, float(c[3]) + 40)
	return Rect2()

## Brewery-matching light (user 11-09: "the brightness it was, matching the brewery
## lights"): the seating area (every table + bar + taps) is exactly like the lit
## brewery — NO dim, plus the same subtle warm glow (main_scene._make_glow colour) —
## and everything else in the taproom is dimmed. A soft ring fades lit → dark.
const BREWERY_GLOW := Color(0.95, 0.78, 0.45, 0.16)
const FADE := 56.0
const JOIN := 2.0 * FADE    # lit boxes closer than this merge into one island

static func _rect_minus(a: Rect2, h: Rect2) -> Array:
	h = h.intersection(a)
	if not h.has_area():
		return [a]
	var out: Array = []
	if h.position.y > a.position.y:
		out.append(Rect2(a.position.x, a.position.y, a.size.x, h.position.y - a.position.y))
	if h.end.y < a.end.y:
		out.append(Rect2(a.position.x, h.end.y, a.size.x, a.end.y - h.end.y))
	if h.position.x > a.position.x:
		out.append(Rect2(a.position.x, h.position.y, h.position.x - a.position.x, h.size.y))
	if h.end.x < a.end.x:
		out.append(Rect2(h.end.x, h.position.y, a.end.x - h.end.x, h.size.y))
	return out

static var _ring_tex: Texture2D = null
## Transparent middle, opaque border: the dim fading IN from the lit area.
static func _ring() -> Texture2D:
	if _ring_tex == null:
		var s := int(FADE)
		var n := s * 2 + 2
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var e: float = clampf(minf(minf(x, n - 1 - x), minf(y, n - 1 - y)) / float(s), 0.0, 1.0)
				var a: float = 1.0 - e * e * (3.0 - 2.0 * e)
				img.set_pixel(x, y, Color(1, 1, 1, a))
		_ring_tex = ImageTexture.create_from_image(img)
	return _ring_tex

func _refresh() -> void:
	var spots: Array = _spots() if _open else []
	var sig := str(_open) + ":" + str(spots.map(func(s): return Vector2i(s[0])))
	if sig == _sig:
		return
	_sig = sig
	for n in _dim + _pools:
		if is_instance_valid(n):
			n.queue_free()
	_dim.clear()
	_pools.clear()
	if not _open:
		return
	# Lit ISLANDS: each table / bar / tap / fixture gets a lit box; boxes closer than
	# JOIN merge into one island (so well-spaced tables connect — user 11-09), while a
	# table far from the rest gets its own pool and the floor between stays dark.
	var boxes: Array = []
	for s in spots:
		boxes.append(Rect2(s[0], Vector2.ZERO).grow(float(s[1]) * 0.6).intersection(TAPROOM))
	var merged := true
	while merged:
		merged = false
		for i in boxes.size():
			for j in range(i + 1, boxes.size()):
				if (boxes[i] as Rect2).grow(JOIN * 0.5).intersects((boxes[j] as Rect2).grow(JOIN * 0.5)):
					boxes[i] = (boxes[i] as Rect2).merge(boxes[j])
					boxes.remove_at(j)
					merged = true
					break
			if merged:
				break
	var islands: Array = []
	for b in boxes:
		var a: Rect2 = b
		var snap := FADE * 2.0     # close to a wall → run right up to it
		if a.position.x - TAPROOM.position.x < snap: a = a.grow_individual(a.position.x - TAPROOM.position.x, 0, 0, 0)
		if a.position.y - TAPROOM.position.y < snap: a = a.grow_individual(0, a.position.y - TAPROOM.position.y, 0, 0)
		if TAPROOM.end.x - a.end.x < snap: a = a.grow_individual(0, 0, TAPROOM.end.x - a.end.x, 0)
		if TAPROOM.end.y - a.end.y < snap: a = a.grow_individual(0, 0, 0, TAPROOM.end.y - a.end.y)
		islands.append(Rect2(a.position.round(), a.size.round()))
	var cold := _cold_rect()
	# ONE canvas item draws all the darkness: flat dim outside the islands, a linear fade
	# band round each (none on sides that reach a wall), shared vertices → no seams.
	var dim := Node2D.new()
	dim.name = "TaproomDim"
	dim.z_index = 100
	add_child(dim)
	_dim.append(dim)
	dim.draw.connect(func():
		var outers: Array = []
		for lit: Rect2 in islands:
			var fl := FADE if lit.position.x - TAPROOM.position.x > 1.0 else 0.0
			var ft := FADE if lit.position.y - TAPROOM.position.y > 1.0 else 0.0
			var fr := FADE if TAPROOM.end.x - lit.end.x > 1.0 else 0.0
			var fb := FADE if TAPROOM.end.y - lit.end.y > 1.0 else 0.0
			outers.append(Rect2(lit.position - Vector2(fl, ft), lit.size + Vector2(fl + fr, ft + fb)).intersection(TAPROOM))
		var flat: Array = [TAPROOM]
		for o in outers + [cold]:
			var nxt: Array = []
			for r0 in flat:
				nxt.append_array(_rect_minus(r0, o))
			flat = nxt
		for r1 in flat:
			dim.draw_rect(r1, DIM)
		var c0 := Color(DIM, 0.0)
		for k_i in islands.size():
			var lit: Rect2 = islands[k_i]
			var o: Rect2 = outers[k_i]
			var ia := [lit.position, Vector2(lit.end.x, lit.position.y), lit.end, Vector2(lit.position.x, lit.end.y)]
			var oa := [o.position, Vector2(o.end.x, o.position.y), o.end, Vector2(o.position.x, o.end.y)]
			for k in 4:
				var j := (k + 1) % 4
				dim.draw_polygon(PackedVector2Array([oa[k], oa[j], ia[j], ia[k]]), PackedColorArray([DIM, DIM, c0, c0]))
	)
	dim.queue_redraw()
	# the brewery's warm "lights on" glow over each island (soft edged)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	for lit: Rect2 in islands:
		var glow := NinePatchRect.new()
		glow.texture = _soft_rect()
		for m in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			glow.set_patch_margin(m, SOFT)
		glow.material = mat
		glow.self_modulate = BREWERY_GLOW
		glow.position = lit.position - Vector2(SOFT, SOFT) * 0.5
		glow.size = lit.size + Vector2(SOFT, SOFT)
		glow.z_index = 99
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(glow)
		_pools.append(glow)

func _add_dim_rect(r: Rect2) -> void:
	if not r.has_area():
		return
	var d := ColorRect.new()
	d.color = DIM
	d.position = r.position
	d.size = r.size
	d.z_index = 100
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(d)
	_dim.append(d)

func pool_count() -> int:
	return _pools.size()
