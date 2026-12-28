# forest_life.gd — autoload ForestLife: living forest, step 3 (user 12-02 "start step 3").
# Things to find in the gaps between jobs, and things that happen while you're away.
#
# FINDS (fixed spots, picked from the ground map so they always land somewhere sensible):
#   • 4 wild hop vines — take a cutting (spring–fall) and its genetics join the hop
#     nursery as a WILD parent (NurseryState.wild_cultivars): tough, odd notes, unstable.
#   • 2 wild bee hives — take some honey (the hive stays) or all of it (they swarm off
#     until spring). Honey is a FruitDB sugar → the still makes honey shine.
#   • the OG's old camp: a carved trail marker points off the farm trail to it; his
#     logbook pages + a rusted keg (scrap) — and beside it a collapsed mine adit: dig out
#     the rubble and it's a back way into the cave's mouth.
#   • a hunting stand (climb it: the view opens right out) and an old orchard
#     (apple + pear trees).
# EVENTS (rolled each night, applied when you next walk in):
#   • windstorms (some rainy spring/fall days, summer thunderstorms, winter snow
#     storms) blow trees down. A windfall is free wood — saw it up — but one lying
#     across a trail BLOCKS it (fewer hikers) until you clear it. Left alone, a
#     windfall rots away in ROT_DAYS.
#   • a beaver builds a dam on a brook over a week (a new crossing + a pond behind it)
#     and gnaws down trees near it. Tear the dam out for sticks; he'll be back.
# The scene side is forest_life_layer.gd. Save key "forest_life".
extends Node

signal changed

const FL_SEED := 20261203

# ── the finds ────────────────────────────────────────────────────────────────
# zone = ForestGround.ZONES id; ground = acceptable ForestGround.G kinds;
# near = [other find id, min px, max px]; trail = [min, max] px from any trail.
const FINDS: Dictionary = {
	"hop_ridge":  {"kind": "hop",    "name": "Wild hop vine",        "zone": "ridge",     "ground": [0, 1, 2], "trail": [180.0, 900.0]},
	"hop_creek":  {"kind": "hop",    "name": "Wild hop vine",        "zone": "meadow",    "ground": [1, 2, 0], "trail": [160.0, 900.0], "water": 260.0},
	"hop_glade":  {"kind": "hop",    "name": "Wild hop vine",        "zone": "glade",     "ground": [1, 0, 2], "trail": [160.0, 900.0]},
	"hop_marsh":  {"kind": "hop",    "name": "Wild hop vine",        "zone": "marsh",     "ground": [2, 1, 0], "trail": [160.0, 5000.0]},
	"hive_old":   {"kind": "hive",   "name": "Wild bees (old oak)",  "zone": "oldgrowth", "ground": [0],       "trail": [200.0, 2000.0]},
	"hive_meadow":{"kind": "hive",   "name": "Wild bees (dead snag)","zone": "meadow",    "ground": [1, 0],    "trail": [200.0, 2000.0]},
	"old_mine":   {"kind": "mine",   "name": "Collapsed mine",       "zone": "boulders",  "ground": [4, 0],    "trail": [260.0, 1200.0]},
	"og_camp":    {"kind": "camp",   "name": "An old camp",          "zone": "boulders",  "ground": [0, 1, 4], "near": ["old_mine", 150.0, 380.0]},
	"og_marker":  {"kind": "marker", "name": "Carved trail marker",  "zone": "",          "ground": [0, 1, 2, 4], "trail": [70.0, 140.0], "near": ["og_camp", 300.0, 1400.0]},
	"stand":      {"kind": "stand",  "name": "Hunting stand",        "zone": "glade",     "ground": [1, 2],    "trail": [200.0, 1200.0]},
	"orchard":    {"kind": "orchard","name": "Old orchard",          "zone": "home",      "ground": [1, 0],    "trail": [140.0, 1500.0], "still": 900.0},
}
const FIND_ORDER: Array = ["old_mine", "og_camp", "og_marker", "hop_ridge", "hop_creek", "hop_glade", "hop_marsh",
		"hive_old", "hive_meadow", "stand", "orchard"]
const FIND_GAP := 500.0               # finds this far apart (except the near-pairs)

