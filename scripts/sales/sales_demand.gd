# sales_demand.gd — Autoload singleton ("SalesDemand").
#
# The demand engine underneath every sales channel (taproom, bars, distributor).
# Spec: LB_Sales_Demand_Spec.md (project root, one folder up from the Godot project).
#
# Core rule: "Everyone buys once. Quality earns the reorder." The first sale comes
# from style / price / pitch; every sale after that comes from quality. Bad beer is
# never blocked — it just doesn't get bought again.
#
# This file (build step 1) owns:
#   • style_pull(borough, style)  — what the town wants to drink (§2a–2c)
#   • quality_mult(channel, q)    — same beer, different channel sensitivity (§3)
#   • demand(...)                 — the shared multiplier + WHY it moved (§1)
#   • p_second_pint(sat)          — the taproom "reorder" (§3a)
#   • the pour ledger             — every pint poured, per borough × style, rolled up
#                                   into a weekly sales report (§8) and a lifetime
#                                   BBL POURED tally (feeds flagship habit + style
#                                   conversion in later steps — both are measured in
#                                   barrels poured, not time).
#
# Boroughs use SocialMediaState's ids ("the_heights", …) so both systems agree.
extends Node

signal week_closed(report: Dictionary)

const OZ_PER_BBL: float = 3968.0   # 31 gal × 128 oz

const BOROUGHS := ["maple_meadows", "the_heights", "clonewood", "vista_point", "crystal_oasis"]

## Each borough's signature family (mirrors SocialMediaState.BOROUGH_INFO).
const BOROUGH_FAMILY := {
	"maple_meadows": "farmhouse",
	"the_heights":   "hoppy",
	"clonewood":     "crisp",
	"vista_point":   "strong",
	"crystal_oasis": "sour",
}

const CHANNELS := ["taproom", "bars", "distributor"]

# ── §2a/2b  Borough taste ─────────────────────────────────────────────────────
# Comes from the AUTHORED per-borough popularity in BeerStyleDatabase (1–10 per
# style per borough) → pull points ×10. Beers carry those display names
# ("American IPA"), so that's the real source. The family tables below are only
# a fallback for a style the database doesn't know.
const POP_TO_PULL: float = 10.0
const FAMILY_BASE_PULL := {
	"hoppy": 65, "crisp": 60, "dark": 45, "strong": 30, "farmhouse": 35, "sour": 35,
}
const BOROUGH_TASTE := [1.30, 1.00, 0.85, 0.70]   # fallback: family distance 0..3

# ── §2c  Season points, by family (TimeManager.Season: WINTER, SPRING, SUMMER, FALL)
const SEASON_POINTS := {
	0: { "dark": 12, "strong": 12, "crisp": -8, "sour": -5 },
	1: { "hoppy": 5, "farmhouse": 5 },
	2: { "crisp": 10, "sour": 8, "dark": -10, "strong": -10 },
	3: { "farmhouse": 6, "dark": 5 },
}

const PULL_MIN: float = 5.0
const PULL_MAX: float = 100.0

# ── §3  Quality curves per channel: [mult at/below lo, mult at/above hi, lo, hi]
# A solid 83 sells nearly as well as a 95: chasing the last points wins FESTs, not sales.
const QUALITY_CURVE := {
	"taproom":     [0.20, 1.30, 40.0, 88.0],   # steep, instant
	"bars":        [0.40, 1.20, 35.0, 88.0],   # one-cycle lag (applied by the bar step)
	"distributor": [0.85, 1.10, 30.0, 88.0],   # nearly flat now — chargebacks come later
}

# ── Freshness: days a packaged beer stays at full appeal, by family ──────────
const FRESH_DAYS := {
	"hoppy": 45.0, "crisp": 60.0, "dark": 120.0, "strong": 365.0, "farmhouse": 90.0, "sour": 365.0,
}
const FRESH_FLOOR: float = 0.5     # oldest beer still sells at half

# ── Brand: family reputation 0..100 → 0.8..1.6 ───────────────────────────────
const BRAND_MIN: float = 0.8
const BRAND_SPAN: float = 0.8

# ── §3a  Taproom 2nd pint ─────────────────────────────────────────────────────
const SECOND_PINT_BASE:  float = 0.15
const SECOND_PINT_SLOPE: float = 0.0065
const SECOND_PINT_MIN:   float = 0.10
const SECOND_PINT_MAX:   float = 0.80

