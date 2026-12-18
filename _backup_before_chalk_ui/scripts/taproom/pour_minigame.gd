# pour_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Full-screen tap-pour mini-game for the taproom.
#
# THE POUR:
#   - The tap handle is open while you HOLD [E] — beer flows into the glass.
#   - You steer the glass TILT with [A]/[D] (or ←/→), 0°–45°.
#       • 45° (tilted) → stream hits the low inner wall and RUNS DOWN it →
#         the beer slides in under a thin layer of foam.
#       • 0°  (upright) → stream plunges straight into the beer → a SWIRL spins
#         up, builds the longer you plunge, and whips the beer into foam (head),
#         even for a moment after you stop. The beer + foam stay LEVEL as the
#         glass tilts; where the stream lands comes from the real glass shape.
#   - Real technique: start tilted (45°) to lay down beer, then straighten
#     toward 0° at the END to cap it with a clean one-finger head.
#   - RELEASE [E] to stop — the beer already poured STAYS in the glass, but the
#     tap's closing sputter adds a little head, and starting again splashes +
#     sputters (a burst of foam that grows with every restart). Stop-and-start
#     pouring is hard: pour it in one go. Hold too long → overflow (waste).
#
# SCORING → pour_tag (consumed by ServeScore.POUR_ADJ):
#   "perfect"   — full glass, tidy head in the target band.
#   "underpour" — released early, short glass (customer feels shorted).
#   "overpour"  — spilled over the rim (waste).
#   "foamy"     — too much head → looks like less beer → "ripped off".
#   "flat"      — basically no head → "no craftsmanship".
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name PourMinigame

signal pour_complete(result: Dictionary)
## Beer was poured then thrown away — this volume comes out of the keg with no
## sale. The mini-game stays open so the player can pour a fresh glass.
signal pour_dumped(oz: float)

# ── Pour tuning ──────────────────────────────────────────────────────────────

## Glass capacity to the brim, in oz (a US pint pour).
const CAPACITY_OZ: float = 16.0
## Total liquid+foam throughput while holding [E].
const POUR_RATE_OZ_PER_SEC: float = 2.2
## Tilt range and how fast A/D move it.
const MAX_TILT_DEG: float = 45.0
const TILT_SPEED_DEG: float = 70.0
## Fraction of the incoming stream that turns to foam, by tilt.
const FOAM_SPLIT_UPRIGHT: float = 0.48   # at 0°  → frothy
const FOAM_SPLIT_TILTED: float  = 0.05   # at 45° → clean
## Foam gently settles back into liquid over time (oz/sec).
const FOAM_SETTLE_OZ_PER_SEC: float = 0.18
## Restarting a paused pour splashes the surface → an instant burst of foam,
## plus a brief spell of extra-frothy flow. This is the penalty for not pouring
## in one smooth motion.
const RESTART_FOAM_BURST_OZ: float = 0.8
const RESTART_FROTH_SEC: float = 0.8        # how long the extra froth lasts
const RESTART_FROTH_BONUS: float = 0.35     # added to foam-split during that spell
## STOPPING costs head too: the tap's last sputter as it shuts drips + splashes
## into the glass. And every extra restart sputters a bit worse than the last —
## stop-and-start pouring keeps getting harder (pour it in one go).
const STOP_DRIP_FOAM_OZ: float = 0.25
const STOP_DRIP_SEC: float = 0.35           # how long the closing drips are drawn
const RESTART_ESCALATE: float = 0.25        # +25% burst per restart after the first
## The FULLER the glass when you stop / start, the more foam it makes: the stream
## has further to splash into an empty glass but nothing to whip; into a deep pool
## of beer it churns the whole surface. Burst / drip / froth are scaled by
## lerp(MIN, MAX, fill fraction) — near-empty restarts are cheap, near-full ones hurt.
const RESTART_FILL_MIN: float = 0.3
const RESTART_FILL_MAX: float = 1.8
const STOP_FILL_MIN: float = 0.4
const STOP_FILL_MAX: float = 1.6
## OVERFLOW: past the brim the head domes up a little, then foam (and then beer)
## spills over the rim and runs down the outside. Spilled beer is waste (it left
## the keg) and a real spill grades the pour "overpour".
const DOME_FRAC: float = 1.035              # head can dome to 103.5% of brim volume
const SPILL_OVERPOUR_OZ: float = 0.4        # this much down the side = an overpour
## TILT SPILL: the beer surface stays level, so a tilted glass only holds what
## fits below its LOW lip (PourDraw.held_fraction) — straighten up as it fills or
## it runs out. Excess flows out at this fraction of itself per second (min rate),
## so you see it pour off and can save the rest by straightening.
const SPILL_FLOW_PER_SEC: float = 25.0
const SPILL_MIN_OZ_PER_SEC: float = 3.0     # > the tap's pour rate, so it can't build up over the lip

## WHERE the stream lands drives the foam (PourDraw.stream_contact):
##   down the low WALL  → the beer slides in → only a thin layer of foam (_foam_tilt)
##   straight IN upright → it plunges, spins up a SWIRL (churn 0..1) that builds
##   the longer you plunge (faster from a high drop, e.g. into an empty glass)
##   and whips air into foam — and keeps churning a moment after the tap closes.
const CHURN_BUILD_PER_SEC: float = 0.9      # churn gained per second of plunging…
const CHURN_DROP_BONUS: float = 1.3         # …plus this × drop height (0..1 of the glass)
const CHURN_DECAY_PER_SEC: float = 1.1      # swirl dies down once not plunging
const SWIRL_FOAM_OZ_PER_SEC: float = 0.40   # beer whipped to foam by a full-strength swirl
const CHURN_SPLIT_MIN: float = 0.70         # upright foam split × this with no swirl yet…
const CHURN_SPLIT_MAX: float = 1.30         # …up to × this once the swirl is going

## Real force-carbonated beer: more dissolved CO2 = more of the stream turns to
## foam at ANY tilt, so a big, bright-carbonated style is genuinely harder to
## pour clean than a soft one — same tilt technique, more head either way.
## Baseline = a fairly ordinary carbonation level (mid-low end of the common
## American range); every volume above/below it scales foam production.
const CARB_BASELINE_VOL: float = 2.3
const CARB_FOAM_SENSITIVITY: float = 0.28   # foam-split multiplier change per volume of CO2
## Kept fairly tight on purpose — a fizzy style should read as noticeably
## trickier, not a wall you can't tilt your way around.
const CARB_FOAM_MULT_MIN: float = 0.75
const CARB_FOAM_MULT_MAX: float = 1.45

## Target bands (oz). A pour in BOTH bands = "perfect".
const TARGET_TOTAL_LO: float = 14.5
const TARGET_TOTAL_HI: float = 16.4
const TARGET_HEAD_LO: float  = 1.0
const TARGET_HEAD_HI: float  = 2.6
## Hard fail thresholds.
const UNDERPOUR_BELOW_OZ: float = 13.5
const OVERFLOW_ABOVE_OZ: float  = 17.2
const FOAMY_HEAD_ABOVE_OZ: float = 3.4
const FLAT_HEAD_BELOW_OZ: float  = 0.6

# ── Per-glass pour profiles ──────────────────────────────────────────────────
# Only the 3 starting glasses are defined; any other glass falls back to the
# shaker (neutral) profile. Each profile drives BOTH the drawn silhouette
# (base_hw/top_hw/glass_h/bulge) AND the pour physics + scoring bands — so every
# glass truly pours differently, and a pour that's wrong FOR THAT GLASS grades
# worse, which flows into the serve score via pour_tag → ServeScore.POUR_ADJ.
const GLASS_PROFILES: Dictionary = {
	# Wide straight cone — the forgiving baseline (16 oz US pint).
	"shaker_pint": {
		"cap": 16.0, "base_hw": 52.0, "top_hw": 66.0, "glass_h": 280.0, "bulge": 0.0,
		"pour_rate": 2.2, "foam_up": 0.48, "foam_tilt": 0.05, "settle": 0.18,
		"tt_lo": 14.5, "tt_hi": 16.4, "th_lo": 0.2, "th_hi": 2.0,
		"under": 13.5, "over": 17.2, "foamy": 3.0, "flat": 0.1,
	},
	# Nearly straight with a bulge near the rim — catches foam, settles fast, the
	# most forgiving head window.
	"nonic_pint": {
		"cap": 16.0, "base_hw": 50.0, "top_hw": 56.0, "glass_h": 295.0, "bulge": 7.0,
		"pour_rate": 2.2, "foam_up": 0.42, "foam_tilt": 0.05, "settle": 0.22,
		"tt_lo": 14.3, "tt_hi": 16.6, "th_lo": 0.2, "th_hi": 2.2,
		"under": 13.3, "over": 17.4, "foamy": 3.2, "flat": 0.1,
	},
	# Tall, narrow flute — head erupts fast (high foam_up), holds it (low settle),
	# tight head target, small capacity + little brim margin. Hard mode.
	"pilsner_glass": {
		"cap": 13.0, "base_hw": 30.0, "top_hw": 40.0, "glass_h": 322.0, "bulge": 0.0,
		"pour_rate": 2.0, "foam_up": 0.62, "foam_tilt": 0.08, "settle": 0.12,
		"tt_lo": 11.8, "tt_hi": 13.4, "th_lo": 0.2, "th_hi": 1.5,
		"under": 11.0, "over": 14.0, "foamy": 2.4, "flat": 0.08,
	},
}

# ─── Skill Tree Bonuses (TaproomProduction) ───────────────────────────────
# Same pattern as canning_run.gd's Packaging wiring.
func _skill_percent(branch_name: String) -> float:
	return SkillTreeDatabase.max_effect("TaproomProduction", branch_name, "percent", SkillTreeProgress.unlocked)

## Pour rate, sped up by the TaproomProduction Speed skill tree.
func _effective_pour_rate() -> float:
	return _pour_rate * (1.0 + _skill_percent("SPEED") / 100.0)

## Fraction (0-1) of what's poured that's actually drawn from the keg —
## the TaproomProduction Efficiency skill tree ("less beer lost per pour").
func _keg_draw_fraction() -> float:
	return clampf(1.0 - _skill_percent("EFFICIENCY") / 100.0, 0.70, 1.0)

## Rolls the TaproomProduction Quality branch chance ("X% chance of a
## perfect pour"). Returns true on a proc.
func _roll_quality() -> bool:
	var chance: float = _skill_percent("QUALITY") / 100.0
	return chance > 0.0 and randf() < chance

# ─── Skill Tree Bonuses (TaproomHospitality — EASY CROWD) ─────────────────
# "Accepts pours up to X% off target" is descriptive text, not a percent
# node, so read the tier directly off the tree (same pattern as
# mess_manager.gd's CellarCIP Messes).
const EASY_CROWD_PCT: Dictionary = {1: 5.0, 2: 10.0, 3: 15.0, 4: 20.0}

func _highest_unlocked_tier(tree_key: String, branch_name: String) -> int:
	var best: int = 0
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		if String(n.get("branch", "")).to_upper() == branch_name.to_upper() \
				and SkillTreeProgress.unlocked.has(n.get("id")):
			best = maxi(best, int(n.get("tier", 0)))
	return best

## How many extra oz (each way) of "off target" total volume still counts as
## a good pour, from the EASY CROWD tree. 0 oz with nothing unlocked.
func _easy_crowd_widen_oz() -> float:
	var tier: int = _highest_unlocked_tier("TaproomHospitality", "EASY CROWD")
	var pct: float = EASY_CROWD_PCT.get(tier, 0.0)
	return _nominal_oz * (pct / 100.0)

## Active pour tuning — loaded from the selected glass's profile each time the
## glass changes (see _apply_glass_profile). Defaults mirror the shaker pint.
var _cap_oz: float      = CAPACITY_OZ
var _pour_rate: float   = POUR_RATE_OZ_PER_SEC
var _foam_up: float     = FOAM_SPLIT_UPRIGHT
var _foam_tilt: float   = FOAM_SPLIT_TILTED
var _foam_settle: float = FOAM_SETTLE_OZ_PER_SEC
var _tt_lo: float = TARGET_TOTAL_LO
var _tt_hi: float = TARGET_TOTAL_HI
var _th_lo: float = TARGET_HEAD_LO
var _th_hi: float = TARGET_HEAD_HI
var _under: float = UNDERPOUR_BELOW_OZ
var _over: float  = OVERFLOW_ABOVE_OZ
var _foamy: float = FOAMY_HEAD_ABOVE_OZ
var _flat: float  = FLAT_HEAD_BELOW_OZ

## The glass type's NOMINAL "perfect" capacity (oz) — what the customer expects
## for that glass. A blown glass's actual _cap_oz can differ (bigger/smaller);
## the serve compares delivered oz vs this to decide the volume penalty.
var _nominal_oz: float = CAPACITY_OZ
## Whether the selected (blown) glass has a heavy foot that hides a short pour.
var _glass_has_foot: bool = false

# ── State ────────────────────────────────────────────────────────────────────

var _liquid_oz: float = 0.0
var _foam_oz: float = 0.0
var _tilt_deg: float = MAX_TILT_DEG   # start tilted, like a real pour
var _churn: float = 0.0                 # upright-plunge swirl strength (see CHURN_*)
var _plunging: bool = false              # this frame the stream is going straight into the beer
var _coarse_oz: float = 0.0             # how much of the head is big churned bubbles (upright pour)
var _flowing_now: bool = false           # beer actually left the tap this frame (drawn stream)
var _anim_time: float = 0.0             # drives the stream / swirl / bubble drawing
var _has_poured: bool = false         # true once any beer has flowed
var _armed: bool = false              # true once the opening [E] press is released
var _was_flowing: bool = false        # was beer flowing last frame (edge detect)
var _froth_timer: float = 0.0         # seconds of extra froth left after a restart
var _froth_strength: float = 1.0      # restart froth scale (fuller glass → stronger)
var _drip_timer: float = 0.0          # seconds of closing-tap drips left to draw
var _restarts: int = 0                # times the pour was stopped + started again (this glass)
var _spilled_oz: float = 0.0          # foam/beer that ran over the rim (waste)
var _spill_vis: float = 0.0           # 1 while spilling, fading after (drawing)
var _spill_beer_vis: float = 0.0      # 0 foam running out … 1 beer running out (drawing)
var _spilled_beer_oz: float = 0.0     # this glass: beer that ran over the lip
var _spilled_foam_oz: float = 0.0     # this glass: foam that ran over the lip
var _session_waste_oz: float = 0.0    # this pour session: all spills + dumped glasses
var _waste_label: Label

## Beer left in the connected keg (oz). Kept in lock-step with the real keg:
## every served / dumped glass subtracts from here AND from the keg. The current
## in-progress glass may not exceed this — you can't pour beer that isn't there.
var _keg_oz: float = 9999.0
var _keg_dry: bool = false
var _pints_served: int = 0

## Free slots on the bar at the moment this session began. Each served pint uses
## one; at 0 the bar is full and the player must go serve customers to free space.
## (The game is paused during the pour, so this can't change underneath us.)
var _serve_slots: int = 5

## Clean glasses available at this tap, as [{var, name, count}], best-for-style
## first. One is consumed per served pint. If only one type is present it's used
## automatically; with several, the player cycles with [G] to choose.
var _glass_options: Array = []
var _glass_idx: int = 0

var _beer_name: String = "Beer"
var _beer_color: Color = Color(0.83, 0.55, 0.12)
var _closed: bool = false             # guards the one-time session close

## This keg's actual carbonation (volumes of CO2) and the foam-split multiplier
## it works out to — see CARB_BASELINE_VOL above. Set once in start(), same for
## every glass poured from this keg this session.
var _carb_level: float = CARB_BASELINE_VOL
var _carb_foam_mult: float = 1.0

# ── UI ───────────────────────────────────────────────────────────────────────

var _draw: PourDraw
var _title_label: Label
var _instr_label: Label
var _result_label: Label
var _done_button: Button   # Finish & Serve → stages the pint, swaps in a fresh glass
var _dump_button: Button   # Dump & Retry → wastes the glass, swaps in a fresh glass
var _leave_button: Button  # Leave Tap → close the pour station

# ─── Custom drawing: tilting glass + meters ──────────────────────────────────

