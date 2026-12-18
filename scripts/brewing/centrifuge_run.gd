# centrifuge_run.gd — Centrifuge filter operation
#
# More hands-off than the DE filter. The player's only real decision
# is the spin speed (RPM):
#   - SLOWER RPM = clearer beer, but takes longer
#   - FASTER RPM = hazier beer, but done quicker
#   - No risk of blowout or beer loss — just a clarity tradeoff
#
# GAME FLOW:
#   1. Player hooks up FV → Centrifuge → BBT
#   2. Player sets an initial RPM (or leaves default)
#   3. Centrifuge runs automatically each game hour
#   4. Player can check the clarity readout anytime and adjust RPM
#   5. Run completes when all beer has passed through
#
# The clarity of the outgoing beer is continuously calculated based on
# the RPM at each tick, so changing speed mid-run affects the average.
extends Node
class_name CentrifugeRun

signal clarity_update(run)          # fired each tick so UI can show clarity
signal centrifuge_complete(run, result)  # all beer processed

enum RunState { IDLE, RUNNING, COMPLETE }

# ── Configuration ──────────────────────────────────────────────────────────
var brewhouse_bbl: int = 15
var batch_bbl: float = 15.0
var incoming_turbidity: float = 0.5
var filter_spec: FilterEquipmentDatabase.FilterSpec = null

# ── Flow-through references ────────────────────────────────────────────────
var source_fv: Node = null
var target_bbt: Node = null

# ── Player Control ─────────────────────────────────────────────────────────
## Current RPM setting. Player can change this anytime during the run.
var current_rpm: int = 5000

# ── State ──────────────────────────────────────────────────────────────────
var state: int = RunState.IDLE
var beer_processed_bbl: float = 0.0
var total_hours_running: int = 0

# Track weighted clarity across the whole run (for final average)
var _clarity_sum: float = 0.0
var _bbl_at_each_clarity: float = 0.0

# ── Per-minute tick timer ─────────────────────────────────────────────────
var _minute_accum: float = 0.0

# ── Line hold — beer trapped in filter lines until push-out ──────────────
var _line_hold_pct: float = 0.93
var _outlet_hose_length: float = 0.0

# ─── Setup & Start ─────────────────────────────────────────────────────────

func setup(spec: FilterEquipmentDatabase.FilterSpec, batch_size_bbl: float, turbidity: float, fv: Node = null, bbt: Node = null, outlet_hose_length: float = 0.0) -> void:
	filter_spec = spec
	brewhouse_bbl = spec.brewhouse_bbl
	batch_bbl = batch_size_bbl
	incoming_turbidity = turbidity
	source_fv = fv
	target_bbt = bbt
	current_rpm = (spec.min_rpm + spec.max_rpm) / 2.0
	_outlet_hose_length = outlet_hose_length

func start() -> void:
	if filter_spec == null:
		push_error("[CentrifugeRun] No filter spec — call setup() first")
		return
	state = RunState.RUNNING
	beer_processed_bbl = 0.0
	total_hours_running = 0
	_clarity_sum = 0.0
	_bbl_at_each_clarity = 0.0
	_minute_accum = 0.0
	_line_hold_pct = _calc_line_hold_pct()
	set_process(true)

func _calc_line_hold_pct() -> float:
	var t = clampf(_outlet_hose_length / 500.0, 0.0, 1.0)
	var base = lerpf(0.95, 0.92, t)
	return base + randf_range(-0.005, 0.005)

# ─── Player Action ─────────────────────────────────────────────────────────

## Set the centrifuge RPM. Can be changed anytime during the run.
## Slower = clearer, faster = hazier but quicker.
func set_rpm(rpm: int) -> void:
	if filter_spec:
		current_rpm = clampi(rpm, filter_spec.min_rpm, filter_spec.max_rpm)

# ─── Per-Minute Tick (via _process) ────────────────────────────────────────

func _process(delta: float) -> void:
	if state != RunState.RUNNING:
		return

	var tm = get_node_or_null("/root/TimeManager")
	# Floor at 1x: the slowed testing clock (time_scale 0.1) made filter runs crawl
	# so slowly they looked dead (12-13). Faster-than-1x still speeds them up.
	var tscale: float = maxf(tm.time_scale, 1.0) if tm else 1.0
	var secs_per_game_minute: float = 900.0 / 1440.0  # ~0.625s at 1x
	_minute_accum += delta * tscale

	while _minute_accum >= secs_per_game_minute and state == RunState.RUNNING:
		_minute_accum -= secs_per_game_minute
		_on_minute_tick()

