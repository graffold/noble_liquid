# bar_pint_rail.gd — The physical poured pints sitting on the bar pass.
#
# Plan A taproom: created under TaproomSystems when the taproom opens, freed on
# close. It mirrors OrderManager._staged_pints (the authoritative serve pool) and
# draws one little glass per staged pint along the bar counter, between the taps
# (back wall, y≈70) and the bar seats (y≈285). Purely visual — serving still happens in
# OrderManager; this just gives the player something to SEE accumulate and clear.
extends Node2D
class_name BarPintRail

## Top-left of the pint row, in world coords (just under the tap towers).
const ORIGIN: Vector2 = Vector2(1404.0, 209.0)   # glasses stand ON the 3D bar top (front edge ≈ y 207)
const COL_STEP: float = 26.0   # horizontal spacing between glasses
const ROW_STEP: float = -9.0   # a wrapped row stands further BACK on the bar top
const COLS: int = 17           # glasses per row before wrapping along the bar

var _om: Node = null

func _ready() -> void:
	z_index = 50   # above the world, below the mode-lighting tint (z 100)
	_om = get_node_or_null("/root/OrderManager")
	if _om and _om.has_signal("orders_changed"):
		_om.orders_changed.connect(queue_redraw)
	# Redraw a couple of times a second so foam heads visibly settle as pints wait.
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	t.timeout.connect(queue_redraw)
	add_child(t)
	queue_redraw()

## Bar size of a real glass: px per cm of cavity height (a shaker pint ≈ 21 px,
## today's bar size). Every glass keeps its true relative size.
const BAR_PX_PER_CM: float = 21.0 / 14.3
const ROW_WIDTH: float = COL_STEP * float(COLS)   # wrap to the next row past this

## One compact pour drawing per staged pint (reused, in order).
var _views: Array = []

## ONE east→west row on the serving-station mat (user 11-09: "in a row so the player
## can see all of them"). Glasses keep their real widths; when the row would overflow
## the mat, the spacing squeezes evenly so every pint stays in view.
func _draw() -> void:
	if _om == null or not _om.has_method("staged_pints"):
		return
	var pints: Array = _om.staged_pints().filter(func(p): return bool(p.get("patio", false)) == patio)
	var now := Time.get_ticks_msec() / 1000.0
	# pass 1: each pint's drawn width (+ its PourDraw view if it has a look)
	var items: Array = []
	var used := 0
	var total := 0.0
	for i in pints.size():
		var pint: Dictionary = pints[i]
		var look: Dictionary = pint.get("look", {}) if pint.get("look") is Dictionary else {}
		var v: PourMinigame.PourDraw = null
		var w: float = 14.0
		if not look.is_empty():
			v = _view(used)
			used += 1
			_apply_look(v, look, pint, now)
			w = _glass_width(v) + 3.0
		items.append([pint, v, w])
		total += w
	var k: float = minf(1.0, _row_width() / maxf(total, 1.0))
	# pass 2: place them left → right
	var x := 0.0
	for it in items:
		var pint: Dictionary = it[0]
		var v: PourMinigame.PourDraw = it[1]
		var w: float = it[2]
		var base := _origin() + Vector2(x - 13.0, 0.0)
		var cx: float = base.x + w * 0.5
		if v == null:
			_draw_pint(Vector2(cx, base.y), pint)
		else:
			var foot: float = v.foot_height() if not v.use_custom else v.blown_foot_height()
			v.size = Vector2(w, v.glass_h + foot + 10.0)
			v.position = Vector2.ZERO                         # inside its bake viewport
			var bake: Array = _bakes[_views.find(v)]
			(bake[1] as Sprite2D).position = Vector2(base.x, base.y - v.size.y + 2.0)
			# PERF: only re-render a glass when its look actually changed (a new pint in
			# this spot, or its head stepped flatter) — redrawing every pint every ½ s
			# was a ~100 ms hitch with a full bar — and it's BAKED (one sprite, not
			# ~250 draw commands a frame).
			var key: String = "%s|%d|%.1f" % [str(pint.get("poured_at", 0.0)),
					int(staleness(pint, now) * 16.0), v.size.x]
			if str(v.get_meta("drawn_key", "")) != key:
				v.set_meta("drawn_key", key)
				var vp: SubViewport = bake[0]
				vp.size = Vector2i(ceili(v.size.x * BAKE_SCALE), ceili(v.size.y * BAKE_SCALE))
				vp.canvas_transform = Transform2D().scaled(Vector2(BAKE_SCALE, BAKE_SCALE))
				v.queue_redraw()
				vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		# brand-colour square under the glass (which beer) + freshness pip under that
		var brand := _color_of(pint.get("label_color", ""), Color(0.83, 0.66, 0.20))
		var sq := 4.0
		draw_rect(Rect2(cx - sq * 0.5, base.y + 3.0, sq, sq), brand)
		draw_rect(Rect2(cx - sq * 0.5, base.y + 3.0, sq, sq), Color(0.08, 0.06, 0.05, 0.8), false, 1.0)
		_draw_fresh_pip(Vector2(cx, base.y + 3.0 + sq + 3.5), staleness(pint, now))
		x += w * k
	for j in range(used, _views.size()):   # pints that left the bar
		(_bakes[j][1] as Sprite2D).visible = false

