# delivery_vehicle.gd
# ─────────────────────────────────────────────────────────────────────────────
# A player-owned delivery vehicle instance: which model it is, its upgrade
# levels (power / steering / brakes), and the pallet(s) currently loaded. It
# fuses the vehicle's personality (DeliveryVehicleDatabase) with the packed
# center-of-mass of each pallet (DeliveryLoad) into the final numbers the van
# controller drives with.
#
# Pure logic (RefCounted): headless-testable, serializes to a Dict.
# ─────────────────────────────────────────────────────────────────────────────
extends RefCounted
class_name DeliveryVehicle

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

## Global flat-out speed scale (accel is untouched — cars still snap off the line).
## Was 0.68 to keep tops low on the tiny test track; real districts (Crystal Oasis)
## have long straights, so run cars at (near) their spec top speeds.
const TOP_SPEED_SCALE : float = 1.05   # (2026-10-31, user: ~120 mph tops) Velvet ~121, range ~103-143

## ── OLD DO NOT USE DRIVING OG ────────────────────────────────────────────────
## true = the ORIGINAL driving model (constant accel, 1.5-3.5 s 0-60, one shared
## drift setup for every drivetrain, load only trims top speed by <=12%).
## false = the current model (below). The frozen OG copies were unused backups
## and are no longer shipped in the repo.
const USE_OLD_DRIVING_OG := false

# ── Current model tuning ─────────────────────────────────────────────────────
# REALISTIC 0-60 (user, 2026-10-17: "make it feel more real even if the acc has to go down"):
# the common real-world rule of thumb t = A + B x (lb per hp) — 2950 lb / 290 hp NSX = 4.9 s,
# 4250 / 425 Magnum SRT-8 = 4.8 s, a 200 hp hatch = 6.6 s. A load adds lb for the same hp.
const ZS_A         : float = 1.2
const ZS_B         : float = 0.36    # seconds per (lb / hp)
const ZS_MIN       : float = 3.5
const ZS_MAX       : float = 16.0
# (2026-11-24, user: accelerate faster, same top end) x the push at every speed. Top speed is set separately
# (top_mph) and the fade still lands on it, so this only gets you there sooner. 1.3 = 0-60 ~23% quicker.
const ACCEL_BOOST  : float = 1.3
# REALISTIC BRAKES: ~1 g on an empty car (100-0 ~300 ft). They keep that up to
# BRAKE_HEADROOM x the empty weight, past that the extra mass overwhelms them.
const BRAKE_G        : float = 1.6    # arcade-strong (2026-10-31, user: brakes too weak) — was 1.05 (~115 ft 60-0)
const BRAKE_HEADROOM : float = 1.25
# Top speed shrinks with total weight: base_top * (empty / total) ^ this.
const TOP_WEIGHT_EXP : float = 0.35
# Acceleration fades toward top speed: a(v) = a0 * (1 - (v / (top*FADE_OVERSHOOT)) ^ FADE_POW).
const FADE_POW       : float = 6.0    # was 3.0 — the pull died past 60; now strong until near the cap (user 2026-10-31)
const FADE_OVERSHOOT : float = 1.04   # a hair over top so the car actually reaches its cap
# Launch traction (weight on the DRIVEN wheels): full effect below LAUNCH_FULL_MS,
# fades out by LAUNCH_END_MS (~35 mph) where the car is power-limited instead.
const LAUNCH_FULL_MS : float = 6.0
const LAUNCH_END_MS  : float = 15.0
const LAUNCH_SQUAT   : float = 0.08   # weight shifts rearward under throttle (helps RWD, hurts FWD)
const LAUNCH_MIN     : float = 0.65
const LAUNCH_MAX     : float = 1.25
const AWD_LAUNCH     : float = 1.05   # all four wheels driven: steady, placement barely matters

# ── Height of the weight ─────────────────────────────────────────────────────
# The load's CG = the car's PALLET HEIGHT (bed_height_m: bed / rack / spoiler the
# pallet sits on) + the pallet deck + where the weight sits inside the stack.
# EVERY CAR NEEDS A MEASURED bed_height_m — it's one of the stats that makes a car
# what it is (Miata rack / NSX spoiler ride high = tippy; a wagon floor rides low).
const PALLET_DECK_M        : float = 0.14   # a 48x40 pallet is ~5.5" tall
const STACK_MAX_M          : float = 52.0 * 0.0254   # PalletStack.MAX_H_IN — center_of_mass()["height"] is a fraction of this
const CAR_CG_ABOVE_RIDE_M  : float = 0.34   # a bare car's own CG sits ~this far above its ride height
const CG_RISE_FULL_M       : float = 0.40   # a load that lifts the truck CG this much = full effect
const TRACK_OF_WIDTH       : float = 0.84   # wheel track as a share of body width

