# hop_database.gd
# Master hop list for Liquid Bliss — 54 hops, pulled directly from
# "6 ingrainces.pdf" (MASTER HOP TABLE), plus the breeding/seasonal layer.
#
# Each hop has:
#   display_name   — shown in the dropdown
#   inventory_var  — matches a var in IngredientInventory (blank if not added yet)
#   aa_min / aa_max — alpha acid range (%) for Tinseth IBU calc. We use the avg.
#   x_flavor       — position on the dank↔citrus axis (−10 to +10)
#   category       — short flavor category label
#   sub_group      — substitution group for brand fidelity logic
#
# ── Breeding/seasonal layer (added for the hop-breeding program) ──────────────
#   ideal_season   — the season this hop harvests at full potential (see SEASON_*)
#   aroma          — dry-hop / whirlpool intensity 0–100. Scales LATE additions
#                    only (boil ignores it), so a high-aroma hop (Citra 90) is a
#                    dry-hop monster while a bittering hop (Magnum 15) is not.
#   hardiness      — 0.0 delicate … 0.5 hardy. Halves the off-season STAR penalty
#                    (a hardy hop loses only 0.5★/season instead of 1★/season).
#
# These three are authored here for the 54 real "landrace" hops. Player-bred
# cultivars carry the SAME fields (heritable) so breeding can push aroma up,
# shift a hop's ideal_season, or raise hardiness.
class_name HopDatabase

# ── Season constants (mirror TimeManager.Season) ─────────────────────────────
const SEASON_WINTER : int = 0
const SEASON_SPRING : int = 1
const SEASON_SUMMER : int = 2
const SEASON_FALL   : int = 3

static func season_name(s: int) -> String:
	match s:
		SEASON_WINTER: return "Winter"
		SEASON_SPRING: return "Spring"
		SEASON_SUMMER: return "Summer"
		SEASON_FALL:   return "Fall"
		_:             return "—"

class Hop:
	var display_name: String = ""
	var inventory_var: String = ""
	var aa_min: float = 5.0
	var aa_max: float = 7.0
	var x_flavor: int = 0
	var category: String = ""
	var sub_group: String = ""
	# Breeding/seasonal layer:
	var ideal_season: int = 3      # SEASON_FALL fallback; _make always sets this
	var aroma: float = 60.0        # dry-hop intensity 0–100 (60 = neutral reference)
	var hardiness: float = 0.0     # 0.0 delicate … 0.5 hardy
	var family: String = ""        # one of FAMILIES — the heading it's listed under

	## Average alpha acid %. Used for IBU math.
	func alpha_acid_pct() -> float:
		return (aa_min + aa_max) / 2.0

	## "11–14 %" string for UI tooltips.
	func aa_range_text() -> String:
		return "%.1f–%.1f %%" % [aa_min, aa_max]

static var _hops: Array = []
static var _cur_family: String = ""

# ── Families: the headings hop lists are grouped under (in this order), A–Z
# inside each, each with its own faint row tint so the groups read at a glance.
const FAMILIES := ["Citrus / Tropical", "Noble", "English / Earthy", "Bittering", "Dank / Resin / Pine"]
const FAMILY_COLORS := {
	"Citrus / Tropical":   Color(0.95, 0.75, 0.25),
	"Noble":               Color(0.55, 0.80, 0.45),
	"English / Earthy":    Color(0.70, 0.55, 0.35),
	"Bittering":           Color(0.55, 0.65, 0.85),
	"Dank / Resin / Pine": Color(0.40, 0.70, 0.60),
}

## Marker in _build(): the hops after it belong to `family`.
static func _fam(family: String) -> Variant:
	_cur_family = family
	return null

static func family_color(family: String) -> Color:
	return FAMILY_COLORS.get(family, Color(0.6, 0.6, 0.6))

## Hops grouped for a list: [[family, [Hop, …A–Z]], …] in FAMILIES order.
## `hops` defaults to every hop; pass a filtered list to group just those.
static func grouped(hops: Array = []) -> Array:
	if hops.is_empty():
		hops = all_hops()
	var out: Array = []
	for fam in FAMILIES:
		var members: Array = hops.filter(func(h): return h.family == fam)
		members.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		if not members.is_empty():
			out.append([fam, members])
	var other: Array = hops.filter(func(h): return not (h.family in FAMILIES))   # bred cultivars etc.
	if not other.is_empty():
		other.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		out.append(["Other", other])
	return out

