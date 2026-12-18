# fruit_database.gd — every fruit (and sugar crop) the game grows (user 11-26).
#
# One table drives the forest patches, the greenhouse beds, what you can carry,
# how long it keeps, and what the still makes of it.
#   where "forest"     — wild patches that only fruit in their SEASONS
#                        (TimeManager.Season: 0 winter, 1 spring, 2 summer, 3 fall).
#                        Spring has the most wild fruit.
#   where "greenhouse" — tropical / tender fruit: grows in the hop nursery's
#                        greenhouse beds ANY time of year (GreenhouseState).
# plant: tree (40 lb a full crop) / bush (20) / plant (12) / flower (8). You pick
#   a QUARTER at a time (ForestState patches) — leave the last ¼ and it comes
#   back full (maybe with a sprout nearby); strip it and next season's crop is half.
# key   = the still's mash key (MoonshineState.INGREDIENTS)
# item  = the CraftingInventory / carried item id
# brix  = sugar in the juice, °Bx (≈ °Plato) — the HIGH end of the real range (user 12-03:
#   ripe, well-picked fruit), so a wash of pure juice starts at its Brix
# juice = lb of juice a lb of fruit gives (the rest is skin/pulp/stones; 0 = a botanical:
#   flowers/tips flavour the wash, add a pinch of sugar and no liquid)
# sugar = fermentable sugar per lb = juice × brix/100 (botanicals: a pinch)
# style = what a fruit-majority wash makes
# life  = cave-days a ripe lot keeps (CarryState lots) · green = can be picked unripe
# Greenhouse rows: price (a start), grow (days to first crop), regrow (days
#   between crops, 0 = replant after harvest), yield (lb a crop).
class_name FruitDB
extends RefCounted

const WINTER := 0
const SPRING := 1
const SUMMER := 2
const FALL := 3
const SEASON_NAMES := ["winter", "spring", "summer", "fall"]

const PLANT_LBS := {"tree": 40.0, "bush": 20.0, "plant": 12.0, "flower": 8.0}

