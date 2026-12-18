# venue_accounts.gd — Autoload singleton ("VenueAccounts").
#
# Self-distribution: the bars, restaurants and shops around town that buy your
# beer. Design + numbers: LB_Sales_Channels.md §2c–2d (economy_sim/channels_sim.py).
#
# Every venue has:
#   • a TYPE   — chain grocery / bottle shop / market (cases only), restaurant /
#                dive bar / craft bar / neighborhood pub (cases + draft)
#   • an ASK   — "best_seller" (your top seller), "new" (something it hasn't had
#                lately) or "your_call" (anything, as long as it moves)
#   • PATIENCE — how fast the beer must sell and how many slow weeks (strikes)
#                it takes before they drop you
#   • a RELATIONSHIP with your brewery (0–100) that buys extra patience
#
# The ladder: you PITCH a venue (it must be willing — reputation sets how many
# will meet you) → it takes a CASE TRIAL → if the beer sells for TRIAL_WEEKS,
# draft venues put you ON TAP (a line; pubs add a 2nd later) and shops keep you
# LISTED. Slow weeks earn strikes (a warning first); too many and you lose the
# handle / shelf and they won't meet again for a while. 2 friendly pubs in your
# starting borough put you straight on draft.
#
# Orders go out on the weekly DELIVERY MANIFEST (DeliveryRoutes: Tuesday +
# Thursday runs, Friday overflow) — loaded onto the truck from REAL stock (case
# pallets, full kegs) and dropped off by driving or a quick route; each drop-off
# pays and logs the pour with SalesDemand. Sunday night (resolve_week) the weekend
# sells off what each venue was DELIVERED: short of the week's need is a stockout
# (impatient venues strike), slow sell-through is a slow week.
extends Node

signal accounts_changed

const WEEK_CLOSE_WEEKDAY: int = 6          # Sunday night, same as SalesDemand
const BOROUGHS := ["maple_meadows", "the_heights", "clonewood", "vista_point", "crystal_oasis"]
const OZ_PER_BBL: float = 3968.0
const CASE_OZ: float = 288.0               # 24 × 12 oz
const HALF_BBL: float = 0.5
const SIXTEL_BBL: float = 5.16 / 31.0

# ── Venue types ──────────────────────────────────────────────────────────────
# cases = cases/week while trialling or listed · lines = tap lines when won ·
# line_bbl = bbl per line per week · keep = share of the case order kept once on tap
const TYPES := {
	"chain_grocery": { "label": "Chain grocery", "draft": false, "cases": 24.0, "lines": 0, "line_bbl": 0.0, "keep": 1.0,
		"ask": "best_seller", "patience": "grocery" },
	"bottle_shop":   { "label": "Bottle shop",   "draft": false, "cases": 10.0, "lines": 0, "line_bbl": 0.0, "keep": 1.0,
		"ask": "new",         "patience": "normal" },
	"market":        { "label": "Market",        "draft": false, "cases": 4.5,  "lines": 0, "line_bbl": 0.0, "keep": 1.0,
		"ask": "best_seller", "patience": "patient" },
	"restaurant":    { "label": "Restaurant",    "draft": true,  "cases": 3.0,  "lines": 1, "line_bbl": 0.5, "keep": 0.5,
		"ask": "your_call",   "patience": "patient" },
	"dive_bar":      { "label": "Dive bar",      "draft": true,  "cases": 2.0,  "lines": 2, "line_bbl": 0.9, "keep": 0.0,
		"ask": "best_seller", "patience": "impatient" },
	"craft_bar":     { "label": "Craft beer bar", "draft": true, "cases": 2.0,  "lines": 2, "line_bbl": 0.6, "keep": 0.0,
		"ask": "new",         "patience": "impatient" },
	"pub":           { "label": "Neighborhood pub", "draft": true, "cases": 2.0, "lines": 2, "line_bbl": 0.75, "keep": 0.0,
		"ask": "your_call",   "patience": "normal" },
}

# ── Patience: sell-through needed (vs a normal pace), strikes allowed, cooldown ──
const PATIENCE := {
	"patient":   { "label": "Patient",   "pace": 0.4, "strikes": 3, "cooldown": 2 },
	"normal":    { "label": "Normal",    "pace": 0.6, "strikes": 2, "cooldown": 4 },
	"impatient": { "label": "Impatient", "pace": 0.8, "strikes": 1, "cooldown": 6 },
	"grocery":   { "label": "Impatient (corporate)", "pace": 1.0, "strikes": 1, "cooldown": 6 },
}
const ASK_LABEL := { "best_seller": "Your best seller", "new": "Something new", "your_call": "Your call" }

# ── Venues per borough (Heights map data; Maple Meadows is rural) ────────────
const BUSY_MIX := { "chain_grocery": 1, "bottle_shop": 1, "market": 3, "restaurant": 6,
	"dive_bar": 7, "craft_bar": 6, "pub": 8 }
const MAPLE_MIX := { "market": 2, "restaurant": 2, "dive_bar": 3, "pub": 2 }
## The Heights has one more market than the other busy boroughs: the campus farmers' market (2026-11 re-layout).
const HEIGHTS_MIX := { "chain_grocery": 1, "bottle_shop": 1, "market": 4, "restaurant": 6,
	"dive_bar": 7, "craft_bar": 6, "pub": 8 }