## Fill a hop dropdown: a heading per family (not selectable), hops A–Z under it,
## each with a family-tinted swatch. Item metadata = the Hop; item id = its index
## in `hops` (when given). Without `label` the text is the plain display name, so
## code that reads get_item_text(selected) keeps working.
static func fill_dropdown(dd: OptionButton, hops: Array = [], label: Callable = Callable()) -> void:
	dd.clear()
	var src: Array = hops if not hops.is_empty() else all_hops()
	for g in grouped(src):
		dd.add_separator("— %s —" % g[0])
		var sw := _swatch(family_color(g[0]))
		for h in g[1]:
			dd.add_icon_item(sw, label.call(h) if label.is_valid() else h.display_name, src.find(h))
			dd.set_item_metadata(dd.item_count - 1, h)
	# the first real hop, not a heading
	for i in dd.item_count:
		if not dd.is_item_separator(i):
			dd.select(i)
			break
	_tint_popup(dd.get_popup())

static var _swatches: Dictionary = {}
static func _swatch(c: Color) -> Texture2D:
	if not _swatches.has(c):
		var img := Image.create(10, 18, false, Image.FORMAT_RGBA8)
		img.fill(c)
		_swatches[c] = ImageTexture.create_from_image(img)
	return _swatches[c]

## Faint background band behind each family's rows in the open list. PopupMenu
## has no per-row colour, so a tint is drawn over the rows it already laid out.
static func _tint_popup(pm: PopupMenu) -> void:
	if pm.has_meta("hop_tint"):
		return
	pm.set_meta("hop_tint", true)
	var area: Control = null
	for c in pm.find_children("*", "Control", true, false):
		if c.get_parent() is ScrollContainer:
			area = c   # PopupMenu's item canvas (inside its own ScrollContainer)
	if area == null:
		return
	area.draw.connect(func():
		# Row heights the way PopupMenu lays them out (text or icon, + v_separation),
		# scaled to the canvas's real height so a theme difference can't drift the bands.
		var vsep := float(pm.get_theme_constant("v_separation"))
		var sep_h := pm.get_theme_font("font_separator").get_height(pm.get_theme_font_size("font_separator_size")) + vsep
		var row_h := maxf(pm.get_theme_font("font").get_height(pm.get_theme_font_size("font_size")), 18.0) + vsep
		var heights: Array = []
		var total := 0.0
		for i in pm.item_count:
			heights.append(sep_h if pm.is_item_separator(i) else row_h)
			total += heights[i]
		var k := area.size.y / total if total > 0.0 else 1.0
		var y := 0.0
		for i in pm.item_count:
			var h: float = heights[i] * k
			var meta = pm.get_item_metadata(i)
			if meta is Hop:
				area.draw_rect(Rect2(0, y, area.size.x, h), Color(family_color(meta.family), 0.12))
			y += h)

static func _make(
	display: String, inv: String,
	aa_min: float, aa_max: float,
	x_flavor: int, category: String, sub_group: String,
	ideal_season: int, aroma: float, hardiness: float
) -> Hop:
	var h = Hop.new()
	h.display_name   = display
	h.inventory_var  = inv
	h.aa_min         = aa_min
	h.aa_max         = aa_max
	h.x_flavor       = clampi(x_flavor, -10, 10)
	h.category       = category
	h.sub_group      = sub_group
	h.ideal_season   = ideal_season
	h.aroma          = aroma
	h.hardiness      = hardiness
	h.family         = _cur_family
	return h