var vehicle_name : String = ""
var power_level  : int    = 0
var steer_level  : int    = 0
var brake_level  : int    = 0
var pallets      : Array  = []   # Array[DeliveryLoad], up to spec().pallet_slots

func _init(model_name: String = "") -> void:
	vehicle_name = model_name

## Fit the upgrades the player owns for this car: { "motor": level, "handling": level }.
func wear_upgrades(owned: Dictionary) -> void:
	power_level = maxi(power_level, int(owned.get("motor", 0)))
	steer_level = maxi(steer_level, int(owned.get("handling", 0)))
	brake_level = maxi(brake_level, int(owned.get("handling", 0)))

func spec() -> VDB.VehicleType:
	return VDB.find(vehicle_name)

# ── Loading ──────────────────────────────────────────────────────────────────

func slots() -> int:
	var v = spec()
	return v.pallet_slots if v else 1

func can_add_pallet() -> bool:
	return pallets.size() < slots()

## Accepts either a DeliveryLoad (grid) or a PalletPack (continuous) — both
## expose total_weight() and center_of_mass(), which is all final_handling() uses.
func add_pallet(load) -> bool:
	if not can_add_pallet():
		return false
	pallets.append(load)
	return true

func total_load_lb() -> float:
	var w := 0.0
	for p in pallets:
		w += p.total_weight()
	return w

func total_weight_lb() -> float:
	var v = spec()
	var base : float = v.empty_weight if v else 3000.0
	return base + total_load_lb()

# ── The whole point: combined handling ───────────────────────────────────────
# Everything the controller needs, with vehicle personality + upgrades + how the
# pallets are packed all folded together.

