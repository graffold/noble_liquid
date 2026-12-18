# malt_quality.gd — small stateless helper (no Node access, safe as a global class).
#
# Malt quality is a 0–100 score shown to the player as 1–5 stars. Farm malt earns
# its score by combining how well the grain was GROWN (care, fertilizer, rotation)
# with the MALT HOUSE quality (equipment tier, upgradeable). Purchased malt is a
# fixed "Standard" grade.
class_name MaltQuality

const PURCHASED: float = 60.0   # baseline quality of bought malt → 3 stars

## 1–5 stars from a 0–100 score.
static func star_count(q: float) -> int:
	return clampi(int(round(q / 20.0)), 1, 5)

## Representative quality (0–100) for a whole star tier — the band's midpoint.
## Used when malting a grain that's tracked only by its star band.
static func quality_for_star(star: int) -> float:
	match star:
		1: return 17.0
		2: return 45.0
		3: return 62.0
		4: return 77.0
		5: return 92.0
	return 62.0

## Filled/empty star string, e.g. "★★★★☆".
static func stars(q: float) -> String:
	var n := star_count(q)
	return "★".repeat(n) + "☆".repeat(5 - n)

## Final malt quality. The malt house is a MODIFIER around an average facility
## (60), not a 50/50 blend — you can't polish bad grain into great malt. A poor
## facility degrades it; a top one lifts it a little (so it never dilutes a 5-star
## plant). `opener` (a maxed farmer's 5-star plant, a top-tier facility, or a top
## malter / maxed malting knowledge) unlocks the 5th star; else it caps at 4.
static func combine(grow_q: float, malthouse_q: float, opener: bool = true) -> float:
	var modifier := (malthouse_q - 60.0) * 0.4     # avg 60 → 0; 95 → +14; 20 → −16
	var q := clampf(grow_q + modifier, 0.0, 100.0)
	if not opener:
		q = minf(q, 84.0)                          # 4-star cap without an opener
	return q

## Weighted running average — used to pool lots into one aggregated stock.
static func blend(old_q: float, old_lbs: float, new_q: float, new_lbs: float) -> float:
	var tot := old_lbs + new_lbs
	if tot <= 0.0:
		return new_q
	return (old_q * old_lbs + new_q * new_lbs) / tot