const FRUITS: Dictionary = {
	# ── spring (the most wild fruit) ─────────────────────────────────────────
	"strawberry":   {"item": "wild_strawberries", "label": "Wild Strawberries", "where": "forest", "seasons": [SPRING], "plant": "plant",
			"brix": 13.0, "juice": 0.85, "sugar": 0.11, "life": 10.0, "green": true, "color": Color(0.9, 0.12, 0.18), "style": "strawberry_brandy", "style_name": "Wild strawberry brandy", "mult": 1.25},
	"serviceberry": {"item": "serviceberries", "label": "Serviceberries", "where": "forest", "seasons": [SPRING], "plant": "bush",
			"brix": 22.0, "juice": 0.8, "sugar": 0.176, "life": 14.0, "green": true, "color": Color(0.35, 0.18, 0.4), "style": "serviceberry_brandy", "style_name": "Serviceberry brandy", "mult": 1.2},
	"mulberry":     {"item": "mulberries", "label": "Mulberries", "where": "forest", "seasons": [SPRING], "plant": "tree",
			"brix": 22.0, "juice": 0.8, "sugar": 0.176, "life": 8.0, "green": true, "color": Color(0.25, 0.06, 0.2), "style": "mulberry_brandy", "style_name": "Mulberry brandy", "mult": 1.15},
	"rhubarb":      {"item": "rhubarb", "label": "Wild Rhubarb", "where": "forest", "seasons": [SPRING], "plant": "plant",
			"brix": 5.0, "juice": 0.8, "sugar": 0.04, "life": 21.0, "green": false, "color": Color(0.85, 0.25, 0.35), "style": "rhubarb_spirit", "style_name": "Rhubarb spirit", "mult": 1.2},
	"elderflower":  {"item": "elderflowers", "label": "Elderflowers", "where": "forest", "seasons": [SPRING], "plant": "flower",
			"brix": 0.0, "juice": 0.0, "sugar": 0.02, "life": 6.0, "green": false, "color": Color(0.97, 0.95, 0.82), "style": "elderflower_spirit", "style_name": "Elderflower spirit", "mult": 1.35},
	"dandelion":    {"item": "dandelions", "label": "Dandelions", "where": "forest", "seasons": [SPRING], "plant": "flower",
			"brix": 0.0, "juice": 0.0, "sugar": 0.02, "life": 5.0, "green": false, "color": Color(0.98, 0.82, 0.15), "style": "dandelion_spirit", "style_name": "Dandelion spirit", "mult": 1.15},
	"spruce_tip":   {"item": "spruce_tips", "label": "Spruce Tips", "where": "forest", "seasons": [SPRING], "plant": "tree",
			"brix": 0.0, "juice": 0.0, "sugar": 0.01, "life": 10.0, "green": false, "color": Color(0.55, 0.85, 0.35), "style": "spruce_spirit", "style_name": "Spruce tip spirit", "mult": 1.3},
	"honeysuckle":  {"item": "honeysuckle", "label": "Honeysuckle", "where": "forest", "seasons": [SPRING], "plant": "flower",
			"brix": 0.0, "juice": 0.0, "sugar": 0.03, "life": 5.0, "green": false, "color": Color(0.98, 0.9, 0.6), "style": "honeysuckle_spirit", "style_name": "Honeysuckle spirit", "mult": 1.3},
	"violet":       {"item": "wild_violets", "label": "Wild Violets", "where": "forest", "seasons": [SPRING], "plant": "flower",
			"brix": 0.0, "juice": 0.0, "sugar": 0.01, "life": 4.0, "green": false, "color": Color(0.5, 0.3, 0.8), "style": "violet_spirit", "style_name": "Wild violet spirit", "mult": 1.35},
	# ── summer ───────────────────────────────────────────────────────────────
	"cherry":       {"item": "cherries", "label": "Wild Cherries", "where": "forest", "seasons": [SUMMER], "plant": "tree",
			"brix": 20.0, "juice": 0.8, "sugar": 0.16, "life": 20.0, "green": true, "color": Color(0.65, 0.05, 0.15), "style": "kirsch", "style_name": "Kirsch", "mult": 1.3},
	"blackberry":   {"item": "blackberries", "label": "Blackberries", "where": "forest", "seasons": [SUMMER], "plant": "bush",
			"brix": 14.0, "juice": 0.85, "sugar": 0.119, "life": 12.0, "green": true, "color": Color(0.12, 0.05, 0.15), "style": "blackberry_brandy", "style_name": "Blackberry brandy", "mult": 1.2},
	"black_raspberry": {"item": "black_raspberries", "label": "Black Raspberries", "where": "forest", "seasons": [SUMMER], "plant": "bush",
			"brix": 15.0, "juice": 0.85, "sugar": 0.128, "life": 10.0, "green": true, "color": Color(0.22, 0.08, 0.22), "style": "raspberry_brandy", "style_name": "Black raspberry brandy (framboise)", "mult": 1.3},
	"plum":         {"item": "wild_plums", "label": "Wild Plums", "where": "forest", "seasons": [SUMMER], "plant": "tree",
			"brix": 20.0, "juice": 0.8, "sugar": 0.16, "life": 21.0, "green": true, "color": Color(0.5, 0.15, 0.4), "style": "slivovitz", "style_name": "Plum brandy (slivovitz)", "mult": 1.25},
	"blueberry":    {"item": "blueberries", "label": "Blueberries", "where": "forest", "seasons": [SUMMER], "plant": "bush",
			"brix": 16.0, "juice": 0.85, "sugar": 0.136, "life": 21.0, "green": true, "color": Color(0.25, 0.32, 0.7), "style": "blueberry_brandy", "style_name": "Blueberry brandy", "mult": 1.2},
	# ── fall ─────────────────────────────────────────────────────────────────
	"apple":        {"item": "apples", "label": "Apples", "where": "forest", "seasons": [FALL], "plant": "tree",
			"brix": 16.0, "juice": 0.8, "sugar": 0.128, "life": 30.0, "green": true, "color": Color(0.85, 0.15, 0.12), "style": "applejack", "style_name": "Applejack", "mult": 1.2},
	"pear":         {"item": "pears", "label": "Pears", "where": "forest", "seasons": [FALL], "plant": "tree",
			"brix": 16.0, "juice": 0.8, "sugar": 0.128, "life": 30.0, "green": true, "color": Color(0.8, 0.8, 0.3), "style": "pear_brandy", "style_name": "Pear brandy (poire)", "mult": 1.25},
	"wild_grape":   {"item": "wild_grapes", "label": "Wild Grapes", "where": "forest", "seasons": [FALL], "plant": "bush",
			"brix": 22.0, "juice": 0.85, "sugar": 0.187, "life": 21.0, "green": true, "color": Color(0.32, 0.12, 0.38), "style": "grape_brandy", "style_name": "Wild grape brandy", "mult": 1.3},
	"elderberry":   {"item": "elderberries", "label": "Elderberries", "where": "forest", "seasons": [FALL], "plant": "bush",
			"brix": 14.0, "juice": 0.8, "sugar": 0.112, "life": 10.0, "green": true, "color": Color(0.15, 0.06, 0.2), "style": "elderberry_brandy", "style_name": "Elderberry brandy", "mult": 1.2},
	"pawpaw":       {"item": "pawpaws", "label": "Pawpaws", "where": "forest", "seasons": [FALL], "plant": "tree",
			"brix": 24.0, "juice": 0.7, "sugar": 0.168, "life": 7.0, "green": true, "color": Color(0.55, 0.65, 0.25), "style": "pawpaw_brandy", "style_name": "Pawpaw brandy", "mult": 1.35},
	"crabapple":    {"item": "crabapples", "label": "Crabapples", "where": "forest", "seasons": [FALL], "plant": "tree",
			"brix": 16.0, "juice": 0.8, "sugar": 0.128, "life": 40.0, "green": true, "color": Color(0.9, 0.35, 0.2), "style": "crabapple_brandy", "style_name": "Crabapple brandy", "mult": 1.15},
	# ── winter (hang on after frost) ────────────────────────────────────────
	"persimmon":    {"item": "persimmons", "label": "Persimmons", "where": "forest", "seasons": [FALL, WINTER], "plant": "tree",
			"brix": 32.0, "juice": 0.75, "sugar": 0.24, "life": 30.0, "green": true, "color": Color(0.95, 0.5, 0.12), "style": "persimmon_brandy", "style_name": "Persimmon brandy", "mult": 1.3},
	"rose_hip":     {"item": "rose_hips", "label": "Rose Hips", "where": "forest", "seasons": [FALL, WINTER], "plant": "bush",
			"brix": 18.0, "juice": 0.4, "sugar": 0.072, "life": 60.0, "green": false, "color": Color(0.85, 0.2, 0.1), "style": "rosehip_spirit", "style_name": "Rose hip spirit", "mult": 1.2},
	# ── greenhouse: any time of year ────────────────────────────────────────
	"sugarcane":    {"item": "sugarcane", "label": "Sugarcane", "where": "greenhouse", "plant": "plant",
			"brix": 22.0, "juice": 0.7, "sugar": 0.154, "life": 30.0, "green": false, "color": Color(0.6, 0.8, 0.35), "style": "rum", "style_name": "Rum", "mult": 1.3,
			"price": 40.0, "grow": 8, "regrow": 5, "yield": 60.0},
	"agave":        {"item": "agave", "label": "Agave Hearts", "where": "greenhouse", "plant": "plant",
			"brix": 30.0, "juice": 0.8, "sugar": 0.24, "life": 90.0, "green": false, "color": Color(0.45, 0.65, 0.6), "style": "agave_spirit", "style_name": "Agave spirit", "mult": 1.4,
			"price": 60.0, "grow": 14, "regrow": 0, "yield": 80.0},
	"banana":       {"item": "bananas", "label": "Bananas", "where": "greenhouse", "plant": "tree",
			"brix": 24.0, "juice": 0.7, "sugar": 0.168, "life": 10.0, "green": true, "color": Color(0.98, 0.86, 0.25), "style": "banana_brandy", "style_name": "Banana brandy", "mult": 1.15,
			"price": 35.0, "grow": 8, "regrow": 4, "yield": 40.0},
	"pineapple":    {"item": "pineapples", "label": "Pineapples", "where": "greenhouse", "plant": "plant",
			"brix": 17.0, "juice": 0.75, "sugar": 0.128, "life": 14.0, "green": true, "color": Color(0.95, 0.75, 0.2), "style": "pineapple_brandy", "style_name": "Pineapple brandy", "mult": 1.25,
			"price": 30.0, "grow": 10, "regrow": 0, "yield": 30.0},
	"mango":        {"item": "mangoes", "label": "Mangoes", "where": "greenhouse", "plant": "tree",
			"brix": 22.0, "juice": 0.75, "sugar": 0.165, "life": 14.0, "green": true, "color": Color(0.98, 0.6, 0.15), "style": "mango_brandy", "style_name": "Mango brandy", "mult": 1.25,
			"price": 55.0, "grow": 12, "regrow": 5, "yield": 40.0},
	"papaya":       {"item": "papayas", "label": "Papayas", "where": "greenhouse", "plant": "tree",
			"brix": 14.0, "juice": 0.8, "sugar": 0.112, "life": 10.0, "green": true, "color": Color(0.98, 0.55, 0.3), "style": "papaya_brandy", "style_name": "Papaya brandy", "mult": 1.15,
			"price": 35.0, "grow": 9, "regrow": 4, "yield": 40.0},
	"passion_fruit": {"item": "passion_fruit", "label": "Passion Fruit", "where": "greenhouse", "plant": "bush",
			"brix": 18.0, "juice": 0.4, "sugar": 0.072, "life": 21.0, "green": true, "color": Color(0.45, 0.2, 0.45), "style": "passion_brandy", "style_name": "Passion fruit brandy", "mult": 1.3,
			"price": 40.0, "grow": 9, "regrow": 4, "yield": 25.0},
	"guava":        {"item": "guavas", "label": "Guavas", "where": "greenhouse", "plant": "tree",
			"brix": 14.0, "juice": 0.8, "sugar": 0.112, "life": 10.0, "green": true, "color": Color(0.7, 0.85, 0.4), "style": "guava_brandy", "style_name": "Guava brandy", "mult": 1.2,
			"price": 40.0, "grow": 10, "regrow": 4, "yield": 35.0},
	"fig":          {"item": "figs", "label": "Figs", "where": "greenhouse", "plant": "tree",
			"brix": 24.0, "juice": 0.75, "sugar": 0.18, "life": 8.0, "green": true, "color": Color(0.4, 0.25, 0.35), "style": "fig_brandy", "style_name": "Fig brandy (boukha)", "mult": 1.3,
			"price": 45.0, "grow": 10, "regrow": 5, "yield": 30.0},
	"orange":       {"item": "oranges", "label": "Oranges", "where": "greenhouse", "plant": "tree",
			"brix": 14.0, "juice": 0.5, "sugar": 0.07, "life": 45.0, "green": true, "color": Color(0.98, 0.55, 0.1), "style": "orange_brandy", "style_name": "Orange brandy", "mult": 1.2,
			"price": 50.0, "grow": 12, "regrow": 5, "yield": 45.0},
	"lemon":        {"item": "lemons", "label": "Lemons", "where": "greenhouse", "plant": "tree",
			"brix": 9.0, "juice": 0.45, "sugar": 0.041, "life": 60.0, "green": true, "color": Color(0.98, 0.92, 0.3), "style": "lemon_spirit", "style_name": "Lemon spirit", "mult": 1.2,
			"price": 50.0, "grow": 12, "regrow": 5, "yield": 45.0},
	# peaches grow outside here (user 11-27): a summer tree in the forest. (Grow fields kept so an old greenhouse bed of peaches still crops.)
	"peach":        {"item": "peaches", "label": "Peaches", "where": "forest", "seasons": [SUMMER], "plant": "tree",
			"brix": 15.0, "juice": 0.8, "sugar": 0.12, "life": 21.0, "green": true, "color": Color(0.98, 0.6, 0.35), "style": "peach_brandy", "style_name": "Peach brandy", "mult": 1.2,
			"price": 45.0, "grow": 10, "regrow": 4, "yield": 40.0},
	"apricot":      {"item": "apricots", "label": "Apricots", "where": "greenhouse", "plant": "tree",
			"brix": 16.0, "juice": 0.8, "sugar": 0.128, "life": 14.0, "green": true, "color": Color(0.98, 0.7, 0.3), "style": "apricot_brandy", "style_name": "Apricot brandy", "mult": 1.25,
			"price": 45.0, "grow": 10, "regrow": 4, "yield": 35.0},
	# (12-02) wild honey from the forest's bee hives (ForestLife) — not grown, taken. 82 °Bx (≈ °P),
	# keeps for ever; a honey-majority wash makes honey shine (a mead spirit).
	"honey":        {"item": "honey", "label": "Wild Honey", "where": "hive", "plant": "flower",
			"brix": 82.0, "juice": 1.0, "sugar": 0.82, "life": 365.0, "green": false, "color": Color(0.95, 0.68, 0.15), "style": "honey_shine", "style_name": "Honey shine (mead spirit)", "mult": 1.35},
	# legacy forage item (old saves) — still usable, no longer grows
	"wild_fruit":   {"item": "foraged_fruit", "label": "Mixed wild fruit", "where": "legacy", "plant": "bush",
			"brix": 14.0, "juice": 0.8, "sugar": 0.112, "life": 30.0, "green": true, "color": Color(0.42, 0.22, 0.55), "style": "fruit_brandy", "style_name": "Wild fruit brandy", "mult": 1.15},
}