const BAKE_SCALE: float = 3.0
var _bakes: Array = []    # per view: [SubViewport, Sprite2D]

func _view(i: int) -> PourMinigame.PourDraw:
	while _views.size() <= i:
		var vp := SubViewport.new()
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
		add_child(vp)
		var v := PourMinigame.PourDraw.new()
		v.compact = true
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vp.add_child(v)
		var spr := Sprite2D.new()
		spr.centered = false
		spr.texture = vp.get_texture()
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		spr.scale = Vector2.ONE / BAKE_SCALE
		add_child(spr)
		_views.append(v)
		_bakes.append([vp, spr])
	var out: PourMinigame.PourDraw = _views[i]
	(_bakes[i][1] as Sprite2D).visible = true
	return out

## Copy the pour's look onto a view, scaled to bar size, with the head settling.
func _apply_look(v: PourMinigame.PourDraw, look: Dictionary, pint: Dictionary, now: float) -> void:
	for k in look:
		if k != "glass_var":
			v.set(k, look[k])
	var key: String = str(look.get("glass_var", pint.get("glass_id", "shaker_pint"))).trim_prefix("blown:")
	var pour_h: float = maxf(float(look.get("glass_h", 1.0)), 1.0)
	var bar_h: float = GlassProfiles.h_cm(key) * BAR_PX_PER_CM
	var k: float = bar_h / pour_h
	v.glass_h = bar_h
	v.base_hw = float(look.get("base_hw", 52.0)) * k
	v.top_hw = float(look.get("top_hw", 66.0)) * k
	v.bulge = float(look.get("bulge", 0.0)) * k
	v.custom_max_hw = float(look.get("custom_max_hw", 88.0)) * k
	v.tilt_deg = 0.0
	v.flowing = false
	v.churn = 0.0
	v.dome = 0.0
	v.spill = 0.0
	v.spilled_oz = 0.0
	v.anim_time = now
	v.px_scale = k   # bubbles, foam edge + logo shrink with the glass
	# FRESH vs OLD: a just-poured pint keeps its head EXACTLY as poured; as it sits
	# past ServeScore.FRESH_POUR_SEC the head collapses to a thin broken ring, the
	# foam goes coarse and the beer dulls — fully flat at STALE_POUR_SEC (same curve
	# the serve score uses), so the player can SEE which pints to serve first.
	var st: float = staleness(pint, now)
	var foam0: float = float(look.get("foam_oz", 0.0))
	v.foam_oz = lerpf(foam0, minf(foam0, 0.12), st)
	v.foam_coarse = lerpf(float(look.get("foam_coarse", 0.0)), 0.85, st)
	var bc = look.get("beer_color", null)
	if bc is Color:
		v.beer_color = (bc as Color).darkened(0.18 * st).lerp(Color(bc.get_luminance(), bc.get_luminance(), bc.get_luminance()), 0.12 * st)
	v.liquid_oz = float(look.get("liquid_oz", 0.0)) + (foam0 - v.foam_oz) * 0.08   # a collapsed head adds a sip of beer

