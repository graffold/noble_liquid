# beer_brand_database.gd
# ─────────────────────────────────────────────────────────────────────────────
# The beer BRANDS a player packs onto a pallet. Each brand has a player-made LOGO
# and a BRAND COLOR, plus a beer STYLE. Cases show the logo on their sides and the
# style written on top; kegs take the brand color.
#
# For TESTING the logo is a simple symbol (★ ● ■ ▲). In the real game the player
# designs a logo in the livery editor and it arrives here as `logo_texture` (an
# imported Texture2D) — set that and it overrides the placeholder symbol. Nothing
# else in the packing/render code needs to change.
# ─────────────────────────────────────────────────────────────────────────────
class_name BeerBrandDatabase

## One beer brand the player can pack.
class Brand:
	var id           : String = ""
	var display_name : String = ""
	var style        : String = ""             # written on the top of a case
	var color        : Color  = Color.WHITE    # brand color (case body / keg tint)
	# LOGO — placeholder symbol for the test; real game sets logo_texture instead.
	var logo_symbol  : String = "●"
	var logo_color   : Color  = Color.WHITE
	var logo_texture : Texture2D = null         # player-made logo (overrides symbol)
	# The font the logo is built from (its most-prominent font). When set, case text
	# is drawn in it. Filled in from the livery/logo once that exposes its fonts.
	var logo_font    : Font = null
	# The player's can/bottle LABEL design (a LiveryDesign dict). Rasterized into
	# logo_texture and stamped on the case's logo spot.
	var logo_design  : Dictionary = {}

	func has_image() -> bool:
		return logo_texture != null

static var _brands : Array = []

static func _make(id: String, name: String, style: String, color: Color,
		symbol: String, logo_color: Color) -> Brand:
	var b = Brand.new()
	b.id = id
	b.display_name = name
	b.style = style
	b.color = color
	b.logo_symbol = symbol
	b.logo_color = logo_color
	return b

static func _build() -> void:
	if not _brands.is_empty():
		return
	_brands = [
		_make("czech_lager", "Red Star",  "Czech Lager", Color(0.50, 0.50, 0.53), "★", Color(0.85, 0.12, 0.12)),
		_make("pale_ale",    "Green Mark", "Pale Ale",    Color(0.20, 0.55, 0.25), "●", Color(1.00, 1.00, 1.00)),
		_make("ipa",         "Purple Box", "IPA",         Color(0.90, 0.80, 0.15), "■", Color(0.45, 0.20, 0.65)),
		_make("stout",       "Night Owl",  "Stout",       Color(0.13, 0.11, 0.11), "▲", Color(0.95, 0.90, 0.78)),
	]

static func all() -> Array:
	_build()
	return _brands

static func find(id: String) -> Brand:
	_build()
	for b in _brands:
		if b.id == id:
			return b
	return null

static func default_id() -> String:
	_build()
	return _brands[0].id if not _brands.is_empty() else ""
