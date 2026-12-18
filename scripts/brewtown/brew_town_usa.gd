# brew_town_usa.gd — Autoload singleton. Register as "BrewTownUSA".
#
# The national TOWN-vs-TOWN beer competition (see the brew-town-usa design memos).
# This file is PHASE 1: the AI competition engine only — the yearly style draw,
# the 9 rival regions & their candidate cities, rep selection, and Gold/Silver/
# Bronze + Best-in-Show scoring. It does NOT yet read the player's real beers or
# run the town selection summit; those are later phases that layer on top of the
# public API here (preview_draw / resolve_year / run_year).
#
# Design is sim-validated (500 campaigns x 10yrs). Two deliberate calls baked in:
#   • Peak-reward scoring (a city's few 5s beat a wall of 4s) — "focus > breadth".
#   • Cleveland is left as the ~22%-of-titles dynasty, the boss to dethrone.
extends Node

signal styles_announced(year: int, styles: Array, theme: String)   # the 6-month reveal
signal competition_resolved(year: int, result: Dictionary)          # after nationals
signal summit_ready(number: int, styles: Array, theme: String)      # Winter: the summit popped open

const SUMMIT_SCREEN := "res://scripts/ui/brew_town_screen.gd"
const SUMMIT_MODEL := "res://scripts/brewtown/brew_town_summit.gd"

# ── Style families (the 8-way rating axis) ───────────────────────────────────
enum Fam { IPA, PALE, LAGER, WHEAT, DARK, BELG, SOUR, SPEC }
const FAM_NAMES := ["IPA", "Pale", "Lager", "Wheat", "Dark", "Belgian", "Sour", "Specialty"]

# The 3 fixed anchors, judged EVERY year (real GABF's most-entered; Light Lager
# is the marquee). Exempt from the cooldown.
const FIXED := ["West Coast IPA", "Hazy IPA", "American Light Lager"]

# Guardrails.
const FAMILY_CAP := 3          # max styles of one family in the 10 (themes relax their own)
const MIN_FAMILIES := 5        # at least this many of the 8 families each year
const COOLDOWN_YEARS := 3      # a rotating style can't return within this many years
const THEME_CHANCE := 0.34     # chance a year (from yr 3+) is themed

# Built in _ready() (kept as vars to stay clear of const-expression pitfalls).
var catalog: Dictionary = {}       # style_name -> { "fam": int, "tier": String("F"/"A"/"B"/"C") }
var cities: Array = []             # [{ "name", "region", "r":[8 ints], "sig":[String] }]
var region_order: Array = []       # stable region iteration order
var themes: Array = []             # [{ "name", "fav":[fam ints], "cap_fam":int(-1), "cap_n":int, "tier_c":bool }]

# Annual scheduler: reveal the slate in Summer, compete the following Winter
# (~6 months later, the planning window). Driven by TimeManager.day_changed.
const ANNOUNCE_MONTH := 8   # Summer reveal
const ANNOUNCE_DAY := 1
const COMPETE_MONTH := 2    # Winter competition (of the following calendar year)
const COMPETE_DAY := 14

# Persistent campaign state.
var history: Array = []            # per resolved year: the result dictionaries
var _recent: Array = []            # last COOLDOWN_YEARS entries, each an Array of rotating style names
var comp_number: int = 1           # 1-based competition index — drives the difficulty ramp
var pending: Dictionary = {}       # announced-but-unresolved slate: { number, styles, theme }
var player_town_name: String = "Your Town"   # label for the player's town in the standings

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	ensure_built()
	_connect_calendar()

## Build the static data if it hasn't been yet. _ready normally does this, but a
## guard makes the autoload robust against any init-order edge case (and headless
## harnesses that don't run autoload _ready). Idempotent + cheap.
func ensure_built() -> void:
	if not catalog.is_empty():
		return
	_build_catalog()
	_build_cities()
	_build_themes()


