# livery_design.gd
# The data model for a Livery (label / brewery-logo) design.
#
# A design is a stack of "elements" (vinyl shapes + text) placed on the wrap
# surface of a container, plus the container choice, its finish, and the body /
# lid / crown / wax colors. Coordinates are stored in normalized WRAP space so
# the same design renders identically on any sized preview:
#   u = 0..1  → horizontal position around the front arc of the cylinder
#   v = 0..1  → vertical position down the label band (0 = top)
#
# Everything serializes to a plain Dictionary of JSON-safe values (Colors become
# HTML hex strings) so it can ride along in the existing recipe save dicts and in
# GameManager, exactly like BeerRecipe.label_color already does.
class_name LiveryDesign
extends RefCounted

# ─── Container ───────────────────────────────────────────────────────────────
enum ContainerType { CAN_12, CAN_16, BOTTLE, BOTTLE_22 }

# Surface finish of a can body. Each one is a Blender-rendered shading layer
# (assets/livery/containers, see LiveryContainerArt). Order is kept stable for save compat —
# append new finishes, never reorder.
enum Finish { MATTE, GLOSS, METALLIC, PEARLESCENT, CHROME, POLISHED_STEEL, SATIN, BRUSHED, HOLOGRAPHIC, SOFT_TOUCH }

# Player-facing finish names, in enum order.
const FINISH_NAMES := ["Matte", "Gloss", "Metallic", "Pearlescent", "Chrome", "Polished Steel", "Satin", "Brushed Aluminum", "Holographic", "Soft-Touch"]

# Bottle glass is a fixed set (real see-through glass renders, not a tint):
# the paper LABEL takes the player colour instead (base_color on a bottle).
enum GlassColor { BROWN, GREEN, BLUE, MATTE_BLACK, CLEAR }   # append only (save compat)
const GLASS_NAMES := ["Brown", "Green", "Blue", "Matte Black", "Clear"]

var container: int = ContainerType.CAN_12
var finish: int = Finish.GLOSS
var glass: int = GlassColor.BROWN
# Beer colour (SRM) seen through CLEAR glass — seeded from the recipe estimate.
var beer_srm: float = 6.0

# Brewery logos are designed on a flat square instead of a wrapped container, and
# can be given a transparent background so the mark drops cleanly onto labels,
# signage, etc. Ignored for label (wrapped) designs.
var transparent_bg: bool = false

# Body color. For a can this is the printed metal base (tinted through the
# finish); for a bottle it is the paper LABEL colour (glass is `glass`).
# Lid = can top, crown = bottle cap, wax = the
# dipped wax top on a 22oz bottle (big bottles only: `waxed`, see has_wax).
var base_color: Color = Color(0.83, 0.66, 0.20)   # warm golden default
var lid_color: Color = Color(0.80, 0.80, 0.82)
var crown_color: Color = Color(0.80, 0.80, 0.82)
var wax_color: Color = Color(0.55, 0.10, 0.12)
var waxed: bool = false

## Is there wax on it? Only a big bottle gets dipped; a 12oz keeps its crown cap.
func has_wax() -> bool:
	return waxed and container == ContainerType.BOTTLE_22

# Stack of element dictionaries (bottom of array = back layer). See _new_shape /
# _new_text below for the schema.
var elements: Array = []

# ─── Element schema helpers ──────────────────────────────────────────────────
# Elements are kept as Dictionaries (not sub-Resources) so the whole design is
# trivially JSON-serializable and forward-compatible — unknown keys just ride
# along. u/v are wrap-space; size is a fraction of the band height.

static func new_shape(shape_id: String) -> Dictionary:
	return {
		"type": "shape",
		"shape": shape_id,
		"u": 0.5,
		"v": 0.5,
		"size": 0.28,           # legacy uniform size (kept as a fallback)
		"size_x": 0.28,         # width  as a fraction of the label-band height
		"size_y": 0.28,         # height as a fraction of the label-band height
		"size_locked": true,    # W and H scale together (uniform) until unlocked
		"rotation": 0.0,        # radians
		"skew_x": 0.0,          # horizontal shear factor
		"skew_y": 0.0,          # vertical shear factor
		"color": "ffffffff",
		"gradient": false,
		"color2": "000000ff",
		"outline": false,       # draw as a stroke instead of a fill
		"outline_width": 4.0,   # stroke width in pixels
	}

