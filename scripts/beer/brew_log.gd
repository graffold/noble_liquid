# brew_log.gd — Autoload singleton. Add to Project > Autoload as "BrewLog"
# ─────────────────────────────────────────────────────────────────────────────
# Central registry for ALL brews the player has ever done.
#
# Responsibilities:
#   1. Assigns sequential Brew IDs (1, 2, 3…)
#   2. Stores every batch (in-progress AND completed) as a Dictionary
#   3. Provides data for the Computer → Brew Log tab
#   4. Persists via SaveSystem
#
# Brew Log columns:
#   Date | Brew ID | Beer Name | Status | True to Brand | ABV | IBUs | BBLs Packaged | Revenue
# ─────────────────────────────────────────────────────────────────────────────
extends Node

signal brew_registered(batch: Dictionary)
signal brew_updated(batch: Dictionary)
signal brew_completed(batch: Dictionary)

# Every brew ever made. Each entry is a Dictionary (see register_brew for keys).
var all_brews: Array = []

# Next Brew ID to assign. Starts at 1.
var _next_brew_id: int = 1


# ─── Public API ──────────────────────────────────────────────────────────────

## Register a new brew. Called when wort is knocked out to the fermenter.
## Returns the new batch Dictionary with a unique Brew ID assigned.
func register_brew(recipe_data: Dictionary) -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	var date_str: String = ""
	if tm and tm.has_method("formatted_date"):
		date_str = tm.formatted_date()

	var batch: Dictionary = {
		"brew_id":           _next_brew_id,
		"beer_name":         recipe_data.get("name", "Unnamed"),
		"style":             recipe_data.get("style", "Unknown"),
		"brew_date":         date_str,
		# Integer game-day number — used for time-window queries (e.g. last 6 months = 180 days)
		"brew_day":          _current_game_day(),

		# Volume
		"original_bbl":      recipe_data.get("bbl", 5.0),
		"current_bbl":       recipe_data.get("bbl", 5.0),
		"packaged_bbl":      0.0,

		# Beer stats — parse from recipe keys (brewhouse_manager adds "abv"/"ibu"/"srm"
		# as floats, but fallback to raw recipe keys just in case)
		"target_abv":        _parse_abv(recipe_data),
		"current_abv":       0.0,   # Starts at 0, rises during fermentation
		"ibus":              _parse_ibu(recipe_data),
		"srm":               _parse_srm(recipe_data),

		# Scores
		"true_to_brand":     recipe_data.get("true_to_brand", 0.0),
		"true_to_style":     0.0,
		"beer_quality":      0.0,

		# Status
		"status":            "Fermenting",
		"current_vessel":    "",
		"fermentation_phase": "Filling",

		# Revenue
		"total_revenue":     0.0,

		# Fermentation tracking
		"fermentation_day":  0,
		"fermentation_hour": 0,
		"total_ferment_days": recipe_data.get("ferment_days_total", 14),
		"days_to_final_abv": recipe_data.get("days_to_final_abv", 7),
		"is_lager":          recipe_data.get("is_lager", false),
		"brand_brews":       BrandKnowledge.count(all_brews, str(recipe_data.get("name", "Unnamed"))) + 1,

		# FMT ID for cross-reference
		"fmt_id":            recipe_data.get("fmt_id", -1),

		# What went in — FlagshipTracker compares this across batches of a flagship
		# to catch recipe changes (regulars notice a different beer).
		"ingredients":       ingredient_signature(recipe_data),

		# Tank Reads — player-collected data points for fermentation curve
		# Each entry: { game_hour_stamp, game_day, hour, date_string,
		#               fermentation_hour, abv, gravity, temp_f, phase }
		"tank_reads":        [],
	}

	_next_brew_id += 1
	all_brews.append(batch)
	brew_registered.emit(batch)

	print("[BrewLog] Brew #%d registered: %s (%s)" % [
		batch["brew_id"], batch["beer_name"], batch["style"]])
	return batch


## Compact ingredient fingerprint of a recipe (easy + advanced recipes share these keys):
## { base_malt, specialty: [names], bitter: [hops], flavor: [hops], dry: [hops], yeast }.
## Kettle hops at ≥30 min are BITTERING (barely tasted); later adds are FLAVOR/aroma.
const BITTER_MIN_BOIL := 30