# ── Greenhouse growing (user 11-27) ───────────────────────────────────────────
# The greenhouse grows EVERYTHING: the tropicals (their own price / grow /
# regrow / yield above) AND the wild forest fruit (peaches, blueberries…), whose
# numbers come from the plant type below. A wild fruit's start costs
# IN_SEASON_MULT less while it's in season outside (nurseries are full of them);
# tropicals are never "in season" here, so they're always full price.
const GH_BY_PLANT := {
	"tree":   {"price": 45.0, "grow": 10, "regrow": 5},
	"bush":   {"price": 30.0, "grow": 8,  "regrow": 4},
	"plant":  {"price": 20.0, "grow": 6,  "regrow": 4},
	"flower": {"price": 15.0, "grow": 5,  "regrow": 3},
}
const IN_SEASON_MULT := 0.5

## Everything a greenhouse bed can grow: tropicals first, then the wild fruit.
static func greenhouse_plantable() -> Array:
	return greenhouse_keys() + forest_keys()

static func _gh(key: String, field: String, fallback):
	var d := def(key)
	if d.has(field):
		return d[field]
	return (GH_BY_PLANT.get(str(d.get("plant", "bush")), GH_BY_PLANT.bush) as Dictionary).get(field, fallback)

static func gh_grow(key: String) -> int: return int(_gh(key, "grow", 8))
static func gh_regrow(key: String) -> int: return int(_gh(key, "regrow", 4))
static func gh_yield(key: String) -> float:
	var d := def(key)
	return float(d.yield) if d.has("yield") else full_lbs(key)

