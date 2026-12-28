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
## (Per-glass foam_up / foam_tilt / settle in GLASS_PROFILES are legacy: the head
## now comes from the pour's real fluid mechanics — see "Pour physics" below.)
const FOAM_SPLIT_UPRIGHT: float = 0.48
const FOAM_SPLIT_TILTED: float  = 0.05
const FOAM_SETTLE_OZ_PER_SEC: float = 0.18
## Restarting a paused pour: the faucet's first spurt is foam (beer that sat in the
## warm spout breaks out), and the stream sputters for a moment, carrying air in.
## This is the penalty for not pouring in one smooth motion.
const RESTART_FOAM_BURST_OZ: float = 0.8    # gas (oz) the first spurt brings
const RESTART_FROTH_SEC: float = 0.8        # how long the sputter lasts
const RESTART_FROTH_BONUS: float = 0.35     # extra air per oz poured while it sputters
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

# ── Pour physics ────────────────────────────────────────────────────────────
# A beer head is GAS held in a little beer. Where it comes from (PourDraw.stream_path
# solves the stream from the glass's real outline):
#   • a free JET plunging into the beer drags air under once it's going faster than
#     ~0.85 m/s, rising steeply with speed (∝ (v − v₀)^1.5) — so the fall height
#     decides it: upright into an empty pint ≈ 2 m/s, a near-full one ≈ 1.2 m/s;
#   • a jet punching through a SHALLOW pool hits the floor and splashes back up;
#   • a FILM sliding in down the wall barely entrains anything (≤ 0.7 m/s, no
#     plunge) — that's why a tilted pour is clean;
#   • every pour knocks some CO2 out of solution, and the dragged-in bubbles SEED
#     much more of it (CO2 diffuses into them): ∝ supersaturation S − 1, where
#     S = vols ÷ 1.41 (CO2 the beer holds at 1 atm, 38 °F).
# The gas first rides in the beer as a bubble CLOUD (big air bubbles rise ~22 cm/s,
# fine CO2 ~4 cm/s, the churn drags them back down), then joins the HEAD carrying
# ~¼ of its volume in beer. The head then drains that beer back (τ ≈ 14 s), its big
# bubbles pop fast (τ ≈ 9 s), the fine ones slowly (τ ≈ 140 s × the beer's foam
# stability), and gas diffuses from small bubbles to big ones (coarsening).
const V_ENTRAIN_CM_S: float = 85.0     # plunging jet starts dragging air under
const K_AIR: float = 0.30              # air (oz per oz poured) × (Δv m/s)^1.5
const K_SPLASH: float = 1.0            # × more when the jet hits the floor through a shallow pool
const PEN_CM_PER_MS: float = 4.5       # how deep a plunging jet drives (cm per m/s)
const K_WALL: float = 0.008            # wall splatter: air per oz × Σ(normal impact m/s)²
const K_FILM: float = 0.015            # film sliding in: air per oz × (u m/s)²
const CO2_BASE: float = 0.035          # CO2 knocked out by any pour (oz gas per oz, at baseline carb)
const CO2_AIR: float = 1.2             # …plus this × the entrained air it seeds
const CO2_CHURN_OZ_S: float = 0.08     # …and the churn keeps knocking it out (oz/s at full churn)
const CO2_SAT_VOL: float = 1.41        # vols of CO2 beer holds at 1 atm, 38 °F
const RISE_COARSE_CM_S: float = 22.0   # 1-3 mm air bubbles
const RISE_FINE_CM_S: float = 4.0      # 0.1-0.3 mm CO2 bubbles
const FOAM_PHI0: float = 0.25          # fresh head: ¼ beer by volume
const FOAM_PHI_DRY: float = 0.05       # drained head
const DRAIN_TAU: float = 14.0
const POP_COARSE_TAU: float = 9.0
const POP_FINE_TAU: float = 140.0
const COARSEN_TAU: float = 240.0
const FIZZ_TAU: float = 0.5             # hard seltzer: no malt protein to hold a bubble, so its foam falls like soda's
const FIZZ_RESTART_OZ: float = 0.3

## WHERE the stream lands also spins up the churn: an upright plunge drives ONE
## vertical loop (down under the stream, up the far side) that builds the longer
## you plunge — faster from a high drop — and dies down once the jet stops.
const CHURN_BUILD_PER_SEC: float = 0.9      # churn gained per second of plunging…
const CHURN_DROP_BONUS: float = 1.3         # …plus this × drop height (0..1 of the glass)
const CHURN_DECAY_PER_SEC: float = 1.1      # swirl dies down once not plunging

