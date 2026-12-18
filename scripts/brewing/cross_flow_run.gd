# cross_flow_run.gd — Cross Flow membrane filter operation
#
# The premium, set-and-forget filter. No player interaction needed.
#
# GAME FLOW:
#   1. Player hooks up FV → Cross Flow → BBT
#   2. That's it. Walk away.
#   3. Beer flows through the membrane automatically each game hour
#   4. When done, the BBT receives clean beer
#
# No pressure management, no speed dials, no risk of blowout.
# The tradeoff is COST — cross flow is by far the most expensive filter.
# Same speed as other filters, gentlest on flavor, consistent clarity.
extends Node
class_name CrossFlowRun

signal cross_flow_complete(run, result)
signal progress_update(run)

enum RunState { IDLE, RUNNING, COMPLETE }

# ── Configuration ──────────────────────────────────────────────────────────
var brewhouse_bbl: int = 15
var batch_bbl: float = 15.0
var incoming_turbidity: float = 0.5
var filter_spec: FilterEquipmentDatabase.FilterSpec = null

# ── Flow-through references ────────────────────────────────────────────────
var source_fv: Node = null
var target_bbt: Node = null

# ── State ──────────────────────────────────────────────────────────────────
var state: int = RunState.IDLE
var beer_processed_bbl: float = 0.0
var total_hours_running: int = 0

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
	_outlet_hose_length = outlet_hose_length

func start() -> void:
	if filter_spec == null:
		push_error("[CrossFlowRun] No filter spec — call setup() first")
		return
	state = RunState.RUNNING
	beer_processed_bbl = 0.0
	total_hours_running = 0
	_minute_accum = 0.0
	_line_hold_pct = _calc_line_hold_pct()
	set_process(true)

func _calc_line_hold_pct() -> float:
	var t = clampf(_outlet_hose_length / 500.0, 0.0, 1.0)
	var base = lerpf(0.95, 0.92, t)
	return base + randf_range(-0.005, 0.005)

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
	# CellarFiltration Speed skill tree: faster membrane throughput.
	var _filt_speed_pct: float = SkillTreeDatabase.max_effect("CellarFiltration", "SPEED", "percent", SkillTreeProgress.unlocked)
	var flow_rate = (filter_spec.max_flow_bbl_per_hr / 60.0) * (1.0 + _filt_speed_pct / 100.0)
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

	progress_update.emit(self)

	var line_hold_bbl = batch_bbl * _line_hold_pct
	if beer_processed_bbl >= line_hold_bbl or processed_this_tick <= 0.0:
		_complete_run()

func _complete_run() -> void:
	state = RunState.COMPLETE
	set_process(false)

	# NOTE: Do NOT flush here — beer is held in the filter lines.
	# Player must press "Push Out Filter" to get the last 5-8% into the BBT.

	var run_data = _build_run_data()

	# Report real processed volume to LearningSystem — drives the player's
	# Filtration skill/Level. Cross-flow is largely hands-off once running,
	# so quality is flat rather than outcome-scored.
	var _ls = get_node_or_null("/root/LearningSystem")
	if _ls:
		_ls.add_bbl_practice("filter", beer_processed_bbl, _ls.PLAYER, 1.0)

	cross_flow_complete.emit(self, run_data)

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
	return {
		"brewhouse_bbl": brewhouse_bbl,
		"resets": 0,
		"beer_lost_bbl": 0.0,
	}

# ─── Status Queries (for UI) ──────────────────────────────────────────────

func get_progress_percent() -> float:
	if batch_bbl <= 0:
		return 1.0
	return clamp(beer_processed_bbl / batch_bbl, 0.0, 1.0)

func get_status_text() -> String:
	match state:
		RunState.IDLE:
			return "Ready — hook up and start"
		RunState.RUNNING:
			return "Filtering... %.0f%% done. Nothing to do here." % [get_progress_percent() * 100.0]
		RunState.COMPLETE:
			return "Complete! Brilliant beer, zero effort."
	return ""

func get_estimated_hours_remaining() -> int:
	if filter_spec == null or filter_spec.max_flow_bbl_per_hr <= 0:
		return 0
	var remaining = batch_bbl - beer_processed_bbl
	var _filt_speed_pct: float = SkillTreeDatabase.max_effect("CellarFiltration", "SPEED", "percent", SkillTreeProgress.unlocked)
	var effective_rate: float = filter_spec.max_flow_bbl_per_hr * (1.0 + _filt_speed_pct / 100.0)
	return ceili(remaining / effective_rate)