static func ingredient_signature(recipe_data: Dictionary) -> Dictionary:
	var specialty: Array = []
	for m in recipe_data.get("specialty_malts", []):
		var n := str(m.get("name", "")) if m is Dictionary else str(m)
		if n != "" and not specialty.has(n):
			specialty.append(n)
	var bitter: Array = []
	var flavor: Array = []
	for add in recipe_data.get("hop_additions", []):
		if not add is Dictionary:
			continue
		var into: Array = bitter if int(add.get("boil_min", 60)) >= BITTER_MIN_BOIL else flavor
		for r in add.get("rows", []):
			var h := str(r.get("hop", "")) if r is Dictionary else ""
			if h != "" and not into.has(h):
				into.append(h)
	var dry: Array = []
	for d in recipe_data.get("dry_hops", []):
		var h := str(d.get("hop", "")) if d is Dictionary else ""
		if h != "" and not dry.has(h):
			dry.append(h)
	specialty.sort(); bitter.sort(); flavor.sort(); dry.sort()
	return {
		"base_malt": str(recipe_data.get("base_malt", "")),
		"specialty": specialty,
		"bitter":    bitter,
		"flavor":    flavor,
		"dry":       dry,
		"yeast":     str(recipe_data.get("yeast_name", recipe_data.get("yeast", ""))),
	}

## Update a batch in the log (called after major state changes).
## Merges the incoming fields into the stored entry (matched by brew_id) so the
## brew log always reflects the latest data — including dry-hop additions — even
## after a save/load cycle, when the caller's dict is no longer the same object
## as the one stored in all_brews.
func update_batch(batch: Dictionary) -> void:
	var brew_id: int = batch.get("brew_id", -1)
	if brew_id >= 0:
		for i in range(all_brews.size()):
			if all_brews[i].get("brew_id", -1) == brew_id:
				for k in batch.keys():
					all_brews[i][k] = batch[k]
				brew_updated.emit(all_brews[i])
				return
	# Unknown / unregistered batch — just notify listeners.
	brew_updated.emit(batch)


## Mark a batch as packaged.
func mark_packaged(brew_id: int, packaged_bbl: float) -> void:
	var batch = get_batch(brew_id)
	if batch.is_empty():
		return
	batch["packaged_bbl"] = packaged_bbl
	batch["status"] = "Packaged"
	brew_completed.emit(batch)
	print("[BrewLog] Brew #%d packaged: %.2f BBL" % [brew_id, packaged_bbl])


## Add revenue to a batch (called when pints/kegs sell).
func add_revenue(brew_id: int, amount: float) -> void:
	var batch = get_batch(brew_id)
	if batch.is_empty():
		return
	batch["total_revenue"] = batch.get("total_revenue", 0.0) + amount
	brew_updated.emit(batch)


## Record the final quality score on a batch.
## Call this from BeerQualityCalculator after scoring a finished brew.
## Also updates "grade" and "true_to_style" for the Brew Log display.
func mark_quality_score(brew_id: int, quality_result) -> void:
	var batch = get_batch(brew_id)
	if batch.is_empty():
		return
	var total: float = quality_result.total_score if quality_result.get("total_score") != null \
		else float(quality_result)   # accept raw float too
	batch["beer_quality"]  = total
	batch["true_to_style"] = quality_result.style_match_score \
		if quality_result.get("style_match_score") != null else 0.0
	batch["grade"]         = quality_result.grade \
		if quality_result.get("grade") != null else _grade_label(total)
	brew_updated.emit(batch)
	print("[BrewLog] Brew #%d quality scored: %.1f (%s)" % [brew_id, total, batch.get("grade", "?")])


## The first taste out of the bright tank: { score, srm } + what the salts did (BrewSalts.check).
## A brew split over two tanks keeps the first.
func note_first_taste(brew_id: int, score: float, srm: float, salts: Dictionary) -> void:
	var batch = get_batch(brew_id)
	if batch.is_empty() or batch.has("first_taste"):
		return
	batch["first_taste"] = salts.merged({"score": score, "srm": srm})
	brew_updated.emit(batch)


## Every brew of the same beer that has been tasted, newest first.
func tasted_brews(beer_name: String) -> Array:
	var out: Array = all_brews.filter(func(b): return b.has("first_taste") \
			and BrandKnowledge.base_name(str(b.get("beer_name", ""))) == BrandKnowledge.base_name(beer_name))
	out.reverse()
	return out


