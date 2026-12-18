# car_gauge.gd — NFS Underground-style dash cluster, bottom-right corner.
# Layout:  [ RPM ]  [   BIG SPEEDOMETER   ]  [ BOOST ]
# The speedometer is the main dial (MPH needle + big digital speed). A small tach
# sits on its left (redline arc, gear, flashing SHIFT) and, for cars with a turbo
# or blower (VehicleType.induction), a small boost gauge on its right.
#
# The driving model has no real engine, so this simulates one from the car's
# speed: a gearbox spread geometrically up to the car's top speed (VehicleType
# .gears / .redline_rpm), clutch slip on launch, free-revving in the air, a
# bouncing rev limiter, and boost that lags/spools (turbo) or tracks rpm (blower).
# DeliveryVan3D creates one of these on its own CanvasLayer and sets `van`.
#
# LOOK (NFSU2-style custom gauges): GameManager.gauge_style — face art, face /
# rim / needle colours, art opacity, and the NUMBERS (colour, font style, size, MPH vs KM/H,
# speedo dial top). Edited from the driving pause menu
# (GaugeStylePanel), which shows a `preview` CarGauge with a sweeping needle.
# ─────────────────────────────────────────────────────────────────────────────
class_name CarGauge
extends Control

const IDLE_RPM : float = 850.0
const SPEEDO_R : float = 128.0                 # main dial radius (px)
const SMALL_R  : float = 58.0                  # rpm / boost dial radius
const GAP      : float = 6.0
const MARGIN   : Vector2 = Vector2(18, 14)
const A0 : float = deg_to_rad(135.0)           # dial zero (bottom-left) …
const SWEEP : float = deg_to_rad(270.0)        # … clockwise to bottom-right
const RED_COL    := Color(1.0, 0.12, 0.15)
const FACE_LOGO_FIT : float = 1.2              # face art box side, in speedo radii

## Default look. Keys: face ("brewery" | "none" | "logo:<saved logo name>"),
## face_color / rim / needle (HTML hex), art_alpha (0..1),
## NUMBERS: num_color ("auto" = light/dark to suit the face, else HTML hex), num_font ("classic" | "racing" |
## "sport" | "digital"), num_size ("small" | "normal" | "large"), units ("mph" | "kmh"),
## speedo_max ("auto" = fits the car's top speed, else a fixed dial top in the chosen units, e.g. "200").
const DEFAULT_STYLE := {"face": "brewery", "face_color": "050812b8", "rim": "40d9ff",
	"needle": "ff5a1f", "art_alpha": 0.42,
	"num_color": "auto", "num_font": "classic", "num_size": "normal", "units": "mph", "speedo_max": "auto"}
const NUM_SIZES := {"small": 0.8, "normal": 1.0, "large": 1.25}
const KMH_PER_MPH : float = 1.609344

var van = null                                 # DeliveryVan3D
var preview : bool = false                     # menu preview: no car, needles sweep on their own

var rpm : float = IDLE_RPM
var gear : int = 0                             # -1 R, 0 N, 1..n
var boost_psi : float = 0.0
var _limiter_t : float = 0.0
var _blink : float = 0.0

# what _draw shows (filled from the car, or faked in preview)
var _mph : float = 0.0
var _top_mph : float = 120.0
var _redline : float = 6500.0
var _gears : int = 5
var _induction : String = ""
var _max_psi : float = 0.0

# current look (from GameManager.gauge_style)
var _face := Color(0.02, 0.03, 0.07, 0.72)
var _rim := Color(0.25, 0.85, 1.0)
var _ndl := Color(1.0, 0.35, 0.12)
var _ink := Color(0.85, 0.95, 1.0)             # ticks / numbers (dark on light faces)
var _sub := Color(0.6, 0.8, 0.95)              # small labels
var _halo := Color(0, 0, 0, 0.85)              # text outline
var _art_alpha : float = 0.42
var _num := Color(0.85, 0.95, 1.0)             # dial numbers + digital readouts
var _num_font : Font = null
var _num_scale : float = 1.0
var _kmh : bool = false
var _speedo_max : float = 0.0                  # 0 = auto
static var _font_cache : Dictionary = {}       # num_font style -> Font
var face_texture : Texture2D = null
var _face_key : String = "?"
static var _tex_cache : Dictionary = {}        # design hash -> rasterized texture (cars respawn a lot)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(SPEEDO_R * 2.0 + SMALL_R * 4.0 + GAP * 2.0 + 8.0, SPEEDO_R * 2.0 + 8.0)

