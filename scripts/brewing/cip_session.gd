# cip_session.gd — the Sinner's-circle (TACT) scorer for a Clean-In-Place.
#
# Pure logic, no UI. The CIP popup fills one of these in as the player works
# (water volume, temperature, caustic dose accuracy, chosen cycle length,
# sprayball type, sani dose) and then calls compute() to turn it into a
# cleanliness score (0–1) and a base infection chance for the next batch.
#
# Sinner's circle: Time, temperature (Action = heat), Concentration and
# Mechanical action all trade off to reach a full clean. A by-the-book run
# (ran the sprayball's floor time, right temp, right concentration) scores 1.0.
# Go faster by turning up temp / concentration / mechanical — but you can't
# skip a factor entirely, and skipping a whole STEP (caustic or sani) is the
# 50%-infection failure.
#
# All constants here are gameplay-tunable; the shape matters more than the
# exact numbers.
extends RefCounted
class_name CipSession

# ── Mechanical action: three spray-ball tiers (upgradeable) ──────────────────
# Static/stationary = most time + most water; Rotary (rotating) = less of both;
# Gamma Jet = the least time + water. `mech_rate` shortens the calculated caustic
# time; `water` scales the charge you have to fill (better ball cleans on less).
const SPRAYBALL_ORDER: Array = ["static", "rotary", "gammajet"]
const SPRAYBALL_RATE: Dictionary = {
	"static":   1.0,   # baseline speed
	"rotary":   1.5,
	"gammajet": 2.0,   # fastest
}
const SPRAYBALL_WATER: Dictionary = {
	"static":   1.20,  # uses MORE water
	"rotary":   1.00,
	"gammajet": 0.80,  # uses the LEAST water
}
const SPRAYBALL_NAME: Dictionary = {
	"static":   "Static",
	"rotary":   "Rotary",
	"gammajet": "Gamma Jet",
}
# Cost to install this tier on a tank (capital upgrade).
const SPRAYBALL_UPGRADE_COST: Dictionary = {
	"rotary":   1500.0,
	"gammajet": 6000.0,
}

# ── Sinner's-circle TIME model ───────────────────────────────────────────────
# The player SETS three factors (mechanical = spray ball + pump, temperature =
# water, concentration = chemical) and the caustic TIME is CALCULATED to reach a
# clean: time = BASE_ENERGY / (mech_rate × temp_rate × conc_rate), clamped 20–120.
# Turn any factor up to shorten the run (more chemical costs more $).
const BASE_CAUSTIC_ENERGY: float = 30.0   # calibrated caustic CIP = 30 game-min
const MIN_CIP_MINUTES: int = 30
const MAX_CIP_MINUTES: int = 120
# Concentration the player can dial, in % caustic.
const CAUSTIC_PCT_MIN: float = 0.5
const CAUSTIC_PCT_MAX: float = 4.0

# ── Concentration standards (Sinner's "C") ──────────────────────────────────
# Hot caustic runs leaner (~1.5% @ ~140°F); ambient caustic runs richer (~2%).
const CAUSTIC_PCT_HOT: float    = 1.5
const CAUSTIC_PCT_AMBIENT: float = 2.0
# Dose model: caustic % is BY VOLUME of the water actually charged into the tank
# (not the tank's full volume — the charge is usually less than the cone).
# 1 gal = 128 fl oz, so 1% of a gallon = 1.28 oz.
# Cold/ambient 2% → 2.56 oz per gal of water; hot 1.5% → 1.92 oz per gal.
const FL_OZ_PER_GAL: float = 128.0
const CAUSTIC_OZ_PER_GAL_PER_PCT: float = FL_OZ_PER_GAL / 100.0   # 1.28
# Sani (Star San / PAA): 1 oz per 5 gallons = 0.2 oz/gal, run COLD.
const ACID_PCT: float = 1.0              # an acid wash at this strength strips all the beer stone
const BEER_STONE_PER_BATCH: float = 0.02 # how much each batch leaves behind
const SANI_OZ_PER_GAL: float = 0.2

