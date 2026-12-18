# station_database.gd
# Every WORK STATION in the brewery — the unit a team owns and an employee is
# assigned to. This is the bridge between the staff system and the real game:
# a station points at the skill it exercises, and carries the two weights that
# make a wrong LEAD hurt.
#
#   rigor_weight — the IDEAL Rigor for whoever leads here, as 0..1.
#                  High (0.95 canning) = wants an exacting lead; a sloppy one
#                  produces defects. Low (0.20 sour) = wants an improviser; an
#                  exacting lead FIGHTS the variance the work needs.
#   drive_weight — the IDEAL Drive for whoever leads here, as 0..1.
#                  High (0.90 knockout) = wants a Type A; a slow lead misses
#                  the clock. Low (0.10 tank reads) = wants a Type B; a fast
#                  lead transfers early and you get diacetyl.
#
# Lead fit is 1 − (mean |lead.rigor − ideal| × 0.55 + mean |lead.drive − ideal|
# × 0.45), so a badly matched lead degrades every station the team owns.
#
# The lead-fit penalty is computed against these, so the failure modes are DATA,
# not special cases. See StaffRoster._lead_fit().
class_name StationDatabase

class Station:
	var id: String = ""
	var display_name: String = ""
	var team_kind: int = 0           # Team.Kind
	var primary_skill: String = ""   # LearningSystem skill id
	var rigor_weight: float = 0.5    # 0..1 — ideal lead Rigor, and how much it counts
	var drive_weight: float = 0.5    # 0..1 — ideal lead Drive, and how much it counts
	var solo: bool = false           # lone work; high-sociability staff suffer here
	var tier_required: int = 0       # min brewery scale before this station exists

static var _stations: Array = []

static func _make(p_id: String, p_name: String, kind: int, skill: String,
		rigor: float, drive: float, solo: bool = false) -> Station:
	var s = Station.new()
	s.id            = p_id
	s.display_name  = p_name
	s.team_kind     = kind
	s.primary_skill = skill
	s.rigor_weight  = rigor
	s.drive_weight  = drive
	s.solo          = solo
	return s


