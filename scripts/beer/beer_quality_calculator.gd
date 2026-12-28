# beer_quality_calculator.gd
# Scores a finished brew (0-100) against the target style.
#
# THE LADDER (user 12-28): how far each bit of care gets a beer
#   80      right yeast, in style, brewed cleanly
#   84      …with the best malt and hops
#   85      right water and you know the brand (BrandKnowledge), with everyday ingredients
#   90-94   all of that, fresh, with a decent salt dose
#   95+     the exact ppm of the right salt for this brand and its colour
#           (sours: the right sourness and fruit, or the right barrel, age, wood and blend)
#
# Score breakdown (the first four add up to 100, and count for BASE_SHARE of that):
#   Style Match     30 pts  (ABV 8 + IBU 8 + SRM 7 + Sweetness 7)
#   Process Quality 30 pts  (mash, KO temp, D-rest, overhold, cleanliness, filtering)
#   Freshness       20 pts  (days since packaging)
#   Ingredient Grade 20 pts (hop age, yeast generation, homegrown bonus)
#   Flavor          ±5 pts on top (public appeal of the flavor profile — see
#                   FlavorAppealCalculator). Judges read their own ±5 instead.
#   Wrong yeast     −3, −7, −12, −18 the further it is from the style's own, −30 if it can't
#                   brew it. Taken off last (BeerStyleDatabase.yeast_points).
#   Sourness        −6…+2.5   (is a sour beer really sour? — SourBeer.acid_adj)
#   Fruit match      0…+2   (final gravity = the fruit's sugar, or half for very sweet fruit — SourBeer.fruit_adj)
#   Malt, hops, water, knowing the brand: a few more points each.
#   Blending barrels lifts a sour by a few points too.
# All of that together stops at CEILING (94), and gets harder to earn above KNEE. The last
# 5 points are the perfect dose of the right salt (BrewSalts), or SourFinish for a sour, in a
# beer that's drunk at its peak (PeakFreshness). A hard seltzer has no malt or salts: its
# flavoring's quality and dose stand in for them (Seltzer).
class_name BeerQualityCalculator