# ── Temperature (Sinner's "T"/Action) ───────────────────────────────────────
# Caustic cleans better hot, best ~140–160°F. It does NOT denature, but too hot
# (>~175°F) bakes protein soils on and is an energy/safety loss → effectiveness
# falls off. Below ~90°F it's sluggish.
const CAUSTIC_TEMP_IDEAL_F: float  = 145.0
const CAUSTIC_TEMP_HOT_CAP_F: float = 165.0   # top of the good band
const CAUSTIC_TEMP_BAKE_F: float   = 185.0    # effectiveness fully penalised here

# ── Water fill ──────────────────────────────────────────────────────────────
# Open-100% cold/hot line flow. Used both for the visible fill and so a player
# can TIME the fill (e.g. clock a 5-gal bucket) instead of eyeballing.
const WATER_FLOW_GPM: float = 20.0
const TANK_FLOW_GPM: float = 40.0    # from a hot or cold water tank: it has its own outlet, so it comes faster
const BBL_TO_GAL: float = 31.0

# ── Cleanliness → infection banding ─────────────────────────────────────────
const CLEAN_PROPER: float   = 0.90   # at/above → ~clean
const CLEAN_MARGINAL: float = 0.60   # between marginal & proper → 25%
const INFECT_SKIPPED_STEP: float = 0.50
const INFECT_MARGINAL: float     = 0.25
const INFECT_PROPER: float       = 0.02

# ── Session inputs (filled in by the popup) ─────────────────────────────────
var water_gallons: float = 0.0
var min_water_gallons: float = 0.0      # anti-vortex prime floor for this tank
var manway_max_gallons: float = 0.0     # over this = past the manway (waste/flood)
var flow_share: float = 1.0            # how much of the flow the spray ball wants the pump gives
var cone_full_gallons: float = 0.0      # over this = climbing the body (wasted water + chem)
var temp_f: float = 70.0
var caustic_pct_target: float = CAUSTIC_PCT_AMBIENT   # concentration the player dialed
var caustic_accuracy: float = 0.0       # (legacy) pour accuracy 0–1, kept for save compat
var sprayball: String = "static"
var pump_on: bool = true                # mechanical action needs the pump running
var caustic_minutes: int = 0            # CALCULATED required caustic time (Sinner's output)
var caustic_run_minutes: int = 0        # how long the player actually ran it
var did_caustic: bool = false
var did_rinse: bool = false             # rinsed caustic before sani (Phase-2 depth; defaults ok)
var did_sani: bool = false
var sani_accuracy: float = 0.0          # sani pour accuracy 0–1
var beer_stone: float = 0.0             # 0–1 tank scale buildup (defeats sani contact)

# ── Static helpers the UI uses to build sensible targets ────────────────────

static func _tank_vol_gal(tank) -> float:
	var cap_bbl: float = float(tank.get("capacity_bbl")) if tank != null and tank.get("capacity_bbl") != null else 5.0
	return cap_bbl * BBL_TO_GAL

# ── CIP water charge from the tank's real CONE (12-17, user's rule) ─────────
# Brewers don't flood a tank to clean it: they charge JUST enough water that the
# pump never runs dry or pulls air. The spray device throws water at the walls;
# it runs back down into the cone and out the bottom valve to the pump. So the
# cone tip must always hold enough water to cover the time it takes the spray to
# come back down (≈ 20–30 s of flow), plus whatever the hoses + pump hold.
#   flow (gpm)   = SPRAY_GPM_PER_FT × tank circumference (× spray-ball tier)
#   prime  (min) = hose hold-up + flow × SUMP_MIN_PRIME   (below = pump sucks air)
#   target       = hose hold-up + flow × SUMP_MIN_TARGET  (comfortable charge)
#   cone full    = the cone's own volume (π r² h / 3) — above it the water's
#                  climbing the body: wasted water + chemical
#   manway       = water level at the manway → it pours out the door
# A 5 BBL (ø3 ft, 3 ft cone, static ball) → prime ~10.7 gal, aim ~13.6 gal, in a 53 gal cone.
const GAL_PER_FT3: float = 7.48052
const SPRAY_GPM_PER_FT: float = 2.5          # spray-device rule of thumb: gpm per ft of circumference
const SUMP_MIN_PRIME: float = 0.25           # minutes of flow sitting in the cone (the floor)
const SUMP_MIN_TARGET: float = 0.35          # minutes of flow sitting in the cone (comfortable)
const HOSE_RUN_FT: float = 40.0              # supply + return hose, total length
const MANWAY_ABOVE_KNUCKLE_FT: float = 0.5   # side manway lip ~6 in above the cone/shell seam (user, 12-17)