# ── the places ───────────────────────────────────────────────────────────────
# Four landmarks, one to a corner of the forest, at fixed spots. They are NOT in
# FIND_ORDER on purpose: the finds and the wild plants are placed round that list, so
# a new entry there would move things about in everybody's saves.
#   giant  the oldest oak in the forest. Its bark carries wild yeast: swab it.
#   tower  an old fire lookout: the biggest view this side of the range.
#   ruin   a settlers' brewhouse. A copper kettle to haul home, and a slate of which
#          water they used for which beer (read from Waters.TYPES, so it matches scoring).
#   dock   a boardwalk out over Reed pond, where sweet gale grows (a gruit herb).
const PLACES: Dictionary = {
	"giant": {"name": "The Old Giant",        "pos": Vector2(7950, 2720), "r": 230.0, "item": "wild_yeast_culture", "n": 2, "days": 28, "minutes": 20.0},
	"tower": {"name": "Fire tower",           "pos": Vector2(9250, 1560), "r": 170.0},
	"ruin":  {"name": "Settlers' brewhouse",  "pos": Vector2(2950, 2250), "r": 210.0, "item": "copper", "n": 4, "minutes": 60.0},
	"dock":  {"name": "Pond dock",            "pos": Vector2(7350, 5492), "r": 110.0, "item": "wild_herbs", "n": 2, "days": 21, "minutes": 30.0},
}
const TOWER_FOOT := Vector2(0, 82)    # the ladder's foot, from the tower: stand here for the view

# ── wild hops: each vine its own genetics (Cultivar genes + notes) ──────────
const WILD_HOPS: Dictionary = {
	"hop_ridge": {"name": "Ridge Wild",     "alpha": 6.5, "aroma": 55.0, "season": 3, "hardiness": 0.55,
			"notes": [["pine", 1.0], ["resin", 0.65], ["herbal", 0.4]], "blurb": "Climbing a dead pine up on the ridge. Sticky, piney cones."},
	"hop_creek": {"name": "Creekbank Wild", "alpha": 4.0, "aroma": 62.0, "season": 1, "hardiness": 0.5,
			"notes": [["mint", 1.0], ["herbal", 0.65], ["floral", 0.4]], "blurb": "Tangled in the willows by the creek. Smells cool, like mint."},
	"hop_glade": {"name": "Glade Wild",     "alpha": 5.0, "aroma": 70.0, "season": 2, "hardiness": 0.45,
			"notes": [["berry", 1.0], ["floral", 0.65], ["spicy", 0.25]], "blurb": "Up a fence post at the old glade. The cones smell of wild berries."},
	"hop_marsh": {"name": "Marsh Wild",     "alpha": 3.5, "aroma": 58.0, "season": 1, "hardiness": 0.6,
			"notes": [["earthy", 1.0], ["moss", 0.65], ["white_grape", 0.25]], "blurb": "Sprawling over the reeds at the marsh edge. Earthy, with a strange grapey lift."},
}
const WILD_YIELD := 55.0              # wild vines crop light …
const WILD_HSI := 70.0                # … don't store as well …
const WILD_GROW := 88.0               # … but grow like weeds
const WILD_INSTABILITY := 0.35        # and their offspring scatter
const CUT_MINUTES := 30.0

# ── bees ─────────────────────────────────────────────────────────────────────
const HONEY_SOME := 6.0               # lb — the hive stays
const HONEY_ALL := 15.0               # lb — they swarm off
const HONEY_REFILL_DAYS := 21
const HIVE_GONE_DAYS := 90            # after taking it all (back next spring-ish)
const HONEY_MINUTES := 40.0
const HONEY_ITEM := "honey"

# ── the OG's camp + the mine ─────────────────────────────────────────────────
const KEG_SCRAP: Dictionary = {"iron_hoop": 2, "steel_sheet": 1}
const MINE_MINUTES := 180.0
const MINE_CAVE_SPAWN := Vector2(1692, 2108)   # the cave's mouth (outside.tscn's cave door spawn)
const LOG_PAGES: Array = [
	"…third trip down this week. The cold air off the lower gallery smells of bread and green apples. Something lives down there. Brought a swab back.",
	"…the plates took. A yeast nobody's named. It ferments slow and dry and leaves a little peach behind. Told R. he wouldn't believe me. He didn't.",
	"…dug out the old adit so I don't have to walk round by the brewery every time. Nobody uses these woods. Good. Collab day's coming — this is the beer for it.",
]