# ── Public API ───────────────────────────────────────────────────────────────

## Deterministic seeding (for tests / reproducible previews). Pass 0 to randomize.
func set_seed(s: int) -> void:
	if s == 0:
		_rng.randomize()
	else:
		_rng.seed = s

## The 6-month reveal: draw the year's 10 styles WITHOUT recording them.
## Returns { "styles": Array[String], "theme": String("" if open) }.
func preview_draw(year: int) -> Dictionary:
	ensure_built()
	return _draw(year)

## Name the player's town (from brewery/town identity) for the standings.
func set_town_name(n: String) -> void:
	if n.strip_edges() != "":
		player_town_name = n.strip_edges()

## Convert a BrewTownSummit.resolve() winners map -> town_entries (style -> quality).
static func town_entries_from_winners(winners: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for style in winners:
		out[style] = float((winners[style] as Dictionary).get("quality", 0.0))
	return out

## Score a given slate: pick each region's rep, run the medals, find the champion.
## Pass town_entries (style -> 0-100 quality) to enter the player's town.
func resolve_year(year: int, styles: Array, town_entries: Dictionary = {}) -> Dictionary:
	ensure_built()
	return _resolve(year, styles, town_entries)

## The main entry point: draw -> resolve -> record -> emit. Returns the result.
func run_year(year: int) -> Dictionary:
	ensure_built()
	var drawn := _draw(year)
	styles_announced.emit(year, drawn["styles"], drawn["theme"])
	var result := _resolve(year, drawn["styles"])
	result["theme"] = drawn["theme"]
	# Record for cooldown + history.
	var rotating: Array = []
	for s in drawn["styles"]:
		if not FIXED.has(s):
			rotating.append(s)
	_recent.append(rotating)
	while _recent.size() > COOLDOWN_YEARS:
		_recent.pop_front()
	history.append(result)
	competition_resolved.emit(year, result)
	return result

## A city's rating for a specific style: a signature overrides to 5, else the
## city's baseline in that style's family.
func rating_for(city: Dictionary, style_name: String) -> int:
	ensure_built()
	var sig: Array = city.get("sig", [])
	if sig.has(style_name):
		return 5
	var entry: Dictionary = catalog.get(style_name, {})
	var fam: int = int(entry.get("fam", Fam.SPEC))
	var r: Array = city.get("r", [])
	return int(r[fam]) if fam < r.size() else 3

func campaign_phase(year: int) -> String:
	if year <= 3: return "Early"
	if year <= 7: return "Mid"
	return "Late"


# ── Draw engine ──────────────────────────────────────────────────────────────

func _phase_counts(year: int) -> Dictionary:
	if year <= 3: return {"A": 4, "B": 2, "C": 1}
	if year <= 7: return {"A": 3, "B": 3, "C": 1}
	return {"A": 2, "B": 3, "C": 2}

func _recent_names() -> Dictionary:
	var seen: Dictionary = {}
	for yr in _recent:
		for n in yr:
			seen[n] = true
	return seen

func _pick_theme(year: int) -> Dictionary:
	if year >= 3 and _rng.randf() < THEME_CHANCE:
		return themes[_rng.randi() % themes.size()]
	return {}

func _draw(year: int) -> Dictionary:
	var counts := _phase_counts(year)
	var theme := _pick_theme(year)
	var blocked := _recent_names()
	# Rotating pool grouped by tier.
	var pool_by_tier := {"A": [], "B": [], "C": []}
	for sname in catalog.keys():
		var e: Dictionary = catalog[sname]
		var tier := str(e["tier"])
		if tier == "F" or blocked.has(sname):
			continue
		pool_by_tier[tier].append(sname)

	# Rejection-sample a slate that satisfies the guardrails; relax min-families once.
	for relax in range(2):
		for _attempt in range(6000):
			var slate: Array = FIXED.duplicate()
			var ok := true
			for tier in ["A", "B", "C"]:
				var picks := _weighted_sample(pool_by_tier[tier], int(counts[tier]), theme)
				if picks.size() < int(counts[tier]):
					ok = false
					break
				slate.append_array(picks)
			if not ok:
				continue
			if _slate_valid(slate, theme, relax == 1):
				return {"styles": slate, "theme": str(theme.get("name", ""))}
	# Extreme fallback (should never hit): fixed only.
	return {"styles": FIXED.duplicate(), "theme": str(theme.get("name", ""))}

func _slate_valid(slate: Array, theme: Dictionary, relaxed: bool) -> bool:
	var fc := [0, 0, 0, 0, 0, 0, 0, 0]
	for sname in slate:
		fc[int(catalog[sname]["fam"])] += 1
	var cap_fam: int = int(theme.get("cap_fam", -1))
	var cap_n: int = int(theme.get("cap_n", FAMILY_CAP))
	for f in range(8):
		var cap := cap_n if f == cap_fam else FAMILY_CAP
		if fc[f] > cap:
			return false
	var distinct := 0
	for f in range(8):
		if fc[f] > 0:
			distinct += 1
	return distinct >= (4 if relaxed else MIN_FAMILIES)

## Weighted draw without replacement; a theme triples its favored families
## (and doubles Tier-C when the theme leans historical).
func _weighted_sample(pool: Array, n: int, theme: Dictionary) -> Array:
	var work: Array = pool.duplicate()
	var out: Array = []
	var fav: Array = theme.get("fav", [])
	var tier_c: bool = bool(theme.get("tier_c", false))
	while out.size() < n and work.size() > 0:
		var weights: Array = []
		var total := 0.0
		for sname in work:
			var w := 1.0
			var e: Dictionary = catalog[sname]
			if fav.has(int(e["fam"])):
				w *= 3.0
			if tier_c and str(e["tier"]) == "C":
				w *= 2.0
			weights.append(w)
			total += w
		var roll := _rng.randf() * total
		var idx := 0
		while idx < weights.size() - 1 and roll >= weights[idx]:
			roll -= weights[idx]
			idx += 1
		out.append(work[idx])
		work.remove_at(idx)
	return out


# ── Resolution: reps, medals, champion ───────────────────────────────────────

func _pick_rep(region: String, styles: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -1.0
	for c in cities:
		if str(c["region"]) != region:
			continue
		var s := 0.0
		for st in styles:
			s += float(rating_for(c, st))
		s += _rng.randf() * 0.25   # light tie-breaking noise
		if s > best_score:
			best_score = s
			best = c
	return best

## `town_entries` (style -> summit quality 0-100) injects the PLAYER'S TOWN as a
## 10th competitor. Empty = AI-only (early game / player not competing).
func _resolve(year: int, styles: Array, town_entries: Dictionary = {}) -> Dictionary:
	# One rep city per region.
	var reps: Dictionary = {}   # region -> city dict
	for rg in region_order:
		reps[rg] = _pick_rep(rg, styles)
	var has_town := not town_entries.is_empty()

	var points: Dictionary = {}
	for rg in region_order:
		points[rg] = 0
	if has_town:
		points[player_town_name] = 0
	var bis := {"score": -99.0, "region": "", "city": "", "style": ""}
	var medals_by_style: Array = []

	for st in styles:
		var entries: Array = []
		for rg in region_order:
			var sc := float(rating_for(reps[rg], st)) + _rng.randfn(0.0, 0.7)
			entries.append({"region": rg, "city": str(reps[rg]["name"]), "score": sc})
		if has_town:
			# Summit quality is 0-100; map to the rivals' 1-5 rating scale (100 -> 5).
			var tsc := float(town_entries.get(st, 0.0)) / 20.0 + _rng.randfn(0.0, 0.7)
			entries.append({"region": player_town_name, "city": player_town_name, "score": tsc})
		for e in entries:
			if e["score"] > bis["score"]:
				bis = {"score": e["score"], "region": e["region"], "city": e["city"], "style": st}
		entries.sort_custom(func(a, b): return a["score"] > b["score"])
		points[entries[0]["region"]] += 3
		points[entries[1]["region"]] += 2
		points[entries[2]["region"]] += 1
		medals_by_style.append({
			"style": st,
			"gold": entries[0]["region"], "gold_city": entries[0]["city"],
			"silver": entries[1]["region"], "bronze": entries[2]["region"],
		})

	points[bis["region"]] += 5   # Best in Show

	var board: Array = []
	for rg in region_order:
		board.append({"region": rg, "city": str(reps[rg]["name"]), "points": int(points[rg])})
	if has_town:
		board.append({"region": player_town_name, "city": player_town_name, "points": int(points[player_town_name])})
	board.sort_custom(func(a, b): return a["points"] > b["points"])

	var rep_map: Dictionary = {}
	for rg in region_order:
		rep_map[rg] = str(reps[rg]["name"])

	var town_place := 0
	if has_town:
		for i in board.size():
			if str(board[i]["region"]) == player_town_name:
				town_place = i + 1
				break

	return {
		"year": year,
		"styles": styles,
		"reps": rep_map,
		"board": board,
		"champion": board[0]["region"],
		"champion_city": board[0]["city"],
		"best_in_show": {"region": bis["region"], "city": bis["city"], "style": bis["style"]},
		"medals": medals_by_style,
		"player_town": player_town_name if has_town else "",
		"town_points": int(points.get(player_town_name, 0)) if has_town else 0,
		"town_place": town_place,
	}


# ── Data builders ────────────────────────────────────────────────────────────

func _cat(dst: Dictionary, sname: String, fam: int, tier: String) -> void:
	dst[sname] = {"fam": fam, "tier": tier}

func _build_catalog() -> void:
	var c: Dictionary = {}
	_cat(c, "West Coast IPA", Fam.IPA, "F"); _cat(c, "Hazy IPA", Fam.IPA, "F"); _cat(c, "American Light Lager", Fam.LAGER, "F")
	_cat(c, "Double IPA", Fam.IPA, "B"); _cat(c, "Session IPA", Fam.IPA, "A"); _cat(c, "Cold IPA", Fam.IPA, "B")
	_cat(c, "Black IPA", Fam.IPA, "B"); _cat(c, "Red IPA", Fam.IPA, "B"); _cat(c, "Imperial Hazy IPA", Fam.IPA, "B")
	_cat(c, "American Pale Ale", Fam.PALE, "A"); _cat(c, "Amber Ale", Fam.PALE, "A"); _cat(c, "Blonde Ale", Fam.PALE, "A")
	_cat(c, "Kolsch", Fam.PALE, "A"); _cat(c, "Cream Ale", Fam.PALE, "A"); _cat(c, "ESB", Fam.PALE, "B"); _cat(c, "California Common", Fam.PALE, "B")
	_cat(c, "German Pilsner", Fam.LAGER, "A"); _cat(c, "Czech Pilsner", Fam.LAGER, "B"); _cat(c, "Helles", Fam.LAGER, "B")
	_cat(c, "Vienna Lager", Fam.LAGER, "A"); _cat(c, "Oktoberfest", Fam.LAGER, "A"); _cat(c, "Munich Dunkel", Fam.LAGER, "B")
	_cat(c, "Schwarzbier", Fam.LAGER, "B"); _cat(c, "Bock", Fam.LAGER, "B"); _cat(c, "Doppelbock", Fam.LAGER, "B")
	_cat(c, "Mexican Lager", Fam.LAGER, "B"); _cat(c, "Rauchbier", Fam.LAGER, "C"); _cat(c, "Eisbock", Fam.LAGER, "C"); _cat(c, "Baltic Porter", Fam.LAGER, "C")
	_cat(c, "Hefeweizen", Fam.WHEAT, "A"); _cat(c, "American Wheat", Fam.WHEAT, "A"); _cat(c, "Witbier", Fam.WHEAT, "A")
	_cat(c, "Dunkelweizen", Fam.WHEAT, "B"); _cat(c, "Weizenbock", Fam.WHEAT, "C")
	_cat(c, "American Stout", Fam.DARK, "A"); _cat(c, "Oatmeal Stout", Fam.DARK, "A"); _cat(c, "Milk Stout", Fam.DARK, "A")
	_cat(c, "Irish Dry Stout", Fam.DARK, "A"); _cat(c, "Porter", Fam.DARK, "A"); _cat(c, "Brown Ale", Fam.DARK, "A")
	_cat(c, "Imperial Stout", Fam.DARK, "B"); _cat(c, "Barrel-Aged Imperial Stout", Fam.DARK, "B"); _cat(c, "American Barleywine", Fam.DARK, "B")
	_cat(c, "English Barleywine", Fam.DARK, "C"); _cat(c, "Wee Heavy", Fam.DARK, "C"); _cat(c, "Old Ale", Fam.DARK, "C")
	_cat(c, "Saison", Fam.BELG, "A"); _cat(c, "Belgian Blonde", Fam.BELG, "B"); _cat(c, "Belgian Dubbel", Fam.BELG, "B")
	_cat(c, "Belgian Tripel", Fam.BELG, "B"); _cat(c, "Belgian Quad", Fam.BELG, "B"); _cat(c, "Belgian Golden Strong", Fam.BELG, "B")
	_cat(c, "Biere de Garde", Fam.BELG, "C"); _cat(c, "Brett Saison", Fam.BELG, "C")
	_cat(c, "Gose", Fam.SOUR, "A"); _cat(c, "Berliner Weisse", Fam.SOUR, "A"); _cat(c, "Fruited Kettle Sour", Fam.SOUR, "A")
	_cat(c, "Flanders Red", Fam.SOUR, "B"); _cat(c, "Oud Bruin", Fam.SOUR, "B"); _cat(c, "Gueuze", Fam.SOUR, "C"); _cat(c, "Fruited Lambic", Fam.SOUR, "C")
	_cat(c, "Fruit Beer", Fam.SPEC, "A"); _cat(c, "Pastry Stout", Fam.SPEC, "B"); _cat(c, "Coffee Beer", Fam.SPEC, "B")
	_cat(c, "Fresh-Hop IPA", Fam.SPEC, "B"); _cat(c, "Pumpkin Ale", Fam.SPEC, "B"); _cat(c, "Chili Beer", Fam.SPEC, "C")
	_cat(c, "Herb-Spice Beer", Fam.SPEC, "C"); _cat(c, "Grodziskie", Fam.SPEC, "C"); _cat(c, "Kentucky Common", Fam.SPEC, "C")
	catalog = c

func _city(cname: String, cregion: String, r: Array, sig: Array) -> Dictionary:
	return {"name": cname, "region": cregion, "r": r, "sig": sig}

func _build_cities() -> void:
	# ratings order: [IPA, Pale, Lager, Wheat, Dark, Belgian, Sour, Specialty]  (TUNED values)
	cities = [
		_city("Bend", "Pacific NW", [5,4,4,3,3,3,3,5], ["West Coast IPA","Fresh-Hop IPA"]),
		_city("Portland OR", "Pacific NW", [4,5,4,3,3,3,4,5], ["American Pale Ale","ESB","Fresh-Hop IPA"]),
		_city("Seattle", "Pacific NW", [4,4,5,3,2,3,3,4], ["German Pilsner","Helles"]),
		_city("Yakima", "Pacific NW", [5,4,3,2,2,2,2,5], ["Fresh-Hop IPA","West Coast IPA"]),
		_city("Santa Rosa", "NorCal", [5,4,3,3,3,5,5,3], ["Double IPA","Belgian Golden Strong","Flanders Red"]),
		_city("Bay Area", "NorCal", [4,4,5,3,3,4,3,3], ["California Common","German Pilsner"]),
		_city("Sacramento", "NorCal", [4,4,3,3,3,3,3,3], ["West Coast IPA"]),
		_city("San Diego", "SoCal", [5,4,4,3,4,4,3,4], ["Double IPA","Imperial Stout"]),
		_city("Los Angeles", "SoCal", [5,4,3,3,4,3,4,4], ["Imperial Hazy IPA","Pastry Stout"]),
		_city("Orange County", "SoCal", [4,4,3,3,5,5,5,5], ["Pastry Stout","Barrel-Aged Imperial Stout","Belgian Quad","Fruited Kettle Sour"]),
		_city("Central Coast", "SoCal", [4,5,5,3,5,4,4,4], ["German Pilsner","ESB","Barrel-Aged Imperial Stout"]),
		_city("Inland Empire", "SoCal", [4,4,3,3,3,3,3,3], ["West Coast IPA"]),
		_city("Denver", "Mountain", [5,4,4,4,4,4,4,4], ["West Coast IPA"]),
		_city("Fort Collins", "Mountain", [4,4,4,3,4,5,5,3], ["Belgian Dubbel","Belgian Tripel","Flanders Red","Amber Ale"]),
		_city("Longmont", "Mountain", [4,4,4,3,5,3,3,3], ["Milk Stout","Barrel-Aged Imperial Stout"]),
		_city("Cleveland", "Midwest", [5,4,5,4,5,3,3,4], ["West Coast IPA","Double IPA","German Pilsner","Oktoberfest","Hefeweizen"]),
		_city("Chicago", "Midwest", [5,4,4,3,5,4,4,4], ["Barrel-Aged Imperial Stout","Hazy IPA"]),
		_city("Cincinnati", "Midwest", [4,4,5,4,3,3,3,3], ["German Pilsner","Oktoberfest"]),
		_city("Grand Rapids", "Midwest", [4,4,3,3,5,4,3,4], ["Barrel-Aged Imperial Stout","Belgian Tripel","Pastry Stout"]),
		_city("Milwaukee", "Midwest", [4,4,5,4,4,3,3,3], ["American Light Lager","Doppelbock"]),
		_city("Austin", "Texas", [4,4,5,3,3,5,5,4], ["German Pilsner","Helles","Saison","Brett Saison"]),
		_city("Fredericksburg", "Texas", [3,3,5,4,2,3,2,3], ["Oktoberfest","Helles","German Pilsner"]),
		_city("Houston", "Texas", [4,4,4,3,3,4,3,3], ["Belgian Dubbel"]),
		_city("Asheville", "Southeast", [4,4,3,3,4,4,5,4], ["Flanders Red","Gueuze","Barrel-Aged Imperial Stout","ESB"]),
		_city("Tampa", "Southeast", [5,4,3,4,4,3,5,5], ["Gose","Fruited Kettle Sour","Hazy IPA","Pastry Stout"]),
		_city("Atlanta", "Southeast", [4,4,4,3,3,4,4,3], ["Saison"]),
		_city("Burlington", "New England", [5,5,4,3,4,4,4,3], ["Hazy IPA","American Pale Ale","Saison"]),
		_city("Boston", "New England", [5,4,3,3,4,4,4,4], ["Hazy IPA","Pastry Stout"]),
		_city("Portland ME", "New England", [4,4,3,4,3,5,5,3], ["Belgian Tripel","Belgian Dubbel","Gueuze","Witbier"]),
		_city("New York City", "Mid-Atlantic", [5,4,4,3,3,3,4,4], ["Hazy IPA","German Pilsner"]),
		_city("Philadelphia", "Mid-Atlantic", [4,4,4,3,3,5,4,3], ["Saison","Belgian Tripel","ESB"]),
		_city("DC/Richmond", "Mid-Atlantic", [5,4,4,3,4,4,4,4], ["Hazy IPA","German Pilsner","Saison"]),
	]
	region_order = ["Pacific NW", "NorCal", "SoCal", "Mountain", "Midwest", "Texas", "Southeast", "New England", "Mid-Atlantic"]

func _build_themes() -> void:
	themes = [
		{"name": "Lager Renaissance", "fav": [Fam.LAGER], "cap_fam": Fam.LAGER, "cap_n": 5, "tier_c": false},
		{"name": "Pastry & Haze", "fav": [Fam.IPA, Fam.SPEC, Fam.DARK], "cap_fam": -1, "cap_n": FAMILY_CAP, "tier_c": false},
		{"name": "Old-World Heritage", "fav": [Fam.LAGER, Fam.BELG, Fam.SOUR, Fam.SPEC, Fam.WHEAT], "cap_fam": -1, "cap_n": FAMILY_CAP, "tier_c": true},
		{"name": "Hop Harvest", "fav": [Fam.IPA, Fam.PALE, Fam.SPEC], "cap_fam": -1, "cap_n": FAMILY_CAP, "tier_c": false},
		{"name": "Barrel & Funk", "fav": [Fam.DARK, Fam.SOUR, Fam.BELG], "cap_fam": -1, "cap_n": FAMILY_CAP, "tier_c": false},
	]


# ── Annual scheduler ─────────────────────────────────────────────────────────

func _connect_calendar() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm != null and tm.has_signal("day_changed") and not tm.day_changed.is_connected(_on_day_tick):
		tm.day_changed.connect(_on_day_tick)

# TimeManager emits day_changed(day, month, year).
func _on_day_tick(day: int, month: int, _year: int) -> void:
	if month == ANNOUNCE_MONTH and day == ANNOUNCE_DAY and pending.is_empty():
		announce_next()
	elif month == COMPETE_MONTH and day == COMPETE_DAY and not pending.is_empty():
		_open_summit_or_resolve()

## Winter competition day: pop the summit for the player, or resolve AI-only if
## the UI can't be shown / the player doesn't qualify.
func _open_summit_or_resolve() -> void:
	var scene = get_tree().current_scene if is_inside_tree() else null
	if scene == null or not player_qualifies():
		resolve_pending(_auto_town_entries())   # not invited (or no UI) — the town's brewers pick without you
		return
	var scr = load(SUMMIT_SCREEN).new()
	scene.add_child(scr)
	if scr.has_method("open_to_summit"):
		scr.open_to_summit()
	if scr.has_signal("closed") and not scr.closed.is_connected(_on_summit_closed):
		scr.closed.connect(_on_summit_closed)
	summit_ready.emit(comp_number, pending.get("styles", []), str(pending.get("theme", "")))

## If the player closed the summit without finalizing, resolve AI-only so the
## competition still happens this year.
func _on_summit_closed() -> void:
	if not pending.is_empty():
		resolve_pending(_auto_town_entries())   # bailed — the town still fields an auto-selected slate

## Let the local brewers auto-select the town's national entries (no player input).
## Used when the player isn't invited to the summit, or opens it and bails.
func _auto_town_entries() -> Dictionary:
	if pending.is_empty():
		return {}
	var sm = load(SUMMIT_MODEL).new()
	sm.setup(self, comp_number, pending.get("styles", []), {}, 0)
	var res: Dictionary = sm.resolve()
	return town_entries_from_winners(res.get("winners", {}))

## A council seat is EARNED: a medal (any flagship) OR a strong reputation.
const QUALIFY_REP := 50.0

func player_qualifies() -> bool:
	if not is_inside_tree():
		return false
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft != null:
		var fl = ft.get("flagships")
		if fl is Array and (fl as Array).size() > 0:
			return true
	var br = get_node_or_null("/root/BreweryReputation")
	if br != null:
		var ov = br.get("overall")
		if ov != null and float(ov) >= QUALIFY_REP:
			return true
	return false

## For the UI: { qualified, medals, rep, needed }.
func qualification_status() -> Dictionary:
	var medals := 0
	var rep := 0.0
	if is_inside_tree():
		var ft = get_node_or_null("/root/FlagshipTracker")
		if ft != null:
			var fl = ft.get("flagships")
			if fl is Array:
				medals = (fl as Array).size()
		var br = get_node_or_null("/root/BreweryReputation")
		if br != null:
			var ov = br.get("overall")
			if ov != null:
				rep = float(ov)
	var q: bool = medals > 0 or rep >= QUALIFY_REP
	var needed := ""
	if not q:
		needed = "Win a medal, or build your reputation to %d (now %d)." % [int(QUALIFY_REP), int(rep)]
	return {"qualified": q, "medals": medals, "rep": rep, "needed": needed}

## The 6-month reveal: draw the upcoming competition's slate and hold it pending.
func announce_next() -> void:
	ensure_built()
	var drawn := _draw(comp_number)
	pending = {"number": comp_number, "styles": drawn["styles"], "theme": drawn["theme"]}
	styles_announced.emit(comp_number, drawn["styles"], drawn["theme"])

## Resolve the pending slate at competition time. PHASE 2: AI-only. PHASE 3 will
## inject the player's town as the 10th (small-town-hero) competitor here, after
## the town selection summit has chosen the town's per-style entries.
func resolve_pending(town_entries: Dictionary = {}) -> Dictionary:
	if pending.is_empty():
		return {}
	var num: int = int(pending["number"])
	var styles: Array = pending["styles"]
	var result := _resolve(num, styles, town_entries)
	result["theme"] = str(pending["theme"])
	var rotating: Array = []
	for s in styles:
		if not FIXED.has(s):
			rotating.append(s)
	_recent.append(rotating)
	while _recent.size() > COOLDOWN_YEARS:
		_recent.pop_front()
	history.append(result)
	pending = {}
	comp_number += 1
	competition_resolved.emit(num, result)
	return result


# ── Debug (call from the editor: BrewTownUSA.debug_campaign() ) ───────────────

## Runs a throwaway N-year campaign and prints it, WITHOUT disturbing the live
## save state. Handy for eyeballing the engine in the remote debugger.
func debug_campaign(years: int = 10, campaign_seed: int = 20260728) -> void:
	var saved_history := history
	var saved_recent := _recent
	history = []
	_recent = []
	set_seed(campaign_seed)
	var lines: Array = []
	for y in range(1, years + 1):
		var res := run_year(y)
		var b: Array = res["board"]
		var styles_txt: String = ", ".join(res["styles"])
		var theme_txt: String = res["theme"] if str(res["theme"]) != "" else "Open draw"
		lines.append("Y%d [%s] %s" % [y, campaign_phase(y), theme_txt])
		lines.append("  Styles: " + styles_txt)
		lines.append("  Champion: %s (%s) %dpts | 2nd %s %d | 3rd %s %d" % [
			b[0]["region"], b[0]["city"], b[0]["points"],
			b[1]["region"], b[1]["points"], b[2]["region"], b[2]["points"]])
		lines.append("  Best in Show: %s (%s) - %s" % [
			res["best_in_show"]["city"], res["best_in_show"]["region"], res["best_in_show"]["style"]])
	print("\n".join(lines))
	# restore live state + reseed random
	history = saved_history
	_recent = saved_recent
	_rng.randomize()


# ── Save / Load ──────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"history": history.duplicate(true),
		"recent": _recent.duplicate(true),
		"comp_number": comp_number,
		"pending": pending.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	history = (data.get("history", []) as Array).duplicate(true)
	_recent = (data.get("recent", []) as Array).duplicate(true)
	comp_number = int(data.get("comp_number", 1))
	pending = (data.get("pending", {}) as Dictionary).duplicate(true)