# ── Ladder + money ───────────────────────────────────────────────────────────
const TRIAL_WEEKS: int = 4
const GROCERY_TRIAL_WEEKS: int = 2
const TRIAL_PASS_PACE: float = 0.8         # a trial must sell at this pace to win the tap / shelf
const SECOND_LINE_WEEKS: int = 8
const SECOND_LINE_REP: float = 50.0
const FRIENDLY_PUBS: int = 2
const CASE_PRICE: float = 40.0
const GROCERY_CASE_PRICE: float = 34.0
const GROCERY_SLOTTING_FEE: float = 500.0
const GROCERY_MIN_REP: float = 55.0
const HALF_KEG_PRICE: float = 190.0
const SIXTEL_PRICE: float = 70.0
const DISCOUNT_PRICE_MULT: float = 0.9     # "drop the price" for a venue
const DISCOUNT_PACE_MULT: float = 1.15
const ASK_MISS_PACE: float = 0.8           # best seller / something new not given
const STYLE_SLOT_MISS_PACE: float = 0.6
const STOP_MINUTES: float = 40.0
const PLAYER_DELIVERY_HOURS: float = 12.0  # weekly route time → max venues served
const RELATIONSHIP_START: float = 40.0
const RELATIONSHIP_GOOD_WEEK: float = 4.0
const RELATIONSHIP_STRIKE: float = -10.0
const RELATIONSHIP_EXTRA_STRIKE: float = 70.0   # at/above this a venue allows 1 more strike
const HISTORY_LEN: int = 3                 # "something new" = not in the last N beers

## All venues: id -> venue dict (see _make_venue).
var venues: Dictionary = {}
var weeks_closed: int = 0
var last_week_report: Dictionary = {}

func _ready() -> void:
	if venues.is_empty():
		_generate_roster()

# ── Roster ───────────────────────────────────────────────────────────────────

## Hand-named venues from the town design; the rest get generated names.
const NAMED := {
	# The Heights uses the venues you can actually DRIVE to (Mill District + Main
	# Street exports: assets/heights_campus/*/…_district.json "poi").
	"the_heights":   { "craft_bar": ["The Tap List", "The Rooftop", "The Warehouse", "The Vault"],
		"dive_bar": ["The Spark Plug", "The Foundry"],
		"pub": ["Campus Pub", "The Bluffside", "Extra Life", "The Millworks",
			"The Steeple Tavern", "Student Union Dock", "Bluffside Stadium Concessions"],   # 2026-11: Union Hill, campus, stadium
		"restaurant": ["Mama Rosa's", "Pit Stop BBQ", "Circle Market", "Rowhouse Kitchen", "Parkside Bakehouse"],
		"market": ["Main St Market", "Olson's Corner Market", "Rexford Drug", "Campus Farmers' Market"],
		"bottle_shop": ["Stadium Beer Depot"] },
	"clonewood":     { "pub": ["The Lodge", "The Bierhaus"], "dive_bar": ["The Shift"] },
	"vista_point":   { "bottle_shop": ["The Cellar"], "pub": ["The Listening Room", "The Overlook"] },
	"crystal_oasis": { "restaurant": ["The Reserve"] },
	"maple_meadows": { "dive_bar": ["The Roadhouse"], "market": ["Feed Co-op"] },
}
const NAME_PARTS := {
	"adj":  ["Copper", "Rusty", "Crooked", "Golden", "Lucky", "Iron", "Velvet", "Hollow", "Blue", "Old",
		"Red", "Silver", "Wandering", "Thirsty", "Quiet", "Brass", "Wild", "Lantern", "Salty", "Sleepy"],
	"noun": ["Anchor", "Fox", "Owl", "Kettle", "Mule", "Stag", "Barrel", "Lantern", "Badger", "Crow",
		"Hound", "Spur", "Cork", "Gate", "Bell", "Raven", "Goat", "Pike", "Mill", "Wheel"],
	"food": ["Bistro", "Kitchen", "Grill", "Table", "Smokehouse", "Taqueria", "Noodle Bar", "Diner"],
	"street": ["Elm", "Main", "Hill", "College", "River", "Oak", "Station", "Market", "Union", "Park"],
}
const GROCERY_CHAIN := "Big Cart Grocery"
## Venues that only pour one family of beer ("lager only").
const STYLE_SLOTS := { "The Bierhaus": "crisp" }

func _generate_roster() -> void:
	venues.clear()
	for bi in BOROUGHS.size():
		var b: String = BOROUGHS[bi]
		var rng := RandomNumberGenerator.new()
		rng.seed = 7919 * (bi + 1)
		var mix: Dictionary = MAPLE_MIX if b == "maple_meadows" else (HEIGHTS_MIX if b == "the_heights" else BUSY_MIX)
		var named: Dictionary = NAMED.get(b, {})
		var used := {}
		for t in mix:
			var names: Array = (named.get(t, []) as Array).duplicate()
			for i in int(mix[t]):
				var nm: String = names.pop_front() if not names.is_empty() else _gen_name(t, b, rng, used)
				used[nm] = true
				var v := _make_venue(b, t, nm)
				venues[v["id"]] = v

## Saves made before a map update don't know its new named venues (2026-11: Union Hill, the stadium, the campus
## stops): add each one that's missing as a fresh prospect.
func _add_missing_named() -> void:
	var have := {}
	for id in venues:
		have[str(venues[id]["name"])] = true
	for b in NAMED:
		for t in NAMED[b]:
			for nm in NAMED[b][t]:
				if not have.has(nm):
					var v := _make_venue(b, t, nm)
					venues[v["id"]] = v

