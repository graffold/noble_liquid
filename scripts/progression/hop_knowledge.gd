# hop_knowledge.gd — Autoload "HopKnowledge".
#
# The player's hop know-how (the counterpart to FarmKnowledge for malt). Two
# skills live here, both feeding the same OVERALL hop mastery:
#   • GROWING  — overall + per-variety score (grow/handle lots of Citra → Citra
#     knowledge climbs). Lowers the whole-cone brewing penalty and softens the
#     off-season grow penalty as it grows.
#   • NURSERY  — breeding know-how, earned at the Hop Nursery bench (see
#     nursery_state.gd): crossing, culling, and — the big one — releasing a
#     matured cultivar to production. Nursery skill unlocks extra breeding
#     slots and shortens how long a seedling takes to mature.
# Both skills also raise OVERALL, which is what Cultivar.cross() reads as
# "skill_luck" — so time spent either growing OR breeding tightens your
# crosses and nudges the rare-note mutation roll.
extends Node

signal changed

const MAX := 100.0
const XP_PER_OZ := 1.0 / 600.0        # wet oz harvested → knowledge (tunable)
const BASE_WHOLE_CONE_PENALTY := 0.15 # 15% extra whole cone at zero knowledge
const MIN_WHOLE_CONE_PENALTY := 0.05  # floor at mastery (5%)

# ── Nursery / breeding ────────────────────────────────────────────────────────
const XP_PER_CROSS: float = 2.0        # starting a cross — you learn from trying
const XP_PER_CULL: float = 0.5         # culling a seedling — a smaller lesson
const XP_PER_RELEASE_BASE: float = 6.0 # releasing a cultivar to production
const XP_PER_RELEASE_QUALITY: float = 6.0  # up to +6 more for a genuinely good one
const NURSERY_TO_OVERALL_WEIGHT: float = 0.3  # matches add_harvest_xp's growing-side weight

## Extra nursery slots unlocked at these nursery-skill thresholds (bench base is 4).
const NURSERY_SLOT_UNLOCKS := {35.0: 1, 75.0: 1}   # +1 at Skilled, +1 more at Master
## Seedling maturity time shrinks toward this fraction of the base at MAX nursery skill.
const NURSERY_MATURITY_FLOOR_MULT: float = 0.65

var overall: float = 0.0
var variety_xp: Dictionary = {}       # hop_var ("citra_oz") -> 0..100
var nursery_xp: float = 0.0           # breeding know-how, 0..100

func variety_knowledge(hop_var: String) -> float:
	return float(variety_xp.get(hop_var, 0.0))

## Whole-cone brewing penalty (fraction of extra hops needed). Falls from 15% to
## 5% as overall hop knowledge grows. The weigh-out auto-math reads THIS.
func whole_cone_penalty() -> float:
	var t := clampf(overall / MAX, 0.0, 1.0)
	return lerpf(BASE_WHOLE_CONE_PENALTY, MIN_WHOLE_CONE_PENALTY, t)

## Off-season grow relief (0–1). Shrinks the off-season star-quality cap and the
## off-season yield penalty as overall hop-growing skill climbs; at mastery the
## penalty vanishes and you can grow any hop any season at full potential.
func off_season_relief() -> float:
	return clampf(overall / MAX, 0.0, 1.0)

func add_harvest_xp(hop_var: String, oz: float) -> void:
	if hop_var == "" or oz <= 0.0:
		return
	var gain := oz * XP_PER_OZ
	variety_xp[hop_var] = minf(MAX, variety_knowledge(hop_var) + gain)
	overall = minf(MAX, overall + gain * 0.3)
	changed.emit()

# ── Nursery / breeding XP ─────────────────────────────────────────────────────

## Earn nursery XP directly (see nursery_state.gd's cross/cull/release calls).
## Also nudges OVERALL, same weight as growing XP — breeding practice makes you
## a better hop hand generally, not just a better breeder.
func add_nursery_xp(amount: float) -> void:
	if amount <= 0.0:
		return
	nursery_xp = minf(MAX, nursery_xp + amount)
	overall = minf(MAX, overall + amount * NURSERY_TO_OVERALL_WEIGHT)
	changed.emit()

## Extra breeding-bench slots earned from nursery skill, on top of the bench's
## own base slot count. See NURSERY_SLOT_UNLOCKS.
func nursery_extra_slots() -> int:
	var bonus := 0
	for threshold in NURSERY_SLOT_UNLOCKS:
		if nursery_xp >= float(threshold):
			bonus += int(NURSERY_SLOT_UNLOCKS[threshold])
	return bonus

## Seedling maturity time multiplier — 1.0 at zero nursery skill, shrinking
## toward NURSERY_MATURITY_FLOOR_MULT at mastery. nursery_state.gd multiplies
## its base maturity days by this and rounds, floored at 1 day.
func nursery_maturity_multiplier() -> float:
	var t := clampf(nursery_xp / MAX, 0.0, 1.0)
	return lerpf(1.0, NURSERY_MATURITY_FLOOR_MULT, t)

func get_save_data() -> Dictionary:
	return { "overall": overall, "variety_xp": variety_xp.duplicate(), "nursery_xp": nursery_xp }

func load_save_data(data: Dictionary) -> void:
	overall = float(data.get("overall", 0.0))
	variety_xp = (data.get("variety_xp", {}) as Dictionary).duplicate()
	nursery_xp = float(data.get("nursery_xp", 0.0))
	changed.emit()
