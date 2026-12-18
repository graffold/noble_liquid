# flavor_knowledge.gd — Autoload singleton. Register as "FlavorKnowledge".
# ─────────────────────────────────────────────────────────────────────────────
# The player's growing understanding of FLAVOR. Two things grow as they brew:
#
#   1. KNOWN HARMONIES — pairs of notes the player has experienced working well
#      together (brewed in a coherent beer). This is the "learn what goes well"
#      layer — fuel for the brewer's notebook / recipe hints.
#
#   2. MASTERY BRIDGES — the payoff. Pairs that NORMALLY clash (sit far apart on
#      the flavor map) can be made to "work" once the player has mastered both
#      notes AND experimented with the pairing enough times. Unlocking a mastery
#      bridge lets that pair read as coherent in the appeal math — an expert can
#      pull off a roast-and-citrus beer that would muddle in a novice's hands.
#
# Mastery of a single note grows by brewing beers in which it's perceptible.
# ─────────────────────────────────────────────────────────────────────────────
extends Node

signal note_leveled(note_key: String, tier: int)
signal harmony_learned(note_a: String, note_b: String)
signal bridge_unlocked(note_a: String, note_b: String)

## Mastery tiers for a single note.
enum Tier { UNKNOWN, NOVICE, FAMILIAR, SKILLED, EXPERT, MASTER }

## Brews-with-note required to reach each tier.
const TIER_XP := {
	Tier.NOVICE: 1,
	Tier.FAMILIAR: 4,
	Tier.SKILLED: 10,
	Tier.EXPERT: 20,
	Tier.MASTER: 40,
}

## To unlock a clash-defying bridge: both notes must be at least this tier…
const BRIDGE_MIN_TIER := Tier.EXPERT
## …and the player must have brewed the two together at least this many times.
const BRIDGE_EXPERIMENTS := 5

var note_xp: Dictionary = {}          # note_key → int (brews containing it)
var pair_attempts: Dictionary = {}    # "a|b" → int (brews containing both)
var known_harmonies: Dictionary = {}  # "a|b" → true (experienced working well)
var mastery_bridges: Dictionary = {}  # "a|b" → true (unlocked clash-defiers)

# ── Tasting (taster-judging-system, 12-07) ──
## Notes the player has CONFIRMED against a reference — they can name these
## exactly from now on, at any palate rank.
var confirmed_notes: Dictionary = {}  # note_key → true
## How many tastings each note (or fault) was caught in — repeats teach less.
var tasted_counts: Dictionary = {}    # note_key → int
## Samples already tasted for XP: sample_id → day (one lesson per sample per day).
var tasted_samples: Dictionary = {}   # sample_id → int day

## Brews with a note that also teach its name (you know Citra went in).
const LIBRARY_FROM_BREWING := Tier.FAMILIAR

# ─── Recording experience ────────────────────────────────────────────────────

## Record a finished brew's flavor for learning purposes. Pass the TARGET
## profile (what the beer actually is) and whether it came out coherent
## (FlavorAppealCalculator result.coherence >= ~0.75). Call once per packaged batch.
func record_brew(profile: FlavorProfile, was_coherent: bool) -> void:
	if profile == null:
		return
	var keys: Array = profile.perceptible_keys()
	for k in keys:
		_add_note_xp(k)
	# Pairwise: track attempts, learn harmonies, check for bridge unlocks.
	for i in range(keys.size()):
		for j in range(i + 1, keys.size()):
			var pk := _pair_key(keys[i], keys[j])
			pair_attempts[pk] = int(pair_attempts.get(pk, 0)) + 1
			if was_coherent and not known_harmonies.has(pk):
				known_harmonies[pk] = true
				harmony_learned.emit(keys[i], keys[j])
			_try_unlock_bridge(keys[i], keys[j], pk)

func _add_note_xp(note_key: String) -> void:
	var old_tier := tier_of(note_key)
	note_xp[note_key] = int(note_xp.get(note_key, 0)) + 1
	var new_tier := tier_of(note_key)
	if new_tier > old_tier:
		note_leveled.emit(note_key, new_tier)

## A normally-clashing pair becomes a mastery bridge once both notes are mastered
## enough and the player has experimented with the combo enough times.
func _try_unlock_bridge(a: String, b: String, pk: String) -> void:
	if mastery_bridges.has(pk):
		return
	# Only pairs that DON'T already harmonize naturally are worth bridging.
	if FlavorDatabase.effective_distance(a, b) <= FlavorAppealCalculator.GOOD_GAP:
		return
	if tier_of(a) < BRIDGE_MIN_TIER or tier_of(b) < BRIDGE_MIN_TIER:
		return
	if int(pair_attempts.get(pk, 0)) < BRIDGE_EXPERIMENTS:
		return
	mastery_bridges[pk] = true
	bridge_unlocked.emit(a, b)
	print("[FlavorKnowledge] Mastery bridge unlocked: %s + %s" % [a, b])