static func _build() -> void:
	_hops = [
		# display                 inventory_var    aa_min aa_max  x   category               sub_group                     season         aroma hardy
		_fam("Citrus / Tropical"),   # every _make() below joins this family until the next _fam()
		_make("Citra",            "citra_oz",       11.0, 14.0,  10, "Citrus/Tropical",    "Citra/Mosaic/Galaxy",         SEASON_SUMMER, 90.0, 0.0),
		_make("Mosaic",           "mosaic_oz",      11.0, 13.0,   9, "Citrus/Tropical",    "Citra/Mosaic/Galaxy",         SEASON_FALL,   92.0, 0.25),
		_make("Galaxy",           "galaxy_oz",      13.0, 15.0,   9, "Citrus/Tropical",    "Citra/Mosaic/Galaxy",         SEASON_SPRING, 90.0, 0.0),
		_make("Amarillo",         "amarillo_oz",     8.0, 11.0,   7, "Citrus",             "Amarillo/Cascade/Centennial", SEASON_SPRING, 78.0, 0.25),
		_make("Cascade",          "cascade_oz",      4.0,  7.0,   6, "Citrus/Floral",      "Amarillo/Cascade/Centennial", SEASON_SUMMER, 62.0, 0.5),
		_make("Centennial",       "centennial_oz",   9.0, 12.0,   6, "Citrus",             "Amarillo/Cascade/Centennial", SEASON_FALL,   72.0, 0.25),
		_make("El Dorado",        "el_dorado_oz",   13.0, 17.0,   8, "Tropical",           "El Dorado/Azacca",            SEASON_FALL,   87.0, 0.0),
		_make("Azacca",           "azacca_oz",      13.0, 16.0,   7, "Tropical",           "El Dorado/Azacca",            SEASON_SUMMER, 74.0, 0.0),
		_make("Motueka",          "motueka_oz",      6.0,  8.0,   5, "Lime/Floral",        "Motueka/Nelson",              SEASON_SUMMER, 70.0, 0.0),
		_make("Nelson Sauvin",    "nelson_oz",      11.0, 13.0,   6, "White wine/Tropical","Motueka/Nelson",              SEASON_FALL,   90.0, 0.0),
		_make("Riwaka",           "riwaka_oz",       4.0,  6.0,   9, "Citrus/Tropical",    "Riwaka/Nelson",               SEASON_SPRING, 80.0, 0.0),
		_make("Sabro",            "sabro_oz",       12.0, 16.0,   5, "Coconut/Tropical",   "Sabro/Idaho 7",               SEASON_FALL,   85.0, 0.0),
		_make("Idaho 7",          "idaho7_oz",      11.0, 14.0,   6, "Citrus/Pineapple",   "Sabro/Idaho 7",               SEASON_SUMMER, 76.0, 0.0),
		_make("Mandarina Bavaria","mandarina_oz",    7.0, 10.0,   6, "Orange/Citrus",      "MB/Huell Melon",              SEASON_SPRING, 72.0, 0.25),
		_make("Huell Melon",      "huell_melon_oz",  6.0,  8.0,   5, "Melon/Fruit",        "MB/Huell Melon",              SEASON_SUMMER, 70.0, 0.25),
		_make("Lemon Drop",       "lemon_drop_oz",   5.0,  7.0,   7, "Lemon/Citrus",       "Lemon Drop/Cascade",          SEASON_SPRING, 70.0, 0.25),
		_make("Strata",           "strata_oz",      11.0, 13.0,   8, "Tropical/Berry",     "Strata/Mosaic",               SEASON_FALL,   88.0, 0.0),
		_make("HBC 586",          "hbc586_oz",      11.0, 13.0,   9, "Mango/Tropical",     "586/Mosaic",                  SEASON_SUMMER, 82.0, 0.0),
		_make("HBC 630",          "hbc630_oz",      10.0, 12.0,   7, "Berry/Stonefruit",   "630/Strata",                  SEASON_SPRING, 74.0, 0.0),
		_make("Vista",            "vista_oz",        9.0, 12.0,   5, "Citrus/Floral",      "Vista/Cashmere",              SEASON_SUMMER, 72.0, 0.25),
		_make("Cashmere",         "cashmere_oz",     7.0,  9.0,   6, "Citrus/Melon",       "Vista/Cashmere",              SEASON_FALL,   72.0, 0.25),
		_make("Belma",            "belma_oz",        9.0, 12.0,   6, "Strawberry",         "Belma/El Dorado",             SEASON_SPRING, 70.0, 0.25),
		_make("Idaho Gem",        "idaho_gem_oz",   12.0, 14.0,  10, "Stonefruit",         "Gem/El Dorado",               SEASON_SUMMER, 80.0, 0.0),

		_fam("Noble"),               # + Noble-adjacent (neutral / floral / herbal)
		_make("Hallertau Mittelfrüh","hallertau_oz",3.0,  5.0,   0, "Floral/Herbal",      "Noble",                       SEASON_SUMMER, 44.0, 0.5),
		_make("Tettnang",         "tettnang_oz",     3.0,  6.0,   0, "Floral/Spicy",       "Noble",                       SEASON_FALL,   44.0, 0.5),
		_make("Saaz",             "saaz_oz",         3.0,  5.0,  -1, "Herbal/Spicy",       "Noble",                       SEASON_WINTER, 42.0, 0.5),
		_make("Spalt",            "spalt_oz",        3.0,  5.0,   0, "Floral",             "Noble",                       SEASON_SUMMER, 42.0, 0.5),
		_make("Hersbrucker",      "hersbrucker_oz",  2.0,  5.0,   0, "Floral",             "Noble",                       SEASON_WINTER, 40.0, 0.5),
		_make("Liberty",          "liberty_oz",      3.0,  6.0,   0, "Floral",             "Noble-adjacent",              SEASON_SPRING, 40.0, 0.25),
		_make("Crystal",          "crystal_oz",      3.0,  5.0,   1, "Floral/Spicy",       "Crystal/Hallertau",           SEASON_FALL,   42.0, 0.25),
		_make("Mt. Hood",         "mthood_oz",       4.0,  7.0,   0, "Floral/Spicy",       "Noble-adjacent",              SEASON_SUMMER, 42.0, 0.25),
		_make("Sterling",         "sterling_oz",     6.0,  9.0,   0, "Herbal/Spicy",       "Noble-adjacent",              SEASON_SPRING, 44.0, 0.25),
		_make("Vanguard",         "vanguard_oz",     4.0,  6.0,   0, "Floral",             "Noble-adjacent",              SEASON_SUMMER, 42.0, 0.25),
		_make("Tradition",        "tradition_oz",    5.0,  7.0,  -5, "Spicy",              "Noble-adjacent",              SEASON_WINTER, 40.0, 0.5),
		_make("Ultra",            "ultra_oz",        2.0,  4.0,   0, "Floral",             "Noble-adjacent",              SEASON_SPRING, 36.0, 0.25),

		_fam("English / Earthy"),
		_make("Willamette",       "willamette_oz",   4.0,  6.0,   1, "Floral/Earthy",      "Willamette/Fuggle",           SEASON_SUMMER, 40.0, 0.5),
		_make("Fuggle",           "fuggle_oz",       3.0,  5.0,  -1, "Earthy",             "Willamette/Fuggle",           SEASON_WINTER, 38.0, 0.5),
		_make("East Kent Goldings","ekg_oz",         4.0,  6.0,   1, "Floral/Honey",       "EKG/Fuggle",                  SEASON_FALL,   40.0, 0.5),
		_make("Styrian Goldings", "styrian_oz",      4.0,  6.0,   1, "Floral",             "EKG/Fuggle",                  SEASON_SUMMER, 40.0, 0.5),

		_fam("Bittering"),           # the workhorses
		_make("Perle",            "perle_oz",        6.0,  9.0,   1, "Herbal",             "Perle/Magnum",                SEASON_SUMMER, 40.0, 0.5),
		_make("Magnum",           "magnum_oz",      10.0, 14.0,   1, "Neutral/Bittering",  "Perle/Magnum",                SEASON_WINTER, 15.0, 0.5),
		_make("Northern Brewer",  "nb_oz",           8.0, 10.0,  -2, "Mint/Wood",          "NB/Cluster",                  SEASON_SUMMER, 42.0, 0.5),
		_make("Cluster",          "cluster_oz",      5.0,  8.0,  -1, "Floral/Earthy",      "NB/Cluster",                  SEASON_WINTER, 45.0, 0.5),

		_fam("Dank / Resin / Pine"),
		_make("Simcoe",           "simcoe_oz",      12.0, 14.0,  -9, "Dank/Pine",          "Simcoe/Chinook",              SEASON_SUMMER, 76.0, 0.25),
		_make("Chinook",          "chinook_oz",     12.0, 14.0,  -8, "Pine/Spice",         "Simcoe/Chinook",              SEASON_FALL,   55.0, 0.5),
		_make("Columbus (CTZ)",   "ctz_oz",         14.0, 18.0, -10, "Dank/Resin",         "CTZ/Warrior",                 SEASON_FALL,   52.0, 0.25),
		_make("Warrior",          "warrior_oz",     14.0, 18.0,  -9, "Resin",              "CTZ/Warrior",                 SEASON_SUMMER, 20.0, 0.25),
		_make("Summit",           "summit_oz",      16.0, 19.0, -10, "Onion/Dank",         "Summit/CTZ",                  SEASON_SPRING, 50.0, 0.25),
		_make("Bravo",            "bravo_oz",       14.0, 17.0,  -6, "Resin",              "Bravo/Columbus",              SEASON_SUMMER, 22.0, 0.25),
		_make("Apollo",           "apollo_oz",      15.0, 19.0,  -9, "Dank",               "Apollo/CTZ",                  SEASON_SPRING, 18.0, 0.25),
		_make("Nugget",           "nugget_oz",      12.0, 14.0,  -5, "Herbal/Dank",        "Nugget/Chinook",              SEASON_SUMMER, 48.0, 0.5),
		_make("Comet",            "comet_oz",        8.0, 12.0,  -7, "Dank/Citrus",        "Comet/Chinook",               SEASON_WINTER, 58.0, 0.5),
		_make("Galena",           "galena_oz",      12.0, 14.0,  -5, "Earthy/Dank",        "Galena/Nugget",               SEASON_FALL,   46.0, 0.5),
		_make("Ekuanot",          "ekuanot_oz",     13.0, 15.0,  -3, "Herbal/Tropical",    "Ekuanot/Simcoe",              SEASON_SPRING, 74.0, 0.25),
	].filter(func(h): return h != null)   # drop the _fam() markers