func _gen_name(t: String, b: String, rng: RandomNumberGenerator, used: Dictionary) -> String:
	for _try in 40:
		var nm := ""
		match t:
			"chain_grocery":
				nm = "%s — %s" % [GROCERY_CHAIN, b.capitalize()]
			"bottle_shop":
				nm = "%s Bottle Shop" % NAME_PARTS["street"][rng.randi() % NAME_PARTS["street"].size()]
			"market":
				nm = "%s Street Market" % NAME_PARTS["street"][rng.randi() % NAME_PARTS["street"].size()]
			"restaurant":
				nm = "The %s %s" % [NAME_PARTS["adj"][rng.randi() % NAME_PARTS["adj"].size()],
					NAME_PARTS["food"][rng.randi() % NAME_PARTS["food"].size()]]
			_:
				nm = "The %s %s" % [NAME_PARTS["adj"][rng.randi() % NAME_PARTS["adj"].size()],
					NAME_PARTS["noun"][rng.randi() % NAME_PARTS["noun"].size()]]
		if not used.has(nm):
			return nm
	return "%s #%d" % [TYPES[t]["label"], used.size() + 1]

func _make_venue(borough: String, t: String, nm: String) -> Dictionary:
	return {
		"id": "%s:%s" % [borough, nm.to_lower().replace(" ", "_")],
		"name": nm, "borough": borough, "type": t,
		"ask": TYPES[t]["ask"], "patience": TYPES[t]["patience"],
		"style_slot": STYLE_SLOTS.get(nm, ""),
		"status": "prospect",          # prospect | trial | listed | on_tap | cooldown
		"beer": "",                    # the brand you're sending
		"history": [],                 # last beers sent (for "something new")
		"lines": 0, "weeks": 0, "good_weeks": 0, "strikes": 0,
		"relationship": RELATIONSHIP_START, "cooldown_until": 0,
		"discount": false, "keg_debt_bbl": 0.0,
		"last": {},                    # last week's result for the UI
	}

## The first FRIENDLY_PUBS pubs / dive bars (by name) in your starting borough put
## you straight on draft — worked out live, since the borough is picked in the
## new-game flow after this autoload builds the roster.
func is_friendly(v: Dictionary) -> bool:
	if v["borough"] != _starting_borough() or not (v["type"] in ["pub", "dive_bar"]):
		return false
	var names: Array = []
	for id in venues:
		var o: Dictionary = venues[id]
		if o["borough"] == v["borough"] and o["type"] in ["pub", "dive_bar"]:
			names.append(str(o["name"]))
	names.sort()
	return names.find(str(v["name"])) < FRIENDLY_PUBS

func _starting_borough() -> String:
	var gm = get_node_or_null("/root/GameManager")
	var idx: int = int(gm.starting_borough) if gm and gm.get("starting_borough") != null else 3
	return BOROUGHS[clampi(idx, 0, BOROUGHS.size() - 1)]

# ── Queries for the UI ───────────────────────────────────────────────────────

func venues_in(borough: String) -> Array:
	var out: Array = []
	for id in venues:
		if venues[id]["borough"] == borough:
			out.append(venues[id])
	var order := ["chain_grocery", "bottle_shop", "market", "restaurant", "dive_bar", "craft_bar", "pub"]
	out.sort_custom(func(a, b):
		if a["type"] != b["type"]:
			return order.find(a["type"]) < order.find(b["type"])
		return str(a["name"]) < str(b["name"]))
	return out

func is_active(v: Dictionary) -> bool:
	return v["status"] in ["trial", "listed", "on_tap"]

func active_count() -> int:
	var n := 0
	for id in venues:
		if is_active(venues[id]):
			n += 1
	return n

## Venues that will take a meeting at this reputation (per borough you serve).
static func venues_willing(rep: float) -> int:
	return int(7 + maxf(0.0, rep - 35.0) * 0.45)

func max_stops() -> int:
	return int(PLAYER_DELIVERY_HOURS * 60.0 / STOP_MINUTES)

## The packaged lineup (SkuLineup): which beers can go out in cases.
func _sku():
	return get_node_or_null("/root/SkuLineup")

## Can this beer go out in CASES? (kegs are never limited)
func _case_ok(beer: String) -> bool:
	var sku = _sku()
	return sku == null or sku.is_sku(beer)

func _rep() -> float:
	var brep = get_node_or_null("/root/BreweryReputation")
	return float(brep.overall) if brep else 30.0

## Can the player pitch this venue now? "" = yes, else the reason why not.
func pitch_block_reason(v: Dictionary) -> String:
	if v["status"] == "cooldown" and weeks_closed < int(v["cooldown_until"]):
		return "won't meet again for %d week(s)" % (int(v["cooldown_until"]) - weeks_closed)
	if is_active(v):
		return "already an account"
	if v["type"] == "chain_grocery" and _rep() < GROCERY_MIN_REP:
		return "only meets breweries with reputation %d+" % int(GROCERY_MIN_REP)
	var sku = _sku()
	if sku and sku.count() < sku.min_lineup(v["type"]):
		return "wants at least %d beers in your Beer Line Up (you have %d)" % [sku.min_lineup(v["type"]), sku.count()]
	if active_count() >= max_stops():
		return "your delivery route is full (%d stops)" % max_stops()
	var in_b := 0
	for id in venues:
		if venues[id]["borough"] == v["borough"] and is_active(venues[id]):
			in_b += 1
	if in_b >= venues_willing(_rep()):
		return "no one else in %s will meet you yet — build reputation" % str(v["borough"]).capitalize()
	return ""