## Real geometry of a tank's bottom, in feet. kind = "cone" (FV), "dish"
## (bright tank's shallow dished bottom) or "horizontal" (lying cylinder).
## Uses the tank's own dims; falls back to the catalog for its size + form.
static func tank_geometry(tank) -> Dictionary:
	var cap: float = float(tank.get("capacity_bbl")) if tank != null and tank.get("capacity_bbl") != null else 5.0
	var form: String = str(tank.get("tank_form")) if tank != null and tank.get("tank_form") != null else "normal"
	var orient: String = str(tank.get("orientation")) if tank != null and tank.get("orientation") != null else ("horizontal" if form == "horizontal" else "vertical")
	var tiles = tank.get("footprint_tiles") if tank != null else null
	var height = tank.get("height_ft") if tank != null else null
	var cone = tank.get("cone_drop_ft") if tank != null else null
	if tiles == null or height == null or cone == null:
		var d: Dictionary = VesselFactory.horizontal_dims(int(roundf(cap))) if orient == "horizontal" \
				else VesselFactory.fermentor_dims(int(roundf(cap)), form)
		tiles = d["footprint_tiles"]; height = d["height_ft"]; cone = d["cone_drop_ft"]
	if orient == "horizontal":
		return {"kind": "horizontal", "dia_ft": float(height), "length_ft": float(tiles) * 3.0,
			"bottom_ft": 0.0, "body_ft": float(height), "top_manway": false, "cap_bbl": cap}
	var dia: float = float(tiles) * 3.0
	var drop: float = maxf(float(cone), 0.1)
	var kind: String = "dish" if drop < dia * 0.35 else "cone"
	var body: float = maxf(float(height) - drop - 1.5, 1.0)   # minus dome + legs, roughly
	return {"kind": kind, "dia_ft": dia, "length_ft": 0.0, "bottom_ft": drop, "body_ft": body,
		"top_manway": cap <= 5.0 and kind == "cone", "cap_bbl": cap}

## Volume (gal) below a water level `h` ft above the tank's lowest point.
## Cone: V ∝ h³ (narrow tip fills fast); dish ≈ paraboloid V ∝ h²; then the
## straight body adds π r² per ft. Horizontal: circular segment × length.
static func gal_at_level(g: Dictionary, h: float) -> float:
	var r: float = float(g["dia_ft"]) * 0.5
	if String(g["kind"]) == "horizontal":
		var hh: float = clampf(h, 0.0, 2.0 * r)
		var seg: float = r * r * acos((r - hh) / r) - (r - hh) * sqrt(maxf(2.0 * r * hh - hh * hh, 0.0))
		return seg * float(g["length_ft"]) * GAL_PER_FT3
	var bh: float = float(g["bottom_ft"])
	var n: float = 3.0 if String(g["kind"]) == "cone" else 2.0
	var full_bottom: float = PI * r * r * bh / n * GAL_PER_FT3
	if h <= bh:
		return full_bottom * pow(maxf(h, 0.0) / bh, n)
	return full_bottom + PI * r * r * (h - bh) * GAL_PER_FT3

## Water level (ft above the lowest point) holding `gal` — inverse of gal_at_level.
static func level_for_gal(g: Dictionary, gal: float) -> float:
	if gal <= 0.0:
		return 0.0
	var r: float = float(g["dia_ft"]) * 0.5
	if String(g["kind"]) == "horizontal":
		var lo: float = 0.0
		var hi: float = 2.0 * r
		for i in 40:
			var mid: float = (lo + hi) * 0.5
			if gal_at_level(g, mid) < gal: lo = mid
			else: hi = mid
		return (lo + hi) * 0.5
	var bh: float = float(g["bottom_ft"])
	var n: float = 3.0 if String(g["kind"]) == "cone" else 2.0
	var full_bottom: float = gal_at_level(g, bh)
	if gal <= full_bottom:
		return bh * pow(gal / full_bottom, 1.0 / n)
	return bh + (gal - full_bottom) / (PI * r * r * GAL_PER_FT3)