static func get_style() -> Dictionary:
	var st : Dictionary = DEFAULT_STYLE.duplicate()
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gm = (ml as SceneTree).root.get_node_or_null("GameManager")
		if gm != null and "gauge_style" in gm:
			var saved : Dictionary = gm.gauge_style
			st.merge(saved, true)
	return st

func _apply_style() -> void:
	var st : Dictionary = get_style()
	_face = Color.from_string(str(st["face_color"]), _face)
	_rim = Color.from_string(str(st["rim"]), _rim)
	_ndl = Color.from_string(str(st["needle"]), _ndl)
	_art_alpha = float(st["art_alpha"])
	var light : bool = _face.get_luminance() > 0.5 and _face.a > 0.5
	_ink = Color(0.08, 0.08, 0.1) if light else Color(0.85, 0.95, 1.0)
	_sub = Color(0.25, 0.3, 0.38) if light else Color(0.6, 0.8, 0.95)
	_halo = Color(1, 1, 1, 0.7) if light else Color(0, 0, 0, 0.85)
	var nc : String = str(st["num_color"])
	_num = _ink if nc == "auto" or nc == "" else Color.from_string(nc, _ink)
	_num_font = number_font(str(st["num_font"]))
	_num_scale = float(NUM_SIZES.get(str(st["num_size"]), 1.0))
	_kmh = str(st["units"]) == "kmh"
	_speedo_max = float(str(st["speedo_max"])) if str(st["speedo_max"]).is_valid_float() else 0.0
	var key : String = str(st["face"])
	if key != _face_key:
		_face_key = key
		_load_face(key)

## Number typeface for a num_font style: classic = the UI font, racing = heavy bold, sport = bold italic,
## digital = a monospace LCD-style face (falls back to the UI font if the system has none).
static func number_font(style: String) -> Font:
	if _font_cache.has(style):
		return _font_cache[style]
	var base : Font = ThemeDB.fallback_font
	var f : Font = base
	match style:
		"racing":
			var fv := FontVariation.new()
			fv.base_font = base
			fv.variation_embolden = 1.1
			f = fv
		"sport":
			var fv := FontVariation.new()
			fv.base_font = base
			fv.variation_embolden = 0.6
			fv.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.28, 1), Vector2.ZERO)   # slant right
			f = fv
		"digital":
			var sf := SystemFont.new()
			sf.font_names = PackedStringArray(["Consolas", "Lucida Console", "Courier New", "DejaVu Sans Mono", "monospace"])
			sf.font_weight = 700
			sf.fallbacks = [base]
			f = sf
	_font_cache[style] = f
	return f

## Face art: the brewery logo the player designed at new game (GameManager.brewery_logo),
## any saved livery logo by name, or none. LiveryDesign dicts, rasterized async.
func _load_face(key: String) -> void:
	face_texture = null
	var gm = get_node_or_null("/root/GameManager")
	if gm == null or key == "none":
		return
	var design : Dictionary = {}
	if key == "brewery":
		design = gm.brewery_logo
	elif key.begins_with("logo:"):
		for e in gm.saved_logos:
			if e is Dictionary and str(e.get("name", "")) == key.substr(5):
				design = e.get("design", {})
	if design.is_empty() or (design.get("elements", []) as Array).is_empty():
		return
	var h : int = design.hash()
	if _tex_cache.has(h):
		face_texture = _tex_cache[h]
		return
	var tex : Texture2D = await LiveryLogoLibrary.rasterize(design)
	if tex == null or not is_instance_valid(self):
		return
	_tex_cache[h] = tex
	if _face_key == key:
		face_texture = tex

func _process(delta: float) -> void:
	_apply_style()
	if preview:
		_fake(delta)
		queue_redraw()
		return
	position = get_viewport_rect().size - size - MARGIN
	if van == null or not is_instance_valid(van) or van.vehicle == null:
		visible = false
		return
	visible = true
	var spec = van.vehicle.spec()
	_redline = spec.redline_rpm
	_gears = spec.gears
	_induction = spec.induction
	_max_psi = spec.max_boost_psi
	_top_mph = van._h.get("top_mph", 100.0)
	_mph = Vector3(van.velocity.x, 0, van.velocity.z).length() * 2.23694
	_simulate(delta)
	queue_redraw()