static func all_hops() -> Array:
	if _hops.is_empty():
		_build()
	return _hops

static func get_hop_by_display(p_name: String) -> Hop:
	for h in all_hops():
		if h.display_name == p_name:
			return h
	return null

## ── Brand fidelity: how noticeable is swapping `old_hop` for `new_hop`? ──────
## 0.0 = same hop · 0.2 = a true substitute (same sub_group, or named in each
## other's sub_group — Citra↔Mosaic, Simcoe↔Chinook, the Nobles) · 0.35 = noble
## family cousins · 0.55 = same flavor neighbourhood (x_flavor within 2) ·
## 1.0 = a different hop entirely. Used by FlagshipTracker's recipe-change check.
const SUB_SAME      := 0.0
const SUB_CLOSE     := 0.2
const SUB_COUSIN    := 0.35
const SUB_NEARBY    := 0.55
const SUB_DIFFERENT := 1.0
const SUB_NEARBY_X  := 2
## sub_group shorthands that aren't substrings of the hop's display name.
const SUB_ALIASES := { "MB": "Mandarina Bavaria", "586": "HBC 586", "630": "HBC 630" }

static func substitution_cost(old_hop: String, new_hop: String) -> float:
	if old_hop == new_hop:
		return SUB_SAME
	var a = get_hop_by_display(old_hop)
	var b = get_hop_by_display(new_hop)
	if a == null or b == null:
		return SUB_DIFFERENT
	if a.sub_group == b.sub_group or _named_in_group(a.sub_group, b.display_name) \
			or _named_in_group(b.sub_group, a.display_name):
		return SUB_CLOSE
	if a.sub_group.begins_with("Noble") and b.sub_group.begins_with("Noble"):
		return SUB_COUSIN
	if absi(a.x_flavor - b.x_flavor) <= SUB_NEARBY_X:
		return SUB_NEARBY
	return SUB_DIFFERENT

