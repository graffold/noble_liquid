# serve_score.gd — static helper. Computes the final 0–100 score of a served pint
# from every factor the player controls. The serve flow gathers the inputs and
# calls ServeScore.calculate(); the result drives customer satisfaction → tip +
# borough affinity.
#
# Final score = beer_quality  (the base — the brewed beer's quality 0–100)
#   + pour quality      (how clean the pour minigame was)
#   + glass type        (right glassware for the style?)
#   + time since poured (did the pint sit and go warm/flat before serving?)
#   + keg freshness     (how old the keg is — calendar age since it was filled)
#   + style match       (demand-aware substitution penalty from StyleSimilarity)
#
# NOTE: beer_quality already includes warm-storage (nights_warm) deductions from
# BeerKeg, so the keg-freshness factor here is CALENDAR age only — no double count.
class_name ServeScore

# ── Pour quality tag → points ────────────────────────────────────────────────
const POUR_ADJ := {
	"perfect":   0.0,
	"underpour": -10.0,
	"overpour":  -10.0,
	"foamy":     -10.0,   # too much head → looks like less beer (ripped off)
	"lively":    -2.0,    # a touch over the ideal head — still a good pour (was graded "foamy")
	"flat":      -15.0,   # no head → no craftsmanship
}

# ── Glass type: lerp from wrong (0.0) to ideal (1.0). Per the glassware doc,
# correct glass ≈ +10% satisfaction, wrong ≈ −10%; acceptable/starter (0.5) = 0.
const GLASS_WRONG_ADJ := -10.0
const GLASS_RIGHT_ADJ := 10.0

# ── Time since poured (the staged pint aging on the bar) ─────────────────────
const FRESH_POUR_SEC := 60.0     # under a minute = perfectly fresh
const STALE_POUR_SEC := 300.0    # 5 min = fully warm/flat
const MAX_POUR_AGE_ADJ := -15.0

# ── Keg freshness (calendar age since fill) ──────────────────────────────────
const KEG_FRESH_DAYS := 45.0     # beyond this the beer is past its best
const MAX_KEG_AGE_ADJ := -15.0

# ── Glass volume (a blown glass can be under/oversized) ──────────────────────
# The customer compares beer DELIVERED vs the glass type's expected volume.
# UNDERSIZED shorts them: ≤0.5 oz short is negligible (most won't notice); at
# 2 oz short the average customer notices and questions the size; beyond that it
# floors out. OVERSIZED = no penalty (they got MORE beer) — the brewery just
# eats the extra beer (already drawn from the keg by tap_slot.draw_beer).
const VOL_FREE_OZ := 0.5         # short by this or less → no penalty
const VOL_NOTICE_OZ := 2.0       # short by this → clearly noticed
const VOL_NOTICE_ADJ := -10.0    # penalty at the "noticed" point
const MAX_VOL_ADJ := -18.0       # floor for a badly undersized glass
# A heavy foot/stem makes the glass FEEL substantial, so customers don't clock a
# short pour as easily — it masks this many oz of shortfall before they notice.
const FOOT_HIDE_OZ := 2.0

## Returns { "score": float (0–100), plus a per-factor breakdown for UI/feedback }.
##   beer_quality   : keg.quality_score (0–100)
##   pour_tag       : "perfect" / "underpour" / "overpour" / "flat"
##   glass_match    : 0.0 (wrong glass) … 1.0 (correct glass for the style)
##   pour_age_sec   : seconds the poured pint has been sitting before serving
##   keg_days_old   : days since the keg was filled
##   style_penalty  : <= 0, from CustomerBase.style_order_penalty()
static func calculate(beer_quality: float, pour_tag: String, glass_match: float,
		pour_age_sec: float, keg_days_old: float, style_penalty: float,
		delivered_oz: float = 16.0, nominal_oz: float = 16.0, has_foot: bool = false) -> Dictionary:
	var pour_adj: float = POUR_ADJ.get(pour_tag, -8.0)
	var glass_adj: float = lerpf(GLASS_WRONG_ADJ, GLASS_RIGHT_ADJ, clampf(glass_match, 0.0, 1.0))

	var age_adj: float = 0.0
	if pour_age_sec > FRESH_POUR_SEC:
		var t := clampf((pour_age_sec - FRESH_POUR_SEC) / (STALE_POUR_SEC - FRESH_POUR_SEC), 0.0, 1.0)
		age_adj = MAX_POUR_AGE_ADJ * t
		# TaproomHospitality FORGIVING PALATE: X% less penalty for a stale pour.
		var forgive_pct: float = SkillTreeDatabase.max_effect(
				"TaproomHospitality", "FORGIVING PALATE", "percent", SkillTreeProgress.unlocked)
		age_adj *= (1.0 - forgive_pct / 100.0)

	var keg_adj: float = MAX_KEG_AGE_ADJ * clampf(keg_days_old / KEG_FRESH_DAYS, 0.0, 1.0)

	var vol_adj := _volume_adj(delivered_oz, nominal_oz, has_foot)

	var score := clampf(beer_quality + pour_adj + glass_adj + age_adj + keg_adj + style_penalty + vol_adj, 0.0, 100.0)
	return {
		"score":         score,
		"beer_quality":  beer_quality,
		"pour":          pour_adj,
		"glass":         glass_adj,
		"pour_age":      age_adj,
		"keg_freshness": keg_adj,
		"style":         style_penalty,
		"volume":        vol_adj,
	}

## Volume penalty from an undersized glass. 0 for oversized or ≤0.5 oz short;
## ramps to VOL_NOTICE_ADJ at 2 oz short, then on to MAX_VOL_ADJ. A heavy foot
## masks FOOT_HIDE_OZ of the shortfall (the glass feels full even when it isn't).
static func _volume_adj(delivered_oz: float, nominal_oz: float, has_foot: bool = false) -> float:
	var short: float = nominal_oz - delivered_oz
	if has_foot:
		short -= FOOT_HIDE_OZ
	if short <= VOL_FREE_OZ:
		return 0.0
	if short <= VOL_NOTICE_OZ:
		var t := (short - VOL_FREE_OZ) / (VOL_NOTICE_OZ - VOL_FREE_OZ)
		return VOL_NOTICE_ADJ * t
	# Beyond the "noticed" point → keep dropping toward the floor over the next ~2 oz.
	var t2 := clampf((short - VOL_NOTICE_OZ) / 2.0, 0.0, 1.0)
	return lerpf(VOL_NOTICE_ADJ, MAX_VOL_ADJ, t2)