class PourDraw extends Control:
	var tilt_deg: float = 45.0
	var liquid_oz: float = 0.0
	var foam_oz: float = 0.0
	var capacity_oz: float = 16.0
	var beer_color: Color = Color(0.83, 0.55, 0.12)
	## Turbidity 0 (brilliant, filtered) … 1 (murky): clear beer glows and you see
	## the bubbles; hazy beer is milky, opaque and soft.
	var haze: float = 0.1
	var target_total_lo: float = 14.5
	var target_total_hi: float = 16.4
	var target_head_lo: float = 1.0
	var target_head_hi: float = 2.6
	var overflow_above: float = 17.2

	# Silhouette (per-glass, set by _apply_glass_profile): wider/narrower walls,
	# taller/shorter body, and an outward bump near the rim for the nonic pint.
	var glass_h: float = 280.0          # px tall = capacity_oz to the brim
	var base_hw: float = 52.0           # half-width at the base
	var top_hw: float  = 66.0           # half-width at the rim
	var bulge: float   = 0.0            # outward bump near the rim (nonic)
	## Custom blown silhouette: rim→base width fractions (0..1) + zone heights.
	## When use_custom is on, the wall width comes from these arrays instead of the
	## parametric base_hw/top_hw/bulge, so the pour glass shows the player's exact
	## blown outline. Blown arrays are rim-first; the pour glass is base-first, so
	## _hw_at inverts.
	var use_custom: bool = false
	var custom_widths: Array = []
	var custom_heights: Array = []
	## Etched brewery logo for a blown glass — drawn on the body, tilting with it.
	var logo_tex: Texture2D = null
	## Logo placement carried over from the blow minigame: logo_v = height fraction
	## from the base (0 base … 1 rim), logo_h = horizontal side (-1 left … 1 right).
	var logo_v: float = 0.45
	var logo_h: float = 0.0
	# Per-glass draw scale for the widest wall. Computed in _apply_blown_profile to
	# fit the pour area while keeping the EXACT proportions the player blew (the
	# blow minigame uses half-width up to 110 over a 300-tall glass).
	var custom_max_hw: float = 88.0
	## A heavy foot/stem under the glass (blown-in disguise for a short pour).
	var has_foot: bool = false
	## Standard glass drawn from its REAL Blender cavity (GlassProfiles key; "" = off).
	## The beer level then follows true volume: wide bowls fill slowly, narrow bases fast.
	var real_key: String = ""
	## Its stem/foot kind ("stem", "pedestal", "ridged", "stout", "handle", "flat").
	var real_foot: String = ""
	## Player-blown glass: its glass TYPE, whose realistic sprite gets warped onto
	## the blown outline (see _draw_warped_glass). "" = drawn outline.
	var donor_key: String = ""
	## Blown glass colorant (alpha 0 = clear) + its roll pattern ("speckle" /
	## "streak" / "feather" / "" solid) — the same dip the player chose while blowing.
	var colorant_color: Color = Color(0, 0, 0, 0)
	var pattern_style: String = ""
	var pattern_seed: int = 0
	const FOAM_COLOR: Color = Color(0.96, 0.94, 0.86)
	const FOAMY_LINE: float = 3.4

	## Half-width (px) of the wall at height `frac` (0 = base, 1 = rim) for the
	## custom blown shape — same smooth per-zone-anchor taper as the blowing
	## minigame (each zone anchored independently, wall slants between anchors).
	func _hw_at(frac: float) -> float:
		if real_key != "":
			return GlassProfiles.half_width_at(real_key, frac) * glass_h
		if custom_widths.is_empty():
			return lerpf(base_hw, top_hw, frac)
		var ft: float = 1.0 - clampf(frac, 0.0, 1.0)   # 0 = rim … 1 = base
		return GlassBlowingMinigame.sample_width_at(custom_widths, custom_heights, ft) * custom_max_hw

	## Fill height (0 base … 1 rim, may pass 1 a little) for `oz` in the glass.
	func _level(oz: float) -> float:
		var vf: float = clampf(oz / maxf(capacity_oz, 0.01), 0.0, 1.05)
		if real_key != "":
			return GlassProfiles.height_for_volume(real_key, vf)
		return vf

	## Drawn height (px) of a real glass's stem + foot below the bowl, 0 if none.
	func foot_height() -> float:
		if use_custom and donor_key != "":
			return blown_foot_height()
		if real_key == "" or has_foot:
			return 0.0
		var m: Dictionary = GlassProfiles.sprite_meta(real_key)   # realistic sprite: its real base/stem
		if not m.is_empty():
			return (float(m["h"]) - float(m["base_y"])) / maxf(float(m["cavity_h"]), 1.0) * glass_h
		match real_foot:
			"stem":     return glass_h * 0.325
			"pedestal": return glass_h * 0.075
			"ridged", "stout": return glass_h * 0.205
		return 0.0

	# ── Live pour state (set every frame by the minigame) ──
	var flowing: bool = false        # beer is coming out of the tap right now
	var churn: float = 0.0           # 0..1 swirl strength from an upright plunge
	var foam_coarse: float = 0.0     # 0 fine creamy bubbles … 1 big loose churned bubbles
	var sputter: float = 0.0         # 1 → 0 just after a RESTART: the stream sputters + splashes
	var drip: float = 0.0            # 1 → 0 just after the tap SHUT: last drips falling
	var dome: float = 0.0            # 0..1 head domed up over the brim
	var spill: float = 0.0           # 1 while foam is running over the rim, fading after
	var spilled_oz: float = 0.0      # how much has gone down the side (longer runs)
	var spill_beer: float = 0.0      # 0 = foam running over … 1 = beer itself pouring out
	## Compact = just the glass of beer, upright, no meters / gauge / target band —
	## the same look reused for finished pints sitting on the bar.
	var compact: bool = false
	## Scale for the fixed-pixel details (bubbles, foam edge, logo size) — 1 in the
	## pour view; smaller for the little pints on the bar so bubbles shrink too.
	var px_scale: float = 1.0
	var anim_time: float = 0.0       # seconds, drives the stream / swirl / bubbles
	const N_SLABS := 48              # horizontal slices the glass is split into for level-finding

	func _init() -> void:
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED   # foam texture tiles

	## The glass's pivot (base centre) on screen — it tilts about this.
	func _pivot() -> Vector2:
		if compact:   # bar pint: glass stands on the bottom edge of its box
			return Vector2(size.x * 0.5, size.y - 2.0 - foot_height())
		return Vector2(size.x * 0.34, size.y * 0.5 + glass_h * 0.5 - foot_height() * 0.5)

	## Wall half-width (px) at `frac` up the glass, for every glass kind.
	func _wall_hw(frac: float) -> float:
		if use_custom or real_key != "":
			return _hw_at(frac)
		var hw: float = lerpf(base_hw, top_hw, frac)
		if bulge != 0.0:    # nonic's outward bump: a soft bell ~82% up the wall
			hw += bulge * exp(-pow((frac - 0.82) / 0.10, 2.0))
		return hw

	## Glass-local point (x across, frac up) → screen, with the current tilt.
	func _world(x: float, frac: float) -> Vector2:
		var ang: float = deg_to_rad(tilt_deg)
		var lx: float = x
		var ly: float = -glass_h * frac
		return _pivot() + Vector2(lx * cos(ang) - ly * sin(ang), lx * sin(ang) + ly * cos(ang))

	## The glass interior as N_SLABS convex screen-space quads + each slab's share
	## of the volume (∝ half-width² × height, a solid of revolution).
	## PERF: the slab split only changes with the glass shape / size / tilt — cache it
	## (it was rebuilt several times per redraw).
	var _slab_key: String = ""
	var _slab_cache: Array = []
	func _slabs() -> Array:
		var key: String = "%s|%.3f|%.3f|%.3f|%.3f|%.3f|%s|%s|%d|%d|%s" % [real_key, glass_h, base_hw, top_hw, bulge,
				tilt_deg, str(_pivot()), donor_key, int(use_custom), custom_widths.hash(), str(custom_max_hw)]
		if key == _slab_key and not _slab_cache.is_empty():
			return _slab_cache
		_slab_cache = _slabs_build()
		_slab_key = key
		return _slab_cache

	func _slabs_build() -> Array:
		var quads: Array = []
		var weights: Array = []
		var total := 0.0
		for i in range(N_SLABS):
			var f0: float = float(i) / float(N_SLABS)
			var f1: float = float(i + 1) / float(N_SLABS)
			var h0: float = _wall_hw(f0)
			var h1: float = _wall_hw(f1)
			quads.append(PackedVector2Array([_world(-h0, f0), _world(h0, f0), _world(h1, f1), _world(-h1, f1)]))
			var w: float = pow((h0 + h1) * 0.5, 2.0) * (f1 - f0)
			weights.append(w)
			total += w
		return [quads, weights, maxf(total, 0.0001)]

	## Keep the part of a convex polygon below (keep_below) or above screen-y `y`.
	static func _clip_y(poly: PackedVector2Array, y: float, keep_below: bool) -> PackedVector2Array:
		var out := PackedVector2Array()
		var n := poly.size()
		for i in range(n):
			var a: Vector2 = poly[i]
			var b: Vector2 = poly[(i + 1) % n]
			var a_in: bool = (a.y >= y) == keep_below
			var b_in: bool = (b.y >= y) == keep_below
			if a_in:
				out.append(a)
			if a_in != b_in and absf(b.y - a.y) > 0.00001:
				out.append(a.lerp(b, (y - a.y) / (b.y - a.y)))
		return out

	static func _area(poly: PackedVector2Array) -> float:
		var s := 0.0
		for i in range(poly.size()):
			var a: Vector2 = poly[i]
			var b: Vector2 = poly[(i + 1) % poly.size()]
			s += a.x * b.y - b.x * a.y
		return absf(s) * 0.5

	## Screen-y of a LEVEL liquid surface holding volume fraction `vf` — the beer
	## stays horizontal while the glass tilts (bisects on the submerged volume).
	func _level_y(sl: Array, vf: float) -> float:
		var quads: Array = sl[0]
		var weights: Array = sl[1]
		var total: float = sl[2]
		# PERF fast path (user 11-16 "the view got jumpy/laggy"): an UPRIGHT glass —
		# every pint on the bar, every customer's glass — has a flat level, so walk the
		# cumulative slab volume (48 adds) instead of bisecting with polygon clips
		# (~1,100 clips per call; that was ~10 ms per glass per redraw).
		if absf(tilt_deg) < 0.01:
			var base_y: float = _pivot().y
			if vf <= 0.0:
				return base_y
			if vf >= 1.0:
				return base_y - glass_h
			var target: float = vf * total
			var acc := 0.0
			var n: int = weights.size()
			for i in range(n):
				var w: float = float(weights[i])
				if acc + w >= target:
					var t: float = (target - acc) / maxf(w, 0.000001)
					return base_y - glass_h * (float(i) + t) / float(n)
				acc += w
			return base_y - glass_h
		var lo := INF
		var hi := -INF
		for q in quads:
			for p in (q as PackedVector2Array):
				lo = minf(lo, p.y)
				hi = maxf(hi, p.y)
		if vf <= 0.0:
			return hi
		if vf >= 1.0:
			return lo
		var target: float = vf * total
		for _it in range(24):
			var mid: float = (lo + hi) * 0.5
			var v := 0.0
			for i in range(quads.size()):
				var q: PackedVector2Array = quads[i]
				var a: float = _area(q)
				if a > 0.0001:
					v += float(weights[i]) * _area(_clip_y(q, mid, true)) / a
			if v > target:
				lo = mid      # too much below `mid` → surface sits lower (bigger y)
			else:
				hi = mid
		return (lo + hi) * 0.5

	## Screen-y of the LOW lip at the current tilt — the beer can't stand higher
	## than this without running out over it.
	func lip_y() -> float:
		return maxf(_world(-_wall_hw(1.0), 1.0).y, _world(_wall_hw(1.0), 1.0).y)

	## Fraction of the glass's volume that fits below the low lip at the current
	## tilt (1.0 upright; a shaker pint at 45° holds only about half). Anything
	## above this flows out of the glass.
	func held_fraction() -> float:
		if tilt_deg <= 0.01:
			return 1.0
		var sl := _slabs()
		var quads: Array = sl[0]
		var weights: Array = sl[1]
		var y: float = lip_y()
		var v := 0.0
		for i in range(quads.size()):
			var q: PackedVector2Array = quads[i]
			var a: float = _area(q)
			if a > 0.0001:
				v += float(weights[i]) * _area(_clip_y(q, y, true)) / a
		return clampf(v / float(sl[2]), 0.0, 1.0)

	## Where the tap stream lands. The tap sits over the rim (centre when upright,
	## toward the high lip when tilted, like a bartender aiming at the low wall):
	##   mode "wall"    — hits the low inner wall and RUNS DOWN it → thin foam layer
	##   mode "surface" — plunges straight into the beer → swirl → lots of foam
	## side = 0..1 how much of the fall is a gentle wall run; plunge = drop / height.
	func stream_contact() -> Dictionary:
		var sl := _slabs()
		var y_beer: float = _level_y(sl, clampf(liquid_oz / maxf(capacity_oz, 0.01), 0.0, 1.0))
		var t: float = clampf(tilt_deg / 45.0, 0.0, 1.0)
		var rim_l: Vector2 = _world(-_wall_hw(1.0), 1.0)
		var rim_r: Vector2 = _world(_wall_hw(1.0), 1.0)
		var x: float = lerpf(rim_l.x, rim_r.x, lerpf(0.5, 0.28, t))
		var y_entry: float = lerpf(rim_l.y, rim_r.y, lerpf(0.5, 0.28, t))
		# first crossing of the vertical stream with the right (low) wall, going down
		var y_wall := INF
		var steps := 40
		var prev: Vector2 = _world(_wall_hw(1.0), 1.0)
		for i in range(1, steps + 1):
			var f: float = 1.0 - float(i) / float(steps)
			var cur: Vector2 = _world(_wall_hw(f), f)
			if (prev.x - x) * (cur.x - x) <= 0.0 and absf(cur.x - prev.x) > 0.0001:
				var yy: float = lerpf(prev.y, cur.y, (x - prev.x) / (cur.x - prev.x))
				if yy > y_entry + 2.0:
					y_wall = yy
					break
			prev = cur
		var res := {"x": x, "y_entry": y_entry, "y_beer": y_beer}
		if y_wall < y_beer - 2.0:
			res["mode"] = "wall"
			res["y_hit"] = y_wall
			# a short wall run (beer nearly up to the impact point) is still gentle
			res["side"] = lerpf(0.92, 1.0, clampf((y_beer - y_wall) / (glass_h * 0.12), 0.0, 1.0))
			res["plunge"] = 0.0
		else:
			res["mode"] = "surface"
			res["y_hit"] = y_beer
			# Tilted, the stream meets the beer right at the low wall and rolls in
			# (still gentle); upright it drives straight down the middle (swirl).
			res["side"] = clampf(t * 1.6, 0.0, 0.95)   # plunges only when near upright (< ~14°)
			res["plunge"] = clampf((y_beer - y_entry) / glass_h, 0.0, 1.0)
		return res

	func _draw() -> void:
		if compact:
			_draw_glass(_pivot())
			return
		_draw_glass(_pivot())
		_draw_meter(Vector2(size.x * 0.68, 30.0), "FILL", liquid_oz + foam_oz,
			capacity_oz + 2.0, target_total_lo, target_total_hi, overflow_above,
			beer_color)
		_draw_meter(Vector2(size.x * 0.84, 30.0), "HEAD", foam_oz,
			5.0, target_head_lo, target_head_hi, FOAMY_LINE,
			FOAM_COLOR)
		_draw_tilt_gauge(Vector2(size.x * 0.34, size.y - 22.0))

	# ── The pint glass (tilts about its base) ──
	func _draw_glass(base_center: Vector2) -> void:
		var ang: float = deg_to_rad(tilt_deg)   # tilt to the right
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var pivot: Vector2 = base_center
		var rot := func(local: Vector2) -> Vector2:
			var r: Vector2 = Vector2(local.x * ca - local.y * sa, local.x * sa + local.y * ca)
			return pivot + r
		var gp := func(frac: float, side: float) -> Vector2:
			var hw: float
			if use_custom or real_key != "":
				hw = _hw_at(frac)
			else:
				hw = lerpf(base_hw, top_hw, frac)
				# Nonic's outward bump: a soft bell centred ~82% up the wall.
				if bulge != 0.0:
					hw += bulge * exp(-pow((frac - 0.82) / 0.10, 2.0))
			return rot.call(Vector2(side * hw, -glass_h * frac))

		# Beer + foam stay LEVEL while the glass tilts (real liquid), found by volume.
		var sl := _slabs()
		var cap: float = maxf(capacity_oz, 0.01)
		var y_beer: float = _level_y(sl, clampf(liquid_oz / cap, 0.0, 1.0))
		var y_foam: float = _level_y(sl, clampf((liquid_oz + foam_oz) / cap, 0.0, 1.0))
		_draw_beer_and_foam(sl, y_beer, y_foam)
		if liquid_oz > 0.05:
			_draw_carbonation(gp, y_beer)
		if foam_oz > 0.02:
			_draw_foam_top(sl, y_foam)
		if churn > 0.02 and liquid_oz > 0.2:
			_draw_swirl(y_beer)
		if flowing:
			_draw_stream(y_beer)
		elif drip > 0.0:
			_draw_drips(y_beer)

		# Realistic glass: the Blender-rendered see-through glass (highlights, thick
		# base, rim, foot, handle) laid OVER the beer, pinned to the cavity + tilt.
		var spr: Texture2D = GlassProfiles.sprite(real_key) if real_key != "" else null
		if spr != null:
			var m: Dictionary = GlassProfiles.sprite_meta(real_key)
			var s: float = glass_h / maxf(float(m.get("cavity_h", 1.0)), 1.0)
			draw_set_transform(pivot, ang, Vector2(s, s))
			draw_texture(spr, Vector2(-float(m.get("base_x", 0.0)), -float(m.get("base_y", 0.0))))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		# Coloured glass: the tint sits IN the wall, over the beer seen through it.
		if colorant_color.a > 0.0:
			_draw_tint(gp)

		# Target head band on the glass (translucent green strip near the brim)
		var band_lo: float = minf(_level(target_total_lo), 1.0)
		var band_hi: float = minf(_level(target_total_hi), 1.0)
		if not compact:
			_fill_band(gp, band_lo, band_hi, Color(0.30, 0.85, 0.35, 0.10 if spr != null else 0.16))

		# Player-blown: the same type's real glass, warped onto the blown outline.
		var warped: bool = false
		if spr == null and use_custom and donor_key != "":
			warped = _draw_warped_glass()

		# Overflow: the head domes over the rim, then runs down the outside
		if dome > 0.0 or spill > 0.0:
			_draw_overflow()

		# Drawn outline only when there's no realistic glass at all
		if spr == null and not warped:
			var wall_col: Color = Color(0.85, 0.88, 0.95, 0.9)
			draw_polyline(_wall_pts(gp, -1.0, 0.0, 1.0), wall_col, 3.0, true)
			draw_polyline(_wall_pts(gp, 1.0, 0.0, 1.0), wall_col, 3.0, true)
			draw_line(gp.call(0.0, -1.0), gp.call(0.0, 1.0), wall_col, 3.0, true)
			# Rim
			draw_line(gp.call(1.0, -1.0), gp.call(1.0, 1.0), Color(0.92, 0.95, 1.0, 0.95), 3.0, true)
		# SPILL LINE: tilted, the beer can only rise to the low lip — a dashed level
		# line across the glass shows where it'll start running out.
		if not compact and tilt_deg > 2.0:
			var yl: float = lip_y()
			var xl: float = minf(_world(-_wall_hw(1.0), 1.0).x, _world(_wall_hw(1.0), 1.0).x)
			var xr: float = maxf(_world(-_wall_hw(1.0), 1.0).x, _world(_wall_hw(1.0), 1.0).x)
			var dash_c := Color(1.0, 0.45, 0.35, 0.75)
			var xx: float = xl
			while xx < xr:
				draw_line(Vector2(xx, yl), Vector2(minf(xx + 8.0, xr), yl), dash_c, 2.0)
				xx += 14.0
			draw_string(ThemeDB.fallback_font, Vector2(xr + 6.0, yl + 4.0), "spill line",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, dash_c)
		# "fill line" mark on the right wall
		if not compact:
			var fl: float = _level(capacity_oz - 0.8)
			draw_line(gp.call(fl, 0.7), gp.call(fl, 1.0), Color(0.95, 0.95, 0.6, 0.7), 2.0, true)

		# Heavy foot/stem below the base — tilts with the glass. Purely a "feels
		# substantial" look; the short-pour masking is in the serve score.
		if (has_foot or (foot_height() > 0.0 and spr == null)) and not warped:   # sprites carry their own foot
			var bhw: float = _hw_at(0.0) if (use_custom or real_key != "") else lerpf(base_hw, top_hw, 0.0)
			var stem_w: float = maxf(6.0, bhw * 0.30)
			var stem_h: float = 16.0
			var foot_hw: float = maxf(bhw * 0.95, 24.0)
			var foot_th: float = 10.0
			if real_key != "" and not has_foot:
				# Real stemware: proportions from the Blender models (stem ≈ ⅓ bowl).
				match real_foot:
					"stem":
						stem_w = maxf(3.0, glass_h * 0.018)
						stem_h = glass_h * 0.30
						foot_hw = glass_h * 0.28
					"pedestal":
						stem_w = glass_h * 0.06
						stem_h = glass_h * 0.05
						foot_hw = glass_h * 0.16
					_:
						stem_w = glass_h * 0.07
						stem_h = glass_h * 0.18
						foot_hw = glass_h * 0.19
				foot_th = maxf(5.0, glass_h * 0.025)
			var glass_col := Color(0.85, 0.88, 0.95, 0.5)
			draw_colored_polygon(PackedVector2Array([
				rot.call(Vector2(-stem_w, 0.0)), rot.call(Vector2(stem_w, 0.0)),
				rot.call(Vector2(stem_w, stem_h)), rot.call(Vector2(-stem_w, stem_h))]), glass_col)
			draw_colored_polygon(PackedVector2Array([
				rot.call(Vector2(-foot_hw, stem_h)), rot.call(Vector2(foot_hw, stem_h)),
				rot.call(Vector2(foot_hw, stem_h + foot_th)), rot.call(Vector2(-foot_hw, stem_h + foot_th))]), glass_col)
			draw_line(rot.call(Vector2(-foot_hw, stem_h + foot_th)), rot.call(Vector2(foot_hw, stem_h + foot_th)),
				Color(0.92, 0.95, 1.0, 0.9), 3.0, true)

		# Etched brewery logo — placed where the player put it while blowing.
		if logo_tex != null:
			var lc: Vector2 = gp.call(logo_v, logo_h)   # player's spot, already rotated
			var hw: float = _hw_at(logo_v) if use_custom else lerpf(base_hw, top_hw, logo_v)
			var lw: float = maxf(20.0 * px_scale, hw * 1.4)
			var lh: float = lw * (float(logo_tex.get_height()) / maxf(1.0, float(logo_tex.get_width())))
			draw_set_transform(lc, deg_to_rad(tilt_deg), Vector2.ONE)
			draw_texture_rect(logo_tex, Rect2(-lw * 0.5, -lh * 0.5, lw, lh), false, Color(1, 1, 1, 0.9))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	## Realistic beer + head. Each slab is split at the glass axis into two halves
	## whose WALL vertices are darker/richer (light crosses more beer there) and
	## whose CENTRE vertices glow; everything deepens toward the bottom. The head
	## is a bubble texture, creamy on top and picking up beer colour where it
	## meets the beer.
	func _draw_beer_and_foam(sl: Array, y_beer: float, y_foam: float) -> void:
		# Clarity: clear beer = jewel-like (bright core, dark rich walls, depth);
		# hazy = milky + opaque (lighter, softer, light scatters so little contrast).
		var hz: float = clampf(haze / 0.6, 0.0, 1.0)
		var milky := Color.from_hsv(beer_color.h, beer_color.s * 0.78, minf(1.0, beer_color.v * 1.05 + 0.12))
		# clear: a luminous core (backlit) and walls that deepen toward AMBER (hue
		# nudged orange so pale lagers don't go olive); hazy: flat, pale, opaque.
		var glow := Color.from_hsv(beer_color.h, minf(1.0, beer_color.s * 0.92), minf(1.0, beer_color.v * 1.08 + 0.06)).lerp(milky, 0.72 * hz)
		var rich := Color.from_hsv(fposmod(beer_color.h - 0.035 * (1.0 - hz), 1.0), minf(1.0, beer_color.s * 1.15), beer_color.v * lerpf(0.60, 0.70, hz)).lerp(glow, 0.8 * hz)
		var see_through := 1.0
		var deep := Color.from_hsv(fposmod(beer_color.h - 0.05 * (1.0 - hz), 1.0), minf(1.0, beer_color.s * 1.18), beer_color.v * 0.52).lerp(rich, 0.5 * hz)
		var cloud := haze_texture()
		var drift := Vector2(anim_time * 0.004, -anim_time * 0.010)
		# dark beers (stouts, porters) carry a TAN head; pale beers a white one
		var tan_k: float = clampf((0.55 - beer_color.v) / 0.40, 0.0, 1.0) if beer_color.v < 0.55 else 0.0
		tan_k = maxf(tan_k, clampf((0.30 - beer_color.g) / 0.25, 0.0, 1.0) * 0.8)
		var foam_top := Color(1.0, 0.985, 0.94).lerp(Color(0.86, 0.72, 0.52), tan_k)
		var foam_bot := FOAM_COLOR.lerp(beer_color, 0.32).lerp(Color(0.66, 0.48, 0.30), tan_k)
		var tex := foam_texture()
		# bubble size: fine by default, bigger the more churned / taller the head
		var bubble_div: float = lerpf(95.0, 260.0, foam_coarse) * px_scale
		var anchor := Vector2(_pivot().x, y_foam)   # scale about the head so bubbles don't slide
		for qv in (sl[0] as Array):
			var q: PackedVector2Array = qv
			var c0: Vector2 = (q[0] + q[1]) * 0.5
			var c1: Vector2 = (q[3] + q[2]) * 0.5
			var halves := [
				[PackedVector2Array([q[0], c0, c1, q[3]]), PackedFloat32Array([1.0, 0.0, 0.0, 1.0])],
				[PackedVector2Array([c0, q[1], q[2], c1]), PackedFloat32Array([0.0, 1.0, 1.0, 0.0])],
			]
			for hv in halves:
				var hp: PackedVector2Array = hv[0]
				var he: PackedFloat32Array = hv[1]
				if liquid_oz > 0.001:
					var b: Array = _clip_y_e(hp, he, y_beer, true)
					var bp: PackedVector2Array = b[0]
					var be: PackedFloat32Array = b[1]
					if bp.size() >= 3 and _area(bp) > 0.25:   # skip slivers (triangulation fails on them)
						var cols := PackedColorArray()
						for i in range(bp.size()):
							var col: Color = glow.lerp(rich, pow(be[i], 1.4))
							var depth: float = clampf((bp[i].y - y_beer) / maxf(glass_h, 1.0), 0.0, 1.0)
							var bc: Color = col.lerp(deep, depth * 0.55)
							bc.a = see_through
							cols.append(bc)
						draw_polygon(bp, cols)
						if hz > 0.05:   # suspended yeast / protein: a slow drifting cloud
							var cuv := PackedVector2Array()
							for pt in bp:
								cuv.append(pt / 170.0 + drift)
							draw_polygon(bp, PackedColorArray([Color(milky.r, milky.g, milky.b, 0.58 * hz)]), cuv, cloud)
						if hz < 0.25 and he[0] > 0.5:   # clear: a bright light streak through the beer (left half)
							var lp: Array = _clip_y_e(PackedVector2Array([hp[0].lerp(hp[1], 0.45), hp[0].lerp(hp[1], 0.62), hp[3].lerp(hp[2], 0.62), hp[3].lerp(hp[2], 0.45)]),
								PackedFloat32Array([0, 0, 0, 0]), y_beer, true)
							var lpp: PackedVector2Array = lp[0]
							if lpp.size() >= 3:
								draw_colored_polygon(lpp, Color(1.0, 0.97, 0.85, 0.24 * (1.0 - hz / 0.25)))
				if foam_oz > 0.001 and y_foam < y_beer - 0.5:
					var f1: Array = _clip_y_e(hp, he, y_foam, true)
					var f2: Array = _clip_y_e(f1[0], f1[1], y_beer, false)
					var fp: PackedVector2Array = f2[0]
					var fe: PackedFloat32Array = f2[1]
					if fp.size() >= 3 and _area(fp) > 0.25:
						var fcols := PackedColorArray()
						var uvs := PackedVector2Array()
						for i in range(fp.size()):
							var t: float = clampf((fp[i].y - y_foam) / maxf(y_beer - y_foam, 1.0), 0.0, 1.0)
							var fc: Color = foam_top.lerp(foam_bot, pow(t, 2.2))
							fcols.append(fc.darkened(0.10 * fe[i]))     # a little shade at the walls
							uvs.append((fp[i] - anchor) / bubble_div)
						draw_polygon(fp, fcols, uvs, tex)

	## Convex clip like _clip_y, carrying a per-vertex value (wall factor) along.
	static func _clip_y_e(poly: PackedVector2Array, e: PackedFloat32Array, y: float, keep_below: bool) -> Array:
		var out := PackedVector2Array()
		var oe := PackedFloat32Array()
		var n := poly.size()
		for i in range(n):
			var a: Vector2 = poly[i]
			var b: Vector2 = poly[(i + 1) % n]
			var a_in: bool = (a.y >= y) == keep_below
			var b_in: bool = (b.y >= y) == keep_below
			if a_in:
				out.append(a)
				oe.append(e[i])
			if a_in != b_in and absf(b.y - a.y) > 0.00001:
				var t: float = (y - a.y) / (b.y - a.y)
				out.append(a.lerp(b, t))
				oe.append(lerpf(e[i], e[(i + 1) % n], t))
		return [out, oe]

	## Soft tileable cloud for hazy beer (seamless noise, generated once).
	static var _haze_tex: ImageTexture = null
	static func haze_texture() -> ImageTexture:
		if _haze_tex != null:
			return _haze_tex
		var nz := FastNoiseLite.new()
		nz.seed = 11
		nz.frequency = 0.035
		nz.fractal_octaves = 3
		var img: Image = nz.get_seamless_image(128, 128)
		img.convert(Image.FORMAT_RGBA8)
		# noise → alpha: patchy cloud, white so the vertex colour tints it
		for y in range(img.get_height()):
			for x in range(img.get_width()):
				var v: float = img.get_pixel(x, y).r
				img.set_pixel(x, y, Color(1, 1, 1, clampf((v - 0.25) * 1.6, 0.0, 1.0)))
		_haze_tex = ImageTexture.create_from_image(img)
		return _haze_tex

	## Tileable foam: packed bubbles, each a bright cell with a soft darker rim and
	## a tiny highlight (generated once).
	static var _foam_tex: ImageTexture = null
	static func foam_texture() -> ImageTexture:
		if _foam_tex != null:
			return _foam_tex
		var n := 128
		var lum := PackedFloat32Array()
		lum.resize(n * n)
		lum.fill(0.97)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for k in range(520):
			var cx: float = rng.randf() * n
			var cy: float = rng.randf() * n
			var r: float = rng.randf_range(0.9, 2.6) if k > 30 else rng.randf_range(2.8, 4.2)   # fine, creamy bubbles
			var ri: int = int(ceil(r)) + 1
			for dy in range(-ri, ri + 1):
				for dx in range(-ri, ri + 1):
					var d: float = sqrt(float(dx * dx + dy * dy)) / r
					if d > 1.0:
						continue
					var x: int = posmod(int(cx) + dx, n)
					var y: int = posmod(int(cy) + dy, n)
					var v: float = 1.0 if d < 0.70 else lerpf(1.0, 0.86, (d - 0.70) / 0.30)
					if absf(float(dx) + r * 0.35) < 1.0 and absf(float(dy) + r * 0.35) < 1.0:
						v = 1.06    # specular dot
					lum[y * n + x] = minf(lum[y * n + x], v) if v < 0.95 else maxf(lum[y * n + x], v)
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in range(n):
			for x in range(n):
				var v: float = clampf(lum[y * n + x], 0.0, 1.0)
				img.set_pixel(x, y, Color(v, v, v * 0.985, 1.0))
		_foam_tex = ImageTexture.create_from_image(img)
		return _foam_tex

	## PLAYER-BLOWN glass, realistic: the real Blender sprite of the same glass type
	## (donor_key) is WARPED row by row onto the player's blown outline — its walls,
	## highlights and rim stretch to whatever shape was blown. Below the bowl it
	## keeps the donor's real base/stem, or the snifter's stem + foot when the
	## player added a heavy foot. Returns false if no donor sprite is available.
	func _draw_warped_glass() -> bool:
		var donor: String = donor_key if GlassProfiles.sprite(donor_key) != null else "shaker_pint"
		var tex: Texture2D = GlassProfiles.sprite(donor)
		if tex == null:
			return false
		var m: Dictionary = GlassProfiles.sprite_meta(donor)
		var sw: float = float(m["w"])
		var sh: float = float(m["h"])
		var bx: float = float(m["base_x"])
		var by: float = float(m["base_y"])
		var ch: float = maxf(float(m["cavity_h"]), 1.0)
		var wall: float = float(m.get("wall_px", 6.0))
		var s: float = glass_h / ch                  # sprite px → screen px (all sprites 26 px/cm)
		var white := PackedColorArray([Color.WHITE])
		var n := 40
		for i in range(n):                           # body: wall-to-wall, row by row
			var f0: float = float(i) / float(n)
			var f1: float = float(i + 1) / float(n)
			var d0: float = GlassProfiles.half_width_at(donor, f0) * ch + wall
			var d1: float = GlassProfiles.half_width_at(donor, f1) * ch + wall
			var b0: float = _hw_at(f0) + wall * s
			var b1: float = _hw_at(f1) + wall * s
			draw_polygon(PackedVector2Array([_world(-b0, f0), _world(b0, f0), _world(b1, f1), _world(-b1, f1)]), white,
				PackedVector2Array([Vector2((bx - d0) / sw, (by - f0 * ch) / sh), Vector2((bx + d0) / sw, (by - f0 * ch) / sh),
					Vector2((bx + d1) / sw, (by - f1 * ch) / sh), Vector2((bx - d1) / sw, (by - f1 * ch) / sh)]), tex)
		# rim bead (above the cavity), stretched to the blown rim width
		var d_rim: float = GlassProfiles.half_width_at(donor, 1.0) * ch + wall
		var r_rim: float = (_hw_at(1.0) + wall * s) / maxf(d_rim * s, 0.001)
		var f_top: float = by / ch                   # sprite top as a cavity fraction
		draw_polygon(PackedVector2Array([_world(-bx * s * r_rim, 1.0), _world((sw - bx) * s * r_rim, 1.0),
			_world((sw - bx) * s * r_rim, f_top), _world(-bx * s * r_rim, f_top)]), white,
			PackedVector2Array([Vector2(0, (by - ch) / sh), Vector2(1, (by - ch) / sh), Vector2(1, 0), Vector2(0, 0)]), tex)
		# below the bowl: the donor's base / stem, or a real stem + foot if blown with one
		var bot_key: String = donor
		if has_foot and GlassProfiles.foot(donor) != "stem":
			bot_key = "snifter"
		var bt: Texture2D = GlassProfiles.sprite(bot_key)
		var bm: Dictionary = GlassProfiles.sprite_meta(bot_key)
		if bt != null:
			var bw: float = float(bm["w"])
			var bh: float = float(bm["h"])
			var bbx: float = float(bm["base_x"])
			var bby: float = float(bm["base_y"])
			var bch: float = maxf(float(bm["cavity_h"]), 1.0)
			var bwall: float = float(bm.get("wall_px", 6.0))
			var r_bot := 1.0
			var d_base: float = GlassProfiles.half_width_at(bot_key, 0.0) * bch + bwall
			if GlassProfiles.foot(bot_key) != "stem" and d_base > bwall * 2.0:
				r_bot = (_hw_at(0.0) + wall * s) / maxf(d_base * s, 0.001)   # flat base: match blown width
			var fb: float = -(bh - bby) * s / glass_h                         # sprite bottom as a fraction
			draw_polygon(PackedVector2Array([_world(-bbx * s * r_bot, 0.0), _world((bw - bbx) * s * r_bot, 0.0),
				_world((bw - bbx) * s * r_bot, fb), _world(-bbx * s * r_bot, fb)]), white,
				PackedVector2Array([Vector2(0, bby / bh), Vector2(1, bby / bh), Vector2(1, 1), Vector2(0, 1)]), bt)
		return true

	## Height (px) below the bowl a blown glass's warped base / stem / foot takes.
	func blown_foot_height() -> float:
		return PourMinigame.blown_foot_frac(donor_key, has_foot) * glass_h

	## The tap stream: a falling ribbon from the spout to where it lands. On the
	## wall it turns into a thin sheet running down to the beer (gentle → a thin
	## foam layer); straight onto the beer it punches in and drags bubbles down.
	func _draw_stream(y_beer: float) -> void:
		var c := stream_contact()
		var x: float = c["x"]
		var y_hit: float = c["y_hit"]
		var y_n: float = maxf(6.0, float(c["y_entry"]) - glass_h * 0.38)
		var col := beer_color.lightened(0.28)
		col.a = 0.95
		# spout
		draw_rect(Rect2(x - 9.0, y_n - 18.0, 18.0, 14.0), Color(0.62, 0.64, 0.68))
		draw_rect(Rect2(x - 5.0, y_n - 6.0, 10.0, 6.0), Color(0.48, 0.50, 0.54))
		# falling stream: thins as it accelerates, with a slight wobble
		var left := PackedVector2Array()
		var right := PackedVector2Array()
		var n := 16
		for i in range(n + 1):
			var u: float = float(i) / float(n)
			var y: float = lerpf(y_n, y_hit, u)
			var w: float = lerpf(3.6, 2.0, u) * (1.0 + sputter * 0.6 * absf(sin(anim_time * 31.0 + u * 14.0)))
			var wob: float = sin(anim_time * 23.0 + u * 9.0) * (0.8 + 4.0 * sputter) * u   # a restart sputters
			left.append(Vector2(x - w + wob, y))
			right.append(Vector2(x + w + wob, y))
		right.reverse()
		left.append_array(right)
		draw_colored_polygon(left, col)
		if sputter > 0.0:   # restart splash: droplets spitting off the stream + the landing
			for k in range(10):
				var ph: float = fposmod(anim_time * 3.0 + float(k) * 0.29, 1.0)
				var side_k: float = -1.0 if k % 2 == 0 else 1.0
				var dp := Vector2(x + side_k * (4.0 + 22.0 * ph) * (0.6 + 0.4 * sin(float(k))), y_hit - 30.0 * ph + 60.0 * ph * ph)
				draw_circle(dp, 1.6 * (1.0 - ph) + 0.8, Color(col.r, col.g, col.b, 0.85 * sputter * (1.0 - ph)))
		if str(c["mode"]) == "wall":
			# sheet hugging the low (right) inner wall down to the surface
			var sheet := PackedVector2Array()
			for i in range(41):
				var f: float = 1.0 - float(i) / 40.0
				var p: Vector2 = _world(_wall_hw(f) - 3.5, f)
				if p.y >= y_hit - 1.0 and p.y <= y_beer:
					sheet.append(p)
			if sheet.size() >= 2:
				draw_polyline(sheet, col, 5.0, true)
				# where the sheet slides in: a few tiny bubbles → the thin foam layer
				var end: Vector2 = sheet[sheet.size() - 1]
				for k in range(5):
					var a: float = anim_time * 4.0 + float(k) * 1.3
					draw_circle(end + Vector2(-4.0 - float(k) * 3.0 + sin(a) * 1.5, 1.0 + cos(a)), 1.8, Color(1, 1, 1, 0.75))
		else:
			# plunge: the stream punches below the surface and drags air down
			var depth: float = glass_h * (0.06 + 0.16 * float(c["plunge"])) * (0.5 + churn)
			# never past the bottom of the glass (a shallow pour used to poke out the base)
			depth = minf(depth, maxf(0.0, _floor_below(x, y_beer) - y_beer - 3.0))
			var plunge_col := col
			plunge_col.a = 0.45
			draw_rect(Rect2(x - 2.5, y_beer, 5.0, depth), plunge_col)
			for k in range(6):
				var ph: float = fposmod(anim_time * 2.5 + float(k) / 6.0, 1.0)
				draw_circle(Vector2(x + sin(float(k) * 2.0 + anim_time * 9.0) * 4.0, y_beer + depth * ph),
					1.6 + 1.4 * (1.0 - ph), Color(1, 1, 1, 0.7 * (1.0 - ph)))
			# splash crown at the surface
			for k in range(7):
				var a2: float = PI + PI * float(k) / 6.0
				draw_circle(Vector2(x + cos(a2) * 7.0, y_beer + sin(a2) * 3.0 - 1.0), 2.0, Color(1, 1, 1, 0.8))

	## Screen-y of the inside bottom of the glass straight below (x, y_from): walk
	## down until the point leaves the glass interior (its slab quads).
	func _floor_below(x: float, y_from: float) -> float:
		var quads: Array = _slabs()[0]
		var y: float = y_from
		for i in range(400):
			var inside := false
			for qv in quads:
				if Geometry2D.is_point_in_polygon(Vector2(x, y + 2.0), qv):
					inside = true
					break
			if not inside:
				return y
			y += 2.0
		return y

	## Foam over the brim: a dome above the rim, and — once it spills — foam running
	## down the OUTSIDE of the glass from the low lip (both lips when upright),
	## longer the more has spilled, dripping off the bottom when it gets there.
	func _draw_overflow() -> void:
		var foam_c := FOAM_COLOR.lightened(0.2)
		var up: Vector2 = (_world(0.0, 1.0) - _world(0.0, 0.0)).normalized()
		var rl: Vector2 = _world(-_wall_hw(1.0), 1.0)
		var rr: Vector2 = _world(_wall_hw(1.0), 1.0)
		# Upright the head domes over the whole rim; tilted it just pours off the low lip.
		var upright: float = 1.0 - clampf(tilt_deg / 12.0, 0.0, 1.0)
		var h: float = glass_h * 0.075 * maxf(dome, spill * 0.8) * upright
		if h > 0.5:
			var arc := PackedVector2Array()
			for i in range(17):
				var s: float = float(i) / 16.0
				arc.append(rl.lerp(rr, s) + up * h * sin(PI * s))
			draw_colored_polygon(arc, foam_c)
			for i in range(1, 16, 2):
				var s2: float = float(i) / 16.0
				draw_circle(rl.lerp(rr, s2) + up * h * sin(PI * s2), 2.6, foam_c.lightened(0.15))
		if spill <= 0.0 and spilled_oz < 0.05:
			return
		var sides: Array = [1.0] if tilt_deg > 6.0 else [-1.0, 1.0]   # tilted: the low (right) lip
		var run: float = clampf(0.12 + spilled_oz * 0.22, 0.12, 1.0)  # fraction of the glass height
		# Foam runs white; once the head is gone it's the BEER itself pouring out.
		var run_c: Color = foam_c.lerp(beer_color, clampf(spill_beer, 0.0, 1.0))
		var wcol := Color(run_c.r, run_c.g, run_c.b, 0.55 + 0.4 * spill)
		for sd: float in sides:
			var pts := PackedVector2Array()
			for i in range(25):
				var f: float = 1.0 - run * float(i) / 24.0
				var wob: float = sin(float(i) * 1.3 + sd) * 1.2
				pts.append(_world(sd * (_wall_hw(f) + 5.0 + wob), f))
			draw_polyline(pts, wcol, 4.0 + 3.0 * spill, true)
			for k in range(5):   # blobs sliding down the run
				var ph: float = fposmod(anim_time * 0.6 + float(k) * 0.21, 1.0)
				var f2: float = 1.0 - run * ph
				draw_circle(_world(sd * (_wall_hw(f2) + 5.0), f2), 3.0 + 1.5 * spill * (1.0 - ph), wcol)
			if run >= 0.95 and spill > 0.1:   # reached the bottom: drips fall off
				var base: Vector2 = _world(sd * (_wall_hw(0.0) + 5.0), 0.0)
				for k in range(3):
					var ph2: float = fposmod(anim_time * 1.4 + float(k) * 0.33, 1.0)
					draw_circle(base + Vector2(0, 40.0 * ph2 * ph2), 2.2, Color(wcol.r, wcol.g, wcol.b, wcol.a * (1.0 - ph2)))

	## The tap just shut: a few last drips fall from the spout into the glass.
	func _draw_drips(y_beer: float) -> void:
		var c := stream_contact()
		var x: float = c["x"]
		var y_n: float = maxf(6.0, float(c["y_entry"]) - glass_h * 0.38)
		draw_rect(Rect2(x - 9.0, y_n - 18.0, 18.0, 14.0), Color(0.62, 0.64, 0.68))
		draw_rect(Rect2(x - 5.0, y_n - 6.0, 10.0, 6.0), Color(0.48, 0.50, 0.54))
		var col := beer_color.lightened(0.28)
		var fall: float = float(c["y_hit"]) - y_n
		for k in range(3):
			var t: float = clampf((1.0 - drip) * 1.4 - float(k) * 0.28, 0.0, 1.0)
			if t <= 0.0 or t >= 1.0:
				continue
			draw_circle(Vector2(x, y_n + fall * t * t), 2.4 - float(k) * 0.4, col)

	## Upright (90°) pour → the stream drives ONE vertical churn loop: bubbles are
	## punched DOWN under the stream, curl out along the bottom, RISE back up the
	## far side and roll back in under the head, with a smaller ring still
	## circling around under the impact. Strength = `churn` (builds while
	## plunging, fades after the tap closes).
	func _draw_swirl(y_beer: float) -> void:
		var c := stream_contact()
		var cx: float = c["x"]
		var quads: Array = _slabs()[0]
		var floor_y: float = _floor_below(cx, y_beer)
		var depth: float = minf(glass_h * (0.22 + 0.30 * churn), maxf(floor_y - y_beer - 6.0, 8.0))
		var top: float = y_beer + 4.0
		var bot: float = minf(y_beer + depth, floor_y - 4.0)
		# The loop's width comes from the REAL inside of the glass at its mid depth,
		# so it fits at any tilt / shape (a tilted IPA glass used to put it outside).
		# It turns toward whichever side of the stream has more room.
		var ext := _row_extent(quads, (top + bot) * 0.5, cx)
		var room_r: float = ext.y - cx
		var room_l: float = cx - ext.x
		var side: float = 1.0 if room_r >= room_l else -1.0
		var span: float = maxf(6.0, maxf(room_r, room_l) * 0.85)
		var lx: float = cx + side * span * 0.5              # loop centre, just past the stream
		var lw: float = span * 0.5                          # half-width of the loop
		var lh: float = (bot - top) * 0.5
		var ly: float = (top + bot) * 0.5
		var in_beer := func(pt: Vector2) -> bool:
			if pt.y <= y_beer + 2.0:
				return false
			for qv in quads:
				if Geometry2D.is_point_in_polygon(pt, qv):
					return true
			return false
		# ONE tall loop: down under the stream, out along the bottom, up the far
		# side, back in under the head
		for k in range(2):
			var phase: float = anim_time * (3.4 + float(k) * 0.7) + float(k) * 2.6
			var run := PackedVector2Array()
			for j in range(21):
				var a: float = phase + PI * 1.1 * float(j) / 20.0
				var pt := Vector2(lx - side * lw * cos(a) * (1.0 - 0.25 * float(k)), ly + lh * sin(a) * (1.0 - 0.2 * float(k)))
				if in_beer.call(pt):
					run.append(pt)
				else:                                       # clipped: draw what's inside
					if run.size() >= 2:
						draw_polyline(run, Color(1, 1, 1, 0.40 * churn), 2.0, true)
					run = PackedVector2Array()
			if run.size() >= 2:
				draw_polyline(run, Color(1, 1, 1, 0.40 * churn), 2.0, true)
		# bubbles riding the loop: down the centre, out, up the side, back in
		for k in range(22):
			var u: float = fposmod(anim_time * 0.55 + float(k) * 0.173, 1.0)
			var p2: Vector2
			if u < 0.38:                                    # driven down under the stream
				var t: float = u / 0.38
				p2 = Vector2(cx + side * span * 0.08 * t, lerpf(top, bot, t))
			elif u < 0.50:                                  # curl out along the bottom
				var t2: float = (u - 0.38) / 0.12
				p2 = Vector2(cx + side * span * lerpf(0.08, 0.9, t2), bot - sin(t2 * PI) * 3.0)
			elif u < 0.88:                                  # rise back up the side
				var t3: float = (u - 0.50) / 0.38
				p2 = Vector2(cx + side * span * (0.9 + 0.06 * sin(t3 * 6.0)), lerpf(bot, top, t3))
			else:                                           # roll back in under the head
				var t4: float = (u - 0.88) / 0.12
				p2 = Vector2(cx + side * span * lerpf(0.9, 0.1, t4), top + sin(t4 * PI) * 3.0)
			if in_beer.call(p2):
				draw_circle(p2, 1.3 + 1.6 * fposmod(float(k) * 0.37, 1.0), Color(1, 1, 1, 0.62 * churn))
		# a smaller ring still going around under the impact point
		var rx: float = minf(span * 0.35, minf(room_l, room_r) * 0.8 + span * 0.15)
		var ry: float = rx * 0.30
		var cy: float = y_beer + depth * 0.30
		var ring := PackedVector2Array()
		for j in range(24):
			var a5: float = anim_time * 6.0 + PI * 1.3 * float(j) / 23.0
			var p5 := Vector2(cx + rx * cos(a5), cy + ry * sin(a5))
			if in_beer.call(p5):
				ring.append(p5)
			else:
				if ring.size() >= 2:
					draw_polyline(ring, Color(1, 1, 1, 0.30 * churn), 1.6, true)
				ring = PackedVector2Array()
		if ring.size() >= 2:
			draw_polyline(ring, Color(1, 1, 1, 0.30 * churn), 1.6, true)

	## Left/right inside edges of the glass on the horizontal line `y`, around x0
	## (from the slab quads' edges). Returns Vector2(x_left, x_right).
	func _row_extent(quads: Array, y: float, x0: float) -> Vector2:
		var lo := x0
		var hi := x0
		for qv in quads:
			var q: PackedVector2Array = qv
			for i in range(q.size()):
				var a: Vector2 = q[i]
				var b: Vector2 = q[(i + 1) % q.size()]
				if (a.y - y) * (b.y - y) <= 0.0 and absf(b.y - a.y) > 0.0001:
					var x: float = lerpf(a.x, b.x, (y - a.y) / (b.y - a.y))
					lo = minf(lo, x)
					hi = maxf(hi, x)
		return Vector2(lo, hi)

	## Fine carbonation bubbles streaming up through the beer.
	func _draw_carbonation(gp: Callable, y_beer: float) -> void:
		for k in range(22):
			var side: float = fposmod(float(k) * 0.618, 1.0) * 1.6 - 0.8
			var speed: float = 0.07 + 0.03 * float(k % 3)
			var f: float = fposmod(float(k) * 0.137 + anim_time * speed, 1.0) * 0.97
			var p: Vector2 = gp.call(f, side)
			if p.y > y_beer + 2.0:
				draw_circle(p, (1.0 + 0.5 * float(k % 2)) * px_scale, Color(1, 1, 1, 0.42 * (1.0 - 0.85 * clampf(haze / 0.6, 0.0, 1.0))))   # haze hides bubbles

	## Bubbly top edge on the head (and a fine bead texture), so it reads as foam.
	func _draw_foam_top(sl: Array, y_foam: float) -> void:
		var xmin := INF
		var xmax := -INF
		for qv in (sl[0] as Array):
			var q: PackedVector2Array = qv
			var cut := _clip_y(q, y_foam + 1.5, true)
			for p in cut:
				if absf(p.y - (y_foam + 1.5)) < 0.5:
					xmin = minf(xmin, p.x)
					xmax = maxf(xmax, p.x)
		if xmax - xmin < 6.0 * px_scale:
			return
		var x: float = xmin + 3.0 * px_scale
		var i := 0
		while x < xmax - 3.0 * px_scale:
			var bs: float = lerpf(0.55, 1.45, foam_coarse) * px_scale   # top bubbles match the head's bubble size (+ glass size)
			var r: float = (3.2 + 1.6 * float((i * 7) % 3) / 2.0) * bs
			draw_circle(Vector2(x, y_foam + 2.0 * bs), r, FOAM_COLOR.lightened(0.25))
			x += maxf(7.0 * bs, 0.8)
			i += 1

	## Colorant in the glass wall, by roll pattern (matches the blowing minigame and
	## the Blender glass: feather = colour pooled at the base fading to a clear rim).
	func _draw_tint(gp: Callable) -> void:
		var c := colorant_color
		match pattern_style:
			"feather":
				var n := 14
				for i in range(n):
					var f0: float = float(i) / float(n)
					var f1: float = float(i + 1) / float(n)
					_fill_band(gp, f0, f1, Color(c.r, c.g, c.b, lerpf(0.62, 0.02, (f0 + f1) * 0.5)))
			"streak":
				_fill_band(gp, 0.0, 1.0, Color(c.r, c.g, c.b, 0.08))
				var rng := RandomNumberGenerator.new()
				rng.seed = pattern_seed + 1000
				var count: int = 5 + rng.randi_range(0, 2)
				for s in range(count):
					var x: float = lerpf(-0.85, 0.85, (float(s) + 0.5) / float(count)) + rng.randf_range(-0.06, 0.06)
					var wob: float = rng.randf_range(0.04, 0.10)
					var left := PackedVector2Array()
					var right := PackedVector2Array()
					for j in range(25):
						var f: float = float(j) / 24.0
						var xx: float = clampf(x + sin(f * 6.0 + float(s)) * wob, -0.95, 0.95)
						left.append(gp.call(f, xx - 0.045))
						right.append(gp.call(f, xx + 0.045))
					right.reverse()
					left.append_array(right)
					draw_colored_polygon(left, Color(c.r, c.g, c.b, 0.6))
			"speckle":
				_fill_band(gp, 0.0, 1.0, Color(c.r, c.g, c.b, 0.10))
				var rng2 := RandomNumberGenerator.new()
				rng2.seed = pattern_seed
				var r_px: float = glass_h * 0.012
				for k in range(70):
					var p: Vector2 = gp.call(rng2.randf_range(0.02, 0.98), rng2.randf_range(-0.92, 0.92))
					draw_circle(p, r_px * rng2.randf_range(0.7, 1.6), Color(c.r, c.g, c.b, 0.75))
			_:
				_fill_band(gp, 0.0, 1.0, Color(c.r, c.g, c.b, 0.38))

	## Points down one wall (side = -1 left / +1 right) from frac f0 to f1, sampled
	## so the polygon follows the glass's real (curved/zoned) profile, not a chord.
	func _wall_pts(gp: Callable, side: float, f0: float, f1: float, steps: int = 32) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for i in range(steps + 1):
			pts.append(gp.call(lerpf(f0, f1, float(i) / float(steps)), side))
		return pts

	## Fill a band of the glass between two fracs with a colour — hugs the walls.
	func _fill_band(gp: Callable, f0: float, f1: float, col: Color) -> void:
		var poly: PackedVector2Array = _wall_pts(gp, -1.0, f0, f1)
		poly.append_array(_wall_pts(gp, 1.0, f1, f0))
		draw_colored_polygon(poly, col)

	# ── A vertical meter with a green target band ──
	func _draw_meter(top_left: Vector2, label: String, value: float, vmax: float,
			t_lo: float, t_hi: float, danger_line: float, fill_col: Color) -> void:
		var w: float = 46.0
		var h: float = 300.0
		var x: float = top_left.x
		var y: float = top_left.y + 18.0
		draw_rect(Rect2(x, y, w, h), Color(0.12, 0.12, 0.15, 1.0), true)
		var by0: float = y + h * (1.0 - clampf(t_hi / vmax, 0.0, 1.0))
		var by1: float = y + h * (1.0 - clampf(t_lo / vmax, 0.0, 1.0))
		draw_rect(Rect2(x, by0, w, by1 - by0), Color(0.30, 0.80, 0.35, 0.30), true)
		var dy: float = y + h * (1.0 - clampf(danger_line / vmax, 0.0, 1.0))
		draw_line(Vector2(x, dy), Vector2(x + w, dy), Color(0.9, 0.25, 0.2, 0.8), 2.0)
		var vh: float = h * clampf(value / vmax, 0.0, 1.0)
		var in_band: bool = value >= t_lo and value <= t_hi
		var vcol: Color = fill_col
		if value > danger_line:
			vcol = Color(0.9, 0.3, 0.2)
		elif in_band:
			vcol = Color(0.4, 0.9, 0.45)
		draw_rect(Rect2(x, y + h - vh, w, vh), vcol, true)
		draw_rect(Rect2(x, y, w, h), Color(0.5, 0.5, 0.55, 0.9), false, 2.0)
		var f := ThemeDB.fallback_font
		draw_string(f, Vector2(x - 2, y - 4), label, HORIZONTAL_ALIGNMENT_LEFT, w + 6, 14,
			Color(0.85, 0.85, 0.9))
		draw_string(f, Vector2(x - 2, y + h + 16), "%.1f" % value, HORIZONTAL_ALIGNMENT_CENTER,
			w, 13, Color(0.85, 0.85, 0.9))

	# ── Tilt gauge under the glass ──
	func _draw_tilt_gauge(center: Vector2) -> void:
		var f := ThemeDB.fallback_font
		var txt: String = "Tilt: %d°" % int(round(tilt_deg))
		draw_string(f, center - Vector2(60, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 120, 16,
			Color(0.6, 0.85, 1.0))

# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 90
	set_meta("pad_prompts", {"[R]": "[X]", "[Space]": "[Y]", "[Z]/[C]": "[LB]/[RB]"})   # PadUI: dump X, serve Y, bar pick LB/RB
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_build_ui()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.07, 0.97)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -380; panel.offset_right = 380
	panel.offset_top = -352;  panel.offset_bottom = 352   # room for the bar strip (fits 720)
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)

	_waste_label = Label.new()
	_waste_label.add_theme_font_size_override("font_size", 13)
	_waste_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_waste_label)

	_draw = PourDraw.new()
	_draw.custom_minimum_size = Vector2(740, 374)
	_draw.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_draw)

	_instr_label = Label.new()
	_instr_label.add_theme_font_size_override("font_size", 14)
	_instr_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.75))
	_instr_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_instr_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_instr_label.text = "HOLD [E] to pour  •  let go to stop, hold again to resume (adds foam)  •  [A]/[D] tilt  •  [Space] finish & serve"
	vbox.add_child(_instr_label)

	_result_label = Label.new()
	_result_label.add_theme_font_size_override("font_size", 16)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_label.visible = false
	vbox.add_child(_result_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)
	_done_button = Button.new()
	_done_button.text = "Finish & Serve  [Space]"
	_done_button.custom_minimum_size = Vector2(220, 40)
	_done_button.visible = false
	_done_button.focus_mode = Control.FOCUS_NONE   # keys handled in _input, click-only
	_done_button.pressed.connect(_on_action_button)
	btn_row.add_child(_done_button)

	_dump_button = Button.new()
	_dump_button.text = "Dump & Retry  [R]"
	_dump_button.custom_minimum_size = Vector2(180, 40)
	_dump_button.visible = false
	_dump_button.focus_mode = Control.FOCUS_NONE
	_dump_button.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
	_dump_button.pressed.connect(_dump)
	btn_row.add_child(_dump_button)

	_leave_button = Button.new()
	_leave_button.text = "Leave → glass on bar  [Esc]"
	_leave_button.custom_minimum_size = Vector2(160, 40)
	_leave_button.focus_mode = Control.FOCUS_NONE
	_leave_button.pressed.connect(_leave)
	btn_row.add_child(_leave_button)

	_build_bar_strip(vbox)
	_sync_draw()