## Real force-carbonated beer: more dissolved CO2 = more supersaturation (S − 1),
## so every bubble grows bigger and more breaks out — a bright-carbonated style is
## genuinely harder to pour clean than a soft one. Multiplier = ((S−1)/(S₀−1))^0.6,
## kept within a band so a fizzy style reads trickier, not impossible.
const CARB_BASELINE_VOL: float = 2.3
const CARB_FOAM_EXP: float = 0.6
const CARB_FOAM_MULT_MIN: float = 0.5
const CARB_FOAM_MULT_MAX: float = 1.7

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
# The head = _fg_c (big bubbles' gas) + _fg_f (fine bubbles' gas) + _f_liq (beer in
# it); _foam_oz is their sum. The cloud = gas still rising through the beer.
var _fg_c: float = 0.0
var _fg_f: float = 0.0
var _f_liq: float = 0.0
var _foam_sync: float = 0.0             # _foam_oz as last computed (tools may write _foam_oz)
var _cloud_c: float = 0.0
var _cloud_f: float = 0.0
var _cloud_depth: float = 3.0           # cm the bubble cloud reaches (jet penetration)
var _gas_c_rate: float = 0.0            # this frame's gas rates (oz/s) → drawn bubbles
var _gas_f_rate: float = 0.0
var _peak_vf: float = 0.0               # highest the head reached (lacing is left below it)
var _foam_stab: float = 1.0             # the beer's head stability (set_beer_style)
var _no_head: bool = false              # hard seltzer: the fizz falls right away, and nobody expects a head
var _rocky: float = 0.0                 # wheat / Belgian "rocky" head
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

	# ── Real-scale fluid look (2026-12-08 pour physics deep dive) ──
	## Real cavity height (cm) → px per cm, so the stream's fall speed, its
	## thickness and every bubble are true to scale in each glass.
	var glass_h_cm: float = 14.3
	## Faucet flow (oz/s): sets the stream's exit speed and how thick it is.
	var flow_oz_s: float = 2.2
	## Gas still suspended in the beer as bubbles (oz): lifts the level a touch and
	## clouds the beer (the "surge") until it has risen into the head.
	var cloud_oz: float = 0.0
	var cloud_fine: float = 0.0       # 0..1 density of fine knocked-out CO2 (milky)
	var cloud_depth_cm: float = 3.0   # how deep the bubble cloud reaches
	## Liquid share of the head: ~0.3 fresh + wet (creamy, beer-tinted low down)
	## → 0.04 drained + dry (whiter, crisper bubbles).
	var foam_wet: float = 0.25
	## Highest the head stood this glass (volume fraction of the brim): when it
	## falls back, foam clings to the glass above it (lacing).
	var foam_peak_vf: float = 0.0
	## 0 smooth creamy cap … 1 rocky, cratered head (wheat, Belgian ales).
	var rocky: float = 0.0
	const G_CM := 981.0               # gravity, cm/s²
	const NOZZLE_BORE_CM := 0.95      # 3/8" faucet spout
	const NOZZLE_GAP_CM := 2.5        # faucet held ~1" above the glass, never touching it
	const FILM_U_TERM := 100.0        # cm/s a beer film slides down a vertical wall (viscous limit)
	const FILM_ADHESION := 250.0      # cm/s² surface tension holding a film to a convex wall
	const D_REF_CM := 7.0             # beer colour (from SRM) is the look through a ~7 cm pint
	const BUBBLE_VIS := 2.6           # bubbles drawn this much bigger than life so they read

	func _init() -> void:
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED   # foam texture tiles
		# the head textures are drawn at real bubble scale (minified ~2×): mipmaps keep
		# them from shimmering; textures without mipmaps just filter linearly
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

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
		# the two inner walls as screen polylines, base (i = 0) → rim (i = N_SLABS)
		var wl := PackedVector2Array()
		var wr := PackedVector2Array()
		for i in range(N_SLABS + 1):
			var f: float = float(i) / float(N_SLABS)
			var h: float = _wall_hw(f)
			wl.append(_world(-h, f))
			wr.append(_world(h, f))
		for i in range(N_SLABS):
			var f0: float = float(i) / float(N_SLABS)
			var f1: float = float(i + 1) / float(N_SLABS)
			var h0: float = _wall_hw(f0)
			var h1: float = _wall_hw(f1)
			quads.append(PackedVector2Array([wl[i], wr[i], wr[i + 1], wl[i + 1]]))
			var w: float = pow((h0 + h1) * 0.5, 2.0) * (f1 - f0)
			weights.append(w)
			total += w
		return [quads, weights, maxf(total, 0.0001), wl, wr]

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
		# PERF (pour physics re-solve the stream every frame): a TILTED glass's volume
		# below a level line, V(y), is tabulated once per slab split (tilt / glass /
		# size), then each lookup interpolates the table and takes one exact secant
		# step — ~50 clips instead of ~1,150 — and repeat lookups are memoised.
		if _lvl_key != _slab_key:
			_lvl_key = _slab_key
			_lvl_memo.clear()
			var lo := INF
			var hi := -INF
			for q in quads:
				for p in (q as PackedVector2Array):
					lo = minf(lo, p.y)
					hi = maxf(hi, p.y)
			_lvl_ty = PackedFloat32Array()
			_lvl_tv = PackedFloat32Array()
			for k in range(LVL_TAB + 1):
				var yk: float = lerpf(hi, lo, float(k) / float(LVL_TAB))   # bottom → top
				_lvl_ty.append(yk)
				_lvl_tv.append(0.0 if k == 0 else (total if k == LVL_TAB else _vol_below(sl, yk)))
		if vf <= 0.0:
			return _lvl_ty[0]
		if vf >= 1.0:
			return _lvl_ty[LVL_TAB]
		var mk: int = int(round(vf * 200000.0))
		if _lvl_memo.has(mk):
			return _lvl_memo[mk]
		var target: float = vf * total
		var k1: int = 1
		while k1 < LVL_TAB and _lvl_tv[k1] < target:
			k1 += 1
		var v0: float = _lvl_tv[k1 - 1]
		var v1: float = _lvl_tv[k1]
		var y0: float = _lvl_ty[k1 - 1]
		var y1: float = _lvl_ty[k1]
		var y: float = lerpf(y0, y1, clampf((target - v0) / maxf(v1 - v0, 0.000001), 0.0, 1.0))
		var vy: float = _vol_below(sl, y)
		# one secant step on the bracket side that holds the target
		if vy < target:
			y = lerpf(y, y1, clampf((target - vy) / maxf(v1 - vy, 0.000001), 0.0, 1.0))
		else:
			y = lerpf(y0, y, clampf((target - v0) / maxf(vy - v0, 0.000001), 0.0, 1.0))
		if _lvl_memo.size() > 256:
			_lvl_memo.clear()
		_lvl_memo[mk] = y
		return y

	const LVL_TAB := 24
	var _lvl_key: String = ""
	var _lvl_memo: Dictionary = {}
	var _lvl_ty := PackedFloat32Array()
	var _lvl_tv := PackedFloat32Array()

	## Volume (slab-weight units) of the glass below the level screen line `y`.
	func _vol_below(sl: Array, y: float) -> float:
		var quads: Array = sl[0]
		var weights: Array = sl[1]
		var v := 0.0
		for i in range(quads.size()):
			var q: PackedVector2Array = quads[i]
			if q[0].y >= y and q[1].y >= y and q[2].y >= y and q[3].y >= y:
				v += float(weights[i])                       # wholly below the line
				continue
			if q[0].y < y and q[1].y < y and q[2].y < y and q[3].y < y:
				continue                                     # wholly above
			var a: float = _area(q)
			if a > 0.0001:
				v += float(weights[i]) * _area(_clip_y(q, y, true)) / a
		return v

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
		return clampf(_vol_below(sl, lip_y()) / float(sl[2]), 0.0, 1.0)

	# ── THE STREAM: real fluid mechanics, in true centimetres ────────────────────
	# A draft faucet runs ~2 oz/s through a 3/8" spout → the beer leaves at ~0.9 m/s
	# and ACCELERATES as it falls (v² = v0² + 2gh), so it NECKS DOWN (same flow
	# through a smaller section: width ∝ v^-½). Where it goes next is solved
	# against the real glass outline:
	#   • it hits the inner WALL → the normal part of its speed splatters (a little
	#     CO2 knocked out), the tangential part carries on as a FILM sliding down
	#     the wall (gravity along the slope vs. viscous drag → ~1 m/s · sinθ). A
	#     wall that bends away faster than the film can follow (convex: the nonic's
	#     bulge) throws it off → it flies, then lands again.
	#   • it reaches the beer → if it's a free JET hitting faster than ~0.85 m/s it
	#     folds air in (plunging-jet entrainment) → big bubbles → a loose head; a
	#     film sliding in along the wall barely entrains anything → a clean pour.
	# So fall height, wall angle, curvature and how full the glass is — the GLASS
	# SHAPE — decide the foam, the way a bartender feels it.

	## Glass px per real cm.
	func px_per_cm() -> float:
		return glass_h / maxf(glass_h_cm, 1.0)

	## Speed (cm/s) the beer leaves the faucet: flow ÷ spout area.
	func exit_speed() -> float:
		var area: float = PI * pow(NOZZLE_BORE_CM * 0.5, 2.0)
		return maxf(flow_oz_s, 0.1) * 29.5735 / area

	static func _fall_speed(v0: float, h_cm: float) -> float:
		return sqrt(maxf(v0 * v0 + 2.0 * G_CM * maxf(h_cm, 0.0), 0.0))

	## First boundary (a wall or the floor) the vertical line at x crosses below
	## y_from: {y, side (-1 left / 1 right / 0 floor), i (segment), u (along it)}.
	func _ray_down(sl: Array, x: float, y_from: float) -> Dictionary:
		var best := INF
		var side := 0
		var idx := -1
		var uu := 0.0
		for s: int in [-1, 1]:
			var w: PackedVector2Array = sl[3] if s < 0 else sl[4]
			for i in range(w.size() - 1):
				var a: Vector2 = w[i]
				var b: Vector2 = w[i + 1]
				if (a.x - x) * (b.x - x) <= 0.0 and absf(b.x - a.x) > 0.0001:
					var t: float = (x - a.x) / (b.x - a.x)
					var y: float = lerpf(a.y, b.y, t)
					if y > y_from and y < best:
						best = y
						side = s
						idx = i
						uu = t
		var fl: Vector2 = (sl[3] as PackedVector2Array)[0]
		var fr: Vector2 = (sl[4] as PackedVector2Array)[0]
		if (fl.x - x) * (fr.x - x) <= 0.0 and absf(fr.x - fl.x) > 0.0001:
			var y2: float = lerpf(fl.y, fr.y, (x - fl.x) / (fr.x - fl.x))
			if y2 > y_from and y2 < best:
				best = y2
				side = 0
				idx = -1
		return {"y": best, "side": side, "i": idx, "u": uu}

	## Normal to a wall tangent that points INTO the glass (side -1 left / 1 right).
	func _inward(tan: Vector2, side: int) -> Vector2:
		var ang: float = deg_to_rad(tilt_deg)
		var ref := Vector2(-float(side) * cos(ang), -float(side) * sin(ang))   # local −side·x
		var n := Vector2(-tan.y, tan.x)
		return n if n.dot(ref) >= 0.0 else -n

	## A film sliding `len_cm` along direction `tan`: gravity along the slope
	## against viscous drag (terminal ≈ FILM_U_TERM · sinθ).
	static func _film_speed(u: float, tan: Vector2, len_cm: float) -> float:
		var g_t: float = G_CM * tan.y
		var c: float = G_CM / FILM_U_TERM
		var steps: int = maxi(1, int(ceil(len_cm / 0.5)))
		var ds: float = len_cm / float(steps)
		var uu: float = u
		for _k in range(steps):
			uu = sqrt(maxf(uu * uu + 2.0 * (g_t - c * uu) * ds, 0.0))
		return uu

	## Where the tap stream goes, cached per state. Keys:
	##   pts/kind/spd — the path from the spout (kind 0 = free jet, 1 = film on the wall)
	##   entry, entry_v (cm/s), entry_film — where + how it meets the beer
	##   wall_vn2 — Σ (m/s)² of the normal impacts on the wall (splatter)
	##   wall_hits [[pt, vn]], detach [pt] — for the drawing
	##   pool_depth_cm — beer under the entry (a shallow pool = the jet hits the floor)
	##   mode "wall"/"surface", x, y_n (spout), y_entry, y_beer, y_foam, y_hit (compat)
	var _sp_key: String = ""
	var _sp_cache: Dictionary = {}
	func stream_path() -> Dictionary:
		var sl := _slabs()
		var cap: float = maxf(capacity_oz, 0.01)
		var vf_beer: float = clampf((liquid_oz + cloud_oz) / cap, 0.0, 1.0)
		var vf_foam: float = clampf((liquid_oz + cloud_oz + foam_oz) / cap, 0.0, 1.0)
		var key: String = "%s|%.4f|%.4f|%.2f|%.2f" % [_slab_key, vf_beer, vf_foam, glass_h_cm, flow_oz_s]
		if key == _sp_key and not _sp_cache.is_empty():
			return _sp_cache
		var y_beer: float = _level_y(sl, vf_beer)
		var y_foam: float = _level_y(sl, vf_foam)
		var ppc: float = px_per_cm()
		var t: float = clampf(tilt_deg / 45.0, 0.0, 1.0)
		var rim_l: Vector2 = _world(-_wall_hw(1.0), 1.0)
		var rim_r: Vector2 = _world(_wall_hw(1.0), 1.0)
		# the bartender aims: centre when upright; tilted, the stream drops just inside
		# the LOW lip so it lands high on the side and runs down the wall
		var aim: float = lerpf(0.5, 0.70, t)
		var x: float = lerpf(rim_l.x, rim_r.x, aim)
		var y_entry: float = lerpf(rim_l.y, rim_r.y, aim)
		var y_n: float = maxf(6.0, y_entry - NOZZLE_GAP_CM * ppc)
		var v0: float = exit_speed()
		var pts := PackedVector2Array([Vector2(x, y_n)])
		var kind := PackedByteArray([0])
		var spd := PackedFloat32Array([v0])
		var res := {"x": x, "y_n": y_n, "y_entry": y_entry, "y_beer": y_beer, "y_foam": y_foam,
			"wall_vn2": 0.0, "wall_hits": [], "detach": [], "entry_film": false, "v0": v0}
		var hit: Dictionary = _ray_down(sl, x, y_entry + 0.5)
		var hy: float = float(hit["y"])
		if hy < y_beer - 1.0 and int(hit["side"]) != 0:
			# onto the wall first
			var hp := Vector2(x, hy)
			var v: float = _fall_speed(v0, (hp.y - y_n) / ppc)
			pts.append(hp); kind.append(0); spd.append(v)
			res["mode"] = "wall"
			res["y_hit"] = hp.y
			_film_run(sl, int(hit["side"]), int(hit["i"]), float(hit["u"]), Vector2(0.0, v), y_beer, pts, kind, spd, res, 0)
		else:
			# straight down into the beer — or onto the floor of an empty glass
			var y_land: float = minf(y_beer, hy) if hy < INF else y_beer
			var v2: float = _fall_speed(v0, (y_land - y_n) / ppc)
			pts.append(Vector2(x, y_land)); kind.append(0); spd.append(v2)
			res["mode"] = "surface"
			res["y_hit"] = y_land
			res["entry"] = Vector2(x, y_land)
			res["entry_v"] = Vector2(0.0, v2)
			res["entry_film"] = false
		if not res.has("entry"):
			res["entry"] = pts[pts.size() - 1]
			res["entry_v"] = Vector2(0.0, spd[spd.size() - 1])
		var e: Vector2 = res["entry"]
		res["pts"] = pts
		res["kind"] = kind
		res["spd"] = spd
		var fh: Dictionary = _ray_down(sl, e.x, e.y - 0.5)
		var fy: float = float(fh["y"])
		# how square-on the jet meets what is under the beer: 1 = a flat floor, small =
		# a steep wall it glances off (|n·down| = |tangent.x|)
		var bc: float = 1.0
		if fy != INF:
			var sa: Vector2 = (sl[3] as PackedVector2Array)[0]
			var sb: Vector2 = (sl[4] as PackedVector2Array)[0]
			if int(fh["side"]) != 0:
				var wb: PackedVector2Array = sl[3] if int(fh["side"]) < 0 else sl[4]
				sa = wb[int(fh["i"])]
				sb = wb[int(fh["i"]) + 1]
			bc = absf((sb - sa).normalized().x)
		res["bottom_cos"] = bc
		res["pool_depth_cm"] = 0.0 if fy == INF else maxf(0.0, fy - e.y) / ppc
		res["plunge"] = clampf((e.y - y_entry) / maxf(glass_h, 1.0), 0.0, 1.0)
		res["side"] = 1.0 if bool(res["entry_film"]) else 0.0
		_sp_key = key
		_sp_cache = res
		return res

	## The stream slides down a wall from segment i (side) after landing with `vel`.
	func _film_run(sl: Array, side: int, i: int, u: float, vel: Vector2, y_beer: float,
			pts: PackedVector2Array, kind: PackedByteArray, spd: PackedFloat32Array, res: Dictionary, guard: int) -> void:
		var w: PackedVector2Array = sl[3] if side < 0 else sl[4]
		var n: int = w.size()
		var ppc: float = px_per_cm()
		i = clampi(i, 0, n - 2)
		var dirn: int = -1 if w[i].y >= w[i + 1].y else 1      # downhill: usually toward the base
		var p: Vector2 = w[i].lerp(w[i + 1], u)
		var tan: Vector2 = ((w[i] - w[i + 1]) if dirn < 0 else (w[i + 1] - w[i])).normalized()
		var nin: Vector2 = _inward(tan, side)
		# the impact: normal speed splatters, the tangential part keeps going (+ a bit
		# of the splat redirected along the wall)
		var vn: float = maxf(0.0, vel.dot(-nin))
		var ut: float = maxf(vel.dot(tan), 0.0) + 0.15 * vn
		res["wall_vn2"] = float(res["wall_vn2"]) + pow(vn / 100.0, 2.0)
		(res["wall_hits"] as Array).append([p, vn])
		var j: int = i if dirn < 0 else i + 1
		var run_tan: Vector2 = tan
		for _step in range(n + 2):
			var q: Vector2 = w[j]
			if q.y >= y_beer:                                  # slides into the beer
				var tt: float = clampf((y_beer - p.y) / maxf(q.y - p.y, 0.0001), 0.0, 1.0)
				var e: Vector2 = p.lerp(q, tt)
				ut = _film_speed(ut, run_tan, p.distance_to(e) / ppc)
				pts.append(e); kind.append(1); spd.append(ut)
				res["entry"] = e
				res["entry_v"] = run_tan * ut
				res["entry_film"] = true
				return
			ut = _film_speed(ut, run_tan, p.distance_to(q) / ppc)
			pts.append(q); kind.append(1); spd.append(ut)
			p = q
			var jn: int = j + dirn
			if jn < 0 or jn >= n or ut < 3.0:                  # pooled in the corner / ran to the lip
				res["entry"] = p
				res["entry_v"] = run_tan * ut
				res["entry_film"] = true
				return
			var ntan: Vector2 = (w[jn] - w[j]).normalized()
			# convex bend (the wall falls away under the film)? It needs u²κ of pull to
			# follow: gravity pressing it on + surface tension. Not enough → it flies off.
			var bend: float = (ntan - run_tan).dot(-nin)
			if bend > 0.0 and guard < 3:
				# measure the turn over ~1 cm of wall, so wiggles in the modelled
				# outline don't read as an edge — a film only leaves at a real one
				var arc: float = 0.0
				var kk: int = j
				var far_tan: Vector2 = ntan
				while arc < ppc:
					var kn: int = kk + dirn
					if kn < 0 or kn >= n:
						break
					far_tan = (w[kn] - w[kk]).normalized()
					arc += w[kk].distance_to(w[kn])
					kk = kn
				var ang: float = acos(clampf(run_tan.dot(far_tan), -1.0, 1.0))
				var convex: bool = (far_tan - run_tan).dot(-nin) > 0.0 and ang > deg_to_rad(3.0)
				var press: float = G_CM * Vector2.DOWN.dot(-nin) + FILM_ADHESION
				if convex and ut * ut * (ang / maxf(arc / ppc, 0.05)) > press:
					(res["detach"] as Array).append(p)
					_flight(sl, p, run_tan * ut, y_beer, pts, kind, spd, res, guard + 1)
					return
			run_tan = ntan
			nin = _inward(run_tan, side)
			j = jn

	## Ballistic flight (cm/s) after the film is thrown off a wall: lands on the beer
	## (a free jet again) or back on a wall (another splat, then slides on).
	func _flight(sl: Array, p0: Vector2, v0: Vector2, y_beer: float, pts: PackedVector2Array,
			kind: PackedByteArray, spd: PackedFloat32Array, res: Dictionary, guard: int) -> void:
		var ppc: float = px_per_cm()
		var p: Vector2 = p0
		var v: Vector2 = v0
		var dt: float = 0.003
		for k in range(400):
			var np: Vector2 = p + v * dt * ppc
			var nv: Vector2 = v + Vector2(0.0, G_CM * dt)
			if np.y >= y_beer:
				var tt: float = clampf((y_beer - p.y) / maxf(np.y - p.y, 0.0001), 0.0, 1.0)
				var e: Vector2 = p.lerp(np, tt)
				pts.append(e); kind.append(0); spd.append(nv.length())
				res["entry"] = e
				res["entry_v"] = nv
				res["entry_film"] = false
				return
			if k > 2:
				for s: int in [-1, 1]:
					var w: PackedVector2Array = sl[3] if s < 0 else sl[4]
					for i in range(w.size() - 1):
						var hp = Geometry2D.segment_intersects_segment(p, np, w[i], w[i + 1])
						if hp != null:
							var hv: Vector2 = hp
							pts.append(hv); kind.append(0); spd.append(nv.length())
							var uu: float = w[i].distance_to(hv) / maxf(w[i].distance_to(w[i + 1]), 0.0001)
							_film_run(sl, s, i, uu, nv, y_beer, pts, kind, spd, res, guard)
							return
			if k % 4 == 0:
				pts.append(np); kind.append(0); spd.append(nv.length())
			p = np
			v = nv
		res["entry"] = p
		res["entry_v"] = v
		res["entry_film"] = false

	## Old name kept for callers: where the stream lands (see stream_path).
	func stream_contact() -> Dictionary:
		return stream_path()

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
		# Bubbles still suspended in the beer (cloud_oz of gas) lift it a touch.
		var sl := _slabs()
		var cap: float = maxf(capacity_oz, 0.01)
		var y_beer: float = _level_y(sl, clampf((liquid_oz + cloud_oz) / cap, 0.0, 1.0))
		var y_foam: float = _level_y(sl, clampf((liquid_oz + cloud_oz + foam_oz) / cap, 0.0, 1.0))
		_draw_beer_and_foam(sl, y_beer, y_foam)
		if liquid_oz > 0.05:
			_draw_nucleation(y_beer)
			if not compact:
				_draw_bubbles(y_beer)
				_draw_surface(sl, y_beer, y_foam)
		if foam_oz > 0.02:
			_draw_foam_top(sl, y_foam, y_beer)
		_draw_lacing(sl, y_foam)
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
		_frame_geom()   # tabulated wall widths for the per-slab colour
		# Clarity: clear beer = jewel-like (bright core, dark rich walls, depth);
		# hazy = milky + opaque (lighter, softer, light scatters so little contrast).
		var hz: float = clampf(haze / 0.6, 0.0, 1.0)
		var ppc: float = px_per_cm()
		var see_through := 1.0
		var cloud := haze_texture()
		var drift := Vector2(anim_time * 0.004, -anim_time * 0.010)
		var pal: Array = _head_palette()
		var foam_top: Color = pal[0]
		var foam_mid: Color = pal[1]
		var foam_bot: Color = pal[2]
		var foam_under: Color = pal[3]
		var anchor := Vector2(_pivot().x, y_foam)   # bubbles ride with the head, they don't slide
		var t_wet: Texture2D = pour_tex("foam_wet")
		var layers: Array = _head_layers()
		var head_px: float = y_beer - y_foam
		# the wet zone: fresh heads are wet a good way up; a drained head is wet only
		# right at the beer
		var band: float = clampf(head_px * (0.16 + 0.60 * clampf(foam_wet, 0.0, 0.4)), 1.2, 22.0 * maxf(px_scale, 0.25))
		var quads: Array = sl[0]
		var nq: int = quads.size()
		for qi in range(nq):
			var q: PackedVector2Array = quads[qi]
			# PERF: a slab wholly above the head has nothing to draw
			var qmin: float = minf(minf(q[0].y, q[1].y), minf(q[2].y, q[3].y))
			var qmax: float = maxf(maxf(q[0].y, q[1].y), maxf(q[2].y, q[3].y))
			if qmax <= y_foam or (qmax <= y_beer and foam_oz <= 0.001):
				continue
			# BEER-LAMBERT: colour = light through this slab's real width of beer.
			var fmid: float = (float(qi) + 0.5) / float(nq)
			var path_l: float = clampf(2.0 * _hw_fast(fmid) / ppc / D_REF_CM, 0.40, 1.70)
			var tones: Array = _beer_tones(lambert(beer_color, path_l), hz)
			var glow: Color = tones[0]
			var rich: Color = tones[1]
			var deep: Color = tones[2]
			var milky: Color = tones[3]
			var surge := milky.lerp(Color(1.0, 0.98, 0.92), 0.45)
			var c0: Vector2 = (q[0] + q[1]) * 0.5
			var c1: Vector2 = (q[3] + q[2]) * 0.5
			var halves := [
				[PackedVector2Array([q[0], c0, c1, q[3]]), PackedFloat32Array([1.0, 0.0, 0.0, 1.0])],
				[PackedVector2Array([c0, q[1], q[2], c1]), PackedFloat32Array([0.0, 1.0, 1.0, 0.0])],
			]
			for hv in halves:
				var hp: PackedVector2Array = hv[0]
				var he: PackedFloat32Array = hv[1]
				if liquid_oz > 0.001 and qmax > y_beer:
					# wholly under the surface → no clip needed
					var b: Array = [hp, he] if qmin >= y_beer else _clip_y_e(hp, he, y_beer, true)
					var bp: PackedVector2Array = b[0]
					var be: PackedFloat32Array = b[1]
					if bp.size() >= 3 and _area(bp) > 0.25:   # skip slivers (triangulation fails on them)
						var cols := PackedColorArray()
						for i in range(bp.size()):
							var col: Color = glow.lerp(rich, pow(be[i], 1.4))
							var depth: float = clampf((bp[i].y - y_beer) / maxf(glass_h, 1.0), 0.0, 1.0)
							var bc: Color = col.lerp(deep, depth * 0.55)
							# the SURGE: fine bubbles knocked out of the beer cloud it milky
							# from the top down until they've risen into the head
							if cloud_fine > 0.005:
								var dcm: float = (bp[i].y - y_beer) / maxf(ppc, 0.01)
								var prof: float = 1.0 - smoothstep(cloud_depth_cm * 0.45, cloud_depth_cm * 1.3 + 0.5, dcm)
								bc = bc.lerp(surge, clampf(cloud_fine * prof, 0.0, 1.0) * 0.55 * (1.0 - 0.6 * hz))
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
				if foam_oz > 0.001 and head_px > 0.5 and qmin < y_beer and qmax > y_foam:
					var f1: Array = _clip_y_e(hp, he, y_foam, true)
					var f2: Array = _clip_y_e(f1[0], f1[1], y_beer, false)
					var fp: PackedVector2Array = f2[0]
					var fe: PackedFloat32Array = f2[1]
					if fp.size() >= 3 and _area(fp) > 0.25:
						_draw_head_poly(fp, fe, y_foam, y_beer, band, anchor, layers, t_wet,
							foam_top, foam_mid, foam_bot, foam_under)

	## One piece of the head, in layers (bottom → top):
	##   underlay — beer-tinted cream (what shows between wet bubbles)
	##   dry foam — the rendered bubble tiles, fine → coarse, fading out in the wet band
	##   wet foam — round bubbles floating in beer, strongest right at the beer
	func _draw_head_poly(fp: PackedVector2Array, fe: PackedFloat32Array, y_foam: float, y_beer: float,
			band: float, anchor: Vector2, layers: Array, t_wet: Texture2D,
			foam_top: Color, foam_mid: Color, foam_bot: Color, foam_under: Color) -> void:
		var n: int = fp.size()
		var under := PackedColorArray()
		var wet_a := PackedFloat32Array()
		for i in range(n):
			var d: float = y_beer - fp[i].y                      # px above the beer
			var wt: float = 1.0 - clampf(d / maxf(band, 0.5), 0.0, 1.0)
			wet_a.append(wt)
			under.append(foam_under.lerp(foam_mid, clampf(d / maxf(band * 2.0, 1.0), 0.0, 1.0)).darkened(0.08 * fe[i]))
		draw_polygon(fp, under)
		var head_px: float = maxf(y_beer - y_foam, 1.0)
		for L in layers:
			var w: float = float(L[2])
			if w < 0.02:
				continue
			var tex: Texture2D = L[0]
			var tile: float = 256.0 * float(L[1])
			var cols := PackedColorArray()
			var uvs := PackedVector2Array()
			for i in range(n):
				var t: float = clampf((fp[i].y - y_foam) / head_px, 0.0, 1.0)
				var fc: Color = foam_top.lerp(foam_mid, smoothstep(0.0, 0.7, t)).lerp(foam_bot, pow(wet_a[i], 1.6) * 0.8)
				fc = fc.darkened(0.10 * fe[i])                    # a little shade at the walls
				fc.a = w * (1.0 - 0.88 * pow(wet_a[i], 1.2))
				cols.append(fc)
				uvs.append((fp[i] - anchor) / maxf(tile, 1.0))
			draw_polygon(fp, cols, uvs, tex)
		if t_wet != null:
			var wcols := PackedColorArray()
			var wuvs := PackedVector2Array()
			var wtile: float = 256.0 * 0.55 * px_per_cm() / 20.0
			for i in range(n):
				var wc: Color = foam_bot.lerp(Color(1, 1, 1), 0.35)
				wc.a = clampf(pow(wet_a[i], 0.7) * 1.15, 0.0, 1.0)
				wcols.append(wc)
				wuvs.append((fp[i] - anchor + Vector2(0.0, anim_time * 1.5)) / maxf(wtile, 1.0))
			draw_polygon(fp, wcols, wuvs, t_wet)

	## The four tones of a beer colour: luminous core (backlit), rich wall, deep
	## bottom, milky (haze). Clear beer is jewel-like; hazy is flat and opaque.
	static func _beer_tones(base: Color, hz: float) -> Array:
		var milky := Color.from_hsv(base.h, base.s * 0.78, minf(1.0, base.v * 1.05 + 0.12))
		# walls deepen toward AMBER (hue nudged orange so pale lagers don't go olive)
		var glow := Color.from_hsv(base.h, minf(1.0, base.s * 0.92), minf(1.0, base.v * 1.08 + 0.06)).lerp(milky, 0.72 * hz)
		var rich := Color.from_hsv(fposmod(base.h - 0.035 * (1.0 - hz), 1.0), minf(1.0, base.s * 1.15), base.v * lerpf(0.60, 0.70, hz)).lerp(glow, 0.8 * hz)
		var deep := Color.from_hsv(fposmod(base.h - 0.05 * (1.0 - hz), 1.0), minf(1.0, base.s * 1.18), base.v * 0.52).lerp(rich, 0.5 * hz)
		return [glow, rich, deep, milky]

	## BEER-LAMBERT: the colour after `l` × the reference path of beer. Thin beer
	## (the stream, a film on the wall, a narrow glass) is pale straw; a thick
	## column deepens and swings red — one SRM looks different in every glass.
	static func lambert(c: Color, l: float) -> Color:
		var lin: Color = c.srgb_to_linear()
		var o := Color(pow(clampf(lin.r, 0.002, 1.0), l), pow(clampf(lin.g, 0.002, 1.0), l),
			pow(clampf(lin.b, 0.002, 1.0), l), c.a)
		return o.linear_to_srgb()

	## Rendered pour textures (art work/glasses 3d/render_foam.py → res://assets/pour/).
	static var _ptex: Dictionary = {}
	static func pour_tex(tex_name: String) -> Texture2D:
		if _ptex.has(tex_name):
			return _ptex[tex_name]
		var p := "res://assets/pour/%s.png" % tex_name
		var t: Texture2D = null
		if ResourceLoader.exists(p):
			t = load(p) as Texture2D
		_ptex[tex_name] = t
		return t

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

	## THE STREAM, drawn from the solved path (stream_path):
	##   • a glassy JET that necks down as it falls (width ∝ v^-½), PALE because it's
	##     thin beer (Beer-Lambert), with capillary ripples running down it, glinting;
	##   • a thin FILM where it runs down the wall — spreading wider, see-through,
	##     with streaks sliding along it at the film's real speed;
	##   • a splat where it hits the wall hard, spray where it's thrown off a bulge;
	##   • where it meets the beer: a plunging jet punches a crater, rings it with
	##     froth and drags an air sheath down; a film just slides in with ripples.
	func _draw_stream(y_beer: float) -> void:
		var sp: Dictionary = stream_path()
		var pts: PackedVector2Array = sp["pts"]
		var kind: PackedByteArray = sp["kind"]
		var spd: PackedFloat32Array = sp["spd"]
		var ppc: float = px_per_cm()
		var v0: float = float(sp["v0"])
		var y_head: float = float(sp["y_foam"])          # the stream vanishes into the head
		var hw0: float = maxf(1.6, NOZZLE_BORE_CM * 0.5 * ppc * 0.75)   # vena contracta: the stream necks just out of the spout
		var core := lambert(beer_color, 0.13).lightened(0.05)
		var edge := lambert(beer_color, 0.42).darkened(0.12)
		var film_c := lambert(beer_color, 0.22)   # a sheet ~1 cm across, seen through the near wall
		_frame_geom()
		_draw_faucet(Vector2(float(sp["x"]), float(sp["y_n"])), hw0)
		# split the path into free-jet runs and film runs, resampled finely
		var jet := PackedVector2Array()
		var jet_w := PackedFloat32Array()
		var film := PackedVector2Array()
		var film_w := PackedFloat32Array()
		var film_len := 0.0
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var seg: float = a.distance_to(b)
			var steps: int = clampi(int(seg / 5.0), 1, 40)
			for k in range(steps + (1 if i == pts.size() - 2 else 0)):
				var u: float = float(k) / float(steps)
				var p: Vector2 = a.lerp(b, u)
				var v: float = lerpf(spd[i], spd[i + 1], u)
				if kind[i + 1] == 0:
					if not film.is_empty():
						_draw_film(film, film_w, film_c, y_head)
						film = PackedVector2Array()
						film_w = PackedFloat32Array()
					jet.append(p)
					jet_w.append(hw0 * sqrt(v0 / maxf(v, 1.0)))
				else:
					if not jet.is_empty():
						jet.append(p)
						jet_w.append(hw0 * sqrt(v0 / maxf(v, 1.0)))
						_draw_jet(jet, jet_w, core, edge, y_head)
						jet = PackedVector2Array()
						jet_w = PackedFloat32Array()
					if film.size() > 0:
						film_len += film[film.size() - 1].distance_to(p) / ppc
					film.append(p)
					film_w.append(hw0 * (0.9 + 0.7 * clampf(film_len / 6.0, 0.0, 1.0)))   # the sheet spreads as it runs
		if jet.size() >= 2:
			_draw_jet(jet, jet_w, core, edge, y_head)
		if film.size() >= 2:
			_draw_film(film, film_w, film_c, y_head)
		# splats on the wall + spray where the film was thrown off a bulge
		for hv in (sp["wall_hits"] as Array):
			var hp: Vector2 = hv[0]
			var vn: float = float(hv[1])
			if vn > 35.0 and hp.y < y_head:
				var kk: float = clampf((vn - 35.0) / 120.0, 0.0, 1.0)
				# the jet flattens into a thin sheet fanning out along the wall: side-on,
				# a low lens hugging the glass with a bright crest, not a blob
				var nin: Vector2 = _inward_at(hp)
				var tg := Vector2(-nin.y, nin.x)
				var ln: float = hw0 * (1.7 + 1.6 * kk)
				var th: float = hw0 * (0.45 + 0.35 * kk) * (1.0 + 0.12 * sin(anim_time * 21.0))
				var lens := PackedVector2Array()
				var crest := PackedVector2Array()
				for q in range(15):
					var a: float = PI * float(q) / 14.0
					var lp: Vector2 = hp + tg * cos(a) * ln + nin * sin(a) * th
					lens.append(lp)
					crest.append(hp + tg * cos(a) * ln * 0.9 + nin * sin(a) * th * 0.8)
				var sc := lambert(beer_color, 0.2)
				draw_colored_polygon(lens, Color(sc.r, sc.g, sc.b, 0.62))
				draw_polyline(crest, Color(1, 1, 1, 0.45), 1.0, true)
				for d in range(int(3 + 5 * kk)):
					var ph: float = fposmod(anim_time * 3.2 + float(d) * 0.37, 1.0)
					var dirv: Vector2 = (nin * (0.8 + 0.3 * cos(float(d) * 1.7)) + tg * sin(float(d) * 2.1) * 0.9).normalized()
					var dp: Vector2 = hp + dirv * (3.0 + 14.0 * kk) * ph * px_scale + Vector2(0.0, 18.0 * ph * ph)
					draw_circle(dp, 1.1 * (1.0 - ph) + 0.5, Color(core.r, core.g, core.b, 0.8 * (1.0 - ph)))
		for dpv in (sp["detach"] as Array):
			var dpt: Vector2 = dpv
			for d in range(4):
				var ph2: float = fposmod(anim_time * 4.0 + float(d) * 0.25, 1.0)
				draw_circle(dpt + Vector2(3.0 + 6.0 * ph2, -2.0 + 10.0 * ph2 * ph2), 1.2 * (1.0 - ph2) + 0.4,
					Color(core.r, core.g, core.b, 0.7 * (1.0 - ph2)))
		_draw_entry(sp, y_beer, hw0, core)

	## A free-falling jet as a shaded tube: dark refracting edges, a pale luminous
	## core, ripples running down it and a broken highlight on the lit (left) side.
	func _draw_jet(p: PackedVector2Array, w: PackedFloat32Array, core: Color, edge: Color, y_head: float) -> void:
		var n: int = p.size()
		if n < 2:
			return
		var total := 0.0
		for i in range(1, n):
			total += p[i - 1].distance_to(p[i])
		var s := 0.0
		var prev_l := PackedVector2Array()
		var hl := PackedVector2Array()
		for i in range(n):
			if i > 0:
				s += p[i - 1].distance_to(p[i])
			var u: float = s / maxf(total, 1.0)
			var tdir: Vector2 = (p[mini(i + 1, n - 1)] - p[maxi(i - 1, 0)]).normalized()
			var nrm := Vector2(-tdir.y, tdir.x)
			# capillary ripples travel down the jet and grow as it stretches
			var rip: float = sin(s * 0.55 - anim_time * 38.0)
			var hw: float = w[i] * (1.0 + (0.05 + 0.10 * u) * rip) * (1.0 + sputter * 0.6 * absf(sin(anim_time * 31.0 + u * 14.0)))
			var wob: float = sin(anim_time * 23.0 + s * 0.08) * (0.25 + 4.0 * sputter) * u
			var c: Vector2 = p[i] + nrm * wob
			var row := PackedVector2Array([c - nrm * hw, c - nrm * hw * 0.38, c + nrm * hw * 0.38, c + nrm * hw])
			if i > 0 and not prev_l.is_empty():
				var gap: bool = sputter > 0.05 and sin(s * 0.35 - anim_time * 30.0) > 1.0 - sputter * 0.9
				var below: bool = p[i - 1].y > y_head + 1.0
				if not gap and not below:
					var cl := PackedColorArray([edge, core, core, edge])
					for k in range(3):
						draw_polygon(PackedVector2Array([prev_l[k], prev_l[k + 1], row[k + 1], row[k]]),
							PackedColorArray([cl[k], cl[k + 1], cl[k + 1], cl[k]]))
			prev_l = row
			if c.y < y_head:
				hl.append(c - nrm * hw * 0.48)
		# highlight broken into glints on the ripple crests
		for i in range(1, hl.size()):
			var crest: float = sin(float(i) * 2.7 - anim_time * 38.0)
			if crest > -0.2:
				draw_line(hl[i - 1], hl[i], Color(1, 1, 1, 0.30 + 0.35 * crest), maxf(0.8, w[mini(i, n - 1)] * 0.22), true)
		if sputter > 0.0 and n >= 2:   # restart: droplets spitting off the stream
			var end: Vector2 = p[n - 1]
			for k in range(10):
				var ph: float = fposmod(anim_time * 3.0 + float(k) * 0.29, 1.0)
				var side_k: float = -1.0 if k % 2 == 0 else 1.0
				var dp := Vector2(end.x + side_k * (4.0 + 22.0 * ph) * (0.6 + 0.4 * sin(float(k))), end.y - 30.0 * ph + 60.0 * ph * ph)
				draw_circle(dp, 1.6 * (1.0 - ph) + 0.8, Color(core.r, core.g, core.b, 0.85 * sputter * (1.0 - ph)))

	## The film running down the inside of the wall: a thin, see-through sheet that
	## spreads as it runs, streaks sliding down it, a bright wet edge at the glass.
	func _draw_film(p: PackedVector2Array, w: PackedFloat32Array, col: Color, y_head: float) -> void:
		var n: int = p.size()
		if n < 2:
			return
		var inner := PackedVector2Array()
		var outer := PackedVector2Array()
		for i in range(n):
			var nin: Vector2 = _inward_at(p[i])
			outer.append(p[i] + nin * 0.6)
			inner.append(p[i] + nin * w[i])
		var deep: Color = col.darkened(0.18)
		for i in range(1, n):
			if p[i - 1].y > y_head + 1.0:
				break
			var ca := Color(deep.r, deep.g, deep.b, 0.88)    # thickest against the glass
			var cb := Color(col.r, col.g, col.b, 0.55)
			draw_polygon(PackedVector2Array([outer[i - 1], outer[i], inner[i], inner[i - 1]]),
				PackedColorArray([ca, ca, cb, cb]))
		var wet := PackedVector2Array()
		var lit := PackedVector2Array()
		for i in range(n):
			if p[i].y > y_head + 1.0:
				break
			wet.append(outer[i])
			lit.append(outer[i].lerp(inner[i], 0.72))
		if wet.size() >= 2:
			draw_polyline(wet, Color(1, 0.98, 0.9, 0.55), 1.0, true)
			draw_polyline(lit, Color(1, 1, 0.96, 0.30), 1.2, true)   # light caught on the sheet's curve
		# streaks sliding down the sheet
		var total := 0.0
		for i in range(1, n):
			total += p[i - 1].distance_to(p[i])
		for k in range(6):
			var ph: float = fposmod(anim_time * 1.7 + float(k) / 6.0, 1.0)
			var target: float = ph * total
			var acc := 0.0
			for i in range(1, n):
				var sl: float = p[i - 1].distance_to(p[i])
				if acc + sl >= target:
					var t: float = (target - acc) / maxf(sl, 0.001)
					var a: Vector2 = outer[i - 1].lerp(inner[i - 1], 0.3 + 0.4 * fposmod(float(k) * 0.37, 1.0))
					var b: Vector2 = outer[i].lerp(inner[i], 0.3 + 0.4 * fposmod(float(k) * 0.37, 1.0))
					var pa: Vector2 = a.lerp(b, t)
					if pa.y < y_head:
						var dirv: Vector2 = (b - a).normalized()
						draw_line(pa, pa + dirv * 5.0 * maxf(px_scale, 0.5), Color(1, 1, 1, 0.35 * sin(ph * PI)), 1.0, true)
					break
				acc += sl

	## Where the stream meets the beer (or the head on top of it).
	func _draw_entry(sp: Dictionary, y_beer: float, hw0: float, core: Color) -> void:
		var e: Vector2 = sp["entry"]
		var ev: Vector2 = sp["entry_v"]
		var y_head: float = float(sp["y_foam"])
		var ppc: float = px_per_cm()
		var foam_c := Color(1.0, 0.98, 0.93)
		if y_head < y_beer - 2.0:
			# through a head: a ragged hole + froth thrown up around it
			var hx: float = e.x
			for k in range(7):
				var a2: float = PI + PI * float(k) / 6.0
				draw_circle(Vector2(hx + cos(a2) * hw0 * 2.0, y_head + sin(a2) * 2.0 - 1.0),
					1.6 + 0.8 * sin(anim_time * 9.0 + float(k)), foam_c)
			return
		if bool(sp["entry_film"]):
			# a film slides in: little ripples spreading along the surface
			for k in range(3):
				var ph: float = fposmod(anim_time * 1.6 + float(k) / 3.0, 1.0)
				var r: float = (3.0 + 26.0 * ph) * maxf(px_scale, 0.5)
				for sgn: float in [-1.0, 1.0]:
					var rp := Vector2(e.x + sgn * r, e.y + 0.4)
					if _inside(rp, 1.0):
						draw_line(rp - Vector2(2.5, 0), rp + Vector2(2.5, 0), Color(1, 1, 1, 0.45 * (1.0 - ph)), 1.0, true)
			return
		var vn: float = maxf(ev.y, 0.0) / 100.0                  # m/s into the surface
		var power: float = clampf((vn - 0.6) / 1.4, 0.0, 1.0)
		# the air sheath the jet drags under (plunging-jet entrainment)
		var depth_px: float = minf(4.5 * vn * ppc, maxf(float(sp["pool_depth_cm"]) * ppc - 2.0, 0.0))
		if depth_px > 2.0 and power > 0.02:
			var sheath := PackedVector2Array([e + Vector2(-hw0 * 1.5, 1.0), e + Vector2(hw0 * 1.5, 1.0),
				e + Vector2(hw0 * 0.3, depth_px), e + Vector2(-hw0 * 0.3, depth_px)])
			draw_polygon(sheath, PackedColorArray([Color(1, 1, 1, 0.42 * power), Color(1, 1, 1, 0.42 * power),
				Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0)]))
		# the crater the jet punches + the froth ring around it
		var cw: float = hw0 * (2.0 + 2.5 * power)
		draw_colored_polygon(PackedVector2Array([e + Vector2(-cw, 0.6), e + Vector2(cw, 0.6), e + Vector2(0.0, hw0 * (1.0 + 2.0 * power))]),
			Color(core.r * 0.8, core.g * 0.8, core.b * 0.8, 0.55))
		for k in range(9):
			var a3: float = PI + PI * float(k) / 8.0
			var rr: float = cw * (0.9 + 0.35 * sin(anim_time * 11.0 + float(k) * 1.7))
			draw_circle(Vector2(e.x + cos(a3) * rr, e.y + sin(a3) * (1.5 + 2.5 * power)),
				(1.0 + 1.6 * power) * maxf(px_scale, 0.5), Color(1, 1, 1, 0.55 + 0.35 * power))
		# spray thrown up by a hard plunge
		if power > 0.25:
			for k in range(6):
				var ph: float = fposmod(anim_time * 2.6 + float(k) * 0.17, 1.0)
				var sx: float = (-1.0 if k % 2 == 0 else 1.0) * (2.0 + 10.0 * ph) * (0.7 + 0.3 * sin(float(k) * 3.1))
				draw_circle(Vector2(e.x + sx, e.y - 14.0 * power * ph + 22.0 * ph * ph), 1.1 * (1.0 - ph) + 0.4,
					Color(core.r, core.g, core.b, 0.75 * (1.0 - ph)))

	## The faucet: a chrome spout, held just above the glass.
	func _draw_faucet(tip: Vector2, hw: float) -> void:
		var w: float = hw + 2.5
		var top: float = maxf(0.0, tip.y - 64.0)
		_chrome(Rect2(tip.x - w - 5.0, top, (w + 5.0) * 2.0, maxf(tip.y - 17.0 - top, 0.0)))
		_chrome(Rect2(tip.x - w - 2.0, tip.y - 19.0, (w + 2.0) * 2.0, 6.0))
		_chrome(Rect2(tip.x - w, tip.y - 13.0, w * 2.0, 13.0))
		draw_line(Vector2(tip.x - hw, tip.y), Vector2(tip.x + hw, tip.y), Color(0.08, 0.08, 0.1), 1.6)

	## A chrome-shaded rectangle (dark edges, a bright reflection left of centre).
	func _chrome(r: Rect2) -> void:
		if r.size.x <= 0.5 or r.size.y <= 0.5:
			return
		var xs := [0.0, 0.22, 0.38, 0.7, 1.0]
		var vs := [0.30, 0.80, 0.97, 0.60, 0.28]
		for k in range(4):
			var x0: float = r.position.x + r.size.x * float(xs[k])
			var x1: float = r.position.x + r.size.x * float(xs[k + 1])
			var c0 := Color(float(vs[k]), float(vs[k]) * 1.01, float(vs[k]) * 1.04)
			var c1 := Color(float(vs[k + 1]), float(vs[k + 1]) * 1.01, float(vs[k + 1]) * 1.04)
			draw_polygon(PackedVector2Array([Vector2(x0, r.position.y), Vector2(x1, r.position.y),
				Vector2(x1, r.end.y), Vector2(x0, r.end.y)]), PackedColorArray([c0, c1, c1, c0]))

	## Screen-y of the inside bottom of the glass straight below (x, y_from).
	func _floor_below(x: float, y_from: float) -> float:
		var y: float = float(_ray_down(_slabs(), x, y_from)["y"])
		return y if y < INF else y_from

	# ── glass-local helpers (pivot + tilt cached per frame) ──
	var _g_piv := Vector2.ZERO
	var _g_ca := 1.0
	var _g_sa := 0.0
	func _frame_geom() -> void:
		_g_piv = _pivot()
		var ang: float = deg_to_rad(tilt_deg)
		_g_ca = cos(ang)
		_g_sa = sin(ang)
		_slabs()
		# wall half-width tabulated per glass (bubbles test it every frame)
		var parts: PackedStringArray = _slab_key.split("|")
		if parts.size() > 6:
			parts.remove_at(6)   # pivot and tilt don't change the shape
			parts.remove_at(5)
		var hk: String = "|".join(parts)
		if hk != _hw_key or _hw_tab.is_empty():
			_hw_key = hk
			_hw_tab = PackedFloat32Array()
			for i in range(HW_TAB + 1):
				_hw_tab.append(_wall_hw(float(i) / float(HW_TAB)))

	const HW_TAB := 96
	var _hw_key: String = ""
	var _hw_tab := PackedFloat32Array()
	func _hw_fast(f: float) -> float:
		if _hw_tab.size() != HW_TAB + 1:
			return _wall_hw(f)
		var x: float = clampf(f, 0.0, 1.0) * float(HW_TAB)
		var i: int = mini(int(x), HW_TAB - 1)
		return lerpf(_hw_tab[i], _hw_tab[i + 1], x - float(i))

	## Screen point → glass-local (x px across the axis, f 0 base … 1 rim).
	func _to_local(p: Vector2) -> Vector2:
		var d: Vector2 = p - _g_piv
		var lx: float = d.x * _g_ca + d.y * _g_sa
		var ly: float = -d.x * _g_sa + d.y * _g_ca
		return Vector2(lx, -ly / maxf(glass_h, 1.0))

	## Is the screen point inside the glass's cavity (with a margin in px)?
	func _inside(p: Vector2, margin: float = 0.0) -> bool:
		var l: Vector2 = _to_local(p)
		if l.y < 0.0 or l.y > 1.0:
			return false
		return absf(l.x) <= _hw_fast(l.y) - margin

	## Nearest point inside the cavity (bubbles bumping the glass / floor).
	func _push_inside(p: Vector2, margin: float) -> Vector2:
		var l: Vector2 = _to_local(p)
		var f: float = clampf(l.y, 0.004, 0.996)
		var lim: float = maxf(_hw_fast(f) - margin, 0.0)
		return _world(clampf(l.x, -lim, lim), f)

	## Into-the-glass normal at a point on (or near) a wall.
	func _inward_at(p: Vector2) -> Vector2:
		var l: Vector2 = _to_local(p)
		var s: float = -1.0 if l.x >= 0.0 else 1.0
		return Vector2(s * _g_ca, s * _g_sa)

	## The head's colours [top, middle, wet bottom, under the wet band] — shared by
	## the head in the glass and the foam over the brim so the two always match.
	## Dark beers (stouts, porters) carry a TAN head; pale beers a white one.
	func _head_palette() -> Array:
		var tan_k: float = clampf((0.55 - beer_color.v) / 0.40, 0.0, 1.0) if beer_color.v < 0.55 else 0.0
		tan_k = maxf(tan_k, clampf((0.30 - beer_color.g) / 0.25, 0.0, 1.0) * 0.8)
		var foam_top := Color(1.0, 0.985, 0.94).lerp(Color(0.86, 0.72, 0.52), tan_k)
		var foam_mid := foam_top.lerp(FOAM_COLOR, 0.6).darkened(0.03)
		var foam_bot := FOAM_COLOR.lerp(beer_color, 0.42).lerp(Color(0.66, 0.48, 0.30), tan_k)
		var foam_under := beer_color.lightened(0.30).lerp(foam_bot, 0.55)
		return [foam_top, foam_mid, foam_bot, foam_under]

	## Real-scale head textures (rendered in Blender): fine creamy → medium → big
	## churned bubbles, blended by foam_coarse. [[texture, screen px per texel, weight]]
	func _head_layers() -> Array:
		var sk: float = px_per_cm() / 20.0           # tiles are authored for ~20 px/cm
		var t_fine: Texture2D = pour_tex("foam_fine")
		var t_med: Texture2D = pour_tex("foam_medium")
		var t_coarse: Texture2D = pour_tex("foam_coarse")
		var fb: Texture2D = foam_texture()
		var c: float = clampf(foam_coarse, 0.0, 1.0)
		return [
			[t_fine if t_fine else fb, 0.45 * sk, 1.0],
			[t_med if t_med else fb, 0.62 * sk, smoothstep(0.22, 0.55, c)],
			[t_coarse if t_coarse else fb, 0.80 * sk, smoothstep(0.62, 0.95, c)],
		]

	## Paint a foam shape the way the head is painted: a cream underlay, then the
	## Blender bubble tiles. cols = per-vertex tint (alpha = coverage); `anchor`
	## pins the bubbles (move it and they slide).
	func _foam_paint(poly: PackedVector2Array, cols: PackedColorArray, anchor: Vector2, under: Color) -> void:
		if poly.size() < 3:
			return
		var uc := PackedColorArray()
		for k in range(poly.size()):
			uc.append(Color(under.r, under.g, under.b, cols[k].a))
		draw_polygon(poly, uc)
		for L in _head_layers():
			var w: float = float(L[2])
			if w < 0.02:
				continue
			var tile: float = maxf(256.0 * float(L[1]), 1.0)
			var lc := PackedColorArray()
			var uvs := PackedVector2Array()
			for k in range(poly.size()):
				var cc: Color = cols[k]
				lc.append(Color(cc.r, cc.g, cc.b, cc.a * w))
				uvs.append((poly[k] - anchor) / tile)
			draw_polygon(poly, lc, uvs, L[0])

	## Paint a foam MESH (triangles + per-vertex tint, alpha = coverage) with the
	## head's underlay + Blender tiles — a mesh so shading can vary inside the shape.
	func _foam_tris(pts: PackedVector2Array, idx: PackedInt32Array, cols: PackedColorArray, anchor: Vector2, under: Color) -> void:
		if idx.is_empty():
			return
		var ci: RID = get_canvas_item()
		var uc := PackedColorArray()
		for cc in cols:
			uc.append(Color(under.r, under.g, under.b, cc.a))
		RenderingServer.canvas_item_add_triangle_array(ci, idx, pts, uc)
		for L in _head_layers():
			var w: float = float(L[2])
			if w < 0.02 or L[0] == null:
				continue
			var tile: float = maxf(256.0 * float(L[1]), 1.0)
			var lc := PackedColorArray()
			var uvs := PackedVector2Array()
			for k in range(pts.size()):
				var cc: Color = cols[k]
				lc.append(Color(cc.r, cc.g, cc.b, cc.a * w))
				uvs.append((pts[k] - anchor) / tile)
			RenderingServer.canvas_item_add_triangle_array(ci, idx, pts, lc, uvs,
				PackedInt32Array(), PackedFloat32Array(), (L[0] as Texture2D).get_rid())

	## Rows of points (all the same length) → a grid mesh painted as foam.
	func _foam_grid(rows: Array, rcols: Array, anchor: Vector2, under: Color) -> void:
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		var idx := PackedInt32Array()
		var m: int = (rows[0] as PackedVector2Array).size()
		for r in range(rows.size()):
			pts.append_array(rows[r])
			cols.append_array(rcols[r])
		for r in range(rows.size() - 1):
			for i in range(m - 1):
				var a: int = r * m + i
				idx.append_array(PackedInt32Array([a, a + 1, a + m + 1, a, a + m + 1, a + m]))
		_foam_tris(pts, idx, cols, anchor, under)

	## Bumpy foam edge (the same lumps the head's top has: bigger when churned /
	## rocky). `d` = distance along the edge in px.
	func _foam_lump(d: float) -> float:
		var c: float = clampf(foam_coarse, 0.0, 1.0)
		var kf: float = 1.0 / (1.0 + 1.5 * c + 2.2 * rocky)
		var lump: float = (0.35 + 1.4 * c + 2.4 * rocky) * maxf(px_scale, 0.35)
		return lump * absf(0.6 * sin(d * 0.9 * kf + 1.3) * sin(d * 0.37 * kf + 0.4) + 0.4 * sin(d * 2.3 * kf))

	## One ribbon of foam (or beer) running down the glass: `path` = centre points
	## top → front, `half` = half-width at each, `across` = unit vector across it.
	## Lit on the left (the taproom light is upper-left), shaded on the right.
	func _run_ribbon(path: PackedVector2Array, half: PackedFloat32Array, across: Vector2, a: float,
			sb: float, foam_top: Color, foam_mid: Color, beer_c: Color, anchor: Vector2) -> void:
		var L := PackedVector2Array()
		var R := PackedVector2Array()
		var lc := PackedColorArray()
		var rc := PackedColorArray()
		var n: int = path.size()
		for i in range(n):
			var u: float = float(i) / float(maxi(n - 1, 1))
			var hw: float = half[i] * lerpf(1.0, 0.5, sb)          # beer runs as a thin sheet
			L.append(path[i] - across * hw)
			R.append(path[i] + across * hw)
			var tf: float = a * (1.0 - 0.2 * u)
			lc.append(foam_top.lightened(0.04) * Color(1, 1, 1, tf * (1.0 - sb)))
			rc.append(foam_mid.darkened(0.10) * Color(1, 1, 1, tf * (1.0 - sb)))
		if sb < 0.98:
			_foam_grid([L, R], [lc, rc], anchor, foam_mid)
			draw_polyline(L, Color(1, 1, 1, 0.40 * a * (1.0 - sb)), maxf(1.0, 0.9 * px_scale), true)
		if sb > 0.02:
			var bl := PackedColorArray()
			var br := PackedColorArray()
			for i in range(n):
				bl.append(Color(beer_c.r, beer_c.g, beer_c.b, 0.85 * a * sb).lightened(0.12))
				br.append(Color(beer_c.r, beer_c.g, beer_c.b, 0.85 * a * sb).darkened(0.15))
			var pts := PackedVector2Array()
			var cols := PackedColorArray()
			var idx := PackedInt32Array()
			for i in range(n):
				pts.append(L[i]); cols.append(bl[i])
				pts.append(R[i]); cols.append(br[i])
				if i < n - 1:
					var k: int = i * 2
					idx.append_array(PackedInt32Array([k, k + 1, k + 3, k, k + 3, k + 2]))
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)
			draw_polyline(L, Color(1.0, 0.96, 0.82, 0.55 * a * sb), maxf(1.0, 0.8 * px_scale), true)

	## Half-width profile of a run: fat at the lip, thinning, blobs sliding down
	## it, a rounded drop at its front.
	func _run_half(u: float, w0: float, k_seed: float) -> float:
		var hw: float = w0 * lerpf(1.0, 0.6, u)
		for k in range(2):
			var ph: float = fposmod(anim_time * 0.30 + float(k) * 0.5 + k_seed, 1.0)
			hw += w0 * 0.45 * exp(-pow((u - ph) / 0.07, 2.0)) * clampf(spill, 0.0, 1.0)
		hw *= 1.0 + 0.7 * exp(-pow((u - 0.93) / 0.05, 2.0))
		hw *= sqrt(clampf((1.0 - u) / 0.04, 0.0, 1.0))
		return hw

	## Foam over the brim — painted with the SAME Blender bubble tiles, colours and
	## anchor as the head in the glass, so it reads as the head carrying on:
	##   • the DOME: upright, the head rises over the rim as a rounded, lumpy muffin
	##     top that bulges a little past the lip (surface tension holds it), lit
	##     from the upper left;
	##   • the LIP LOBE: where it tips over, foam rolls round the lip;
	##   • the RUNS: wet foam sliding down the OUTSIDE (gravity vs. the film's drag
	##     → slow, ~½ cm/s) — down the sides and in streaks over the front — fat
	##     at the lip, blobs travelling down, a rounded drop at the front, dripping
	##     off the foot once there. With the head gone it's BEER pouring out.
	var _run_slide: float = 0.0   # px the run's bubbles have slid (step_fx)
	func _draw_overflow() -> void:
		var ppc: float = px_per_cm()
		var ps: float = maxf(px_scale, 0.35)
		var pal: Array = _head_palette()
		var foam_top: Color = pal[0]
		var foam_mid: Color = pal[1]
		var up: Vector2 = (_world(0.0, 1.0) - _world(0.0, 0.0)).normalized()
		var hw1: float = _wall_hw(1.0)
		var rim_c: Vector2 = _world(0.0, 1.0)
		var anchor := Vector2(_pivot().x, rim_c.y)   # = the head's anchor when full → seamless
		var c: float = clampf(foam_coarse, 0.0, 1.0)
		# Upright the head domes over the whole rim; tilted it just pours off the low lip.
		var upright: float = 1.0 - clampf(tilt_deg / 12.0, 0.0, 1.0)
		var h: float = glass_h * 0.075 * maxf(dome, spill * 0.8) * upright
		if h > 0.5:
			var ov: float = minf(0.09 * ppc, h * 0.35)     # bulges a little past the lip
			var n: int = 30
			var nr: int = 4
			var rows: Array = []
			var rcols: Array = []
			for r in range(nr + 1):
				var q: float = float(r) / float(nr)
				var row := PackedVector2Array()
				var col := PackedColorArray()
				for i in range(n + 1):
					var th: float = PI * float(i) / float(n)          # right lip → top → left lip
					var cth: float = cos(th)
					var s: float = sin(th)
					var hh: float = h * pow(s, 0.8) + _foam_lump(hw1 * th) * pow(s, 0.6)
					var x: float = cth * (hw1 + ov * sin(PI * 0.5 * minf(q * 1.6, 1.0)))
					var y: float = -1.5 * ps + (hh + 1.5 * ps) * (1.0 - pow(1.0 - q, 1.6))
					row.append(_world(x, 1.0) + up * y)
					# brighter toward the crest, lit upper-left, darker where it curves away
					var fc: Color = foam_mid.darkened(0.06).lerp(foam_top, smoothstep(0.0, 0.9, q))
					fc = fc.darkened(0.12 * maxf(cth, 0.0) * q + 0.10 * pow(absf(cth), 4.0))
					fc = fc.lightened(0.06 * maxf(-cth, 0.0) * q)
					col.append(fc)
				rows.append(row)
				rcols.append(col)
			_foam_grid(rows, rcols, anchor, foam_mid)
			var top: PackedVector2Array = rows[nr]
			draw_polyline(top, Color(1, 1, 1, 0.5), maxf(1.0, 1.2 * px_scale), true)
			# a churned / rocky head breaks its crest with big bubbles
			if c + rocky > 0.3 and not compact:
				var bt: Texture2D = pour_tex("bubble")
				var cnt: int = int(2.0 * hw1 / (13.0 * ps))
				for k in range(cnt):
					var u2: float = fposmod(float(k) * 0.618 + 0.13, 1.0)
					var i2: int = clampi(int(lerpf(0.15, 0.85, u2) * float(n)), 0, n)
					var rr: float = (1.0 + 2.0 * fposmod(float(k) * 0.37, 1.0)) * ps * (0.5 + c + rocky)
					var bp: Vector2 = top[i2] - up * rr * 0.6
					draw_circle(bp, rr, foam_top.lightened(0.05))
					if bt != null and rr > 1.6:
						draw_texture_rect(bt, Rect2(bp - Vector2(rr, rr), Vector2(rr, rr) * 2.0), false, Color(1, 1, 1, 0.5))
		if spill <= 0.0 and spilled_oz < 0.05:
			return
		var sides: Array = [1.0] if tilt_deg > 6.0 else [-1.0, 1.0]   # tilted: the low (right) lip
		var run: float = clampf(0.12 + spilled_oz * 0.22, 0.12, 1.0)  # fraction of the glass height
		var sb: float = clampf(spill_beer, 0.0, 1.0)
		var a: float = 0.65 + 0.35 * clampf(spill, 0.0, 1.0)          # fresh vs. left-over run
		var beer_c: Color = lambert(beer_color, 0.35)
		var slide_anchor: Vector2 = anchor - up * _run_slide           # its bubbles slide down
		var w0: float = (0.20 + 0.06 * c) * ppc * (0.8 + 0.3 * clampf(spill, 0.0, 1.0))   # half-width at the lip
		var N: int = 28
		for sd: float in sides:
			var across_g: Vector2 = (_world(sd, 1.0) - rim_c).normalized()   # outward, across the glass
			# the side run: hugging the outer wall
			var path := PackedVector2Array()
			var half := PackedFloat32Array()
			for i in range(N + 1):
				var u: float = float(i) / float(N)
				var f: float = 1.0 - run * u
				var hwr: float = _run_half(u, w0, 0.2 + sd * 0.3) + 0.15 * _foam_lump(u * run * glass_h) * (1.0 - sb)
				half.append(hwr)
				path.append(_world(sd * (_wall_hw(f) + hwr * 0.85), f) + up * (1.0 * ps if i == 0 else 0.0))
			_run_ribbon(path, half, across_g, a, sb, foam_top, foam_mid, beer_c, slide_anchor)
			# lip lobe: foam rolling round the lip into the run
			var lip: Vector2 = _world(sd * hw1, 1.0)
			var lr: float = w0 * (1.6 + 0.6 * spill)
			var lobe := PackedVector2Array()
			var lcol := PackedColorArray()
			for i in range(15):
				var th2: float = PI * float(i) / 14.0
				lobe.append(lip + across_g * lr * 0.6 * cos(th2) + up * (lr * 0.7 * sin(th2) - lr * 0.2))
				lcol.append(foam_mid.lerp(foam_top, sin(th2) * 0.8) * Color(1, 1, 1, a * (1.0 - sb)))
			if sb < 0.98:
				_foam_paint(lobe, lcol, anchor, foam_mid)
			if run >= 0.95 and spill > 0.1:   # reached the bottom: drips fall off the foot
				var base: Vector2 = _world(sd * (_wall_hw(0.0) + w0 * 0.6), 0.0)
				var dc: Color = foam_mid.lerp(beer_c, sb)
				for k in range(3):
					var ph2: float = fposmod(anim_time * 1.4 + float(k) * 0.33, 1.0)
					draw_circle(base + Vector2(0, 40.0 * ph2 * ph2), 2.2 * ps, Color(dc.r, dc.g, dc.b, a * (1.0 - ph2)))
		# streaks down the FRONT of the glass (upright overflow spills all round)
		if sides.size() == 2 and run > 0.15:
			var across_x: Vector2 = (_world(1.0, 1.0) - rim_c).normalized()
			for st in [[-0.42, 1.0, 0.7], [0.28, 0.62, 0.15], [0.70, 0.38, 0.45]]:
				var path2 := PackedVector2Array()
				var half2 := PackedFloat32Array()
				var lenf: float = run * float(st[1])
				for i in range(N + 1):
					var u: float = float(i) / float(N)
					var f: float = 1.0 - lenf * u
					var xs: float = float(st[0]) * _wall_hw(f) + sin(u * 6.0 + float(st[2]) * 9.0) * 0.12 * ppc
					half2.append(_run_half(u, w0 * 0.85, float(st[2])))
					path2.append(_world(xs, f) + up * (1.0 * ps if i == 0 else 0.0))
				_run_ribbon(path2, half2, across_x, a * 0.92, sb, foam_top, foam_mid, beer_c, slide_anchor)

	## The tap just shut: a few last drips fall from the spout into the glass.
	func _draw_drips(y_beer: float) -> void:
		var sp: Dictionary = stream_path()
		var x: float = float(sp["x"])
		var y_n: float = float(sp["y_n"])
		var hw0: float = maxf(1.6, NOZZLE_BORE_CM * 0.5 * px_per_cm() * 0.75)
		_draw_faucet(Vector2(x, y_n), hw0)
		var col := lambert(beer_color, 0.2)
		var fall: float = float(sp["y_hit"]) - y_n
		for k in range(3):
			var t: float = clampf((1.0 - drip) * 1.4 - float(k) * 0.28, 0.0, 1.0)
			if t <= 0.0 or t >= 1.0:
				continue
			var dp := Vector2(x, y_n + fall * t * t)
			draw_circle(dp, 2.4 - float(k) * 0.4, col)
			draw_circle(dp + Vector2(-0.7, -0.7), 0.7, Color(1, 1, 1, 0.7))

	# ── Live bubbles (pour view only) ────────────────────────────────────────────
	# Real bubbles, not drawn loops: air dragged under by a plunging jet (big,
	# 0.7-3 mm, fast-rising and wobbling) and fine CO2 knocked out of the beer
	# (0.1-0.4 mm, slow, growing as CO2 diffuses in). They ride the churn — ONE
	# vertical loop: down under the stream, out along the floor, up the far side,
	# back in under the head — and rise by size: v ∝ r^1.5 (≈5 cm/s at 0.25 mm).
	var _bp := PackedVector2Array()   # position (px)
	var _bv := PackedVector2Array()   # velocity (px/s)
	var _br := PackedFloat32Array()   # radius (mm)
	var _ba := PackedFloat32Array()   # age (s)
	var _spawn_c := 0.0
	var _spawn_f := 0.0
	const MAX_BUBBLES := 200

	func clear_fx() -> void:
		_bp = PackedVector2Array()
		_bv = PackedVector2Array()
		_br = PackedFloat32Array()
		_ba = PackedFloat32Array()
		_spawn_c = 0.0
		_spawn_f = 0.0

	func _add_bubble(p: Vector2, v: Vector2, r: float) -> void:
		if not _inside(p, 0.5):
			p = _push_inside(p, 1.0)
		_bp.append(p)
		_bv.append(v)
		_br.append(r)
		_ba.append(0.0)

	## Advance the bubbles one frame. gas_c / gas_f = this frame's entrained-air and
	## knocked-out-CO2 rates (oz/s) from the minigame's physics.
	func step_fx(dt: float, gas_c_rate: float, gas_f_rate: float) -> void:
		if compact or dt <= 0.0 or size.x <= 0.0:
			return
		_run_slide += dt * 0.6 * px_per_cm() * clampf(spill, 0.0, 1.0)   # overflow foam slides ~0.6 cm/s
		_frame_geom()
		var sp: Dictionary = stream_path()
		var ppc: float = px_per_cm()
		var y_beer: float = float(sp["y_beer"])
		var e: Vector2 = sp["entry"]
		var ev: Vector2 = sp["entry_v"]
		var film_in: bool = bool(sp["entry_film"])
		if flowing and liquid_oz > 0.03:
			_spawn_c += gas_c_rate * dt * 60.0
			_spawn_f += gas_f_rate * dt * 260.0
		while _spawn_c >= 1.0 and _bp.size() < MAX_BUBBLES:
			_spawn_c -= 1.0
			var jit := Vector2(randf_range(-1.0, 1.0) * NOZZLE_BORE_CM * 0.5 * ppc, randf_range(1.0, 4.0))
			var vd: Vector2 = Vector2(0.0, 25.0) if film_in else ev * ppc * randf_range(0.2, 0.55)
			_add_bubble(e + jit, vd + Vector2(randf_range(-35.0, 35.0), 0.0), randf_range(0.35, 1.5))
		while _spawn_f >= 1.0 and _bp.size() < MAX_BUBBLES:
			_spawn_f -= 1.0
			var spread: float = (0.8 if film_in else 1.6) * ppc
			var pf: Vector2 = e + Vector2(randf_range(-spread, spread), randf_range(1.0, 2.2 * ppc))
			_add_bubble(pf, Vector2(randf_range(-10.0, 10.0), 12.0), randf_range(0.05, 0.2))
		_spawn_c = minf(_spawn_c, 3.0)
		_spawn_f = minf(_spawn_f, 3.0)
		var loop: Dictionary = _loop_geom(sp) if churn > 0.02 and liquid_oz > 0.2 else {}
		var pen_px: float = 4.5 * maxf(ev.y / 100.0, 0.0) * ppc
		var col_w: float = NOZZLE_BORE_CM * ppc * 1.1
		var keep := 0
		for i in range(_bp.size()):
			var p: Vector2 = _bp[i]
			var v: Vector2 = _bv[i]
			var r: float = _br[i]
			var age: float = _ba[i] + dt
			if r < 0.45:
				r += 0.075 * dt                        # CO2 diffuses in: it grows as it rises
			var rise: float = 40.0 * pow(r, 1.5) * ppc
			var target := Vector2(0.0, -rise)
			if r > 0.7:                                # big bubbles zig-zag (wake shedding)
				target.x += sin(age * 17.0 + float(i)) * rise * 0.22
			if not loop.is_empty():
				target += _loop_vel(loop, p) * churn
			if flowing and not film_in:                # the plunging jet's column drags them down
				var dx: float = absf(p.x - e.x)
				if dx < col_w and p.y > e.y:
					target.y += ev.y * ppc * 0.4 * (1.0 - dx / col_w) * exp(-(p.y - e.y) / maxf(pen_px, 1.0))
			v = v.lerp(target, clampf(dt * 7.0, 0.0, 1.0))
			p += v * dt
			var m: float = r * 0.1 * ppc + 0.5
			if not _inside(p, m):
				p = _push_inside(p, m)
				v *= 0.3
			if p.y <= y_beer + 0.5 or age > 9.0:
				continue                               # reached the head (or lost) → gone
			_bp[keep] = p
			_bv[keep] = v
			_br[keep] = r
			_ba[keep] = age
			keep += 1
		_bp.resize(keep)
		_bv.resize(keep)
		_br.resize(keep)
		_ba.resize(keep)

	## Run the bubbles for `sec` (screenshots / tools: a moment of pour already
	## under way).
	func prewarm(sec: float, gas_c_rate: float, gas_f_rate: float) -> void:
		var dt := 1.0 / 60.0
		var t := 0.0
		while t < sec:
			anim_time += dt
			step_fx(dt, gas_c_rate, gas_f_rate)
			t += dt

	## The churn loop's box: beside the stream, on the side with more room.
	func _loop_geom(sp: Dictionary) -> Dictionary:
		var cx: float = (sp["entry"] as Vector2).x
		var top: float = float(sp["y_beer"]) + 2.0
		var bot: float = maxf(top + 6.0, _floor_below(cx, top) - 3.0)
		var ext: Vector2 = _row_extent(_slabs()[0], (top + bot) * 0.5, cx)
		var room_r: float = ext.y - cx
		var room_l: float = cx - ext.x
		var side: float = 1.0 if room_r >= room_l else -1.0
		var span: float = maxf(8.0, maxf(room_r, room_l))
		return {"x0": cx - side * span * 0.12, "w": span * 1.12, "side": side, "top": top, "bot": bot,
			"u": 16.0 * px_per_cm()}

	## Velocity of the churn loop at p (one cell: ψ = sin πξ · sin πη).
	func _loop_vel(lp: Dictionary, p: Vector2) -> Vector2:
		var side: float = lp["side"]
		var xi: float = (p.x - float(lp["x0"])) * side / maxf(float(lp["w"]), 1.0)
		var eta: float = (p.y - float(lp["top"])) / maxf(float(lp["bot"]) - float(lp["top"]), 1.0)
		if xi < 0.0 or xi > 1.0 or eta < 0.0 or eta > 1.0:
			return Vector2.ZERO
		var u: float = float(lp["u"])
		var vx: float = -sin(PI * xi) * cos(PI * eta) * side * u
		var vy: float = cos(PI * xi) * sin(PI * eta) * u
		return Vector2(vx, vy)

	## Draw the live bubbles: tiny ones as bright specks; bigger ones as the
	## rendered air bubble (dark refracting rim, clear middle) + a glint.
	func _draw_bubbles(y_beer: float) -> void:
		if _bp.is_empty():
			return
		var hz: float = clampf(haze / 0.6, 0.0, 1.0)
		var vis: float = 1.0 - 0.75 * hz
		var tex: Texture2D = pour_tex("bubble")
		var ppc: float = px_per_cm()
		for i in range(_bp.size()):
			var p: Vector2 = _bp[i]
			if p.y < y_beer + 0.5:
				continue
			var r: float = _br[i]
			var rp: float = r * 0.1 * ppc * lerpf(BUBBLE_VIS, 1.3, clampf(r, 0.0, 1.0))
			# PERF: one quad each (draw_circle tessellates on the CPU) — a speck is a
			# tiny bright square, a real bubble the rendered sprite (rim + glint baked in)
			if rp < 1.6 or tex == null:
				var sq: float = maxf(rp * 1.7, 1.0)
				draw_rect(Rect2(p - Vector2(sq, sq) * 0.5, Vector2(sq, sq)), Color(1.0, 0.98, 0.9, 0.62 * vis))
			else:
				draw_texture_rect(tex, Rect2(p - Vector2(rp, rp), Vector2(rp, rp) * 2.0), false, Color(1.15, 1.12, 1.05, 0.95 * vis))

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

	## CO2 NUCLEATION. Bubbles are born on specks stuck to the glass (cellulose
	## fibres, scratches): each site lets one go every fraction of a second at ~20 µm.
	## They GROW as they rise (CO2 diffuses in, ~75 µm/s in radius in beer — slower
	## than champagne's) and speed up as they grow (v ∝ r^1.5), so every chain is
	## tight at the bottom and opens out higher up, reaching ~0.5 mm by the top.
	## Buoyancy is straight UP — chains stay vertical even in a tilted glass.
	## A chalice (goblet) has a laser-etched ring in its floor: a steady column.
	var _nuc_key: String = ""
	var _nuc: Array = []
	func _nuc_sites() -> Array:
		var key: String = "%s|%s|%d" % [real_key, donor_key, custom_widths.hash()]
		if key == _nuc_key:
			return _nuc
		_nuc_key = key
		_nuc = []
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(key)
		for _k in range(4 + rng.randi_range(0, 3)):
			# [across the glass (−1…1 of the half-width), height frac, bubbles/s, phase]
			_nuc.append([rng.randf_range(-0.85, 0.85), rng.randf_range(0.02, 0.5), rng.randf_range(2.5, 8.0), rng.randf()])
		var gk: String = real_key if real_key != "" else donor_key
		if gk == "goblet":
			for s in [[0.0, 16.0, 0.3], [0.14, 12.0, 0.7], [-0.12, 13.0, 0.5]]:
				_nuc.append([s[0], 0.0, s[1], s[2]])
		return _nuc

	func _draw_nucleation(y_beer: float) -> void:
		var hz: float = clampf(haze / 0.6, 0.0, 1.0)
		if hz > 0.95:
			return
		_frame_geom()
		var ppc: float = px_per_cm()
		var a0: float = 0.55 * (1.0 - 0.9 * hz)
		const R0 := 0.02          # mm when it leaves the site
		const GROW := 0.075       # mm/s radius growth
		const KRISE := 213.33     # ∫ 40·r^1.5 dt  = 40 / (2.5·GROW) · r^2.5   (cm)
		var r0p: float = pow(R0, 2.5)
		for st in _nuc_sites():
			var s: Array = st
			var f: float = maxf(float(s[1]), 0.004)
			var origin: Vector2 = _world(float(s[0]) * _wall_hw(f), f)
			if origin.y <= y_beer + 2.0:
				continue
			var freq: float = s[2]
			var newest: float = fposmod(anim_time * freq + float(s[3]), 1.0) / freq
			for k in range(60):
				var age: float = newest + float(k) / freq
				var r: float = R0 + GROW * age
				var rise: float = KRISE * (pow(r, 2.5) - r0p) * ppc
				var p: Vector2 = origin + Vector2(sin(age * 2.6 + float(s[3]) * 6.0) * 0.5 * px_scale, -rise)
				if p.y <= y_beer + 1.0 or not _inside(p):
					break
				var rp: float = r * 0.1 * ppc * BUBBLE_VIS
				if rp < 0.3:
					continue
				var nc := Color(1.0, 0.97, 0.86, a0 * clampf(r / 0.15, 0.35, 1.0))
				if rp < 1.3:
					var sq: float = maxf(rp * 1.7, 0.9)
					draw_rect(Rect2(p - Vector2(sq, sq) * 0.5, Vector2(sq, sq)), nc)
				else:
					draw_circle(p, rp, nc)

	## Left/right ends of the liquid surface (or the head's top) at screen-y `y`.
	func _surface_span(sl: Array, y: float) -> Vector2:
		var xmin := INF
		var xmax := -INF
		for qv in (sl[0] as Array):
			var q: PackedVector2Array = qv
			var cut := _clip_y(q, y, true)
			for p in cut:
				if absf(p.y - y) < 0.5:
					xmin = minf(xmin, p.x)
					xmax = maxf(xmax, p.x)
		return Vector2(xmin, xmax)

	## The bare beer surface (no head on it yet): light skims it in a bright line,
	## pulled up a hair at each wall by the meniscus.
	func _draw_surface(sl: Array, y_beer: float, y_foam: float) -> void:
		if y_beer - y_foam > 3.0 * px_scale:
			return
		var sp: Vector2 = _surface_span(sl, y_beer + 0.8)
		if sp.y - sp.x < 4.0:
			return
		var y: float = y_beer + 0.6
		var c := Color(1.0, 0.97, 0.86, 0.5)
		draw_line(Vector2(sp.x + 1.5, y), Vector2(sp.y - 1.5, y), c, 1.2, true)
		draw_line(Vector2(sp.x + 1.0, y), Vector2(sp.x + 0.4, y - 1.8), c, 1.0, true)
		draw_line(Vector2(sp.y - 1.0, y), Vector2(sp.y - 0.4, y - 1.8), c, 1.0, true)

	## The foam's colours for this beer: [top, under-the-top shade].
	func _foam_tint() -> Color:
		var tan_k: float = clampf((0.55 - beer_color.v) / 0.40, 0.0, 1.0) if beer_color.v < 0.55 else 0.0
		tan_k = maxf(tan_k, clampf((0.30 - beer_color.g) / 0.25, 0.0, 1.0) * 0.8)
		return Color(1.0, 0.985, 0.94).lerp(Color(0.86, 0.72, 0.52), tan_k)

	## The top of the head: a creamy cap, gently crowned, climbing the glass at the
	## walls (foam wets glass), with a soft bubbly edge — even on a fine creamy head,
	## lumpy on a churned one, cratered and "rocky" on wheat / Belgian beers.
	func _draw_foam_top(sl: Array, y_foam: float, y_beer: float) -> void:
		var span: Vector2 = _surface_span(sl, y_foam + 1.5)
		var xmin: float = span.x
		var xmax: float = span.y
		var w: float = xmax - xmin
		if w < 6.0 * px_scale:
			return
		var ps: float = maxf(px_scale, 0.35)
		var head_px: float = maxf(y_beer - y_foam, 0.0)
		var tl: float = clampf(tilt_deg / 20.0, 0.0, 1.0)
		var crown: float = minf(w * 0.03, head_px * 0.5 + 1.0) * (1.0 - 0.7 * tl)
		var lump: float = (0.45 + 1.8 * foam_coarse + 3.0 * rocky) * ps
		var creep_w: float = maxf(3.0, 9.0 * px_scale)
		var kf: float = 1.0 / (1.0 + 1.5 * foam_coarse + 2.2 * rocky)
		var n: int = clampi(int(w / maxf(2.5 * px_scale, 0.8)), 8, 90)
		var top := PackedVector2Array()
		for i in range(n + 1):
			var u: float = float(i) / float(n)
			var x: float = lerpf(xmin, xmax, u)
			var dx: float = x - xmin
			var cr: float = crown * (1.0 - pow(2.0 * u - 1.0, 2.0))
			var creep: float = 1.8 * ps * (exp(-dx / creep_w) + exp(-(xmax - x) / creep_w))
			var bump: float = lump * absf(0.6 * sin(dx * 0.9 * kf + 1.3) * sin(dx * 0.37 * kf + 0.4) + 0.4 * sin(dx * 2.3 * kf))
			top.append(Vector2(x, y_foam - cr - creep - bump))
		var poly: PackedVector2Array = top.duplicate()
		poly.append(Vector2(xmax, y_foam + 1.5))
		poly.append(Vector2(xmin, y_foam + 1.5))
		var tint: Color = _foam_tint()
		var tex: Texture2D = pour_tex("foam_fine")
		if tex == null:
			tex = foam_texture()
		var tile: float = 256.0 * 0.45 * px_per_cm() / 20.0
		var anchor := Vector2(_pivot().x, y_foam)
		var uvs := PackedVector2Array()
		var cols := PackedColorArray()
		for p in poly:
			uvs.append((p - anchor) / maxf(tile, 1.0))
			cols.append(tint.lightened(0.04))
		draw_polygon(poly, cols, uvs, tex)
		# the lit crest + a faint shade just under it (the cap curves away)
		draw_polyline(top, Color(1, 1, 1, 0.6), maxf(1.0, 1.4 * px_scale), true)
		var shade := PackedVector2Array()
		for p in top:
			shade.append(p + Vector2(0.0, 2.4 * ps))
		draw_polyline(shade, Color(0.45, 0.40, 0.32, 0.10), 1.6 * ps, true)
		# a churned or rocky head has big bubbles breaking its top
		if foam_coarse + rocky > 0.3 and not compact:
			var bt: Texture2D = pour_tex("bubble")
			var cnt: int = int(w / (14.0 * ps))
			for k in range(cnt):
				var u2: float = fposmod(float(k) * 0.618 + 0.13, 1.0)
				var i2: int = clampi(int(u2 * float(n)), 0, n)
				var rr: float = (1.2 + 2.2 * fposmod(float(k) * 0.37, 1.0)) * ps * (0.5 + foam_coarse + rocky)
				var bp: Vector2 = top[i2] + Vector2(0.0, rr * 0.6)
				draw_circle(bp, rr, tint.lightened(0.08))
				if bt != null and rr > 1.6:
					draw_texture_rect(bt, Rect2(bp - Vector2(rr, rr), Vector2(rr, rr) * 2.0), false, Color(1, 1, 1, 0.55))

	## LACING: when the head drops back, foam is left clinging to the glass above it
	## (Brussels lace) — wispy, lacy, strongest against the walls.
	func _draw_lacing(sl: Array, y_foam: float) -> void:
		if compact or foam_peak_vf <= 0.0:
			return
		var cap: float = maxf(capacity_oz, 0.01)
		var vf_now: float = (liquid_oz + cloud_oz + foam_oz) / cap
		if foam_peak_vf < vf_now + 0.006:
			return
		var y_peak: float = _level_y(sl, clampf(foam_peak_vf, 0.0, 1.0))
		var tex: Texture2D = pour_tex("foam_wet")
		if tex == null or y_peak >= y_foam - 1.0:
			return
		var tile: float = 256.0 * 0.5 * px_per_cm() / 20.0
		var tint: Color = _foam_tint()
		for qv in (sl[0] as Array):
			var q: PackedVector2Array = qv
			var c0: Vector2 = (q[0] + q[1]) * 0.5
			var c1: Vector2 = (q[3] + q[2]) * 0.5
			var halves := [
				[PackedVector2Array([q[0], c0, c1, q[3]]), PackedFloat32Array([1.0, 0.0, 0.0, 1.0])],
				[PackedVector2Array([c0, q[1], q[2], c1]), PackedFloat32Array([0.0, 1.0, 1.0, 0.0])],
			]
			for hv in halves:
				var a: Array = _clip_y_e(hv[0], hv[1], y_peak, false)
				var b: Array = _clip_y_e(a[0], a[1], y_foam, true)
				var lp: PackedVector2Array = b[0]
				var le: PackedFloat32Array = b[1]
				if lp.size() < 3 or _area(lp) < 0.25:
					continue
				var cols := PackedColorArray()
				var uvs := PackedVector2Array()
				for i in range(lp.size()):
					var t: float = clampf((lp[i].y - y_peak) / maxf(y_foam - y_peak, 1.0), 0.0, 1.0)
					cols.append(Color(tint.r, tint.g, tint.b, 0.6 * pow(le[i], 3.0) * (0.35 + 0.65 * t)))
					uvs.append(lp[i] / maxf(tile, 1.0))
				draw_polygon(lp, cols, uvs, tex)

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
	set_meta("pad_prompts", {"[R]": "[X]", "[Space]": "[Y]", "[Z]/[C]": "[LB]/[RB]", "[G]": "[D-pad ◀/▶] or [X]"})   # PadUI: dump X, serve Y, bar pick LB/RB, glass D-pad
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
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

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
	_carb_foam_mult = carb_foam_mult(_carb_level)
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
	_fg_c = 0.0
	_fg_f = 0.0
	_f_liq = 0.0
	_foam_sync = 0.0
	_cloud_c = 0.0
	_cloud_f = 0.0
	_cloud_depth = 3.0
	_gas_c_rate = 0.0
	_gas_f_rate = 0.0
	_peak_vf = 0.0
	if _draw:
		_draw.clear_fx()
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
	_refresh_instr()
	_sync_draw()