## Menu preview: a pretend turbo car pulling through the gears and lifting.
func _fake(delta: float) -> void:
	_blink += delta
	_redline = 7000.0; _gears = 5; _induction = "turbo"; _max_psi = 18.0; _top_mph = 130.0
	var t : float = fmod(_blink, 6.0)
	var pull : float = clampf(t / 4.5, 0.0, 1.0)
	_mph = 120.0 * sqrt(pull) if t < 4.5 else lerpf(120.0, 0.0, (t - 4.5) / 1.5)
	var gf : float = pull * 4.0
	gear = mini(int(gf) + 1, 5)
	rpm = (2500.0 + 4300.0 * (gf - floorf(gf))) if t < 4.5 else IDLE_RPM + 1500.0
	boost_psi = (_max_psi * smoothstep(0.0, 0.3, pull)) if t < 4.5 else -10.0

# ── engine sim ──────────────────────────────────────────────────────────────
func _gear_top(g: int, n: int, top_ms: float) -> float:
	# speed at redline in gear g: geometric spread, 1st tops at ~32% of top speed
	var r : float = pow(0.32, 1.0 / float(maxi(n - 1, 1)))
	return top_ms * 1.03 * pow(r, float(n - g))

func _simulate(delta: float) -> void:
	var spec = van.vehicle.spec()
	var redline : float = spec.redline_rpm
	var n : int = maxi(spec.gears, 1)
	var top_ms : float = van._h.get("top_speed", 40.0)
	var hv := Vector3(van.velocity.x, 0, van.velocity.z)
	var v : float = hv.length()
	var fwd : float = van.velocity.dot(-van.global_transform.basis.z)
	var gas : float = maxf(Input.get_axis("brake", "gas"), 0.0)
	var grounded : bool = van._ground_ok

	var target : float = IDLE_RPM
	if fwd < -0.5:
		gear = -1
		target = IDLE_RPM + (redline - IDLE_RPM) * clampf(-fwd / (_gear_top(1, n, top_ms) * 0.6), 0.0, 1.0)
	elif v < 0.5 and gas < 0.05:
		gear = 0
	else:
		if gear < 1:
			gear = 1
		while gear < n and v > _gear_top(gear, n, top_ms) * 0.99:
			gear += 1
		while gear > 1 and v < _gear_top(gear - 1, n, top_ms) * 0.55:
			gear -= 1
		target = redline * v / _gear_top(gear, n, top_ms)
		if gear == 1:                          # clutch slip off the line
			target = maxf(target, IDLE_RPM + gas * (redline * 0.55 - IDLE_RPM))
	if gear == 0 or not grounded:              # free-revving (neutral / airborne)
		target = maxf(target, IDLE_RPM + gas * (redline * 1.02 - IDLE_RPM))
	target = maxf(target, IDLE_RPM)
	if target >= redline * 0.995:              # bouncing off the limiter
		_limiter_t += delta
		target = redline - (250.0 if fmod(_limiter_t, 0.12) < 0.06 else 0.0)
	var rate : float = 9.0 if target > rpm else 7.0
	rpm = lerpf(rpm, target, clampf(rate * delta, 0.0, 1.0))

	# boost
	var frac : float = rpm / redline
	var b_target : float = 0.0
	var b_rate : float = 8.0
	if spec.induction == "turbo":
		if gas > 0.05:
			b_target = spec.max_boost_psi * gas * smoothstep(0.30, 0.68, frac)
			b_rate = 1.7                       # lag: the turbo has to spool
		else:
			b_target = -10.0                   # closed throttle = vacuum (blow-off dumps it fast)
			b_rate = 7.0
	elif spec.induction == "blower":
		if gas > 0.05:
			b_target = spec.max_boost_psi * gas * clampf(0.35 + frac * 0.75, 0.0, 1.0)
		else:
			b_target = -8.0
		b_rate = 12.0                          # belt-driven: instant
	boost_psi = lerpf(boost_psi, b_target, clampf(b_rate * delta, 0.0, 1.0))
	_blink += delta