## 0 = fresh (under ServeScore.FRESH_POUR_SEC) … 1 = flat (STALE_POUR_SEC).
static func staleness(pint: Dictionary, now: float) -> float:
	var age: float = maxf(0.0, now - float(pint.get("poured_at", now)))
	return clampf((age - ServeScore.FRESH_POUR_SEC) / (ServeScore.STALE_POUR_SEC - ServeScore.FRESH_POUR_SEC), 0.0, 1.0)

## Freshness pip: green while fresh → amber → red when flat; the ring empties as it ages.
func _draw_fresh_pip(c: Vector2, st: float) -> void:
	var col: Color = Color(0.35, 0.85, 0.35).lerp(Color(0.98, 0.72, 0.18), clampf(st * 2.0, 0.0, 1.0))
	if st > 0.5:
		col = Color(0.98, 0.72, 0.18).lerp(Color(0.92, 0.25, 0.20), (st - 0.5) * 2.0)
	draw_circle(c, 3.2, Color(0.08, 0.06, 0.05, 0.85))
	draw_arc(c, 2.2, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - st * 0.92), 16, col, 1.6)

## Widest point of the glass at bar size (+ a handle's reach), for spacing.
func _glass_width(v: PourMinigame.PourDraw) -> float:
	var m := 0.0
	for i in range(11):
		m = maxf(m, v._wall_hw(float(i) / 10.0))
	var key: String = v.real_key if v.real_key != "" else v.donor_key
	if GlassProfiles.foot(key) == "handle":
		m += v.glass_h * 0.25
	return m * 2.0

## Foam settles from full to a thin ring over this many seconds of waiting.
const FOAM_SETTLE_SEC: float = 40.0
const FOAM_MIN_PX: float = 1.5    # a flat pour still shows a thin head
const FOAM_MAX_PX: float = 8.0    # a big fresh head
const FOAM_PCT_FULL: float = 0.6  # foam_pct at/above this reads as a full head

## Draw one pint: the beer body in its real SRM colour, a foam cap sized by the
## pour's head (and shrinking as it waits), and a brand-colour square below so the
## player can tell which beer each ready pint is.
func _draw_pint(base: Vector2, pint: Dictionary) -> void:
	# Beer body colour = the beer's SRM. Fall back to the brand colour if unknown.
	var srm := float(pint.get("srm", 0.0))
	var brand := _color_of(pint.get("label_color", ""), Color(0.83, 0.66, 0.20))
	var beer: Color = _color_of(pint.get("liquid_color", ""), _srm_to_color(srm) if srm > 0.5 else brand)

	var glass_id := str(pint.get("glass_id", "shaker_pint"))
	# Silhouette: pilsner = narrow + tall + more flare; pints = wider + shorter.
	var w := 13.0      # bottom width
	var h := 21.0      # glass height
	var flare := 2.0   # how much wider the rim is than the base (per side)
	if glass_id == "pilsner_glass":
		w = 9.0; h = 26.0; flare = 3.5

	var hb := w * 0.5            # half base width
	var ht := w * 0.5 + flare    # half top (rim) width
	var bottom := base.y
	var top := base.y - h

	# Foam cap height = the pour's head, settling toward a thin ring as it waits.
	var now := Time.get_ticks_msec() / 1000.0
	var age := maxf(0.0, now - float(pint.get("poured_at", now)))
	var settle := clampf(1.0 - age / FOAM_SETTLE_SEC, 0.12, 1.0)
	var head_frac := clampf(float(pint.get("foam_pct", 0.25)) / FOAM_PCT_FULL, 0.0, 1.0)
	var foam_h := lerpf(FOAM_MIN_PX, FOAM_MAX_PX, head_frac) * settle
	foam_h = clampf(foam_h, 0.0, h - 3.0) if str(pint.get("liquid_color", "")) == "" else 0.0      # (a seltzer has no head)
	var foam_y := top + foam_h
	var hf := lerpf(hb, ht, (h - foam_h) / h)   # half width at the foam line

	var glass_pts := PackedVector2Array([
		Vector2(base.x - hb, bottom), Vector2(base.x + hb, bottom),
		Vector2(base.x + ht, top),    Vector2(base.x - ht, top),
	])
	var beer_pts := PackedVector2Array([
		Vector2(base.x - hb, bottom), Vector2(base.x + hb, bottom),
		Vector2(base.x + hf, foam_y), Vector2(base.x - hf, foam_y),
	])

	draw_colored_polygon(glass_pts, Color(0.85, 0.92, 0.97, 0.28))   # glass tint
	draw_colored_polygon(beer_pts, beer)                              # beer (SRM)
	if foam_h > 0.5:
		var foam_pts := PackedVector2Array([
			Vector2(base.x - hf, foam_y), Vector2(base.x + hf, foam_y),
			Vector2(base.x + ht, top),    Vector2(base.x - ht, top),
		])
		draw_colored_polygon(foam_pts, Color(0.97, 0.95, 0.88))      # foam cap

	# Outline so the glass reads against the bar.
	var outline := glass_pts
	outline.append(glass_pts[0])
	draw_polyline(outline, Color(0.10, 0.08, 0.06, 0.7), 1.0)

	# Brand-colour square below the glass — which beer this ready pint is.
	var sq := 7.0
	draw_rect(Rect2(base.x - sq * 0.5, bottom + 3.0, sq, sq), brand)
	draw_rect(Rect2(base.x - sq * 0.5, bottom + 3.0, sq, sq), Color(0.08, 0.06, 0.05, 0.8), false, 1.0)
	_draw_fresh_pip(Vector2(base.x + sq * 0.5 + 4.0, bottom + 3.0 + sq * 0.5), staleness(pint, now))