## Pitch a venue with a beer. Grocery pitches pay the slotting fee. Returns "" or why not.
func pitch(id: String, beer: String) -> String:
	var v: Dictionary = venues.get(id, {})
	if v.is_empty():
		return "Unknown venue."
	var why := pitch_block_reason(v)
	if why != "":
		return why
	if beer == "":
		return "Pick a beer to pitch."
	if not bool(TYPES[v["type"]]["draft"]) and _sku() and not _sku().is_sku(beer):
		return "%s only buys cases, and %s isn't in your Beer Line Up (computer → Beer Line Up)." % [v["name"], beer]
	if v["type"] == "chain_grocery":
		var em = get_node_or_null("/root/EconomyManager")
		if em == null or not em.spend_money(GROCERY_SLOTTING_FEE):
			return "The slotting fee is $%d." % int(GROCERY_SLOTTING_FEE)
	v["beer"] = beer
	v["weeks"] = 0
	v["good_weeks"] = 0
	v["strikes"] = 0
	if is_friendly(v):
		v["status"] = "on_tap"
		v["lines"] = 1
	else:
		v["status"] = "trial"
		v["lines"] = 0
	accounts_changed.emit()
	return ""

func set_beer(id: String, beer: String) -> void:
	if venues.has(id) and beer != "":
		venues[id]["beer"] = beer
		venues[id].erase("beer_quality")   # what we knew was about the old beer
		venues[id].erase("beer_style")
		accounts_changed.emit()

func set_discount(id: String, on: bool) -> void:
	if venues.has(id):
		venues[id]["discount"] = on
		accounts_changed.emit()

## The player drops an account (no relationship hit beyond losing the business).
func drop(id: String) -> void:
	if venues.has(id):
		var v: Dictionary = venues[id]
		v["status"] = "prospect"
		v["lines"] = 0
		v["strikes"] = 0
		accounts_changed.emit()

# ── Stock (real cases on pallets, real full kegs) ────────────────────────────

## Beers you can send: { brand: { cases, kegs (bbl), quality, style } } from the brewery.
func stock_by_beer() -> Dictionary:
	var out := {}
	if _use_saved_stock():     # outside the brewery: the saved cold room
		var sd := _saved_stock_detail()
		for beer in sd:
			var e: Dictionary = _stock_entry(out, str(beer))
			e["cases"] = int(sd[beer]["can_cases"]) + int(sd[beer]["bottle_cases"])
			e["kegs_bbl"] = int(sd[beer]["half_kegs"]) * HALF_BBL + int(sd[beer]["sixtel_kegs"]) * SIXTEL_BBL
			e["quality"] = float(sd[beer]["quality"])
			e["style"] = str(sd[beer].get("style", ""))
		return out
	_stamp_waiting_pallets()
	for p in get_tree().get_nodes_in_group("pallets"):
		if not p.has_meta("packaged_beer_data") or int(p.get("cargo_qty")) <= 0:
			continue
		var d: Dictionary = p.get_meta("packaged_beer_data")
		var e: Dictionary = _stock_entry(out, str(d.get("recipe_name", "")))
		e["cases"] = int(e["cases"]) + int(p.get("cargo_qty"))
		e["quality"] = maxf(float(e["quality"]), float(d.get("total_score", 0.0)))
		e["style"] = str(d.get("target_style", d.get("style", e["style"])))
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if int(k.get("state")) != 2 or bool(k.get("is_on_tap")) or bool(k.get("is_being_carried")) or k.has_meta("patio_bay"):
			continue
		var bd: Dictionary = k.get("batch_data")
		var e: Dictionary = _stock_entry(out, str(bd.get("recipe_name", "")))
		e["kegs_bbl"] = float(e["kegs_bbl"]) + _keg_bbl(k)
		e["quality"] = maxf(float(e["quality"]), float(k.get("quality_score")))
		e["style"] = str(bd.get("target_style", bd.get("style", e["style"])))
	out.erase("")
	return out

## Real packaged stock in the brewery, by package: { beer: { can_cases, bottle_cases, half_kegs, sixtel_kegs,
## quality } } — from the case pallets + full kegs. Those nodes only exist while the brewery scene is loaded,
## so the last brewery reading is kept (`_stock_cache`) for screens opened elsewhere.
var _stock_cache: Dictionary = {}

func stock_detail() -> Dictionary:
	if not _stock_live():
		# outside the brewery: the brewery's saved snapshot is the real cold room
		return _saved_stock_detail() if _saved_cache_has_stock() else _stock_cache.duplicate(true)
	_stamp_waiting_pallets()
	var out := {}
	for p in get_tree().get_nodes_in_group("pallets"):
		if not p.has_meta("packaged_beer_data") or int(p.get("cargo_qty")) <= 0:
			continue
		var d: Dictionary = p.get_meta("packaged_beer_data")
		var e: Dictionary = _detail_entry(out, str(d.get("recipe_name", "")))
		var key: String = "bottle_cases" if str(d.get("package_type", "can")) == "bottle" else "can_cases"
		e[key] = int(e[key]) + int(p.get("cargo_qty"))
		e["quality"] = maxf(float(e["quality"]), float(d.get("total_score", 0.0)))
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if int(k.get("state")) != 2 or bool(k.get("is_on_tap")) or bool(k.get("is_being_carried")) or k.has_meta("patio_bay"):
			continue
		var e: Dictionary = _detail_entry(out, str((k.get("batch_data") as Dictionary).get("recipe_name", "")))
		var key: String = "half_kegs" if _keg_bbl(k) >= HALF_BBL else "sixtel_kegs"
		e[key] = int(e[key]) + 1
		e["quality"] = maxf(float(e["quality"]), float(k.get("quality_score")))
	out.erase("")
	_stock_cache = out.duplicate(true)
	return out