func final_handling() -> Dictionary:
	var v = spec()
	if v == null:
		return {}

	var load    : float = total_load_lb()
	var total_w : float = v.empty_weight + load
	var cap     : float = max(v.capacity * v.pallet_slots, 1.0)
	var load_ratio : float = clampf(load / cap, 0.0, 1.5)

	# ── longitudinal balance + lateral pull + load height, across all pallets ──
	# vehicle frame: -1 = nose, +1 = tail.
	var long_num : float = v.empty_weight * v.engine_bias
	# REAR-AXLE weight (lbs) by the lever rule: axles sit at -0.5 (front) / +0.5 (rear)
	# in the -1..+1 frame, so an item at x puts (x + 0.5) of its weight on the rear.
	# Past the rear axle (> +0.5) that's >100%: it LIFTS the nose. The bare car's
	# split comes from engine_bias (-0.45 -> ~37% rear, +0.55 -> ~67% rear).
	var rear_lb  : float = v.empty_weight * (0.5 + 0.3 * v.engine_bias)
	var side_num : float = 0.0
	var h_num    : float = 0.0
	var lr_lb    : float = 0.0   # actual LBS heavier on the RIGHT (+) vs LEFT (-)
	var fb_lb    : float = 0.0   # actual LBS heavier at the BACK (+) vs FRONT (-)
	# HEIGHT OF THE WEIGHT, in real metres above the road: how high THIS car carries
	# the pallet (its bed / rack / spoiler) + how high the weight sits inside the stack.
	var bed_m    : float = bed_floor_m(v)
	var car_cg_m : float = v.ride_height_m + CAR_CG_ABOVE_RIDE_M
	var cg_num   : float = v.empty_weight * car_cg_m
	for i in pallets.size():
		var p = pallets[i]
		var com = p.center_of_mass()
		var pw  : float = com["weight"]
		# where THIS pallet rides: a 2-pallet car moves them to per-slot spots when both are loaded
		var mount : float = v.mount_offset
		if pallets.size() >= 2 and i < v.slot_mount_offsets.size():
			mount = float(v.slot_mount_offsets[i])
		# a pallet packed toward its back nudges the mount a touch further back
		long_num += pw * (mount + 0.25 * com["y_bias"])
		rear_lb  += pw * clampf(mount + 0.25 * com["y_bias"] + 0.5, -0.5, 1.6)
		side_num += pw * com["x_bias"]
		h_num    += pw * com["height"]
		cg_num   += pw * (bed_m + PALLET_DECK_M + com["height"] * STACK_MAX_M)
		if p.has_method("weight_distribution"):
			var wd = p.weight_distribution()
			lr_lb += wd["right"] - wd["left"]   # actual lbs
			fb_lb += wd["back"] - wd["front"]   # + = back-heavy
		else:
			lr_lb += com["x_bias"] * pw          # proxy for non-PalletStack loads
			fb_lb += com["y_bias"] * pw
	var long_com : float = long_num / max(total_w, 1.0)
	var side_pull: float = side_num / max(total_w, 1.0)
	var com_height : float = h_num / max(load, 1.0) if load > 0.0 else 0.0
	# the whole truck's CG (car + beer). cg_rise 0..1 = how far the load lifted it
	# (0 = empty / low, 1 = +CG_RISE_FULL_M). A high bed AND a tall stack both count.
	var cg_m : float = cg_num / max(total_w, 1.0)
	var cg_rise : float = clampf((cg_m - car_cg_m) / CG_RISE_FULL_M, 0.0, 1.0)
	# static stability factor: half the track over the CG height (tall + narrow = tippy)
	var ssf : float = (v.width_m * TRACK_OF_WIDTH * 0.5) / max(cg_m, 0.2)
	# lopsided-load STEERING pull from the real lbs imbalance: nothing under
	# ~200 lb, ramping to full (1.0) by ~700 lb. + = heavy RIGHT (pulls right).
	# A HIGH lopsided load levers the car over harder, so height adds to the pull.
	var pull_over : float = clampf((absf(lr_lb) - 200.0) / (700.0 - 200.0) * (1.0 + 0.6 * cg_rise), 0.0, 1.0)
	var steer_pull : float = signf(lr_lb) * pow(pull_over, 2.0)   # curved: gentle creep just past 200 lb (~2.5 s to wander), full yank past 700 lb
	var load_asym : float = signf(lr_lb) * pull_over   # linear 200..700: turn-rate asymmetry (+ = heavy right)
	# DRIVE-AXLE TRACTION: weight OVER the driven axle grips; hung the wrong way
	# (behind a RWD rear axle, or off a FWD nose) it loses grip. The sign comes
	# from THIS truck's load spot (mount_offset) + drivetrain; magnitude from the
	# front/back lbs on the same 200..700 curve as the L/R pull. AWD ~ immune.
	var axle : float = 0.5 if v.drivetrain == "RWD" else (-0.5 if v.drivetrain == "FWD" else 0.0)
	var back_helps : float = signf(axle - v.mount_offset)   # + = back-stacking loads the driven axle
	var helpful : float = back_helps * fb_lb                # >0 loads the drive axle (grip), <0 unloads it
	var fb_over : float = clampf((absf(fb_lb) - 200.0) / (700.0 - 200.0), 0.0, 1.0)
	var awd_scale : float = 0.15 if v.drivetrain == "AWD" else 1.0
	var trac_factor : float = (1.0 + 0.18 * fb_over * awd_scale) if helpful >= 0.0 else (1.0 - 0.42 * fb_over * awd_scale)

	# ── upgrades ──
	var power_eff : float = v.base_power * (1.0 + VDB.POWER_PER_LEVEL * power_level)
	var brake_up  : float = 1.0 + VDB.BRAKE_PER_LEVEL  * brake_level
	var steer_up  : float = 1.0 + VDB.STEER_RESPONSE_PER_LEVEL * steer_level
	var grip_up   : float = 1.0 + VDB.STEER_GRIP_PER_LEVEL     * steer_level

	ssf *= grip_up   # more grip corners harder: stiffer springs keep a tall pallet just as safe

	# ── straight line (REAL units: m/s, m/s^2, mph) ──
	const MPH60_MS : float = 26.8224   # 60 mph expressed in m/s
	var power_to_weight : float = power_eff / (total_w / 1000.0)   # hp per 1000 lb
	var zero_to_sixty : float
	var accel_force : float
	var top_mph : float
	var launch_mult : float = 1.0
	# share of the car's weight on the DRIVEN wheels, with throttle squat (AWD = all of it)
	var rear_share : float = clampf(rear_lb / max(total_w, 1.0), 0.1, 0.95)
	var drive_share : float = 1.0
	if v.drivetrain == "RWD":
		drive_share = clampf(rear_share + LAUNCH_SQUAT, 0.1, 1.0)
	elif v.drivetrain == "FWD":
		drive_share = clampf(1.0 - rear_share - LAUNCH_SQUAT, 0.1, 1.0)
	if USE_OLD_DRIVING_OG:
		# OLD DO NOT USE DRIVING OG — punchy constant accel, best P:W (~89) -> ~1.7 s
		zero_to_sixty = clampf(1.7 + (89.0 - power_to_weight) * 0.045, 1.5, 5.0)
		accel_force = MPH60_MS / zero_to_sixty            # m/s^2 (const accel hits the 0-60)
		top_mph = v.base_top_speed * TOP_SPEED_SCALE * (1.0 + 0.05 * power_level) \
							* clampf(1.0 - 0.12 * load_ratio, 0.72, 1.0)
	else:
		# top speed: heavier = lower, (empty/total)^0.35 — a full pallet costs ~15%
		top_mph = v.base_top_speed * TOP_SPEED_SCALE * (1.0 + 0.05 * power_level) \
							* pow(v.empty_weight / max(total_w, 1.0), TOP_WEIGHT_EXP)
		# launch grip: weight pressing on the driven tyres (0.5 share ~ neutral 1.0)
		launch_mult = AWD_LAUNCH if v.drivetrain == "AWD" \
					  else clampf(0.55 + 0.9 * drive_share, LAUNCH_MIN, LAUNCH_MAX)
		# baseline 0-60 from P:W (the NEUTRAL-grip time); a0 is solved so the fading
		# accel curve hits exactly that, then the real 0-60 re-runs it WITH launch grip.
		var zs_base : float = clampf(ZS_A + ZS_B * (total_w / max(power_eff, 1.0)), ZS_MIN, ZS_MAX)
		var top_ms : float = top_mph * 0.44704
		accel_force = _inv_accel_integral(top_ms, 1.0) / zs_base * ACCEL_BOOST
		zero_to_sixty = _inv_accel_integral(top_ms, launch_mult) / accel_force
	var top_speed : float = top_mph * 0.44704                    # m/s
	# braking: strong base, LENGTHENS with the weight of the truck + its beer load,
	# brake upgrade shortens it
	var brake_decel : float = BRAKE_G * 9.81 * minf(1.0, v.empty_weight * BRAKE_HEADROOM / max(total_w, 1.0)) * brake_up   # m/s^2 — real brakes: ~1 g until the load outweighs them
	# WHERE the weight sits changes the stop too: a HIGH load surges forward and
	# overloads the front tyres, and a tail-heavy truck has little weight up front
	# where most of the braking happens. Both lengthen the stop.
	var tail_heavy : float = clampf((rear_share - 0.58) / 0.25, 0.0, 1.0)
	brake_decel *= clampf(1.0 - 0.24 * cg_rise - 0.15 * tail_heavy, 0.6, 1.0)
	# under hard braking the weight pitches forward: a high and/or nose-heavy load
	# LIFTS THE REAR, so the tail goes light and can step out if you brake mid-turn.
	var nose_heavy : float = clampf((0.48 - rear_share) / 0.2, 0.0, 1.0)
	# it is the LOAD that does this — an empty car (just its own engine up front) brakes normally
	var rear_light : float = clampf(0.85 * cg_rise + 0.6 * nose_heavy * clampf(load_ratio * 1.5, 0.0, 1.0), 0.0, 1.0)
	# body pitch: a high, heavy load dives harder on the brakes and squats harder
	# on the gas; a tail-heavy load sits nose-UP at rest (front-heavy = nose down).
	var pitch_gain : float = 1.0 + 1.2 * cg_rise + 0.4 * clampf(load_ratio, 0.0, 1.0)
	var dive_bias : float = clampf((0.5 - rear_share) * 2.0, -1.0, 1.0)   # + = nose-heavy
	var static_pitch : float = clampf((rear_share - 0.5) * 0.2, -0.05, 0.05) * clampf(load_ratio * 1.5, 0.0, 1.0)

	# ── grip: drivetrain/mount decide if load helps or hurts; tall load & roll
	#    cut it; steering upgrade lifts it. ──
	var traction_effect : float = v.traction_bias * load_ratio * 0.20
	var grip : float = 1.0
	grip *= (1.0 + traction_effect)
	grip *= (1.0 - 0.28 * cg_rise / max(v.roll_stiffness, 0.5))   # a raised CG (high bed + tall stack) loses grip
	grip *= trac_factor   # weight over/away from the driven axle
	grip *= grip_up
	grip = clampf(grip, 0.35, 1.6)

	return {
		"total_weight":  total_w,
		"load_ratio":    load_ratio,
		"top_speed":     top_speed,        # m/s
		"top_mph":       top_mph,
		"zero_to_sixty": zero_to_sixty,    # seconds
		"accel_force":   accel_force,      # m/s^2
		"brake_decel":   brake_decel,      # m/s^2
		"grip":          grip,
		"steer_response":steer_up,           # multiplier on base turn rate
		# balance: >0 tail-heavy (oversteer/loose), <0 nose-heavy (understeer/push)
		"balance":       long_com,
		"side_pull":     side_pull,           # >0 pulls right, <0 left
		"steer_pull":    steer_pull,          # -1..1, threshold+capped lbs imbalance (200..700)
		"load_asym":     load_asym,           # -1..1 linear: turn faster toward heavy side, slower toward light
		"drive_traction":trac_factor,        # <1 = load unloads the drive axle (loose), >1 = loads it (planted)
		"fb_lb":         fb_lb,               # raw lbs heavier back(+)/front(-)
		"imbalance_lb":  lr_lb,               # raw lbs heavier right(+)/left(-)
		"roll":          clampf(cg_rise * (0.4 + 0.6 * load_ratio) / max(v.roll_stiffness, 0.5), 0.0, 1.2),
		"stack_height":  com_height,          # 0..1 where the weight sits inside the stack
		"bed_m":         bed_m,               # how high this car carries the pallet floor (m)
		"cg_m":          cg_m,                # whole truck CG above the road (m)
		"cg_rise":       cg_rise,             # 0..1 how much the load raised the CG
		"ssf":           ssf,                 # static stability (half-track / CG): lower = tippier
		"rear_light":    rear_light,          # 0..1 how light the tail goes under hard braking
		"pitch_gain":    pitch_gain,          # x on squat / dive
		"dive_bias":     dive_bias,           # + nose-heavy (dives more), - tail-heavy (squats more)
		"static_pitch":  static_pitch,        # rad nose-up at rest (tail-heavy +)
		"sway":          v.sway * load_ratio, # trailer pendulum, applied at speed
		"power_to_weight": power_to_weight,
		"old_driving_og": USE_OLD_DRIVING_OG,
		"rear_share":    rear_share,          # 0..1 of total weight on the rear axle (static)
		"drive_share":   drive_share,         # 0..1 on the DRIVEN wheels at launch (AWD = 1)
		"launch_mult":   launch_mult,         # launch accel x (weight over the drive wheels)
	}

