# cup_tracker.gd — Autoload singleton ("CupTracker").
#
# CUPs are the prestige award shows (see CupsFestsDatabase), distinct from FESTs:
#   • You may ENTER UP TO 6 beers in a CUP (a FEST takes a single entry).
#   • Some CUPs are style-restricted (Midnight Malt = dark only; Wood & Barrel-Aged =
#     barrel-aged only); open CUPs take any beer you've brewed.
#   • Each entry is judged on its beer quality and can earn BRONZE / SILVER / GOLD.
#   • A medal raises the brewery's REPUTATION and the beer's FLAGSHIP score
#     (prestige) — and pulls in drinkers who love that family ("people come for the
#     beer that won"). Winning gives no cash; the payoff is fame.
#   • GRAND WINNER goes to the brewery with the highest COMBINED score across all
#     its entries — so entering only one or two good beers, even great ones, can't
#     out-total a full slate of six. The Grand Winner's reputation jumps hard.
#
# Entries are chosen ahead of time on the brewer's computer; CUPs resolve on their
# day (the 28th) via process_day() from the end-of-day flow.
extends Node

const MAX_ENTRIES := 6

# Medal quality thresholds.
const GOLD := 90.0
const SILVER := 80.0
const BRONZE := 70.0

# Grand Winner needs this combined score across entries (≈ six strong beers).
const GRAND_THRESHOLD := 450.0

# Reward magnitudes.
const MEDAL_REP   := { "Gold": 4.0, "Silver": 2.5, "Bronze": 1.0 }
const MEDAL_FAM   := { "Gold": 10.0, "Silver": 6.0, "Bronze": 3.0 }
const MEDAL_PREST := { "Gold": 20.0, "Silver": 12.0, "Bronze": 6.0 }
const GRAND_REP   := 8.0
const GRAND_FAM   := 5.0

# ── State (persisted) ─────────────────────────────────────────────────────────
## CUP keys already judged (so a day isn't double-resolved): { "year:CupName": true }.
var resolved: Dictionary = {}
## Morning picker entries (cross-area). Used when the player entered from the Cup prompt.
var morning_entries: Array = []

# ── Reading the physical entry zone ───────────────────────────────────────────

## Whether `style` may be entered into `cup` given its restriction.
func style_allowed(cup, style: String) -> bool:
	match str(cup.restriction):
		"barrel_aged": return "barrel" in style.to_lower()
		"dark":        return _family_of(style) == "dark"
		_:             return true   # open CUP

## Entries for `cup`, read from the Competition Entry zone in cold storage: the
## full kegs / cases the player placed there that pass the restriction. Deduped
## by brand, best quality first, capped at MAX_ENTRIES. [{brand, style, quality}].
func zone_entries(cup) -> Array:
	var raw: Array = []
	var fm = get_node_or_null("/root/FestMorning")
	if fm and fm.has_method("entries_for_today") and not fm.entries_for_today().is_empty():
		raw = fm.entries_for_today()
	elif not morning_entries.is_empty():
		raw = morning_entries.duplicate(true)
	else:
		var zone = get_tree().get_first_node_in_group("competition_entry_zone")
		if zone == null or not zone.has_method("get_entries"):
			return []
		raw = zone.get_entries()
	raw.sort_custom(func(a, b): return float(a["quality"]) > float(b["quality"]))
	var seen := {}
	var out: Array = []
	for e in raw:
		var brand := str(e.get("brand", ""))
		var style := str(e.get("style", ""))
		if brand == "" or seen.has(brand) or not style_allowed(cup, style):
			continue
		seen[brand] = true
		out.append({ "brand": brand, "style": style, "quality": float(e.get("quality", 0.0)) })
		if out.size() >= MAX_ENTRIES:
			break
	return out

# ── Resolution (called once per night from end_day_hud) ───────────────────────

## If a CUP lands today and has entries, judge it. Returns a result dict for the
## report ({} if nothing happened today).
func process_day() -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return {}
	var month := int(tm.month) if tm.get("month") != null else 0
	var day := int(tm.day) if tm.get("day") != null else 0
	var year := int(tm.year) if tm.get("year") != null else 1
	var cup = CupsFestsDatabase.cup_on(month, day)
	if cup == null:
		return {}
	var key := CupsFestsDatabase.cup_key(cup.event_name, year)
	if resolved.has(key):
		return {}
	var ent := zone_entries(cup)
	if ent.is_empty():
		return {}   # nothing placed in the entry zone — no result
	resolved[key] = true
	return _judge(cup, year, ent)

