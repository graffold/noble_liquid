# mill.gd
# The physical grain mill that sits to the LEFT of a brewhouse (a child of the
# BrewhouseSite, so it moves with it). Bigger = better: a small 2-roller is ~4 ft,
# a wet mill ~8.5 ft. The mill's efficiency is what the recipe scaler uses to work
# out how much grain that brewhouse needs.
#
# Drawn feet-on-floor: origin at the base centre (y=0 = floor), mill extends UP.
extends Node2D
class_name Mill

const PX_PER_FT := 50.0 / 3.0

@export var mill_type: String = "2-roller"

## Per-type data: efficiency, height (ft), roller count, shop label/price, and the
## minimum brewhouse BBL required (wet mill = 50+). Efficiencies match BrewhouseSpec.
static func data(mt: String) -> Dictionary:
	# Heights (ft) are SMALL — a 2-roller sits well below the 6 ft player; only the wet
	# mill (tall conical steeping chamber) towers over her.
	match mt:
		"2-roller": return {"eff": 0.70, "h": 2.8, "rollers": 2, "label": "2-Roller Mill", "min_bbl": 0,  "price": 0.0}
		"4-roller": return {"eff": 0.77, "h": 3.8, "rollers": 4, "label": "4-Roller Mill", "min_bbl": 0,  "price": 18000.0}
		"6-roller": return {"eff": 0.80, "h": 4.8, "rollers": 6, "label": "6-Roller Mill", "min_bbl": 0,  "price": 45000.0}
		"wet mill": return {"eff": 0.85, "h": 9.0, "rollers": 2, "label": "Wet Mill",      "min_bbl": 50, "price": 110000.0}
	return {"eff": 0.70, "h": 2.8, "rollers": 2, "label": "Mill", "min_bbl": 0, "price": 0.0}

## Upgrade options for a brewhouse of `bbl` — every mill better than `current`,
## gated by min_bbl (wet mill needs 50+).
static func upgrade_catalog(current: String, bbl: int) -> Array:
	var order := ["2-roller", "4-roller", "6-roller", "wet mill"]
	var ci := order.find(current)
	var out: Array = []
	for i in range(maxi(ci, 0) + 1, order.size()):
		var mt: String = order[i]
		var d := data(mt)
		if bbl < int(d["min_bbl"]):
			continue
		out.append({"mill_type": mt, "label": d["label"], "price": float(d["price"]),
			"efficiency": float(d["eff"])})
	return out

func configure(mt: String) -> void:
	mill_type = mt
	queue_redraw()

func _draw() -> void:
	for s in shapes(mill_type):
		if s.has("poly"):
			draw_colored_polygon(s["poly"], s["color"])
		else:
			draw_line(s["a"], s["b"], s["color"], s.get("w", 2.0))

const C_STEEL := Color(0.55, 0.58, 0.62)
const C_DARK  := Color(0.40, 0.43, 0.47)
const C_HOP   := Color(0.63, 0.66, 0.70)
const C_LEG   := Color(0.33, 0.35, 0.39)
const C_LINE  := Color(0.30, 0.32, 0.36)
const C_PORT  := Color(0.30, 0.32, 0.36)   # roller-access port face
const C_BEZEL := Color(0.46, 0.49, 0.53)   # port bezel ring
const C_HI    := Color(0.72, 0.75, 0.79)