class FinishedBatch:
	var target_style: String = ""
	var actual_abv: float = 0.0
	var actual_ibu: float = 0.0
	var actual_srm: float = 0.0
	var mash_temp_f: float = 152.0     # 148=dry, 158=sweet
	var mash_time_min: int = 45        # 0-60 min
	var mash_thickness: int = MashCalculator.MashThickness.STANDARD  # chosen thickness
	var actual_thickness: int = MashCalculator.MashThickness.STANDARD  # what it ended up as (flow rate drift)
	var thickness_drifted: bool = false  # true if actual != chosen (flow rate mismatch)
	var had_stuck_mash: bool = false     # true if mash got stuck during lautering
	var lauter_clarity: float = 1.0    # 0=very cloudy, 1=crystal clear (from lauter minigame)
	var lauter_stuck_count: int = 0    # number of times the mash got stuck
	var body_score: float = 0.5        # 0=bone dry, 1=very sweet
	var knockout_temp_f: float = 68.0
	var target_ko_temp_f: float = 68.0
	var missed_d_rest: bool = false
	var overhold_days: int = 0
	var tank_was_clean: bool = true
	var days_since_packaged: int = 0
	var is_lager: bool = false
	var hop_age_months: int = 1
	var yeast_generation: int = 1
	var used_homegrown_hops: bool = false
	var used_homegrown_malt: bool = false
	var malt_quality: float = 60.0       # MaltQuality 0–100 of the malt weighed (3★ bought = 60)
	var hop_quality: float = 60.0        # same scale, for the boil hops weighed
	var batch_number: int = 0
	var yeast_viability: float = 0.99     # 0.0–1.0 viability at pitch time
	var pitch_rate_status: String = "Optimal"  # "Under", "Optimal", "Over"
	# ── Filtering / Turbidity ──
	var post_filter_turbidity: float = -1.0  # -1 = not filtered yet; 0–1 after filtering
	var filter_type: int = 0                 # FilterEquipmentDatabase.FilterType enum
	var was_filtered: bool = false            # true if beer went through filtering step
	var yeast_substitution_penalty: float = 0.0  # 0.0 = correct yeast, >0 = wrong yeast for style
	# ── Carbonation (volumes of CO2 vs. this style's true-to-brand range) ──
	var carb_level: float = 0.0        # actual volumes of CO2 at packaging
	var carb_range_min: float = 0.0    # style's floor (0/0 range = not tracked yet, no penalty)
	var carb_range_max: float = 0.0    # style's ceiling
	# ── Off-Flavor Levels at Transfer ──
	var diacetyl_at_transfer: float = 0.0        # 0.0 = clean, 1.0 = strong
	var acetaldehyde_at_transfer: float = 0.0
	var dms_level: float = 0.0                   # from whirlpool time — does NOT change in fermentor
	# ── Additive doses (0-1 strength) ──
	var chill_guard_strength: float = 0.0        # protease: clears chill haze, costs foam
	var fresh_lock_strength: float = 0.0         # O₂ scavenger: extends the fresh window
	# ── Flavor (note_key → intensity, as stamped on batch_data["flavor_profile"]) ──
	var flavor_profile: Dictionary = {}          # empty = unknown flavor, no adjustment
	var water_type: String = "city"              # WaterState water it was brewed with
	var water_ppm: float = -1.0                  # what that water held (-1 = the usual)
	var salts = {}                               # BrewSalts added to that water: salt → ppm
	var brand_brews: int = 1                     # which brew of this brand it is (BrandKnowledge)
	var mastery_bridges: Dictionary = {}         # FlavorKnowledge.bridge_set()
	# ── Sours + fruit (SourBeer) ──
	var beer_ph: float = -1.0                    # -1 = never measured
	var kettle_share: float = 0.0                # 1 = soured in the mash, 0 = lactic acid
	var final_plato: float = -1.0
	var fruit_aim: float = -1.0                 # -1 = no fruit
	var fruit_rate: float = 0.0                  # lb per bbl
	var seltzer_pts: float = 0.0                 # hard seltzer: how close the flavor is to its sweet spot (Seltzer)
	var blend_bonus: float = 0.0                 # SourBlendTank: more depth than any one barrel
	var sour_finish: Dictionary = {"pts": 0.0, "parts": []}      # SourFinish.check()
	var is_sour: bool = false                    # its last points come from there, not from salts

class BeerQualityResult:
	var style_match_score: float = 0.0
	var process_score: float = 0.0
	var freshness_score: float = 0.0
	var ingredient_score: float = 0.0
	var flavor_adj: float = 0.0          # ±FLAVOR_MAX_ADJ from public appeal (in total_score)
	var malt_adj: float = 0.0            # malt grade vs bought 3★ (in total_score)
	var hop_adj: float = 0.0             # hop grade vs bought 3★ (in total_score)
	var water_adj: float = 0.0           # right / wrong brewing water for the style (in total_score)
	var know_adj: float = 0.0            # how well you know the brand (in total_score)
	var acid_adj: float = 0.0            # sour enough / too sour for the style (in total_score)
	var fruit_adj: float = 0.0           # final gravity matches the fruit (in total_score)
	var blend_adj: float = 0.0           # blended barrels (in total_score)
	var salt_adj: float = 0.0            # the salt dose, at its peak (in total_score × peak)
	var sour_adj: float = 0.0            # a sour's last points, in place of salt_adj (SourFinish)
	var peak: float = 1.0                # PeakFreshness: how much of salt_adj / sour_adj counts today
	var judge_total: float = -1.0        # what a judge gives it (see judge_score())
	var judge_flavor_adj: float = 0.0    # ±FLAVOR_MAX_ADJ from judge appeal (see judge_score())
	var appeal = null                    # FlavorAppealCalculator.AppealResult, or null
	var total_score: float = 0.0
	var grade: String = ""

	func _to_string() -> String:
		return "[%s] Total:%.1f | Style:%.1f Process:%.1f Fresh:%.1f Ingr:%.1f Flavor:%+.1f (judge %+.1f)" % \
			[grade, total_score, style_match_score, process_score, freshness_score, ingredient_score,
			 flavor_adj, judge_flavor_adj]

	## What a competition judge scores this beer: same execution, judge palate.
	func judge_score() -> float:
		return judge_total if judge_total >= 0.0 else clampf(total_score - flavor_adj + judge_flavor_adj, 0.0, 100.0)

