extends Node2D
class_name PintGlassView
## One real glass of beer at bar size, drawn exactly like the pints on the bar pass
## (PourMinigame.PourDraw from the pour's "look": real glass shape, SRM colour, haze,
## foam, logo) — but with a FILL level, so a customer's pint visibly drains as they
## drink and an abandoned glass shows the beer they left. The node's origin is the
## glass's BASE (bottom centre), so it can be stood on a bar or table top.
## Pints with no look snapshot fall back to the simple bar cup.

const BAR_PX_PER_CM: float = 21.0 / 14.3   # same scale as BarPintRail

var pint: Dictionary = {}
var fill: float = 1.0          # 1 = as poured, 0 = empty
var _v: PourMinigame.PourDraw = null
var _look: Dictionary = {}

## LACING — the foam rings a good beer leaves on the glass wall at every sip.
## Each ring = {"f": height fraction up the glass, "d": density 0..1, "s": seed}.
## The better the beer (pint "beer_quality" 0..100), the more sips leave a ring and
## the denser / more connected it is. Rings are kept with the glass (left-behind and
## saved glasses keep their lace).
const SIP_STEP: float = 0.085   # the level drops this far (height fraction) per sip
var lace: Array = []
var _last_level: float = -1.0
var _lace_layer: _LaceLayer = null

func setup(p: Dictionary, f: float = 1.0) -> void:
	pint = p
	fill = clampf(f, 0.0, 1.0)
	_look = p.get("look", {}) if p.get("look") is Dictionary else {}
	lace = (p.get("lace", []) as Array).duplicate(true) if p.get("lace") is Array else []
	_last_level = -1.0
	if not _look.is_empty():
		if _v == null:
			# PERF: the glass is BAKED — drawn into a small hi-res SubViewport only when
			# it changes, and shown as one sprite. A live vector glass is ~250 draw
			# commands re-submitted every frame (a busy taproom = ~6,000 draw calls).
			_vp = SubViewport.new()
			_vp.transparent_bg = true
			_vp.disable_3d = true
			_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
			add_child(_vp)
			_v = PourMinigame.PourDraw.new()
			_v.compact = true
			_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_vp.add_child(_v)
			_lace_layer = _LaceLayer.new()
			_lace_layer.owner_view = self
			_vp.add_child(_lace_layer)      # drawn over the glass + beer
			_sprite = Sprite2D.new()
			_sprite.centered = false
			_sprite.texture = _vp.get_texture()
			_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			_sprite.scale = Vector2.ONE / BAKE_SCALE
			add_child(_sprite)
		_apply_look()
	_refresh()

const BAKE_SCALE: float = 3.0     # baked at 3× so it stays crisp under the taproom zoom
var _vp: SubViewport = null
var _sprite: Sprite2D = null

## Height fraction (0 base … 1 rim) of the beer's surface right now.
func _level_frac() -> float:
	var cap: float = maxf(_v.capacity_oz, 0.01)
	var vf: float = clampf(_v.liquid_oz / cap, 0.0, 1.0)
	var y: float = _v._level_y(_v._slabs(), vf)
	return clampf((_v._pivot().y - y) / maxf(_v.glass_h, 0.01), 0.0, 1.0)

var _level_cached: float = 0.0   # set each _track_lace; the lace layer draws with it