## A flattened, reusable logo dropped in as a single decal. Carries its own
## design (the layers it was made from) so it stays self-contained and editable.
static func new_logo(logo_name: String, design_dict: Dictionary) -> Dictionary:
	return {
		"type": "logo",
		"logo_name": logo_name,
		"design": design_dict.duplicate(true),
		"u": 0.5,
		"v": 0.5,
		"size": 0.6,            # height as a fraction of label-band height
		"stretch_x": 1.0,       # widen/narrow relative to the logo's natural aspect
		"rotation": 0.0,
		"skew_x": 0.0,
		"skew_y": 0.0,
	}

## A trophy / medal this beer won, in full colour (AwardArt picture id). Sized and
## placed like a logo; it just has a picture instead of a design.
static func new_award(award_name: String, art_id: String) -> Dictionary:
	var el := new_logo(award_name, {})
	el["award"] = art_id
	el["size"] = 0.5
	return el

static func new_text(text: String, font_size: float) -> Dictionary:
	return {
		"type": "text",
		"text": text,
		"font": "sans",         # font family key
		"u": 0.5,
		"v": 0.5,
		"font_size": font_size, # pixels at preview scale
		"rotation": 0.0,
		"skew_x": 0.0,
		"skew_y": 0.0,
		"curve": 0.0,           # total arc bend in radians (0 = straight)
		"color": "ffffffff",
		"gradient": false,
		"color2": "000000ff",
		"bold": 0.0,                    # 0 = the font as-is … 2 = very heavy (synthetic bold)
		"text_outline": false,          # outline the letters in their own colour
		"text_outline_color": "000000ff",
		"text_outline_width": 4.0,      # px at preview scale
	}

# ─── Serialization ───────────────────────────────────────────────────────────
func to_dict() -> Dictionary:
	return {
		"container": container,
		"finish": finish,
		"glass": glass,
		"beer_srm": beer_srm,
		"transparent_bg": transparent_bg,
		"base_color": base_color.to_html(),
		"lid_color": lid_color.to_html(),
		"crown_color": crown_color.to_html(),
		"wax_color": wax_color.to_html(),
		"waxed": waxed,
		"elements": elements.duplicate(true),
	}

static func from_dict(d: Dictionary) -> LiveryDesign:
	var ld := LiveryDesign.new()
	if d == null or d.is_empty():
		return ld
	ld.container = int(d.get("container", ContainerType.CAN_12))
	ld.finish = int(d.get("finish", Finish.GLOSS))
	ld.glass = clampi(int(d.get("glass", GlassColor.BROWN)), 0, GlassColor.CLEAR)
	ld.beer_srm = clampf(float(d.get("beer_srm", 6.0)), 1.0, 40.0)
	ld.transparent_bg = bool(d.get("transparent_bg", false))
	ld.base_color = _col(d.get("base_color", ""), ld.base_color)
	ld.lid_color = _col(d.get("lid_color", ""), ld.lid_color)
	ld.crown_color = _col(d.get("crown_color", ""), ld.crown_color)
	ld.wax_color = _col(d.get("wax_color", ""), ld.wax_color)
	ld.waxed = bool(d.get("waxed", false))
	var els: Variant = d.get("elements", [])
	if els is Array:
		ld.elements = (els as Array).duplicate(true)
	return ld

func duplicate_design() -> LiveryDesign:
	return LiveryDesign.from_dict(to_dict())

static func _col(v, fallback: Color) -> Color:
	var s := str(v).strip_edges()
	if s == "":
		return fallback
	return Color.from_string(s, fallback)

# ─── Vinyl finishes (per element) ────────────────────────────────────────────
# (user 12-11) Each vinyl shape / text line picks its own finish, on top of the
# container's finish: "finish" key on the element (absent = standard vinyl).
const VINYL_FINISHES := ["standard", "matte", "gloss", "satin", "metallic", "chrome", "holographic"]
const VINYL_FINISH_NAMES := ["Standard vinyl", "Matte", "Gloss", "Satin", "Metallic", "Chrome", "Holographic"]
const _HILITE_X := 0.32     # where the light catches a cylinder (fraction across the band)