## Pallet floor height (m above the road) for a vehicle type. Every car should set
## bed_height_m from its model; the fallback is a rough guess and warns once.
static var _warned_bed := {}
static func bed_floor_m(v) -> float:
	if v.bed_height_m > 0.0:
		return v.bed_height_m
	if not _warned_bed.has(v.display_name):
		_warned_bed[v.display_name] = true
		push_warning("[DeliveryVehicle] %s has no bed_height_m — guessing %.2f m. Measure the pallet height from the model." % [v.display_name, v.height_m * 0.4])
	return v.height_m * 0.4

## Packing advice for THIS car, plus a verdict on the current pack.
## fb_lb = lbs heavier at the BACK (+) / FRONT (-); stack_height 0..1 (where the weight sits in the stack).
## Returns {lines: Array[String], good: int (-1 hurts / 0 neutral / +1 helps)}.
static func packing_advice(model_name: String, fb_lb: float, stack_height: float) -> Dictionary:
	var v = VDB.find(model_name)
	if v == null:
		return {"lines": [], "good": 0}
	var lines : Array = []
	var where : String = "up front" if v.pallet_mount == "front_trunk" else "in the back"
	lines.append("%s · %s · pallet rides %s, %.0f in off the road" % [v.display_name, v.drivetrain, where, bed_floor_m(v) / 0.0254])
	var good := 0
	if v.drivetrain == "AWD":
		lines.append("AWD: front/back barely matters — keep it centred and LOW.")
	else:
		var axle : float = 0.5 if v.drivetrain == "RWD" else -0.5
		var back_helps : float = signf(axle - v.mount_offset)   # + = stacking toward the back loads the drive wheels
		lines.append("%s: stack heavy pieces toward the %s — over the driven wheels." % [v.drivetrain, "BACK" if back_helps > 0.0 else "FRONT"])
		if absf(fb_lb) >= 200.0:
			good = 1 if back_helps * fb_lb > 0.0 else -1
			lines.append("✓ Weight is on the drive wheels — it'll hook up." if good > 0 else "✗ Weight is OFF the drive wheels — expect wheelspin and a loose %s." % ("tail" if v.drivetrain == "RWD" else "nose"))
	# height: the pallet's own height on this car + how high the weight sits in the stack
	var high_bed : bool = bed_floor_m(v) >= 0.7
	if stack_height > 0.45 or high_bed:
		lines.append("⚠ Heavy pieces LOW: a high load leans, stops longer and can TIP%s." % (" — this car carries its pallet high" if high_bed else ""))
		if stack_height > 0.45 and good >= 0:
			good = -1 if high_bed else good
	return {"lines": lines, "good": good}