## Flavor appeal swings the total by up to this many points either way.
## Appeal 50 (neutral) = 0; appeal 100 = +5; appeal 0 = -5.
const FLAVOR_MAX_ADJ := 5.0

const BASE_SHARE := 0.8    # a flawless brew with everyday ingredients and town water = 80
const CEILING := 94.0      # the most a beer can score without the right salt dose
const KNEE := 90.0         # up to here points count in full…
const RAW_BEST := 100.0    # …and from here to CEILING it takes the best of everything

## Style, brewing, freshness, ingredients, flavour, water, sourness and fruit added up → the score they earn.
static func ceiling(raw: float) -> float:
	if raw <= KNEE:
		return maxf(raw, 0.0)
	return lerpf(KNEE, CEILING, clampf((raw - KNEE) / (RAW_BEST - KNEE), 0.0, 1.0))

## Written on a batch when it's scored, so kegs and cases can age and be judged later.
static func stamp(bd: Dictionary, r: BeerQualityResult) -> void:
	bd["flavor_adj"] = r.flavor_adj
	bd["judge_flavor_adj"] = r.judge_flavor_adj
	bd["judge_gap"] = r.judge_score() - r.total_score
	bd["finish_max"] = maxf(r.salt_adj + r.sour_adj, 0.0)              # points it only has at its peak
	bd["finish_adj"] = maxf(r.salt_adj + r.sour_adj, 0.0) * r.peak     # how many of those are in the score now

## A day older: the score with today's share of the last points. `days` = since it left the tank.
static func aged(score: float, bd: Dictionary, days: float) -> float:
	if not bd.has("finish_max"):
		return score      # scored before peaks existed
	var style := str(bd.get("target_style", ""))
	var age := float(bd.get("cellar_days", 0)) + days
	var now := float(bd["finish_max"]) * PeakFreshness.at(style, age)
	var out := clampf(score - float(bd["finish_adj"]) + now, 0.0, 100.0)
	bd["finish_adj"] = now
	bd["age_state"] = PeakFreshness.state(style, age)
	return out

## Builds a FinishedBatch from a brew's batch_data dict — the fields every
## source (BBT, foeder, barrel rack) carries from the brewhouse/fermentor.
## Callers add what only they know (days packaged, filtering, Fresh-Lock).
static func batch_from_data(d: Dictionary) -> FinishedBatch:
	var batch = FinishedBatch.new()
	batch.target_style       = d.get("target_style", "")
	batch.actual_abv         = d.get("actual_abv", 0.0)
	batch.actual_ibu         = d.get("actual_ibu", 0.0)
	batch.actual_srm         = d.get("actual_srm", 0.0)
	batch.mash_temp_f        = d.get("mash_temp_f", 152.0)
	batch.mash_time_min      = d.get("mash_time_min", 45)
	batch.body_score         = d.get("body_score", 0.5)
	batch.knockout_temp_f    = d.get("knockout_temp_f", 68.0)
	batch.target_ko_temp_f   = d.get("knockout_temp_f", 68.0)
	batch.missed_d_rest      = d.get("missed_d_rest", false)
	batch.overhold_days      = d.get("overhold_days", 0)
	batch.tank_was_clean     = d.get("tank_was_clean", true)
	batch.is_lager           = d.get("is_lager", false)
	batch.hop_age_months     = d.get("hop_age_months", 1)
	batch.yeast_generation   = d.get("yeast_generation", 1)
	batch.used_homegrown_hops = d.get("used_homegrown_hops", false)
	batch.used_homegrown_malt = d.get("used_homegrown_malt", false)
	batch.malt_quality = float(d.get("malt_quality", MaltQuality.PURCHASED))
	batch.hop_quality = float(d.get("hop_quality", MaltQuality.PURCHASED))
	batch.yeast_substitution_penalty = d.get("yeast_substitution_penalty", 0.0)
	batch.diacetyl_at_transfer = d.get("diacetyl_at_transfer", 0.0)
	batch.acetaldehyde_at_transfer = d.get("acetaldehyde_at_transfer", 0.0)
	batch.dms_level = d.get("dms_level", 0.0)
	batch.chill_guard_strength = EnzymeDatabase.brew_strength(d, "chill_guard")
	if d.has("carb_target"):
		batch.carb_level     = float(d.get("carb_level", 0.0))
		batch.carb_range_min = float(d.get("carb_range_min", 0.0))
		batch.carb_range_max = float(d.get("carb_range_max", 0.0))
	batch.flavor_profile = d.get("flavor_profile", {})
	batch.water_type = str(d.get("water", "city"))
	batch.water_ppm = float(d.get("water_ppm", -1.0))
	batch.salts = d.get("salts", {})
	batch.brand_brews = int(d.get("brand_brews", 1))
	batch.beer_ph = float(d.get("beer_ph", -1.0))
	batch.kettle_share = float(d.get("kettle_share", 0.0))
	batch.final_plato = float(d.get("final_plato", -1.0))
	batch.fruit_aim = SourBeer.fruit_aim(d)
	batch.fruit_rate = float(d.get("fruit_rate", 0.0))
	if Seltzer.is_seltzer(d):      # its flavoring stands in for malt and hops, and its dose for the salts
		batch.malt_quality = Seltzer.quality(d)
		batch.hop_quality = batch.malt_quality
		batch.seltzer_pts = float(Seltzer.check(d)["pts"])
	batch.blend_bonus = float(d.get("blend_bonus", 0.0))
	batch.is_sour = SourFinish.applies(batch.target_style, float(d.get("sour_age", -1.0)))
	batch.sour_finish = SourFinish.check(d)
	return batch

