# expansion_defs.gd — the single registry of what the player can EXPAND.
#
# "Prep the ground" is a general land-use system; this file is the building side of
# it. Each building lists its expansion bays. A bay is identified everywhere by the
# full key "<building>:<bay>" (e.g. "brewery:west") so SiteGrid, the outside
# foundation flow, the outside-shell sync, and each building's interior build
# controller all speak the same language. Adding a new expandable building = adding
# an entry here + dropping the generic sync/interior nodes into its scene.
#
# COORDINATES: `outside_base` and each bay's `side`/`px` are in outside.tscn space
# (how the building is drawn on the map). A bay's `interior_floor`/`core_wall` are in
# that building's OWN scene space (where the player finishes the floor).
class_name ExpansionDefs
extends RefCounted

const BUILDINGS := {
	"brewery": {
		"label": "Brewery",
		"scene": "res://scenes/main.tscn",
		"kind": "shell",                            # walk-in room: roof + shell walls + gaps
		"finish": "interior",                       # bay is usable only after epoxy + drain
		"outside_node": "World/Building",           # its Roof/shell in outside.tscn
		# Grid-aligned 100px footprint that MATCHES the interior room's cell count
		# (20 cols × 12 rows). Anchored so the SOUTH edge (the entrance) stays put at
		# y400 near the bus stop, and it grows NORTH into the yard — so W/E expansion
		# now reaches the full room height (1:1 interior mapping, no discontinuity).
		"outside_base": Rect2(300, -800, 2000, 1200),
		# Interior room this outside footprint maps to (main.tscn floor). Used to
		# map per-square OUTSIDE expansion into INTERIOR floor tiles.
		"interior_rect": Rect2(20, 20, 1980, 1180),
		# Interior exit door on the south wall (x range) — never wall this over.
		"exit_door": {"side": "S", "lo": 950.0, "hi": 1050.0},
		"door_gap": Vector2(1050, 1150),            # south entrance opening (x range)
		"service_gap": Vector2(120, 220),           # east taproom window opening (y range)
		# Brewery expands per-square (Add to Building tool) — no fixed bays.
		"bays": {},
	},
	"sour": {
		"label": "Sour Warehouse",
		"scene": "res://scenes/sour_warehouse.tscn",
		"kind": "block",                            # solid block on the map (enter via door)
		"finish": "slab",                           # barrel space is usable once poured
		"outside_node": "World/SourWarehouse",      # StaticBody2D {V:ColorRect, C:CollisionShape2D}
		# Shifted east (+600) to clear the enlarged brewery's east side + expansion room.
		"outside_base": Rect2(3000, -340, 600, 440),       # moved north (user 11-30): malt + hop houses took its spot
		"interior_rect": Rect2(100, 100, 1400, 900),
		"exit_door": {"side": "S", "lo": 730.0, "hi": 870.0},
		# Grows east / west only — never south, so the south entrance door stays put.
		# Interior room is x100..1500, y100..1000 with WallLeft/WallRight.
		"bays": {
			"east": {"label": "Warehouse East", "side": "E", "px": 200.0,
					 "interior_floor": Rect2(1500, 100, 260, 900), "core_wall": "WallRight"},
			"west": {"label": "Warehouse West", "side": "W", "px": 200.0,
					 "interior_floor": Rect2(-160, 100, 260, 900), "core_wall": "WallLeft"},
		},
	},
}