func _refresh_instr() -> void:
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
			if _no_head:
				carb_line = "  |  🫧 Seltzer — no head to build: let the fizz drop, then fill it up"
			elif _carb_foam_mult >= 1.15:
				carb_line = "  |  🫧 Fizzy beer — foams up fast, tilt more"
			elif _carb_foam_mult <= 0.88:
				carb_line = "  |  Flat-ish beer — pours clean, little head"
			_instr_label.text = ("HOLD [E] pour, let go to stop, hold again to resume (fuller glass = more foam)  •  " +
				"[A]/[D] tilt — straighten as it fills or it spills over the lip (waste)  •  " +
				"[Space] serve  •  [R] dump  •  [Z]/[C] pick a pint on the bar  •  [Esc] leave (glass goes on the bar)    |    %s%s") % [glass_line, carb_line]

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

## Move selection to the next (dir 1) or previous (-1) stocked glass type that still
## has clean stock.
func _cycle_glass(dir: int = 1) -> void:
	if _glass_options.size() <= 1:
		return
	for i in range(1, _glass_options.size() + 1):
		var idx: int = posmod(_glass_idx + i * dir, _glass_options.size())
		if int(_glass_options[idx].get("count", 0)) > 0:
			_glass_idx = idx
			break
	_apply_glass_profile()   # glass changed → swap silhouette + physics live
	_refresh_title()
	_refresh_instr()
	_sync_draw()