# ─── Bar strip (bottom of the screen) ────────────────────────────────────────
# The pints already poured and sitting on the bar, drawn exactly as they were
# poured (same look the in-world bar rail uses), each with its grade underneath —
# so after [Space] serve you can SEE whether that pour worked before the next one.

const BAR_STRIP_H: float = 100.0
const BAR_COUNTER_TOP: float = 70.0      # y of the counter top inside the strip
const BAR_PX_PER_CM: float = 50.0 / 14.3 # a shaker pint ≈ 50 px tall here
const BAR_MAX_SHOWN: int = 10
const GRADE_SHORT: Dictionary = {
	"perfect":   ["Perfect ✓", Color(0.45, 0.95, 0.5)],
	"underpour": ["Short",     Color(1.0, 0.7, 0.3)],
	"overpour":  ["Spilled",   Color(1.0, 0.45, 0.3)],
	"foamy":     ["Too foamy", Color(1.0, 0.7, 0.3)],
	"lively":    ["Generous head", Color(0.75, 0.92, 0.45)],
	"flat":      ["No head",   Color(1.0, 0.7, 0.3)],
}

var _bar_strip: Control = null
var _bar_title: Label = null
var _bar_views: Array = []     # PourDraw (compact) per shown pint
var _bar_tags: Array = []      # Label per shown pint
var _session_pints: Array = [] # fallback if there's no OrderManager: [{look, pour_tag}]
## Picking a pint ON THE BAR to dump it: [Z]/[C] (pad LB/RB) or click it. While one
## is picked, [R] / pad X dumps THAT pint instead of the glass in hand, and
## [Esc] / pad B just un-picks it. -1 = nothing picked (the glass in hand).
var _bar_sel: int = -1
var _bar_shown: Array = []     # pint dicts drawn in the strip, left → right
var _bar_rects: Array = []     # their Rect2s in strip coords (for clicks + highlight)
var _bar_hilite: ReferenceRect = null