## Geometry (feet at y=0, extends up). FRONT VIEW: the roller-access ports face the
## player so the ROLLER COUNT is visible — 2 ports = 2-roller, 4 = 4-roller, etc. Static
## so a preview harness can rasterize it.
static func shapes(mt: String) -> Array:
	if mt == "wet mill":
		return Mill._wet_mill_shapes()
	var d := data(mt)
	var rollers := int(d["rollers"])
	var rows := int(ceil(float(rollers) / 2.0))     # 2→1, 4→2, 6→3   (2 columns of ports)
	var h := float(d["h"]) * PX_PER_FT
	var w := h * 0.62
	var leg_h := h * 0.26
	var hop_h := h * 0.30
	var body_h := h - leg_h - hop_h
	var body_top := -(leg_h + body_h)
	var body_bot := -leg_h
	var out: Array = []

	# ── Legs: back pair (inset + darker) then front pair, splayed outward to the floor ──
	var lw := w * 0.09
	out.append({"poly": _quad(-w * 0.30, body_bot, -w * 0.40, 0.0, lw), "color": C_LEG.darkened(0.18)})
	out.append({"poly": _quad(w * 0.30, body_bot, w * 0.40, 0.0, lw), "color": C_LEG.darkened(0.18)})
	out.append({"poly": _quad(-w * 0.40, body_bot, -w * 0.52, 0.0, lw), "color": C_LEG})
	out.append({"poly": _quad(w * 0.40, body_bot, w * 0.52, 0.0, lw), "color": C_LEG})
	# cross brace between the front legs
	out.append({"poly": _rect(-w * 0.46, -leg_h * 0.45, w * 0.92, lw * 0.7), "color": C_LEG})

	# ── Roller housing (the grain case, front panel faces us) ──
	out.append({"poly": _rect(-w * 0.5, body_top, w, body_h), "color": C_STEEL})
	out.append({"poly": _rect(-w * 0.5, body_top, w * 0.16, body_h), "color": C_HI.darkened(0.06)})   # left sheen
	out.append({"poly": _rect(w * 0.36, body_top, w * 0.14, body_h), "color": C_DARK})                 # right shade
	out.append({"a": Vector2(-w * 0.5, body_top), "b": Vector2(w * 0.5, body_top), "color": C_LINE, "w": 2.0})

	# ── Roller-access ports (2 columns × `rows`): COUNT = the roller count ──
	var pr := minf(w * 0.155, body_h / (float(rows) * 2.7))
	var col_x := [-w * 0.21, w * 0.21]
	for r in range(rows):
		var cy := lerpf(body_top + pr * 1.5, body_bot - pr * 1.5, float(r) / float(maxi(rows - 1, 1))) if rows > 1 else (body_top + body_bot) * 0.5
		for cx in col_x:
			out.append({"poly": _circle(cx, cy, pr), "color": C_BEZEL})           # bezel
			out.append({"poly": _circle(cx, cy, pr * 0.70), "color": C_PORT})     # roller face
			out.append({"poly": _circle(cx - pr * 0.24, cy - pr * 0.24, pr * 0.22), "color": C_HI})  # glint

	# ── Hopper on top (wide trapezoid feeding the rollers) ──
	out.append({"poly": PackedVector2Array([
		Vector2(-w * 0.34, body_top), Vector2(w * 0.34, body_top),
		Vector2(w * 0.60, body_top - hop_h), Vector2(-w * 0.60, body_top - hop_h)]), "color": C_HOP})
	out.append({"poly": PackedVector2Array([
		Vector2(-w * 0.34, body_top), Vector2(-w * 0.20, body_top),
		Vector2(-w * 0.44, body_top - hop_h), Vector2(-w * 0.60, body_top - hop_h)]), "color": C_HI.darkened(0.04)})
	out.append({"a": Vector2(-w * 0.60, body_top - hop_h), "b": Vector2(w * 0.60, body_top - hop_h), "color": C_LINE, "w": 2.0})

	# ── Drive motor bump on the right side ──
	out.append({"poly": _rect(w * 0.5, body_top + body_h * 0.30, w * 0.14, body_h * 0.40), "color": C_DARK})
	return out