func _color_of(v: Variant, fallback: Color) -> Color:
	if v is Color:
		return v
	if typeof(v) == TYPE_STRING and str(v) != "":
		return Color(str(v))
	return fallback

## SRM → beer colour (matches recipe_creation.gd's swatch mapping).
static func _srm_to_color(srm: float) -> Color:
	var s := clampf(srm, 1.0, 40.0)
	var r_val := 1.0
	var g_val := 1.0
	var b_val := 0.0
	if s <= 10.0: r_val = 1.0
	elif s <= 20.0: r_val = 1.0 - (s - 10.0) * 0.03
	elif s <= 30.0: r_val = 0.7 - (s - 20.0) * 0.04
	else: r_val = maxf(0.3 - (s - 30.0) * 0.025, 0.08)
	if s <= 6.0: g_val = 0.95 - (s - 1.0) * 0.04
	elif s <= 12.0: g_val = 0.75 - (s - 6.0) * 0.06
	elif s <= 20.0: g_val = 0.39 - (s - 12.0) * 0.03
	elif s <= 30.0: g_val = 0.15 - (s - 20.0) * 0.012
	else: g_val = maxf(0.03 - (s - 30.0) * 0.003, 0.02)
	if s <= 5.0: b_val = 0.15 - (s - 1.0) * 0.02
	else: b_val = maxf(0.07 - (s - 5.0) * 0.002, 0.01)
	return Color(clampf(r_val, 0.0, 1.0), clampf(g_val, 0.0, 1.0), clampf(b_val, 0.0, 1.0), 1.0)

## Pints wait ON THE SERVING STATION's mat (user 11-09) — the right end of the bar,
## ServingStation.SLOT_W per slot — instead of spreading along the whole bar.
## patio = this rail is the PATIO bar's mat (user 12-07): it draws only the pints
## poured at the container taps (tagged "patio" by tap_handle_taproom); the indoor
## rail draws the rest. Same geometry, the patio bar is the indoor one moved out.
var patio: bool = false

func _origin() -> Vector2:
	if patio:
		var ps = get_node_or_null("/root/PatioState")
		if ps:
			return Vector2(ps.station_x0() + 17.0, ps.BAR_TOP_Y + (ORIGIN.y - 207.0))
	return Vector2(ServingStation.x0() + 17.0, ORIGIN.y)   # draws subtract 13 → first glass starts ~4 px in

func _row_width() -> float:
	if patio:
		var ps = get_node_or_null("/root/PatioState")
		if ps:
			return 60.0 * ps.STATION_SLOTS - 10.0
	return ServingStation.width() - 10.0