## Gallons in the full cone (or dished bottom / lower quarter of a horizontal).
static func cone_full_for_tank(tank) -> float:
	var g: Dictionary = tank_geometry(tank)
	if String(g["kind"]) == "horizontal":
		return gal_at_level(g, float(g["dia_ft"]) * 0.25)
	return gal_at_level(g, float(g["bottom_ft"]))

## Spray-device flow the pump has to keep fed (gpm): ~2.5 gpm per foot of tank
## circumference; long horizontals run two balls. Better balls use less.
static func spray_flow_gpm(tank, ball: String = "") -> float:
	var g: Dictionary = tank_geometry(tank)
	var circ: float = PI * float(g["dia_ft"])
	if String(g["kind"]) == "horizontal" and float(g["length_ft"]) > 3.0 * float(g["dia_ft"]):
		circ *= 2.0
	return SPRAY_GPM_PER_FT * circ * sprayball_water_mult(_ball_for(tank, ball))

## Water the hoses + pump hold while running. Bigger tanks → fatter hose
## (1.5" on a 5 BBL up to 3" on the big ones).
static func hose_holdup_gal(tank) -> float:
	var dia: float = float(tank_geometry(tank)["dia_ft"])
	var id_in: float = clampf(1.5 + (dia - 3.0) * 0.25, 1.5, 3.0)
	var r_ft: float = id_in / 24.0
	return PI * r_ft * r_ft * HOSE_RUN_FT * GAL_PER_FT3

static func _ball_for(tank, ball: String) -> String:
	if ball != "":
		return ball
	if tank != null and tank.get("cip_sprayball") != null:
		return str(tank.get("cip_sprayball"))
	return "static"

## Prime floor (gallons): below this the pump runs dry / pulls air (vortex).
static func min_water_for_tank(tank, ball: String = "") -> float:
	return hose_holdup_gal(tank) + spray_flow_gpm(tank, ball) * SUMP_MIN_PRIME

## Comfortable charge — the sweet spot, sitting low in the cone.
static func fill_target_for_tank(tank, ball: String = "") -> float:
	return hose_holdup_gal(tank) + spray_flow_gpm(tank, ball) * SUMP_MIN_TARGET

## Water at the manway lip — fill to here and it pours out the door. A 5 BBL's
## manway is on TOP, so it'd take the whole body.
static func manway_max_for_tank(tank) -> float:
	var g: Dictionary = tank_geometry(tank)
	if String(g["kind"]) == "horizontal":
		return gal_at_level(g, float(g["dia_ft"]) * 0.5)
	var above: float = float(g["body_ft"]) if bool(g["top_manway"]) else MANWAY_ABOVE_KNUCKLE_FT
	return gal_at_level(g, float(g["bottom_ft"]) + above)

static func water_flow_gpm() -> float:
	return WATER_FLOW_GPM

## Water-charge multiplier for a spray ball (static uses more, gamma jet less).
static func sprayball_water_mult(ball: String) -> float:
	return float(SPRAYBALL_WATER.get(ball, 1.0))

## Display name for a spray-ball tier.
static func sprayball_display(ball: String) -> String:
	return String(SPRAYBALL_NAME.get(ball, ball.capitalize()))

## The next upgrade tier above `ball`, or "" if already the best.
static func next_sprayball(ball: String) -> String:
	var i: int = SPRAYBALL_ORDER.find(ball)
	if i < 0 or i >= SPRAYBALL_ORDER.size() - 1:
		return ""
	return String(SPRAYBALL_ORDER[i + 1])

static func caustic_pct_for_temp(hot: bool) -> float:
	return CAUSTIC_PCT_HOT if hot else CAUSTIC_PCT_AMBIENT

## oz of caustic needed to hit `pct` in `gallons` of water — the pour target line.
static func target_caustic_oz(gallons: float, pct: float) -> float:
	return maxf(gallons * pct * CAUSTIC_OZ_PER_GAL_PER_PCT, 0.1)

## The % caustic you actually made by pouring `oz` into `gallons` of water
## (inverse of target_caustic_oz — used after the pour mini-game).
static func caustic_pct_from_oz(oz: float, gallons: float) -> float:
	return oz / maxf(gallons * CAUSTIC_OZ_PER_GAL_PER_PCT, 0.001)