# ── drawing ─────────────────────────────────────────────────────────────────
func _draw() -> void:
	if not preview and (van == null or not is_instance_valid(van) or van.vehicle == null):
		return
	var font : Font = ThemeDB.fallback_font
	var has_boost : bool = _induction != ""
	var small_y : float = size.y - SMALL_R - 4.0
	# right to left: boost (if any) → speedometer → rpm
	var boost_c := Vector2(size.x - SMALL_R - 4.0, small_y)
	var speedo_x : float = (boost_c.x - SMALL_R - GAP - SPEEDO_R) if has_boost else (size.x - SPEEDO_R - 4.0)
	var speedo_c := Vector2(speedo_x, size.y - SPEEDO_R - 4.0)
	var rpm_c := Vector2(speedo_c.x - SPEEDO_R - GAP - SMALL_R, small_y)

	_draw_speedo(font, speedo_c)
	_draw_rpm(font, rpm_c)
	if has_boost:
		_draw_boost(font, boost_c)

func _draw_speedo(font: Font, c: Vector2) -> void:
	var u : float = KMH_PER_MPH if _kmh else 1.0               # display units (the car speed is mph internally)
	var spd : float = _mph * u
	var dial_max : float = _speedo_max if _speedo_max > 0.0 else maxf(ceilf(_top_mph * u * 1.12 / 20.0) * 20.0, 60.0)
	var step : float = 10.0                                      # tick spacing (numbers on every other tick) —
	if dial_max > 200.0:                                         # bigger dials: a spacing that still labels the TOP number
		step = 20.0
		for s_try: float in [20.0, 25.0, 30.0]:
			if is_zero_approx(fmod(dial_max, 2.0 * s_try)):
				step = s_try
				break
	draw_circle(c, SPEEDO_R, _face)
	if face_texture != null:                                    # custom face art, fit + centred
		var ts : Vector2 = face_texture.get_size()
		var fit : float = SPEEDO_R * FACE_LOGO_FIT / maxf(ts.x, ts.y)
		var ds : Vector2 = ts * fit
		draw_texture_rect(face_texture, Rect2(c + Vector2(0, -12) - ds * 0.5, ds), false, Color(1, 1, 1, _art_alpha))
	_glow_arc(c, SPEEDO_R - 2.0, 0.0, TAU, _rim, 3.0)
	var k : int = 0
	while float(k) * step <= dial_max + 0.1:                  # minor tick every step, number every 2 steps
		var a : float = A0 + SWEEP * float(k) * step / dial_max
		var d := Vector2(cos(a), sin(a))
		var major : bool = k % 2 == 0
		draw_line(c + d * (SPEEDO_R - (22.0 if major else 14.0)), c + d * (SPEEDO_R - 7.0),
			_ink, 3.0 if major else 1.5, true)
		if major:
			_ntext(c + d * (SPEEDO_R - 38.0 - 6.0 * (_num_scale - 1.0)) + Vector2(0, 7), str(int(k * step)), 18)
		k += 1
	# big digital speed
	_ntext(c + Vector2(0, 58), "%d" % int(round(spd)), 48)
	_text(font, c + Vector2(0, 78), "KM/H" if _kmh else "MPH", 13, _sub)
	_needle(c, A0 + SWEEP * clampf(spd / dial_max, 0.0, 1.02), SPEEDO_R - 10.0, 1.0)
	draw_circle(c, 10.0, Color(0.1, 0.1, 0.12))
	draw_arc(c, 10.0, 0.0, TAU, 20, _ndl, 2.0, true)

