# beer_stats.gd — Autoload singleton ("BeerStats").
#
# Per-BEER history for the Beer Line Up page (computer):
#   • TAPROOM rating — every pint served at your taproom, as 0.5–5★ (TaproomReputation.stars_for)
#   • ONLINE rating  — the beer-geek BeerApp reviews (enthusiasts, collectors…)
#   • AWARDS         — CUP medals and FEST wins
#   • SALES          — barrels sold per week, by place (a shop's name or "Taproom") and borough
# Fed by: customer_base (taproom serves + pours), DeliveryRoutes.deliver_stop (shops),
# CupTracker (medals) and FlagshipTracker.award_fest_flagship (fest wins).
extends Node

const SPEED_WEEKS: int = 4            # "how fast it's selling" = average over this many weeks
const KEEP_WEEKS: int = 12            # weekly sales buckets kept per beer

## beer -> { tap_n, tap_sum, web_n, web_sum, awards: [{event, score, medal, year}],
##           weeks: {week_index: bbl}, places: {name: bbl}, boroughs: {id: bbl} }
var beers: Dictionary = {}

func _entry(beer: String) -> Dictionary:
	if not beers.has(beer):
		beers[beer] = { "tap_n": 0, "tap_sum": 0.0, "web_n": 0, "web_sum": 0.0, "awards": [],
			"weeks": {}, "places": {}, "boroughs": {} }
	return beers[beer]

func _week() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return (int(tm.total_day_count()) - 1) / 7 if tm and tm.has_method("total_day_count") else 0

static func _stars(sat: float) -> float:
	return clampf(round(sat / 10.0) / 2.0, 0.5, 5.0)

# ── Recording ────────────────────────────────────────────────────────────────

## A pint served at the taproom. `reviewer` customers also post the online (BeerApp) rating.
func note_serve(beer: String, satisfaction: float, reviewer: bool) -> void:
	if beer == "":
		return
	var e := _entry(beer)
	var s := _stars(satisfaction)
	e["tap_n"] = int(e["tap_n"]) + 1
	e["tap_sum"] = float(e["tap_sum"]) + s
	if reviewer:
		e["web_n"] = int(e["web_n"]) + 1
		e["web_sum"] = float(e["web_sum"]) + s

## Beer sold: `place` = a shop's name or "Taproom", `borough` = its borough id.
func note_sale(beer: String, place: String, borough: String, bbl: float) -> void:
	if beer == "" or bbl <= 0.0:
		return
	var e := _entry(beer)
	var w := _week()
	var weeks: Dictionary = e["weeks"]
	weeks[w] = float(weeks.get(w, 0.0)) + bbl
	for k in weeks.keys():
		if int(k) < w - KEEP_WEEKS:
			weeks.erase(k)
	e["places"][place] = float(e["places"].get(place, 0.0)) + bbl
	if borough != "":
		e["boroughs"][borough] = float(e["boroughs"].get(borough, 0.0)) + bbl

## Prizes won but not celebrated yet (AwardWinScreen takes them). Not saved: they're
## shown the moment the result is in.
var new_wins: Array = []

func take_new_wins() -> Array:
	var out := new_wins
	new_wins = []
	return out

## A CUP medal ("Gold"/"Silver"/"Bronze"/"" = entered, no medal) or a FEST win ("Won").
func note_award(beer: String, event: String, score: float, medal: String) -> void:
	if beer == "":
		return
	var tm = get_node_or_null("/root/TimeManager")
	var row := {"event": event, "medal": medal, "beer": beer, "year": int(tm.year) if tm else 1, "art": AwardArt.art_id(event, medal)}
	if row["art"] != "" and not AwardArt.won(beer).any(func(a): return AwardArt.key(a) == AwardArt.key(row)):
		new_wins.append(row)
	(_entry(beer)["awards"] as Array).append({ "event": event, "score": score, "medal": medal,
		"year": int(tm.year) if tm else 1 })
	LiveryAwardStamps.note_award(event, medal)

# ── Queries ──────────────────────────────────────────────────────────────────

## [average stars, count] at the taproom (count 0 = no ratings yet).
func taproom_rating(beer: String) -> Array:
	var e: Dictionary = beers.get(beer, {})
	var n: int = int(e.get("tap_n", 0))
	return [float(e.get("tap_sum", 0.0)) / n if n > 0 else 0.0, n]

## [average stars, count] online (BeerApp reviews).
func online_rating(beer: String) -> Array:
	var e: Dictionary = beers.get(beer, {})
	var n: int = int(e.get("web_n", 0))
	return [float(e.get("web_sum", 0.0)) / n if n > 0 else 0.0, n]

func awards(beer: String) -> Array:
	return beers.get(beer, {}).get("awards", [])

## Barrels a week, averaged over the last SPEED_WEEKS weeks (this week included).
func bbl_per_week(beer: String) -> float:
	var weeks: Dictionary = beers.get(beer, {}).get("weeks", {})
	var w := _week()
	var tot := 0.0
	for k in weeks:
		if int(k) > w - SPEED_WEEKS:
			tot += float(weeks[k])
	return tot / float(SPEED_WEEKS)

func lifetime_bbl(beer: String) -> float:
	var tot := 0.0
	for k in beers.get(beer, {}).get("places", {}):
		tot += float(beers[beer]["places"][k])
	return tot

## [name, bbl] of where this beer has sold the most ("" when it hasn't sold).
func best_place(beer: String) -> Array:
	return _top(beers.get(beer, {}).get("places", {}))

func best_borough(beer: String) -> Array:
	return _top(beers.get(beer, {}).get("boroughs", {}))

static func _top(d: Dictionary) -> Array:
	var best := ""
	var v := -1.0
	for k in d:
		if float(d[k]) > v:
			v = float(d[k])
			best = str(k)
	return [best, maxf(v, 0.0)]

# ── Save / Load ──────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "beers": beers.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	beers = (data.get("beers", {}) as Dictionary).duplicate(true)
	new_wins = []
	# JSON turns week keys into strings — back to ints
	for b in beers:
		var w: Dictionary = beers[b].get("weeks", {})
		var fixed := {}
		for k in w:
			fixed[int(k)] = float(w[k])
		beers[b]["weeks"] = fixed