# ─── Queries ─────────────────────────────────────────────────────────────────

func tier_of(note_key: String) -> int:
	var xp: int = int(note_xp.get(note_key, 0))
	var tier := Tier.UNKNOWN
	for t in [Tier.NOVICE, Tier.FAMILIAR, Tier.SKILLED, Tier.EXPERT, Tier.MASTER]:
		if xp >= TIER_XP[t]:
			tier = t
	return tier

func tier_label(note_key: String) -> String:
	match tier_of(note_key):
		Tier.NOVICE:   return "Novice"
		Tier.FAMILIAR: return "Familiar"
		Tier.SKILLED:  return "Skilled"
		Tier.EXPERT:   return "Expert"
		Tier.MASTER:   return "Master"
		_:             return "Unknown"

func knows_harmony(a: String, b: String) -> bool:
	return known_harmonies.has(_pair_key(a, b))

func has_mastery_bridge(a: String, b: String) -> bool:
	return mastery_bridges.has(_pair_key(a, b))

## The set of player-unlocked bridge pair-keys, to hand to the appeal
## calculator so mastered clash-defying combos read as coherent.
func bridge_set() -> Dictionary:
	return mastery_bridges

## Pairs the player is close to mastering (both notes Expert+, just needs more
## experimentation). Useful for a "you're onto something…" notebook hint.
func pairs_in_progress() -> Array:
	var out: Array = []
	for pk in pair_attempts.keys():
		if mastery_bridges.has(pk):
			continue
		var parts: PackedStringArray = pk.split("|")
		if parts.size() != 2:
			continue
		if tier_of(parts[0]) >= BRIDGE_MIN_TIER and tier_of(parts[1]) >= BRIDGE_MIN_TIER:
			if FlavorDatabase.effective_distance(parts[0], parts[1]) > FlavorAppealCalculator.GOOD_GAP:
				out.append({"a": parts[0], "b": parts[1],
					"attempts": int(pair_attempts[pk]), "needed": BRIDGE_EXPERIMENTS})
	return out

# ─── Tasting library ─────────────────────────────────────────────────────────

## Every note the player can name exactly: confirmed against a reference, or
## brewed with often enough (Familiar tier) to know it by name.
func library() -> Dictionary:
	var out: Dictionary = confirmed_notes.duplicate()
	for k in note_xp.keys():
		if tier_of(str(k)) >= LIBRARY_FROM_BREWING:
			out[str(k)] = true
	return out

func knows_note(note_key: String) -> bool:
	return confirmed_notes.has(note_key) or tier_of(note_key) >= LIBRARY_FROM_BREWING

## Returns true the first time a note is confirmed.
func confirm_note(note_key: String) -> bool:
	if confirmed_notes.has(note_key):
		return false
	confirmed_notes[note_key] = true
	return true

func tasted_count(note_key: String) -> int:
	return int(tasted_counts.get(note_key, 0))

func note_tasted(note_key: String) -> void:
	tasted_counts[note_key] = tasted_count(note_key) + 1

## True if this sample was already tasted today (no new lesson in it).
func sample_tasted_on(sample_id: String, day: int) -> bool:
	return int(tasted_samples.get(sample_id, -1)) == day

func mark_sample(sample_id: String, day: int) -> void:
	tasted_samples[sample_id] = day
	# Keep the map small: forget samples older than a month.
	for k in tasted_samples.keys():
		if day - int(tasted_samples[k]) > 30:
			tasted_samples.erase(k)

# ─── Internal ────────────────────────────────────────────────────────────────

func _pair_key(a: String, b: String) -> String:
	return (a + "|" + b) if a < b else (b + "|" + a)

# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"note_xp": note_xp.duplicate(true),
		"pair_attempts": pair_attempts.duplicate(true),
		"known_harmonies": known_harmonies.duplicate(true),
		"mastery_bridges": mastery_bridges.duplicate(true),
		"confirmed_notes": confirmed_notes.duplicate(true),
		"tasted_counts": tasted_counts.duplicate(true),
		"tasted_samples": tasted_samples.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	note_xp = data.get("note_xp", {})
	pair_attempts = data.get("pair_attempts", {})
	known_harmonies = data.get("known_harmonies", {})
	mastery_bridges = data.get("mastery_bridges", {})
	confirmed_notes = data.get("confirmed_notes", {})
	tasted_counts = data.get("tasted_counts", {})
	tasted_samples = data.get("tasted_samples", {})
	print("[FlavorKnowledge] Loaded: %d notes, %d bridges" % [note_xp.size(), mastery_bridges.size()])