## Current-model acceleration (m/s^2) at `speed`, before boost/surface multipliers.
## a0 * launch grip (fades out by ~35 mph) * power fade toward `top`.
## `top` is passed in so boost / dirt / grass caps reshape the curve too.
static func accel_curve(h: Dictionary, speed: float, top: float) -> float:
	var a0 : float = h.get("accel_force", 5.0)
	if h.get("old_driving_og", false):
		return a0   # OLD DO NOT USE DRIVING OG: flat accel all the way to the cap
	var lt : float = clampf((speed - LAUNCH_FULL_MS) / (LAUNCH_END_MS - LAUNCH_FULL_MS), 0.0, 1.0)
	var launch : float = lerpf(h.get("launch_mult", 1.0), 1.0, lt)
	var fade : float = 1.0 - pow(clampf(speed / maxf(top * FADE_OVERSHOOT, 0.1), 0.0, 1.0), FADE_POW)
	return a0 * launch * maxf(fade, 0.0)

## ∫ dv / shape(v) from 0 to 60 mph, where shape = launch * fade (a0 factored out).
## 0-60 time = this / a0, so a0 = this / target_time.
static func _inv_accel_integral(top_ms: float, launch_mult: float) -> float:
	const MPH60 : float = 26.8224
	const STEPS : int = 60
	var dv : float = MPH60 / STEPS
	var h := {"accel_force": 1.0, "launch_mult": launch_mult}
	var sum : float = 0.0
	for i in STEPS:
		var a : float = accel_curve(h, (i + 0.5) * dv, top_ms)
		sum += dv / maxf(a, 0.02)   # a car that can't reach 60 just reports a huge time
	return sum

