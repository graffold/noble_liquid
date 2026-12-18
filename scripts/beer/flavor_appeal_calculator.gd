# flavor_appeal_calculator.gd
# ─────────────────────────────────────────────────────────────────────────────
# Turns a FlavorProfile into appeal scores for the public and for judges.
#
# The model, in order:
#   1. BASE love/hate = intensity-weighted average of the perceptible notes'
#      love/hate. A single dominant note → that note's polarizing appeal.
#   2. COMPLEXITY — more perceptible notes can broaden appeal, but only up to a
#      point (sweet spot ~3 notes; note_depth caps after that).
#   3. HARMONY / MUDDLE — how well the notes connect on the flavor map. Notes
#      that form a dense chain (e.g. caramel→chocolate→roast) stay coherent
#      even at 5–6 notes; a big GAP between notes (roast↔citrus) muddies the
#      beer even with few. Measured as the longest edge needed to connect all
#      the notes (the MST's longest edge).
#   4. OFF-FLAVORS dock appeal directly — any off-flavor hurts the score.
#
# Coherent complexity → big love bonus + hate relief. Incoherent (muddled) →
# love penalty + hate spike, scaled by how many notes are clashing.
class_name FlavorAppealCalculator

# ── Tuning constants ─────────────────────────────────────────────────────────
const GOOD_GAP := 38.0   # max-gap at/below which notes read as fully coherent
const BAD_GAP  := 72.0   # max-gap at/above which notes fully clash

const MAX_LOVE_BONUS   := 22.0   # love added by perfectly coherent complexity
const MAX_HATE_RELIEF  := 20.0   # hate removed by perfectly coherent complexity
const MUDDLE_LOVE_PEN  := 25.0   # love removed by fully muddled complexity
const MUDDLE_HATE_PEN  := 28.0   # hate added by fully muddled complexity

const OFF_FLAVOR_MAX_DOCK := 35.0  # max appeal points removed by off-flavors

# Vividness: how "loud" the flavor is overall. A faint / aged-out beer tastes
# muted and its appeal regresses toward a bland, forgettable baseline.
const VIVID_FULL := 0.60   # strongest note at/above this = fully vivid
const BLAND_LOVE := 20.0    # love/hate a flavorless beer drifts toward
const BLAND_HATE := 16.0

class AppealResult:
	var public_love: float = 0.0
	var public_hate: float = 0.0
	var judge_love: float = 0.0
	var judge_hate: float = 0.0
	var public_score: float = 0.0   # 0–100, what the general public thinks
	var judge_score: float = 0.0    # 0–100, what a competition judge thinks
	var note_count: int = 0         # perceptible notes
	var coherence: float = 1.0      # 0 = clashing, 1 = perfectly harmonious
	var muddle: float = 0.0         # 1 - coherence
	var max_gap: float = 0.0        # longest edge connecting the notes
	var off_flavor_dock: float = 0.0
	var vividness: float = 1.0       # 0 = muted/flat, 1 = vivid
	var dominant_note: String = ""

	func _to_string() -> String:
		return "Appeal pub:%.0f (L%.0f/H%.0f) judge:%.0f | notes:%d coh:%.2f off:-%.0f" % \
			[public_score, public_love, public_hate, judge_score,
			 note_count, coherence, off_flavor_dock]

## Evaluate a profile. off_flavor_level: 0 clean … 1 strong (max of any single
## off-flavor — diacetyl / acetaldehyde / DMS / etc.).
## mastery_bridges: player-unlocked clash-defying pairs (FlavorKnowledge.bridge_set());
## these let normally-clashing notes read as coherent for an expert brewer.
static func evaluate(profile: FlavorProfile, off_flavor_level: float = 0.0, mastery_bridges: Dictionary = {}) -> AppealResult:
	var r := AppealResult.new()
	if profile == null:
		return r
	var keys: Array = profile.perceptible_keys()
	r.note_count = keys.size()
	r.dominant_note = profile.dominant_key()
	if keys.is_empty():
		# No perceivable flavor — bland, mildly disliked, not hated.
		r.public_love = 20.0
		r.public_hate = 15.0
		r.judge_love = 12.0   # judges mark a flavorless beer down harder
		r.judge_hate = 40.0
		_finalize(r, off_flavor_level)
		return r

	# 1. Intensity-weighted base love/hate (public + judge) -----------------
	var lh := _weighted_love_hate(profile, keys)
	var jlh := _weighted_judge_love_hate(profile, keys)

	# 2. + 3. Complexity scaled by harmony/muddle ---------------------------
	r.max_gap = _max_connecting_gap(keys, mastery_bridges)
	r.coherence = _coherence(r.max_gap)
	r.muddle = 1.0 - r.coherence
	var depth: float = _note_depth(keys.size())

	# The same complexity delta applies to both the public and judge views.
	var love_delta: float = MAX_LOVE_BONUS * depth * r.coherence - MUDDLE_LOVE_PEN * depth * r.muddle
	var hate_delta: float = -MAX_HATE_RELIEF * depth * r.coherence + MUDDLE_HATE_PEN * depth * r.muddle

	r.public_love = lh[0] + love_delta
	r.public_hate = lh[1] + hate_delta
	r.judge_love  = jlh[0] + love_delta
	r.judge_hate  = jlh[1] + hate_delta

	# 4. Vividness — a muted (e.g. aged-out) beer regresses toward bland. -----
	r.vividness = _vividness(profile, keys)
	r.public_love = lerpf(BLAND_LOVE, r.public_love, r.vividness)
	r.public_hate = lerpf(BLAND_HATE, r.public_hate, r.vividness)
	r.judge_love  = lerpf(BLAND_LOVE, r.judge_love, r.vividness)
	r.judge_hate  = lerpf(BLAND_HATE, r.judge_hate, r.vividness)

	_finalize(r, off_flavor_level)
	return r