## oz of sanitizer for `gallons` of water (1 oz : 5 gal).
static func target_sani_oz(gallons: float) -> float:
	return maxf(gallons * SANI_OZ_PER_GAL, 0.1)

## Human grade for a dose accuracy (0–1), for UI readouts.
static func _grade_string(acc: float) -> String:
	if acc >= 0.95: return "On target"
	if acc >= 0.70: return "Good"
	if acc >= 0.40: return "Off target"
	return "Way off"

static func _grade_col(acc: float) -> Color:
	if acc >= 0.95: return Color(0.4, 1.0, 0.4)
	if acc >= 0.70: return Color(1.0, 0.9, 0.3)
	if acc >= 0.40: return Color(1.0, 0.6, 0.3)
	return Color(1.0, 0.4, 0.3)

# ── The three SET factors → their cleaning-speed rates ──────────────────────

## Mechanical rate: spray ball type, but only if the pump is running (no flow
## control — the pump is simply on or off).
static func mech_rate(ball: String, is_pump_on: bool) -> float:
	if not is_pump_on:
		return 0.0
	return float(SPRAYBALL_RATE.get(ball, 1.0))

## Temperature rate: caustic works much faster hot (best ~150°F). It doesn't
## denature, but too hot (>165°F) bakes soils on → the rate falls back off.
static func temp_rate(t: float) -> float:
	if t <= 70.0:
		return 1.0
	if t <= CAUSTIC_TEMP_IDEAL_F:
		return lerpf(1.0, 3.0, (t - 70.0) / (CAUSTIC_TEMP_IDEAL_F - 70.0))   # 70→1.0, 145→3.0
	if t <= CAUSTIC_TEMP_HOT_CAP_F:
		return 3.0
	return lerpf(3.0, 1.2, clampf((t - CAUSTIC_TEMP_HOT_CAP_F) / (CAUSTIC_TEMP_BAKE_F - CAUSTIC_TEMP_HOT_CAP_F), 0.0, 1.0))

## Concentration rate: relative to the standard for this temp (hot caustic runs
## leaner, so the same % is more effective hot). More chemical → faster (to 2×).
static func conc_rate(actual_pct: float, standard_pct: float) -> float:
	if standard_pct <= 0.0:
		return 1.0
	return clampf(actual_pct / standard_pct, 0.4, 2.0)

## The standard caustic % for a given temp (hot = leaner).
static func standard_pct_for_temp(t: float) -> float:
	return CAUSTIC_PCT_HOT if t >= 130.0 else CAUSTIC_PCT_AMBIENT

## Calculate the required caustic minutes from the three set factors.
static func required_minutes_for(mech: float, tr: float, cr: float) -> int:
	var denom: float = maxf(mech * tr * cr, 0.01)
	return int(clampf(roundf(BASE_CAUSTIC_ENERGY / denom), float(MIN_CIP_MINUTES), float(MAX_CIP_MINUTES)))

# ── Instance convenience: the three rates + the calculated time ─────────────

func mech_rate_now() -> float:
	return mech_rate(sprayball, pump_on) * flow_share

func temp_rate_now() -> float:
	return temp_rate(temp_f)

func conc_rate_now() -> float:
	return conc_rate(caustic_pct_target, standard_pct_for_temp(temp_f))

## The Sinner's-circle OUTPUT: how long this caustic CIP must run (30–120 min).
## CellarCIP Speed skill tree: a practiced crew runs the same cycle faster —
## still never under the physical MIN_CIP_MINUTES floor.
func required_minutes() -> int:
	var base: int = required_minutes_for(mech_rate_now(), temp_rate_now(), conc_rate_now())
	var speed_pct: float = SkillTreeDatabase.max_effect("CellarCIP", "SPEED", "percent", SkillTreeProgress.unlocked)
	if speed_pct > 0.0:
		return maxi(MIN_CIP_MINUTES, int(roundf(float(base) * (1.0 - speed_pct / 100.0))))
	return base

## Water-band factor for the FINAL clean (pump air / manway flood hurt coverage).
func _water_factor() -> float:
	if min_water_gallons > 0.0 and water_gallons < min_water_gallons:
		return 0.65   # sucking air
	if manway_max_gallons > 0.0 and water_gallons > manway_max_gallons:
		return 0.90   # flooded / wasted
	return 1.0