## A wild fruit that's in season outside right now (tropicals: never).
static func in_season_outside(key: String, season: int) -> bool:
	return str(def(key).get("where", "")) == "forest" and in_season(key, season)

static func gh_base_price(key: String) -> float:
	return float(_gh(key, "price", 30.0))

## What a start costs today: in-season wild fruit is IN_SEASON_MULT cheaper.
static func gh_price(key: String, season: int) -> float:
	var p := gh_base_price(key)
	return round(p * IN_SEASON_MULT) if in_season_outside(key, season) else p

# ── Wild volunteers (user 11-27) ──────────────────────────────────────────────
# A few greenhouse fruits come up WILD in the forest from dropped pits / seeds
# (a peach pit, a fig a bird carried in). They grow spring → fall, fruit a
# little in summer, and the first frost kills them. Dig one up and plant it in
# a greenhouse bed — free, and with a head start (it's already growing).
const VOLUNTEERS := ["apricot", "fig", "passion_fruit", "papaya", "banana"]
const VOLUNTEER_FRUIT_SEASON := SUMMER
## share of a bed's grow time a dug-up sapling skips
const SAPLING_HEAD_START := 0.5

static func volunteer_keys() -> Array:
	return VOLUNTEERS.duplicate()

static func sapling_item(key: String) -> String:
	return "sapling_" + key

