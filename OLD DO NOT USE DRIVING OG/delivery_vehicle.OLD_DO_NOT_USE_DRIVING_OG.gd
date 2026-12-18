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
const TOP_SPEED_SCALE : float = 1.0

var vehicle_name : String = ""
var power_level  : int    = 0
var steer_level  : int    = 0
var brake_level  : int    = 0
var pallets      : Array  = []   # Array[DeliveryLoad], up to spec().pallet_slots

func _init(model_name: String = "") -> void:
	vehicle_name = model_name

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
	var side_num : float = 0.0
	var h_num    : float = 0.0
	var lr_lb    : float = 0.0   # actual LBS heavier on the RIGHT (+) vs LEFT (-)
	var fb_lb    : float = 0.0   # actual LBS heavier at the BACK (+) vs FRONT (-)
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
		side_num += pw * com["x_bias"]
		h_num    += pw * com["height"]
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
	# lopsided-load STEERING pull from the real lbs imbalance: nothing under
	# ~200 lb, ramping to full (1.0) by ~700 lb. + = heavy RIGHT (pulls right).
	var pull_over : float = clampf((absf(lr_lb) - 200.0) / (700.0 - 200.0), 0.0, 1.0)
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

	# ── straight line (REAL units: m/s, m/s^2, mph) ──
	const MPH60_MS : float = 26.8224   # 60 mph expressed in m/s
	var power_to_weight : float = power_eff / (total_w / 1000.0)   # hp per 1000 lb
	# 0-60 time from power-to-weight: PUNCHY arcade accel — best P:W (~89) -> ~1.7 s,
	# ~50 -> ~3.5 s. A load lowers P:W (total_w includes the pallet) so it slows.
	# (Top speed is unchanged; this only makes them reach it faster.)
	var zero_to_sixty : float = clampf(1.7 + (89.0 - power_to_weight) * 0.045, 1.5, 5.0)
	var accel_force : float = MPH60_MS / zero_to_sixty            # m/s^2 (const accel hits the 0-60)
	var top_mph : float = v.base_top_speed * TOP_SPEED_SCALE * (1.0 + 0.05 * power_level) \
						* clampf(1.0 - 0.12 * load_ratio, 0.72, 1.0)
	var top_speed : float = top_mph * 0.44704                    # m/s
	# braking: strong base, LENGTHENS with the weight of the truck + its beer load,
	# brake upgrade shortens it
	var brake_decel : float = lerpf(34.0, 11.0, pow(clampf(load_ratio, 0.0, 1.0), 0.7)) * brake_up  # m/s^2 — empty stops HARD; weight bites early (pow<1) so even a partial load hauls down slowly, a full load of beer coasts way out

	# ── grip: drivetrain/mount decide if load helps or hurts; tall load & roll
	#    cut it; steering upgrade lifts it. ──
	var traction_effect : float = v.traction_bias * load_ratio * 0.20
	var grip : float = 1.0
	grip *= (1.0 + traction_effect)
	grip *= (1.0 - 0.25 * com_height / max(v.roll_stiffness, 0.5))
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
		"roll":          clampf(com_height * (0.4 + 0.6 * load_ratio) / max(v.roll_stiffness, 0.5), 0.0, 1.2),
		"sway":          v.sway * load_ratio, # trailer pendulum, applied at speed
		"power_to_weight": power_to_weight,
	}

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
	return "%.0f lb | P:W %.1f | grip x%.2f | %s%s" % [
		h["total_weight"], h["power_to_weight"], h["grip"], bal, pull]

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
