# npc_brewery_catalog.gd — every rival brewery in the valley (user-approved 12-14).
#
# 10 council breweries (NpcDirectory brewers) + 9 non-council breweries = a 19-
# brewery field; with the player that's 20 at every FEST.
#
# Each entry is the single source of truth for:
#   • the brewery's BUILD (npc_brewery_scene.gd): brewhouse size, cellar, extras,
#     brewery + taproom footprint (build squares, 1 sq = 100 px = 1.83 m), layout,
#     building/bar style, wall + floor colours, and the 3-zone tank paint
#     (TankPaint: body / trim = dome & seams / fit = pipes & manway; finish index
#     0 = Factory Stainless, 1.. = LiveryDesign.FINISH_NAMES).
#   • its FEST strength (FestHosts): craft + style-family affinity + fest
#     signature + WATER (right or wrong for the style, as for the player's beer).
#     Most breweries run on Town Water or ONE water; only the player can switch.
#
# layout:
#   "side"        brewery west, taproom east (like the player's start)
#   "glass_front" taproom in front (south), brewery behind a glass wall
#   "glass_box"   a glass-walled brewery standing inside the taproom
#   "window"      big brewery, a tiny taproom notch in the south-east corner
# custom: per-brewery taproom finishes, overriding the bar style's own:
#   floor  = "slate" (black slate tile) / "concrete" (polished) / "terrazzo"
#   bartop = "copper" / "zinc" / "quartz" / "rose_gold"
# pack: packaging lines along the brewery's south side ("can" / "bottle" = the real
#   PackagingLineArt at the brewhouse's tier; "bottle750" = the sour 750 ml bottler).
# tank_gap / aisle: px between tanks in a row / between rows (defaults 30 / 64).
# annex: an extra room west of the brewery: {kind, size:[w,d]} kind = barrel_room /
#   coolship_loft / tank_yard.
class_name NpcBreweryCatalog

# Finish indices (TankPaint.finish_names()).
const F_STAINLESS := 0
const F_MATTE := 1
const F_GLOSS := 2
const F_METALLIC := 3
const F_PEARL := 4
const F_CHROME := 5
const F_POLISHED := 6
const F_SATIN := 7
const F_BRUSHED := 8
const F_HOLO := 9
const F_SOFT := 10

const PLAYER_FIELD_SIZE := 20
## FEST points for brewing with the right / wrong water (their ratings are tuned around these).
const WATER_RIGHT := 8.0
const WATER_WRONG := -5.0