## "Peach" / "Fig" / "Passion Fruit" (singular-ish name for the young plant)
static func sapling_name(key: String) -> String:
	return {"peach": "Peach", "apricot": "Apricot", "fig": "Fig", "passion_fruit": "Passion Fruit",
			"papaya": "Papaya", "banana": "Banana"}.get(key, str(def(key).get("label", key)))

## Volunteers live spring–fall; winter frost kills them.
static func volunteer_alive(season: int) -> bool:
	return season != WINTER

## Brix (≈ °Plato) of a fruit's juice / honey; 0 for botanicals.
static func brix(key: String) -> float:
	return float(def(key).get("brix", 0.0))

## Lb of water a lb of fruit brings into a wash (its juice minus the sugar in it).
static func juice_water_lb(key: String) -> float:
	var d := def(key)
	return float(d.get("juice", 0.0)) * (1.0 - float(d.get("brix", 0.0)) / 100.0)

static func def(key: String) -> Dictionary:
	return FRUITS.get(key, {})

## The fruit row for a carried / inventory item id ({} if it isn't fruit).
static func by_item(item: String) -> Dictionary:
	var k := key_of(item)
	return FRUITS[k] if k != "" else {}

static func key_of(item: String) -> String:
	for k in FRUITS:
		if str(FRUITS[k].item) == item:
			return str(k)
	return ""