static func _named_in_group(group: String, hop_name: String) -> bool:
	for token in group.split("/"):
		var t: String = SUB_ALIASES.get(token.strip_edges(), token.strip_edges())
		if t.length() >= 3 and (hop_name.contains(t) or t.contains(hop_name)):
			return true
	return false

## Returns the X-Flavor value of a hop (signed int, −10 to +10).
static func x_flavor_for(p_name: String) -> int:
	var h = get_hop_by_display(p_name)
	return 0 if h == null else clampi(h.x_flavor, -10, 10)

## Ideal harvest season for a hop (SEASON_*). Falls back to Fall if unknown.
static func ideal_season_for(p_name: String) -> int:
	var h = get_hop_by_display(p_name)
	return SEASON_FALL if h == null else h.ideal_season

## Dry-hop / whirlpool intensity 0–100 for a hop.
static func aroma_for(p_name: String) -> float:
	var h = get_hop_by_display(p_name)
	return 60.0 if h == null else h.aroma

## ── Dry-hop flavor multipliers per design doc: 2× the hot-side impact. ────────
const DRY_HOP_X_MULTIPLIER: float   = 2.0
const WHIRLPOOL_X_MULTIPLIER: float = 1.5
const BOIL_X_MULTIPLIER: float      = 1.0