func _build_bar_strip(parent: Node) -> void:
	_bar_title = Label.new()
	_bar_title.add_theme_font_size_override("font_size", 11)
	_bar_title.add_theme_color_override("font_color", Color(0.75, 0.68, 0.55))
	parent.add_child(_bar_title)
	_bar_strip = Control.new()
	_bar_strip.custom_minimum_size = Vector2(740, BAR_STRIP_H)
	_bar_strip.clip_contents = true
	_bar_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_bar_strip)
	# the wooden counter the glasses stand on
	var top := ColorRect.new()
	top.color = Color(0.52, 0.33, 0.18)
	top.anchor_right = 1.0
	top.offset_top = BAR_COUNTER_TOP
	top.offset_bottom = BAR_COUNTER_TOP + 4.0
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_strip.add_child(top)
	var front := ColorRect.new()
	front.color = Color(0.36, 0.22, 0.12)
	front.anchor_right = 1.0
	front.offset_top = BAR_COUNTER_TOP + 4.0
	front.offset_bottom = BAR_STRIP_H
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_strip.add_child(front)
	_bar_hilite = ReferenceRect.new()
	_bar_hilite.editor_only = false
	_bar_hilite.border_color = Color(1.0, 0.85, 0.3)
	_bar_hilite.border_width = 2.0
	_bar_hilite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_hilite.visible = false
	_bar_strip.add_child(_bar_hilite)
	_bar_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	_bar_strip.gui_input.connect(_on_bar_strip_input)
	_refresh_bar_strip()

