# portrait_library.gd — resolves a character to a faceted portrait bust + accent color.
#
# Art contract (see docs/mc_sprite_pipeline.md):
#   Portrait PNGs live in  res://art/portraits/<slug>.png
#   Variants (MC facial hair, etc.):  res://art/portraits/<slug>_<variant>.png
#   <slug> = slugify(display_name)  →  "Taproom Ron" = "taproom_ron",
#            "Dr. Aris Thorne" = "dr_aris_thorne", the player MC = "player".
#
# Until a PNG exists, get_texture() returns null and callers draw a placeholder
# bust (accent-tinted faceted panel + initials) — so the whole dialogue system
# works before any art is delivered.
class_name PortraitLibrary

const DIR: String = "res://art/portraits/"

## Curated accent (border/name) colors for the main cast. Anyone not listed gets
## a stable earthy tint derived from their slug, so every character is consistent.
const ACCENTS: Dictionary = {
	"player":       Color("6b8f3d"),  # brewer green
	"taproom_ron":  Color("7a9a3e"),
	"taproom_liz":  Color("4f8fa6"),
	"farmer_otis":  Color("8a6d3b"),
	"brad":         Color("c07a2c"),
	"hipster_warwick": Color("9b5fb0"),
	"hipster_thuban":  Color("b04f7a"),
	"leslie":       Color("4f7a5a"),
}

## Earthy fallback palette (indexed by a hash of the slug) for anyone uncurated.
const FALLBACK_PALETTE: Array = [
	Color("6b8f3d"), Color("8a6d3b"), Color("4f7a5a"),
	Color("a5773a"), Color("5f7d8f"), Color("7d5a3c"),
]

## Turn a display name into a filesystem-safe slug: lowercase, non-alphanumeric
## runs collapse to a single underscore, edges trimmed.
static func slugify(name: String) -> String:
	var s: String = name.strip_edges().to_lower()
	var out: String = ""
	var last_us: bool = false
	for i in s.length():
		var ch: String = s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
			last_us = false
		elif not last_us and out != "":
			out += "_"
			last_us = true
	return out.rstrip("_")

## Full res:// path for a character's portrait (optionally a variant).
static func texture_path(slug: String, variant: String = "") -> String:
	if variant != "":
		return "%s%s_%s.png" % [DIR, slug, variant]
	return "%s%s.png" % [DIR, slug]

## Returns the portrait Texture2D, or null if the file isn't there yet.
## Falls back from a missing variant to the base portrait before giving up.
static func get_texture(slug: String, variant: String = "") -> Texture2D:
	var p: String = texture_path(slug, variant)
	if ResourceLoader.exists(p):
		return load(p) as Texture2D
	if variant != "":
		var base: String = texture_path(slug)
		if ResourceLoader.exists(base):
			return load(base) as Texture2D
	return null

## Accent color for name text + portrait frame. Stable per slug.
static func accent(slug: String) -> Color:
	if ACCENTS.has(slug):
		var c = ACCENTS[slug]
		if c is Color:
			return c
	var h: int = abs(slug.hash())
	return FALLBACK_PALETTE[h % FALLBACK_PALETTE.size()]

## Up to two initials for the placeholder bust ("Taproom Ron" → "TR").
static func initials(display_name: String) -> String:
	var parts: PackedStringArray = display_name.strip_edges().split(" ", false)
	if parts.is_empty():
		return "?"
	if parts.size() == 1:
		return parts[0].substr(0, 1).to_upper()
	return (parts[0].substr(0, 1) + parts[parts.size() - 1].substr(0, 1)).to_upper()

## Prettify a slug back into a display name when no explicit name is given.
static func prettify(slug: String) -> String:
	var words: PackedStringArray = slug.split("_", false)
	var out: PackedStringArray = []
	for w in words:
		out.append(w.capitalize())
	return " ".join(out)
