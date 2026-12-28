# yeast_knowledge.gd — Autoload singleton. Add to Project > Autoload as "YeastKnowledge"
# ─────────────────────────────────────────────────────────────────────────────
# Tracks how well the player understands each yeast TYPE (Pacific Hoppy,
# Copper Ridge, Pub Classic, Fogbreak, Old Country, Bavarian Wheat, Abbey Gold).
#
# Knowledge grows from taking Tank Reads during fermentation. Each valid read
# (max 1 per game hour) grants XP toward that yeast type AND brand.
#
# Benefits of higher knowledge:
#   • Better yield predictions (ABV estimate accuracy on future brews)
#   • Improved fermentation outcomes (small quality bonus)
#   • Unlocks flavor notes in Tank Reads UI ("You notice fruity esters…")
#
# Knowledge is 0–100 per yeast brand, and the TYPE level is the average of
# all brands within that type that the player has used.
# ─────────────────────────────────────────────────────────────────────────────
extends Node

signal knowledge_gained(yeast_name: String, yeast_family: int, new_level: float)

# Per-brand knowledge: { "Pacific Hoppy": { "xp": 0.0, "reads": 0, "family": 0 } }
var brand_knowledge: Dictionary = {}

# XP thresholds — knowledge level 0-100 based on accumulated XP
const XP_PER_READ: float = 2.5          # Base XP per tank read
const XP_BONUS_ACTIVE_FERM: float = 1.5 # Bonus XP if read during active fermentation (days 1-5)
const XP_BONUS_LATE_FERM: float = 0.5   # Bonus XP for reads during conditioning/d-rest
const MAX_KNOWLEDGE: float = 100.0
const XP_TO_MAX: float = 250.0          # Total XP needed to reach level 100

# ─── Knowledge milestones (what the player unlocks) ─────────────────────────
# Level 10: Basic — "You're starting to recognise this yeast's behavior"
# Level 25: Familiar — Gravity predictions within ±0.005 (tighter estimate)
# Level 50: Experienced — ABV predictions within ±0.2%, see fermentation notes
# Level 75: Expert — +2 quality bonus on beers using this yeast
# Level 100: Master — +5 quality bonus, flavor notes visible, yield bonus


## Record a tank read for knowledge purposes. Called by FermentorInteraction
## when the player takes a read. Returns the XP gained this read.
func record_read(yeast_name: String, yeast_family: int, fermentation_hour: int, days_to_final: int) -> float:
	if yeast_name == "":
		return 0.0

	# Initialize brand entry if new
	if not brand_knowledge.has(yeast_name):
		brand_knowledge[yeast_name] = {
			"xp": 0.0,
			"reads": 0,
			"family": yeast_family,
		}

	var entry: Dictionary = brand_knowledge[yeast_name]
	var old_level: float = _xp_to_level(entry["xp"])

	# Calculate XP for this read
	var xp_earned: float = XP_PER_READ
	var ferm_day: float = fermentation_hour / 24.0
	var peak_day: float = days_to_final * 0.5  # Most active fermentation

	if ferm_day <= peak_day:
		# Active fermentation — most to learn here
		xp_earned += XP_BONUS_ACTIVE_FERM
	else:
		# Later stages still teach you something
		xp_earned += XP_BONUS_LATE_FERM

	# Diminishing returns after many reads on the same brand
	var read_count: int = entry["reads"]
	if read_count > 50:
		xp_earned *= 0.5
	elif read_count > 100:
		xp_earned *= 0.25

	entry["xp"] = minf(entry["xp"] + xp_earned, XP_TO_MAX)
	entry["reads"] += 1

	var new_level: float = _xp_to_level(entry["xp"])
	if int(new_level) > int(old_level):
		knowledge_gained.emit(yeast_name, yeast_family, new_level)
		print("[YeastKnowledge] %s leveled up to %.0f!" % [yeast_name, new_level])

	return xp_earned


## Get knowledge level (0-100) for a specific yeast brand.
func get_brand_level(yeast_name: String) -> float:
	if not brand_knowledge.has(yeast_name):
		return 0.0
	return _xp_to_level(brand_knowledge[yeast_name]["xp"])


## Get total reads for a specific yeast brand.
func get_brand_reads(yeast_name: String) -> int:
	if not brand_knowledge.has(yeast_name):
		return 0
	return brand_knowledge[yeast_name]["reads"]


## Get average knowledge level for a yeast TYPE (family).
## This is the average of all brands within that family that the player has used.
func get_type_level(yeast_family: int) -> float:
	var total: float = 0.0
	var count: int = 0
	for key in brand_knowledge:
		if brand_knowledge[key]["family"] == yeast_family:
			total += _xp_to_level(brand_knowledge[key]["xp"])
			count += 1
	if count == 0:
		return 0.0
	return total / float(count)