const REPORT_TOP_FACTORS: int = 3
const WEEK_CLOSE_WEEKDAY: int = 6   # Sunday night closes the sell cycle

# ── Persistent state ──────────────────────────────────────────────────────────
## This week's pours: style -> { oz, pints, q_sum, sat_sum, brands{}, boroughs{id: oz}, channels{ch: oz} }
var week_ledger: Dictionary = {}
## Lifetime barrels poured: borough -> { style -> bbl }
var bbl_poured: Dictionary = {}
## The last closed week's report (for any UI that wants it after the night it closed).
var last_week_report: Dictionary = {}
var weeks_closed: int = 0

# ── §2  Style pull ────────────────────────────────────────────────────────────

## What the town wants to drink: 0.05..1.0 for `style` in `borough`.
## (Trends, player conversion and rival saturation join this sum in later steps.)
func style_pull(borough: String, style: String) -> float:
	return pull_points(borough, style) / 100.0

## Pull in points (5..100), with the parts that made it — for the report / meters.
##   base   = the style's town-wide average pull
##   taste  = this borough vs that average (×; >1 = they like it more than most)
##   season = seasonal ± points
func pull_breakdown(borough: String, style: String) -> Dictionary:
	var fam := family_of(style)
	var base: float
	var here: float
	var s = BeerStyleDatabase.get_style(style)
	if s != null:
		base = float(s.overall_popularity()) * POP_TO_PULL
		here = float(s.popularity_for_borough(BOROUGHS.find(borough))) * POP_TO_PULL
	else:
		base = float(FAMILY_BASE_PULL.get(fam, 40))
		here = base * borough_taste(borough, fam)
	var season := season_points(fam)
	var total := clampf(here + season, PULL_MIN, PULL_MAX)
	return { "base": base, "taste": here / maxf(base, 1.0), "season": season, "total": total, "family": fam }

func pull_points(borough: String, style: String) -> float:
	return float(pull_breakdown(borough, style)["total"])

## Family for a beer's display-name style (FlagshipTracker owns that mapping),
## falling back to StyleSimilarity's short keys.
func family_of(style: String) -> String:
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.has_method("family_of_style"):
		return str(ft.family_of_style(style))
	return StyleSimilarity.family_of(style)

func borough_taste(borough: String, family: String) -> float:
	var sig: String = BOROUGH_FAMILY.get(borough, "")
	if sig == "" or family == "":
		return 1.0
	# DIST is keyed by FAMILY (family_distance() takes styles, so read it directly).
	var dist: int = 0 if sig == family else int(StyleSimilarity.DIST.get(sig, {}).get(family, 3))
	return BOROUGH_TASTE[clampi(dist, 0, BOROUGH_TASTE.size() - 1)]

func season_points(family: String) -> float:
	var tm = get_node_or_null("/root/TimeManager")
	var season: int = int(tm.current_season) if tm else 1
	return float(SEASON_POINTS.get(season, {}).get(family, 0))

# ── §3  Quality / freshness / brand ──────────────────────────────────────────

func quality_mult(channel: String, quality: float) -> float:
	var c: Array = QUALITY_CURVE.get(channel, QUALITY_CURVE["taproom"])
	return lerpf(float(c[0]), float(c[1]), smoothstep(float(c[2]), float(c[3]), quality))

func freshness_mult(family: String, keg_days: float) -> float:
	var fresh: float = float(FRESH_DAYS.get(family, 60.0))
	if keg_days <= fresh:
		return 1.0
	# Past its window: fades to the floor over another full window.
	return lerpf(1.0, FRESH_FLOOR, clampf((keg_days - fresh) / fresh, 0.0, 1.0))

func brand_mult(family: String) -> float:
	var brep = get_node_or_null("/root/BreweryReputation")
	var rep: float = float(brep.family_score(family)) if brep and brep.has_method("family_score") else 20.0
	return BRAND_MIN + BRAND_SPAN * clampf(rep / 100.0, 0.0, 1.0)

# ── §1  The shared demand multiplier ─────────────────────────────────────────