## Neutral reference for the aroma scalar. A hop at AROMA_REF neither gains nor
## loses late-addition impact; above it punches harder, below it fades.
const AROMA_REF: float = 60.0

## Aroma-scale a LATE addition multiplier by the hop's oil intensity.
## Boil additions are bittering — they ignore aroma (pass is_boil = true).
## Whirlpool / dry-hop scale by aroma/AROMA_REF, so Citra (90) delivers far more
## per ounce than Chinook (55). Wire this into flavor_resolver's step multiplier.
static func aroma_scaled_multiplier(base_mult: float, hop, is_boil: bool) -> float:
	if is_boil or hop == null:
		return base_mult
	return base_mult * (hop.aroma / AROMA_REF)

## ── Seasonal grow model ──────────────────────────────────────────────────────
## Hops harvest at full potential only in their ideal_season. Grown off-season
## they take a STAR-quality cap and a YIELD hit; the cap scales with how far the
## growing season is from ideal (cyclic distance 0/1/2) and is softened by the
## hop's hardiness and the player's hop-growing skill. Winter is a lean season:
## an extra flat yield multiplier applies to ANY hop harvested in winter.

## Off-season yield multiplier by season distance (before winter lean & skill).
const OFF_SEASON_YIELD: Dictionary = { 0: 1.0, 1: 0.75, 2: 0.5 }
## Extra yield multiplier applied to anything harvested in winter (the lean season).
const WINTER_YIELD_MULT: float = 0.60
## Star penalty per step of season distance, before hardiness / skill relief.
const OFF_SEASON_STAR_PENALTY: float = 1.0
## Floor so an opposite-season hop is punished, not made worthless.
const OFF_SEASON_STAR_FLOOR: float = 2.0

## Cyclic distance between two seasons (0 = same, 1 = adjacent, 2 = opposite).
static func season_distance(ideal: int, actual: int) -> int:
	var d: int = abs(ideal - actual)
	return mini(d, 4 - d)

## Highest star rating (float, 2.0–5.0) a hop can reach when grown in `actual`
## season. hardiness (0–0.5) and skill_relief (0–1, from HopKnowledge) each
## shrink the per-step penalty; at full skill the penalty vanishes.
static func off_season_star_cap(hop, actual_season: int, skill_relief: float = 0.0) -> float:
	if hop == null:
		return 5.0
	var dist: int = season_distance(hop.ideal_season, actual_season)
	if dist == 0:
		return 5.0
	var per_step: float = OFF_SEASON_STAR_PENALTY \
		* (1.0 - clampf(hop.hardiness, 0.0, 1.0)) \
		* (1.0 - clampf(skill_relief, 0.0, 1.0))
	return maxf(OFF_SEASON_STAR_FLOOR, 5.0 - float(dist) * per_step)

## Quality-ceiling (0–100) equivalent of the star cap — clamp grow-quality to
## this so tending can never beat the season. (5★ = 100, linear below.)
static func off_season_quality_cap(hop, actual_season: int, skill_relief: float = 0.0) -> float:
	return off_season_star_cap(hop, actual_season, skill_relief) / 5.0 * 100.0

## Yield multiplier for growing `hop` in `actual` season. Combines the
## season-distance penalty (partly relieved by skill) with the flat winter lean
## (environmental — NOT relieved by skill; claw it back later with a cold gene).
static func season_yield_mult(hop, actual_season: int, skill_relief: float = 0.0) -> float:
	var mult: float = 1.0
	if hop != null:
		var dist: int = season_distance(hop.ideal_season, actual_season)
		var base: float = float(OFF_SEASON_YIELD.get(dist, 0.5))
		mult = lerpf(base, 1.0, clampf(skill_relief, 0.0, 1.0))
	if actual_season == SEASON_WINTER:
		mult *= WINTER_YIELD_MULT
	return mult

## Season display order for grouped UI lists — growing-calendar order, winter last.
const SEASON_UI_ORDER: Array = [SEASON_SPRING, SEASON_SUMMER, SEASON_FALL, SEASON_WINTER]