## Click a pint on the strip to pick it (click it again, or empty bar, to un-pick).
func _on_bar_strip_input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		return
	var hit: int = -1
	for i in _bar_rects.size():
		if (_bar_rects[i] as Rect2).grow(4.0).has_point(e.position):
			hit = i
			break
	_bar_sel = -1 if hit == _bar_sel else hit
	_refresh_bar_strip()

## Step the pick along the bar: -1 left, +1 right. Past either end = back to the
## glass in hand (nothing picked).
func _step_bar_sel(dir: int) -> void:
	var n: int = _bar_shown.size()
	if n == 0:
		_bar_sel = -1
	elif _bar_sel < 0:
		_bar_sel = n - 1 if dir < 0 else 0
	else:
		_bar_sel += dir
		if _bar_sel < 0 or _bar_sel >= n:
			_bar_sel = -1
	_refresh_bar_strip()

## Dump the picked pint off the bar (waste; its glass goes to the dishwasher).
func _dump_bar_pint() -> void:
	if _bar_sel < 0 or _bar_sel >= _bar_shown.size():
		return
	var pint: Dictionary = _bar_shown[_bar_sel]
	var oz: float = 0.0
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_method("dump_staged_pint"):
		oz = float(om.dump_staged_pint(pint))
	else:
		var i: int = _session_pints.find(pint)
		if i >= 0:
			_session_pints.remove_at(i)
			oz = float(pint.get("delivered_oz", 0.0))
	if oz > 0.0 or om == null:
		_session_waste_oz += oz
		_serve_slots += 1   # a spot on the bar just opened up
		_refresh_title()
		if _result_label:
			_result_label.text = "Dumped a pint off the bar — %.1f oz wasted (glass to the dishwasher)." % oz
			_result_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
			_result_label.visible = true
	_bar_sel = mini(_bar_sel, _bar_shown.size() - 2)   # pick its neighbour (or nothing)
	_refresh_bar_strip()

