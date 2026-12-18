# brewery_reputation.gd — Autoload singleton ("BreweryReputation").
#
# The brewery's PERSISTENT standing in the city — it lives in the save and trends
# over many days, unlike TaproomReputation (which is per-day, transient feedback).
#
# Two layers, per design:
#   • overall (0–100)      — the brewery's general reputation. Each night it drifts
#                            toward the day's HOLISTIC customer satisfaction (which
#                            already folds in beer quality, style match, pour, glass
#                            and freshness via ServeScore), lightly blended with the
#                            environmental Taproom Rating. Slow to build, slow to lose.
#   • family_rep{} (0–100) — one score per BEER FAMILY (hoppy / crisp / dark /
#                            strong / farmhouse / sour). A family climbs the days you
#                            serve it well and slowly decays when you don't. This is
#                            what the brewery becomes "known for" — and it pulls in
#                            more customers who love that family (see CustomerSpawner).
#
# The numbers themselves are produced by TaproomReputation from the day's serve log;
# this singleton just remembers and smooths them across days, and is the thing the
# spawner / UI read for "how is the brewery doing overall."
extends Node

# Families come from StyleSimilarity so every system agrees on the taxonomy.
const FAMILIES := ["hoppy", "crisp", "dark", "strong", "farmhouse", "sour"]

const FAMILY_DISPLAY := {
	"hoppy":     "Hoppy",
	"crisp":     "Crisp & Light",
	"dark":      "Dark & Malty",
	"strong":    "Big & Strong",
	"farmhouse": "Farmhouse",
	"sour":      "Sour & Funky",
}

# ── Drift / decay tunables ────────────────────────────────────────────────────
const START_OVERALL:      float = 30.0   # a brand-new, unknown brewery
const START_FAMILY:       float = 20.0
const OVERALL_DRIFT:      float = 0.25    # fraction of the gap closed per day
const FAMILY_DRIFT:       float = 0.30    # families move a touch faster
const FAMILY_DECAY:       float = 2.0     # points lost per day a family isn't served
const TAPROOM_BLEND:      float = 0.25    # how much the environment rating colors overall

# ── Persistent state ──────────────────────────────────────────────────────────
var overall: float = START_OVERALL
var family_rep: Dictionary = {}

func _ready() -> void:
	for f in FAMILIES:
		if not family_rep.has(f):
			family_rep[f] = START_FAMILY

# ── End-of-day application ────────────────────────────────────────────────────

## Fold one day's results into the persistent reputation. Returns a report dict
## describing what moved, for the end-of-day screen:
##   { overall, overall_delta, taproom_rating, avg_satisfaction,
##     families: { fam: {score, delta, served} }, known_for }
## `avg_satisfaction` and `family_scores` come from TaproomReputation; pass -1 /
## an empty dict when nothing was served so reputation simply holds (minus decay).
func apply_day(avg_satisfaction: float, taproom_rating: float, family_scores: Dictionary) -> Dictionary:
	var before_overall := overall

	# Overall only moves on a day that actually served customers.
	if avg_satisfaction >= 0.0:
		var target: float = clampf(
			avg_satisfaction * (1.0 - TAPROOM_BLEND) + taproom_rating * TAPROOM_BLEND,
			0.0, 100.0)
		overall = clampf(overall + (target - overall) * OVERALL_DRIFT, 0.0, 100.0)

	var fam_report: Dictionary = {}
	for f in FAMILIES:
		var cur: float = float(family_rep.get(f, START_FAMILY))
		var served := family_scores.has(f)
		var before := cur
		if served:
			var ft: float = clampf(float(family_scores[f]), 0.0, 100.0)
			cur = clampf(cur + (ft - cur) * FAMILY_DRIFT, 0.0, 100.0)
		else:
			cur = maxf(0.0, cur - FAMILY_DECAY)
		family_rep[f] = cur
		fam_report[f] = { "score": cur, "delta": cur - before, "served": served }

	return {
		"overall":         overall,
		"overall_delta":   overall - before_overall,
		"taproom_rating":  taproom_rating,
		"avg_satisfaction": avg_satisfaction,
		"families":        fam_report,
		"known_for":       known_for(),
		"tier":            tier_label(),
	}

# ── Queries (for spawner + UI) ────────────────────────────────────────────────

## Reputation tier label + band, mirroring the CustomerSpawner traffic bands.
func tier_label() -> String:
	if overall < 30.0:  return "Unknown"
	if overall < 50.0:  return "Word Getting Out"
	if overall < 70.0:  return "Local Favorite"
	if overall < 85.0:  return "Popular"
	return "Destination"

## The family the brewery is best known for, or "" if nothing stands out yet.
## Returns the family key (e.g. "hoppy"); use family_display() for UI.
func known_for() -> String:
	var best := ""
	var best_score := 0.0
	for f in FAMILIES:
		var s: float = float(family_rep.get(f, 0.0))
		if s > best_score:
			best_score = s
			best = f
	# Only claim a reputation once it's meaningfully above the starting floor.
	return best if best_score >= 45.0 else ""

func family_score(family: String) -> float:
	return float(family_rep.get(family, START_FAMILY))

## Discrete reputation bump (CUP medals / wins, etc.) — not the nightly drift.
func boost(amount: float) -> void:
	overall = clampf(overall + amount, 0.0, 100.0)

## Discrete per-family reputation bump (e.g. a CUP medal in that family makes more
## of those drinkers seek you out via CustomerSpawner's family weighting).
func boost_family(family: String, amount: float) -> void:
	if family == "" or family == "other":
		return
	family_rep[family] = clampf(float(family_rep.get(family, START_FAMILY)) + amount, 0.0, 100.0)

func family_display(family: String) -> String:
	return FAMILY_DISPLAY.get(family, family.capitalize())

## Traffic pull (≈0.8–1.4×) for customers who favor `family`. High family
## reputation = more of those drinkers seek you out. Used by CustomerSpawner.
func family_traffic_multiplier(family: String) -> float:
	var s: float = float(family_rep.get(family, START_FAMILY))
	return lerpf(0.8, 1.4, clampf(s / 100.0, 0.0, 1.0))

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "overall": overall, "family_rep": family_rep.duplicate() }

func load_save_data(data: Dictionary) -> void:
	overall = float(data.get("overall", START_OVERALL))
	var saved: Dictionary = data.get("family_rep", {})
	for f in FAMILIES:
		family_rep[f] = float(saved.get(f, START_FAMILY))