## The brewery's kegs + case pallets only exist as nodes while main.tscn is loaded.
## Anywhere else (the parking-lot car, the drive) the brewery's last snapshot in
## SaveSystem._pending_scene_data IS the cold room — read and take from that, and
## the brewery restores the changed kegs / pallets the next time it loads.
func _stock_live() -> bool:
	var cs := get_tree().current_scene
	if cs != null and cs.scene_file_path == "res://scenes/main.tscn":
		return true
	return not get_tree().get_nodes_in_group("beer_kegs").is_empty()

func _saved_cache() -> Dictionary:
	var ss = get_node_or_null("/root/SaveSystem")
	if ss == null:
		return {}
	var c = ss.get("_pending_scene_data")
	return c if c is Dictionary else {}

func _saved_cache_has_stock() -> bool:
	var c := _saved_cache()
	return c.has("pallets") or c.has("beer_kegs")

## Read AND take from the saved cold room only when the brewery isn't loaded and a
## snapshot of it exists; otherwise use the live nodes. Reads and takes must agree,
## or a take empties a cache the reads never looked at.
func _use_saved_stock() -> bool:
	return not _stock_live() and _saved_cache_has_stock()

static func _saved_keg_full(d: Dictionary) -> bool:
	return int(d.get("state", 0)) == 2 and not bool(d.get("is_on_tap", false)) \
		and str((d.get("batch_data", {}) as Dictionary).get("recipe_name", "")) != ""

static func _saved_keg_half(d: Dictionary) -> bool:
	return int(d.get("keg_size", 0)) == 1

## stock_detail() read from the saved brewery (see _stock_live).
func _saved_stock_detail() -> Dictionary:
	var c := _saved_cache()
	var out := {}
	for d in c.get("pallets", []):
		if not (d is Dictionary) or not d.has("packaged_beer_data") or int(d.get("cargo_qty", 0)) <= 0:
			continue
		var pd: Dictionary = d["packaged_beer_data"]
		var e: Dictionary = _detail_entry(out, str(pd.get("recipe_name", "")))
		var key: String = "bottle_cases" if str(pd.get("package_type", "can")) == "bottle" else "can_cases"
		e[key] = int(e[key]) + int(d.get("cargo_qty", 0))
		e["quality"] = maxf(float(e["quality"]), float(pd.get("total_score", 0.0)))
		e["style"] = str(pd.get("target_style", pd.get("style", e.get("style", ""))))
	for d in c.get("beer_kegs", []):
		if not (d is Dictionary) or not _saved_keg_full(d):
			continue
		var bd: Dictionary = d["batch_data"]
		var e: Dictionary = _detail_entry(out, str(bd.get("recipe_name", "")))
		var key: String = "half_kegs" if _saved_keg_half(d) else "sixtel_kegs"
		e[key] = int(e[key]) + 1
		e["quality"] = maxf(float(e["quality"]), float(d.get("quality_score", 0.0)))
		e["style"] = str(bd.get("target_style", bd.get("style", e.get("style", ""))))
	out.erase("")
	return out

## The cold room as pallet-packer pieces: { beer: { can_case_full, bottle_case_full,
## keg_half_full, keg_sixth_full } } — only the packages you actually have.
func floor_pieces() -> Dictionary:
	var out := {}
	var sd: Dictionary = stock_detail()
	for beer in sd:
		var e: Dictionary = sd[beer]
		var m := {}
		for pair in [["can_cases", "can_case_full"], ["bottle_cases", "bottle_case_full"],
				["half_kegs", "keg_half_full"], ["sixtel_kegs", "keg_sixth_full"]]:
			if int(e.get(pair[0], 0)) > 0:
				m[pair[1]] = int(e[pair[0]])
		if not m.is_empty():
			out[beer] = m
	return out

## Take exactly `n` full kegs of one size (`half` = half-barrels, else sixtels) of
## `brand` out of the brewery (live or saved). Returns { n, bbl, money, quality, style }.
func take_keg_units(brand: String, half: bool, n: int) -> Dictionary:
	var got := 0
	var quality := 0.0
	var style := ""
	if not _use_saved_stock():
		for k in get_tree().get_nodes_in_group("beer_kegs"):
			if got >= n:
				break
			if int(k.get("state")) != 2 or bool(k.get("is_on_tap")) or bool(k.get("is_being_carried")) or k.has_meta("patio_bay"):
				continue
			var bd: Dictionary = k.get("batch_data")
			if str(bd.get("recipe_name", "")) != brand or (_keg_bbl(k) >= HALF_BBL) != half:
				continue
			quality = maxf(quality, float(k.get("quality_score")))
			style = str(bd.get("target_style", bd.get("style", style)))
			k.empty_keg()
			got += 1
	else:
		for d in _saved_cache().get("beer_kegs", []):
			if got >= n:
				break
			if not (d is Dictionary) or not _saved_keg_full(d) or _saved_keg_half(d) != half:
				continue
			var bd: Dictionary = d["batch_data"]
			if str(bd.get("recipe_name", "")) != brand:
				continue
			quality = maxf(quality, float(d.get("quality_score", 0.0)))
			style = str(bd.get("target_style", bd.get("style", style)))
			_empty_saved_keg(d)
			got += 1
	var each: float = HALF_BBL if half else SIXTEL_BBL
	return { "n": got, "bbl": each * got, "money": (HALF_KEG_PRICE if half else SIXTEL_PRICE) * got,
		"quality": quality, "style": style }