## Pints to show: what's really staged on the bar (OrderManager), else this
## session's served glasses. Oldest first, newest last.
func _bar_pints() -> Array:
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_method("staged_pints"):
		return om.staged_pints()
	return _session_pints

func _refresh_bar_strip() -> void:
	if _bar_strip == null:
		return
	var all: Array = _bar_pints()
	var start_i: int = maxi(all.size() - BAR_MAX_SHOWN, 0)
	var shown: Array = all.slice(start_i)
	if _bar_title:
		_bar_title.text = ("ON THE BAR — nothing poured yet" if shown.is_empty()
			else "ON THE BAR — %d pint%s (newest on the right)" % [all.size(), "" if all.size() == 1 else "s"])
	var x: float = 10.0
	var used: int = 0
	_bar_shown.clear()
	_bar_rects.clear()
	var drawable: Array = []
	for p in shown:
		if p.get("look") is Dictionary and not (p.get("look") as Dictionary).is_empty():
			drawable.append(p)
	if _bar_sel >= drawable.size():
		_bar_sel = drawable.size() - 1
	for i in shown.size():
		var pint: Dictionary = shown[i]
		var look: Dictionary = pint.get("look", {}) if pint.get("look") is Dictionary else {}
		if look.is_empty():
			continue   # very old pint with no look snapshot — nothing to draw
		var v: PourDraw = _bar_view(used)
		var lbl: Label = _bar_tags[used]
		used += 1
		_apply_bar_look(v, look, pint)
		var w: float = maxf(56.0, _bar_glass_width(v) + 14.0)
		var foot: float = v.foot_height() if not v.use_custom else v.blown_foot_height()
		v.size = Vector2(w, v.glass_h + foot + 10.0)
		v.position = Vector2(x, BAR_COUNTER_TOP - v.size.y + 2.0)
		v.queue_redraw()
		var tag: String = str(pint.get("pour_tag", ""))
		var g: Array = GRADE_SHORT.get(tag, [tag.capitalize(), Color(0.85, 0.85, 0.85)])
		var newest: bool = i == shown.size() - 1
		lbl.text = ("▲ " if newest else "") + str(g[0])
		lbl.add_theme_color_override("font_color", g[1])
		lbl.modulate.a = 1.0 if newest else 0.65
		lbl.position = Vector2(x - 10.0, BAR_COUNTER_TOP + 8.0)
		lbl.size = Vector2(w + 20.0, 16.0)
		_bar_shown.append(pint)
		_bar_rects.append(Rect2(x, 0.0, w, BAR_STRIP_H))
		x += w + 4.0
	for j in range(used, _bar_views.size()):
		(_bar_views[j] as Control).visible = false
		(_bar_tags[j] as Control).visible = false
	# Highlight the picked pint + say what [R] will do.
	if _bar_hilite:
		_bar_hilite.visible = _bar_sel >= 0 and _bar_sel < _bar_rects.size()
		if _bar_hilite.visible:
			var r: Rect2 = _bar_rects[_bar_sel]
			_bar_hilite.position = r.position + Vector2(-2.0, 1.0)
			_bar_hilite.size = r.size + Vector2(4.0, -2.0)
			_bar_strip.move_child(_bar_hilite, -1)
	if _bar_title and _bar_sel >= 0 and _bar_sel < _bar_shown.size():
		var sp: Dictionary = _bar_shown[_bar_sel]
		_bar_title.text = "ON THE BAR — picked: %s  •  [R] dump it  •  [Esc] back to your glass" % \
			str(sp.get("beer_name", "pint"))

func _bar_view(i: int) -> PourDraw:
	while _bar_views.size() <= i:
		var v := PourDraw.new()
		v.compact = true
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar_strip.add_child(v)
		_bar_views.append(v)
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 11)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar_strip.add_child(l)
		_bar_tags.append(l)
	(_bar_views[i] as Control).visible = true
	(_bar_tags[i] as Control).visible = true
	return _bar_views[i]

## Copy a pint's look onto a strip view, scaled so every glass keeps its true size.
func _apply_bar_look(v: PourDraw, look: Dictionary, pint: Dictionary) -> void:
	for k in look:
		if k != "glass_var":
			v.set(k, look[k])
	var key: String = str(look.get("glass_var", pint.get("glass_id", "shaker_pint"))).trim_prefix("blown:")
	var pour_h: float = maxf(float(look.get("glass_h", 1.0)), 1.0)
	var bar_h: float = clampf(GlassProfiles.h_cm(key) * BAR_PX_PER_CM, 24.0, 62.0)
	var k: float = bar_h / pour_h
	v.glass_h = bar_h
	v.base_hw = float(look.get("base_hw", 52.0)) * k
	v.top_hw = float(look.get("top_hw", 66.0)) * k
	v.bulge = float(look.get("bulge", 0.0)) * k
	v.custom_max_hw = float(look.get("custom_max_hw", 88.0)) * k
	v.tilt_deg = 0.0
	v.flowing = false
	v.churn = 0.0
	v.dome = 0.0
	v.spill = 0.0
	v.spilled_oz = 0.0
	v.anim_time = _anim_time
	v.px_scale = k
	v.foam_oz = float(look.get("foam_oz", 0.0))
	v.liquid_oz = float(look.get("liquid_oz", 0.0))

func _bar_glass_width(v: PourDraw) -> float:
	var m := 0.0
	for i in range(11):
		m = maxf(m, v._wall_hw(float(i) / 10.0))
	var key: String = v.real_key if v.real_key != "" else v.donor_key
	if GlassProfiles.foot(key) == "handle":
		m += v.glass_h * 0.25
	return m * 2.0

# ─── Public API ──────────────────────────────────────────────────────────────

func start(beer_name: String, beer_color: Color, keg_oz: float = 9999.0,
		serve_slots: int = 5, glass_options: Array = [],
		carb_level: float = CARB_BASELINE_VOL) -> void:
	_beer_name = beer_name
	_beer_color = beer_color
	_glass_options = glass_options.duplicate(true)
	_glass_idx = 0
	_keg_oz = maxf(keg_oz, 0.0)
	_keg_dry = _keg_oz <= 0.1
	_serve_slots = maxi(serve_slots, 0)
	_pints_served = 0
	_armed = false
	_carb_level = carb_level
	_carb_foam_mult = clampf(
		1.0 + (_carb_level - CARB_BASELINE_VOL) * CARB_FOAM_SENSITIVITY,
		CARB_FOAM_MULT_MIN, CARB_FOAM_MULT_MAX)
	if _draw:
		_draw.beer_color = beer_color
	get_tree().paused = true
	_reset_glass()   # fresh empty glass + UI
	_refresh_bar_strip()   # pints already sitting on the bar from earlier pours
	if _result_label:
		_result_label.visible = false   # no running feedback yet

# ─── Glass swap ──────────────────────────────────────────────────────────────

## Bring in a fresh empty glass and reset the controls. Used at session start and
## after every served / dumped glass — this is the "swap in a new glass" step.
func _reset_glass() -> void:
	_apply_glass_profile()   # selected glass → silhouette + physics + scoring bands
	_liquid_oz = 0.0
	_foam_oz = 0.0
	_tilt_deg = MAX_TILT_DEG
	_churn = 0.0   # fresh glass, no swirl
	_coarse_oz = 0.0
	_has_poured = false
	_was_flowing = false
	_froth_timer = 0.0
	_drip_timer = 0.0
	_restarts = 0
	_spilled_oz = 0.0
	_spilled_beer_oz = 0.0
	_spilled_foam_oz = 0.0
	_spill_vis = 0.0
	_spill_beer_vis = 0.0
	if _dump_button:
		_dump_button.visible = false   # nothing poured yet in this glass
	if _done_button:
		_done_button.text = "Finish & Serve  [Space]"
		_done_button.visible = not _keg_dry
	_refresh_title()
	if _instr_label:
		if _keg_dry:
			_instr_label.text = "Keg kicked — no beer left. [Esc] leave to swap a fresh keg."
		elif _serve_slots <= 0:
			_instr_label.text = "Bar is full — no room for more pints. [Esc] leave & serve customers to free space."
		elif _clean_total() <= 0:
			_instr_label.text = "No clean glasses at this tap — wash some at the dishwasher. [Esc] leave."
		else:
			var glass_line: String = "Glass: %s" % _selected_glass_name()
			if _glass_options.size() > 1:
				glass_line += "  ([G] change)"
			var carb_line: String = ""
			if _carb_foam_mult >= 1.15:
				carb_line = "  |  🫧 Fizzy beer — foams up fast, tilt more"
			elif _carb_foam_mult <= 0.88:
				carb_line = "  |  Flat-ish beer — pours clean, little head"
			_instr_label.text = ("HOLD [E] pour, let go to stop, hold again to resume (fuller glass = more foam)  •  " +
				"[A]/[D] tilt — straighten as it fills or it spills over the lip (waste)  •  " +
				"[Space] serve  •  [R] dump  •  [Z]/[C] pick a pint on the bar  •  [Esc] leave (glass goes on the bar)    |    %s%s") % [glass_line, carb_line]
	_sync_draw()

func _refresh_title() -> void:
	if _title_label == null:
		return
	var served_txt: String = "  —  %d served" % _pints_served if _pints_served > 0 else ""
	_title_label.text = "Pour: %s  (%s)   |   keg ~%.0f oz  •  bar %d free%s" % [
		_beer_name, _selected_glass_name(), _keg_oz, _serve_slots, served_txt]

# ── Glass selection helpers ──────────────────────────────────────────────────

## Total clean glasses available across all stocked types at this tap.
func _clean_total() -> int:
	var t := 0
	for o in _glass_options:
		t += int(o.get("count", 0))
	return t

func _selected_glass() -> Dictionary:
	if _glass_idx >= 0 and _glass_idx < _glass_options.size():
		return _glass_options[_glass_idx]
	return {}

func _selected_glass_var() -> String:
	return str(_selected_glass().get("var", "shaker_pint"))

func _selected_glass_name() -> String:
	var g := _selected_glass()
	if g.is_empty():
		return "no glass"
	return "%s ×%d" % [str(g.get("name", "Glass")), int(g.get("count", 0))]

## Move selection to the next stocked glass type that still has clean stock.
func _cycle_glass() -> void:
	if _glass_options.size() <= 1:
		return
	for i in range(1, _glass_options.size() + 1):
		var idx: int = (_glass_idx + i) % _glass_options.size()
		if int(_glass_options[idx].get("count", 0)) > 0:
			_glass_idx = idx
			break
	_apply_glass_profile()   # glass changed → swap silhouette + physics live
	_refresh_title()
	_sync_draw()

## Load the selected glass's pour profile — silhouette (drawn shape) + physics
## (pour rate, foam behaviour) + scoring bands. Only the 3 starting glasses have
## a profile; anything else falls back to the shaker (neutral) one. Called every
## time the active glass changes, so each glass truly pours/grades differently.
func _apply_glass_profile() -> void:
	var sel := _selected_glass()
	var gv: String = _selected_glass_var()
	var base_gv: String = gv.trim_prefix("blown:") if gv.begins_with("blown:") else gv
	# Colorant dip (blown glass only) — tint + roll pattern drawn in the wall.
	if _draw:
		var col: Dictionary = sel.get("colorant", {}) if bool(sel.get("blown", false)) else {}
		var metal: String = str(col.get("metal", ""))
		_draw.colorant_color = GlassBlowingMinigame.COLORANT_COLORS.get(metal, Color(0, 0, 0, 0))
		_draw.pattern_style = str(col.get("pattern", ""))
		_draw.pattern_seed = hash(base_gv)
	# Blown glass → use the player's outline + shape-derived physics + real volume.
	if bool(sel.get("blown", false)) and (sel.get("design", {}) as Dictionary).has("widths") \
			and not ((sel["design"] as Dictionary)["widths"] as Array).is_empty():
		_apply_blown_profile(base_gv, sel["design"])
		return

	# Standard glass without a hand-tuned profile → physics derived from its
	# real shape (same rules as a blown glass), at the type's nominal volume.
	if not GLASS_PROFILES.has(base_gv):
		var zones: Array = _recipe_zones(base_gv)
		if not (zones[0] as Array).is_empty():
			_apply_blown_profile(base_gv, {"widths": zones[0], "heights": zones[1],
				"volume_oz": GlassBlowingMinigame.nominal_cap_oz(base_gv)})
			_apply_real_draw(base_gv)
			_calibrate_head_by_height(base_gv)
			return
	_set_hand_tuned_profile(base_gv)
	_calibrate_head_by_height(base_gv)

## HEAD BY HEIGHT (user 11-16: "slightly to almost perfect foam … customers say half a
## glass of foam"). Foam is mostly air: a real 1" head across the top of a 16 oz shaker
## is ~4-5 oz of foam VOLUME, but the old bands called anything over 2.0 oz foamy.
## Grade the head the way a bartender sees it — its HEIGHT in inches at the rim —
## converted through the glass's real Blender cavity into this glass's foam-oz bands,
## so the target band drawn in the pour view and the grade always agree.
const HEAD_IN_FLAT: float = 0.15      # under ~⅛" = no head
const HEAD_IN_LO: float = 0.4         # perfect head starts
const HEAD_IN_HI: float = 1.25        # …and ends (1–1¼" is the classic pint head)
const HEAD_IN_FOAMY: float = 2.0      # 2"+ really is a glass of foam
const TALL_HEAD_GLASSES := ["pilsner", "weizen", "weiss", "tulip", "goblet", "snifter", "stange", "teku"]

func _head_oz_for_inches(key: String, inches: float) -> float:
	var h_cm: float = GlassProfiles.h_cm(key)
	if h_cm <= 0.1:
		return -1.0
	var hf: float = clampf(1.0 - inches * 2.54 / h_cm, 0.0, 1.0)
	return _cap_oz * (1.0 - GlassProfiles.volume_at_height(key, hf))

func _calibrate_head_by_height(key: String) -> void:
	if not GlassProfiles.has_profile(key):
		return   # no real cavity → keep the hand-tuned oz bands
	var tall: bool = false
	for t in TALL_HEAD_GLASSES:
		if key.contains(t):
			tall = true
	var hi_in: float = HEAD_IN_HI + (0.35 if tall else 0.0)
	var foamy_in: float = HEAD_IN_FOAMY + (0.5 if tall else 0.0)
	var flat_oz: float = _head_oz_for_inches(key, HEAD_IN_FLAT)
	var lo_oz: float = _head_oz_for_inches(key, HEAD_IN_LO)
	var hi_oz: float = _head_oz_for_inches(key, hi_in)
	var foamy_oz: float = _head_oz_for_inches(key, foamy_in)
	if lo_oz <= 0.0 or hi_oz <= lo_oz or foamy_oz <= hi_oz:
		return
	_flat = flat_oz
	_th_lo = lo_oz
	_th_hi = hi_oz
	_foamy = foamy_oz
	if _draw:
		_draw.target_head_lo = _th_lo
		_draw.target_head_hi = _th_hi