static func items() -> Array:
	var out: Array = []
	for k in FRUITS:
		out.append(str(FRUITS[k].item))
	return out

static func keys_where(where: String) -> Array:
	var out: Array = []
	for k in FRUITS:
		if str(FRUITS[k].where) == where:
			out.append(str(k))
	return out

static func forest_keys() -> Array: return keys_where("forest")
static func greenhouse_keys() -> Array: return keys_where("greenhouse")

static func in_season(key: String, season: int) -> bool:
	var d := def(key)
	if str(d.get("where", "")) != "forest":
		return true
	return season in (d.get("seasons", []) as Array)

static func full_lbs(key: String) -> float:
	return float(PLANT_LBS.get(str(def(key).get("plant", "bush")), 20.0))

static func seasons_text(key: String) -> String:
	var d := def(key)
	if str(d.get("where", "")) == "greenhouse":
		return "greenhouse, any time"
	var names: Array = []
	for s in d.get("seasons", []):
		names.append(SEASON_NAMES[int(s)])
	return " & ".join(names)

## Forest fruit in a season (for the season list / tests).
static func forest_in(season: int) -> Array:
	return forest_keys().filter(func(k): return in_season(k, season))

## Season key that increases every season: year·4 + season order in the year
## (TimeManager: winter months 1-3 come first).
static func season_key(year: int, season: int) -> int:
	return year * 4 + season

## The current season key from TimeManager (static-safe).
static func now_key(tree: SceneTree) -> int:
	var tm = tree.root.get_node_or_null("/root/TimeManager") if tree else null
	if tm == null:
		return 0
	# December (month 13) is the winter that runs into next year's Jan-Feb.
	var y: int = int(tm.year) + (1 if int(tm.month) >= 13 else 0)
	return season_key(y, int(tm.current_season))

static func now_season(tree: SceneTree) -> int:
	var tm = tree.root.get_node_or_null("/root/TimeManager") if tree else null
	return int(tm.current_season) if tm else SPRING