## Returns quality scores (0–100 floats) for every completed batch brewed
## within the last `months` game-months (1 month = 30 game days).
## Used by CustomerSpawner to calculate brewery reputation.
func get_recent_quality_scores_by_months(months: int) -> Array:
	var cutoff_day: int = _current_game_day() - (months * 30)
	var out: Array = []
	for b in all_brews:
		# Skip batches that have no quality score yet (still fermenting)
		var q: float = b.get("beer_quality", 0.0)
		if q <= 0.0:
			continue
		# Only include batches brewed within the time window
		var brew_day: int = b.get("brew_day", 0)
		if brew_day >= cutoff_day:
			out.append(q)
	return out


# ─── Private helpers ─────────────────────────────────────────────────────────

func _current_game_day() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("total_day_count"):
		return tm.total_day_count()
	return 0

static func _grade_label(score: float) -> String:
	if score >= 90: return "World Class"
	if score >= 80: return "Excellent"
	if score >= 70: return "Very Good"
	if score >= 60: return "Good"
	if score >= 50: return "Acceptable"
	if score >= 40: return "Below Standard"
	return "Poor"


# ─── Recipe Parsing Helpers ──────────────────────────────────────────────────
# These handle the fact that recipe dicts may have pre-parsed float keys OR
# raw string keys from recipe_creation.gd.

static func _parse_abv(data: Dictionary) -> float:
	if data.has("abv"):
		return float(data.get("abv", 0.0))
	var s: String = str(data.get("est_abv", "0")).replace("%", "").strip_edges()
	return s.to_float()

static func _parse_ibu(data: Dictionary) -> float:
	if data.has("ibu"):
		return float(data.get("ibu", 0.0))
	return float(data.get("target_ibu", 0))

static func _parse_srm(data: Dictionary) -> float:
	if data.has("srm"):
		return float(data.get("srm", 0.0))
	return str(data.get("est_srm", "0")).to_float()


# ─── ABV Fermentation Curve ──────────────────────────────────────────────────

## Tick one day of fermentation on a batch. Uses exponential curve:
## fast initial activity, tapers off. Hits ~98% of target ABV by
## days_to_final_abv (before Yeast Harvest).
##
## Formula: current_abv = target_abv * (1 - e^(-k * day))
##   k = 3.912 / days_to_final_abv
##
## Ale (days_to_final_abv = 7):
##   Day 1: ~33% | Day 3: ~70% | Day 5: ~87% | Day 7: ~98%
##
## Lager (days_to_final_abv = 14):
##   Day 1: ~17% | Day 3: ~44% | Day 7: ~75% | Day 14: ~98%
static func tick_abv(batch: Dictionary) -> void:
	batch["fermentation_day"] = batch.get("fermentation_day", 0) + 1

	var target: float = batch.get("target_abv", 0.0)
	var days_to_final: int = batch.get("days_to_final_abv", 7)
	if target <= 0.0 or days_to_final <= 0:
		return

	var k: float = 3.912 / float(days_to_final)
	var ferm_day: int = batch.get("fermentation_day", 1)
	var progress: float = 1.0 - exp(-k * ferm_day)
	batch["current_abv"] = min(target * progress, target)


# ─── Tank Reads ──────────────────────────────────────────────────────────────

## Get all tank reads the player has collected for a given brew.
## Returns an Array of read Dictionaries (may be empty if player never checked).
func get_tank_reads(brew_id: int) -> Array:
	var batch = get_batch(brew_id)
	if batch.is_empty():
		return []
	return batch.get("tank_reads", [])

## Get the number of tank reads collected for a brew.
func get_read_count(brew_id: int) -> int:
	return get_tank_reads(brew_id).size()


# ─── Queries ─────────────────────────────────────────────────────────────────

func get_batch(brew_id: int) -> Dictionary:
	for b in all_brews:
		if b.get("brew_id", -1) == brew_id:
			return b
	return {}

func get_fermenting() -> Array:
	var result: Array = []
	for b in all_brews:
		if b.get("status", "") == "Fermenting":
			result.append(b)
	return result

func get_completed() -> Array:
	var result: Array = []
	for b in all_brews:
		var s = b.get("status", "")
		if s in ["Packaged", "On Tap", "Sold Out"]:
			result.append(b)
	return result

func get_total_revenue() -> float:
	var total: float = 0.0
	for b in all_brews:
		total += b.get("total_revenue", 0.0)
	return total


# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"brews": all_brews.duplicate(true),
		"next_id": _next_brew_id,
	}

func load_save_data(data: Dictionary) -> void:
	all_brews = data.get("brews", [])
	_next_brew_id = int(data.get("next_id", 1))
	print("[BrewLog] Loaded %d brews. Next ID: %d" % [all_brews.size(), _next_brew_id])