## Overall flavor "loudness" from the strongest perceptible note.
static func _vividness(profile: FlavorProfile, keys: Array) -> float:
	var strongest := 0.0
	for k in keys:
		strongest = maxf(strongest, float(profile.intensities[k]))
	return clampf(strongest / VIVID_FULL, 0.0, 1.0)

# ── Internals ────────────────────────────────────────────────────────────────

## Clamp love/hate, apply off-flavor dock, and derive the 0–100 scores.
static func _finalize(r: AppealResult, off_flavor_level: float) -> void:
	r.public_love = clampf(r.public_love, 0.0, 100.0)
	r.public_hate = clampf(r.public_hate, 0.0, 100.0)
	r.judge_love  = clampf(r.judge_love, 0.0, 100.0)
	r.judge_hate  = clampf(r.judge_hate, 0.0, 100.0)

	# Off-flavors dock the scores directly — any off-flavor hurts flavor.
	r.off_flavor_dock = _off_flavor_dock(off_flavor_level)

	r.public_score = clampf(50.0 + (r.public_love - r.public_hate) * 0.5 - r.off_flavor_dock, 0.0, 100.0)
	r.judge_score  = clampf(50.0 + (r.judge_love - r.judge_hate) * 0.5 - r.off_flavor_dock * 1.3, 0.0, 100.0)

static func _weighted_love_hate(profile: FlavorProfile, keys: Array) -> Array:
	var sum_w := 0.0
	var sum_love := 0.0
	var sum_hate := 0.0
	for k in keys:
		var n := FlavorDatabase.get_note(k)
		if n == null:
			continue
		var w: float = float(profile.intensities[k])
		sum_w += w
		sum_love += n.love * w
		sum_hate += n.hate * w
	if sum_w <= 0.0:
		return [40.0, 25.0]
	return [sum_love / sum_w, sum_hate / sum_w]

## Judge-adjusted intensity-weighted base love/hate over the notes.
static func _weighted_judge_love_hate(profile: FlavorProfile, keys: Array) -> Array:
	var sum_w := 0.0
	var sum_love := 0.0
	var sum_hate := 0.0
	for k in keys:
		var n := FlavorDatabase.get_note(k)
		if n == null:
			continue
		var w: float = float(profile.intensities[k])
		var jlh: Array = n.judge_love_hate()
		sum_w += w
		sum_love += jlh[0] * w
		sum_hate += jlh[1] * w
	if sum_w <= 0.0:
		return [40.0, 25.0]
	return [sum_love / sum_w, sum_hate / sum_w]

## note_depth: how much complexity is "in play". Peaks at 3 notes, capped after.
##   1 note → 0.0 (no complexity effect, pure single-note appeal)
##   2 notes → 0.6,  3+ notes → 1.0
static func _note_depth(n: int) -> float:
	if n <= 1:
		return 0.0
	if n == 2:
		return 0.6
	return 1.0

## Coherence from the longest connecting gap. 1 at/below GOOD_GAP, 0 at/above BAD_GAP.
static func _coherence(max_gap: float) -> float:
	if max_gap <= GOOD_GAP:
		return 1.0
	if max_gap >= BAD_GAP:
		return 0.0
	return 1.0 - (max_gap - GOOD_GAP) / (BAD_GAP - GOOD_GAP)

## Longest edge of the minimum spanning tree connecting the notes on the map.
## This is the biggest "jump" required to string all the notes together — a
## dense gradient (dark malts) has a small value; scattered notes a large one.
static func _max_connecting_gap(keys: Array, extra_bridges: Dictionary = {}) -> float:
	var n := keys.size()
	if n <= 1:
		return 0.0
	# Prim's MST, tracking the largest edge added.
	var in_tree := {}
	in_tree[keys[0]] = true
	var remaining: Array = keys.slice(1)
	var max_edge := 0.0
	while not remaining.is_empty():
		var best_dist := INF
		var best_key := ""
		for r in remaining:
			for t in in_tree.keys():
				var d := FlavorDatabase.effective_distance(r, t, extra_bridges)
				if d < best_dist:
					best_dist = d
					best_key = r
		in_tree[best_key] = true
		remaining.erase(best_key)
		max_edge = maxf(max_edge, best_dist)
	return max_edge

## Off-flavor dock curve — mirrors BeerQualityCalculator's off-flavor philosophy:
## trace barely matters, strong is ruinous.
static func _off_flavor_dock(level: float) -> float:
	if level < 0.05:
		return 0.0
	if level < 0.15:
		return lerpf(0.0, 6.0, (level - 0.05) / 0.10)
	if level < 0.35:
		return lerpf(6.0, 18.0, (level - 0.15) / 0.20)
	return lerpf(18.0, OFF_FLAVOR_MAX_DOCK, clampf((level - 0.35) / 0.30, 0.0, 1.0))
