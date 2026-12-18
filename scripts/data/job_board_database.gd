# job_board_database.gd
# JOB TITLES and the places you can post them.
#
# ── Titles narrow the roll, they don't improve it ────────────────────────────
# "Brewery Help" pulls a wide spread across every track and tier. "Cellar Tech"
# pulls people whose talent PEAKS in the cellar and whose pace and method suit
# those stations. Same quality distribution — far less noise. A specific
# posting is how you stop interviewing Hosts for the cave.
#
# ── Sites differ on four axes ────────────────────────────────────────────────
# reach (pool size), cost, tier skew, and lead time. The recruiter's product
# isn't better people — it's PRE-VERIFIED EXPERIENCE CLAIMS, which is the one
# thing you otherwise have to burn an L3 slot to check.
class_name JobBoardDatabase

class Title:
	var id: String = ""
	var display_name: String = ""
	## Talent tracks this posting biases candidate peaks toward. Empty = wide.
	var tracks: Array = []
	## Archetypes this work attracts. Empty = anyone.
	var archetypes: Array = []
	var seniority: int = 0     # 0 = any, 1 = experienced, 2 = senior only
	var blurb: String = ""

class Site:
	var id: String = ""
	var display_name: String = ""
	var cost: float = 0.0
	var pool_min: int = 2
	var pool_max: int = 3
	var lead_days: int = 1
	## Tier weighting — which kind of person reads this board.
	var tier_bias: Array = []
	## True only for the recruiter: experience claims arrive already checked.
	var verifies_claims: bool = false
	var blurb: String = ""

static var _titles: Array = []
static var _sites: Array = []


static func _t(p_id: String, name: String, tracks: Array, archetypes: Array,
		seniority: int, blurb: String) -> Title:
	var t = Title.new()
	t.id = p_id; t.display_name = name; t.tracks = tracks
	t.archetypes = archetypes; t.seniority = seniority; t.blurb = blurb
	return t


static func _s(p_id: String, name: String, cost: float, pmin: int, pmax: int,
		lead: int, tier_bias: Array, verifies: bool, blurb: String) -> Site:
	var s = Site.new()
	s.id = p_id; s.display_name = name; s.cost = cost
	s.pool_min = pmin; s.pool_max = pmax; s.lead_days = lead
	s.tier_bias = tier_bias; s.verifies_claims = verifies; s.blurb = blurb
	return s


static func _build() -> void:
	_titles = [
		_t("brewery_help", "Brewery Help", [], [], 0,
			"Anyone and everyone. You'll meet a lot of people and most of them won't fit."),
		_t("cellar_tech", "Cellar Tech", ["cellar"],
			[Employee.Archetype.TECHNICIAN, Employee.Archetype.GRINDER,
			 Employee.Archetype.HERMIT, Employee.Archetype.OLD_HAND], 1,
			"Patient, exacting work. Attracts people who like being left alone with a tank."),
		_t("brewer", "Brewer", ["brewing"],
			[Employee.Archetype.CLIMBER, Employee.Archetype.PRODIGY,
			 Employee.Archetype.FIREFIGHTER, Employee.Archetype.OLD_HAND], 1,
			"Brew day is a clock. Attracts people who want to run it."),
		_t("packaging_op", "Packaging Operator", ["packaging"],
			[Employee.Archetype.GRINDER, Employee.Archetype.TECHNICIAN,
			 Employee.Archetype.HOST], 0,
			"Repetitive and unforgiving. The right person doesn't mind that."),
		_t("farmhand", "Farmhand", ["farm"],
			[Employee.Archetype.GRINDER, Employee.Archetype.HERMIT,
			 Employee.Archetype.OLD_HAND], 0,
			"Outdoor work on the season's clock, not yours."),
		_t("bartender", "Bartender", ["front"],
			[Employee.Archetype.HOST, Employee.Archetype.FIREFIGHTER,
			 Employee.Archetype.CLIMBER], 0,
			"Front of house. Attracts people who get their energy from a full room."),
		_t("maintenance", "Maintenance & Fabrication", ["trades"],
			[Employee.Archetype.HERMIT, Employee.Archetype.TECHNICIAN,
			 Employee.Archetype.GRINDER], 0,
			"Fixing, building, and going where nobody else wants to."),
		_t("cellar_lead", "Cellar Lead", ["cellar"],
			[Employee.Archetype.OLD_HAND, Employee.Archetype.TECHNICIAN,
			 Employee.Archetype.CLIMBER], 2,
			"Senior. Expensive. Will expect to actually run the cellar."),
		_t("head_brewer", "Head Brewer", ["brewing", "cellar"],
			[Employee.Archetype.OLD_HAND, Employee.Archetype.CLIMBER], 2,
			"The top of the ladder. They will have opinions about your recipes."),
	]

	_sites = [
		_s("notice_board", "Notice Board & Word of Mouth", 0.0, 2, 3, 1,
			[Employee.Tier.CASUAL, Employee.Tier.CASUAL, Employee.Tier.APPRENTICE], false,
			"Free, fast, and local. Mostly people looking for a few days' work."),
		_s("trade_board", "Trade Job Board", 60.0, 4, 6, 3,
			[Employee.Tier.APPRENTICE, Employee.Tier.JOURNEYMAN,
			 Employee.Tier.JOURNEYMAN, Employee.Tier.SPECIALIST], false,
			"Where people who actually want this career look."),
		_s("guild", "Brewers' Guild Listing", 220.0, 3, 5, 5,
			[Employee.Tier.JOURNEYMAN, Employee.Tier.SPECIALIST,
			 Employee.Tier.SPECIALIST, Employee.Tier.VETERAN], false,
			"Smaller pool, far more experience. They know what they're worth."),
		_s("recruiter", "Recruiter", 700.0, 2, 3, 7,
			[Employee.Tier.JOURNEYMAN, Employee.Tier.SPECIALIST, Employee.Tier.VETERAN], true,
			"Expensive and slow — but they check the CVs so you don't have to."),
	]


static func all_titles() -> Array:
	if _titles.is_empty():
		_build()
	return _titles


static func all_sites() -> Array:
	if _sites.is_empty():
		_build()
	return _sites


static func get_title(title_id: String) -> Title:
	for t in all_titles():
		if t.id == title_id:
			return t
	return null


static func get_site(site_id: String) -> Site:
	for s in all_sites():
		if s.id == site_id:
			return s
	return null


## Tiers a title will accept — a "Head Brewer" ad doesn't draw casuals.
static func tiers_for_seniority(seniority: int) -> Array:
	match seniority:
		1: return [Employee.Tier.APPRENTICE, Employee.Tier.JOURNEYMAN,
				   Employee.Tier.SPECIALIST, Employee.Tier.VETERAN]
		2: return [Employee.Tier.SPECIALIST, Employee.Tier.VETERAN]
	return [Employee.Tier.CASUAL, Employee.Tier.APPRENTICE,
			Employee.Tier.JOURNEYMAN, Employee.Tier.SPECIALIST, Employee.Tier.VETERAN]
