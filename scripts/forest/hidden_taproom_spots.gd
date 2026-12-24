# hidden_taproom_spots.gd — metadata for secret off-trail outdoor taproom clearings.
# Each spot sits well back from a main trail, framed by trees + bushes so it stays
# hidden until you walk behind / through the concealing foliage. Inside: room for a
# small crowd, with fallen logs + stumps to sit on.
class_name HiddenTaproomSpots
extends RefCounted

## Off-trail clearings. `pos` is forest-scene pixels; everything else is a local
## offset: `trees` / `bushes` form the concealing ring (`tree_art` = TreeArt species,
## `bush_art` = which ForestGround prop the bushes are), `seats` = [sprite, offset] round the middle.
## `exposure`: how easily the ranger finds it (as in Trails.SPOTS), low = tucked away.
## Distinct from Trails.SPOTS fridge sites and from the trail polylines themselves.
const SPOTS: Dictionary = {
	"farm_willow": {
		"name": "Willow-screened taproom nook",
		"trail": "farm",
		"pos": Vector2(2160, 4200),
		"clear_r": 150.0,
		"conceal_r": 240.0,
		"kind": "taproom",
		"exposure": 0.4,
		"tree_art": ["Willow", "Willow", "Oak"],
		"bush_art": "bramble",
		"trees": [
			Vector2(-30, -166), Vector2(98, -158), Vector2(-183, -85), Vector2(216, -30),
			Vector2(-214, 37), Vector2(220, 84), Vector2(-160, 159), Vector2(132, 198),
			Vector2(-27, 225),
		],
		"bushes": [
			Vector2(1, -170), Vector2(100, -135), Vector2(-94, -133), Vector2(-161, -85),
			Vector2(170, -66), Vector2(-191, -6), Vector2(195, 12), Vector2(-168, 73),
			Vector2(168, 106), Vector2(-90, 156), Vector2(103, 162), Vector2(-4, 175),
		],
		"seats": [
			["log_b_0", Vector2(-28, -104)], ["log_b_90", Vector2(-128, 14)],
			["log_b_45", Vector2(120, -56)], ["stump_cherry", Vector2(112, 40)],
			["stump_cork", Vector2(66, 92)], ["stump_oak", Vector2(-6, 106)],
			["stump_cherry", Vector2(-76, 90)],
		],
	},
	"farm_boulder_nook": {
		"name": "Boulder-ring taproom clearing",
		"trail": "farm",
		"pos": Vector2(3340, 5280),
		"clear_r": 150.0,
		"conceal_r": 240.0,
		"kind": "taproom",
		"exposure": 0.45,
		"tree_art": ["Oak", "Oak", "Cork"],
		"bush_art": "rock_b",
		"trees": [
			Vector2(55, -164), Vector2(-105, -162), Vector2(195, -77), Vector2(-188, -66),
			Vector2(225, 60), Vector2(-217, 72), Vector2(139, 185), Vector2(-134, 189),
			Vector2(26, 240),
		],
		"bushes": [
			Vector2(-44, -163), Vector2(70, -147), Vector2(-110, -138), Vector2(143, -117),
			Vector2(-179, -53), Vector2(180, -17), Vector2(-197, 40), Vector2(182, 59),
			Vector2(-148, 131), Vector2(109, 141), Vector2(-59, 164), Vector2(22, 173),
		],
		"seats": [
			["log_b_135", Vector2(-108, -62)], ["log_b_90", Vector2(128, 14)],
			["log_b_0", Vector2(0, 104)], ["stump_cork", Vector2(24, -92)],
			["stump_oak", Vector2(74, -66)], ["stump_cherry", Vector2(-124, 10)],
			["stump_cork", Vector2(-122, 66)],
		],
	},
	"nat_pine_screen": {
		"name": "Pine-screen taproom hollow",
		"trail": "national",
		"pos": Vector2(4400, 390),
		"clear_r": 150.0,
		"conceal_r": 240.0,
		"kind": "taproom",
		"exposure": 0.35,
		"tree_art": ["Pine"],
		"bush_art": "bramble",
		"trees": [
			Vector2(-98, -163), Vector2(62, -162), Vector2(193, -95), Vector2(-199, -68),
			Vector2(223, 71), Vector2(-206, 75), Vector2(142, 181), Vector2(-143, 189),
			Vector2(-10, 243),
		],
		"bushes": [
			Vector2(65, -163), Vector2(-18, -159), Vector2(-106, -132), Vector2(153, -104),
			Vector2(-164, -77), Vector2(197, -20), Vector2(-181, 14), Vector2(175, 91),
			Vector2(-145, 109), Vector2(101, 144), Vector2(25, 180), Vector2(-68, 180),
		],
		"seats": [
			["log_b_135", Vector2(-108, -62)], ["log_b_45", Vector2(108, -62)],
			["log_b_0", Vector2(0, 116)], ["stump_oak", Vector2(-122, 8)],
			["stump_cherry", Vector2(122, 8)], ["stump_cork", Vector2(4, -94)],
		],
	},
	"nat_fern_nook": {
		"name": "Fern-hidden taproom seat",
		"trail": "national",
		"pos": Vector2(6280, 1220),
		"clear_r": 150.0,
		"conceal_r": 240.0,
		"kind": "taproom",
		"exposure": 0.35,
		"tree_art": ["Oak", "Oak", "Cork"],
		"bush_art": "fern",
		"trees": [
			Vector2(80, -158), Vector2(-95, -147), Vector2(189, -64), Vector2(-195, -47),
			Vector2(226, 40), Vector2(-212, 64), Vector2(157, 165), Vector2(-122, 200),
			Vector2(15, 234),
		],
		"bushes": [
			Vector2(-30, -157), Vector2(61, -147), Vector2(-119, -117), Vector2(159, -97),
			Vector2(-184, -59), Vector2(183, -22), Vector2(-182, 29), Vector2(170, 85),
			Vector2(-140, 133), Vector2(114, 151), Vector2(-72, 161), Vector2(35, 173),
		],
		"seats": [
			["log_b_0", Vector2(0, -100)], ["log_b_90", Vector2(128, 14)],
			["log_b_90", Vector2(-128, 14)], ["stump_cherry", Vector2(-108, 104)],
			["stump_cork", Vector2(-40, 112)], ["stump_oak", Vector2(32, 112)],
			["stump_cherry", Vector2(102, 104)],
		],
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

## Is `p` inside one of the clearings (plus `margin`)? Nothing wild sprouts on the seats.
static func in_clearing(p: Vector2, margin: float = 0.0) -> bool:
	for id in SPOTS:
		if p.distance_to(SPOTS[id].pos) < float(SPOTS[id].clear_r) + margin:
			return true
	return false
