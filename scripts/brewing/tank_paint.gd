# tank_paint.gd — paint a fermentor (user 12-13): three zones, each a colour + a
# finish (the same finishes as the cans), set from the tank's menu like Rename.
#   body = shell, cone, legs + frame
#   trim = the dome + its ring + the weld seams (one colour)
#   fit  = pipes, valves and the manway
# The look is done by shaders/tank_paint.gdshader on the Blender art
# (art work/fermentor 3d/build_fermentors.py renders the passes it needs).
class_name TankPaint
extends RefCounted

const SHADER := preload("res://shaders/tank_paint.gdshader")
const ART_PX_PER_M := 109.4                   # tank art px per metre across the floor
const ZONES := ["body", "trim", "fit"]
const ZONE_NAMES := ["Body", "Dome & Seams", "Pipes & Manway"]

## 0 = the factory stainless render; 1.. = LiveryDesign.FINISH_NAMES (can finishes).
static func finish_names() -> Array:
	var out: Array = ["Factory Stainless"]
	out.append_array(LiveryDesign.FINISH_NAMES)
	return out

## Paint chips for a controller-friendly picker (name, colour).
const SWATCHES := [
	["Stainless", Color(1.0, 1.0, 1.0)], ["Cream", Color(0.93, 0.88, 0.75)],
	["Charcoal", Color(0.26, 0.27, 0.29)], ["Black", Color(0.08, 0.08, 0.09)],
	["Brewery Red", Color(0.70, 0.13, 0.11)], ["Copper", Color(0.80, 0.46, 0.26)],
	["Gold", Color(0.86, 0.68, 0.26)], ["Orange", Color(0.92, 0.48, 0.13)],
	["Mustard", Color(0.88, 0.74, 0.20)], ["Forest", Color(0.16, 0.40, 0.23)],
	["Mint", Color(0.55, 0.82, 0.68)], ["Teal", Color(0.10, 0.50, 0.52)],
	["Sky", Color(0.45, 0.68, 0.88)], ["Navy", Color(0.11, 0.18, 0.42)],
	["Plum", Color(0.42, 0.22, 0.55)], ["Blush", Color(0.92, 0.58, 0.66)],
]

static func default_paint() -> Dictionary:
	var p := {}
	for z in ZONES:
		p[z] = {"c": [1.0, 1.0, 1.0], "f": 0}
	return p

## A saved paint dict made safe (missing zones → factory).
static func normalized(p: Variant) -> Dictionary:
	var out := default_paint()
	if p is Dictionary:
		for z in ZONES:
			var e: Variant = p.get(z)
			if e is Dictionary:
				var c: Variant = e.get("c", [1, 1, 1])
				if c is Array and c.size() >= 3:
					out[z]["c"] = [float(c[0]), float(c[1]), float(c[2])]
				out[z]["f"] = clampi(int(e.get("f", 0)), 0, finish_names().size() - 1)
	return out

static func is_factory(p: Dictionary) -> bool:
	for z in ZONES:
		var e: Dictionary = p.get(z, {})
		if int(e.get("f", 0)) != 0 or e.get("c", [1, 1, 1]) != [1.0, 1.0, 1.0]:
			return false
	return true

static func zone_color(p: Dictionary, zone: String) -> Color:
	var c: Array = p.get(zone, {}).get("c", [1, 1, 1])
	return Color(float(c[0]), float(c[1]), float(c[2]))

static func make_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("hole_soft", VesselSilhouette.HOLE_SOFT_PX)
	m.set_shader_parameter("hole_min_alpha", VesselSilhouette.HOLE_MIN_ALPHA)
	return m

## Push a paint dict into a tank_paint material.
static func apply(mat: ShaderMaterial, p: Dictionary) -> void:
	if mat == null:
		return
	var short := {"body": "body", "trim": "trim", "fit": "fit"}
	for z in ZONES:
		var c := zone_color(p, z)
		mat.set_shader_parameter("col_" + short[z], Vector3(c.r, c.g, c.b))
		mat.set_shader_parameter("fin_" + short[z], int(p.get(z, {}).get("f", 0)))

## Tell the shader the tank's real shape (its entry in the art's meta json), so the
## finishes bend round it and their grain + lights are the right size for it.
static func apply_meta(mat: ShaderMaterial, meta: Dictionary) -> void:
	var r: Variant = meta.get("rect")
	if mat == null or not (r is Array) or r.size() < 4:
		return
	var liquid: Dictionary = meta.get("liquid", {})
	var lying := str(liquid.get("kind", "v")) == "h"
	var radius := (float(r[2]) - float(r[0])) * 0.5
	if lying:
		radius = float(meta.get("cip3d", {}).get("R", 0.65)) * ART_PX_PER_M
	mat.set_shader_parameter("radius_px", maxf(radius, 1.0))
	mat.set_shader_parameter("shell_top", float(r[1]))
	mat.set_shader_parameter("shell_bot", float(r[3]))
	mat.set_shader_parameter("lying", lying)
	# several vessels in one picture (the 5 BBL skid) share no single curve
	mat.set_shader_parameter("grain", 0.0 if liquid.is_empty() else 1.0)
	apply_shape(mat, meta)

## An upright tank's shape in art px, so the shader can tip it (TankView).
static func apply_shape(mat: ShaderMaterial, meta: Dictionary) -> void:
	if not TankView.leans(meta):
		mat.set_shader_parameter("lean", 1.0)
		return
	var g: Dictionary = meta.cip3d
	mat.set_shader_parameter("foot", Vector2(float(meta.anchor[0]), float(meta.anchor[1])))
	mat.set_shader_parameter("shape_r", Vector2(float(g.R), float(g.tip)) * ART_PX_PER_M)
	mat.set_shader_parameter("shape_z", Vector4(float(g.clear), float(g.zb), float(g.zt), float(g.dome)) * TankView.ART_UP)
	mat.set_shader_parameter("dish", str(g.get("bottom", "cone")) == "dish")

## Beer volume fraction (of the tank's rated capacity) → height fraction inside the
## rendered beer volume. Vertical: cone (∝ h³) then cylinder; horizontal: a lying
## circle segment. The rated capacity leaves ~22% headspace.
static func height_frac(liquid: Dictionary, vf: float) -> float:
	var v := clampf(vf / 1.22, 0.0, 1.0)
	if v <= 0.0:
		return 0.0
	if str(liquid.get("kind", "v")) == "h":
		var lo := 0.0
		var hi := 1.0
		for i in 24:
			var t := (lo + hi) * 0.5
			var x := 1.0 - 2.0 * t
			var seg := (acos(x) - x * sqrt(maxf(0.0, 1.0 - x * x))) / PI
			if seg < v:
				lo = t
			else:
				hi = t
		return (lo + hi) * 0.5
	var cone := maxf(float(liquid.get("cone", 1.0)), 0.001)
	var cyl := maxf(float(liquid.get("cyl", 1.0)), 0.0)
	var vc := cone / 3.0
	var vol := v * (vc + cyl)
	var h := cone * pow(vol / vc, 1.0 / 3.0) if vol <= vc else cone + (vol - vc)
	return clampf(h / (cone + cyl), 0.0, 1.0)
