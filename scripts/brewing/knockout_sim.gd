# knockout_sim.gd — headless heat-exchanger model for knockout (KO).
#
# ONE source of truth for "what temperature is the wort leaving the HX at?",
# shared by the KO panel, the in-world pathway overlay and tests.
#
# TWO-STAGE PLATE HX (cold water and glycol NEVER mix):
#   Wort enters TOP-LEFT and leaves BOTTOM-RIGHT. Each coolant enters its own
#   stage TOP-RIGHT and leaves BOTTOM-LEFT, on its own line with its own valve.
#     Stage 1  cold water  (ground water, ~55°F)  → leaves to the HLT
#     Stage 2  glycol      (~28°F)                → leaves to the glycol return
#   The wort is cooled by stage 1, THEN by stage 2 (sequential, not averaged).
#
# CONVEYOR DELAY (transport lag):
#   Every moment's freshly cooled wort is a "parcel" that rides through the
#   plates to the outlet thermometer. Tweaks never reset anything — ten quick
#   glycol nudges arrive as ten small changes, in order. Travel speed tracks the
#   pump: faster pump = shorter lag, and parcels already inside speed up too.
#   The player is never told the time — they watch the outlet settle.
extends RefCounted
class_name KnockoutSim

const WORT_IN_TEMP_F: float = 200.0
const GLYCOL_TEMP_F: float = 28.0

## Flow capacity at 100% (gallons per minute)
const PUMP_MAX_GPM: float = 5.0
const COLD_MAX_GPM: float = 8.0
const GLYCOL_MAX_GPM: float = 3.0

## Stage effectiveness factors (higher = that stage pulls heat harder per gpm)
const WATER_HX_FACTOR: float = 0.7
const GLYCOL_HX_FACTOR: float = 0.9
const MAX_EFFECTIVENESS: float = 0.97

## Glycol ball valve: quick-opening — most of the flow happens early in travel.
const GLYCOL_CURVE: float = 0.4

## Seconds for wort to cross the HX to the outlet thermometer at 100% pump.
## At 50% pump it takes twice as long, at 20% five times (capped below).
const TRANSIT_AT_FULL_SEC: float = 1.5
const MAX_TRANSIT_SEC: float = 8.0
const MIN_FLOW_GPM: float = 0.05

## New parcel cadence and outlet thermometer smoothing
const PARCEL_INTERVAL_SEC: float = 0.05
const PARCEL_JUMP_F: float = 0.3
const OUTLET_SMOOTH_SEC: float = 0.35
const COOLANT_SMOOTH_SEC: float = 0.6

## A change counts as "on the way" when wort still in the HX differs from the
## outlet reading by more than this.
const INCOMING_THRESHOLD_F: float = 0.8

# ── Inputs (0..1) ────────────────────────────────────────────────────────────
var pump: float = 0.0          ## pump speed fraction
var water: float = 0.0         ## cold water valve open fraction (multi-turn wheel)
var glycol: float = 0.0        ## glycol flow fraction (after the ball valve's quick-opening curve)
var cold_water_temp_f: float = 55.0

# ── State ────────────────────────────────────────────────────────────────────
## Parcels inside the HX: {pos: 0..1 (0 = wort inlet, 1 = outlet), t: °F}
var parcels: Array = []
var _outlet_raw: float = WORT_IN_TEMP_F
var _push_timer: float = 0.0

# ── Outputs ──────────────────────────────────────────────────────────────────
var outlet_temp_f: float = WORT_IN_TEMP_F    ## what the wort-out thermometer reads
var water_out_temp_f: float = 55.0           ## stage-1 coolant leaving to the HLT
var glycol_out_temp_f: float = GLYCOL_TEMP_F ## stage-2 coolant leaving to return


func _init() -> void:
	reset(WORT_IN_TEMP_F)


## Fill the HX with wort at `temp_f` (start of knockout).
func reset(temp_f: float = WORT_IN_TEMP_F) -> void:
	parcels.clear()
	for i in range(41):
		parcels.append({"pos": float(i) / 40.0, "t": temp_f})
	_outlet_raw = temp_f
	outlet_temp_f = temp_f
	water_out_temp_f = cold_water_temp_f
	glycol_out_temp_f = GLYCOL_TEMP_F
	_push_timer = 0.0


func wort_gpm() -> float:
	return pump * PUMP_MAX_GPM

func water_gpm() -> float:
	return water * COLD_MAX_GPM

## `glycol` is already a FLOW fraction (the ball-valve handle applies its own
## quick-opening curve — see ball_valve_flow()).
func glycol_gpm() -> float:
	return GLYCOL_MAX_GPM * clampf(glycol, 0.0, 1.0)

## Handle travel (0..1 of the 90° swing) → flow fraction for a quick-opening ball valve.
static func ball_valve_flow(travel: float) -> float:
	return pow(clampf(travel, 0.0, 1.0), GLYCOL_CURVE)

## Seconds a change takes to reach the outlet at the current pump speed (INF if stopped).
func transit_sec() -> float:
	if pump <= 0.0:
		return INF
	return minf(MAX_TRANSIT_SEC, TRANSIT_AT_FULL_SEC / pump)


