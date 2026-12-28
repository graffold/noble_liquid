# forest_plants.gd — autoload ForestPlants: wild plants you dig up in the forest and
# hang in the taproom (user 12-03: "players should be able to collect plants and use them
# as decorations in the taproom, plants should have different colour palettes, like green
# and the purple plants (the more exotic the colour the harder to find the plants)").
#
# 16 species in 5 rarity tiers. Greens grow all over; gold / blue / cream / rust are
# uncommon; silver, wine-red and copper are rare; the purples very rare; a near-black
# fern and a glowing blue moss grow in ONE spot each. The rarer the plant, the fewer the
# patches and the further off the trails they hide (and some only in one kind of place:
# by a spring, on the crag rock, deep in the old growth).
#
# A patch is dug for a DIVISION (the patch stays, and fills back in after REGROW days).
# Deciduous kinds are dormant in winter (bare, can't be dug). Dug plants go into the
# collection here; the taproom's Decorate screen (WallDecorEditor) takes them out as you
# hang them and gives them back when you take a piece down.
#
# Patch positions are fixed per save (ForestState.grove_seed); scene side =
# ForestLifeLayer._spawn_plants → ForestPlantPatch. Art: plant_<id> (in a holder) and
# wild_<id> (on the forest floor), art work/taproom 3d/build_plant_decor.py.
# Save key "forest_plants".
extends Node

signal changed

const RARITY: Array = ["Common", "Uncommon", "Rare", "Very rare", "Exotic"]
const RARITY_COL: Array = [Color(0.78, 0.88, 0.72), Color(0.55, 0.85, 0.98), Color(0.98, 0.82, 0.38), Color(0.82, 0.58, 0.98), Color(1.0, 0.5, 0.78)]
const PATCHES: Array = [10, 5, 3, 2, 1]      # patches per species, by rarity
const REGROW_DAYS: Array = [6, 12, 25, 40, 60]
const DIG_MINUTES := 20.0
const PATCH_GAP := 110.0
## Easy finds grow where you walk: commons within TRAIL_MAX[0] px of a trail, uncommons
## within TRAIL_MAX[1]. Rare and up take the most remote of RARE_PICK spots that fit.
const TRAIL_MAX: Array = [450.0, 1000.0]
const RARE_PICK := 10
const _FL = preload("res://scripts/forest/forest_life.gd")

