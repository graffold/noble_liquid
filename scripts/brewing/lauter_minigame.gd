# lauter_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Lautering simulation for Liquid Bliss brew day.
#
# REDESIGNED: Runs in the BACKGROUND as a child of BrewhouseManager.
# The player is free to walk around during lautering. They can click the
# Mash Tun to open a flow-control panel, adjust sliders, then close it
# and go do other things. The simulation keeps running.
#
# The Boil Kettle shows a fill percentage in the world so the player
# can see progress at a glance without opening any menu.
#
# CONCEPT:
#   The player manages two flows simultaneously:
#     1. RUNOFF — wort draining out of the mash tun into the boil kettle
#     2. SPARGE — hot water going in on top of the grain bed
#
#   The grain bed sits between them. If runoff is too fast, the grain bed
#   compacts and channels form → STUCK MASH. If too slow, time is wasted.
#   Sparge water must keep up to rinse sugars from the grain.
#
# THICKNESS EFFECT:
#   Thick mash → narrow safe zone, grain bed compacts easily
#   Standard   → moderate safe zone
#   Thin mash  → wide safe zone, very forgiving
# ─────────────────────────────────────────────────────────────────────────────
extends Node
class_name LauterMinigame

# ─── Signals ─────────────────────────────────────────────────────────────────

signal lauter_complete(result: Dictionary)
signal wort_progress_changed(percent: float)
signal stuck_mash_event(stuck_count: int)
signal lauter_unstuck()

# ─── Constants ───────────────────────────────────────────────────────────────

const BASE_LAUTER_SECONDS: float = 30.0
const MAX_BED_HEALTH: float = 100.0
const STUCK_THRESHOLD: float = 0.0
const STUCK_RECOVERY_RATE: float = 8.0
const UNSTUCK_HEALTH: float = 40.0
const STUCK_TIME_PENALTY_MIN: int = 15
const CLARITY_DECAY_RATE: float = 0.003
const DRAIN_SPEED_MAX: float = 5.0

## BrewLautering Speed skill tree: wort drains faster for the same runoff rate.
func _effective_drain_speed_max() -> float:
	var speed_pct: float = SkillTreeDatabase.max_effect("BrewLautering", "SPEED", "percent", SkillTreeProgress.unlocked)
	return DRAIN_SPEED_MAX * (1.0 + speed_pct / 100.0)
const SPARGE_EFFICIENCY_THRESHOLD: float = 0.6

# ─── Thickness-Dependent Safe Zones ─────────────────────────────────────────
# safe_max is now DYNAMIC: it starts low (go slow early!) and rises as wort
# is collected. The grain bed settles and gets rinsed out over time, so you
# can push harder near the end without compacting it.
#   safe_max_start → threshold at 0% wort collected
#   safe_max_end   → threshold at 100% wort collected

const THICKNESS_PARAMS: Dictionary = {
	MashCalculator.MashThickness.THICK: {
		"safe_min": 20.0,
		"safe_max_start": 40.0,
		"safe_max_end": 80.0,
		"damage_rate": 25.0,
		"label": "THICK — Go slow at first! Safe zone widens over time.",
	},
	MashCalculator.MashThickness.STANDARD: {
		"safe_min": 15.0,
		"safe_max_start": 50.0,
		"safe_max_end": 90.0,
		"damage_rate": 15.0,
		"label": "STANDARD — Start slow, speed up as the bed settles.",
	},
	MashCalculator.MashThickness.THIN: {
		"safe_min": 10.0,
		"safe_max_start": 60.0,
		"safe_max_end": 95.0,
		"damage_rate": 10.0,
		"label": "THIN — Forgiving, but still start gentle.",
	},
}

# ─── State ───────────────────────────────────────────────────────────────────

enum LauterState { RUNNING, STUCK, COMPLETE }