## The colour of a vinyl at (nx, ny) across the label band (0..1 each) for `finish`.
static func vinyl_color(base: Color, nx: float, ny: float, finish: String) -> Color:
	var a := base.a
	var out := base
	match finish:
		"matte":
			var grey := base.get_luminance()
			out = base.lerp(Color(grey, grey, grey), 0.25).darkened(0.2)
		"gloss":
			var h: float = exp(-pow((nx - _HILITE_X) / 0.05, 2.0)) * 0.75 + exp(-pow((nx - 0.78) / 0.04, 2.0)) * 0.3
			out = base.lightened(0.06).lerp(Color.WHITE, h)
		"satin":
			var h2: float = exp(-pow((nx - _HILITE_X) / 0.16, 2.0)) * 0.28
			out = base.lerp(Color.WHITE, h2).darkened(0.03)
		"metallic":
			var k: float = 0.78 + 0.32 * cos((nx - _HILITE_X) * TAU * 1.15)
			var spec: float = exp(-pow((nx - _HILITE_X) / 0.05, 2.0)) * 0.55
			out = Color(base.r * k, base.g * k, base.b * k).lightened(0.12).lerp(Color.WHITE, spec)
		"chrome":
			var g: float = 0.5 + 0.5 * cos((nx - 0.28) * TAU * 2.0 + ny * 2.2)
			var chrome := Color(g, g, g * 1.04).lerp(base, 0.38)
			out = chrome.lerp(Color.WHITE, exp(-pow((nx - _HILITE_X) / 0.035, 2.0)) * 0.8)
		"holographic":
			var hue: float = fposmod(nx * 1.7 + ny * 0.6 + base.h, 1.0)
			out = Color.from_hsv(hue, 0.55, maxf(0.82, base.v)).lerp(base, 0.3)
			out = out.lerp(Color.WHITE, exp(-pow((nx - _HILITE_X) / 0.06, 2.0)) * 0.4)
	out.a = a
	return out

static func is_plain_finish(finish: String) -> bool:
	return finish == "" or finish == "standard"

# ─── Logo colours (recolour a multi-colour logo one colour at a time) ───────

static func _norm_col(v) -> String:
	return Color.from_string(str(v), Color.WHITE).to_html(true)

## Every distinct colour used by a design's elements (nested logos too), in order
## of first use, as rrggbbaa html.
static func design_colors(d: Dictionary) -> Array:
	var out: Array = []
	_collect_colors(d.get("elements", []), out)
	return out

static func _collect_colors(els, out: Array) -> void:
	if not (els is Array):
		return
	for el in els:
		if not (el is Dictionary):
			continue
		if str(el.get("type", "shape")) == "logo":
			_collect_colors((el.get("design", {}) as Dictionary).get("elements", []), out)
			continue
		var c := _norm_col(el.get("color", "ffffffff"))
		if not out.has(c):
			out.append(c)
		if bool(el.get("gradient", false)):
			var c2 := _norm_col(el.get("color2", "000000ff"))
			if not out.has(c2):
				out.append(c2)

## Swap every use of colour `from_html` for `to_html` in the design (in place, nested logos too).
static func recolor(d: Dictionary, from_html: String, to_html: String) -> void:
	_recolor_els(d.get("elements", []), _norm_col(from_html), _norm_col(to_html))

static func _recolor_els(els, from_c: String, to_c: String) -> void:
	if not (els is Array):
		return
	for el in els:
		if not (el is Dictionary):
			continue
		if str(el.get("type", "shape")) == "logo":
			_recolor_els((el.get("design", {}) as Dictionary).get("elements", []), from_c, to_c)
			continue
		if _norm_col(el.get("color", "ffffffff")) == from_c:
			el["color"] = to_c
		if el.has("color2") and _norm_col(el.get("color2", "000000ff")) == from_c:
			el["color2"] = to_c

## Give every vinyl in a design the same finish (a logo's "finish" picker).
static func set_all_finish(d: Dictionary, finish: String) -> void:
	for el in d.get("elements", []):
		if not (el is Dictionary):
			continue
		if str(el.get("type", "shape")) == "logo":
			set_all_finish(el.get("design", {}), finish)
		else:
			el["finish"] = finish

## The logo's colours as editable slots: [{ "color": html, "refs": [[element, key], ...] }].
## Each slot keeps the exact vinyls that used that colour when it was read, so two
## colours you've made the same still change separately.
static func color_slots(d: Dictionary) -> Array:
	var slots: Array = []
	_slot_els(d.get("elements", []), slots)
	return slots

static func _slot_els(els, slots: Array) -> void:
	if not (els is Array):
		return
	for el in els:
		if not (el is Dictionary):
			continue
		if str(el.get("type", "shape")) == "logo":
			_slot_els((el.get("design", {}) as Dictionary).get("elements", []), slots)
			continue
		var keys: Array = ["color"]
		if bool(el.get("gradient", false)):
			keys.append("color2")
		for k in keys:
			var c := _norm_col(el.get(k, "ffffffff"))
			var slot: Dictionary = {}
			for s in slots:
				if s["color"] == c:
					slot = s
					break
			if slot.is_empty():
				slot = { "color": c, "refs": [] }
				slots.append(slot)
			(slot["refs"] as Array).append([el, k])

static func set_slot_color(slot: Dictionary, to_html: String) -> void:
	var c := _norm_col(to_html)
	for r in slot["refs"]:
		(r[0] as Dictionary)[str(r[1])] = c
	slot["color"] = c