# ── storms + windfalls ───────────────────────────────────────────────────────
const STORM_CHANCE: Dictionary = {0: 0.15, 1: 0.3, 2: 0.2, 3: 0.35}   # of a stormy-weather day, by season
const STORM_TREES := [2, 5]           # trees down per storm
const WINDFALL_LEN := 130.0           # px a fallen trunk covers
const BLOCK_R := 34.0                 # trunk this close to a trail = blocked
const BLOCK_HIKERS := 0.4             # a blocked trail gets this share of its hikers
const CLEAR_MINUTES := 45.0
const ROT_DAYS := 75
const PENDING_MAX := 6

# ── the beaver ───────────────────────────────────────────────────────────────
const DAM_BUILD_DAYS := 7
const DAM_RETURN_DAYS := 20
const GNAW_EVERY := 5
const GNAW_R := 380.0
const DAM_TEAR_MINUTES := 60.0
const DAM_STICKS: Dictionary = {"oak_wood": 4, "cherry_wood": 2}
const DAM_HALF := 30.0

var cut_taken: Dictionary = {}        # hop find id → true
var hives: Dictionary = {}            # hive id → {"ready": day it's full again}
var camp: Dictionary = {}             # "keg": true (hauled), "read": true, "marker": true
var mine_cleared: bool = false
var pending_storms: Array = []        # [{day, n}] not yet seen in the scene
var windfalls: Array = []             # [{id, tree, x, y, ang, species, wood, n, day, blocks}]
var storm_news: Array = []            # days of storms you haven't been told about
var dam_start: int = -1               # day the beaver started (−1 = no beaver yet / torn out)
var dam_back: int = 0                 # day he'll be back after a tear-out
var gnaws_pending: int = 0
var gnawed: Array = []                # tree ids the beaver took
var places: Dictionary = {}           # place id → day it's worth gathering at again (−1 = once only, done)
var storm_test: int = -1              # tests: force today's storm roll (1) or calm (0)

func _ready() -> void:
	pass   # the night is rolled by EndDayHud._advance_offscene_day_systems (sleep doesn't emit day_changed)

func _tm():
	return get_node_or_null("/root/TimeManager")

func today() -> int:
	var tm = _tm()
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0

func season() -> int:
	var tm = _tm()
	return int(tm.current_season) if tm and tm.get("current_season") != null else 2

func _toast(t: String, sec: float = 3.0) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(t, sec)

func _spend(minutes: float) -> void:
	var tm = _tm()
	if tm and tm.get("_day_timer") != null:
		tm._day_timer += (minutes / 1440.0) * float(tm.REAL_SECONDS_PER_DAY)

# ── where the finds are ──────────────────────────────────────────────────────
static var _pos_cache: Dictionary = {}

static func find_pos(id: String) -> Vector2:
	if _pos_cache.is_empty():
		_place_finds()
	return _pos_cache.get(id, Vector2.INF)

static func _trail_dist(p: Vector2, routes: Array) -> float:
	var best := INF
	for r in routes:
		best = minf(best, ForestGround._dist_to_path(p, r))
	return best