## As the level drops a sip at a time, maybe leave a lace ring where it was.
func _track_lace() -> void:
	var lvl := _level_frac()
	_level_cached = lvl
	if _last_level < 0.0:
		_last_level = lvl
		return
	var q: float = clampf(float(pint.get("beer_quality", 60.0)) / 100.0, 0.0, 1.0)
	var chance: float = 0.0 if str(pint.get("liquid_color", "")) != "" else clampf(lerpf(-0.25, 1.05, q), 0.0, 1.0)   # q 0.2 → ~0, q 0.6 → 0.5, q 0.95 → 1
	while _last_level - lvl >= SIP_STEP:
		_last_level -= SIP_STEP
		if _last_level < 0.06:
			break        # nothing laces down in the heel of the glass
		var seed := int(_last_level * 1000.0) + lace.size() * 7919 + int(pint.get("srm", 0.0) * 13.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		if rng.randf() < chance:
			lace.append({"f": _last_level + rng.randf_range(-0.012, 0.012),
				"d": clampf(lerpf(0.15, 1.0, q) * rng.randf_range(0.7, 1.15), 0.05, 1.0), "s": seed})
	if _lace_layer:
		_lace_layer.queue_redraw()

## PERF: a draining glass is driven by a tween every frame, but the level only needs
## to move in small visible steps — redraw when it has dropped another FILL_STEP (or
## hits empty), not 60× a second (14 drinkers redrawing every frame = ~250 ms frames).
const FILL_STEP: float = 0.025
var _drawn_fill: float = -1.0

func set_fill(f: float) -> void:
	fill = clampf(f, 0.0, 1.0)
	if _drawn_fill >= 0.0 and absf(_drawn_fill - fill) < FILL_STEP and fill > 0.0:
		return
	if not _take_bake_slot():
		_pending = true          # over this frame's budget — catch up next frame
		set_process(true)
		return
	_refresh()

## PERF: at most MAX_BAKES_PER_FRAME glasses re-bake in one frame, so a whole table
## draining in step spreads over a few frames instead of one big hitch.
const MAX_BAKES_PER_FRAME: int = 3
static var _bake_frame: int = -1
static var _bakes_in_frame: int = 0
var _pending: bool = false

static func _take_bake_slot() -> bool:
	var fr: int = Engine.get_process_frames()
	if fr != _bake_frame:
		_bake_frame = fr
		_bakes_in_frame = 0
	if _bakes_in_frame >= MAX_BAKES_PER_FRAME:
		return false
	_bakes_in_frame += 1
	return true

func _ready() -> void:
	set_process(false)

func _process(_delta: float) -> void:
	if _pending and _take_bake_slot():
		_pending = false
		set_process(false)
		_refresh()

func _refresh() -> void:
	_drawn_fill = fill
	if _v != null:
		var liq: float = float(_look.get("liquid_oz", 0.0))
		var foam: float = float(_look.get("foam_oz", 0.0))
		_v.liquid_oz = liq * fill
		# the head thins out as the glass goes down; an empty glass keeps a trace of lacing
		_v.foam_oz = foam * clampf(fill * 1.4, 0.12, 1.0) if fill > 0.02 else minf(foam, 0.06)
		var foot: float = _v.foot_height() if not _v.use_custom else _v.blown_foot_height()
		var w: float = _glass_width() + 6.0
		_v.size = Vector2(w, _v.glass_h + foot + 10.0)
		_v.position = Vector2.ZERO                       # inside the bake viewport
		_v.queue_redraw()
		_track_lace()
		if _lace_layer:
			_lace_layer.position = Vector2.ZERO
			_lace_layer.queue_redraw()
		if _vp:
			_vp.size = Vector2i(ceili(_v.size.x * BAKE_SCALE), ceili(_v.size.y * BAKE_SCALE))
			_vp.canvas_transform = Transform2D().scaled(Vector2(BAKE_SCALE, BAKE_SCALE))
			_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			_sprite.position = Vector2(-w * 0.5, -_v.size.y + 2.0)
	queue_redraw()


## Draws the lace rings on the glass wall, in the PourDraw's own coordinates.
class _LaceLayer:
	extends Node2D
	var owner_view: PintGlassView

	func _draw() -> void:
		if owner_view == null or owner_view._v == null:
			return
		var v: PourMinigame.PourDraw = owner_view._v
		var lvl: float = owner_view._level_cached
		var px: float = maxf(v.glass_h / 21.0, 0.4)          # 1 at bar size
		var cream := Color(0.98, 0.96, 0.90)
		for r in owner_view.lace:
			var f: float = float(r.get("f", 0.5))
			if f <= lvl + 0.01:
				continue        # still under the beer — lace only shows once the beer drops past it
			var d: float = float(r.get("d", 0.5))
			var rng := RandomNumberGenerator.new()
			rng.seed = int(r.get("s", 1))
			var hw: float = v._wall_hw(f) * 0.94
			var a: float = 0.30 + 0.45 * d
			var lw: float = maxf(0.35, 0.42 * px)
			# A broken foam band hugging the front wall: runs of fine line with gaps
			# (denser beer = longer runs, fewer gaps). The ring bows down a touch in the
			# middle — it's the front of a circle seen from above.
			var x: float = -hw
			while x < hw:
				var run: float = rng.randf_range(0.8, 1.6 + 4.5 * d) * px
				var on: bool = rng.randf() < 0.35 + 0.6 * d
				var x1: float = minf(x + run, hw)
				if on:
					var pts := PackedVector2Array()
					var xx: float = x
					while xx <= x1 + 0.001:
						var t: float = xx / maxf(hw, 0.01)
						var jit: float = rng.randf_range(-0.12, 0.12) * px
						pts.append(v._world(xx, f) + Vector2(0.0, (1.0 - t * t) * 0.45 * px + jit))
						xx += 0.5 * px
					if pts.size() >= 2:
						var edge: float = 1.0 - 0.5 * absf(x / maxf(hw, 0.01))
						draw_polyline(pts, Color(cream, a * edge), lw)
						# a fleck at the end of a run, and now and then a drip down the wall
						if rng.randf() < 0.5:
							draw_circle(pts[pts.size() - 1], lw * 0.7, Color(cream, a * edge))
						if rng.randf() < 0.18 * d:
							var p0: Vector2 = pts[rng.randi_range(0, pts.size() - 1)]
							draw_line(p0, p0 + Vector2(0.0, rng.randf_range(0.8, 2.6) * px), Color(cream, a * 0.55), lw * 0.8)
				x = x1 + rng.randf_range(0.3, 1.4 - 0.9 * d) * px

func _apply_look() -> void:
	for k in _look:
		if k != "glass_var":
			_v.set(k, _look[k])
	var key: String = str(_look.get("glass_var", pint.get("glass_id", "shaker_pint"))).trim_prefix("blown:")
	var pour_h: float = maxf(float(_look.get("glass_h", 1.0)), 1.0)
	var bar_h: float = GlassProfiles.h_cm(key) * BAR_PX_PER_CM
	var k: float = bar_h / pour_h
	_v.glass_h = bar_h
	_v.base_hw = float(_look.get("base_hw", 52.0)) * k
	_v.top_hw = float(_look.get("top_hw", 66.0)) * k
	_v.bulge = float(_look.get("bulge", 0.0)) * k
	_v.custom_max_hw = float(_look.get("custom_max_hw", 88.0)) * k
	_v.tilt_deg = 0.0
	_v.flowing = false
	_v.churn = 0.0
	_v.dome = 0.0
	_v.spill = 0.0
	_v.spilled_oz = 0.0
	_v.anim_time = Time.get_ticks_msec() / 1000.0
	_v.px_scale = k

func _glass_width() -> float:
	var m := 0.0
	for i in range(11):
		m = maxf(m, _v._wall_hw(float(i) / 10.0))
	var key: String = _v.real_key if _v.real_key != "" else _v.donor_key
	if GlassProfiles.foot(key) == "handle":
		m += _v.glass_h * 0.25
	return m * 2.0

## Fallback (no look): the simple bar cup, filled to `fill`.
func _draw() -> void:
	if _v != null:
		return
	var srm := float(pint.get("srm", 0.0))
	var lc = pint.get("label_color", "")
	var brand: Color = Color(str(lc)) if typeof(lc) == TYPE_STRING and str(lc) != "" else Color(0.83, 0.66, 0.20)
	var beer: Color = Color(str(pint["liquid_color"])) if str(pint.get("liquid_color", "")) != "" else (BarPintRail._srm_to_color(srm) if srm > 0.5 else brand)
	var hb := 6.5
	var ht := 8.5
	var h := 21.0
	if str(pint.get("glass_id", "")) == "pilsner_glass":
		hb = 4.5; ht = 8.0; h = 26.0
	var top := -h
	var lvl := -h * fill
	var hl := lerpf(hb, ht, fill)
	draw_colored_polygon(PackedVector2Array([Vector2(-hb, 0), Vector2(hb, 0), Vector2(ht, top), Vector2(-ht, top)]),
			Color(0.85, 0.92, 0.97, 0.28))
	if fill > 0.01:
		draw_colored_polygon(PackedVector2Array([Vector2(-hb, 0), Vector2(hb, 0), Vector2(hl, lvl), Vector2(-hl, lvl)]), beer)
		draw_line(Vector2(-hl, lvl), Vector2(hl, lvl), Color(0.97, 0.95, 0.88), 2.0)
	draw_polyline(PackedVector2Array([Vector2(-hb, 0), Vector2(hb, 0), Vector2(ht, top), Vector2(-ht, top), Vector2(-hb, 0)]),
			Color(0.10, 0.08, 0.06, 0.7), 1.0)

# ── save-safe copies of a pint (the look holds Colors + a logo texture) ──────────
static func to_save(p: Dictionary) -> Dictionary:
	var out := {}
	for k in ["glass_id", "srm", "liquid_color", "label_color", "beer_name", "style", "beer_quality", "lace"]:
		if p.has(k):
			out[k] = p[k]
	var look: Dictionary = p.get("look", {}) if p.get("look") is Dictionary else {}
	var sl := {}
	for k in look:
		var v = look[k]
		if v is Color:
			sl[k] = {"__color": (v as Color).to_html(true)}
		elif v is Object:
			continue          # logo texture — rebuilt never; glass shows without the logo after a reload
		else:
			sl[k] = v
	out["look"] = sl
	return out

static func from_save(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	var look: Dictionary = d.get("look", {}) if d.get("look") is Dictionary else {}
	var rl := {}
	for k in look:
		var v = look[k]
		if v is Dictionary and (v as Dictionary).has("__color"):
			rl[k] = Color(str((v as Dictionary)["__color"]))
		else:
			rl[k] = v
	out["look"] = rl
	return out