## Load the selected glass's pour profile — silhouette (drawn shape) + physics
## (pour rate, foam behaviour) + scoring bands. Only the 3 starting glasses have
## a profile; anything else falls back to the shaker (neutral) one. Called every
## time the active glass changes, so each glass truly pours/grades differently.
func _apply_glass_profile() -> void:
	_apply_glass_profile_inner()
	# the glass's REAL height sets how far the stream falls (and how fast it hits)
	if _draw:
		var gv: String = _selected_glass_var()
		var base_gv: String = gv.trim_prefix("blown:")
		var known: bool = GlassProfiles.has_profile(base_gv)
		var h: float = GlassProfiles.h_cm(base_gv) if known else 15.0
		var ref_oz: float = _nominal_oz if _nominal_oz > 0.1 else _cap_oz
		if gv.begins_with("blown:"):
			h *= pow(maxf(_cap_oz, 1.0) / maxf(ref_oz, 1.0), 1.0 / 3.0)
		elif not known:
			h *= pow(maxf(_cap_oz, 1.0) / 16.0, 1.0 / 3.0)
		_draw.glass_h_cm = h
		_draw.flow_oz_s = _effective_pour_rate()

func _apply_glass_profile_inner() -> void:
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
	# head graded by its HEIGHT, like a standard glass: the type's real cavity shape
	# (same family of outline) scaled to this glass's own volume
	_calibrate_head_by_height(base_gv)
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
	# On a pad it's the left stick only: ui_left / ui_right would also be the D-pad,
	# which changes the glass here.
	var steer: float = 0.0
	var pad_ui := get_node_or_null("/root/PadUI")
	var stick_x: float = pad_ui.stick(false).x if pad_ui else 0.0
	if stick_x < -0.3 or Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		steer -= 1.0
	if stick_x > 0.3 or Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		steer += 1.0
	_tilt_deg = clampf(_tilt_deg + steer * TILT_SPEED_DEG * delta, 0.0, MAX_TILT_DEG)

	_anim_time += delta
	_foam_resync()
	# The bubble cloud keeps rising into the head, and the head keeps draining and
	# popping, whether or not we're pouring.
	_cloud_rise(delta)
	_foam_age(delta)
	_gas_c_rate = 0.0
	_gas_f_rate = 0.0

	# The [E] press that OPENED the screen doesn't count as pouring — wait until
	# the player lets go once, then HOLD [E] to pour for real.
	var holding: bool = Input.is_action_pressed("interact")
	if not _armed:
		if not holding:
			_armed = true
		_sync_draw()
		return

	# How full the glass is right now (0 empty … 1 brim) — stop/start foam scales with it.
	var fill_frac: float = clampf(_total_oz() / maxf(_cap_oz, 0.01), 0.0, 1.0)
	# Rising edge — beer starts flowing. RESTARTING (after the first pour): the
	# faucet's first spurt is foam, and the stream sputters for a moment. The beer
	# already in the glass STAYS; the more of it there is, the bigger the splash.
	if holding and not _was_flowing:
		if _has_poured:
			_restarts += 1
			var burst: float = RESTART_FOAM_BURST_OZ \
				* lerpf(RESTART_FILL_MIN, RESTART_FILL_MAX, fill_frac) \
				* (1.0 + RESTART_ESCALATE * float(_restarts - 1)) * _carb_foam_mult
			if _no_head:      # topping up a seltzer only stirs up a little fizz
				burst = minf(burst, FIZZ_RESTART_OZ)
			_add_head(burst * 0.3, burst * 0.7)   # the spurt is mostly dense, fine foam
			_froth_timer = RESTART_FROTH_SEC
			_froth_strength = lerpf(0.5, 1.5, fill_frac)
	# Falling edge — the tap shuts: its last sputter drips + splashes in (big bubbles).
	if not holding and _was_flowing and _has_poured and not _keg_dry:
		var drip: float = STOP_DRIP_FOAM_OZ * lerpf(STOP_FILL_MIN, STOP_FILL_MAX, fill_frac) * _carb_foam_mult
		_add_head(drip, 0.0)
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
		# only the keg limits the tap now — past the brim it spills (see _spill)
		var headroom: float = _keg_oz - _total_oz() - _spilled_oz
		if headroom > 0.001:
			if not _has_poured and _dump_button:
				_dump_button.visible = true   # there's now beer that could be dumped
			_has_poured = true
			var add: float = minf(_effective_pour_rate() * delta, headroom)
			_pour_physics(add, delta)
			_liquid_oz += add
			_flowing_now = true

	# The churn fades once the stream stops plunging, but while it spins it keeps
	# knocking CO2 out and dragging bubbles round (the extra head an upright pour gives).
	if not _plunging:
		_churn = maxf(0.0, _churn - CHURN_DECAY_PER_SEC * delta)
	if _churn > 0.0 and _liquid_oz > 0.0:
		var g: float = _churn * CO2_CHURN_OZ_S * _carb_foam_mult * delta
		_cloud_f += g
		_gas_f_rate += g / maxf(delta, 0.0001)
	_spill(delta)
	_peak_vf = maxf(_peak_vf, minf(_total_oz() / maxf(_cap_oz, 0.01), 1.0))

	_sync_draw()
	if _draw:
		_draw.step_fx(delta, _gas_c_rate, _gas_f_rate)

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
	# [G] / pad D-pad left + right (or X, which dumps once there's beer in it) → cycle which glass type to use (only matters with >1 stocked). LOCKED
	# once beer has started flowing into this glass — finish/dump for a fresh one.
	var glass_dir: int = 0
	if event is InputEventKey and event.pressed and event.keycode == KEY_G and not event.echo:
		glass_dir = 1
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index in [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_X]: glass_dir = 1
		elif event.button_index == JOY_BUTTON_DPAD_LEFT: glass_dir = -1
	if glass_dir != 0:
		if _has_poured:
			if _result_label:
				_result_label.text = "Glass locked — you've started pouring. [Space] serve or [R] dump for a fresh glass."
				_result_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
				_result_label.visible = true
		elif _glass_options.size() > 1:
			_cycle_glass(glass_dir)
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
	_flush_cloud()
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
	var tag: String = ""
	if _no_head:
		tag = _grade()
		_drop_fizz()
	else:
		_flush_cloud()   # bubbles still rising join the head as it's set down
		tag = _grade()
	var glass_var: String = _selected_glass_var()
	var total: float = _liquid_oz + _foam_oz
	var foam_pct: float = (_foam_oz / total) if total > 0.0 else 0.0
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
		"perfect":   msg = "Perfect pour! Clear, bubbly, full glass." if _no_head else "Perfect pour! Clean head, full glass."; col = Color(0.45, 0.95, 0.5)
		"underpour": msg = "Short pour — the fizz dropped. Let it settle, then top it up." if _no_head else "Short pour — that glass looked half-empty."; col = Color(1.0, 0.7, 0.3)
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