func _judge(cup, year: int, ent: Array) -> Dictionary:
	var notes: Array = []
	var medals: Array = []
	var combined := 0.0
	var fams_entered := {}

	for e in ent:
		var brand := str(e.get("brand", ""))
		var style := str(e.get("style", ""))
		# The placed keg/case carries its own quality; fall back to the brew log.
		var score := float(e.get("quality", 0.0))
		if score <= 0.0:
			score = _best_quality(brand, style)
		# BrandMastery MEDAL CHANCES: medals are threshold-based, not a dice
		# roll — "better odds" becomes a small quality nudge when judged.
		score += _medal_chance_bonus()
		combined += score
		fams_entered[_family_of(style)] = true
		var medal := _medal_for(score)
		medals.append({ "brand": brand, "style": style, "score": score, "medal": medal })
		var bstats = get_node_or_null("/root/BeerStats")
		if bstats:
			bstats.note_award(brand, str(cup.event_name), score, medal)
		if medal != "":
			_award_medal(brand, style, medal, notes)

	# Grand Winner — highest COMBINED total beats the field. Few entries can't reach it.
	var grand := combined >= GRAND_THRESHOLD
	if grand:
		_award_grand(cup, fams_entered.keys(), notes)

	return {
		"cup":      cup.event_name,
		"medals":   medals,
		"combined": combined,
		"grand":    grand,
		"notes":    notes,
	}

func _award_medal(brand: String, style: String, medal: String, notes: Array) -> void:
	var fam := _family_of(style)
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep:
		if brep.has_method("boost"):
			brep.boost(float(MEDAL_REP.get(medal, 0.0)))
		if brep.has_method("boost_family"):
			brep.boost_family(fam, float(MEDAL_FAM.get(medal, 0.0)))
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.has_method("add_prestige"):
		ft.add_prestige(brand, style, float(MEDAL_PREST.get(medal, 0.0)), notes)
	notes.append("%s %s medal — %s." % [_medal_icon(medal), medal, brand])

func _award_grand(cup, families: Array, notes: Array) -> void:
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep:
		if brep.has_method("boost"):
			brep.boost(GRAND_REP)
		if brep.has_method("boost_family"):
			for fam in families:
				brep.boost_family(str(fam), GRAND_FAM)
	notes.append("🏆🏆 GRAND WINNER of %s! Your name is on everyone's lips — reputation soars." % cup.event_name)

# ── Helpers ───────────────────────────────────────────────────────────────────

func _best_quality(brand: String, style: String) -> float:
	var bl = get_node_or_null("/root/BrewLog")
	var best := 0.0
	if bl:
		for b in bl.all_brews:
			if str(b.get("beer_name", "")) == brand and str(b.get("style", "")) == style:
				best = maxf(best, float(b.get("beer_quality", 0.0)))
	return best

## BrandMastery MEDAL CHANCES: a few quality points at judging time, scaled off
## the highest unlocked tier's percent (5/10/15/20% -> +1.5/+3/+4.5/+6).
func _medal_chance_bonus() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BrandMastery", "MEDAL CHANCES", "percent", SkillTreeProgress.unlocked)
	return pct * 0.3

func _medal_for(score: float) -> String:
	if score >= GOLD:   return "Gold"
	if score >= SILVER: return "Silver"
	if score >= BRONZE: return "Bronze"
	return ""

func _medal_icon(medal: String) -> String:
	match medal:
		"Gold":   return "🥇"
		"Silver": return "🥈"
		"Bronze": return "🥉"
		_:        return "•"

func _family_of(style: String) -> String:
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.has_method("family_of_style"):
		return ft.family_of_style(style)
	return StyleSimilarity.family_of(style)

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "resolved": resolved.duplicate(), "morning_entries": morning_entries.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	resolved = data.get("resolved", {})
	morning_entries = data.get("morning_entries", [])