# zones: ForestGround.ZONES ids · ground: ForestGround.G (0 litter, 1 meadow, 2 tall
# grass, 3 thicket, 4 rock, 5 mud) · water/spring: must be this close (px) · trail: at
# least this far from any trail (px) · evergreen: can be dug in winter
const PLANTS: Dictionary = {
	"sword_fern":      {"name": "Sword Fern",       "form": "fern",      "rarity": 0, "palette": "deep green",
			"zones": ["oldgrowth", "home", "glade", "ridge"], "ground": [0], "evergreen": true,
			"blurb": "The everyday fern of the shady woods. Leathery, glossy fronds that stay green all winter."},
	"forest_ivy":      {"name": "Forest Ivy",       "form": "trailing",  "rarity": 0, "palette": "dark green",
			"zones": ["home", "oldgrowth", "boulders"], "ground": [0, 4], "evergreen": true,
			"blurb": "Creeps over stumps and rocks. Trails down nicely out of a hanging basket."},
	"cushion_moss":    {"name": "Cushion Moss",     "form": "moss",      "rarity": 0, "palette": "bright green",
			"zones": [], "ground": [0, 4], "water": 320.0, "evergreen": true,
			"blurb": "Soft green pillows on damp rock near the water. The base of a living wall."},
	"wild_hosta":      {"name": "Wild Hosta",       "form": "broadleaf", "rarity": 0, "palette": "green",
			"zones": ["meadow", "glade", "home"], "ground": [0, 1],
			"blurb": "Big ribbed leaves along the woodland edges. Dies right back in winter."},
	"woodrush":        {"name": "Woodrush",         "form": "sedge",     "rarity": 0, "palette": "grass green",
			"zones": ["meadow", "marsh"], "ground": [1, 2, 5], "evergreen": true,
			"blurb": "A soft grassy clump from the wet meadows."},
	"golden_fern":     {"name": "Golden Fern",      "form": "fern",      "rarity": 1, "palette": "lime gold",
			"zones": ["glade", "meadow"], "ground": [1, 0], "trail": 220.0,
			"blurb": "A fern that grows gold where the sun gets through. Lights up a dark corner."},
	"variegated_ivy":  {"name": "Variegated Ivy",   "form": "trailing",  "rarity": 1, "palette": "green, cream edges",
			"zones": ["boulders", "crag"], "ground": [4, 0], "trail": 220.0, "evergreen": true,
			"blurb": "Ivy with creamy-white edges, scrambling over the boulders."},
	"blue_hosta":      {"name": "Blue Hosta",       "form": "broadleaf", "rarity": 1, "palette": "dusty blue",
			"zones": ["oldgrowth"], "ground": [0], "water": 450.0, "trail": 250.0,
			"blurb": "A hosta with a waxy blue-grey bloom on the leaves. Likes deep shade by water."},
	"rust_moss":       {"name": "Rust Moss",        "form": "moss",      "rarity": 1, "palette": "rust orange",
			"zones": ["crag", "ridge"], "ground": [4], "trail": 220.0, "evergreen": true,
			"blurb": "Orange-brown moss on the bare rock up high. Makes a living wall glow warm."},
	"painted_fern":    {"name": "Painted Fern",     "form": "fern",      "rarity": 2, "palette": "silver, wine stems",
			"zones": ["oldgrowth"], "ground": [0], "trail": 420.0,
			"blurb": "Silver fronds on wine-red stems, hidden in the old growth."},
	"red_coral":       {"name": "Coral Bells",      "form": "ruffle",    "rarity": 2, "palette": "burgundy red",
			"zones": ["crag", "boulders"], "ground": [4], "trail": 420.0, "evergreen": true,
			"blurb": "Ruffled red leaves and pink bell flowers, tucked in rock crevices."},
	"copper_sedge":    {"name": "Copper Sedge",     "form": "sedge",     "rarity": 2, "palette": "copper",
			"zones": ["marsh"], "ground": [5, 2], "water": 260.0, "trail": 380.0, "evergreen": true,
			"blurb": "A sedge the colour of an old penny, out on the marsh."},
	"purple_wanderer": {"name": "Purple Wanderer",  "form": "trailing",  "rarity": 3, "palette": "purple, silver stripes",
			"zones": ["marsh", "meadow"], "ground": [5, 2, 0], "water": 160.0, "trail": 520.0,
			"blurb": "Striped purple-and-silver trails. Grows right at the water's edge, far from people."},
	"plum_coral":      {"name": "Plum Coral Bells", "form": "ruffle",    "rarity": 3, "palette": "deep plum",
			"zones": ["oldgrowth", "crag"], "ground": [0, 4], "spring": 700.0, "trail": 480.0, "evergreen": true,
			"blurb": "Near-purple ruffled leaves with cream bells. Only near a spring."},
	"midnight_fern":   {"name": "Midnight Fern",    "form": "fern",      "rarity": 4, "palette": "black violet",
			"zones": ["oldgrowth"], "ground": [0], "trail": 750.0,
			"blurb": "A fern so dark it's nearly black, with a violet sheen. One stand, somewhere deep in the old growth."},
	"ghost_moss":      {"name": "Ghost Moss",       "form": "moss",      "rarity": 4, "palette": "glowing blue",
			"zones": ["crag"], "ground": [4, 0], "spring": 900.0, "trail": 600.0, "evergreen": true,
			"blurb": "Pale blue moss that seems to glow in the half-light. One patch, by a spring up on the crag."},
}
const ORDER: Array = ["sword_fern", "forest_ivy", "cushion_moss", "wild_hosta", "woodrush",
		"golden_fern", "variegated_ivy", "blue_hosta", "rust_moss",
		"painted_fern", "red_coral", "copper_sedge", "purple_wanderer", "plum_coral",
		"midnight_fern", "ghost_moss"]

var owned: Dictionary = {}        # plant id → how many you have (not hung)
var found: Dictionary = {}        # plant id → true once dug at least once
var ready_day: Dictionary = {}    # patch id → day it's filled back in