## Instantaneous two-stage solve for the current controls (no delay).
## Returns {stage1_f, out_f, water_out_f, glycol_out_f}.
func solve_now() -> Dictionary:
	var wq: float = wort_gpm()
	var w: float = maxf(wq, MIN_FLOW_GPM)
	var wg: float = water_gpm()
	var gg: float = glycol_gpm()
	var t_in: float = WORT_IN_TEMP_F

	var stage1: float = t_in
	if wg > 0.0:
		var eff1: float = minf(MAX_EFFECTIVENESS, 1.0 - exp(-(wg / w) * WATER_HX_FACTOR))
		stage1 = t_in - eff1 * (t_in - cold_water_temp_f)
	var out: float = stage1
	if gg > 0.0:
		var eff2: float = minf(MAX_EFFECTIVENESS, 1.0 - exp(-(gg / w) * GLYCOL_HX_FACTOR))
		out = stage1 - eff2 * (stage1 - GLYCOL_TEMP_F)

	# Heat balance: whatever the wort lost, the coolant picked up.
	var wo: float = cold_water_temp_f
	if wg > 0.0 and wq > 0.0:
		wo = minf(195.0, cold_water_temp_f + wq * (t_in - stage1) / wg)
	var go: float = GLYCOL_TEMP_F
	if gg > 0.0 and wq > 0.0:
		go = minf(195.0, GLYCOL_TEMP_F + wq * (stage1 - out) / gg)
	return {"stage1_f": stage1, "out_f": out, "water_out_f": wo, "glycol_out_f": go}


## No transport lag: the outlet reads the new temperature the moment a valve
## or the pump changes (user 12-08: the delay got in the way once the KO moved
## to the valve view). The in-world KO turns this on.
var instant: bool = false

## Advance the conveyor. Call every frame.
func step(delta: float) -> void:
	var now: Dictionary = solve_now()
	if instant:
		parcels.clear()
		var out: float = float(now["out_f"]) if pump > 0.0 else outlet_temp_f
		_outlet_raw = out
		outlet_temp_f = out
		water_out_temp_f = float(now["water_out_f"])
		glycol_out_temp_f = float(now["glycol_out_f"])
		return
	if pump > 0.0:
		var v: float = 1.0 / transit_sec()
		for p in parcels:
			p["pos"] = float(p["pos"]) + v * delta
		var kept: Array = []
		for p in parcels:
			if float(p["pos"]) >= 1.0:
				_outlet_raw = float(p["t"])   # parcels are oldest-first; last one wins
			else:
				kept.append(p)
		parcels = kept
		_push_timer -= delta
		var newest_t: float = float(parcels[parcels.size() - 1]["t"]) if not parcels.is_empty() else INF
		if _push_timer <= 0.0 or absf(newest_t - float(now["out_f"])) > PARCEL_JUMP_F:
			parcels.append({"pos": 0.0, "t": float(now["out_f"])})
			_push_timer = PARCEL_INTERVAL_SEC
	var a: float = minf(1.0, delta / OUTLET_SMOOTH_SEC)
	outlet_temp_f += (_outlet_raw - outlet_temp_f) * a
	var b: float = minf(1.0, delta / COOLANT_SMOOTH_SEC)
	water_out_temp_f += (float(now["water_out_f"]) - water_out_temp_f) * b
	glycol_out_temp_f += (float(now["glycol_out_f"]) - glycol_out_temp_f) * b


## True while a different temperature is still travelling to the outlet.
func change_incoming() -> bool:
	if pump <= 0.0 or instant:
		return false
	if absf(_outlet_raw - outlet_temp_f) > INCOMING_THRESHOLD_F:
		return true
	for p in parcels:
		if absf(float(p["t"]) - outlet_temp_f) > INCOMING_THRESHOLD_F:
			return true
	return false


## Temperature of the wort at position x (0 = inlet, 1 = outlet) — for the ribbon.
func temp_at(x: float) -> float:
	if parcels.is_empty():
		return outlet_temp_f
	var best: Dictionary = parcels[0]
	var bd: float = INF
	for p in parcels:
		var d: float = absf(float(p["pos"]) - x)
		if d < bd:
			bd = d
			best = p
	return float(best["t"])


## Sampled ribbon from inlet to outlet (n cells).
func ribbon(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		out[i] = temp_at((float(i) + 0.5) / float(n))
	return out


## Colour for a temperature relative to the yeast target (shared by HUD + world).
## RED IS RESERVED for path problems (blocked / deadhead) — hot is ORANGE.
static func temp_color(t: float, target: float) -> Color:
	var d: float = t - target
	if d < -5.0:
		return Color(0.22, 0.54, 0.87)   # too cold — blue
	if absf(d) <= 2.0:
		return Color(0.39, 0.60, 0.13)   # on target — green
	if d <= 6.0:
		return Color(0.93, 0.78, 0.22)   # a bit warm — yellow
	return Color(0.96, 0.52, 0.10)       # hot — orange (never red)


## Temperature band for world effects: "cold" (frost), "ok" (✓), "warm", "hot" (steam).
static func temp_band(t: float, target: float) -> String:
	var d: float = t - target
	if d < -5.0:
		return "cold"
	if absf(d) <= 2.0:
		return "ok"
	if d <= 6.0:
		return "warm"
	return "hot"
