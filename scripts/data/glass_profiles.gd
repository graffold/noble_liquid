class_name GlassProfiles
extends RefCounted
## Real-world glassware cavity shapes, exported from the Blender models in
## "art work/glasses 3d" (build_glasses.py → export_profiles.py) to
## res://data/glass_profiles.json. The cavity is the space the beer fills.
##   pts — [[r/H, z/H], …] base (z 0) → rim (z 1), 65 even height steps
##   vol — cumulative volume fraction at each pt (0 … 1 at the brim)
##   foot — "stem" / "pedestal" / "ridged" / "stout" / "handle" / "flat"
## The pour minigame draws standard (un-blown) glasses from these, and the
## glass-blowing targets in CraftingRecipeDatabase are best-fit zones of them.

const PATH := "res://data/glass_profiles.json"
static var _data: Dictionary = {}
static var _loaded: bool = false

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if parsed is Dictionary:
		_data = parsed

## Realistic see-through glass SPRITE for a standard glass (Blender render,
## difference-matted: art work/glasses 3d/render_sprites.py) + where its cavity
## sits in the image: {w, h, base_x, base_y (cavity floor centre), cavity_h}.
const SPRITE_DIR := "res://assets/glassware/"
static var _sprite_meta: Dictionary = {}
static var _sprite_loaded: bool = false
static var _sprite_cache: Dictionary = {}

static func sprite_meta(key: String) -> Dictionary:
	if not _sprite_loaded:
		_sprite_loaded = true
		var p := SPRITE_DIR + "glass_sprites.json"
		if FileAccess.file_exists(p):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
			if parsed is Dictionary:
				_sprite_meta = parsed
	return (_sprite_meta.get(key, {}) as Dictionary)

static func sprite(key: String) -> Texture2D:
	if _sprite_cache.has(key):
		return _sprite_cache[key]
	var tex: Texture2D = null
	var p := SPRITE_DIR + key + ".png"
	if not sprite_meta(key).is_empty() and ResourceLoader.exists(p):
		tex = load(p) as Texture2D
	_sprite_cache[key] = tex
	return tex

static func has_profile(key: String) -> bool:
	_load()
	return _data.has(key)

## Real cavity height in cm (to keep glasses at their true relative size).
static func h_cm(key: String) -> float:
	_load()
	return float((_data.get(key, {}) as Dictionary).get("h_cm", 14.0))

static func foot(key: String) -> String:
	_load()
	return str((_data.get(key, {}) as Dictionary).get("foot", "flat"))

## Half-width / height ratio of the cavity at height fraction `frac` (0 base … 1 rim).
static func half_width_at(key: String, frac: float) -> float:
	_load()
	var pts: Array = (_data.get(key, {}) as Dictionary).get("pts", [])
	if pts.size() < 2:
		return 0.3
	var f: float = clampf(frac, 0.0, 1.0) * float(pts.size() - 1)
	var i: int = mini(int(f), pts.size() - 2)
	var a: float = float((pts[i] as Array)[0])
	var b: float = float((pts[i + 1] as Array)[0])
	return lerpf(a, b, f - float(i))

## Widest half-width / height ratio (for fitting the glass to the pour view).
static func max_half_width(key: String) -> float:
	_load()
	var m := 0.0
	for p in (_data.get(key, {}) as Dictionary).get("pts", []):
		m = maxf(m, float((p as Array)[0]))
	return m

## Volume fraction (of the brim volume) held below height fraction `hf` — the
## inverse of height_for_volume. Used to turn a real HEAD HEIGHT into ounces of foam.
static func volume_at_height(key: String, hf: float) -> float:
	_load()
	var vol: Array = (_data.get(key, {}) as Dictionary).get("vol", [])
	var n: int = vol.size()
	if n < 2:
		return clampf(hf, 0.0, 1.0)
	var f: float = clampf(hf, 0.0, 1.0) * float(n - 1)
	var i: int = mini(int(f), n - 2)
	return lerpf(float(vol[i]), float(vol[i + 1]), f - float(i))

## Height fraction that holds `vf` of the brim volume — so a wide bowl fills
## slowly and a narrow base fills fast, like real glass. vf > 1 extends past the rim.
static func height_for_volume(key: String, vf: float) -> float:
	_load()
	var vol: Array = (_data.get(key, {}) as Dictionary).get("vol", [])
	var n: int = vol.size()
	if n < 2:
		return vf
	if vf >= 1.0:
		return 1.0 + (vf - 1.0)
	if vf <= 0.0:
		return 0.0
	for i in range(n - 1):
		var v0: float = float(vol[i])
		var v1: float = float(vol[i + 1])
		if vf <= v1:
			var t: float = (vf - v0) / maxf(v1 - v0, 0.00001)
			return (float(i) + t) / float(n - 1)
	return 1.0
