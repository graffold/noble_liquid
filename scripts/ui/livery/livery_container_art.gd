# livery_container_art.gd
# Loads the Blender-rendered can / bottle shading layers for the livery editor
# (built by "art work/cans 3d/build_containers.py" + render_layers.py).
#
# Each container is an orthographic front render with a slight downward tilt.
# Layers (all in res://assets/livery/containers/):
#   cans:    <key>_<finish>_tint.png   white-base render, MULTIPLIED by the body colour
#            <key>_<finish>_glare.png  clear-coat shine only, ADDED over body + vinyls
#            <key>_print.png           diffuse "printed ink" shading the vinyls are multiplied by
#            <key>_metal.png           bare aluminium lid / rim / base, multiplied by lid colour
#   bottles: <key>_glass_<glass>.png   finished see-through glass (beer + backdrop refracted)
#            <key>_label.png           white paper label (× label colour, and the vinyl shading)
#            <key>_metal.png           crown cap, multiplied by crown colour
#            <key>_wax_tint / _glare   dipped wax top (22oz only; tools/blender/livery_wax_top.py)
# containers_meta.json gives, per container, the image size plus the label band
# (band_top / band_bottom at the silhouette edge), cylinder centre + radius, and
# `sag` — how far the front of a horizontal ring drops below its edges (tilt).
class_name LiveryContainerArt
extends RefCounted

const DIR := "res://assets/livery/containers/"
const FINISH_FILES := ["matte", "gloss", "metallic", "pearlescent", "chrome", "polished_steel",
	"satin", "brushed", "holographic", "soft_touch"]
const GLASS_FILES := ["brown", "green", "blue", "matte_black", "clear"]

static var _meta: Dictionary = {}
static var _tex: Dictionary = {}
static var _gain: Dictionary = {}

static func container_key(container: int) -> String:
	match container:
		LiveryDesign.ContainerType.CAN_16: return "can16"
		LiveryDesign.ContainerType.BOTTLE: return "bottle12"
		LiveryDesign.ContainerType.BOTTLE_22: return "bottle22"
	return "can12"

static func is_bottle(container: int) -> bool:
	return container == LiveryDesign.ContainerType.BOTTLE or container == LiveryDesign.ContainerType.BOTTLE_22

## Per-container geometry from containers_meta.json ({} if the art is missing).
static func meta(container: int) -> Dictionary:
	if _meta.is_empty():
		var f := FileAccess.open(DIR + "containers_meta.json", FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_meta = parsed
	var m: Variant = _meta.get(container_key(container), {})
	return m if m is Dictionary else {}

static func _load(file: String) -> Texture2D:
	if _tex.has(file):
		return _tex[file]
	var path := DIR + file
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_tex[file] = t
	return t

## The colour-tinted body layer: a can's finish render, or a bottle's glass.
## Clear glass is rendered once per beer-colour bucket (must match CLEAR_SRMS in
## render_layers.py); the nearest bucket to the beer's SRM is used.
const CLEAR_SRMS := [3, 5, 9, 14, 22, 35]

static func clear_srm_bucket(srm: float) -> int:
	var best: int = CLEAR_SRMS[0]
	var best_d := INF
	for b: int in CLEAR_SRMS:
		# Compare on a log scale — 3 vs 5 SRM is as visible as 22 vs 35.
		var d := absf(log(maxf(srm, 1.0)) - log(float(b)))
		if d < best_d:
			best_d = d
			best = b
	return best

static func body(container: int, finish: int, glass: int, beer_srm: float = 6.0) -> Texture2D:
	var k := container_key(container)
	if is_bottle(container):
		var gi := clampi(glass, 0, GLASS_FILES.size() - 1)
		if GLASS_FILES[gi] == "clear":
			var f := "%s_glass_clear_srm%d.png" % [k, clear_srm_bucket(beer_srm)]
			if ResourceLoader.exists(DIR + f):
				return _load(f)
		return _load("%s_glass_%s.png" % [k, GLASS_FILES[gi]])
	return _load("%s_%s_tint.png" % [k, FINISH_FILES[clampi(finish, 0, FINISH_FILES.size() - 1)]])

## Additive clear-coat shine for a can finish (null for bare-metal finishes / bottles).
static func glare(container: int, finish: int) -> Texture2D:
	if is_bottle(container):
		return null
	var f := "%s_%s_glare.png" % [container_key(container), FINISH_FILES[clampi(finish, 0, FINISH_FILES.size() - 1)]]
	return _load(f) if ResourceLoader.exists(DIR + f) else null

## Paper label (bottles only) — tinted by the label colour.
static func label(container: int) -> Texture2D:
	if not is_bottle(container):
		return null
	return _load(container_key(container) + "_label.png")

## Shading the vinyls are multiplied by (printed ink on a can / ink on the paper label).
static func ink_shade(container: int) -> Texture2D:
	if is_bottle(container):
		return label(container)
	return _load(container_key(container) + "_print.png")

## Dipped wax over the cap and neck: × the wax colour, then the shine added on top.
static func wax(container: int) -> Texture2D:
	return _load(container_key(container) + "_wax_tint.png")

static func wax_glare(container: int) -> Texture2D:
	return _load(container_key(container) + "_wax_glare.png")

static func metal(container: int) -> Texture2D:
	return _load(container_key(container) + "_metal.png")

## Brightness gain so the ink shading is ≈1.0 at the front-centre of the band
## (white vinyls stay white face-on and only darken as they wrap away).
static func ink_gain(container: int) -> float:
	var k := container_key(container)
	if _gain.has(k):
		return _gain[k]
	var g := 1.0
	var t := ink_shade(container)
	var m := meta(container)
	if t != null and not m.is_empty():
		var img := t.get_image()
		if img != null:
			if img.is_compressed():
				img.decompress()
			var y := int((float(m.get("band_top", 0.0)) + float(m.get("band_bottom", 0.0))) * 0.5 + float(m.get("sag", 0.0)))
			var x := int(float(m.get("cx", 0.0)))
			var c := img.get_pixel(clampi(x, 0, img.get_width() - 1), clampi(y, 0, img.get_height() - 1))
			var v := maxf(maxf(c.r, c.g), c.b)
			if v > 0.05:
				g = clampf(0.98 / v, 1.0, 1.6)
	_gain[k] = g
	return g

## True when the rendered art for this container is present (else the canvas
## falls back to its old procedural drawing).
static func available(container: int) -> bool:
	return not meta(container).is_empty() and metal(container) != null
