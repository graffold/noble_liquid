# character_appearance.gd — the player's look, as plain data.
# Held by PlayerLook (or your GameManager), written by the character creator,
# read by CharacterBuilder. Resolved through LookSource either way.
extends Resource
class_name CharacterAppearance

# --- body ---
@export var body: String        = "masc"      # "masc" | "fem" (fem uses body_fem grids, no facial hair)
@export var skin_color: Color   = Color("#e8b07f")  # overrides palette S/s (skin + shadow)

# --- head ---
@export var hairstyle: String   = "short"     # id from character_sprites.json "hair"
@export var hat: String         = "none"      # id from "hats"
@export var facial_hair: String = "stubble"   # id from "facial_hair"
@export var accessory: String   = "none"      # id from "accessories" (glasses, earring, towel, …)

@export var hair_color: Color      = Color("#6b3f22")
@export var beard_color: Color     = Color("#6b3f22")
@export var beard_matches_hair: bool = true

@export var highlight_style: String = "sheen" # none | sheen | streaks | tips
@export var highlight_auto: bool    = true    # derive from hair_color
@export var highlight_color: Color  = Color("#efe6d4")

# --- body ---
@export var outfit: String     = "apron"      # id from "outfits"
@export var shirt_color: Color = Color("#b5652c")
@export var apron_color: Color = Color("#e2d3b0")
@export var pants_color: Color = Color("#3c4552")
@export var shoe_color: Color  = Color("#4a3526")
@export var accent_color: Color = Color("#f5efe0")


func effective_beard_color() -> Color:
	return hair_color if beard_matches_hair else beard_color


func effective_highlight_color() -> Color:
	if highlight_auto:
		return lighten(hair_color, 0.42)
	return highlight_color


static func lighten(c: Color, f: float) -> Color:
	return Color(c.r + (1.0 - c.r) * f, c.g + (1.0 - c.g) * f, c.b + (1.0 - c.b) * f, 1.0)


static func darken(c: Color, f: float) -> Color:
	return Color(c.r * f, c.g * f, c.b * f, 1.0)


func to_dict() -> Dictionary:
	return {
		"body": body,
		"skin_color": skin_color.to_html(false),
		"hairstyle": hairstyle,
		"hat": hat,
		"facial_hair": facial_hair,
		"accessory": accessory,
		"hair_color": hair_color.to_html(false),
		"beard_color": beard_color.to_html(false),
		"beard_matches_hair": beard_matches_hair,
		"highlight_style": highlight_style,
		"highlight_auto": highlight_auto,
		"highlight_color": highlight_color.to_html(false),
		"outfit": outfit,
		"shirt_color": shirt_color.to_html(false),
		"apron_color": apron_color.to_html(false),
		"pants_color": pants_color.to_html(false),
		"shoe_color": shoe_color.to_html(false),
		"accent_color": accent_color.to_html(false),
	}


func from_dict(d: Dictionary) -> void:
	body        = d.get("body", body)
	skin_color  = _col(d, "skin_color", skin_color)
	hairstyle   = d.get("hairstyle", hairstyle)
	hat         = d.get("hat", hat)
	facial_hair = d.get("facial_hair", facial_hair)
	accessory   = d.get("accessory", accessory)
	beard_matches_hair = d.get("beard_matches_hair", beard_matches_hair)
	highlight_style = d.get("highlight_style", highlight_style)
	highlight_auto  = d.get("highlight_auto", highlight_auto)
	outfit      = d.get("outfit", outfit)
	hair_color      = _col(d, "hair_color", hair_color)
	beard_color     = _col(d, "beard_color", beard_color)
	highlight_color = _col(d, "highlight_color", highlight_color)
	shirt_color     = _col(d, "shirt_color", shirt_color)
	apron_color     = _col(d, "apron_color", apron_color)
	pants_color     = _col(d, "pants_color", pants_color)
	shoe_color      = _col(d, "shoe_color", shoe_color)
	accent_color    = _col(d, "accent_color", accent_color)


func _col(d: Dictionary, key: String, fallback: Color) -> Color:
	var raw = d.get(key, "")
	if typeof(raw) == TYPE_STRING and not raw.is_empty():
		return Color("#" + raw.trim_prefix("#"))
	return fallback


func duplicate_look() -> CharacterAppearance:
	var c := CharacterAppearance.new()
	c.from_dict(to_dict())
	return c
