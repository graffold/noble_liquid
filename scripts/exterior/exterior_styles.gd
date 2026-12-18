# exterior_styles.gd — the six brewery exterior styles. One per taproom style
# (GameManager.bar_style), so the outside always matches the taproom. Each style
# also has its own look for every expansion wall type the Build Room tool offers
# (ExpansionDefs.WALL_ORDER: wood / stone / steel / cinderblock).
#   roof:   gable | steep | gambrel | monitor | barrel   (core barn profile)
#   walls:  wall_type -> [texture key, texture tile in metres]
class_name ExteriorStyles
extends RefCounted

const GOLD := "#9c7624"

const STYLES := {
	"rustic": {
		"shutter": "#8e2f25", "flowers": true, "sill": "#efe9de", "gutter": "#e6e2da",
		"kiln_roof": ["copper", 1.6],
		"roof": "gable", "e": 6.0, "r": 7.0, "wall": ["barnwood", 3.2], "roof_tex": ["shingle:#3b3c3e", 3.0],
		"trim": "#efe9de", "fw": 0.35, "add_roof": ["corr", 2.0], "prod": "barnX", "enter": "#efe9de",
		"frame": "#efe9de", "letter": "#efe9de", "fonts": ["Rockwell", "Georgia"], "cupola": true,
		"walls": {"wood": ["redBarn", 3.2], "stone": ["stone", 3.0], "steel": ["galvRust", 2.0], "cinderblock": ["blockWhite", 1.6]},
	},
	"industrial": {
		"sill": "#9a9893", "gutter": "#2b2b2b",
		"kiln_roof": ["galv", 2.0],
		"roof": "monitor", "cross_roof": "gable", "e": 6.0, "r": 7.0, "wall": ["corten", 2.0], "roof_tex": ["corten", 2.0],
		"wains": ["contSlate", 3.0, 2.6], "trim": "#232323", "fw": 0.25, "add_roof": ["seam:#3a3a3a", 4.0], "prod": "roll",
		"enter": "#1b1b1b", "frame": "#1b1b1b", "letter": "#efe4d4", "fonts": ["Bahnschrift", "Impact", "Arial"],
		"walls": {"wood": ["pallet", 2.0], "stone": ["boardConcrete", 3.0], "steel": ["galv", 2.0], "cinderblock": ["block", 1.6]},
	},
	"pub": {
		"shutter": "#1f4a37", "flowers": true, "sill": "#d9d0bc", "gutter": "#2a1d16",
		"kiln_roof": ["shingle:#56606b", 2.4], "kiln_wall": ["stone", 3.0],
		"roof": "gambrel", "e": 5.5, "r": 8.0, "wall": ["timber", 3.0], "roof_tex": ["seam:#8f3b2b", 4.0],
		"wains": ["stone", 3.0, 1.6], "trim": "#2a1d16", "fw": 0.3, "add_roof": ["seam:#5b2a20", 4.0], "prod": "pair:#1f4a37",
		"enter": "#1f4a37", "frame": "#1f4a37", "letter": "#efe0b0", "fonts": ["Georgia", "Times New Roman"],
		"walls": {"wood": ["tudor", 4.0], "stone": ["limestone", 2.4], "steel": ["copper", 2.4], "cinderblock": ["blockGreen", 1.6]},
	},
	"modern": {
		"sill": "#f1f1ee", "gutter": "#3d4247",
		"kiln_roof": ["zinc", 2.4],
		"roof": "steep", "e": 4.5, "r": 10.0, "wall": ["bbGrey", 3.2], "roof_tex": ["seam:#626970", 4.0],
		"trim": "#f1f1ee", "fw": 0.45, "add_roof": ["seam:#626970", 4.0], "prod": "dock_modern", "enter": "#2f6fae",
		"frame": "#1f2326", "letter": "#f1f1ee", "fonts": ["Century Gothic", "Segoe UI", "Arial"], "accent": "#2f6fae",
		"walls": {"wood": ["cedar", 2.0], "stone": ["slate", 2.0], "steel": ["zinc", 2.4], "cinderblock": ["blockCharcoal", 2.4]},
	},
	"deco": {
		"gutter": "#151515",
		"kiln_roof": ["seam:#9c7624", 3.0],
		"roof": "gable", "e": 6.0, "r": 7.0, "wall": ["bbBlack", 3.2], "roof_tex": ["seam:#181818", 4.0],
		"trim": GOLD, "fw": 0.22, "add_roof": ["seam:#181818", 4.0], "prod": "dock_deco", "enter": "deco",
		"frame": "#151515", "letter": "#d9b650", "fonts": ["Broadway", "Century Gothic", "Georgia"],
		"walls": {"wood": ["ebony", 2.0], "stone": ["marble", 3.0], "steel": ["decoSteel", 3.0], "cinderblock": ["emerald", 1.6]},
	},
	"barrel": {
		"flowers": true, "sill": "#d9b77e", "gutter": "#33373b",
		"kiln_roof": ["seam:#8a4b2a", 3.0],
		"roof": "barrel", "e": 5.0, "r": 7.0, "wall": ["charred", 3.0], "roof_tex": ["seam:#3b3f43", 4.0], "ribs": true,
		"trim": "#d9b77e", "fw": 0.35, "add_roof": ["seam:#3b3f43", 4.0], "prod": "pair:#d9b77e", "enter": "#d9b77e",
		"frame": "#d9b77e", "letter": "#d9b77e", "fonts": ["Rockwell Extra Bold", "Rockwell", "Georgia"],
		"walls": {"wood": ["blonde", 2.0], "stone": ["riverRock", 2.4], "steel": ["rivetSteel", 3.0], "cinderblock": ["blockTan", 1.6]},
	},
}

static func get_style(key: String) -> Dictionary:
	return STYLES.get(key, STYLES["rustic"])