## Worst single off-flavor (0 clean … 1 strong) — what FlavorAppealCalculator docks.
static func off_flavor_level(b: FinishedBatch) -> float:
	return maxf(b.diacetyl_at_transfer, maxf(b.acetaldehyde_at_transfer, b.dms_level))

static func score(batch: FinishedBatch) -> BeerQualityResult:
	var result = BeerQualityResult.new()
	result.style_match_score = _score_style_match(batch)
	result.process_score     = _score_process(batch)
	result.freshness_score   = _score_freshness(batch)
	result.ingredient_score  = _score_ingredients(batch)
	_score_flavor(batch, result)
	result.malt_adj          = malt_quality_adj(batch.malt_quality)
	result.hop_adj           = malt_quality_adj(batch.hop_quality)   # same scale
	result.water_adj         = Waters.quality_adj(batch.water_type, batch.target_style)
	result.know_adj          = BrandKnowledge.points(batch.brand_brews)
	result.acid_adj          = SourBeer.acid_adj(batch.beer_ph, batch.kettle_share, batch.target_style)
	result.fruit_adj         = SourBeer.fruit_adj(batch.final_plato, batch.fruit_aim, batch.fruit_rate)
	result.blend_adj         = batch.blend_bonus * SourFinish.BLEND_LIFT
	result.sour_adj          = float(batch.sour_finish["pts"])
	result.salt_adj          = 0.0 if batch.is_sour else BrewSalts.quality_adj(batch.salts, batch.target_style, batch.water_type, batch.actual_srm, batch.water_ppm) + batch.seltzer_pts
	result.peak              = PeakFreshness.at(batch.target_style, batch.days_since_packaged)
	var raw: float = (result.style_match_score + result.process_score + result.freshness_score \
		+ result.ingredient_score) * BASE_SHARE + result.malt_adj + result.hop_adj + result.water_adj \
		+ result.know_adj + result.acid_adj + result.fruit_adj + result.blend_adj
	var last: float = result.salt_adj + result.sour_adj
	var finish: float = last * (result.peak if last > 0.0 else 1.0)
	if batch.target_style == Seltzer.STYLE:
		finish -= Seltzer.SIMPLE
	result.total_score = clampf(ceiling(raw + result.flavor_adj) + finish, 0.0, 100.0)
	result.judge_total = clampf(ceiling(raw + result.judge_flavor_adj) + finish, 0.0, 100.0)
	# Wrong yeast comes off the end, past the ceiling, so great water and salts can't hide it.
	var yeast_pts := BeerStyleDatabase.yeast_points(batch.yeast_substitution_penalty)
	result.total_score = maxf(result.total_score - yeast_pts, 0.0)
	result.judge_total = maxf(result.judge_total - yeast_pts, 0.0)
	result.grade = _grade_from_score(result.total_score)
	return result