func _on_minute_tick() -> void:
	if state != RunState.RUNNING:
		return

	total_hours_running += 1

	# Flow rate per minute = hourly rate / 60
	var flow_rate = FilterEquipmentDatabase.centrifuge_flow_at_rpm(current_rpm, brewhouse_bbl) / 60.0
	var remaining = batch_bbl - beer_processed_bbl
	var processed_this_tick = min(flow_rate, remaining)

	# Flow-through: drain from FV
	if source_fv != null and is_instance_valid(source_fv) and source_fv.has_method("drain_bbl"):
		var drained = source_fv.drain_bbl(processed_this_tick)
		processed_this_tick = drained

	beer_processed_bbl += processed_this_tick

	# Flow-through: push to BBT
	if target_bbt != null and is_instance_valid(target_bbt):
		var pints_to_add = processed_this_tick * 248.0
		target_bbt.pints_remaining = minf(target_bbt.pints_remaining + pints_to_add, target_bbt.pints_total)

	# Track clarity at this RPM for weighted average
	var current_clarity = FilterEquipmentDatabase.centrifuge_clarity_at_rpm(current_rpm, brewhouse_bbl)
	_clarity_sum += current_clarity * processed_this_tick
	_bbl_at_each_clarity += processed_this_tick

	clarity_update.emit(self)

	var line_hold_bbl = batch_bbl * _line_hold_pct
	if beer_processed_bbl >= line_hold_bbl or processed_this_tick <= 0.0:
		_complete_run()

func _complete_run() -> void:
	state = RunState.COMPLETE
	set_process(false)

	# NOTE: Do NOT flush here — beer is held in the filter lines.
	# Player must press "Push Out Filter" to get the last 5-8% into the BBT.

	var run_data = _build_run_data()

	# Report real processed volume + clarity-based quality to LearningSystem —
	# drives the player's Filtration skill/Level. avg_clarity_power runs
	# 0.20 (fast/worst) .. 0.85 (slow/best) — normalize to 0..1.
	var _ls = get_node_or_null("/root/LearningSystem")
	if _ls:
		var _clarity: float = clampf((float(run_data.get("avg_clarity_power", 0.5)) - 0.20) / 0.65, 0.0, 1.0)
		_ls.add_bbl_practice("filter", beer_processed_bbl, _ls.PLAYER, _clarity)

	centrifuge_complete.emit(self, run_data)

func _flush_remaining_to_bbt() -> void:
	if source_fv != null and is_instance_valid(source_fv) and source_fv.has_method("drain_bbl"):
		var leftover = source_fv.drain_bbl(999.0)
		beer_processed_bbl += leftover
		if target_bbt != null and is_instance_valid(target_bbt):
			var pints = leftover * 248.0
			target_bbt.pints_remaining = minf(target_bbt.pints_remaining + pints, target_bbt.pints_total)
	if target_bbt != null and is_instance_valid(target_bbt):
		var expected_pints = beer_processed_bbl * 248.0
		if target_bbt.pints_remaining < expected_pints:
			target_bbt.pints_remaining = minf(expected_pints, target_bbt.pints_total)

func _build_run_data() -> Dictionary:
	# Weighted average clarity across the whole run
	var avg_clarity = _clarity_sum / max(_bbl_at_each_clarity, 0.01)
	return {
		"rpm": current_rpm,
		"brewhouse_bbl": brewhouse_bbl,
		"avg_clarity_power": avg_clarity,
		"resets": 0,
		"beer_lost_bbl": 0.0,
	}

# ─── Status Queries (for UI) ──────────────────────────────────────────────

func get_progress_percent() -> float:
	if batch_bbl <= 0:
		return 1.0
	return clamp(beer_processed_bbl / batch_bbl, 0.0, 1.0)

## Get the CURRENT clarity power at the current RPM (what's happening right now).
func get_current_clarity_power() -> float:
	return FilterEquipmentDatabase.centrifuge_clarity_at_rpm(current_rpm, brewhouse_bbl)

## Get the running average clarity across the whole run so far.
func get_average_clarity_power() -> float:
	if _bbl_at_each_clarity <= 0:
		return get_current_clarity_power()
	return _clarity_sum / _bbl_at_each_clarity

## Estimate what the post-filter turbidity would be at the current RPM.
func get_estimated_post_turbidity() -> float:
	var clarity = get_current_clarity_power()
	return clamp(incoming_turbidity * (1.0 - clarity), 0.0, 1.0)

func get_rpm_description() -> String:
	var clarity = get_current_clarity_power()
	if clarity >= 0.75:
		return "Slow spin — maximum clarity, brilliant beer"
	elif clarity >= 0.55:
		return "Moderate spin — good clarity, reasonable speed"
	elif clarity >= 0.40:
		return "Fast spin — some haze will pass through"
	else:
		return "Full speed — minimal clarity, just removing chunks"

func get_status_text() -> String:
	match state:
		RunState.IDLE:
			return "Ready to start"
		RunState.RUNNING:
			return "Spinning at %d RPM... %.0f%% done" % [current_rpm, get_progress_percent() * 100.0]
		RunState.COMPLETE:
			return "Complete! Average clarity: %.0f%%" % [get_average_clarity_power() * 100.0]
	return ""