func _set_hand_tuned_profile(base_gv: String) -> void:
	var p: Dictionary = GLASS_PROFILES.get(base_gv, GLASS_PROFILES["shaker_pint"])
	_cap_oz      = p["cap"]
	_nominal_oz  = float(p["cap"])
	_glass_has_foot = false
	_pour_rate   = p["pour_rate"]
	_foam_up     = p["foam_up"]
	_foam_tilt   = p["foam_tilt"]
	_foam_settle = p["settle"]
	_tt_lo = p["tt_lo"]; _tt_hi = p["tt_hi"]
	_th_lo = p["th_lo"]; _th_hi = p["th_hi"]
	_under = p["under"]; _over = p["over"]
	_foamy = p["foamy"]; _flat = p["flat"]
	# TaproomHospitality EASY CROWD: a more forgiving crowd widens the
	# "perfect" total-volume window either side of the base target.
	var widen: float = _easy_crowd_widen_oz()
	_tt_lo = maxf(0.0, _tt_lo - widen)
	_tt_hi = _tt_hi + widen
	if _draw:
		_draw.use_custom = false
		_draw.logo_tex = null   # default glasses carry no etched logo
		_draw.has_foot = false
		_draw.base_hw = p["base_hw"]
		_draw.top_hw  = p["top_hw"]
		_draw.glass_h = p["glass_h"]
		_draw.bulge   = p["bulge"]
	_apply_real_draw(base_gv)

## Draw a standard glass from its REAL Blender-modelled cavity (GlassProfiles),
## fitted to the pour view with true proportions. Physics stay as already set.
func _apply_real_draw(base_gv: String) -> void:
	if _draw == null:
		return
	if not GlassProfiles.has_profile(base_gv):
		_draw.real_key = ""
		return
	_draw.use_custom = false
	_draw.real_key = base_gv
	_draw.donor_key = ""
	_draw.real_foot = GlassProfiles.foot(base_gv)
	_draw.glass_h = fit_glass_h(base_gv)

## Drawn cavity height (px) for a standard glass in the pour view: true
## proportions, sized so the widest wall + bowl + its real foot fit when tilted.
static func fit_glass_h(base_gv: String) -> float:
	const FIT_BUDGET := 335.0    # (widest half-width + height) that fits when tilted
	var mr: float = GlassProfiles.max_half_width(base_gv)
	var foot_frac: float = 0.0
	match GlassProfiles.foot(base_gv):
		"stem": foot_frac = 0.325
		"pedestal": foot_frac = 0.075
		"ridged", "stout": foot_frac = 0.205
	var sm: Dictionary = GlassProfiles.sprite_meta(base_gv)
	if not sm.is_empty():
		foot_frac = (float(sm["h"]) - float(sm["base_y"])) / maxf(float(sm["cavity_h"]), 1.0)
	return minf(322.0, FIT_BUDGET / (1.0 + mr + foot_frac))

## Fraction of the cavity height a BLOWN glass's warped base / stem / foot adds
## below the bowl (from the donor sprite, or the snifter's stem when blown with a foot).
static func blown_foot_frac(base_gv: String, with_foot: bool) -> float:
	var donor: String = base_gv if GlassProfiles.sprite(base_gv) != null else "shaker_pint"
	var key: String = donor
	if with_foot and GlassProfiles.foot(donor) != "stem":
		key = "snifter"
	var m: Dictionary = GlassProfiles.sprite_meta(key)
	var dm: Dictionary = GlassProfiles.sprite_meta(donor)
	if m.is_empty() or dm.is_empty():
		return 0.0
	# bottom px in the donor's scale (all sprites share 26 px/cm)
	return (float(m["h"]) - float(m["base_y"])) / maxf(float(dm["cavity_h"]), 1.0)

## The crafting recipe's blow-target zones for a glass type: [widths, heights].
func _recipe_zones(base_gv: String) -> Array:
	for r in CraftingRecipeDatabase.glass_shape_recipes():
		if str(r.output) == base_gv:
			return [r.target_widths, r.target_heights]
	return [[], []]

## Build the pour tuning from a BLOWN glass's shape: capacity = the glass's real
## volume; foam/settle/rate derived from the silhouette (narrow rim → foamier,
## wide bulge → catches/settles foam, dips/angles → trickier); scoring bands
## scale to the actual capacity. _nominal_oz stays the TYPE's perfect volume so
## the serve can tell an undersized/oversized glass from a proper one.
func _apply_blown_profile(base_gv: String, design: Dictionary) -> void:
	var widths: Array = design.get("widths", [])
	var heights: Array = design.get("heights", [])
	var vol: float = float(design.get("volume_oz", 16.0))
	# The TYPE's perfect volume: hand-tuned profile cap, else the blow table's nominal.
	_nominal_oz = float((GLASS_PROFILES[base_gv] as Dictionary)["cap"]) if GLASS_PROFILES.has(base_gv) \
		else GlassBlowingMinigame.nominal_cap_oz(base_gv)
	_cap_oz = maxf(vol, 2.0)
	_glass_has_foot = bool(design.get("has_foot", false))
	if _draw:
		_draw.has_foot = _glass_has_foot

	var rim_w: float = float(widths[0]) if widths.size() > 0 else 0.6   # idx 0 = rim
	var avg_w := 0.0
	var max_w := 0.0
	for w in widths:
		avg_w += float(w)
		max_w = maxf(max_w, float(w))
	avg_w /= maxf(1.0, float(widths.size()))
	# "wobble" = non-monotonic width changes (dips/angles) → trickier pour.
	var wobble := 0.0
	for i in range(1, widths.size()):
		wobble += absf(float(widths[i]) - float(widths[i - 1]))

	_foam_up = clampf(lerpf(0.62, 0.40, rim_w) + wobble * 0.12, 0.35, 0.80)  # narrow rim / wobble → foamier
	_foam_tilt = 0.06
	_foam_settle = clampf(0.12 + (max_w - rim_w) * 0.30, 0.10, 0.30)         # bulge above rim → settles faster
	_pour_rate = clampf(lerpf(1.8, 2.4, avg_w), 1.6, 2.6)
	# Scoring bands scale to the glass's real capacity.
	_tt_lo = _cap_oz * 0.90; _tt_hi = _cap_oz * 1.02
	_th_lo = 1.0; _th_hi = maxf(1.8, _cap_oz * 0.16)
	_under = _cap_oz * 0.84; _over = _cap_oz * 1.10
	_foamy = maxf(2.6, _cap_oz * 0.22); _flat = 0.5
	# TaproomHospitality EASY CROWD: same widening as the standard profiles.
	var widen: float = _easy_crowd_widen_oz()
	_tt_lo = maxf(0.0, _tt_lo - widen)
	_tt_hi = _tt_hi + widen
	if _draw:
		_draw.real_key = ""
		_draw.real_foot = ""
		_draw.use_custom = true
		_draw.donor_key = base_gv if GlassProfiles.sprite(base_gv) != null else ""
		_draw.custom_widths = widths
		_draw.custom_heights = heights
		# Fit the glass to the pour area (leaving room for the 45° tilt + the meters)
		# while keeping the EXACT blown proportions — so wide, narrow, or tall glasses
		# all read true-to-shape. Blow space: half-width `max_w`·110 over a 300 height.
		const FIT_BUDGET := 335.0    # (widest half-width + height) that fits when tilted
		const MAX_SCALE := 0.85      # cap so a small glass doesn't fill the whole view
		var s: float = clampf(FIT_BUDGET / (max_w * 110.0 + 300.0 * (1.0 + blown_foot_frac(base_gv, _glass_has_foot))), 0.1, MAX_SCALE)
		_draw.custom_max_hw = s * 110.0
		_draw.glass_h = s * 300.0
		_draw.logo_tex = null
	# Render the etched brewery logo onto the glass (async — needs a rasterize),
	# placed where the player positioned it while blowing. The blow minigame's glass
	# is 300px tall (top→bottom) and ±110px wide from centre; ox/oy are the drag
	# offset from the body centre (0.45 down from the rim).
	var etch: Dictionary = _selected_glass().get("etch", {})
	if str(etch.get("mode", "none")) != "none":
		var ox: float = float(etch.get("ox", 0.0))
		var oy: float = float(etch.get("oy", 0.0))
		if _draw:
			_draw.logo_v = clampf(0.55 - oy / 300.0, 0.06, 0.94)   # 0 base … 1 rim
			_draw.logo_h = clampf(ox / 110.0, -0.9, 0.9)
		_render_pour_logo(etch)

## Rasterize the player's vinyl brewery logo and set it on the pour glass EMBOSSED
## in the clear glass (GlassRelief — raised relief, no colour), matching the
## blowing minigame. Async; a no-op if there's no brewery logo.
func _render_pour_logo(_etch: Dictionary) -> void:
	var gm = get_node_or_null("/root/GameManager")
	var logo_dict: Dictionary = gm.brewery_logo if gm else {}
	if logo_dict == null or logo_dict.is_empty():
		return
	var raw = await LiveryLogoLibrary.rasterize(logo_dict)
	if _closed or _draw == null or not is_instance_valid(self):
		return
	_draw.logo_tex = GlassRelief.make(raw)
	_draw.queue_redraw()

## Point selection at the first type that still has clean stock (after one is used up).
func _ensure_valid_glass() -> void:
	if int(_selected_glass().get("count", 0)) > 0:
		return
	for i in range(_glass_options.size()):
		if int(_glass_options[i].get("count", 0)) > 0:
			_glass_idx = i
			return

# ─── Frame loop ──────────────────────────────────────────────────────────────

## Seconds of customer patience burned per real second spent at the tap. 1.0 =
## time at the tap counts 1:1 against everyone waiting to be served.
const SERVICE_TIME_SCALE: float = 1.0

## Bleed patience from all seated, waiting customers while the pour screen is open.
func _tick_service_clock(delta: float) -> void:
	var t: float = delta * SERVICE_TIME_SCALE
	for c in get_tree().get_nodes_in_group("customers"):
		if is_instance_valid(c) and c.has_method("advance_wait"):
			c.advance_wait(t)

func _process(delta: float) -> void:
	if _closed:
		return

	# While the player is parked at this tap, seated customers KEEP losing patience.
	# That's the cost of dawdling — pouring slowly or waiting for the foam to settle
	# eats into service time, so the player must judge wait-vs-dump-vs-serve-foamy.
	_tick_service_clock(delta)

	# Tilt steering: left/A straightens toward 0°, right/D tilts toward 45°.
	var steer: float = 0.0
	if Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
		steer -= 1.0
	if Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
		steer += 1.0
	_tilt_deg = clampf(_tilt_deg + steer * TILT_SPEED_DEG * delta, 0.0, MAX_TILT_DEG)

	_anim_time += delta
	# Foam slowly settles into liquid whether or not we're pouring.
	if _foam_oz > 0.0:
		# a thin layer of foam lingers (real heads collapse fastest when tall), so
		# a pour down the side keeps its thin layer instead of settling to nothing
		var settle: float = minf(_foam_settle * clampf(_foam_oz / 1.2, 0.12, 1.0) * delta, _foam_oz)
		_foam_oz -= settle
		_liquid_oz += settle
		# big churned bubbles pop first, and the rest slowly break down finer
		_coarse_oz = clampf(_coarse_oz - settle * 1.8 - _coarse_oz * 0.15 * delta, 0.0, _foam_oz)

	# The [E] press that OPENED the screen doesn't count as pouring — wait until
	# the player lets go once, then HOLD [E] to pour for real.
	var holding: bool = Input.is_action_pressed("interact")
	if not _armed:
		if not holding:
			_armed = true
		_sync_draw()
		return

	# How full the glass is right now (0 empty … 1 brim) — stop/start foam scales with it.
	var fill_frac: float = clampf((_liquid_oz + _foam_oz) / maxf(_cap_oz, 0.01), 0.0, 1.0)
	# Rising edge — beer starts flowing. RESTARTING (after the first pour) splashes
	# the surface: an instant foam burst + a short extra-frothy spell. The beer
	# already in the glass STAYS; the more of it there is, the bigger the splash.
	if holding and not _was_flowing:
		if _has_poured:
			_restarts += 1
			var burst: float = RESTART_FOAM_BURST_OZ \
				* lerpf(RESTART_FILL_MIN, RESTART_FILL_MAX, fill_frac) \
				* (1.0 + RESTART_ESCALATE * float(_restarts - 1)) * _carb_foam_mult
			_foam_oz += burst
			_coarse_oz += burst   # a splash makes big loose bubbles
			_froth_timer = RESTART_FROTH_SEC
			_froth_strength = lerpf(0.5, 1.5, fill_frac)
	# Falling edge — the tap shuts: its last sputter drips + splashes in (more head).
	if not holding and _was_flowing and _has_poured and not _keg_dry:
		var drip: float = STOP_DRIP_FOAM_OZ * lerpf(STOP_FILL_MIN, STOP_FILL_MAX, fill_frac) * _carb_foam_mult
		_foam_oz += drip
		_coarse_oz += drip
		_drip_timer = STOP_DRIP_SEC
	if _drip_timer > 0.0:
		_drip_timer = maxf(_drip_timer - delta, 0.0)
	_was_flowing = holding

	if _froth_timer > 0.0:
		_froth_timer = maxf(_froth_timer - delta, 0.0)

	# Pour while holding [E]. Releasing only PAUSES (press [E] again to top off).
	# You can never pour more than is left in the keg, nor past the brim.
	_flowing_now = false
	_plunging = false
	if holding and not _keg_dry:
		var cur_total: float = _liquid_oz + _foam_oz
		# only the keg limits the tap now — past the brim it spills (see _spill)
		var headroom: float = _keg_oz - cur_total - _spilled_oz
		if headroom > 0.001:
			if not _has_poured and _dump_button:
				_dump_button.visible = true   # there's now beer that could be dumped
			_has_poured = true
			var add: float = minf(_effective_pour_rate() * delta, headroom)
			# Where does the stream land? Wall run (side 1) = gentle, thin foam layer;
			# plunge into the beer (side 0) = swirl that builds + whips up the head.
			var contact: Dictionary = _stream_contact()
			var side: float = float(contact.get("side", _tilt_deg / MAX_TILT_DEG))
			var plunge: float = float(contact.get("plunge", 0.0))
			_plunging = side < 0.5
			if _plunging:
				_churn = minf(1.0, _churn + (CHURN_BUILD_PER_SEC + CHURN_DROP_BONUS * plunge) * (1.0 - side) * delta)
			var upright_split: float = _foam_up * lerpf(CHURN_SPLIT_MIN, CHURN_SPLIT_MAX, _churn)
			var foam_split: float = lerpf(upright_split, _foam_tilt, side)
			if _froth_timer > 0.0:
				foam_split = clampf(foam_split + RESTART_FROTH_BONUS * _froth_strength, 0.0, 1.0)
			# Fizzier beer foams up more at the SAME tilt — good technique still
			# tames it, it just takes a bit more tilt discipline (see start()).
			foam_split = clampf(foam_split * _carb_foam_mult, 0.0, 1.0)
			_foam_oz += add * foam_split
			_coarse_oz += add * foam_split * (1.0 - side)   # plunged foam = big bubbles; wall foam = fine
			_liquid_oz += add * (1.0 - foam_split)
			_flowing_now = true

	# The swirl fades once the stream stops plunging, but while it spins it keeps
	# whipping beer into foam (that's the extra head an upright pour gives).
	if not _plunging:
		_churn = maxf(0.0, _churn - CHURN_DECAY_PER_SEC * delta)
	if _churn > 0.0 and _liquid_oz > 0.0:
		var whip: float = minf(_liquid_oz, _churn * SWIRL_FOAM_OZ_PER_SEC * _carb_foam_mult * delta)
		_liquid_oz -= whip
		_foam_oz += whip
		_coarse_oz += whip
	_spill(delta)

	_sync_draw()