## Map the glass state to a pour_tag (ServeScore vocabulary + "foamy"). Bubbles
## still rising through the beer count as the head they're about to become.
func _grade() -> String:
	_foam_resync()
	var total: float = _total_oz()
	var foam: float = _foam_oz + (_cloud_c + _cloud_f) / (1.0 - FOAM_PHI0)
	if total >= _over or _spilled_oz >= SPILL_OVERPOUR_OZ:
		return "overpour"
	if _no_head:
		total = _liquid_oz + _f_liq      # the fizz is about to be gone: only what's left fills the glass
	if total < _under:
		return "underpour"
	if _no_head:      # nothing to build on top: a full glass is a perfect one
		return "perfect" if total >= _tt_lo or _roll_quality() else "underpour"
	if foam >= _foamy:
		return "foamy"
	if foam < _flat:
		return "flat"
	if total >= _tt_lo and total <= _tt_hi \
			and foam >= _th_lo and foam <= _th_hi:
		return "perfect"
	# TaproomProduction Quality skill tree: chance of a perfect pour anyway —
	# only for a pour that actually landed in the glass, not an over/underpour.
	if _roll_quality():
		return "perfect"
	# Inside the glass but outside the ideal band — gentle miss. A head a touch over
	# the band is a GENEROUS pour (still a good beer), not "a glass of foam".
	if foam > _th_hi:
		return "lively"
	if foam < _th_lo:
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
	_flush_cloud()
	if _has_poured and _total_oz() > 0.05 and _serve_slots > 0 and _clean_total() > 0:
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
func set_beer_look(srm: float, haze: float, color = null) -> void:
	if _draw == null:
		return
	if color != null:
		_draw.beer_color = color
	elif srm > 0.5:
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
			"logo_tex", "logo_v", "logo_h", "foam_wet", "rocky", "glass_h_cm", "foam_peak_vf"]:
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
	_foam_resync()
	var excess: float = _total_oz() - _held_oz()
	if excess > 0.0005:
		var amt: float = minf(excess, maxf(excess * SPILL_FLOW_PER_SEC, SPILL_MIN_OZ_PER_SEC) * delta)
		var f: float = minf(amt, _foam_oz)
		if f > 0.0:
			var k: float = 1.0 - f / maxf(_foam_oz, 0.0001)
			_fg_c *= k
			_fg_f *= k
			_f_liq *= k
			_foam_total()
		# then the beer itself pours off — with the bubbles still rising in it
		var beer_in: float = _liquid_oz + _cloud_c + _cloud_f
		var b: float = minf(amt - f, beer_in)
		if b > 0.0:
			var kb: float = 1.0 - b / maxf(beer_in, 0.0001)
			_liquid_oz *= kb
			_cloud_c *= kb
			_cloud_f *= kb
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