## demand = style_pull × quality × freshness × brand × rotation  (appeal and
## price_fit join in later steps; they default to 1.0 here). `rotation` is
## FlagshipTracker's flagship HABIT, or novelty for a rotating beer (§4).
## `account` is "novelty" (craft bars) / "consistency" (dives) / "" (taproom).
## Returns { mult, pull, factors: [{label, pct}] } — `factors` are each term's
## % effect vs neutral, largest first, so a report can say WHY.
func demand(borough: String, style: String, quality: float, channel: String = "taproom",
		keg_days: float = 0.0, brand: String = "", account: String = "") -> Dictionary:
	var pb := pull_breakdown(borough, style)
	var fam: String = pb["family"]
	var pull: float = float(pb["total"]) / 100.0
	var q_m := quality_mult(channel, quality)
	var f_m := freshness_mult(fam, keg_days)
	var b_m := brand_mult(fam)
	var rot: Dictionary = { "mult": 1.0, "label": "" }
	var ft = get_node_or_null("/root/FlagshipTracker")
	if brand != "" and ft and ft.has_method("rotation_mult"):
		rot = ft.rotation_mult(brand, style, channel, account, weeks_closed)
	var r_m: float = float(rot["mult"])

	var factors: Array = []
	if str(rot["label"]) != "":
		_add_factor(factors, str(rot["label"]), r_m - 1.0)
	_add_factor(factors, _taste_label(borough, style, float(pb["taste"])), float(pb["taste"]) - 1.0)
	if float(pb["season"]) != 0.0:
		_add_factor(factors, "%s is %s this season" % [_pretty(style),
			"in" if float(pb["season"]) > 0.0 else "out"], float(pb["season"]) / maxf(float(pb["base"]), 1.0))
	_add_factor(factors, "quality %d" % int(round(quality)), q_m - 1.0)
	if f_m < 1.0:
		_add_factor(factors, "beer is getting old", f_m - 1.0)
	_add_factor(factors, "your %s reputation" % _family_name(fam), b_m - 1.0)
	factors.sort_custom(func(a, b): return absf(float(a["pct"])) > absf(float(b["pct"])))

	return { "mult": pull * q_m * f_m * b_m * r_m, "pull": pull, "factors": factors }

func _add_factor(factors: Array, label: String, frac: float) -> void:
	if absf(frac) < 0.02:
		return
	factors.append({ "label": label, "pct": frac * 100.0 })

func _taste_label(borough: String, style: String, taste: float) -> String:
	var name := borough_display(borough)
	if taste > 1.0:
		return "%s loves %s" % [name, _pretty(style)]
	return "not %s's kind of beer" % name

# ── §3a  The taproom reorder ─────────────────────────────────────────────────

## Chance a happy solo guest orders a second pint. sat 100 → 80%, 50 → 48%.
func p_second_pint(satisfaction: float) -> float:
	return clampf(SECOND_PINT_BASE + satisfaction * SECOND_PINT_SLOPE, SECOND_PINT_MIN, SECOND_PINT_MAX)

# ── Pour ledger ───────────────────────────────────────────────────────────────

## Log beer that actually reached a drinker. Only POURED beer counts toward the
## barrels that build flagships / convert styles — brewed-and-dumped never does.
func record_pour(borough: String, style: String, oz: float, quality: float,
		satisfaction: float = -1.0, channel: String = "taproom", brand: String = "") -> void:
	if style == "" or oz <= 0.0:
		return
	if not BOROUGHS.has(borough):
		borough = "maple_meadows"
	var e: Dictionary = week_ledger.get(style, {})
	if e.is_empty():
		e = { "oz": 0.0, "pints": 0, "q_sum": 0.0, "sat_sum": 0.0, "sat_n": 0,
			"brands": {}, "boroughs": {}, "channels": {} }
		week_ledger[style] = e
	e["oz"] = float(e["oz"]) + oz
	e["pints"] = int(e["pints"]) + 1
	e["q_sum"] = float(e["q_sum"]) + quality
	if satisfaction >= 0.0:
		e["sat_sum"] = float(e["sat_sum"]) + satisfaction
		e["sat_n"] = int(e["sat_n"]) + 1
	if brand != "":
		e["brands"][brand] = true
	e["boroughs"][borough] = float(e["boroughs"].get(borough, 0.0)) + oz
	e["channels"][channel] = float(e["channels"].get(channel, 0.0)) + oz

	var per: Dictionary = bbl_poured.get(borough, {})
	per[style] = float(per.get(style, 0.0)) + oz / OZ_PER_BBL
	bbl_poured[borough] = per

	# Flagship habit is earned per barrel poured on-spec (FlagshipTracker decides).
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.has_method("on_pour"):
		ft.on_pour(brand, style, oz / OZ_PER_BBL, quality, weeks_closed)