var _state: int = LauterState.RUNNING
var _thickness: int = MashCalculator.MashThickness.STANDARD
var _bed_health: float = MAX_BED_HEALTH
## Lauter-Fast (β-glucanase) lowers grain-bed damage → the mash resists sticking.
## 1.0 = no enzyme, down toward stuck_mash_mult at a full-strength dose.
var _bed_damage_mult: float = 1.0
var _wort_collected: float = 0.0
var _clarity: float = 1.0
var _runoff_rate: float = 30.0
var _sparge_rate: float = 30.0
var _stuck_count: int = 0
var _elapsed: float = 0.0
var _recipe_name: String = ""
var _grain_lbs: float = 0.0
var _last_reported_percent: float = -1.0   # for throttling progress signals

# ─── Read-only accessors for the flow control UI ────────────────────────────

var state: int:
	get: return _state
var bed_health: float:
	get: return _bed_health
var wort_collected: float:
	get: return _wort_collected
var clarity: float:
	get: return _clarity
var runoff_rate: float:
	get: return _runoff_rate
var sparge_rate: float:
	get: return _sparge_rate
var stuck_count: int:
	get: return _stuck_count
var elapsed: float:
	get: return _elapsed
var thickness: int:
	get: return _thickness
var recipe_name: String:
	get: return _recipe_name
var grain_lbs: float:
	get: return _grain_lbs

# ─── PUBLIC API ──────────────────────────────────────────────────────────────

func _ready() -> void:
	# CRITICAL: keep the simulation running even when the tree is paused
	# (e.g. when the flow panel opens via MenuStack). Without this, opening
	# the Adjust Flow panel freezes the lauter because MenuStack pauses the tree.
	process_mode = Node.PROCESS_MODE_ALWAYS

func start(thickness_tier: int, recipe: String = "", grain_weight: float = 0.0, bed_damage_mult: float = 1.0) -> void:
	_thickness = thickness_tier
	_recipe_name = recipe
	_grain_lbs = grain_weight
	_bed_damage_mult = clampf(bed_damage_mult, 0.0, 1.0)
	_bed_health = MAX_BED_HEALTH
	_wort_collected = 0.0
	_clarity = 1.0
	_stuck_count = 0
	_elapsed = 0.0
	_state = LauterState.RUNNING

	var params = THICKNESS_PARAMS.get(_thickness, THICKNESS_PARAMS[MashCalculator.MashThickness.STANDARD])
	# Start flows in the middle of the INITIAL safe zone (conservative)
	var safe_mid = (params["safe_min"] + params["safe_max_start"]) / 2.0
	_runoff_rate = safe_mid
	_sparge_rate = safe_mid
	print("[LauterMinigame] Started (background mode). Thickness: %s" % params.get("label", "?"))

func set_runoff_rate(value: float) -> void:
	if _state == LauterState.STUCK:
		return
	_runoff_rate = clampf(value, 0.0, 100.0)

func set_sparge_rate(value: float) -> void:
	if _state == LauterState.STUCK:
		return
	_sparge_rate = clampf(value, 0.0, 100.0)

func is_complete() -> bool:
	return _state == LauterState.COMPLETE

func is_stuck() -> bool:
	return _state == LauterState.STUCK

func get_current_safe_max() -> float:
	## Returns the current safe_max, lerped between start and end based on wort progress.
	var params = THICKNESS_PARAMS.get(_thickness, THICKNESS_PARAMS[MashCalculator.MashThickness.STANDARD])
	var progress = clampf(_wort_collected / 100.0, 0.0, 1.0)
	return lerpf(params["safe_max_start"], params["safe_max_end"], progress)

func get_safe_zone() -> Dictionary:
	var params = THICKNESS_PARAMS.get(_thickness, THICKNESS_PARAMS[MashCalculator.MashThickness.STANDARD])
	return { "min": params["safe_min"], "max": get_current_safe_max() }

# ─── PROCESS (runs every frame in background) ───────────────────────────────

func _process(delta: float) -> void:
	if _state == LauterState.COMPLETE:
		return

	_elapsed += delta

	if _state == LauterState.STUCK:
		_process_stuck(delta)
	else:
		_process_running(delta)

	# Emit progress signal (throttled to whole percents)
	var pct = floorf(_wort_collected)
	if pct != _last_reported_percent:
		_last_reported_percent = pct
		wort_progress_changed.emit(_wort_collected)