## Where the tap stream goes right now (see PourDraw.stream_path) — solved on the
## glass drawing's geometry, so it follows the real shape + tilt + beer level.
func _stream_contact() -> Dictionary:
	if _draw == null:
		return {}
	_draw.tilt_deg = _tilt_deg
	_draw.liquid_oz = _liquid_oz
	_draw.cloud_oz = _cloud_c + _cloud_f
	_draw.foam_oz = _foam_oz
	_draw.capacity_oz = _cap_oz
	_draw.flow_oz_s = _effective_pour_rate()
	return _draw.stream_path()

## Everything in the glass you can see: beer + the bubbles rising in it + the head.
func _total_oz() -> float:
	return _liquid_oz + _cloud_c + _cloud_f + _foam_oz

func _foam_total() -> void:
	_foam_oz = _fg_c + _fg_f + _f_liq
	_foam_sync = _foam_oz

## Tools and tests may set _foam_oz directly: split it into a settled head
## (mostly fine bubbles, a little beer) so the physics carry on from there.
func _foam_resync() -> void:
	if absf(_foam_oz - _foam_sync) < 0.0001:
		return
	var f: float = maxf(_foam_oz, 0.0)
	var gas: float = _fg_c + _fg_f
	var coarse_share: float = (_fg_c / gas) if gas > 0.0001 else 0.15
	_f_liq = f * 0.10
	_fg_c = (f - _f_liq) * coarse_share
	_fg_f = f - _f_liq - _fg_c
	_foam_total()