## Malt (and hop) grade → beer points, relative to standard bought (3★ = 60 = 0).
## Star grades sit at MaltQuality.quality_for_star (1★ 17 · 2★ 45 · 3★ 62 · 4★ 77 · 5★ 92), so
## 1★ ≈ −2.7 · 2★ ≈ −1 · 3★ 0 · 4★ ≈ +1 · 5★ ≈ +2  (MALT_QUALITY_PTS per quality point).
## Supplier tier (Clonewood / Riverbend / Copper Kiln) or your own malt house.
const MALT_QUALITY_PTS: float = 0.0625

static func malt_quality_adj(malt_quality: float) -> float:
	return (clampf(malt_quality, 0.0, 100.0) - MaltQuality.PURCHASED) * MALT_QUALITY_PTS

## Flavor appeal → ±FLAVOR_MAX_ADJ for the public (in total) and for judges.
## A batch with no recorded flavor (legacy / test beer) stays at 0.
static func _score_flavor(b: FinishedBatch, r: BeerQualityResult) -> void:
	if b.flavor_profile.is_empty():
		return
	var appeal = FlavorAppealCalculator.evaluate(FlavorProfile.from_dict(b.flavor_profile),
		off_flavor_level(b), b.mastery_bridges)
	r.appeal = appeal
	r.flavor_adj       = (appeal.public_score - 50.0) / 50.0 * FLAVOR_MAX_ADJ
	r.judge_flavor_adj = (appeal.judge_score - 50.0) / 50.0 * FLAVOR_MAX_ADJ

static func _score_style_match(b: FinishedBatch) -> float:
	var style = BeerStyleDatabase.get_style(b.target_style)
	if style == null:
		return 0.0
	var pts = 0.0
	pts += _score_range(b.actual_abv, style.abv_min, style.abv_max, 8.0)
	pts += _score_range(b.actual_ibu, style.ibu_min, style.ibu_max, 8.0)
	pts += _score_range(b.actual_srm, style.srm_min, style.srm_max, 7.0)
	var sweetness_match = MashCalculator.sweetness_style_match(
		b.body_score, style.sweetness_min, style.sweetness_max)
	pts += sweetness_match * 7.0
	return max(0.0, pts)