## A saved keg leaves full and comes back empty + dirty (BeerKeg.empty_keg, on the save dict).
static func _empty_saved_keg(d: Dictionary) -> void:
	d["batch_data"] = {}
	d["pints_in_keg"] = 0.0
	d["fill_date"] = ""
	d["quality_score"] = 0.0
	d["true_to_brand"] = 0.0
	d["in_cooler"] = false
	d["nights_warm"] = 0
	d["days_in_keg"] = 0
	d["state"] = 0
	d["is_clean"] = false

func _detail_entry(out: Dictionary, beer: String) -> Dictionary:
	if not out.has(beer):
		out[beer] = { "can_cases": 0, "bottle_cases": 0, "half_kegs": 0, "sixtel_kegs": 0, "quality": 0.0 }
	return out[beer]

## A case pallet is only tagged with its beer when it leaves the packaging line
## (PackagingLine._stamp_beer_data on the forklift pickup). Cases still sitting
## on a line's output slot are real, sellable stock — tag them now so accounts
## can find them.
func _stamp_waiting_pallets() -> void:
	for line in get_tree().get_nodes_in_group("packaging_lines"):
		var out_p = line.get("_output_pallet")
		var run = line.get("_run")
		if out_p != null and is_instance_valid(out_p) and int(out_p.get("cargo_qty")) > 0 \
				and not out_p.has_meta("packaged_beer_data") and run != null and run.get("bbt") != null \
				and line.has_method("_stamp_beer_data"):
			line._stamp_beer_data(out_p)

func _stock_entry(out: Dictionary, brand: String) -> Dictionary:
	if not out.has(brand):
		out[brand] = { "cases": 0, "kegs_bbl": 0.0, "quality": 0.0, "style": "" }
	return out[brand]

func _keg_bbl(k) -> float:
	return HALF_BBL if int(k.get("keg_size")) == 1 else SIXTEL_BBL

## Take up to `n` cases of `brand` off the pallets. Returns cases taken; `pkg_out`
## (optional) collects them by package: { "can": n, "bottle": n }.
func _take_cases(brand: String, n: int, pkg_out: Dictionary = {}, want_pkg: String = "") -> int:
	var taken := 0
	if _use_saved_stock():          # outside the brewery: the saved cold room
		for d in _saved_cache().get("pallets", []):
			if taken >= n:
				break
			if not (d is Dictionary) or not d.has("packaged_beer_data") or int(d.get("cargo_qty", 0)) <= 0:
				continue
			var pd: Dictionary = d["packaged_beer_data"]
			var pkg0: String = str(pd.get("package_type", "can"))
			if str(pd.get("recipe_name", "")) != brand or (want_pkg != "" and pkg0 != want_pkg):
				continue
			var got0: int = mini(n - taken, int(d["cargo_qty"]))
			taken += got0
			d["cargo_qty"] = int(d["cargo_qty"]) - got0
			pkg_out[pkg0] = int(pkg_out.get(pkg0, 0)) + got0
			pd["cases_count"] = int(d["cargo_qty"])
			if int(d["cargo_qty"]) <= 0:
				d["cargo_qty"] = 0
				d["cargo_var"] = ""
				d.erase("packaged_beer_data")
		return taken
	for p in get_tree().get_nodes_in_group("pallets"):
		if taken >= n:
			break
		if not p.has_meta("packaged_beer_data") or str(p.get_meta("packaged_beer_data").get("recipe_name", "")) != brand:
			continue
		if want_pkg != "" and str(p.get_meta("packaged_beer_data").get("package_type", "can")) != want_pkg:
			continue      # this order wants the other package (cans vs bottles)
		var got: int = int(p.unload_cargo(n - taken))
		taken += got
		var d: Dictionary = p.get_meta("packaged_beer_data")
		var pkg: String = str(d.get("package_type", "can"))
		pkg_out[pkg] = int(pkg_out.get(pkg, 0)) + got
		d["cases_count"] = int(p.get("cargo_qty"))
		if int(p.get("cargo_qty")) <= 0:
			p.remove_meta("packaged_beer_data")
	return taken

## Deliver full kegs of `brand` covering `bbl`. Returns bbl delivered + money.
## A delivered keg comes back to the brewery empty and dirty.
func _take_kegs(brand: String, bbl: float) -> Dictionary:
	var sent := 0.0
	var money := 0.0
	if _use_saved_stock():          # outside the brewery: the saved cold room
		while sent < bbl - 0.01:
			var want_half: bool = bbl - sent >= HALF_BBL - 0.05
			var r: Dictionary = take_keg_units(brand, want_half, 1)
			if int(r["n"]) == 0:
				r = take_keg_units(brand, not want_half, 1)
			if int(r["n"]) == 0:
				break
			sent += float(r["bbl"])
			money += float(r["money"])
		return { "bbl": sent, "money": money }
	var pool: Array = []
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if int(k.get("state")) != 2 or bool(k.get("is_on_tap")) or bool(k.get("is_being_carried")) or k.has_meta("patio_bay"):
			continue
		if str((k.get("batch_data") as Dictionary).get("recipe_name", "")) == brand:
			pool.append(k)
	# the right SIZE for what's still needed: a half-barrel while half a barrel or more is left,
	# then sixtels (an order of 2 sixtels shouldn't ride out as a half-barrel)
	while sent < bbl - 0.01 and not pool.is_empty():
		var want_half: bool = bbl - sent >= HALF_BBL - 0.05
		var k = pool[0]
		for c in pool:
			if (_keg_bbl(c) >= HALF_BBL) == want_half:
				k = c
				break
		pool.erase(k)
		var kb := _keg_bbl(k)
		sent += kb
		money += HALF_KEG_PRICE if kb >= HALF_BBL else SIXTEL_PRICE
		k.empty_keg()
	return { "bbl": sent, "money": money }

