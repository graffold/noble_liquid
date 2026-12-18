# flavor_profile.gd
# ─────────────────────────────────────────────────────────────────────────────
# A beer's flavor as a set of perceived note intensities. This is the object
# that travels the whole pipeline: built from the recipe at brew time, carried
# on the BrewLog batch, modified when dry hops go in, and finally read by the
# appeal calculator when the beer is scored / served.
#
#   intensities[note_key] = float (0–1+)   how strongly that note is perceived
#
# Intensities are unbounded on the high side before normalization (stacking
# additions can push a note past 1.0); perceived_notes() clamps for display.
class_name FlavorProfile
extends RefCounted

## Below this perceived intensity, a note doesn't register on the palate and
## does NOT count toward complexity / harmony.
const PERCEPTION_THRESHOLD := 0.15

var intensities: Dictionary = {}   # note_key → float

## Add (accumulate) intensity for a note. Unknown keys are ignored.
func add(note_key: String, amount: float) -> void:
	if amount <= 0.0 or not FlavorDatabase.has_note(note_key):
		return
	intensities[note_key] = float(intensities.get(note_key, 0.0)) + amount

## Scale every note by a factor (e.g. global fade, dilution).
func scale_all(factor: float) -> void:
	for k in intensities.keys():
		intensities[k] = float(intensities[k]) * factor

## Scale a single note (e.g. dry-hop boosts only that hop's note).
func scale_note(note_key: String, factor: float) -> void:
	if intensities.has(note_key):
		intensities[note_key] = float(intensities[note_key]) * factor

## Note keys that clear the perception threshold.
func perceptible_keys() -> Array:
	var out: Array = []
	for k in intensities.keys():
		if float(intensities[k]) >= PERCEPTION_THRESHOLD:
			out.append(k)
	return out

## The note key with the highest intensity, or "" if empty.
func dominant_key() -> String:
	var best := ""
	var best_v := -1.0
	for k in intensities.keys():
		if float(intensities[k]) > best_v:
			best_v = float(intensities[k])
			best = k
	return best

func is_empty() -> bool:
	return perceptible_keys().is_empty()

## Perceptible notes as display rows, sorted strongest-first.
## Each: { "key", "display", "intensity" (clamped 0–1) }
func perceived_notes() -> Array:
	var rows: Array = []
	for k in perceptible_keys():
		var n := FlavorDatabase.get_note(k)
		rows.append({
			"key": k,
			"display": n.display if n else k,
			"intensity": clampf(float(intensities[k]), 0.0, 1.0),
		})
	rows.sort_custom(func(a, b): return a["intensity"] > b["intensity"])
	return rows

# ─── Serialization (for BrewLog batch dict & SaveSystem) ─────────────────────

func to_dict() -> Dictionary:
	return intensities.duplicate(true)

static func from_dict(data: Dictionary) -> FlavorProfile:
	var p := FlavorProfile.new()
	if data != null:
		for k in data.keys():
			var v = data[k]
			# Save data may round-trip numbers as strings — coerce safely so we
			# never hand a String to float() (which throws in GDScript).
			if v is float or v is int or v is bool:
				p.intensities[String(k)] = float(v)
			elif v is String and v.is_valid_float():
				p.intensities[String(k)] = v.to_float()
	return p

## A flavor dict with extra note dicts layered on top — e.g. a sour's recipe
## flavor plus the cave-air notes (and barrel oak) it picked up in the Sour
## Warehouse. Unknown note keys are dropped, same as add().
static func merged(base: Dictionary, extras: Array) -> Dictionary:
	var p := FlavorProfile.from_dict(base)
	for e in extras:
		if e is Dictionary:
			for k in e.keys():
				p.add(String(k), float(e[k]))
	return p.to_dict()

func duplicate_profile() -> FlavorProfile:
	return FlavorProfile.from_dict(intensities)

# ─── Aging ───────────────────────────────────────────────────────────────────

## Days of finished-beer shelf life before flavor is fully muted. Lagers hold
## longer than ales (matches BeerQualityCalculator's freshness windows ×2).
const FADE_DAYS_ALE := 120.0
const FADE_DAYS_LAGER := 180.0
const FADE_FLOOR := 0.2   # flavor never drops fully to zero — a trace remains

## A non-destructive copy faded for `days` of aging. Every note dims uniformly;
## faint notes fall below the perception threshold first, so a complex beer also
## loses complexity as it goes flat. Pair with FlavorAppealCalculator, which
## reads the dimmed intensities as reduced vividness → appeal drifts to bland.
func aged(days: int, is_lager: bool = false) -> FlavorProfile:
	var window := FADE_DAYS_LAGER if is_lager else FADE_DAYS_ALE
	var ratio := clampf(float(days) / window, 0.0, 1.0)
	var factor := lerpf(1.0, FADE_FLOOR, ratio)
	var p := duplicate_profile()
	p.scale_all(factor)
	return p

# ─── Fermentation tasting ────────────────────────────────────────────────────

## Extra lift the sweet wort notes get at the very start of fermentation, while
## the sugar is still unfermented.
const WORT_SWEET_BOOST := 0.6

## What the player TASTES right now, given how far fermentation has progressed.
## `progress` 0–1 (0 = wort just filled, 1 = fully fermented & conditioned;
## drive it from current_abv / target_abv).
##
## Early on, only the sweet/round malt notes register (it tastes like sweet
## wort) and they're even amplified by the residual sugar; the sharp, dark and
## hoppy notes are masked and emerge as fermentation completes and the beer
## cools. So a day-2 taste reads sweet and simple; a day-7 taste reveals the
## full flavor. Non-destructive — returns a new profile to display in the read.
func tasted_during_fermentation(progress: float) -> FlavorProfile:
	var emergence := smoothstep(0.0, 1.0, clampf(progress, 0.0, 1.0))
	var out := FlavorProfile.new()
	for k in intensities.keys():
		var n := FlavorDatabase.get_note(k)
		if n == null:
			continue
		var base: float = float(intensities[k])
		# Sweet / round wort notes (low colour, low pungency) are there from day
		# one; everything else emerges as the sugar ferments out.
		var in_wort := n.y <= 30.0 and n.x < 55.0
		if in_wort:
			out.add(k, base * lerpf(1.0 + WORT_SWEET_BOOST, 1.0, emergence))
		else:
			out.add(k, base * emergence)
	return out