func _tm():
	return get_node_or_null("/root/TimeManager")

func today() -> int:
	var tm = _tm()
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0

func season() -> int:
	var tm = _tm()
	return int(tm.current_season) if tm and tm.get("current_season") != null else 2

func _spend(minutes: float) -> void:
	var tm = _tm()
	if tm and tm.get("_day_timer") != null:
		tm._day_timer += (minutes / 1440.0) * float(tm.REAL_SECONDS_PER_DAY)

# ── catalogue ────────────────────────────────────────────────────────────────
static func info(pid: String) -> Dictionary:
	return PLANTS.get(pid, {})

static func plant_name(pid: String) -> String:
	return str(PLANTS.get(pid, {}).get("name", pid))

static func rarity(pid: String) -> int:
	return int(PLANTS.get(pid, {}).get("rarity", 0))

static func rarity_name(pid: String) -> String:
	return str(RARITY[rarity(pid)])

static func rarity_color(pid: String) -> Color:
	return RARITY_COL[rarity(pid)]

static func is_moss(pid: String) -> bool:
	return str(PLANTS.get(pid, {}).get("form", "")) == "moss"

func is_dormant(pid: String) -> bool:
	return season() == 0 and not bool(PLANTS.get(pid, {}).get("evergreen", false))

# ── the collection ───────────────────────────────────────────────────────────
func count(pid: String) -> int:
	return int(owned.get(pid, 0))

func total() -> int:
	var n := 0
	for k in owned:
		n += int(owned[k])
	return n

func found_count() -> int:
	return found.size()

func take(pid: String, n: int = 1) -> bool:
	if count(pid) < n:
		return false
	owned[pid] = count(pid) - n
	if int(owned[pid]) <= 0:
		owned.erase(pid)
	changed.emit()
	return true

func give(pid: String, n: int = 1) -> void:
	if not PLANTS.has(pid) or n <= 0:
		return
	owned[pid] = count(pid) + n
	found[pid] = true
	changed.emit()

# ── patches ──────────────────────────────────────────────────────────────────
static var _patches: Array = []
static var _patch_seed: int = -1

## [{id, pid, pos}] — fixed for this save's forest.
func patches() -> Array:
	var fs = get_node_or_null("/root/ForestState")
	var sd: int = int(fs.grove_seed()) if fs and fs.has_method("grove_seed") else 1
	if _patch_seed != sd or _patches.is_empty():
		_patches = place_patches(sd)
		_patch_seed = sd
	return _patches

func patch(id: String) -> Dictionary:
	for p in patches():
		if str(p.id) == id:
			return p
	return {}

static func _trail_d(p: Vector2, routes: Array) -> float:
	var best := INF
	for r in routes:
		best = minf(best, ForestGround._dist_to_path(p, r))
	return best