func lifetime_bbl(style: String, borough: String = "") -> float:
	if borough != "":
		return float(bbl_poured.get(borough, {}).get(style, 0.0))
	var total := 0.0
	for b in bbl_poured:
		total += float(bbl_poured[b].get(style, 0.0))
	return total

# ── Nightly hook / §8 weekly report ──────────────────────────────────────────

## Called from the end-of-day flow. Closes the sell cycle on Sunday night and
## returns { "week": report }; other nights returns {}.
func process_day() -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null or int(tm.day_of_week()) != WEEK_CLOSE_WEEKDAY:
		return {}
	var report := build_week_report()
	last_week_report = report
	weeks_closed += 1
	week_ledger.clear()
	week_closed.emit(report)
	return { "week": report }

## The weekly sales report: one row per style poured, biggest first, each with
## its top reasons (§8). Also usable mid-week as a "so far" preview.
func build_week_report() -> Dictionary:
	var rows: Array = []
	var total_oz := 0.0
	for style in week_ledger:
		var e: Dictionary = week_ledger[style]
		var pints: int = int(e["pints"])
		if pints <= 0:
			continue
		var avg_q: float = float(e["q_sum"]) / pints
		var avg_sat: float = float(e["sat_sum"]) / int(e["sat_n"]) if int(e["sat_n"]) > 0 else -1.0
		var top_b := _top_key(e["boroughs"])
		var d := demand(top_b, style, avg_q, _top_key(e["channels"]), 0.0, _top_key(e["brands"]))
		var factors: Array = d["factors"]
		total_oz += float(e["oz"])
		rows.append({
			"style":        style,
			"name":         _pretty(style),
			"brands":       e["brands"].keys(),
			"pints":        pints,
			"bbl":          float(e["oz"]) / OZ_PER_BBL,
			"avg_quality":  avg_q,
			"avg_sat":      avg_sat,
			"top_borough":  borough_display(top_b),
			"pull":         float(d["pull"]),
			"demand":       float(d["mult"]),
			"factors":      factors.slice(0, REPORT_TOP_FACTORS),
			"lifetime_bbl": lifetime_bbl(style),
		})
	rows.sort_custom(func(a, b): return float(a["bbl"]) > float(b["bbl"]))
	return { "week": weeks_closed + 1, "rows": rows, "total_bbl": total_oz / OZ_PER_BBL }

func _top_key(d: Dictionary) -> String:
	var best := ""
	var best_v := -1.0
	for k in d:
		if float(d[k]) > best_v:
			best_v = float(d[k])
			best = str(k)
	return best

# ── Helpers ───────────────────────────────────────────────────────────────────

func borough_display(id: String) -> String:
	return id.capitalize() if id != "" else "Town"

## Display names ("American IPA") pass through; short keys ("hazy_ipa") get prettied.
func _pretty(style: String) -> String:
	if style.contains(" ") or style != style.to_lower():
		return style
	return style.replace("_", " ").capitalize()

const FAMILY_NAME := {
	"hoppy": "hoppy", "crisp": "crisp & light", "dark": "dark & malty",
	"strong": "big & strong", "farmhouse": "farmhouse", "sour": "sour & funky",
}

func _family_name(family: String) -> String:
	return FAMILY_NAME.get(family, "beer")

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"week_ledger":      week_ledger.duplicate(true),
		"bbl_poured":       bbl_poured.duplicate(true),
		"last_week_report": last_week_report.duplicate(true),
		"weeks_closed":     weeks_closed,
	}

func load_save_data(data: Dictionary) -> void:
	week_ledger      = data.get("week_ledger", {}).duplicate(true)
	bbl_poured       = data.get("bbl_poured", {}).duplicate(true)
	last_week_report = data.get("last_week_report", {}).duplicate(true)
	weeks_closed     = int(data.get("weeks_closed", 0))