# ── Build from a saved inputs dict (background timer stores this on the tank) ─
static func from_inputs(d: Dictionary) -> CipSession:
	var s := CipSession.new()
	s.water_gallons = float(d.get("water_gallons", 0.0))
	s.min_water_gallons = float(d.get("min_water_gallons", 0.0))
	s.manway_max_gallons = float(d.get("manway_max_gallons", 0.0))
	s.cone_full_gallons = float(d.get("cone_full_gallons", 0.0))
	s.temp_f = float(d.get("temp_f", 70.0))
	s.caustic_pct_target = float(d.get("caustic_pct_target", CAUSTIC_PCT_AMBIENT))
	s.sprayball = String(d.get("sprayball", "static"))
	s.pump_on = bool(d.get("pump_on", true))
	s.flow_share = float(d.get("flow_share", 1.0))
	s.caustic_minutes = int(d.get("required_minutes", 0))
	s.caustic_run_minutes = int(d.get("caustic_run_minutes", 0))
	s.did_caustic = bool(d.get("did_caustic", false))
	s.did_rinse = bool(d.get("did_rinse", false))
	s.did_sani = bool(d.get("did_sani", false))
	s.beer_stone = float(d.get("beer_stone", 0.0))
	return s

# ── Result ──────────────────────────────────────────────────────────────────

## Compute the outcome. With the time calculated to reach a clean, the risk is
## about whether the player actually RAN the full required cycle (and rinsed +
## sanitised). Cutting it short is the sloppy path; skipping a step is the 50%.
## Returns { cleanliness, infection_chance, band, notes, required_minutes }.
func compute() -> Dictionary:
	var notes: Array[String] = []
	var req: int = required_minutes()

	if not did_caustic:
		notes.append("No caustic cycle — soils left behind.")
	if not did_sani:
		notes.append("No sanitizer — nothing killed the bugs.")
	if not did_caustic or not did_sani:
		return {
			"cleanliness": 0.0, "infection_chance": INFECT_SKIPPED_STEP,
			"band": "skipped", "notes": notes, "required_minutes": req,
		}

	# How much of the required caustic cycle actually ran (letting it complete = 1).
	var run_frac: float = clampf(float(caustic_run_minutes) / maxf(float(req), 1.0), 0.0, 1.0)
	var caustic_power: float = run_frac * _water_factor() * (1.0 - clampf(beer_stone, 0.0, 1.0) * 0.7) * minf(1.0, flow_share / CipPump.WEAK)

	# Sani only works on a surface caustic cleaned, and only if rinsed first.
	var sani_effect: float = 1.0
	if not did_rinse:
		sani_effect *= 0.7
		notes.append("Sani ran on un-rinsed caustic — partly neutralised.")

	var cleanliness: float = clampf(caustic_power, 0.0, 1.0) * lerpf(0.55, 1.0, sani_effect)

	if beer_stone > 0.1:
		notes.append("Beer stone is building up (%.0f%%). An acid wash takes it off." % (beer_stone * 100.0))
	if flow_share < CipPump.WEAK:
		notes.append("The pump was too slow for the spray ball, which only dribbled.")
	if run_frac < 1.0:
		notes.append("Caustic cut short — ran %d of %d min." % [caustic_run_minutes, req])
	if water_gallons < min_water_gallons:
		notes.append("Under the prime line — pump pulling air.")
	elif manway_max_gallons > 0.0 and water_gallons > manway_max_gallons:
		notes.append("Filled over the manway — chemical wasted, gasket flooded.")
	elif cone_full_gallons > 0.0 and water_gallons > cone_full_gallons:
		notes.append("Filled past the cone — more water and chemical than the pump needed.")

	var band: String
	var infection: float
	if cleanliness >= CLEAN_PROPER:
		band = "proper"; infection = INFECT_PROPER
	elif cleanliness >= CLEAN_MARGINAL:
		band = "marginal"; infection = INFECT_MARGINAL
	else:
		band = "poor"; infection = INFECT_SKIPPED_STEP

	if band == "proper" and notes.is_empty():
		notes.append("Clean run — tank ready to fill.")

	return {
		"cleanliness": cleanliness, "infection_chance": infection,
		"band": band, "notes": notes, "required_minutes": req,
	}