static func place_patches(sd: int) -> Array:
	ForestGround.ensure_built()
	var routes: Array = []
	for t in Trails.TRAILS:
		routes.append(Trails.TRAILS[t].path)
	var springs: Array = []
	for s in Trails.SPRINGS:
		springs.append(Trails.SPRINGS[s].pos)
	var taken: Array = []
	for id in _FL.FIND_ORDER:      # keep clear of the finds
		var fp: Vector2 = _FL.find_pos(id)
		if fp != Vector2.INF:
			taken.append(fp)
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	# rarest first, so they get the remote spots they need
	var order := ORDER.duplicate()
	order.sort_custom(func(a, b): return rarity(a) > rarity(b))
	for pid in order:
		var d: Dictionary = PLANTS[pid]
		var rects: Array = []
		for z in ForestGround.ZONES:
			if (d.zones as Array).is_empty() or (d.zones as Array).has(str(z.id)):
				rects.append((z.rect as Rect2).grow(-100.0))
		for k in int(PATCHES[int(d.rarity)]):
			rng.seed = hash("%d:%s:%d" % [sd, pid, k])
			var best := Vector2.INF
			var loose := Vector2.INF
			var near_miss := Vector2.INF
			var best_d := -1.0
			var hits := 0
			for tries in 1500:
				var r: Rect2 = rects[rng.randi() % rects.size()]
				var p := Vector2(rng.randf_range(r.position.x, r.end.x), rng.randf_range(r.position.y, r.end.y))
				p = p.clamp(Vector2(160, 160), Vector2(9600, 5840))
				if ForestGround.is_special(p) or ForestGround.water_near(p, 50.0):
					continue
				if p.distance_to(Moonshine.STILL_POS) < 500.0:
					continue
				if HiddenTaproomSpots.in_clearing(p, 30.0):
					continue
				var crowd := false
				for q in taken:
					if (q as Vector2).distance_to(p) < PATCH_GAP:
						crowd = true
						break
				if crowd:
					continue
				var g: int = ForestGround.ground_at(p, false)
				if not (d.ground as Array).has(g):
					continue
				if loose == Vector2.INF:
					loose = p
				if d.has("water") and not ForestGround.water_near(p, float(d.water)):
					continue
				if d.has("spring"):
					var near := false
					for s in springs:
						if (s as Vector2).distance_to(p) < float(d.spring):
							near = true
					if not near:
						continue
				var td := _trail_d(p, routes)
				if d.has("trail") and td < float(d.trail):
					continue
				var rr: int = int(d.rarity)
				if rr < TRAIL_MAX.size() and td > float(TRAIL_MAX[rr]):
					if near_miss == Vector2.INF:
						near_miss = p          # the right kind of spot, just off the beaten track
					continue
				if rr < 2:
					best = p
					break
				# rare kinds: of the spots that fit, take the most out-of-the-way one
				hits += 1
				if td > best_d:
					best_d = td
					best = p
				if hits >= RARE_PICK:
					break
			if best == Vector2.INF:
				best = near_miss if near_miss != Vector2.INF else loose
			if best == Vector2.INF:
				continue
			taken.append(best)
			out.append({"id": "%s_%d" % [pid, k], "pid": pid, "pos": best})
	for o in out:   # last, so no other patch moves in anybody's save
		o.pos = _off_the_places(o.pos)
	return out

## A patch that came up under one of ForestLife.PLACES moves to the near side of it.
static func _off_the_places(p: Vector2) -> Vector2:
	for id in _FL.PLACES:
		var c: Vector2 = _FL.PLACES[id].pos
		var r: float = _FL.PLACES[id].r
		if p.distance_to(c) >= r:
			continue
		var a: float = (p - c).angle()
		for k in 24:   # straight out, else a little further round each way
			var q := c + Vector2.from_angle(a + 0.26 * ceilf(k / 2.0) * (1.0 if k % 2 else -1.0)) * (r + 20.0)
			if not ForestGround.water_near(q, 50.0) and not ForestGround.is_special(q) and ForestGround.ground_at(q, false) != ForestGround.G.THICKET:
				return q
	return p

## "" = you can dig it now.
func dig_block_reason(id: String) -> String:
	var p := patch(id)
	if p.is_empty():
		return "Nothing here."
	if is_dormant(str(p.pid)):
		return "It's died back for winter — just a few brown stalks. Come back in spring."
	var rd: int = int(ready_day.get(id, 0))
	if today() < rd:
		var n := rd - today()
		return "You took a division here — it needs about %d more day%s to fill back in." % [n, "" if n == 1 else "s"]
	return ""

func regrowing(id: String) -> bool:
	return today() < int(ready_day.get(id, 0))

func dig(id: String) -> String:
	var why := dig_block_reason(id)
	if why != "":
		return why
	var p := patch(id)
	var pid := str(p.pid)
	var first := not found.has(pid)
	give(pid, 1)
	ready_day[id] = today() + int(REGROW_DAYS[rarity(pid)])
	_spend(DIG_MINUTES)
	if first and rarity(pid) >= 2:
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("A %s find: %s!" % [rarity_name(pid).to_lower(), plant_name(pid)], 4.0)
	changed.emit()
	return ""

# ── save ─────────────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {"owned": owned.duplicate(), "found": found.duplicate(), "ready": ready_day.duplicate()}

func load_save_data(d: Dictionary) -> void:
	owned = (d.get("owned", {}) as Dictionary).duplicate()
	found = (d.get("found", {}) as Dictionary).duplicate()
	ready_day = (d.get("ready", {}) as Dictionary).duplicate()
	changed.emit()

func reset() -> void:
	load_save_data({})