static func _score_process(b: FinishedBatch) -> float:
	var pts = 30.0
	var style = BeerStyleDatabase.get_style(b.target_style)
	# Mash time efficiency — thickness affects enzyme concentration (up to -8 pts)
	var efficiency  = MashCalculator.mash_efficiency(b.mash_time_min, b.actual_thickness)
	var time_penalty = lerp(8.0, 0.0, (efficiency - 0.40) / 0.50)
	pts -= max(0.0, time_penalty)
	# Mash temp appropriateness (up to -8 pts)
	if style != null:
		var ideal_mash_temp = MashCalculator.ideal_mash_temp_for_style(
			style.sweetness_min, style.sweetness_max)
		var mash_dev = abs(b.mash_temp_f - ideal_mash_temp)
		if mash_dev > 2.0:
			pts -= min((mash_dev - 2.0) * 2.0, 8.0)
	# Thickness drift penalty (up to -4 pts)
	# If flow rate pushed the mash to a different thickness than chosen, penalize
	if b.thickness_drifted:
		pts -= 4.0
	# Stuck mash penalty (-3 pts per stuck event, max -9)
	# Each time the grain bed got stuck during lautering
	if b.lauter_stuck_count > 0:
		pts -= min(b.lauter_stuck_count * 3.0, 9.0)
	# Lauter clarity penalty (up to -5 pts)
	# Poor clarity = tannins and grain husk particles in the wort
	if b.lauter_clarity < 1.0:
		pts -= (1.0 - b.lauter_clarity) * 5.0
	# Filtering turbidity — true-to-brand clarity (up to -8 pts)
	# If the beer was filtered, check how well the final turbidity matches the style.
	# Perfect match = 0 penalty. Way off = up to -8 pts.
	if b.was_filtered and b.post_filter_turbidity >= 0.0:
		var turb_match = FilteringSystem.turbidity_style_match(
			b.post_filter_turbidity, b.target_style)
		pts -= (1.0 - turb_match) * 8.0
	# Chill-Guard (protease): refunds the chill-haze it clears (capped), but always
	# costs some head/foam retention. Net win only when the beer HAD a clarity hit —
	# a waste (pure foam loss) on already-clear or foam-forward styles.
	if b.chill_guard_strength > 0.0:
		var cg = EnzymeDatabase.get_by_id("chill_guard").get("effect", {})
		var clarity_pen = (1.0 - b.lauter_clarity) * 5.0
		var turb_pen = 0.0
		if b.was_filtered and b.post_filter_turbidity >= 0.0:
			turb_pen = (1.0 - FilteringSystem.turbidity_style_match(
				b.post_filter_turbidity, b.target_style)) * 8.0
		var refund = minf(clarity_pen + turb_pen, float(cg.get("clarity_refund_pts", 5.0)))
		pts += refund * b.chill_guard_strength
		pts -= float(cg.get("foam_cost_pts", 3.5)) * b.chill_guard_strength
	# KO temp penalty (up to -10 pts)
	var ko_dev = abs(b.knockout_temp_f - b.target_ko_temp_f)
	if ko_dev > 3.0:
		pts -= min((ko_dev - 3.0) * 1.5, 10.0)
	# Missed D-rest (-8 pts)
	if b.missed_d_rest:
		pts -= 8.0
	# Over-holding (up to -10 pts)
	if b.overhold_days > 3:
		pts -= min(b.overhold_days * 2.0, 10.0)
	# ── Off-Flavor Penalties (up to -15 pts each) ──────────────────────────
	# Skilled tasters detect trace; 1/3 of average detect noticeable; strong = poor scores
	# Diacetyl (buttery):
	#   Clean (<0.05): 0 pts     Trace (0.05-0.15): -3 pts
	#   Noticeable (0.15-0.35): -8 pts    Strong (>0.35): -15 pts
	pts -= _off_flavor_penalty(b.diacetyl_at_transfer)
	# Acetaldehyde (green apple): same scale
	pts -= _off_flavor_penalty(b.acetaldehyde_at_transfer)
	# DMS (cooked corn): from whirlpool time, same penalty scale
	pts -= _off_flavor_penalty(b.dms_level)
	# Carbonation — true to brand means landing inside the style's range. Kept
	# deliberately small next to the other process penalties. Flat beer is
	# what customers actually notice, so undershooting costs more than
	# overshooting; a touch of over-carbonation is hard to taste on its own
	# (it shows up as extra pour foam instead — see score_pour()).
	if b.carb_range_max > b.carb_range_min:
		if b.carb_level < b.carb_range_min:
			var short_by: float = b.carb_range_min - b.carb_level
			pts -= min(short_by * 8.0, 4.0)   # flat: up to -4 pts
		elif b.carb_level > b.carb_range_max:
			var over_by: float = b.carb_level - b.carb_range_max
			pts -= min(over_by * 4.0, 2.0)    # over: up to -2 pts, half the penalty
	# Dirty tank (-15 pts)
	if not b.tank_was_clean:
		pts -= 15.0
	return max(0.0, pts)

static func _score_freshness(b: FinishedBatch) -> float:
	var fresh_days = 90 if b.is_lager else 60
	# Fresh-Lock (O₂ scavenger) stretches the fresh window, so the beer sheds
	# freshness points more slowly.
	if b.fresh_lock_strength > 0.0:
		var ext = float(EnzymeDatabase.get_by_id("fresh_lock").get("effect", {}).get("shelf_extend", 0.5))
		fresh_days = int(round(fresh_days * (1.0 + ext * b.fresh_lock_strength)))
	var days := float(b.days_since_packaged)
	var best: Array = PeakFreshness.window(b.target_style)
	if int(best[0]) > 0:
		days = maxf(days - float(best[1]), 0.0)      # beers that need aging only fade after their peak
	var day_ratio = clamp(days / fresh_days, 0.0, 1.0)
	return lerp(20.0, 0.0, day_ratio)