## static var (not const): BreweryOpenings writes opened / founder / rookie onto entries.
static var BREWERIES: Array = [
	{
		"id": "mostly_water", "name": "Mostly Water Brewing Co", "council": false,
		"tank_gap": 90.0, "aisle": 150.0,
		"pack": ["can", "bottle"],
		"brewer": "Dale Pruitt", "brewer_role": "Plant Manager", "borough": "Riverfront Commons",
		"blurb": "The old regional macro. 250 BBL, an outdoor tank farm and a beer hall that feels like a gift shop.",
		"bh": 250, "water": "city", "layout": "side",
		"brewery": [34, 26], "taproom": [14, 10],
		"fv": [["fv", 250, 8]], "bbt": [250, 4],
		"annex": {"kind": "tank_yard", "size": [14, 12], "fv": [["fvs", 250, 6]]},
		"extras": {"pallets": 10},
		"exterior": "industrial", "bar": "industrial", "taps": 12, "seats": 160,
		"wall": "#7c838b", "trim": "#1f4fa0", "floor": "#9aa0a6",
		"paint": {"body": ["#f4f4f2", F_GLOSS], "trim": ["#1f4fa0", F_GLOSS], "fit": ["#ffffff", F_CHROME]},
		"craft": 76, "aff": {"crisp": 5, "hoppy": -2, "dark": -3, "strong": -3, "farmhouse": -4, "sour": -6, "other": -2},
		"sig": {"Lager FEST": 2},
		"look": {"body": "broad", "skin": "#e9b98f", "hair": "receding", "hair_color": "#7a6a5a", "hat": "none",
			"beard": "mustache", "beard_color": "match", "highlight": "none", "acc": "glasses", "outfit": "workjacket",
			"shirt": "#1f4fa0", "apron": "#d8d8d8", "pants": "#2a2e36", "shoes": "#1c1c1c", "accent": "#f4f4f2"},
		"greeting": ["Two million barrels a year and not one of 'em is interesting. That's the job.",
			"Our light lager hasn't changed since 1974. That's not laziness — that's a promise."],
	},
	{
		"id": "local_twist", "name": "Local Twist Brewing", "council": true,
		"pack": ["can"],
		"custom": {"floor": "concrete"},
		"brewer": "Leslie", "borough": "Clonewood",
		"blurb": "Leslie's efficiency machine: a 100 BBL line, a distribution dock and a taproom sized for show, not dwell.",
		"bh": 100, "water": "city", "layout": "side",
		"brewery": [20, 14], "taproom": [8, 8],
		"fv": [["fv", 100, 8], ["fvh", 120, 2]], "bbt": [100, 3],
		"extras": {"pallets": 6},
		"exterior": "modern", "bar": "industrial", "taps": 12, "seats": 40,
		"wall": "#d9d6cf", "trim": "#b3241c", "floor": "#c9cfd3",
		"paint": {"body": ["#b3241c", F_GLOSS], "trim": ["#f7f5f0", F_GLOSS], "fit": ["#ffffff", F_POLISHED]},
		"craft": 80, "aff": {"crisp": 5, "hoppy": 0, "dark": -1, "strong": -2, "farmhouse": -2, "sour": -5, "other": -2},
		"sig": {"Kölsch FEST": 4, "OktoFEST": 4, "Lager FEST": 2},
		"greeting": ["Every tank's on a schedule. Every schedule's on a whiteboard. Want a tour? Five minutes.",
			"Lager's a promise you keep every single batch. I keep mine."],
	},
	{
		"id": "somebody_elses", "name": "Somebody Else's Beer Co", "council": false,
		"pack": ["can", "bottle"],
		"brewer": "Marisol Vance", "brewer_role": "Contract Ops", "borough": "Clonewood",
		"blurb": "The contract brewer. Rows of identical 100s brewing everybody's overflow. A tasting window, and that's generous.",
		"bh": 100, "water": "city", "layout": "window",
		"brewery": [22, 18], "taproom": [3, 3],
		"fv": [["fv", 100, 10]], "bbt": [100, 2],
		"extras": {"pallets": 4},
		"exterior": "industrial", "bar": "industrial", "taps": 4, "seats": 6,
		"wall": "#8a8f94", "trim": "#5a5f66", "floor": "#a7abaf",
		"paint": {"body": ["#ffffff", F_STAINLESS], "trim": ["#ffffff", F_STAINLESS], "fit": ["#ffffff", F_STAINLESS]},
		"craft": 77, "aff": {"crisp": 0, "hoppy": 0, "dark": 0, "strong": 0, "farmhouse": -1, "sour": -3, "other": 0},
		"sig": {},
		"look": {"body": "slim", "skin": "#c98e62", "hair": "looseknot", "hair_color": "#2a1d17", "hat": "none",
			"beard": "none", "beard_color": "match", "highlight": "sheen", "acc": "glasses", "outfit": "henley",
			"shirt": "#5a5f66", "apron": "#3a3a3a", "pants": "#22252b", "shoes": "#1c1c1c", "accent": "#a7abaf"},
		"greeting": ["Half the cans in this valley came off our line. Nobody knows. That's the point.",
			"Your beer, our tanks, their label. Everybody wins except the romance."],
	},
	{
		"id": "science_beyond", "name": "Science Beyond Its Limit Brewery", "council": true,
		"pack": ["can"],
		"custom": {"floor": "concrete", "bartop": "quartz"},
		"brewer": "Taproom Liz", "borough": "Crystal Oasis",
		"blurb": "Liz's lab-clean lager house: soft Alpine water she built herself, stacked horizontal lagering tanks, a release-party events room.",
		"bh": 50, "water": "soft", "layout": "side",
		"brewery": [16, 12], "taproom": [10, 10],
		"fv": [["fv", 50, 4], ["fvh", 60, 4]], "bbt": [50, 2],
		"extras": {},
		"exterior": "modern", "bar": "modern", "taps": 16, "seats": 70,
		"wall": "#eeeeea", "trim": "#2f6fa8", "floor": "#dfe6ea",
		"paint": {"body": ["#f6f7f8", F_GLOSS], "trim": ["#2f6fa8", F_METALLIC], "fit": ["#ffffff", F_POLISHED]},
		"craft": 75, "aff": {"crisp": 5, "hoppy": 2, "farmhouse": 0, "dark": -2, "strong": -2, "sour": -3, "other": -2},
		"sig": {"Czech FEST": 3},
		"greeting": ["Plan A is a perfect Czech pils. Plan B is also a perfect Czech pils.",
			"We test the water twice a day. Some people call that obsessive. I call it Tuesday."],
	},
	{
		"id": "neon_bee", "name": "Neon Bee Brewing", "council": true,
		"pack": ["can"],
		"custom": {"floor": "slate", "bartop": "zinc"},
		"brewer": "Hipster Warwick", "borough": "The Heights",
		"blurb": "The hype house. Matte-black and electric-yellow tanks behind a glass wall, Haze Hollow water, and a taproom with a line out the door.",
		"bh": 50, "water": "round", "layout": "glass_front",
		"brewery": [14, 12], "taproom": [14, 12],
		"fv": [["fv", 100, 6], ["fv", 50, 2]], "bbt": [100, 2],
		"extras": {"pallets": 2},
		"exterior": "modern", "bar": "modern", "taps": 24, "seats": 120,
		"wall": "#1a1a1d", "trim": "#f5e400", "floor": "#2a2a30",
		"paint": {"body": ["#121214", F_MATTE], "trim": ["#f5e400", F_PEARL], "fit": ["#ffffff", F_CHROME]},
		"craft": 76, "aff": {"hoppy": 5, "dark": 2, "strong": 0, "crisp": -3, "sour": -1, "farmhouse": -2, "other": 0},
		"sig": {"Hazy FEST": 3, "Pale FEST": 8},
		"greeting": ["Origami's dry-hopped three times. Four, if I'm in a mood. I'm always in a mood.",
			"You see the tanks? Matte black, electric yellow. People drive here to take pictures of tanks."],
	},
	{
		"id": "dock_dunkel", "name": "Dock & Dunkel", "council": false,
		"pack": ["bottle"],
		"custom": {"bartop": "copper"},
		"brewer": "Ingrid Haas", "brewer_role": "Braumeisterin", "borough": "Crystal Oasis",
		"blurb": "A lakeside German house: horizontal lager tanks, an open-top hefe fermenter and a beer garden that fills every summer weekend.",
		"bh": 50, "water": "round", "layout": "side",
		"brewery": [14, 12], "taproom": [10, 8],
		"fv": [["fvh", 60, 4], ["fv", 50, 3]], "bbt": [50, 2],
		"extras": {"barrels": 4},
		"exterior": "pub", "bar": "pub", "taps": 10, "seats": 80,
		"wall": "#5b4632", "trim": "#2d5a3a", "floor": "#b9b2a4",
		"paint": {"body": ["#2d5a3a", F_SATIN], "trim": ["#efe6cf", F_GLOSS], "fit": ["#c87a46", F_METALLIC]},
		"craft": 74, "aff": {"crisp": 4, "dark": 1, "strong": 0, "hoppy": -2, "farmhouse": -1, "sour": -4, "other": 0},
		"sig": {"OktoFEST": 2},
		"look": {"body": "fem", "skin": "#f1cfb2", "hair": "ponytail", "hair_color": "#c99a4b", "hat": "none",
			"beard": "none", "beard_color": "match", "highlight": "streaks", "acc": "none", "outfit": "bibapron",
			"shirt": "#efe6cf", "apron": "#2d5a3a", "pants": "#3b2f24", "shoes": "#2a1d14", "accent": "#c87a46"},
		"greeting": ["Märzen takes patience. Six weeks cold. No shortcuts. Prost.",
			"The lake keeps the garden cool. The beer keeps the people warm."],
	},
	{
		"id": "shift_change", "name": "Shift Change Brewing", "council": false,
		"pack": ["can"],
		"custom": {"floor": "concrete", "bartop": "zinc"},
		"brewer": "Big Lou Kowalski", "brewer_role": "Head Brewer", "borough": "Clonewood",
		"blurb": "An old factory floor turned brewpub: one long row of tanks, ambers and porters for the after-work crowd.",
		"bh": 50, "water": "city", "layout": "side",
		"brewery": [14, 12], "taproom": [12, 10],
		"fv": [["fv", 50, 6]], "bbt": [50, 2],
		"extras": {"pallets": 2},
		"exterior": "industrial", "bar": "industrial", "taps": 14, "seats": 110,
		"wall": "#6a6f73", "trim": "#e8701c", "floor": "#8f9498",
		"paint": {"body": ["#e8701c", F_MATTE], "trim": ["#3c4045", F_MATTE], "fit": ["#ffffff", F_STAINLESS]},
		"craft": 77, "aff": {"dark": 3, "strong": 1, "crisp": 0, "hoppy": 0, "farmhouse": -2, "sour": -4, "other": 0},
		"sig": {},
		"look": {"body": "broad", "skin": "#d9a27a", "hair": "buzz", "hair_color": "#3a2a20", "hat": "none",
			"beard": "full", "beard_color": "match", "highlight": "none", "acc": "none", "outfit": "workjacket",
			"shirt": "#e8701c", "apron": "#3c4045", "pants": "#2e3540", "shoes": "#3a2a1a", "accent": "#f2c400"},
		"greeting": ["Whistle blows at five, taps open at five-oh-one.",
			"Amber, brown, porter. Beer for people who worked for it."],
	},
	{
		"id": "multiple_of_sins", "name": "Multiple of Sins", "council": true,
		"pack": ["can"],
		"custom": {"bartop": "copper"},
		"brewer": "Taproom Ron", "borough": "Vista Point",
		"blurb": "Ron's cozy neighbourhood pub brewery: oxblood and brass tanks, a few porter barrels, regulars who've had the same stool for ten years.",
		"bh": 15, "water": "city", "layout": "side",
		"brewery": [11, 10], "taproom": [8, 8],
		"fv": [["fv", 15, 4], ["fvs", 30, 2]], "bbt": [15, 2],
		"extras": {"barrels": 6},
		"exterior": "pub", "bar": "pub", "taps": 10, "seats": 48,
		"wall": "#4a3a2e", "trim": "#b08a3e", "floor": "#a38d7a",
		"paint": {"body": ["#6e1f24", F_SATIN], "trim": ["#b08a3e", F_METALLIC], "fit": ["#ffffff", F_BRUSHED]},
		"craft": 81, "aff": {"hoppy": 4, "dark": 4, "strong": 2, "crisp": 0, "farmhouse": -1, "sour": -4, "other": 0},
		"sig": {"Irish FEST": 4},
		"greeting": ["Pull up a stool. That one wobbles — it's tradition.",
			"Good beer's mostly patience and clean hoses. The rest is listening."],
	},
	{
		"id": "single_cell_sharks", "name": "Single Cell Sharks", "council": true,
		"pack": ["can"],
		"custom": {"floor": "terrazzo"},
		"brewer": "Hipster Thuban", "borough": "The Heights",
		"blurb": "More taproom than brewery: a cramped 15 BBL with slushy machines, holographic pink tanks and murals on every wall.",
		"bh": 15, "water": "city", "layout": "glass_front",
		"brewery": [9, 7], "taproom": [16, 12],
		"fv": [["fv", 15, 4], ["fv", 30, 1]], "bbt": [15, 2],
		"extras": {"blend_tank": 1},
		"exterior": "industrial", "bar": "modern", "taps": 30, "seats": 140,
		"wall": "#2b2f3a", "trim": "#ff3fa4", "floor": "#3a3f4a",
		"paint": {"body": ["#6d7680", F_GLOSS], "trim": ["#ff3fa4", F_HOLO], "fit": ["#14b8b0", F_GLOSS]},
		"craft": 78, "aff": {"sour": 4, "dark": 3, "other": 3, "hoppy": 2, "crisp": -3, "farmhouse": -2, "strong": 0},
		"sig": {"Pumpkin FEST": 5, "Sweetheart Sour FEST": 1},
		"greeting": ["Flavor is a marketing problem. I solved it.",
			"New can drops Friday. You didn't hear it from me. You heard it from everybody."],
	},
	{
		"id": "moon_lit_path", "name": "Moon Lit Path Brewery", "council": true,
		"pack": ["bottle"],
		"custom": {"bartop": "copper"},
		"brewer": "Dashiell 'Dash' Okonkwo", "borough": "Crystal Oasis",
		"blurb": "Dash's restaurant brewery: a small brewhouse beside an open kitchen, midnight-blue and gold tanks, and a dining room that books out weeks ahead.",
		"bh": 15, "water": "city", "layout": "glass_front",
		"brewery": [9, 8], "taproom": [14, 12],
		"fv": [["fv", 15, 3], ["fvs", 15, 2]], "bbt": [15, 1],
		"extras": {"barrels": 4},
		"exterior": "deco", "bar": "deco", "taps": 12, "seats": 96,
		"wall": "#151515", "trim": "#c9a447", "floor": "#2a2c38",
		"paint": {"body": ["#1b2140", F_PEARL], "trim": ["#c9a447", F_SATIN], "fit": ["#c87a46", F_METALLIC]},
		"craft": 80, "aff": {"farmhouse": 4, "strong": 3, "sour": 2, "other": 2, "dark": 0, "hoppy": -1, "crisp": -1},
		"sig": {"Xmas FEST": 4},
		"greeting": ["Beer is a course, not a side. Sit — I'll bring you something that goes with it.",
			"The tripel loves the short rib. Trust me, I've introduced them."],
	},
	{
		"id": "lonely_cloud", "name": "Lonely Cloud Brewing Co", "council": true,
		"pack": ["bottle"],
		"brewer": "Farmer Otis", "borough": "Maple Meadows",
		"blurb": "A second-hand 15 BBL in a farm shed, a barrel barn twice its size, Pacific Bitter water from his own well, and a farm-stand taproom.",
		"bh": 15, "water": "gypsum", "layout": "window",
		"brewery": [9, 8], "taproom": [3, 4],
		"fv": [["fv", 15, 3]], "bbt": [15, 1],
		"annex": {"kind": "barrel_room", "size": [10, 8], "barrels": 40},
		"extras": {},
		"exterior": "rustic", "bar": "rustic", "taps": 4, "seats": 12,
		"wall": "#6b4a32", "trim": "#8fb3c9", "floor": "#9a8f80",
		"paint": {"body": ["#ffffff", F_STAINLESS], "trim": ["#8fb3c9", F_MATTE], "fit": ["#ffffff", F_STAINLESS]},
		"craft": 77, "aff": {"hoppy": 5, "dark": 4, "strong": 3, "crisp": -2, "farmhouse": -1, "sour": -4, "other": -2},
		"sig": {"Big FEST": 6, "Wet Hop FEST": 2},
		"greeting": ["Hops are out back. Barrels are in the barn. Beer's whatever's left.",
			"Well water. My well. Don't ask what's in it, it's rocks."],
	},
	{
		"id": "dangerous_irresponsible", "name": "Dangerous and Irresponsible", "council": true,
		"pack": ["bottle750"],
		"brewer": "Wren", "borough": "Vista Point",
		"blurb": "Wren's wild cellar: a coolship loft open to the ridge air, foeders, a barrel cellar, Alpine spring water and a tiny bottle shop.",
		"bh": 15, "water": "soft", "layout": "window",
		"brewery": [8, 8], "taproom": [4, 4],
		"fv": [["fv", 15, 2]], "bbt": [15, 1],
		"annex": {"kind": "coolship_loft", "size": [10, 10], "barrels": 30, "foeders": 4, "coolship": 1},
		"extras": {},
		"exterior": "barrel", "bar": "barrel", "taps": 6, "seats": 16,
		"wall": "#2e2420", "trim": "#8d8f91", "floor": "#7d736a",
		"paint": {"body": ["#33363a", F_MATTE], "trim": ["#c8cbcd", F_BRUSHED], "fit": ["#ffffff", F_STAINLESS]},
		"craft": 77, "aff": {"sour": 5, "farmhouse": 4, "strong": 0, "crisp": 0, "hoppy": -2, "dark": -3, "other": -1},
		"sig": {"Sweetheart Sour FEST": 4},
		"greeting": ["The coolship's open tonight if the wind stays west. You're welcome to watch. Quietly.",
			"It's not dangerous. It's patient. The name was a joke that stuck."],
	},
	{
		"id": "some_last_name", "name": "Some Last Name Brewing", "council": true,
		"pack": ["can"],
		"brewer": "Gus 'Keller' Marlow", "borough": "Clonewood",
		"blurb": "Gus's garage brewery: horizontal lager tanks stacked three high, the only unpainted tanks in town — polished to a mirror — and a garage-door bar.",
		"bh": 15, "water": "city", "layout": "window",
		"brewery": [7, 10], "taproom": [3, 5],
		"fv": [["fvh", 15, 6], ["fv", 15, 2]], "bbt": [15, 1],
		"extras": {},
		"exterior": "industrial", "bar": "industrial", "taps": 6, "seats": 14,
		"wall": "#7a7f85", "trim": "#c0c4c8", "floor": "#b4b8bc",
		"paint": {"body": ["#ffffff", F_STAINLESS], "trim": ["#ffffff", F_STAINLESS], "fit": ["#ffffff", F_STAINLESS]},
		"craft": 81, "aff": {"crisp": 5, "hoppy": -1, "dark": -2, "strong": -3, "farmhouse": -2, "sour": -5, "other": -3},
		"sig": {"Lager FEST": 4, "Kölsch FEST": 2},
		"greeting": ["Town water, clean yeast, cold patience. A light lager has nowhere to hide.",
			"Name's on the sign because I couldn't think of a better one. Still can't."],
	},
	{
		"id": "velvet_rope", "name": "Velvet Rope Brewing", "council": false,
		"pack": ["bottle"],
		"custom": {"floor": "slate", "bartop": "rose_gold"},
		"brewer": "Sloane Archer", "brewer_role": "Founder", "borough": "Crystal Oasis",
		"blurb": "Exclusive barrel-aged stouts: a tiny brewhouse, a huge barrel vault, Deepstone Dark water, and a reservation-only lounge.",
		"bh": 15, "water": "limestone", "layout": "side",
		"brewery": [6, 7], "taproom": [6, 5],
		"fv": [["fv", 15, 3], ["fvs", 30, 1]], "bbt": [15, 1],
		"annex": {"kind": "barrel_room", "size": [6, 4], "barrels": 48},
		"extras": {},
		"exterior": "deco", "bar": "deco", "taps": 6, "seats": 24,
		"wall": "#1d1416", "trim": "#d9a08a", "floor": "#3a2d33",
		"paint": {"body": ["#3b1f3a", F_SOFT], "trim": ["#d9a08a", F_METALLIC], "fit": ["#ffffff", F_POLISHED]},
		"craft": 74, "aff": {"dark": 5, "strong": 4, "sour": -2, "crisp": -4, "hoppy": -3, "farmhouse": -2, "other": 0},
		"sig": {},
		"look": {"body": "slim", "skin": "#8d5a3b", "hair": "bob", "hair_color": "#120c0a", "hat": "none",
			"beard": "none", "beard_color": "match", "highlight": "sheen", "acc": "earring", "outfit": "blouse",
			"shirt": "#3b1f3a", "apron": "#1d1416", "pants": "#141014", "shoes": "#0e0a0a", "accent": "#d9a08a"},
		"greeting": ["You're on the list? Of course you are. Everyone's on the list eventually.",
			"Twenty-two months in bourbon oak. It's not a beer, it's an appointment."],
	},
	{
		"id": "quiet_hours", "name": "Quiet Hours", "council": false,
		"pack": ["bottle"],
		"brewer": "Anselm Duval", "brewer_role": "Brewer", "borough": "Vista Point",
		"blurb": "Abbey-style Belgians on the ridge: stubby fermenters, a bottle-conditioning room, Alpine spring water and a hushed tasting hall.",
		"bh": 15, "water": "soft", "layout": "side",
		"brewery": [9, 8], "taproom": [6, 8],
		"fv": [["fvs", 15, 4]], "bbt": [15, 1],
		"extras": {"bottle_pallets": 3},
		"exterior": "rustic", "bar": "rustic", "taps": 6, "seats": 36,
		"wall": "#8b8378", "trim": "#e9e2d0", "floor": "#a59d92",
		"paint": {"body": ["#8f8b86", F_SATIN], "trim": ["#ece6d6", F_MATTE], "fit": ["#ffffff", F_BRUSHED]},
		"craft": 75, "aff": {"farmhouse": 4, "strong": 4, "crisp": 1, "sour": 0, "dark": -2, "hoppy": -3, "other": 0},
		"sig": {},
		"look": {"body": "masc", "skin": "#e3b48e", "hair": "receding", "hair_color": "#c9c4ba", "hat": "none",
			"beard": "full", "beard_color": "match", "highlight": "none", "acc": "none", "outfit": "barncoat",
			"shirt": "#6b5a48", "apron": "#ece6d6", "pants": "#3b342c", "shoes": "#2a221a", "accent": "#8f8b86"},
		"greeting": ["We keep our voices down here. The yeast work harder in the quiet.",
			"The tripel bottle-conditions for eight weeks. Patience is the recipe."],
	},
	{
		"id": "barn_again", "name": "Barn Again Brewing", "council": false,
		"pack": ["can"],
		"brewer": "Junie Mae Holt", "brewer_role": "Owner", "borough": "Maple Meadows",
		"blurb": "A family farm reopened as a brewery: tanks in the old dairy barn, a hayloft taproom and a lawn full of picnic blankets.",
		"bh": 15, "water": "city", "layout": "side",
		"brewery": [10, 10], "taproom": [10, 8],
		"fv": [["fv", 15, 4]], "bbt": [15, 1],
		"extras": {"barrels": 4},
		"exterior": "rustic", "bar": "rustic", "taps": 8, "seats": 70,
		"wall": "#7a2f24", "trim": "#efe6cf", "floor": "#a28f78",
		"paint": {"body": ["#b2321f", F_GLOSS], "trim": ["#efe6cf", F_GLOSS], "fit": ["#ffffff", F_STAINLESS]},
		"craft": 76, "aff": {"other": 4, "farmhouse": 2, "strong": 1, "crisp": 0, "hoppy": 0, "dark": 0, "sour": -2},
		"sig": {},
		"look": {"body": "fem", "skin": "#f0c8a6", "hair": "curls", "hair_color": "#a4502a", "hat": "seedcap",
			"beard": "none", "beard_color": "match", "highlight": "tips", "acc": "freckles", "outfit": "flannel",
			"shirt": "#b2321f", "apron": "#efe6cf", "pants": "#35506e", "shoes": "#5a3a22", "accent": "#e3c15a"},
		"greeting": ["Grandpa milked cows in here. Now we milk pumpkins. Don't think about it too hard.",
			"Grab a blanket, the lawn's free. The beer's not, but it's close."],
	},
	{
		"id": "tap_and_copy", "name": "Tap & Copy Brewhouse", "council": false,
		"brewer": "Craig Fennimore", "brewer_role": "Regional Brewer", "borough": "The Heights",
		"blurb": "The chain brewpub: a glass-box 15 BBL in the middle of a big restaurant, identical in every city it's in.",
		"bh": 15, "water": "city", "layout": "glass_box",
		"brewery": [10, 6], "taproom": [18, 13],
		"fv": [["fv", 15, 6], ["fv", 30, 2]], "bbt": [15, 3],
		"extras": {},
		"exterior": "modern", "bar": "modern", "taps": 16, "seats": 150,
		"wall": "#cfd4cf", "trim": "#2f6b4a", "floor": "#c4c9c4",
		"paint": {"body": ["#2f6b4a", F_SATIN], "trim": ["#f3f3ef", F_SATIN], "fit": ["#ffffff", F_BRUSHED]},
		"craft": 75, "aff": {"hoppy": 1, "crisp": 1, "dark": 0, "strong": 0, "farmhouse": 0, "sour": -2, "other": 0},
		"sig": {},
		"look": {"body": "masc", "skin": "#f2c7a5", "hair": "fade", "hair_color": "#5a4030", "hat": "none",
			"beard": "stubble", "beard_color": "match", "highlight": "none", "acc": "none", "outfit": "printshirt",
			"shirt": "#2f6b4a", "apron": "#f3f3ef", "pants": "#2a2f2a", "shoes": "#1c1c1c", "accent": "#f3f3ef"},
		"greeting": ["Recipe comes from head office. I just make it the same as forty other guys.",
			"Welcome to Tap & Copy, where every location is your location."],
	},
	{
		"id": "odd_chirping", "name": "Odd Chirping Brewing", "council": true,
		"brewer": "Brad", "borough": "Maple Meadows",
		"blurb": "Brad's 5 BBL chaos: second-hand tanks in every colour, an old foeder, honey and fruit everywhere, and a yard full of chickens.",
		"bh": 5, "water": "city", "layout": "side",
		"brewery": [6, 6], "taproom": [6, 6],
		"fv": [["fv", 5, 3], ["fvs", 5, 1]], "bbt": [5, 1],
		"extras": {"barrels": 6, "foeders": 1, "mismatched": true},
		"exterior": "rustic", "bar": "barrel", "taps": 8, "seats": 30,
		"wall": "#6f5a3a", "trim": "#d3a83a", "floor": "#a8977b",
		"paint": {"body": ["#7fa37a", F_GLOSS], "trim": ["#c87a46", F_METALLIC], "fit": ["#d3a83a", F_MATTE]},
		"craft": 78, "aff": {"farmhouse": 5, "sour": 3, "other": 2, "dark": 1, "strong": 0, "hoppy": -1, "crisp": -3},
		"sig": {"Harvest FEST": 6},
		"greeting": ["That one's honey, that one's rye, that one's — honestly I forgot. Try it!",
			"The chickens eat the spent grain. The spent grain makes better eggs. Circle of life, man."],
	},
	{
		"id": "small_batch_big_talk", "name": "Small Batch, Big Talk", "council": false,
		"pack": ["can"],
		"brewer": "Jace Kim", "brewer_role": "Founder", "borough": "The Heights",
		"blurb": "A nano IPA chaser: 5 BBL tanks wherever they fit, gypsum salts in everything, stickers on everything else.",
		"bh": 5, "water": "gypsum", "layout": "side",
		"brewery": [5, 6], "taproom": [5, 6],
		"fv": [["fv", 5, 2], ["fv", 15, 1]], "bbt": [5, 1],
		"extras": {},
		"exterior": "industrial", "bar": "industrial", "taps": 8, "seats": 20,
		"wall": "#3a3d36", "trim": "#a8e02a", "floor": "#6d7266",
		"paint": {"body": ["#a8e02a", F_MATTE], "trim": ["#151515", F_MATTE], "fit": ["#ffffff", F_STAINLESS]},
		"craft": 72, "aff": {"hoppy": 5, "dark": -3, "strong": -3, "crisp": -4, "farmhouse": -3, "sour": -3, "other": -3},
		"sig": {},
		"look": {"body": "slim", "skin": "#e9c29c", "hair": "undercut", "hair_color": "#151515", "hat": "none",
			"beard": "none", "beard_color": "match", "highlight": "tips", "acc": "shades", "outfit": "printshirt",
			"shirt": "#a8e02a", "apron": "#151515", "pants": "#1f2a3a", "shoes": "#f2f2f2", "accent": "#a8e02a"},
		"greeting": ["Five barrels. Fifty thousand followers. Do the math.",
			"Triple dry-hopped, double gypsum, zero apologies."],
	},
]