## Short human verdict for tuning / tooltips.
func handling_summary() -> String:
	var h = final_handling()
	if h.is_empty():
		return "(unknown vehicle)"
	var bal := "neutral"
	if h["balance"] > 0.15:   bal = "loose / oversteer"
	elif h["balance"] < -0.15: bal = "push / understeer"
	var pull := ""
	if absf(h["side_pull"]) > 0.12:
		pull = "  pulls %s" % ("right" if h["side_pull"] > 0 else "left")
	var axle := ""
	if not h["old_driving_og"]:
		axle = " | drive axle %.0f%% -> launch x%.2f" % [h["drive_share"] * 100.0, h["launch_mult"]]
	return "%.0f lb | P:W %.1f | grip x%.2f | %s%s%s" % [
		h["total_weight"], h["power_to_weight"], h["grip"], bal, pull, axle]

# ── Serialization ────────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var pal := []
	for p in pallets:
		pal.append(p.to_dict())
	return {
		"vehicle_name": vehicle_name,
		"power_level": power_level, "steer_level": steer_level, "brake_level": brake_level,
		"pallets": pal,
	}

func from_dict(d: Dictionary) -> void:
	vehicle_name = str(d.get("vehicle_name", ""))
	power_level  = int(d.get("power_level", 0))
	steer_level  = int(d.get("steer_level", 0))
	brake_level  = int(d.get("brake_level", 0))
	pallets.clear()
	for e in d.get("pallets", []):
		var dl = DeliveryLoad.new()
		dl.from_dict(e)
		pallets.append(dl)