# Wall + floor materials the player picks per expansion square. `cost` is added to
# the base build cost. Floor "epoxy" is the only one tanks can be placed on.
const WALL_TYPES := {
	"wood":  {"label": "Wood",  "color": Color(0.45, 0.33, 0.20), "cost": 0.0},
	"stone": {"label": "Stone", "color": Color(0.46, 0.46, 0.48), "cost": 60.0},
	"steel": {"label": "Steel", "color": Color(0.56, 0.58, 0.63), "cost": 160.0},
	# Unlocked by the Construction skill tree's "Cinderblock Structures"
	# blueprint — cheap and sturdy. Gating lives in watershed_editor.gd (this
	# file is pure data, no game-state access), so it's listed here always.
	"cinderblock": {"label": "Cinderblock", "color": Color(0.52, 0.50, 0.46), "cost": 110.0},
}
const FLOOR_TYPES := {
	"concrete": {"label": "Concrete", "color": Color(0.34, 0.32, 0.30), "cost": 0.0},
	"epoxy":    {"label": "Epoxy",    "color": Color(0.20, 0.34, 0.34), "cost": 120.0},
}
const WALL_ORDER := ["wood", "stone", "steel", "cinderblock"]
## Looks a finished ("epoxy") floor can have — same cost, tanks OK on all of them.
const FLOOR_STYLE_NAMES := {"flake": "Flake Epoxy", "hex": "Hex Tile", "mosaic": "Hex Mosaic"}
## What a new square's floor can be filled in with.
const FLOOR_CHOICES := [
	{"floor": "concrete", "style": "",       "label": "Concrete"},
	{"floor": "epoxy",    "style": "flake",  "label": "Flake Epoxy"},
	{"floor": "epoxy",    "style": "hex",    "label": "Hex Tile"},
	{"floor": "epoxy",    "style": "mosaic", "label": "Hex Mosaic"},
]

## A square starts out BLANK: bare white walls and floor that slowly flash until the
## player picks both (room_finish_menu.gd). Kept out of the tables above because
## it's not something you can choose.
const BLANK := "blank"
const BLANK_COLOR := Color(0.90, 0.88, 0.83)

static func wall_color(t: String) -> Color:
	if t == BLANK:
		return BLANK_COLOR
	return WALL_TYPES.get(t, WALL_TYPES["wood"]).color
static func floor_color(t: String) -> Color:
	if t == BLANK:
		return BLANK_COLOR
	return FLOOR_TYPES.get(t, FLOOR_TYPES["concrete"]).color
static func wall_cost(t: String) -> float:
	return float(WALL_TYPES.get(t, {}).get("cost", 0.0))
static func floor_cost(t: String) -> float:
	return float(FLOOR_TYPES.get(t, {}).get("cost", 0.0))
static func wall_label(t: String) -> String:
	return WALL_TYPES.get(t, {}).get("label", t)
static func floor_label(t: String) -> String:
	return FLOOR_TYPES.get(t, {}).get("label", t)

static func buildings() -> Array:
	return BUILDINGS.keys()

static func has_building(b: String) -> bool:
	return BUILDINGS.has(b)

static func def(b: String) -> Dictionary:
	return BUILDINGS.get(b, {})

static func bays_of(b: String) -> Dictionary:
	return BUILDINGS.get(b, {}).get("bays", {})

static func bay_def(b: String, bay: String) -> Dictionary:
	return bays_of(b).get(bay, {})

static func outside_base(b: String) -> Rect2:
	return BUILDINGS.get(b, {}).get("outside_base", Rect2())

static func interior_rect(b: String) -> Rect2:
	return BUILDINGS.get(b, {}).get("interior_rect", Rect2())

static func kind_of(b: String) -> String:
	return BUILDINGS.get(b, {}).get("kind", "shell")

## "interior" bays need epoxy + a drain before they're usable; "slab" bays are
## usable the moment the foundation is poured.
static func finish_of(b: String) -> String:
	return BUILDINGS.get(b, {}).get("finish", "interior")

static func outside_node_of(b: String) -> String:
	return BUILDINGS.get(b, {}).get("outside_node", "")

## Every bay as a full "building:bay" key, across all buildings.
static func all_bay_keys() -> Array:
	var out: Array = []
	for b in BUILDINGS:
		for bay in bays_of(b):
			out.append("%s:%s" % [b, bay])
	return out

static func make_key(b: String, bay: String) -> String:
	return "%s:%s" % [b, bay]

## "brewery:west" -> ["brewery", "west"]. A key with no ":" is treated as a bare
## bay id belonging to the brewery (back-compat with pre-registry saves).
static func split_key(key: String) -> Array:
	var p: PackedStringArray = key.split(":")
	if p.size() == 2:
		return [p[0], p[1]]
	return ["brewery", key]

## Which building a scene path belongs to (matches full path or filename), or "".
static func building_for_scene(scene_path: String) -> String:
	for b in BUILDINGS:
		var sp: String = BUILDINGS[b]["scene"]
		if scene_path == sp or scene_path.ends_with(sp.get_file()):
			return b
	return ""