func _draw_rpm(font: Font, c: Vector2) -> void:
	var dial_max : float = ceilf((_redline + 500.0) / 1000.0) * 1000.0
	var shift : bool = rpm > _redline * 0.92 and gear >= 1 and gear < _gears
	var flash : bool = shift and fmod(_blink, 0.16) < 0.08
	draw_circle(c, SMALL_R, _face)
	_glow_arc(c, SMALL_R - 1.5, 0.0, TAU, RED_COL if flash else _rim, 2.0)
	draw_arc(c, SMALL_R - 8.0, A0 + SWEEP * _redline / dial_max, A0 + SWEEP, 16, RED_COL, 5.0, true)
	var k : int = 0
	while float(k) * 1000.0 <= dial_max + 1.0:
		var r_val : float = float(k) * 1000.0
		var a : float = A0 + SWEEP * r_val / dial_max
		var d := Vector2(cos(a), sin(a))
		var red : bool = r_val >= _redline
		draw_line(c + d * (SMALL_R - 12.0), c + d * (SMALL_R - 4.0), RED_COL if red else _ink, 2.0, true)
		_ntext(c + d * (SMALL_R - 21.0) + Vector2(0, 4), str(k), 11, RED_COL if red else _num)
		k += 1
	var g_str : String = "R" if gear < 0 else ("N" if gear == 0 else str(gear))
	_ntext(c + Vector2(0, 38), g_str, 20, RED_COL if shift else _num)
	_needle(c, A0 + SWEEP * clampf(rpm / dial_max, 0.0, 1.03), SMALL_R - 7.0, 0.6)
	draw_circle(c, 5.0, Color(0.1, 0.1, 0.12))
	_text(font, c + Vector2(0, -SMALL_R - 6.0), "SHIFT!" if shift else "RPM x1000", 12, RED_COL if shift else _rim)

func _draw_boost(font: Font, c: Vector2) -> void:
	var lo : float = -15.0
	var hi : float = ceilf(_max_psi / 5.0) * 5.0
	draw_circle(c, SMALL_R, _face)
	_glow_arc(c, SMALL_R - 1.5, 0.0, TAU, _rim, 2.0)
	var a_zero : float = A0 + SWEEP * (0.0 - lo) / (hi - lo)
	draw_arc(c, SMALL_R - 8.0, A0, a_zero, 16, Color(_sub, 0.8), 4.0, true)          # vacuum
	draw_arc(c, SMALL_R - 8.0, a_zero, A0 + SWEEP, 20, Color(_rim, 0.8), 4.0, true)  # boost
	for val: float in [lo, 0.0, hi * 0.5, hi]:
		var a : float = A0 + SWEEP * (val - lo) / (hi - lo)
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * (SMALL_R - 13.0), c + d * (SMALL_R - 4.0), _ink, 2.0, true)
		if val != hi * 0.5:
			_ntext(c + d * (SMALL_R - 23.0) + Vector2(0, 4), "%d" % int(val), 11)
	var psi_s : String = ("%+.0f" % boost_psi) if absf(boost_psi) >= 0.5 else "0"
	_ntext(c + Vector2(0, 50), psi_s, 15)
	_needle(c, A0 + SWEEP * clampf((boost_psi - lo) / (hi - lo), 0.0, 1.02), SMALL_R - 7.0, 0.6)
	draw_circle(c, 5.0, Color(0.1, 0.1, 0.12))
	_text(font, c + Vector2(0, -SMALL_R - 6.0), ("BLOWER" if _induction == "blower" else "TURBO") + " PSI", 12, _rim)

func _needle(c: Vector2, a: float, length: float, w: float) -> void:
	var nd := Vector2(cos(a), sin(a))
	var tip : Vector2 = c + nd * length
	var tail : Vector2 = c - nd * (16.0 * w)
	draw_line(tail, tip, Color(_ndl, 0.25), 9.0 * w, true)
	draw_line(tail, tip, Color(_ndl, 0.5), 5.0 * w, true)
	draw_line(tail, tip, _ndl.lerp(Color.WHITE, 0.6), maxf(2.0 * w, 1.5), true)

func _glow_arc(c: Vector2, r: float, a0: float, a1: float, col: Color, w: float) -> void:
	draw_arc(c, r, a0, a1, 64, Color(col, 0.18), w * 3.5, true)
	draw_arc(c, r, a0, a1, 64, Color(col, 0.35), w * 2.0, true)
	draw_arc(c, r, a0, a1, 64, col, w, true)

## A NUMBER in the player's chosen number font / size / colour (labels like "MPH" stay on _text).
func _ntext(center: Vector2, s: String, fsize: int, col: Variant = null) -> void:
	var f : Font = _num_font if _num_font != null else ThemeDB.fallback_font
	_text(f, center, s, maxi(int(round(fsize * _num_scale)), 6), _num if col == null else col)

func _text(font: Font, center: Vector2, s: String, fsize: int, col: Color) -> void:
	var w : float = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var p := Vector2(center.x - w * 0.5, center.y)
	draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 4, _halo)
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
