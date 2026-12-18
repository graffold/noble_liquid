# keg_fill_gauge.gd — the beer rising inside a see-through keg while it fills
# (user 12-17: "have the kegs be transparent and show the filling rate in the
# kegs being filled").
#
# BeerKeg adds one of these over its keg art (or its flat box) while FILLING
# and fades the steel to ~40 %. It draws the beer column in the batch's SRM
# colour from the bottom of the keg body up to the fill level, a foam line on
# top, and a "%" in the middle. Off a pallet (a lone keg on a coupler) it also
# writes the rate + seconds left above the keg; on a pallet the station's
# label carries that so 8 kegs don't pile up text.
extends Control
class_name KegFillGauge

const KEG_ART := preload("res://scripts/brewing/keg_art_baker.gd")

var _keg: Node = null
var _on_art: bool = false

func setup(keg: Node, on_art: bool) -> void:
	_keg = keg
	_on_art = on_art
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# anchors fill the host (keg art / box) — it sizes itself, nothing else to set
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _body_rect() -> Rect2:
	# The keg art is a side view tilted 20°: the cylinder's side runs from the top
	# rim ellipse centre to the bottom rim ellipse centre, inside an 8 % margin
	# (KegArtBaker: MARGIN 1.08). The flat box just uses itself.
	var s: Vector2 = size
	if not _on_art:
		return Rect2(Vector2(2, 2), s - Vector2(4, 4))
	var half: bool = _keg != null and int(_keg.get("keg_size")) == BeerKeg.KegSize.HALF_BBL
	var r: float = KEG_ART.HALF_R_IN if half else KEG_ART.SIXTEL_R_IN
	var t: float = deg_to_rad(KEG_ART.SIDE_TILT_DEG)
	var inner_h: float = KEG_ART.KEG_H_IN * cos(t) + 2.0 * r * sin(t)
	var ell: float = r * sin(t) / inner_h            # rim ellipse half-height, 0..1 of inner
	var m: float = (1.0 - 1.0 / KEG_ART.MARGIN) * 0.5
	var in_x: float = s.x * (m + 0.06)
	var in_w: float = s.x * (1.0 - 2.0 * (m + 0.06))
	var inner_top: float = s.y * m
	var inner_hpx: float = s.y * (1.0 - 2.0 * m)
	var top: float = inner_top + inner_hpx * (ell * 1.6)
	var bot: float = inner_top + inner_hpx * (1.0 - ell)
	return Rect2(in_x, top, in_w, maxf(bot - top, 2.0))

func _draw() -> void:
	if _keg == null or not is_instance_valid(_keg) or not _keg.has_method("fill_fraction"):
		return
	var f: float = float(_keg.fill_fraction())
	var body: Rect2 = _body_rect()
	var col: Color = _keg.fill_color()
	# faint glass outline so the empty part reads as "keg, not filled yet"
	draw_rect(body, Color(0.85, 0.92, 1.0, 0.22), true)
	draw_rect(body, Color(0.95, 0.98, 1.0, 0.75), false, 1.0)
	# beer column
	var h: float = body.size.y * clampf(f, 0.0, 1.0)
	if h > 0.5:
		var beer := Rect2(body.position.x, body.end.y - h, body.size.x, h)
		draw_rect(beer, Color(col, 0.95), true)
		# foam / surface line
		var foam_h: float = minf(2.0, h)
		draw_rect(Rect2(beer.position.x, beer.position.y, beer.size.x, foam_h), Color(1.0, 0.97, 0.88, 0.95), true)
	# % in the middle (tiny but legible: kegs are ~20-30 px wide)
	var font: Font = ThemeDB.fallback_font
	var pct := "%d%%" % int(round(f * 100.0))
	var fs: int = 8 if body.size.x >= 16.0 else 6
	var tw: float = font.get_string_size(pct, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var tp := Vector2(body.get_center().x - tw * 0.5, body.get_center().y + fs * 0.35)
	draw_string_outline(font, tp, pct, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.85))
	draw_string(font, tp, pct, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1))
	# lone keg (not on a pallet): rate + time left above it
	var on_pal: bool = _keg.has_meta("on_pallet") and bool(_keg.get_meta("on_pallet"))
	if not on_pal:
		var info := "%.1f pt/s · %ds" % [float(_keg.fill_rate_pints_per_sec()), int(ceil(float(_keg.fill_seconds_left())))]
		var iw: float = font.get_string_size(info, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var ip := Vector2(size.x * 0.5 - iw * 0.5, -4.0)
		draw_string_outline(font, ip, info, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color(0, 0, 0, 0.85))
		draw_string(font, ip, info, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 0.92, 0.55))