static var _by_id: Dictionary = {}
static var _by_name: Dictionary = {}

static func _index() -> void:
	if not _by_id.is_empty():
		return
	for b in BREWERIES:
		_by_id[b["id"]] = b
		_by_name[b["name"]] = b

static func all() -> Array:
	return BREWERIES

static func names() -> Array:
	var out: Array = []
	for b in BREWERIES:
		out.append(b["name"])
	return out

static func by_id(id: String) -> Dictionary:
	_index()
	return _by_id.get(id, {})

static func by_name(n: String) -> Dictionary:
	_index()
	return _by_name.get(n, {})

static func brewer_of(brewery_name: String) -> String:
	return str(by_name(brewery_name).get("brewer", ""))

static func is_council(brewery_name: String) -> bool:
	return bool(by_name(brewery_name).get("council", false))

## Is this brewery open yet? The 9 non-council breweries open one by one
## (BreweryOpenings sets "opened"); entries without the flag are open.
static func is_open(b: Dictionary) -> bool:
	return bool(b.get("opened", true))

static func is_open_name(brewery_name: String) -> bool:
	var b := by_name(brewery_name)
	return not b.is_empty() and is_open(b)

## Every brewery that's open today (fests, the car list, the brewers list).
static func open_breweries() -> Array:
	return BREWERIES.filter(func(b): return is_open(b))