# ── Weekly resolve ───────────────────────────────────────────────────────────

## Called from the end-of-day flow. Sunday night resolves every account's week
## and returns { "week": report }; other nights {}.
func process_day() -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null or int(tm.day_of_week()) != WEEK_CLOSE_WEEKDAY:
		return {}
	var report := resolve_week()
	last_week_report = report
	weeks_closed += 1
	accounts_changed.emit()
	return { "week": report }

## Resolve one sell week for every active account. Returns the report:
## { revenue, cases, kegs_bbl, notes: [String], warnings: [String], wins: [String], losses: [String] }
func resolve_week() -> Dictionary:
	var stock := stock_by_beer()
	var top := _top_seller()
	var sd = get_node_or_null("/root/SalesDemand")
	var rep := _rep()
	var rep_out := { "revenue": 0.0, "cases": 0, "kegs_bbl": 0.0, "warnings": [], "wins": [], "losses": [], "notes": [] }
	# Venues were paid at each drop-off (DeliveryRoutes); the report shows the week's total.
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr:
		rep_out["revenue"] = float(dr.week_paid)
		rep_out["cases"] = int(dr.week_cases)
		rep_out["kegs_bbl"] = float(dr.week_bbl)
	var ids: Array = venues.keys()
	ids.sort()
	for id in ids:
		var v: Dictionary = venues[id]
		if v["status"] == "cooldown" and weeks_closed >= int(v["cooldown_until"]):
			v["status"] = "prospect"
		if not is_active(v):
			continue
		# Only judge venues that were on this week's delivery manifest (an account
		# pitched late in the week starts on next Tuesday's run).
		if not v.has("week_need"):
			continue
		var t: Dictionary = TYPES[v["type"]]
		var beer: String = v["beer"]
		var s: Dictionary = stock.get(beer, { "cases": 0, "kegs_bbl": 0.0, "quality": 0.0, "style": "" })
		if float(v.get("beer_quality", 0.0)) <= 0.0 and float(s["quality"]) > 0.0:
			v["beer_quality"] = float(s["quality"])
			v["beer_style"] = str(s["style"])
		var pace := _pace(v, beer, float(v.get("beer_quality", 60.0)), str(v.get("beer_style", "")), top, sd)

		# The weekend: they sell what you DELIVERED. Short of the week's need = a stockout.
		var need: Dictionary = v["week_need"]
		var sold_cases: int = mini(int(v.get("on_hand_cases", 0)), int(need["cases"]))
		var sold_bbl: float = minf(float(v.get("on_hand_bbl", 0.0)), float(need["bbl"]))
		v["on_hand_cases"] = int(v.get("on_hand_cases", 0)) - sold_cases
		v["on_hand_bbl"] = float(v.get("on_hand_bbl", 0.0)) - sold_bbl
		var short: bool = sold_cases < int(need["cases"]) or sold_bbl < float(need["bbl"]) - 0.12
		v["last"] = { "pace": pace, "cases": sold_cases, "kegs_bbl": sold_bbl, "money": float(v.get("week_paid", 0.0)),
			"short": short }
		v.erase("week_need")
		v["week_paid"] = 0.0
		_history_push(v, beer)
		v["weeks"] = int(v["weeks"]) + 1

		# Patience: slow weeks (and, for impatient venues, stockouts) are strikes.
		var pat: Dictionary = PATIENCE[v["patience"]]
		var slow: bool = pace < float(pat["pace"])
		var strike: bool = slow or (short and v["patience"] in ["impatient", "grocery"])
		# a shop that wants a bigger lineup than you have now (you lost a slot)
		var thin: bool = _sku() != null and _sku().count() < _sku().min_lineup(v["type"])
		if thin:
			strike = true
		var why: String = "out of stock" if short and not slow else "selling too slowly"
		if thin:
			why = "your Beer Line Up is too small for them"
		if strike:
			v["strikes"] = int(v["strikes"]) + 1
			v["good_weeks"] = 0
			v["relationship"] = clampf(float(v["relationship"]) + RELATIONSHIP_STRIKE, 0.0, 100.0)
			var allowed: int = int(pat["strikes"]) + (1 if float(v["relationship"]) >= RELATIONSHIP_EXTRA_STRIKE else 0)
			if int(v["strikes"]) >= allowed:
				_lose(v, rep_out, why)
			else:
				rep_out["warnings"].append("%s: %s — %s — strike %d of %d." % [v["name"], beer,
					why, int(v["strikes"]), allowed])
			continue
		v["good_weeks"] = int(v["good_weeks"]) + 1
		v["relationship"] = clampf(float(v["relationship"]) + RELATIONSHIP_GOOD_WEEK, 0.0, 100.0)
		if short:
			rep_out["notes"].append("%s: short on %s this week." % [v["name"], beer])
		# Ladder: a passed trial wins the tap / the shelf; good weeks on tap earn a 2nd line.
		var trial_weeks: int = GROCERY_TRIAL_WEEKS if v["type"] == "chain_grocery" else TRIAL_WEEKS
		if v["status"] == "trial" and int(v["weeks"]) >= trial_weeks:
			if pace >= TRIAL_PASS_PACE:
				if t["draft"]:
					v["status"] = "on_tap"
					v["lines"] = 1
					v["good_weeks"] = 0
					rep_out["wins"].append("%s put %s on draft — a tap line!" % [v["name"], beer])
				else:
					v["status"] = "listed"
					rep_out["wins"].append("%s is keeping %s on the shelf." % [v["name"], beer])
		elif v["status"] == "on_tap" and int(v["lines"]) < int(t["lines"]) \
				and int(v["good_weeks"]) >= SECOND_LINE_WEEKS and rep >= SECOND_LINE_REP:
			v["lines"] = int(t["lines"])
			rep_out["wins"].append("%s gave you a second tap line." % v["name"])
	accounts_changed.emit()
	return rep_out