## Wet mill: a big conical STEEPING chamber up top, a MILLING chamber (2 rollers) under
## it, on a short base — a different machine from the dry roller mills (GEA-style).
static func _wet_mill_shapes() -> Array:
	var h := 9.0 * PX_PER_FT
	var leg_h := h * 0.06
	var cab_w := h * 0.34
	var cab_h := h * 0.26
	var neck_h := h * 0.05
	var cone_h := h * 0.55
	var cab_top := -(leg_h + cab_h)
	var cab_bot := -leg_h
	var hw := cab_w * 0.5
	var out: Array = []
	# short legs
	out.append({"poly": _quad(-hw * 0.7, cab_bot, -hw * 0.82, 0.0, cab_w * 0.09), "color": C_LEG})
	out.append({"poly": _quad(hw * 0.7, cab_bot, hw * 0.82, 0.0, cab_w * 0.09), "color": C_LEG})
	# milling-chamber cabinet
	out.append({"poly": _rect(-hw, cab_top, cab_w, cab_h), "color": C_STEEL})
	out.append({"poly": _rect(-hw, cab_top, cab_w * 0.14, cab_h), "color": C_HI.darkened(0.06)})
	out.append({"poly": _rect(hw - cab_w * 0.12, cab_top, cab_w * 0.12, cab_h), "color": C_DARK})
	# the TWO rollers (ports), upper cabinet
	var pr := cab_w * 0.14
	var py := cab_top + cab_h * 0.30
	for cx: float in [-cab_w * 0.21, cab_w * 0.21]:
		out.append({"poly": _circle(cx, py, pr), "color": C_BEZEL})
		out.append({"poly": _circle(cx, py, pr * 0.68), "color": C_PORT})
		out.append({"poly": _circle(cx - pr * 0.24, py - pr * 0.24, pr * 0.22), "color": C_HI})
	# inspection window, lower cabinet
	out.append({"poly": _rect(-cab_w * 0.30, cab_top + cab_h * 0.56, cab_w * 0.60, cab_h * 0.30), "color": Color(0.17, 0.19, 0.22)})
	# neck between cabinet and cone
	var neck_top := cab_top - neck_h
	out.append({"poly": _rect(-cab_w * 0.24, neck_top, cab_w * 0.48, neck_h + 2.0), "color": C_DARK})
	# conical STEEPING chamber (wide flared top)
	var cone_top := neck_top - cone_h
	var cbw := cab_w * 0.30
	var ctw := cab_w * 1.30
	out.append({"poly": PackedVector2Array([
		Vector2(-cbw, neck_top), Vector2(cbw, neck_top), Vector2(ctw, cone_top), Vector2(-ctw, cone_top)]), "color": C_STEEL})
	out.append({"poly": PackedVector2Array([
		Vector2(-cbw, neck_top), Vector2(-cbw * 0.3, neck_top), Vector2(-ctw * 0.3, cone_top), Vector2(-ctw, cone_top)]), "color": C_HI.darkened(0.03)})
	out.append({"poly": PackedVector2Array([
		Vector2(cbw * 0.4, neck_top), Vector2(cbw, neck_top), Vector2(ctw, cone_top), Vector2(ctw * 0.4, cone_top)]), "color": C_DARK})
	# vertical ribs + top rim
	for t: float in [-0.6, -0.3, 0.0, 0.3, 0.6]:
		out.append({"a": Vector2(cbw * t, neck_top), "b": Vector2(ctw * t, cone_top), "color": C_LINE, "w": 1.5})
	out.append({"a": Vector2(-ctw, cone_top), "b": Vector2(ctw, cone_top), "color": C_LINE, "w": 2.5})
	return out

static func _rect(x: float, y: float, ww: float, hh: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + ww, y), Vector2(x + ww, y + hh), Vector2(x, y + hh)])

## A vertical-ish leg quad from (top_x, top_y) to (bot_x, bot_y) with width thick.
static func _quad(top_x: float, top_y: float, bot_x: float, bot_y: float, thick: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(top_x - thick * 0.5, top_y), Vector2(top_x + thick * 0.5, top_y),
		Vector2(bot_x + thick * 0.5, bot_y), Vector2(bot_x - thick * 0.5, bot_y)])

static func _circle(cx: float, cy: float, r: float, steps: int = 16) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps):
		var a := TAU * float(i) / float(steps)
		pts.append(Vector2(cx + r * cos(a), cy + r * sin(a)))
	return pts
