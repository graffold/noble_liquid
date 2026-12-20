# hidden_taproom_spots.gd — metadata for secret off-trail outdoor taproom clearings.
# Each spot sits beside a main trail, framed by trees + bushes so it stays hidden
# until you walk behind / through the concealing foliage.
class_name HiddenTaproomSpots
extends RefCounted

## Off-trail clearings. `pos` is forest-scene pixels; trees / bushes are local
## offsets that form the concealing ring. Distinct from Trails.SPOTS fridge sites
## and from the trail polylines themselves.
const SPOTS: Dictionary = {
	"farm_willow": {
		"name": "Willow-screened taproom nook",
		"trail": "farm",
		"pos": Vector2(1760, 4480),
		"clear_r": 56.0,
		"conceal_r": 96.0,
		"kind": "taproom",
		"trees": [Vector2(-62, -18), Vector2(58, -28), Vector2(-48, 46), Vector2(52, 40)],
		"bushes": [Vector2(-20, -70), Vector2(24, -66), Vector2(-70, 12), Vector2(72, 8), Vector2(8, 68)],
	},
	"farm_boulder_nook": {
		"name": "Boulder-ring taproom clearing",
		"trail": "farm",
		"pos": Vector2(3180, 5240),
		"clear_r": 54.0,
		"conceal_r": 94.0,
		"kind": "taproom",
		"trees": [Vector2(-58, -24), Vector2(64, -16), Vector2(-40, 50), Vector2(46, 48)],
		"bushes": [Vector2(0, -72), Vector2(-74, 6), Vector2(70, 14), Vector2(-16, 70), Vector2(22, 66)],
	},
	"nat_pine_screen": {
		"name": "Pine-screen taproom hollow",
		"trail": "national",
		"pos": Vector2(4120, 430),
		"clear_r": 52.0,
		"conceal_r": 90.0,
		"kind": "taproom",
		"trees": [Vector2(-54, -22), Vector2(50, -30), Vector2(-46, 42), Vector2(56, 38)],
		"bushes": [Vector2(-8, -64), Vector2(18, -62), Vector2(-68, 4), Vector2(66, 10), Vector2(4, 64)],
	},
	"nat_fern_nook": {
		"name": "Fern-hidden taproom seat",
		"trail": "national",
		"pos": Vector2(6280, 1180),
		"clear_r": 54.0,
		"conceal_r": 92.0,
		"kind": "taproom",
		"trees": [Vector2(-60, -14), Vector2(55, -26), Vector2(-42, 48), Vector2(50, 44)],
		"bushes": [Vector2(-22, -68), Vector2(26, -64), Vector2(-72, 16), Vector2(74, 6), Vector2(0, 70)],
	},
}

static func ids() -> Array:
	return SPOTS.keys()

static func is_main_trail_tile(p: Vector2, slack: float = 50.0) -> bool:
	for t in Trails.TRAIL_ORDER:
		var path: Array = Trails.TRAILS[t].path
		if Trails.dist_to_polyline(p, path) <= slack:
			return true
	return false