## Gas reaches the head, carrying ~¼ of its volume in beer up with it.
func _add_head(gas_c: float, gas_f: float) -> void:
	_fg_c += maxf(gas_c, 0.0)
	_fg_f += maxf(gas_f, 0.0)
	var liq: float = minf((maxf(gas_c, 0.0) + maxf(gas_f, 0.0)) * FOAM_PHI0 / (1.0 - FOAM_PHI0), maxf(_liquid_oz, 0.0))
	_liquid_oz -= liq
	_f_liq += liq
	_foam_total()

## `q` oz of beer just left the tap: how much gas does it bring into the glass?
## (See the "Pour physics" notes at the top.)
func _pour_physics(q: float, dt: float) -> void:
	var sp: Dictionary = _stream_contact()
	if sp.is_empty() or q <= 0.0:
		_cloud_f += q * CO2_BASE * _carb_foam_mult
		return
	var ev: Vector2 = sp.get("entry_v", Vector2.ZERO)
	var v: float = ev.length()                          # cm/s where it meets the beer
	var film: bool = bool(sp.get("entry_film", false))
	var pool: float = float(sp.get("pool_depth_cm", 0.0))
	var air: float = 0.0
	var pen: float = 1.0
	if film:
		air = K_FILM * pow(v / 100.0, 2.0)
	else:
		_plunging = true
		air = K_AIR * pow(maxf(0.0, (v - V_ENTRAIN_CM_S) / 100.0), 1.5)
		pen = PEN_CM_PER_MS * v / 100.0
		if pool < pen:
			# a shallow pool: the jet reaches what's under it. Square onto a flat floor
			# it splashes back up (more air); onto a steep wall under a thin wedge of
			# beer it glances off and skids along the wall (much less).
			var square: float = pow(float(sp.get("bottom_cos", 1.0)), 8.0) * (1.0 + K_SPLASH)
			air *= 1.0 + (square - 1.0) * pow(1.0 - pool / maxf(pen, 0.01), 2.0)
		_churn = minf(1.0, _churn + (CHURN_BUILD_PER_SEC + CHURN_DROP_BONUS * float(sp.get("plunge", 0.0))) * dt)
	air += K_WALL * float(sp.get("wall_vn2", 0.0))      # splattering off the wall on the way
	if _froth_timer > 0.0:                              # a sputtering restart carries air in
		air += RESTART_FROTH_BONUS * _froth_strength * (_froth_timer / RESTART_FROTH_SEC)
	var gc: float = q * air
	var gf: float = q * _carb_foam_mult * (CO2_BASE + CO2_AIR * air)
	_cloud_c += gc
	_cloud_f += gf
	_gas_c_rate += gc / maxf(dt, 0.0001)
	_gas_f_rate += gf / maxf(dt, 0.0001)
	var depth: float = clampf(minf(pool + 0.3, maxf(pen, 1.0)), 0.6, 12.0)
	_cloud_depth = lerpf(_cloud_depth, depth, clampf(dt * 4.0, 0.0, 1.0))

