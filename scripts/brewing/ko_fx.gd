# ko_fx.gd — shared knockout drawing for pipes, hoses, valves and the HX.
#
# ONE visual language, each look means ONE thing:
#   red X on the valve                        closed valve (X is ONLY on valves)
#   valve handle ALONG the pipe + green ▲     open valve, flow direction
#   clear glass, beer moving                  flowing (outline stays neutral)
#   dashed red, EMPTY (no symbol)             blocked — nothing coming through
#   amber dashed, beer still                  dead leg — beer lost
#   pulsing red, beer trapped                 deadhead
#   temp tag: orange + steam / green ✓ / yellow / blue + frost
# Red never means temperature; an X only ever marks a closed valve.
extends RefCounted
class_name KoFx

const GLASS := Color(0.82, 0.87, 0.92, 0.38)
const BLOCKED := Color(0.89, 0.29, 0.29, 0.5)
const DEAD_LEG := Color(0.94, 0.62, 0.15, 0.7)
const OPEN_GREEN := Color(0.23, 0.55, 0.10)
const CLOSED_RED := Color(0.70, 0.16, 0.16)
const STEAM := Color(0.92, 0.92, 0.90, 0.75)
const FROST := Color(0.70, 0.85, 1.0, 0.95)


## Valve handle on/above a valve at `c`. `dir` = pipe / flow direction.
## Closed: red bar ACROSS the pipe. Open: green bar ALONG it + ▲ flow arrow.
static func valve_handle(ci: CanvasItem, c: Vector2, dir: Vector2, open: bool, k: float = 1.0, arrow: bool = true) -> void:
	var d: Vector2 = dir.normalized() if dir.length() > 0.01 else Vector2.RIGHT
	var n := Vector2(-d.y, d.x)
	var half: float = 9.0 * k
	# soft backing so it reads on any floor
	ci.draw_circle(c, half + 3.0 * k, Color(0.08, 0.08, 0.08, 0.45))
	if open:
		ci.draw_line(c - d * half, c + d * half, OPEN_GREEN.lightened(0.25), 4.0 * k)
		# ▲ flow arrow riding just past the handle (only when the flow direction is known)
		if arrow:
			var a: Vector2 = c + d * (half + 6.0 * k)
			ci.draw_colored_polygon(PackedVector2Array([a + d * 5.0 * k, a - d * 3.0 * k + n * 4.5 * k,
				a - d * 3.0 * k - n * 4.5 * k]), OPEN_GREEN.lightened(0.35))
		ci.draw_circle(c, 2.5 * k, Color(0.12, 0.12, 0.12))
	else:
		# CLOSED: a red X right on the valve (no handle bar). Only valves ever
		# get an X — a blocked pipe is just empty and dashed.
		var r: float = 8.0 * k
		ci.draw_circle(c, r, Color(0.99, 0.92, 0.92))
		ci.draw_arc(c, r, 0, TAU, 20, CLOSED_RED, 1.8 * k)
		var x: float = 4.2 * k
		ci.draw_line(c + Vector2(-x, -x), c + Vector2(x, x), CLOSED_RED, 2.6 * k)
		ci.draw_line(c + Vector2(x, -x), c + Vector2(-x, x), CLOSED_RED, 2.6 * k)


## Steam wisps rising off a hot run of pipe (a → b), animated by t.
static func steam(ci: CanvasItem, a: Vector2, b: Vector2, t: float) -> void:
	var L: float = a.distance_to(b)
	if L < 8.0:
		return
	var u: Vector2 = (b - a) / L
	var s: float = 10.0
	var i: int = 0
	while s < L:
		var ph: float = fmod(t * 0.7 + i * 0.37, 1.0)
		var base: Vector2 = a + u * s + Vector2(0, -5.0 - ph * 14.0)
		var col := Color(STEAM.r, STEAM.g, STEAM.b, STEAM.a * (1.0 - ph))
		# A soft vertical S-curve rising straight up (never reads as an arrow)
		var wisp := PackedVector2Array()
		for j in range(7):
			var yy: float = -float(j) * 2.2
			wisp.append(base + Vector2(sin(float(j) * 1.1 + t * 3.0) * 1.6, yy))
		ci.draw_polyline(wisp, col, 1.6)
		s += 22.0
		i += 1


## Frost ticks along a too-cold run of pipe.
static func frost(ci: CanvasItem, a: Vector2, b: Vector2) -> void:
	var L: float = a.distance_to(b)
	if L < 6.0:
		return
	var u: Vector2 = (b - a) / L
	var n := Vector2(-u.y, u.x)
	var s: float = 4.0
	var flip: bool = false
	while s < L:
		var p: Vector2 = a + u * s
		ci.draw_line(p + n * 5.0, p + n * 8.0 + u * (2.0 if flip else -2.0), FROST, 1.5)
		ci.draw_line(p - n * 5.0, p - n * 8.0 + u * (-2.0 if flip else 2.0), FROST, 1.5)
		flip = not flip
		s += 7.0


## Temperature tag (rounded chip) centred above `pos`.
static func temp_tag(ci: CanvasItem, pos: Vector2, t_f: float, target: float) -> void:
	var band: String = KnockoutSim.temp_band(t_f, target)
	var txt: String = "%d°F" % roundi(t_f) + (" ✓" if band == "ok" else "")
	var font: Font = ThemeDB.fallback_font
	var fs: int = 11
	var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 10.0
	var r := Rect2(pos + Vector2(-w * 0.5, -24.0), Vector2(w, 16.0))
	var col: Color = KnockoutSim.temp_color(t_f, target)
	ci.draw_rect(r, Color(0.07, 0.07, 0.07, 0.85))
	ci.draw_rect(r, col, false, 1.5)
	ci.draw_string(font, r.position + Vector2(5.0, 12.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.lightened(0.15))


## Effects for a flowing run by temperature band.
static func temp_effect(ci: CanvasItem, a: Vector2, b: Vector2, band: String, t: float) -> void:
	if band == "hot":
		steam(ci, a, b, t)
	elif band == "cold":
		frost(ci, a, b)