static func _place_finds() -> void:
	ForestGround.ensure_built()
	var routes: Array = []
	for t in Trails.TRAILS:
		routes.append(Trails.TRAILS[t].path)
	var rng := RandomNumberGenerator.new()
	for id in FIND_ORDER:
		var f: Dictionary = FINDS[id]
		rng.seed = FL_SEED + hash(id)
		var rect := Rect2(140, 140, 9500, 5720)
		if str(f.zone) != "":
			for z in ForestGround.ZONES:
				if str(z.id) == str(f.zone):
					rect = (z.rect as Rect2).grow(-120.0)
		var best := Vector2.INF
		var best_score := -INF
		var loose := Vector2.INF   # dry, right ground, not crowded — trail / near rules waived
		for tries in 900:
			var p := Vector2(rng.randf_range(rect.position.x, rect.end.x), rng.randf_range(rect.position.y, rect.end.y))
			p = p.clamp(Vector2(160, 160), Vector2(9600, 5840))
			if ForestGround.is_special(p) or ForestGround.water_near(p, 90.0):
				continue
			if p.distance_to(Moonshine.STILL_POS) < float(f.get("still", 700.0)):
				continue
			var near_ok := true
			for s in Trails.SPRINGS:
				if p.distance_to(Trails.SPRINGS[s].pos) < 250.0:
					near_ok = false
			if not near_ok:
				continue
			if f.has("near"):
				var other: Vector2 = _pos_cache.get(str(f.near[0]), Vector2.INF)
				var d := p.distance_to(other)
				if other != Vector2.INF and (d < float(f.near[1]) or d > float(f.near[2])):
					continue
			var crowd := false
			for o in _pos_cache:
				if f.has("near") and str(o) == str(f.near[0]):
					continue
				if FINDS[o].has("near") and str(FINDS[o].near[0]) == id:
					continue
				if (_pos_cache[o] as Vector2).distance_to(p) < FIND_GAP:
					crowd = true
			if crowd:
				continue
			if loose == Vector2.INF and (f.ground as Array).has(ForestGround.ground_at(p, false)):
				loose = p
			var td := _trail_dist(p, routes)
			if f.has("trail") and (td < float(f.trail[0]) or td > float(f.trail[1])):
				continue
			if f.has("water") and not ForestGround.water_near(p, float(f.water)):
				continue
			var g: int = ForestGround.ground_at(p, false)
			var gi: int = (f.ground as Array).find(g)
			if gi < 0:
				continue
			var score := -float(gi) * 10.0 + rng.randf()   # first-choice ground wins
			if score > best_score:
				best_score = score
				best = p
			if gi == 0 and tries > 150:
				break
		if best == Vector2.INF:   # nothing fit every rule: somewhere dry of the right kind in the zone
			best = loose if loose != Vector2.INF else rect.get_center()
			push_warning("ForestLife: %s placed loosely at %s" % [id, str(best)])
		_pos_cache[id] = best

# ── wild hops ────────────────────────────────────────────────────────────────
func wild_cultivar(id: String) -> Cultivar:
	var w: Dictionary = WILD_HOPS[id]
	var cv := Cultivar.new()
	cv.id = "wild_" + id.trim_prefix("hop_")
	cv.working_name = str(w.name)
	cv.final_name = str(w.name)
	cv.released = true
	cv.is_landrace = true
	cv.stabilized = false
	cv.generation = 0
	cv.ideal_season = int(w.season)
	cv.hardiness = float(w.hardiness)
	cv.instability = WILD_INSTABILITY
	var notes: Array = []
	for n in w.notes:
		notes.append({"note": str(n[0]), "weight": float(n[1])})
	cv.note_profile = notes
	cv.genes = {
		"alpha": Cultivar._gene(float(w.alpha)), "aroma": Cultivar._gene(float(w.aroma)),
		"yield": Cultivar._gene(WILD_YIELD), "hsi": Cultivar._gene(WILD_HSI), "grow_speed": Cultivar._gene(WILD_GROW),
	}
	cv.ensure_genome()
	return cv

func cut_block_reason(id: String) -> String:
	if bool(cut_taken.get(id, false)):
		return "You've already got a cutting of this one growing at the nursery."
	if season() == 0:
		return "It's dormant — just dead bines in winter. Come back in spring."
	return ""

func take_cutting(id: String) -> String:
	var why := cut_block_reason(id)
	if why != "":
		return why
	var ns = get_node_or_null("/root/NurseryState")
	if ns == null or not ns.has_method("add_wild"):
		return "Nowhere to grow it on."
	ns.add_wild(wild_cultivar(id))
	cut_taken[id] = true
	_spend(CUT_MINUTES)
	changed.emit()
	return ""

# ── bees ─────────────────────────────────────────────────────────────────────
func hive_block_reason(id: String) -> String:
	if season() == 0:
		return "The bees are clustered for winter — leave them be."
	var h: Dictionary = hives.get(id, {})
	var ready: int = int(h.get("ready", 0))
	if bool(h.get("gone", false)) and today() < ready:
		return "Empty — the swarm left when you took it all. Bees may move back in by spring."
	if today() < ready:
		return "They're still filling it back up (about %d more days)." % (ready - today())
	return ""

## all = take everything (more honey, but they leave).
func take_honey(id: String, all: bool) -> float:
	if hive_block_reason(id) != "":
		return 0.0
	var lbs := HONEY_ALL if all else HONEY_SOME
	var took := lbs
	var c = get_node_or_null("/root/CarryState")
	if c and c.has_method("add"):
		took = c.add(HONEY_ITEM, lbs, false)
		if took < 0.5:
			_toast("No room to carry it — unload first.", 2.5)
			return 0.0
	else:
		var inv = get_node_or_null("/root/CraftingInventory")
		if inv:
			inv.add(HONEY_ITEM, int(lbs))
	hives[id] = {"ready": today() + (HIVE_GONE_DAYS if all else HONEY_REFILL_DAYS), "gone": all}
	_spend(HONEY_MINUTES)
	changed.emit()
	return took

