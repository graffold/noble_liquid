# cip_arm.gd — the permanent CIP / spray-ball arm on a fermentor (child "CipArm").
# ─────────────────────────────────────────────────────────────────────────────
# Real unitanks have the spray ball fed by a stainless arm: it enters the top
# of the dome, runs over to the side and straight DOWN the outside of the tank
# to brewer height, ending in a tri-clamp ferrule (+ butterfly valve) where the
# CIP supply hose clamps on. The tank's other CIP port is the racking/dump valve
# at the bottom of the cone, where the return hose goes back to the pump.
#
# This node draws the arm all the time (it's part of the tank) and is the one
# place the hook-up points are defined:
#     CipArm.geometry(tank) → { pipe: PackedVector2Array, port: Vector2,
#                               port_dir: float (+1 right), outlet: Vector2,
#                               valid: bool }        (tank-local coords)
extends Node2D
class_name CipArm

## Height of the arm's hose port above the floor (px). The brewer sprite is ~66 px
## tall with a big chibi head; this lands around chest/belly — reachable.
const PORT_H: float = 26.0

var tank: Node2D = null

func _ready() -> void:
	z_index = 1
	z_as_relative = true

## Tank-local hook-up geometry. Ceiling-hung cones have no arm (valid = false).
static func geometry(t: Node2D) -> Dictionary:
	var out := { "pipe": PackedVector2Array(), "port": Vector2.ZERO, "port_dir": 1.0,
		"port_exit": Vector2(1.0, 0.35),   # way a hose leaves the port fitting
		"outlet": Vector2.ZERO, "valid": false }
	if t == null:
		return out
	var v := t.get_node_or_null("Visual") as Control
	if v == null:
		return out
	var b := Rect2(v.position, v.size)
	var feet: float = float(t.get("_feet_local_y")) if t.get("_feet_local_y") != null else b.end.y + 40.0
	var rx: float = b.size.x * 0.5
	var cx: float = b.get_center().x
	var ry: float = rx * VesselSilhouette.VIEW_DEPTH
	if bool(t.get("ceiling_mount")):
		out["port"] = RoofTank.cip_port_of(t)
		out["outlet"] = RoofTank.outlet_of(t)
		out["port_dir"] = -1.0
		out["port_exit"] = Vector2(0.0, 1.0)
		out["valid"] = true
		return out
	# Rendered tank (any size/style): its OWN CIP arm (left, blue valve) + dump valve in
	# the art are the hook-up points. No drawn pipe (pipe stays empty).
	if t.has_method("art_cip_ports"):
		var ap: Dictionary = t.art_cip_ports()
		if not ap.is_empty():
			out["port"] = ap["port"]
			out["outlet"] = ap["outlet"]
			out["port_dir"] = -1.0          # spout points out to the LEFT…
			out["port_exit"] = Vector2(0.0, 1.0)     # hose clamps under the valve and hangs STRAIGHT DOWN
			out["valid"] = true
			return out
	var port_y: float = feet + ry * 0.6 - PORT_H        # floor line in front of the tank
	if str(t.get("orientation")) == "horizontal":
		# Lager tank: arm over the top, down the right end cap.
		var x_end: float = b.end.x + 3.0
		out["pipe"] = PackedVector2Array([
			Vector2(cx + rx * 0.2, b.position.y + 3.0), Vector2(cx + rx * 0.2, b.position.y - 4.0),
			Vector2(x_end, b.position.y - 4.0), Vector2(x_end, port_y)])
		out["port"] = Vector2(x_end + 4.0, port_y)
		out["outlet"] = Vector2(cx, b.end.y + 2.0)
		out["valid"] = true
		return out
	# Vertical unitank: spray-ball entry on the dome → over → down the front-right.
	var x_arm: float = cx + rx * 0.97
	var dome_y: float = b.position.y - minf(rx * 0.30, 10.0)
	out["pipe"] = PackedVector2Array([
		Vector2(cx + rx * 0.12, b.position.y + 2.0),          # into the dome (spray ball)
		Vector2(cx + rx * 0.12, dome_y),
		Vector2(x_arm - 3.0, dome_y),
		Vector2(x_arm, dome_y + 3.0),
		Vector2(x_arm, port_y)])
	out["port"] = Vector2(x_arm + 4.0, port_y)
	# Cone racking/dump valve: cone tip from the tank's cone length.
	var cone_ft = t.get("cone_drop_ft")
	var cone_tip: float = b.end.y + (float(cone_ft) * VesselSilhouette.PX_PER_FT if cone_ft != null else (feet - b.end.y) * 0.55)
	cone_tip = minf(cone_tip, feet - 4.0)
	var valve_sz: float = maxf(b.size.x * 0.12, 6.0)
	out["outlet"] = Vector2(cx, cone_tip - valve_sz * 0.6 + 1.0)
	out["valid"] = true
	return out

func _draw() -> void:
	if tank == null or not is_instance_valid(tank):
		return
	var g := geometry(tank)
	if not bool(g["valid"]):
		return
	var pipe: PackedVector2Array = g["pipe"]
	if pipe.size() < 2:
		return   # the tank's own art carries the arm (5 BBL unitank)
	# Same colour + finish as the tank it's on (BBTs, FVs — whatever the shell is):
	# body tone for the pipe, the shell's shadow tone for its underside/brackets,
	# and a soft sheen line like the tank's highlight band.
	var body := _tank_color()
	var steel := body.lightened(0.06)
	var shade := body.darkened(0.30)
	var hi := Color(body.lightened(0.45), 0.85)
	draw_polyline(pipe, shade, 2.6, true)
	draw_polyline(pipe, steel, 1.8, true)
	# highlight down the vertical run
	if pipe.size() >= 2:
		var a := pipe[pipe.size() - 2]
		var e := pipe[pipe.size() - 1]
		draw_line(a + Vector2(-0.5, 2), e + Vector2(-0.5, -1), hi, 0.6)
		# wall brackets holding the arm to the shell/leg
		var n := 3
		for i in range(1, n + 1):
			var y := lerpf(a.y, e.y, float(i) / float(n + 1))
			draw_line(Vector2(e.x - 3.0, y), Vector2(e.x + 1.5, y), shade, 1.2)
	# elbow out to the tri-clamp ferrule + butterfly valve handle
	var port: Vector2 = g["port"]
	var base := Vector2(pipe[pipe.size() - 1].x, port.y)
	draw_line(base, port, steel, 2.2)
	draw_circle(base, 1.4, steel)
	draw_colored_polygon(_ellipse(port, 1.1, 2.4), hi)          # ferrule face
	draw_arc(port, 2.4, PI * 0.5, PI * 1.5, 8, shade, 0.7)
	var vx := lerpf(base.x, port.x, 0.45)
	draw_line(Vector2(vx, port.y - 1.8), Vector2(vx + 2.5, port.y - 4.2), Color(0.2, 0.45, 0.85), 1.4)   # valve handle

## The tank shell's colour (its Visual body rect carries it; some shapes keep the
## rect transparent, so force alpha back to 1).
func _tank_color() -> Color:
	var v := tank.get_node_or_null("Visual") as ColorRect
	if v:
		return Color(v.color.r, v.color.g, v.color.b, 1.0)
	return Color(0.58, 0.61, 0.65)

static func _ellipse(c: Vector2, rx: float, ry: float, steps: int = 12) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(steps):
		var a := TAU * float(i) / float(steps)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts
