# livery_font_library.gd
# Font choices for label / logo text.
#
# Each non-default key resolves to a SystemFont that pulls the named family from
# the OS (with the listed fallbacks), so we get distinct looks — Comic Sans,
# Papyrus, Impact, etc. — without shipping any font files. "sans" is the engine's
# built-in fallback font. If a named family isn't installed, SystemFont quietly
# falls back to the system default, so nothing ever breaks.
class_name LiveryFontLibrary
extends RefCounted

# key → [display name, [candidate OS family names]]
const FONTS := {
	"sans":    ["Sans (default)", []],
	"serif":   ["Serif", ["Georgia", "Times New Roman", "Times"]],
	"comic":   ["Comic", ["Comic Sans MS", "Comic Neue"]],
	"papyrus": ["Papyrus", ["Papyrus"]],
	"impact":  ["Impact", ["Impact", "Anton", "Haettenschweiler"]],
	"mono":    ["Mono", ["Courier New", "Consolas", "Courier"]],
	"script":  ["Script", ["Brush Script MT", "Segoe Script", "Comic Sans MS"]],
	"slab":    ["Slab", ["Rockwell", "Roboto Slab", "Georgia"]],
}

static var _cache: Dictionary = {}

static func keys() -> Array:
	return FONTS.keys()

static func display_name(key: String) -> String:
	if FONTS.has(key):
		return str(FONTS[key][0])
	return key.capitalize()

static func get_font(key: String) -> Font:
	if key == "sans" or not FONTS.has(key):
		return ThemeDB.fallback_font
	if _cache.has(key):
		return _cache[key]
	var families: Array = FONTS[key][1]
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(families)
	# Keep a usable glyph even if every named family is missing.
	sf.allow_system_fallback = true
	_cache[key] = sf
	return sf

static var _bold_cache: Dictionary = {}

## The font for `key`, made heavier by `bold` (0 = as-is, 1 ≈ bold, 2 = very heavy):
## a FontVariation with synthetic emboldening, so every family — even ones with no
## bold face installed — gets a Weight slider (user 12-13).
static func get_font_weighted(key: String, bold: float) -> Font:
	var base := get_font(key)
	var b: float = snappedf(clampf(bold, 0.0, 2.0), 0.05)
	if b <= 0.0:
		return base
	var ck := "%s|%.2f" % [key, b]
	if _bold_cache.has(ck):
		return _bold_cache[ck]
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_embolden = b * 0.9
	_bold_cache[ck] = fv
	return fv