# ── the OG's camp + the mine ─────────────────────────────────────────────────
func haul_keg() -> String:
	if bool(camp.get("keg", false)):
		return "Already hauled off."
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		for k in KEG_SCRAP:
			inv.add(str(k), int(KEG_SCRAP[k]))
	camp["keg"] = true
	_spend(30.0)
	changed.emit()
	return ""

func note_seen(what: String) -> void:
	if not bool(camp.get(what, false)):
		camp[what] = true
		changed.emit()

func clear_mine() -> String:
	if mine_cleared:
		return "It's already open."
	mine_cleared = true
	_spend(MINE_MINUTES)
	changed.emit()
	return ""

# ── the places ───────────────────────────────────────────────────────────────
func place_block_reason(id: String) -> String:
	var ready: int = int(places.get(id, 0))
	match id:
		"giant":
			if today() < ready:
				return "You've swabbed it lately. Give the bark %d more days." % (ready - today())
		"ruin":
			if ready < 0:
				return "The kettle's already gone home with you."
		"dock":
			if season() == 0:
				return "Bare twigs in winter. The leaves are back in spring."
			if today() < ready:
				return "Cut back hard. It needs %d more days to grow." % (ready - today())
	return ""

## Gather what this place has to give. "" = done, else why not.
func gather_place(id: String) -> String:
	var why := place_block_reason(id)
	if why != "":
		return why
	var pl: Dictionary = PLACES[id]
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		inv.add(str(pl.item), int(pl.n))
	places[id] = today() + int(pl.days) if pl.has("days") else -1
	_spend(float(pl.minutes))
	changed.emit()
	return ""

# ── weather: storms + rain ───────────────────────────────────────────────────
func _condition(day: int) -> int:
	var wm = get_node_or_null("/root/WeatherManager")
	if wm == null or not wm.has_method("_condition_for_day"):
		return -1
	return int(wm._condition_for_day(day, season()))

## Was there a windstorm on `day`? Some rainy days (snow days in winter) are stormy.
func storm_on(day: int) -> bool:
	if storm_test >= 0 and day == today():
		return storm_test == 1
	var c := _condition(day)
	var s := season()
	if not ((c == 0 and s != 0) or (c == 4 and s == 0)):
		return false
	var r := RandomNumberGenerator.new()
	r.seed = hash("storm:%d:%d" % [FL_SEED, day])
	return r.randf() < float(STORM_CHANCE.get(s, 0.2))

# ── windfalls ────────────────────────────────────────────────────────────────
func windfall(id: String) -> Dictionary:
	for w in windfalls:
		if str(w.id) == id:
			return w
	return {}

func windfall_age(w: Dictionary) -> int:
	return today() - int(w.day)

## Which trail (id) a trunk from a to b lies across ("" = none).
static func blocks_trail(a: Vector2, b: Vector2) -> String:
	for t in Trails.TRAILS:
		var path: Array = Trails.TRAILS[t].path
		for k in 6:
			var p := a.lerp(b, float(k) / 5.0)
			if ForestGround._dist_to_path(p, path) < BLOCK_R:
				return str(t)
	return ""

func trail_blocked(t: String) -> bool:
	for w in windfalls:
		if str(w.get("blocks", "")) == t:
			return true
	return false