static func _build() -> void:
	# Team.Kind values are referenced numerically here to avoid a circular
	# class_name dependency (Team pulls StationDatabase for its station list).
	#   0 BREWING  1 CELLAR  2 FILTER  3 PACKAGING
	#   4 FARM     5 FRONT_OF_HOUSE    6 FACILITIES
	_stations = [
		# ── Brewing ──────────────────────────────────────────────────────────
		_make("weigh_grain",   "Grain Weigh-Out",   0, "mash_chemistry",   0.90, 0.40),
		_make("weigh_hops",    "Hop Weigh-Out",     0, "hop_utilization",  0.90, 0.40),
		_make("mill",          "Mill",              0, "mash_chemistry",   0.70, 0.50),
		_make("mash_in",       "Mash In",           0, "mash_chemistry",   0.80, 0.70),
		_make("lauter",        "Lautering",         0, "lautering",        0.75, 0.35),
		_make("boil",          "Boil & Hop Adds",   0, "hop_utilization",  0.70, 0.80),
		_make("whirlpool",     "Whirlpool",         0, "hop_utilization",  0.60, 0.85),
		_make("knockout",      "Knockout",          0, "heat_exchange",    0.70, 0.90),
		_make("grain_out",     "Grain Out",         0, "sanitation",       0.35, 0.60),
		_make("waste_out",     "Waste Out",         0, "sanitation",       0.30, 0.50),

		# ── Cellar ───────────────────────────────────────────────────────────
		# drive_weight 0.10: a Type A lead here transfers early and you get
		# diacetyl. This single number IS that failure mode.
		_make("tank_reads",    "Tank Reads",        1, "fermentation",     0.90, 0.10),
		_make("temp_control",  "Temperature Curves",1, "fermentation",     0.85, 0.15),
		_make("dry_hop",       "Dry Hopping",       1, "hop_utilization",  0.60, 0.55),
		_make("yeast_harvest", "Yeast Harvest",     1, "yeast_handling",   0.90, 0.30),
		_make("bbt_transfer",  "BBT Transfers",     1, "fermentation",     0.75, 0.25),
		_make("vessel_cip",    "Vessel CIP",        1, "sanitation",       0.95, 0.40),
		# rigor_weight 0.20: the sour program NEEDS variance. A Technician lead
		# fights it and the beer gets worse.
		_make("sour_program",  "Sour & Foeder",     1, "wild_fermentation",0.20, 0.10),

		# ── Filter (starts life as a Cellar sub-crew; splits out) ─────────────
		_make("de_filter",     "DE Filter",         2, "filtration",       0.85, 0.45),
		_make("cross_flow",    "Cross-Flow",        2, "filtration",       0.90, 0.40),
		_make("centrifuge",    "Centrifuge",        2, "filtration",       0.80, 0.55),
		_make("filter_cip",    "Filter CIP",        2, "sanitation",       0.95, 0.40),

		# ── Packaging ────────────────────────────────────────────────────────
		_make("canning_line",  "Canning Line",      3, "packaging_do",     0.95, 0.80),
		_make("bottling",      "Bottling",          3, "packaging_do",     0.95, 0.75),
		_make("kegging",       "Kegging",           3, "kegging",          0.85, 0.70),
		_make("pallets",       "Pallets & Forklift",3, "kegging",          0.60, 0.75),

		# ── Farm ─────────────────────────────────────────────────────────────
		_make("plots",         "Field Work",        4, "agronomy",         0.50, 0.30),
		_make("watering",      "Irrigation",        4, "water_management", 0.60, 0.25),
		_make("harvest",       "Harvest",           4, "agronomy",         0.55, 0.80),
		_make("nursery",       "Hop Nursery",       4, "plant_breeding",   0.30, 0.15),
		_make("malt_house",    "Malt House",        4, "malting",          0.90, 0.25),
		_make("pelletizer",    "Pelletizer",        4, "hop_growing",      0.80, 0.45),
		_make("silo_yard",     "Silo Yard",         4, "malting",          0.70, 0.40),

		# ── Front of House ───────────────────────────────────────────────────
		_make("taps",          "Taps & Pouring",    5, "draft_service",    0.70, 0.85),
		_make("service",       "Table Service",     5, "draft_service",    0.55, 0.90),
		_make("glassware",     "Glassware",         5, "draft_service",    0.75, 0.60),
		_make("dishwasher",    "Dishwashing",       5, "sanitation",       0.50, 0.55),

		# ── Facilities ───────────────────────────────────────────────────────
		_make("floor_clean",   "Floor & Messes",    6, "sanitation",       0.55, 0.50),
		_make("parts_fab",     "Parts Fabrication", 6, "metalworking",     0.85, 0.30, true),
		_make("wood_shop",     "Wood Shop",         6, "woodworking",      0.80, 0.30, true),
		_make("glass_shop",    "Glass Blowing",     6, "glassblowing",     0.75, 0.40, true),
		_make("cave_dig",      "Cave Digging",      6, "mining",           0.60, 0.30, true),
		_make("forage",        "Foraging",          6, "foraging",         0.35, 0.25, true),
	]


static func all_stations() -> Array:
	if _stations.is_empty():
		_build()
	return _stations


static func get_station(station_id: String) -> Station:
	for s in all_stations():
		if s.id == station_id:
			return s
	return null


static func stations_for_kind(kind: int) -> Array:
	var out := []
	for s in all_stations():
		if s.team_kind == kind:
			out.append(s)
	return out


static func display_name_for(station_id: String) -> String:
	var s = get_station(station_id)
	return s.display_name if s else station_id


## The skill a station exercises — what an employee working here practises,
## and what their competence AT this station is read from.
static func skill_for(station_id: String) -> String:
	var s = get_station(station_id)
	return s.primary_skill if s else ""