func _input(event: InputEvent) -> void:
	if _closed:
		return
	# Holding-to-pour is polled in _process; here we handle the discrete actions.
	# [Z]/[C] or pad LB/RB → pick a pint already on the bar (to dump it).
	var pick_dir: int = 0
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Z: pick_dir = -1
		elif event.keycode == KEY_C: pick_dir = 1
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER: pick_dir = -1
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER: pick_dir = 1
	if pick_dir != 0:
		_step_bar_sel(pick_dir)
		get_viewport().set_input_as_handled()
		return
	# A bar pint is picked: [R]/pad X dumps IT; [Esc]/pad B un-picks (doesn't leave).
	if _bar_sel >= 0:
		if _is_dump_key(event):
			_dump_bar_pint()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("ui_cancel"):
			_bar_sel = -1
			_refresh_bar_strip()
			get_viewport().set_input_as_handled()
			return
	if _has_poured and _handle_dump_key(event):
		get_viewport().set_input_as_handled()
		return
	# [G] → cycle which glass type to use (only matters with >1 stocked). LOCKED
	# once beer has started flowing into this glass — finish/dump for a fresh one.
	if event is InputEventKey and event.pressed and event.keycode == KEY_G and not event.echo:
		if _has_poured:
			if _result_label:
				_result_label.text = "Glass locked — you've started pouring. [Space] serve or [R] dump for a fresh glass."
				_result_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
				_result_label.visible = true
		elif _glass_options.size() > 1:
			_cycle_glass()
		get_viewport().set_input_as_handled()
		return
	# [Space]/Enter (pad Y) → serve THIS glass and swap in a fresh empty one.
	# ui_accept ALSO contains E and pad A (project input map) — those are the POUR
	# button here, so they must never serve. Otherwise pressing E/A to resume a
	# paused pour served the glass instead (that's why stop-and-start never worked).
	var serve_pressed: bool = (event.is_action_pressed("ui_accept") and not event.is_echo() \
			and not event.is_action("interact")) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y)
	if serve_pressed:
		if _has_poured:
			_serve()
			get_viewport().set_input_as_handled()
		return
	# [Esc] → leave the pour station entirely.
	if event.is_action_pressed("ui_cancel"):
		_leave()
		get_viewport().set_input_as_handled()

## [R] / X / Dump button — wastes the current glass, then a fresh glass comes in.
func _handle_dump_key(event: InputEvent) -> bool:
	if _is_dump_key(event):
		_dump()
		return true
	return false

func _is_dump_key(event: InputEvent) -> bool:
	return (event is InputEventKey and event.pressed and event.keycode == KEY_R and not event.echo) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X)

## Throw the current glass away: the volume still comes out of the keg (no sale),
## then a fresh empty glass swaps in so the player can pour again.
func _dump() -> void:
	if not _has_poured:
		return
	var wasted: float = _liquid_oz + _foam_oz + _spilled_oz
	_report_waste(_spilled_beer_oz, _spilled_foam_oz, _liquid_oz + _foam_oz)
	if wasted > 0.0:
		pour_dumped.emit(wasted)
		# TaproomProduction Efficiency skill tree: less beer lost per pour,
		# even the ones that get dumped.
		_keg_oz = maxf(_keg_oz - wasted * _keg_draw_fraction(), 0.0)
	if _result_label:
		_result_label.text = "Last glass dumped — %.1f oz wasted (no sale)." % wasted
		_result_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		_result_label.visible = true
	_after_glass()

## Serve the current glass: stage the pint (keg pays out), then swap a fresh glass.
func _serve() -> void:
	if not _has_poured:
		return
	# Bar's at capacity — can't set another pint down. Keep the glass; the player
	# must leave and serve customers (or dump) to free up the bar.
	if _serve_slots <= 0:
		if _result_label:
			_result_label.text = "Bar is full — serve customers first, or [R] dump / [Esc] leave."
			_result_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.3))
			_result_label.visible = true
		return
	# Out of clean glasses — can't serve. Wash some at the dishwasher.
	if _clean_total() <= 0:
		if _result_label:
			_result_label.text = "No clean glasses — wash some at the dishwasher (or [R] dump / [Esc] leave)."
			_result_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.3))
			_result_label.visible = true
		return
	_ensure_valid_glass()
	var glass_var: String = _selected_glass_var()
	var total: float = _liquid_oz + _foam_oz
	var foam_pct: float = (_foam_oz / total) if total > 0.0 else 0.0
	var tag: String = _grade()
	pour_complete.emit({
		"completed":   true,
		"oz":          total,
		"liquid_oz":   _liquid_oz,
		"foam_oz":     _foam_oz,
		"foam_pct":    foam_pct,
		"pour_tag":    tag,
		"glass_id":    glass_var,
		"delivered_oz": total,       # actual beer in the glass (drives volume penalty)
		"nominal_oz":  _nominal_oz,   # the glass type's expected "perfect" volume
		"has_foot":    _glass_has_foot,  # heavy foot hides a short pour from customers
		"spilled_oz":  _spilled_oz,      # ran over the lip (waste, reported separately)
		"spilled_beer_oz": _spilled_beer_oz,
		"spilled_foam_oz": _spilled_foam_oz,
		"look":        _look_snapshot(),  # how this pint LOOKS (the bar draws it the same way)
	})
	# Show it on the bar strip at the bottom (the tap staged it synchronously above).
	_session_pints.append({"look": _look_snapshot(), "pour_tag": tag})
	_refresh_bar_strip()
	# TaproomProduction Quantity skill tree: chance of +1 bonus pour per keg —
	# this pour doesn't draw from the keg at all.
	var _qty_pct: float = _skill_percent("QUANTITY")
	if _qty_pct > 0.0 and randf() < _qty_pct / 100.0:
		print("[PourMinigame] TaproomProduction Quantity bonus: free pour")
	else:
		# TaproomProduction Efficiency skill tree: less beer lost per pour.
		_keg_oz = maxf(_keg_oz - total * _keg_draw_fraction(), 0.0)
	# what ran down the side left the keg too — it's waste, not a sale
	_report_waste(_spilled_beer_oz, _spilled_foam_oz, 0.0)
	if _spilled_oz > 0.01:
		pour_dumped.emit(_spilled_oz)
		_keg_oz = maxf(_keg_oz - _spilled_oz * _keg_draw_fraction(), 0.0)
	_serve_slots -= 1
	_pints_served += 1
	# Consume one clean glass of the chosen type.
	var sel := _selected_glass()
	if not sel.is_empty():
		sel["count"] = maxi(int(sel.get("count", 0)) - 1, 0)
	_flash_grade(tag)
	_after_glass()
	_ensure_valid_glass()

## Show the just-served glass's grade as running feedback.
func _flash_grade(tag: String) -> void:
	var col: Color = Color(0.45, 0.9, 0.5)
	var msg: String = ""
	match tag:
		"perfect":   msg = "Perfect pour! Clean head, full glass."; col = Color(0.45, 0.95, 0.5)
		"underpour": msg = "Short pour — that glass looked half-empty."; col = Color(1.0, 0.7, 0.3)
		"overpour":  msg = "Overpoured — spillage wasted."; col = Color(1.0, 0.45, 0.3)
		"foamy":     msg = "Too much head — looked like less beer."; col = Color(1.0, 0.7, 0.3)
		"lively":    msg = "Generous head — a touch over, still a great pour."; col = Color(0.75, 0.92, 0.45)
		"flat":      msg = "No head — sloppy, no craftsmanship."; col = Color(1.0, 0.7, 0.3)
	if _result_label:
		_result_label.text = "Served #%d: %s  (%.1f oz beer + %.1f oz head)" % [
			_pints_served, msg, _liquid_oz, _foam_oz]
		if _spilled_oz > 0.05:
			_result_label.text += "  —  spilled %.1f oz (beer %.1f · foam %.1f)" % [
				_spilled_oz, _spilled_beer_oz, _spilled_foam_oz]
		_result_label.add_theme_color_override("font_color", col)
		_result_label.visible = true

## After a glass is served or dumped: update keg-dry state and bring in a fresh glass.
func _after_glass() -> void:
	_keg_dry = _keg_oz <= 0.1
	_reset_glass()   # note: _reset_glass leaves _result_label as-is (running feedback)

## Click handler for the Finish & Serve button (keys handled in _input).
func _on_action_button() -> void:
	if _has_poured:
		_serve()

# ─── Resolve the pour ────────────────────────────────────────────────────────

## Map the glass state to a pour_tag (ServeScore vocabulary + "foamy").
func _grade() -> String:
	var total: float = _liquid_oz + _foam_oz
	if total >= _over or _spilled_oz >= SPILL_OVERPOUR_OZ:
		return "overpour"
	if total < _under:
		return "underpour"
	if _foam_oz >= _foamy:
		return "foamy"
	if _foam_oz < _flat:
		return "flat"
	if total >= _tt_lo and total <= _tt_hi \
			and _foam_oz >= _th_lo and _foam_oz <= _th_hi:
		return "perfect"
	# TaproomProduction Quality skill tree: chance of a perfect pour anyway —
	# only for a pour that actually landed in the glass, not an over/underpour.
	if _roll_quality():
		return "perfect"
	# Inside the glass but outside the ideal band — gentle miss. A head a touch over
	# the band is a GENEROUS pour (still a good beer), not "a glass of foam".
	if _foam_oz > _th_hi:
		return "lively"
	if _foam_oz < _th_lo:
		return "flat"
	return "underpour"

## Leave the pour station. Any beer sitting in the current glass has already left
## the keg, so it's wasted (no sale). Emits a not-completed result so the tap knows
## the session is over.
func _leave() -> void:
	if _closed:
		return
	# Leaving (Esc / pad B / button) with beer in the glass PUTS IT ON THE BAR as
	# it is — the player can serve it or dump it later. Only if there's no room on
	# the bar (or no clean glass to count it against) is it thrown away.
	if _has_poured and _liquid_oz + _foam_oz > 0.05 and _serve_slots > 0 and _clean_total() > 0:
		_serve()
	_closed = true
	# Beer in the glass AND anything spilled from it left the keg — all waste.
	# (Spills used to be dropped here, so walking away hid them from the keg.)
	var wasted: float = _liquid_oz + _foam_oz + _spilled_oz
	_report_waste(_spilled_beer_oz, _spilled_foam_oz, _liquid_oz + _foam_oz)
	if wasted > 0.0:
		pour_dumped.emit(wasted)
	pour_complete.emit({"completed": false})
	_close()

func _close() -> void:
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	queue_free()

## The beer's real look: colour from its SRM (replaces the brand colour when
## known) and its haze / turbidity (0 brilliant-clear … 1 murky), which changes
## how the beer is drawn — filtered beer glows, hazy beer goes milky + opaque.
func set_beer_look(srm: float, haze: float) -> void:
	if _draw == null:
		return
	if srm > 0.5:
		_draw.beer_color = BarPintRail._srm_to_color(srm)
	_draw.haze = clampf(haze, 0.0, 1.0)
	_draw.queue_redraw()

## How the glass of beer looks right now — everything PourDraw needs to draw it
## again (the bar pint rail redraws served pints from this, in compact mode).
func _look_snapshot() -> Dictionary:
	if _draw == null:
		return {}
	var d := {}
	for k in ["liquid_oz", "foam_oz", "capacity_oz", "beer_color", "haze", "glass_h", "base_hw", "top_hw",
			"bulge", "use_custom", "custom_widths", "custom_heights", "custom_max_hw", "has_foot", "real_key",
			"real_foot", "donor_key", "colorant_color", "pattern_style", "pattern_seed", "foam_coarse",
			"logo_tex", "logo_v", "logo_h"]:
		var v = _draw.get(k)
		d[k] = v.duplicate() if v is Array else v
	d["glass_var"] = _selected_glass_var().trim_prefix("blown:")
	return d

## How much the glass can hold RIGHT NOW without spilling: the volume below the
## low lip at the current tilt (PourDraw.held_fraction), plus the little dome a
## head can stand above the rim when the glass is upright.
func _held_oz() -> float:
	var t: float = clampf(_tilt_deg / MAX_TILT_DEG, 0.0, 1.0)
	var dome_oz: float = _cap_oz * (DOME_FRAC - 1.0) * (1.0 - t)
	if _draw == null:
		return _cap_oz + dome_oz
	_draw.tilt_deg = _tilt_deg
	_draw.capacity_oz = _cap_oz
	return _cap_oz * _draw.held_fraction() + dome_oz

## Anything above what the glass can hold at this tilt FLOWS OUT over the low lip:
## foam first (it's on top), then the beer itself. Tilting a full glass dumps beer;
## pouring a tilted glass past its spill line runs it straight out. It flows (not
## instant) so you see it pour off and can straighten up to save the rest. All of
## it is waste — tracked split into foam and beer.
func _spill(delta: float) -> void:
	var excess: float = _liquid_oz + _foam_oz - _held_oz()
	if excess > 0.0005:
		var amt: float = minf(excess, maxf(excess * SPILL_FLOW_PER_SEC, SPILL_MIN_OZ_PER_SEC) * delta)
		var f: float = minf(amt, _foam_oz)
		_foam_oz -= f
		_coarse_oz = minf(_coarse_oz, _foam_oz)
		var b: float = minf(amt - f, _liquid_oz)
		_liquid_oz -= b
		_spilled_foam_oz += f
		_spilled_beer_oz += b
		_spilled_oz += f + b
		_spill_vis = 1.0
		var beer_share: float = b / maxf(f + b, 0.0001)
		_spill_beer_vis = maxf(beer_share, _spill_beer_vis - delta * 2.0)
	else:
		_spill_vis = maxf(0.0, _spill_vis - delta * 0.7)

## Record wasted beer (spilled over the lip, or a glass dumped / abandoned) for the
## live readout and the end-of-day report. All oz left the keg with no sale.
func _report_waste(spill_beer_oz: float, spill_foam_oz: float, dumped_oz: float) -> void:
	var total: float = spill_beer_oz + spill_foam_oz + dumped_oz
	if total <= 0.0001:
		return
	_session_waste_oz += total
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("note_pour_waste"):
		em.note_pour_waste(spill_beer_oz, spill_foam_oz, dumped_oz)

## Live WASTE readout under the title: this glass's spill (beer vs foam) and the
## whole session's waste so far (spills + dumped glasses).
func _refresh_waste_label() -> void:
	if _waste_label == null:
		return
	var session: float = _session_waste_oz + _spilled_oz
	_waste_label.text = "WASTE  —  this glass: %.1f oz spilled  (beer %.1f · foam %.1f)     |     this session: %.1f oz" % [
		_spilled_oz, _spilled_beer_oz, _spilled_foam_oz, session]
	var col: Color = Color(0.7, 0.7, 0.72)
	if _spill_vis > 0.5:
		col = Color(1.0, 0.45, 0.35)       # spilling right now
	elif _spilled_oz > 0.05:
		col = Color(1.0, 0.72, 0.45)
	_waste_label.add_theme_color_override("font_color", col)

## Where the tap stream lands right now (see PourDraw.stream_contact) — uses the
## glass drawing's geometry, so it follows the real shape + tilt + beer level.
func _stream_contact() -> Dictionary:
	if _draw == null or _draw.size.x <= 0.0:
		return {}
	_draw.tilt_deg = _tilt_deg
	_draw.liquid_oz = _liquid_oz
	_draw.capacity_oz = _cap_oz
	return _draw.stream_contact()

func _sync_draw() -> void:
	if _draw == null:
		return
	_draw.tilt_deg = _tilt_deg
	_draw.flowing = _flowing_now
	_draw.sputter = _froth_timer / RESTART_FROTH_SEC   # restart: the stream sputters + splashes
	_draw.drip = _drip_timer / STOP_DRIP_SEC           # tap just shut: last drips falling
	_draw.dome = clampf((_liquid_oz + _foam_oz - _cap_oz) / maxf(_cap_oz * (DOME_FRAC - 1.0), 0.01), 0.0, 1.0)
	_draw.spill = _spill_vis
	_draw.spill_beer = _spill_beer_vis
	_draw.spilled_oz = _spilled_oz
	_refresh_waste_label()
	_draw.churn = _churn
	# bubble size: a churned (upright) head and a TALL head have bigger bubbles
	var coarse_ratio: float = _coarse_oz / maxf(_foam_oz, 0.01)
	_draw.foam_coarse = clampf(coarse_ratio * 0.75 + clampf((_foam_oz - 1.0) / 4.0, 0.0, 1.0) * 0.35, 0.0, 1.0)
	_draw.anim_time = _anim_time
	_draw.liquid_oz = _liquid_oz
	_draw.foam_oz = _foam_oz
	_draw.capacity_oz = _cap_oz
	_draw.target_total_lo = _tt_lo
	_draw.target_total_hi = _tt_hi
	_draw.target_head_lo = _th_lo
	_draw.target_head_hi = _th_hi
	_draw.overflow_above = _over
	_draw.queue_redraw()