## The scene calls this with the standing trees: storms you missed knock some down.
## trees: [{id, pos, species, wood, n, stage, zone}]. Returns the new windfalls.
func apply_storms(trees: Array) -> Array:
	var out: Array = []
	if pending_storms.is_empty() or trees.is_empty():
		return out
	var fs = get_node_or_null("/root/ForestState")
	for st in pending_storms:
		var r := RandomNumberGenerator.new()
		r.seed = hash("fall:%d:%d" % [FL_SEED, int(st.day)])
		var n: int = r.randi_range(int(STORM_TREES[0]), int(STORM_TREES[1]))
		var pool: Array = []
		for t in trees:
			if fs and fs.is_felled(str(t.id)):
				continue
			var w := 1.0 + float(t.stage) * 0.6   # big old trees go first
			if str(t.zone) in ["ridge", "crag"]:
				w *= 2.0                           # exposed
			if int(t.stage) == 0:
				w = 0.0
			pool.append([t, w])
		for i in n:
			var tot := 0.0
			for pw in pool:
				tot += float(pw[1])
			if tot <= 0.0:
				break
			var roll := r.randf() * tot
			for pi in pool.size():
				roll -= float(pool[pi][1])
				if roll <= 0.0:
					var t: Dictionary = pool[pi][0]
					pool.remove_at(pi)
					var ang := r.randf_range(-0.6, 0.6) + (0.0 if r.randf() < 0.5 else PI)   # the wind's from the west, mostly
					var a: Vector2 = t.pos
					var b: Vector2 = a + Vector2.from_angle(ang) * WINDFALL_LEN
					var wf := {"id": "wf_%s" % str(t.id), "tree": str(t.id), "x": a.x, "y": a.y, "ang": ang,
							"species": str(t.species), "wood": str(t.wood), "n": int(t.n), "day": int(st.day),
							"blocks": blocks_trail(a, b)}
					if fs:
						fs.fell(str(t.id), ForestState.STUMP_DAYS)   # a natural fall: no mud
					windfalls.append(wf)
					out.append(wf)
					break
	storm_news.append_array(pending_storms.map(func(s): return int(s.day)))
	pending_storms.clear()
	changed.emit()
	return out

func clear_windfall(id: String) -> String:
	var w := windfall(id)
	if w.is_empty():
		return "Nothing there."
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		inv.add(str(w.wood), int(w.n))
	windfalls.erase(w)
	_spend(CLEAR_MINUTES)
	changed.emit()
	return ""

## Tell the player once about storms that hit while they were away.
func take_storm_news() -> String:
	if storm_news.is_empty():
		return ""
	var n := storm_news.size()
	storm_news.clear()
	var blocked: Array = []
	for t in Trails.TRAILS:
		if trail_blocked(str(t)):
			blocked.append(str(Trails.TRAILS[t].name))
	var s := ("A windstorm came through while you were away — trees are down." if n == 1
			else "%d windstorms came through while you were away — trees are down." % n)
	if not blocked.is_empty():
		s += " One's lying across the %s." % ", ".join(blocked)
	return s

# ── the beaver ───────────────────────────────────────────────────────────────
## Where he builds: a brook, away from crossings and trails. {pos, tan, hw, creek, up} or {}.
static var _dam_site: Dictionary = {}
static var _siting := false      # looking for the spot asks for the crossings, which ask for the dam

static func dam_site() -> Dictionary:
	if not _dam_site.is_empty():
		return _dam_site
	if _siting:
		return {}
	_siting = true
	ForestGround.ensure_built()
	var routes: Array = []
	for t in Trails.TRAILS:
		routes.append(Trails.TRAILS[t].path)
	var best := {}
	var best_s := -INF
	var deep: Array = []   # the main creek: a dam right at a confluence would back up into it
	for l in ForestGround.lines():
		if int(l.code) == ForestGround.DEEP:
			deep.append(Array(l.pts))
	for l in ForestGround.lines():
		if int(l.code) != ForestGround.BROOK:
			continue
		var pts: PackedVector2Array = l.pts
		for j in range(3, pts.size() - 3):
			var p: Vector2 = pts[j]
			if ForestGround.is_special(p) or p.distance_to(Moonshine.STILL_POS) < 1200.0:
				continue
			if _trail_dist(p, deep) < 450.0 or p.distance_to(ForestGround.POND.c) < 700.0:
				continue
			var up_p: Vector2 = pts[maxi(j - 3, 0)]
			if _trail_dist(up_p, deep) < 450.0:
				continue
			var xd := INF
			for c in ForestGround.crossings():
				xd = minf(xd, (c.pos as Vector2).distance_to(p))
			var td := _trail_dist(p, routes)
			if xd < 350.0 or td < 260.0:
				continue
			var s := minf(xd, 900.0) + minf(td, 700.0) - absf(p.y - 3600.0) * 0.05
			if s > best_s:
				best_s = s
				best = {"pos": p, "tan": (pts[j + 1] - pts[j - 1]).normalized(), "hw": float(l.hw),
						"creek": str(l.name), "up": (pts[j - 3] - p).normalized()}
	_dam_site = best
	_siting = false
	return best

func dam_days() -> int:
	return -1 if dam_start < 0 else today() - dam_start