## Get the quality bonus this yeast brand gives based on player knowledge.
## Used by beer_quality_calculator to reward experienced brewers.
func get_quality_bonus(yeast_name: String) -> float:
	var level: float = get_brand_level(yeast_name)
	if level >= 100.0:
		return 5.0
	elif level >= 75.0:
		return 2.0
	elif level >= 50.0:
		return 1.0
	return 0.0


## Get the yield improvement multiplier (1.0 = no change, up to 1.05 = 5% better).
## Higher knowledge means the player can coax more out of this yeast strain.
func get_yield_bonus(yeast_name: String) -> float:
	var level: float = get_brand_level(yeast_name)
	# Linear 0-5% bonus from level 0 to 100
	return 1.0 + (level / 100.0) * 0.05


## Get a human-readable knowledge tier label.
func get_knowledge_label(yeast_name: String) -> String:
	var level: float = get_brand_level(yeast_name)
	if level >= 100.0:
		return "Master"
	elif level >= 75.0:
		return "Expert"
	elif level >= 50.0:
		return "Experienced"
	elif level >= 25.0:
		return "Familiar"
	elif level >= 10.0:
		return "Basic"
	elif level > 0.0:
		return "Novice"
	return "Unknown"


## Returns true if the player has enough general brewing experience to
## understand hop yield loss. Unlocks once any yeast brand hits level 25+.
func has_yield_knowledge() -> bool:
	for key in brand_knowledge:
		if _xp_to_level(brand_knowledge[key]["xp"]) >= 25.0:
			return true
	return false


## Get a flavor note string if the player knows this yeast well enough.
## Returns "" if knowledge is too low to notice flavors.
func get_flavor_note(yeast_name: String, yeast_family: int) -> String:
	var level: float = get_brand_level(yeast_name)
	if level < 50.0:
		return ""
	# Family-specific flavor descriptions unlocked at level 50+
	match yeast_family:
		0:  # PACIFIC_HOP — clean/hoppy American
			if level >= 75.0:
				return "Clean, neutral profile. Lets the hops shine — citrus and tropical notes pop."
			return "Clean fermentation character. Minimal esters."
		1:  # COPPER_RIDGE — dark/malty American
			if level >= 75.0:
				return "Clean but supportive. Brings out roast, chocolate, and caramel malt character."
			return "Clean fermentation with moderate body. Malt-forward support."
		2:  # PUB_CLASSIC — English ale
			if level >= 75.0:
				return "Rich fruity esters with a hint of warm bread. Slight residual sweetness."
			return "Fruity esters present. Fuller mouthfeel."
		3:  # FOGBREAK — hazy/NEIPA
			if level >= 75.0:
				return "Low flocculation keeps the haze. Soft, pillowy body with tropical fruit esters."
			return "Stays hazy in suspension. Juicy, soft character."
		4:  # OLD_COUNTRY — German/Czech/American lager
			if level >= 75.0:
				return "Crisp, clean lager character. Very neutral — lets malt and noble hops define the beer."
			return "Clean lager profile. Minimal esters when fermented cold."
		5:  # BAVARIAN_WHEAT — German wheat ale
			if level >= 75.0:
				return "Banana and clove phenolics. Warm fermentation pushes banana, cool pushes clove."
			return "Noticeable phenolics. Traditional Bavarian wheat character."
		6:  # ABBEY_GOLD — Belgian ale
			if level >= 75.0:
				return "Complex spicy phenolics, peppery notes, stone fruit esters."
			return "Spicy, complex character. Distinct Belgian funk."
		7:  # TURBO — sugar washes and strong beers
			if level >= 75.0:
				return "Bone dry and perfectly clean: no esters, however strong or warm. It brings its own nutrient, so it can live on plain sugar."
			return "Very clean and very dry. Adds alcohol, not flavor."
	return ""


# ─── Internal ───────────────────────────────────────────────────────────────

## Convert raw XP to a 0-100 knowledge level.
## Uses a sqrt curve so early reads feel impactful.
func _xp_to_level(xp: float) -> float:
	if xp <= 0.0:
		return 0.0
	# sqrt curve: level = 100 * sqrt(xp / XP_TO_MAX)
	return minf(100.0 * sqrt(xp / XP_TO_MAX), 100.0)


# ─── Save / Load ────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"brand_knowledge": brand_knowledge.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	brand_knowledge = data.get("brand_knowledge", {})
	print("[YeastKnowledge] Loaded knowledge for %d yeast brands" % brand_knowledge.size())