func _process_running(delta: float) -> void:
	var params = THICKNESS_PARAMS.get(_thickness, THICKNESS_PARAMS[MashCalculator.MashThickness.STANDARD])
	var _safe_min: float = params["safe_min"]
	var safe_max: float = get_current_safe_max()   # dynamic — widens as wort drains
	var damage_rate: float = params["damage_rate"] * _bed_damage_mult

	# ── Grain bed health ──
	# Damage: going above safe_max compacts the grain bed.
	# Recovery: the bed does NOT heal just by being in the safe zone!
	# You must drop to 20% or less of safe_max to let the bed recover.
	# This forces the player to really slow down to undo damage.
	var recovery_threshold = safe_max * 0.20
	if _runoff_rate > safe_max:
		var overshoot = (_runoff_rate - safe_max) / (100.0 - safe_max)
		_bed_health -= damage_rate * overshoot * delta
	elif _runoff_rate <= recovery_threshold:
		_bed_health = min(_bed_health + 3.0 * delta, MAX_BED_HEALTH)
	# else: in safe zone but above 20% — bed stays where it is (no healing)

	# ── Check for stuck ──
	if _bed_health <= STUCK_THRESHOLD:
		_bed_health = 0.0
		_state = LauterState.STUCK
		_stuck_count += 1
		_runoff_rate = 0.0
		_sparge_rate = 0.0
		stuck_mash_event.emit(_stuck_count)
		print("[LauterMinigame] STUCK MASH! (#%d)" % _stuck_count)
		return

	# ── Wort collection ──
	var effective_drain = (_runoff_rate / 100.0) * _effective_drain_speed_max() * delta
	_wort_collected = min(_wort_collected + effective_drain, 100.0)

	# ── Clarity tracking ──
	if _runoff_rate > 5.0:
		var ratio = _sparge_rate / _runoff_rate
		if ratio < SPARGE_EFFICIENCY_THRESHOLD:
			var deficit = SPARGE_EFFICIENCY_THRESHOLD - ratio
			_clarity = max(0.0, _clarity - CLARITY_DECAY_RATE * deficit * delta * 10.0)

	if _runoff_rate > safe_max:
		_clarity = max(0.0, _clarity - CLARITY_DECAY_RATE * delta * 5.0)

	# ── Completion check ──
	if _wort_collected >= 100.0:
		_wort_collected = 100.0
		_state = LauterState.COMPLETE
		_on_lauter_complete()

func _process_stuck(delta: float) -> void:
	_bed_health = min(_bed_health + STUCK_RECOVERY_RATE * delta, MAX_BED_HEALTH)

	if _bed_health >= UNSTUCK_HEALTH:
		_state = LauterState.RUNNING
		var params = THICKNESS_PARAMS.get(_thickness, THICKNESS_PARAMS[MashCalculator.MashThickness.STANDARD])
		var restart_rate = params["safe_min"] + 5.0
		_runoff_rate = restart_rate
		_sparge_rate = restart_rate
		lauter_unstuck.emit()
		print("[LauterMinigame] Unstuck! Resuming at %.0f%% flow" % restart_rate)

# ─── COMPLETION ──────────────────────────────────────────────────────────────

func _on_lauter_complete() -> void:
	var quality = _clarity
	quality -= _stuck_count * 0.10
	quality = max(0.0, quality)

	var time_penalty = _stuck_count * STUCK_TIME_PENALTY_MIN

	var result = {
		"quality": quality,
		"clarity": _clarity,
		"stuck_count": _stuck_count,
		"time_penalty_min": time_penalty,
		"thickness_used": _thickness,
		"elapsed_seconds": _elapsed,
	}

	lauter_complete.emit(result)
	wort_progress_changed.emit(100.0)
	print("[LauterMinigame] Complete! Quality: %.2f | Stuck: %d | Clarity: %.2f" % [
		quality, _stuck_count, _clarity])