## All hops grouped by ideal season (in SEASON_UI_ORDER), alphabetical within each
## group. Returns [{ "season": int, "name": String, "hops": Array[Hop] }]. Shared
## by every hop-selection list (brewing / farm / breeding) so ordering is uniform.
static func hops_grouped_by_season() -> Array:
	var buckets: Dictionary = {}
	for h in all_hops():
		var s: int = h.ideal_season
		if not buckets.has(s):
			buckets[s] = []
		buckets[s].append(h)
	var out: Array = []
	for s in SEASON_UI_ORDER:
		var arr: Array = buckets.get(s, [])
		arr.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
		out.append({ "season": s, "name": season_name(s), "hops": arr })
	return out

## Season name only, for a compact inventory tag (e.g. "Best season: Summer").
static func best_season_text(p_name: String) -> String:
	var h = get_hop_by_display(p_name)
	return "—" if h == null else season_name(h.ideal_season)

## Compact one-line planting note for growing `hop` in `season` (given 0–1 skill
## relief). In its ideal season it shows a clean tag; off-season it spells out the
## star cap and yield hit so the player sees the tradeoff before paying to plant.
static func season_planting_label(hop, season: int, skill_relief: float = 0.0) -> String:
	if hop == null:
		return ""
	var ideal: String = season_name(hop.ideal_season)
	if season_distance(hop.ideal_season, season) == 0:
		return "Best: %s  (in season — up to 5★)" % ideal
	var cap: float = off_season_star_cap(hop, season, skill_relief)
	var ymult: float = season_yield_mult(hop, season, skill_relief)
	var cap_txt: String = ("%.1f" % cap).trim_suffix(".0")
	return "Best: %s  (off-season now: %s★ max, %d%% yield)" % [ideal, cap_txt, int(round(ymult * 100.0))]

## ── Biotransformation Dry Hopping ────────────────────────────────────────
## Dry hopping during active fermentation (Day 2-3 ales, Day 3-4 lagers)
## triggers biotransformation: yeast enzymes convert hop glycosides into
## more potent aromatic compounds. Better flavor per ounce, but stresses yeast.
const BIOTRANS_X_MULTIPLIER: float    = 2.5   # Flavor multiplier (vs 2.0 normal dry hop)
const BIOTRANS_EFFICIENCY: float      = 0.70  # Player needs 30% fewer hops for same flavor
## Viability penalty: scales linearly from -5% at 2.0 lb/bbl to -40% at 5.5 lb/bbl
## Higher yeast generations are more vulnerable (penalty multiplied by gen factor)
const BIOTRANS_VIAB_PENALTY_MIN: float = 0.05  # At light dry hop load (2.0 lb/bbl)
const BIOTRANS_VIAB_PENALTY_MAX: float = 0.40  # At max dry hop load (5.5 lb/bbl)
const BIOTRANS_DRY_HOP_MIN_LB_BBL: float = 2.0  # Below this, penalty stays at min
const BIOTRANS_DRY_HOP_MAX_LB_BBL: float = 5.5  # Cap — can't load more than this

## Calculate viability penalty for biotransformation dry hopping.
## Returns a float 0.05–0.40+ (the fraction to SUBTRACT from viability).
## yeast_gen: current generation in the tank (higher = more vulnerable)
static func biotrans_viability_penalty(dry_hop_lb_bbl: float, yeast_gen: int) -> float:
	var clamped_load: float = clampf(dry_hop_lb_bbl, BIOTRANS_DRY_HOP_MIN_LB_BBL, BIOTRANS_DRY_HOP_MAX_LB_BBL)
	var t: float = (clamped_load - BIOTRANS_DRY_HOP_MIN_LB_BBL) / (BIOTRANS_DRY_HOP_MAX_LB_BBL - BIOTRANS_DRY_HOP_MIN_LB_BBL)
	var base_penalty: float = lerpf(BIOTRANS_VIAB_PENALTY_MIN, BIOTRANS_VIAB_PENALTY_MAX, t)
	# Generation factor: gen 1-3 = 1.0x, gen 4-6 = 1.1-1.3x, gen 7+ = 1.4x+
	var gen_factor: float = 1.0
	if yeast_gen > 3:
		gen_factor = 1.0 + (mini(yeast_gen, 10) - 3) * 0.07  # +7% per gen past 3, cap at gen 10
	return clampf(base_penalty * gen_factor, BIOTRANS_VIAB_PENALTY_MIN, 0.50)
