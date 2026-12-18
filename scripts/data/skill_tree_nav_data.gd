# skill_tree_nav_data.gd — hand-authored navigation hierarchy for the Skill
# Trees screens. This is what turns 26 loose player trees (and 11 loose job
# trees) into a "pick a department, then an area" map instead of one giant
# messy grid.
#
# Loaded by preload() path rather than by class_name, same reason as the
# other new UI scripts in this feature — see skill_tree_canvas.gd's header.
#
# Every value inside PLAYER_NAV / JOB_NAV is either:
#   - a Dictionary  -> a sub-group: clicking it drills one level deeper
#   - a String      -> a leaf: the key of one tree in SkillTreeDatabase,
#                      clicking it opens that tree's actual skill-node canvas
#
# A group with exactly one entry is auto-skipped by the screen (e.g. Job
# Nav's "Farming" only has one job, so clicking "Farming" goes straight to
# it instead of showing a pointless one-button menu).
extends RefCounted

const PLAYER_NAV := {
	"Brewery": {
		"Brewhouse": {
			"Milling": "BrewMilling",
			"Mash": "BrewMash",
			"Lautering": "BrewLautering",
			"Boil": "BrewBoil",
			"Whirlpool": "BrewWhirlpool",
			"Knockout": "BrewKnockout",
		},
		"Cellar": {
			"CIP": "CellarCIP",
			"Transfers": "CellarTransfers",
			"Dry Hop": "CellarDryHop",
			"Filtration": "CellarFiltration",
			"Carbonation": "CellarCarbonation",
		},
		"Packaging": {
			"Bottles": "PackagingBottles",
			"Cans": "PackagingCans",
			"Kegs": "PackagingKegs",
		},
	},
	"Farming": {
		"Barley": "FarmingBarley",
		"Hops": "FarmingHops",
	},
	"Crafting": {
		"Woodworking": "Main",
		"Metalworking": "Metalworking",
		"Glassblowing": "Glassblowing",
		"Construction": "Construction",
	},
	"Taproom": {
		"Production": "TaproomProduction",
		"Hospitality": "TaproomHospitality",
		"Events": "TaproomEvents",
	},
	"Office": {
		"Social Media": "SocialMedia",
		"Bookkeeping": "BusinessBookkeeping",
		"Purchasing": "BusinessPurchasing",
		"Sensory": "BusinessSensory",
		"Brand Mastery": "BrandMastery",
	},
	"Lab": "BusinessLab",
}

const JOB_NAV := {
	"Brewery": {
		"Brewhouse": {
			"Brewer": "JobBrewer",
			"Yeast Manager": "JobYeastManager",
		},
		"Cellar": {
			"Cellar Tech": "JobCellarTech",
			"Filter Operator": "JobFilterOperator",
		},
		"Packaging": "JobPackager",
	},
	"Farming": {
		"Farmer": "JobFarmer",
	},
	"Crafting": {
		"Woodworker": "JobWoodworker",
		"Metalworker": "JobMetalworker",
		"Glassblower": "JobGlassblower",
	},
	"Office": {
		"Bookkeeper": "JobBookkeeper",
		"Purchasing Manager": "JobPurchasingManager",
		"Sensory Specialist": "JobSensorySpecialist",
	},
}

## One color per department, shared by both nav trees — a whole branch stays
## the same hue as you drill from the department into its areas and trees,
## like the colored clusters in the reference map.
const DEPARTMENT_COLORS := {
	"Brewery": Color(0.82, 0.32, 0.25),
	"Farming": Color(0.36, 0.62, 0.33),
	"Crafting": Color(0.56, 0.40, 0.78),
	"Taproom": Color(0.85, 0.64, 0.22),
	"Office": Color(0.29, 0.52, 0.78),
	"Lab": Color(0.20, 0.66, 0.62),
}
