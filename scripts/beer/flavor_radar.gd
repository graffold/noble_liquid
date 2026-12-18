# flavor_radar.gd
# ─────────────────────────────────────────────────────────────────────────────
# The presentation layer for a beer's flavor: turns a FlavorProfile (a flat
# note → intensity map) into the SPIDER CHART the player sees — nine spokes
# plus two mouthfeel meters.
#
#   spokes (0–10):  bitter · hop_aroma · fruity · spice · tart · roast · malt ·
#                   sweet · body
#   meters (0–100): bitter_sweet (0 bitter … 100 sweet)
#                   dry_full     (0 dry    … 100 full body)
#
# Six of the spokes are read straight from the note map (each note is bucketed
# to the one spoke it best represents). The three STRUCTURAL spokes — bitter,
# sweet, body — need more than flavor notes, so they also take the recipe's
# IBU and body score (mash-temp driven). Pass those when you have them
# (from_recipe does); from_profile alone still gives a usable chart.
#
# This is the single source both the UI and any future scoring should read, so
# the chart and the math never disagree.
class_name FlavorRadar

## The spokes, in the clockwise order the chart draws them.
const SPOKE_ORDER := ["bitter", "hop_aroma", "fruity", "spice", "tart", "roast", "malt", "sweet", "body"]
const SPOKE_LABEL := {
	"bitter": "Bitter", "hop_aroma": "Hop aroma", "fruity": "Fruity", "spice": "Spice",
	"tart": "Tart", "roast": "Roast", "malt": "Malt", "sweet": "Sweet", "body": "Body",
}

## Every flavor note routes to exactly one spoke — the one it reads as on the
## palate. Notes not listed (e.g. crisp) contribute to no spoke directly.
const BUCKET := {
	# hop-derived aroma (citrus/resinous/floral hop character)
	"citrus": "hop_aroma", "tropical": "hop_aroma", "mango": "hop_aroma", "orange": "hop_aroma",
	"lemon": "hop_aroma", "lime": "hop_aroma", "pineapple": "hop_aroma", "melon": "hop_aroma",
	"coconut": "hop_aroma", "floral": "hop_aroma", "white_wine": "hop_aroma", "pine": "hop_aroma",
	"resin": "hop_aroma", "dank": "hop_aroma", "earthy": "hop_aroma", "wood": "hop_aroma", "neutral": "hop_aroma",
	# esters / soft & dark fruit (mostly yeast-driven)
	"berry": "fruity", "stonefruit": "fruity", "strawberry": "fruity", "fruit": "fruity", "banana": "fruity",
	"dark_fruit": "fruity", "raisin": "fruity", "funky_peach": "fruity", "marzipan": "fruity", "red_wine": "fruity",
	# phenols / spice / funk
	"spicy": "spice", "clove": "spice", "herbal": "spice", "mint": "spice", "onion": "spice",
	"barnyard": "spice", "moss": "spice", "wet_hay": "spice", "leather": "spice", "blue_cheese": "spice", "smoked_clove": "spice",
	# acidity / sour
	"tart": "tart", "green_apple": "tart", "yogurt": "tart", "white_grape": "tart", "mineral": "tart",
	"saline": "tart", "vinegar": "tart",
	# roast / dark
	"roast": "roast", "coffee": "roast", "chocolate": "roast", "burnt_sugar": "roast",
	# malt (bread / caramel / nut)
	"caramel": "malt", "honey": "malt", "toffee": "malt", "biscuit": "malt", "nutty": "malt",
	"toast": "malt", "malty": "malt", "corn": "malt",
	# body (creamy/oats read as mouthfeel, not a flavor)
	"creamy": "body",
}

## Notes that also read as residual sweetness — added to the Sweet spoke on top
## of the mash-temp body score.
const SWEET_NOTES := ["caramel", "honey", "toffee", "marzipan", "corn"]

# ── Tunables (rough calibration — revisit after a playtest) ──────────────────
const SPOKE_GAIN   := 4.0    # note-intensity sum → 0–10 for note-driven spokes
const IBU_FULL     := 70.0   # IBU that reads as a full Bitter of 10
const ROAST_BITTER := 0.30   # share of the Roast spoke that also reads bitter
const SWEET_NOTE_GAIN := 2.5 # sweet-malt note intensity → Sweet spoke
const SWEET_STRUCT := 8.0    # body_score (0–1) → up to this on Sweet
const BODY_STRUCT  := 9.0    # body_score (0–1) → up to this on Body

## The finished chart data for one beer.
class RadarData:
	extends RefCounted
	var spokes: Dictionary = {}      # spoke key → 0–10
	var bitter_sweet: float = 50.0   # 0 = bitter … 100 = sweet
	var dry_full: float = 30.0       # 0 = dry … 100 = full body

	func spoke(key: String) -> float:
		return float(spokes.get(key, 0.0))

## Convenience: resolve a recipe and pull its IBU / body score in one call.
static func from_recipe(recipe: BeerRecipe) -> RadarData:
	if recipe == null:
		return RadarData.new()
	var profile := FlavorResolver.resolve(recipe)
	return from_profile(profile, recipe.estimated_ibu(), recipe.get_body_score())

## Build the chart from a profile. ibu and body_score are optional structural
## inputs; pass < 0 when unknown (e.g. a mid-fermentation taste preview).
static func from_profile(profile: FlavorProfile, ibu: float = -1.0, body_score: float = -1.0) -> RadarData:
	var d := RadarData.new()
	for k in SPOKE_ORDER:
		d.spokes[k] = 0.0
	if profile == null:
		return d

	# 1. Note-driven spokes — sum each note into its bucket, then scale to 0–10.
	var sums: Dictionary = {}
	for note_key in profile.intensities.keys():
		var spoke_key: String = BUCKET.get(note_key, "")
		if spoke_key == "":
			continue
		sums[spoke_key] = float(sums.get(spoke_key, 0.0)) + float(profile.intensities[note_key])
	for spoke_key in sums.keys():
		d.spokes[spoke_key] = clampf(float(sums[spoke_key]) * SPOKE_GAIN, 0.0, 10.0)

	# 2. Structural spokes.
	# Bitter — IBU, plus a share of any roast character (roast reads bitter).
	var bitter: float = 0.0
	if ibu >= 0.0:
		bitter = ibu / IBU_FULL * 10.0
	bitter += d.spoke("roast") * ROAST_BITTER
	d.spokes["bitter"] = clampf(bitter, 0.0, 10.0)

	# Sweet — mash-temp residual plus sweet-malt notes.
	var sweet: float = 0.0
	for nk in SWEET_NOTES:
		sweet += float(profile.intensities.get(nk, 0.0)) * SWEET_NOTE_GAIN
	if body_score >= 0.0:
		sweet += body_score * SWEET_STRUCT
	d.spokes["sweet"] = clampf(sweet, 0.0, 10.0)

	# Body — mash-temp body score plus creamy/oats (already in the body bucket).
	var body: float = d.spoke("body")
	if body_score >= 0.0:
		body += body_score * BODY_STRUCT
	d.spokes["body"] = clampf(body, 0.0, 10.0)

	# 3. Mouthfeel meters, derived from the finished spokes.
	d.bitter_sweet = clampf(50.0 + (d.spoke("sweet") - d.spoke("bitter")) * 6.0, 0.0, 100.0)
	d.dry_full = clampf(d.spoke("body") * 10.0, 0.0, 100.0)
	return d