static func _score_ingredients(b: FinishedBatch) -> float:
	var pts = 20.0
	# ── Hop freshness penalty (up to -8 pts) ──
	if b.hop_age_months > 12:
		pts -= min(((b.hop_age_months - 12) / 12.0) * 4.0, 8.0)
	# ── Yeast generation penalty (up to -8 pts) ──
	if b.yeast_generation > 7:
		pts -= min((b.yeast_generation - 7) * 2.0, 8.0)
	# ── Yeast viability penalty (up to -6 pts) ──
	# Perfect viability (95%+) = no penalty. Below 95%, start losing points.
	if b.yeast_viability < 0.95:
		var viab_deficit: float = 0.95 - b.yeast_viability
		pts -= min(viab_deficit * 40.0, 6.0)  # -4 pts per 10% drop, max -6
	# ── Pitch rate penalty (up to -4 pts) ──
	# Under-pitching: sluggish fermentation, off-flavors
	# Over-pitching: thin/bland, less yeast character
	match b.pitch_rate_status:
		"Under":
			pts -= 4.0
		"Over":
			pts -= 2.0
		# "Optimal" or "Unknown" = no penalty
	# ── Homegrown bonuses ──
	if b.used_homegrown_hops:
		pts += 3.0
	if b.used_homegrown_malt:
		pts += 2.0
	return clamp(pts, 0.0, 20.0)

## Off-flavor penalty curve:
##   Clean (<0.05) = 0,  Trace (0.05-0.15) = -3 (skilled tasters notice)
##   Noticeable (0.15-0.35) = -8 (1/3 of average consumers dislike)
##   Strong (>0.35) = -15 (everyone scores poorly)
static func _off_flavor_penalty(level: float) -> float:
	if level < 0.05:
		return 0.0
	elif level < 0.15:
		return lerpf(0.0, 3.0, (level - 0.05) / 0.10)
	elif level < 0.35:
		return lerpf(3.0, 8.0, (level - 0.15) / 0.20)
	else:
		return lerpf(8.0, 15.0, clampf((level - 0.35) / 0.30, 0.0, 1.0))

static func _score_range(actual: float, rmin: float, rmax: float, max_pts: float) -> float:
	if actual >= rmin and actual <= rmax:
		return max_pts
	var range_size = rmax - rmin
	var midpoint   = (rmin + rmax) / 2.0
	var distance   = abs(actual - midpoint) - range_size / 2.0
	var deduct     = clamp(distance / (range_size * 0.5), 0.0, 1.0) * max_pts
	return max(0.0, max_pts - deduct)

static func _grade_from_score(score: float) -> String:
	if score >= 90: return "World Class"
	if score >= 80: return "Excellent"
	if score >= 70: return "Very Good"
	if score >= 60: return "Good"
	if score >= 50: return "Acceptable"
	if score >= 40: return "Below Standard"
	return "Poor"


# Score a taproom pour (0-10 satisfaction modifier)
static func score_pour(fill_pct: float, beer_temp_f: float, minutes_since_pour: float) -> float:
	var score_val: float = 10.0
	# Fill level: ideal is 85-95%
	if fill_pct < 0.7:
		score_val -= (0.85 - fill_pct) * 10.0
	elif fill_pct > 0.98:
		score_val -= 1.0  # overfill

	# Temperature: lagers 38-42F, ales 45-55F ideal
	if beer_temp_f > 55.0:
		score_val -= (beer_temp_f - 55.0) * 0.1
	elif beer_temp_f < 34.0:
		score_val -= (34.0 - beer_temp_f) * 0.2

	# Freshness: poured more than 5 min ago gets stale
	if minutes_since_pour > 5.0:
		score_val -= (minutes_since_pour - 5.0) * 0.3

	return clampf(score_val, 0.0, 10.0)