## The bubble cloud rises into the head: big air bubbles fast, fine CO2 slowly;
## the churn keeps dragging them back down.
func _cloud_rise(dt: float) -> void:
	if _cloud_c + _cloud_f <= 0.0:
		return
	var d: float = maxf(_cloud_depth, 0.6)
	var hold: float = 1.0 - 0.6 * _churn
	var oc: float = _cloud_c * (1.0 - exp(-RISE_COARSE_CM_S / d * hold * dt))
	var of: float = _cloud_f * (1.0 - exp(-RISE_FINE_CM_S / maxf(d, _churn * 6.0) * hold * dt))
	_cloud_c -= oc
	_cloud_f -= of
	if _cloud_c + _cloud_f < 0.0005:
		oc += _cloud_c
		of += _cloud_f
		_cloud_c = 0.0
		_cloud_f = 0.0
	_add_head(oc, of)

## The head ages: its beer drains back down through the bubbles, gas diffuses from
## small bubbles into big ones, and bubbles pop at the top (big ones fast).
func _foam_age(dt: float) -> void:
	var gas: float = _fg_c + _fg_f
	if gas + _f_liq <= 0.00001:
		return
	var liq_min: float = gas * FOAM_PHI_DRY / (1.0 - FOAM_PHI_DRY)
	if _f_liq > liq_min:
		var dr: float = (_f_liq - liq_min) * (1.0 - exp(-dt / (FIZZ_TAU if _no_head else DRAIN_TAU)))
		_f_liq -= dr
		_liquid_oz += dr
	var st: float = maxf(_foam_stab, 0.2)
	if _no_head:
		var left: float = exp(-dt / FIZZ_TAU)
		_fg_f *= left
		_fg_c *= left
	var co: float = _fg_f * (1.0 - exp(-dt / (COARSEN_TAU * st)))
	_fg_f -= co + (_fg_f - co) * (1.0 - exp(-dt / (POP_FINE_TAU * st)))
	_fg_c += co
	_fg_c -= _fg_c * (1.0 - exp(-dt / (POP_COARSE_TAU * st)))
	if _fg_c + _fg_f < 0.002:                           # a dead head: its last beer runs back in
		_liquid_oz += _f_liq
		_fg_c = 0.0
		_fg_f = 0.0
		_f_liq = 0.0
	_foam_total()

## A seltzer's fizz falls before it reaches the bar: what beer was in it runs back into the glass.
func _drop_fizz() -> void:
	_liquid_oz += _f_liq
	_f_liq = 0.0
	_fg_c = 0.0
	_fg_f = 0.0
	_cloud_c = 0.0
	_cloud_f = 0.0
	_foam_total()
	_sync_draw()

## Bubbles still rising join the head now (serving / setting the glass down).
func _flush_cloud() -> void:
	var c: float = _cloud_c
	var f: float = _cloud_f
	_cloud_c = 0.0
	_cloud_f = 0.0
	_add_head(c, f)

## Multiplier on all CO2 breakout from the beer's carbonation (see CARB_*).
static func carb_foam_mult(vols: float) -> float:
	var s_now: float = maxf(vols / CO2_SAT_VOL - 1.0, 0.0)
	var s_ref: float = CARB_BASELINE_VOL / CO2_SAT_VOL - 1.0
	return clampf(pow(s_now / s_ref, CARB_FOAM_EXP), CARB_FOAM_MULT_MIN, CARB_FOAM_MULT_MAX)

## The beer style sets how long its head lasts and how it looks: wheat proteins
## and Belgian yeast give tall rocky heads; hop acids and roast stabilise; high
## alcohol, acidity and lactic bugs knock the head down. A hard seltzer keeps none at all.
func set_beer_style(style: String) -> void:
	var s: String = style.to_lower()
	_no_head = s.contains("seltzer")
	_refresh_instr()
	_foam_stab = 1.0
	_rocky = 0.0
	if s.contains("wheat") or s.contains("weiz") or s.contains("weiss") or s.contains("hefe") or s.contains("wit"):
		_foam_stab = 1.4
		_rocky = 1.0
	elif s.contains("belgian") or s.contains("tripel") or s.contains("dubbel") or s.contains("saison") \
			or s.contains("quad") or s.contains("farmhouse"):
		_foam_stab = 1.3
		_rocky = 0.8
	elif s.contains("sour") or s.contains("wild") or s.contains("gose") or s.contains("lambic") \
			or s.contains("berliner") or s.contains("kriek"):
		_foam_stab = 0.75
	elif s.contains("imperial") or s.contains("barrel") or s.contains("barley wine") or s.contains("barleywine"):
		_foam_stab = 0.85
	elif s.contains("ipa") or s.contains("pale") or s.contains("apa"):
		_foam_stab = 1.25
	elif s.contains("stout") or s.contains("porter"):
		_foam_stab = 1.2
	elif s.contains("light") or s.contains("lite"):
		_foam_stab = 0.8
	elif s.contains("pils") or s.contains("bitter") or s.contains("esb"):
		_foam_stab = 1.1

func _sync_draw() -> void:
	if _draw == null:
		return
	_foam_resync()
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
	# bubble size: the head's share of big bubbles (jet-dragged air + coarsened),
	# a little more for a TALL head; rocky styles read lumpier still
	var gas: float = _fg_c + _fg_f
	var coarse_ratio: float = (_fg_c / gas) if gas > 0.0001 else 0.0
	_draw.foam_coarse = clampf(coarse_ratio * 0.85 + clampf((_foam_oz - 1.0) / 4.0, 0.0, 1.0) * 0.2, 0.0, 1.0)
	_draw.foam_wet = clampf(_f_liq / maxf(_foam_oz, 0.0001), 0.0, 0.5) if _foam_oz > 0.0001 else 0.25
	_draw.rocky = _rocky
	_draw.foam_peak_vf = 0.0 if _no_head else _peak_vf      # no head, no lacing
	_draw.cloud_oz = _cloud_c + _cloud_f
	var region_oz: float = maxf(0.3, _cap_oz * clampf(_cloud_depth / maxf(_draw.glass_h_cm, 1.0), 0.05, 1.0))
	_draw.cloud_fine = clampf(_cloud_f / region_oz * 12.0, 0.0, 1.0)
	_draw.cloud_depth_cm = _cloud_depth
	_draw.flow_oz_s = _effective_pour_rate()
	_draw.anim_time = _anim_time
	_draw.liquid_oz = _liquid_oz
	_draw.foam_oz = _foam_oz
	_draw.capacity_oz = _cap_oz
	_draw.target_total_lo = _tt_lo
	_draw.target_total_hi = _tt_hi
	_draw.target_head_lo = 0.0 if _no_head else _th_lo
	_draw.target_head_hi = _flat if _no_head else _th_hi
	_draw.overflow_above = _over
	_draw.queue_redraw()