func dam_built() -> bool:
	return dam_start >= 0 and dam_days() >= DAM_BUILD_DAYS

func dam_building() -> bool:
	return dam_start >= 0 and not dam_built()

## For ForestGround.refresh_crossings: the dam as a crossing ({} while there isn't one).
func dam_crossing() -> Dictionary:
	if not dam_built():
		return {}
	var s := dam_site()
	if s.is_empty():
		return {}
	return {"kind": "dam", "name": "Beaver dam", "pos": s.pos, "tan": s.tan, "hw": float(s.hw),
			"half": DAM_HALF, "creek": str(s.creek), "built": true, "day": dam_start}

func tear_dam() -> String:
	if dam_start < 0:
		return "There's no dam."
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		for k in DAM_STICKS:
			inv.add(str(k), int(DAM_STICKS[k]))
	dam_start = -1
	dam_back = today() + DAM_RETURN_DAYS
	gnaws_pending = 0
	_spend(DAM_TEAR_MINUTES)
	changed.emit()
	ForestGround.refresh_crossings()
	var fs = get_node_or_null("/root/ForestState")
	if fs:
		fs.ground_changed.emit()
	return ""

## The scene calls this with trees near the dam: the beaver's been gnawing.
func apply_gnaws(trees: Array) -> Array:
	var out: Array = []
	var fs = get_node_or_null("/root/ForestState")
	var s := dam_site()
	if gnaws_pending <= 0 or s.is_empty():
		return out
	var cands: Array = []
	for t in trees:
		if (t.pos as Vector2).distance_to(s.pos) < GNAW_R and int(t.stage) in [1, 2] and not (fs and fs.is_felled(str(t.id))):
			cands.append(t)
	cands.sort_custom(func(a, b): return (a.pos as Vector2).distance_to(s.pos) < (b.pos as Vector2).distance_to(s.pos))
	while gnaws_pending > 0 and not cands.is_empty():
		var t: Dictionary = cands.pop_front()
		if fs:
			fs.fell(str(t.id), ForestState.STUMP_DAYS)
		gnawed.append(str(t.id))
		out.append(t)
		gnaws_pending -= 1
	gnaws_pending = 0
	changed.emit()
	return out

# ── the night ────────────────────────────────────────────────────────────────
func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	var t := today()
	if storm_on(t) and pending_storms.size() < PENDING_MAX:
		pending_storms.append({"day": t})
	# windfalls rot away
	for w in windfalls.duplicate():
		if windfall_age(w) >= ROT_DAYS:
			windfalls.erase(w)
	# the beaver
	if dam_start < 0 and t >= dam_back and season() != 0 and not dam_site().is_empty():
		dam_start = t
	elif dam_start >= 0 and dam_days() > 0 and dam_days() % GNAW_EVERY == 0:
		gnaws_pending += 1
	if dam_built() and dam_days() == DAM_BUILD_DAYS:
		ForestGround.refresh_crossings()
	changed.emit()

# ── save ─────────────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {"cut": cut_taken.duplicate(), "hives": hives.duplicate(true), "camp": camp.duplicate(),
			"mine": mine_cleared, "pending": pending_storms.duplicate(true), "windfalls": windfalls.duplicate(true),
			"news": storm_news.duplicate(), "dam_start": dam_start,
			"dam_back": dam_back, "gnaws": gnaws_pending, "gnawed": gnawed.duplicate(), "places": places.duplicate()}

func load_save_data(d: Dictionary) -> void:
	cut_taken = (d.get("cut", {}) as Dictionary).duplicate()
	hives = (d.get("hives", {}) as Dictionary).duplicate(true)
	camp = (d.get("camp", {}) as Dictionary).duplicate()
	mine_cleared = bool(d.get("mine", false))
	pending_storms = (d.get("pending", []) as Array).duplicate(true)
	windfalls = (d.get("windfalls", []) as Array).duplicate(true)
	storm_news = (d.get("news", []) as Array).duplicate()
	dam_start = int(d.get("dam_start", -1))
	dam_back = int(d.get("dam_back", 0))
	gnaws_pending = int(d.get("gnaws", 0))
	gnawed = (d.get("gnawed", []) as Array).duplicate()
	places = (d.get("places", {}) as Dictionary).duplicate()
	ForestGround.refresh_crossings()
	changed.emit()

func reset() -> void:
	load_save_data({})