func _lose(v: Dictionary, rep_out: Dictionary, why: String) -> void:
	var pat: Dictionary = PATIENCE[v["patience"]]
	if v["status"] == "on_tap" and v["patience"] == "patient":
		v["status"] = "trial"          # patient venues give you a second look on cases
		v["lines"] = 0
		v["weeks"] = 0
		v["strikes"] = 0
		rep_out["losses"].append("%s pulled your tap (%s) — back to a case trial." % [v["name"], why])
		return
	v["status"] = "cooldown"
	v["lines"] = 0
	v["strikes"] = 0
	v["cooldown_until"] = weeks_closed + int(pat["cooldown"])
	rep_out["losses"].append("%s dropped you (%s). They won't meet again for %d weeks." % [
		v["name"], why, int(pat["cooldown"])])

## What this account will want this week: { cases, bbl } (kegs as bbl). Sized from
## the type's normal order × how fast this beer sells here. DeliveryRoutes splits it
## over Tuesday + Thursday.
func weekly_need(v: Dictionary) -> Dictionary:
	var t: Dictionary = TYPES[v["type"]]
	var sd = get_node_or_null("/root/SalesDemand")
	var pace := _pace(v, str(v["beer"]), float(v.get("beer_quality", 70.0)), str(v.get("beer_style", "")), _top_seller(), sd)
	# cases only for beers in the SKU lineup; a bigger lineup = more shelf facings at shops
	var case_mult: float = 0.0 if not _case_ok(str(v["beer"])) else (_sku().facings_mult(v["type"]) if _sku() else 1.0)
	if v["status"] == "on_tap":
		return { "cases": int(round(float(t["cases"]) * float(t["keep"]) * pace * case_mult)),
			"bbl": float(v["lines"]) * float(t["line_bbl"]) * pace }
	if t["draft"] and case_mult <= 0.0:
		return { "cases": 0, "bbl": float(t["line_bbl"]) * pace }   # a non-SKU beer goes to a draft venue in kegs
	return { "cases": int(round(float(t["cases"]) * pace * case_mult)), "bbl": 0.0 }

## How fast this beer sells here vs a normal pace (1.0 = an average beer, q75, normal fit).
func _pace(v: Dictionary, beer: String, quality: float, style: String, top: String, sd) -> float:
	var p: float = clampf(0.4 + (quality - 50.0) * 0.024, 0.3, 1.3)
	if sd and style != "":
		p *= 0.7 + 0.6 * float(sd.style_pull(v["borough"], style))
	match str(v["ask"]):
		"best_seller":
			if top != "" and beer != top:
				p *= ASK_MISS_PACE
		"new":
			if beer in (v["history"] as Array):
				p *= ASK_MISS_PACE
	if str(v["style_slot"]) != "" and style != "" and StyleSimilarity.family_of(style) != str(v["style_slot"]):
		p *= STYLE_SLOT_MISS_PACE
	if _sku() and style != "":
		p *= _sku().season_mult(style)      # seasonal styles sell faster in season, sag after
	if v["discount"]:
		p *= DISCOUNT_PACE_MULT
	return p

func _history_push(v: Dictionary, beer: String) -> void:
	var h: Array = v["history"]
	if h.is_empty() or h.back() != beer:
		h.append(beer)
	while h.size() > HISTORY_LEN:
		h.pop_front()

## Your best seller: a flagship brand if you have one, else the most bbl poured.
func _top_seller() -> String:
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and not ft.flagships.is_empty():
		return str(ft.flagships[0].get("brand", ""))
	var bl = get_node_or_null("/root/BrewLog")
	var best := ""
	var best_bbl := -1.0
	if bl:
		var by: Dictionary = {}
		for b in bl.all_brews:
			by[str(b.get("beer_name", ""))] = float(by.get(str(b.get("beer_name", "")), 0.0)) + float(b.get("packaged_bbl", 0.0))
		for k in by:
			if float(by[k]) > best_bbl:
				best_bbl = float(by[k])
				best = str(k)
	return best

# ── Save / Load ──────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "venues": venues.duplicate(true), "weeks_closed": weeks_closed,
		"last_week_report": last_week_report.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	var saved: Dictionary = data.get("venues", {})
	if not saved.is_empty():
		venues = saved.duplicate(true)
		_add_missing_named()
	weeks_closed = int(data.get("weeks_closed", 0))
	last_week_report = data.get("last_week_report", {}).duplicate(true)