## The 3-zone TankPaint dict for a brewery.
static func paint_for(b: Dictionary) -> Dictionary:
	var out := {}
	var p: Dictionary = b.get("paint", {})
	for z in ["body", "trim", "fit"]:
		var e: Array = p.get(z, ["#ffffff", 0])
		var c := Color(str(e[0]))
		out[z] = {"c": [c.r, c.g, c.b], "f": int(e[1])}
	return out

## A ready-to-render look for a non-council head brewer (council brewers use
## NpcAppearances). null if the entry has none.
static func look_for(b: Dictionary) -> CharacterAppearance:
	var r: Dictionary = b.get("look", {})
	if r.is_empty():
		return null
	var a := CharacterAppearance.new()
	a.body = r["body"]
	a.skin_color = Color(r["skin"])
	a.hairstyle = r["hair"]
	a.hat = r["hat"]
	a.facial_hair = r["beard"]
	a.accessory = r["acc"]
	a.outfit = r["outfit"]
	a.hair_color = Color(r["hair_color"])
	a.beard_matches_hair = true
	a.highlight_style = r["highlight"]
	a.highlight_auto = true
	a.shirt_color = Color(r["shirt"])
	a.apron_color = Color(r["apron"])
	a.pants_color = Color(r["pants"])
	a.shoe_color = Color(r["shoes"])
	a.accent_color = Color(r["accent"])
	return a

static func water_name(b: Dictionary) -> String:
	return Waters.water_name(str(b.get("water", "city")))

## This brewery's beer for a fest: the best of the fest's styles once craft,
## style-family affinity, the fest signature and WATER are counted.
## Returns { score, style, water_adj }.
static func fest_rating(b: Dictionary, fest_name: String, styles: Array) -> Dictionary:
	var craft := float(b.get("craft", 75.0))
	var aff: Dictionary = b.get("aff", {})
	var sig := float((b.get("sig", {}) as Dictionary).get(fest_name, 0.0))
	var water := str(b.get("water", "city"))
	var best := -999.0
	var best_style := ""
	var best_w := 0.0
	for s in styles:
		var style := str(s)
		var fam := StyleSimilarity.family_of(style)
		var m := Waters.match_for(water, style)
		var w := WATER_RIGHT if m > 0 else (WATER_WRONG if m < 0 else 0.0)
		# A newly opened brewery is still finding its feet ("rookie", set by BreweryOpenings).
		var sc := craft + float(aff.get(fam, aff.get("other", 0.0))) + sig + w - float(b.get("rookie", 0.0))
		if sc > best:
			best = sc
			best_style = style
			best_w = w
	return {"score": best, "style": best_style, "water_adj": best_w}
