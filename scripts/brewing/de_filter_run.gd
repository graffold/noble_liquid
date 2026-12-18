# de_filter_run.gd — DE (Diatomaceous Earth) filter minigame
#
# The most hands-on filter. Like lautering, the player checks in from
# time to time to manage pressure and DE dosing.
#
# HOW IT WORKS:
#   Beer flows through a bed of diatomaceous earth (DE powder) which
#   traps haze particles. As more beer passes through, the DE cake
#   clogs up and PRESSURE RISES.
#
#   The player has two controls:
#     1. FLOW SPEED  — slower = less pressure buildup, but takes longer
#     2. DE DOSING   — adding more DE extends the cake life, lowering pressure
#
#   If pressure hits the max PSI limit → BLOWOUT:
#     - Filter must stop immediately
#     - Beer trapped in the filter + hoses is LOST
#     - Player must clean and restart (losing time)
#     - The remaining unfiltered beer continues from where it left off
#
# GAME FLOW:
#   1. Player hooks up FV → DE Filter → BBT
#   2. Filter run starts automatically
#   3. Pressure ticks up each game hour based on:
#      - Beer flow rate (faster = more pressure)
#      - Incoming turbidity (hazier beer = clogs faster)
#      - DE dose level (more DE = slower clog rate)
#   4. Player can check in anytime to adjust speed or add DE
#   5. Run completes when all beer has passed through, or blowout occurs
extends Node
class_name DEFilterRun

signal pressure_warning(run)       # pressure above 70% of max
signal pressure_critical(run)      # pressure above 90% of max
signal blowout(run, beer_lost)     # pressure hit max — beer lost
signal filter_complete(run, result) # all beer filtered successfully
signal progress_update(run)         # fired each tick for UI updates

enum RunState { IDLE, RUNNING, BLOWOUT_CLEANUP, COMPLETE }

# ── Configuration (set before starting) ────────────────────────────────────
var brewhouse_bbl: int = 15
var batch_bbl: float = 15.0           # total beer to filter (original amount)
var incoming_turbidity: float = 0.5   # from FilteringSystem calculation
var filter_spec: FilterEquipmentDatabase.FilterSpec = null

# ── Flow-through references ────────────────────────────────────────────────
# The filter is a pass-through pipe: each hour it pulls from source_fv and pushes to target_bbt
var source_fv: Node = null            # FermentorTank — beer drains from here
var target_bbt: Node = null           # BrightTank — beer fills into here

# ── Player Controls ────────────────────────────────────────────────────────
## Flow speed as fraction of max: 0.2 = very slow, 1.0 = full speed
var flow_speed: float = 0.6
## DE dose level: 0.0 = no DE (very fast clog), 1.0 = heavy dose (slow clog)
var de_dose_level: float = 0.5

# ── State ──────────────────────────────────────────────────────────────────
var state: int = RunState.IDLE
var current_pressure_psi: float = 0.0
var beer_filtered_bbl: float = 0.0
var beer_lost_total_bbl: float = 0.0
var reset_count: int = 0
var total_hours_running: int = 0

# ── Internals ──────────────────────────────────────────────────────────────
var _accumulated_pressure_factor: float = 0.0  # tracks cake buildup
var _max_psi: float = 30.0
var _psi_per_bbl: float = 1.0

# ── Per-minute tick timer ─────────────────────────────────────────────────
# Instead of hourly ticks, we accumulate real-time delta and fire every game minute.
# 1 game minute = REAL_SECONDS_PER_DAY / 1440 real seconds (at 1x speed).
var _minute_accum: float = 0.0

# ── Line hold — beer trapped in filter lines until push-out ──────────────
# The filter run stops at ~92-95% — the last bit needs a manual push-out.
# Longer outlet hose = more beer held = closer to 92%.
# Shorter outlet hose = less beer held = closer to 95%.
var _line_hold_pct: float = 0.93
var _outlet_hose_length: float = 0.0

# ─── Setup & Start ─────────────────────────────────────────────────────────

## Initialize the filter run with equipment spec and batch data.
## fv: the FermentorTank to drain from (can be null for legacy mode)
## bbt: the BrightTank to fill (can be null for legacy mode)
func setup(spec: FilterEquipmentDatabase.FilterSpec, batch_size_bbl: float, turbidity: float, fv: Node = null, bbt: Node = null, outlet_hose_length: float = 0.0) -> void:
	filter_spec = spec
	brewhouse_bbl = spec.brewhouse_bbl
	batch_bbl = batch_size_bbl
	incoming_turbidity = turbidity
	_max_psi = spec.max_pressure_psi
	_psi_per_bbl = spec.pressure_rise_per_bbl
	# Filter-Eazy (β-glucanase) dosed into the FV drops viscosity, so pressure rises
	# more slowly — filter faster/safer with better yield. Read the dose off the FV's
	# batch, scaled by pour strength.
	if fv != null:
		var batch = fv.get("batch_data")
		if batch is Dictionary:
			var fe_strength: float = EnzymeDatabase.brew_strength(batch, "filter_eazy")
			if fe_strength > 0.0:
				var mult: float = float(EnzymeDatabase.get_by_id("filter_eazy").get("effect", {}).get("filter_pressure_mult", 1.0))
				_psi_per_bbl *= lerpf(1.0, mult, fe_strength)
	source_fv = fv
	target_bbt = bbt
	_outlet_hose_length = outlet_hose_length

func start() -> void:
	if filter_spec == null:
		push_error("[DEFilterRun] No filter spec set — call setup() first")
		return
	state = RunState.RUNNING
	current_pressure_psi = 0.0
	beer_filtered_bbl = 0.0
	beer_lost_total_bbl = 0.0
	reset_count = 0
	total_hours_running = 0
	_accumulated_pressure_factor = 0.0
	_minute_accum = 0.0
	_line_hold_pct = _calc_line_hold_pct()
	set_process(true)

## Calculate line hold % based on outlet hose length.
## Short hose (~50px) → ~95%, long hose (~500px+) → ~92%.
## A bit of randomness on top (±0.5%).
static func _calc_line_hold_from_length(hose_len: float) -> float:
	# Clamp hose length to a reasonable range for the lerp
	var t = clampf(hose_len / 500.0, 0.0, 1.0)  # 0=very short, 1=very long
	# Lerp from 0.95 (short) to 0.92 (long)
	var base = lerpf(0.95, 0.92, t)
	return base + randf_range(-0.005, 0.005)

func _calc_line_hold_pct() -> float:
	return _calc_line_hold_from_length(_outlet_hose_length)

# ─── Player Actions ────────────────────────────────────────────────────────

## Adjust flow speed (0.2 to 1.0). Slower = less pressure, longer run.
func set_flow_speed(speed: float) -> void:
	flow_speed = clamp(speed, 0.2, 1.0)

## Add more DE to the filter. Resets some pressure buildup.
## Each dose costs DE inventory (future) and reduces clog rate.
func add_de_dose(amount: float = 0.2) -> void:
	de_dose_level = clamp(de_dose_level + amount, 0.0, 1.0)
	# Adding DE loosens the cake slightly — reduce pressure by 10-20%
	var pressure_relief = current_pressure_psi * (0.10 + amount * 0.15)
	current_pressure_psi = max(0.0, current_pressure_psi - pressure_relief)

## After a blowout, player must clean and restart. This takes time.
func clean_and_restart() -> void:
	if state != RunState.BLOWOUT_CLEANUP:
		return
	# Reset pressure, keep progress on beer filtered so far
	current_pressure_psi = 0.0
	_accumulated_pressure_factor = 0.0
	de_dose_level = 0.5  # reset to default dosing
	_minute_accum = 0.0
	state = RunState.RUNNING
	set_process(true)

# ─── Per-Minute Tick (via _process) ────────────────────────────────────────

func _process(delta: float) -> void:
	if state != RunState.RUNNING:
		return

	# Accumulate real time, scaled by TimeManager.time_scale
	var tm = get_node_or_null("/root/TimeManager")
	# Floor at 1x: the slowed testing clock (time_scale 0.1) made filter runs crawl
	# so slowly they looked dead (12-13). Faster-than-1x still speeds them up.
	var tscale: float = maxf(tm.time_scale, 1.0) if tm else 1.0
	var secs_per_game_minute: float = 900.0 / 1440.0  # ~0.625s at 1x
	_minute_accum += delta * tscale

	# Fire one tick per game minute
	while _minute_accum >= secs_per_game_minute and state == RunState.RUNNING:
		_minute_accum -= secs_per_game_minute
		_on_minute_tick()

func _on_minute_tick() -> void:
	if state != RunState.RUNNING:
		return

	total_hours_running += 1  # now counts minutes, but name kept for compat

	# ── Calculate how much beer to flow this MINUTE (1/60th of hourly rate) ──
	var max_flow_per_min = filter_spec.max_flow_bbl_per_hr / 60.0
	# CellarFiltration Speed skill tree: faster throughput for the same
	# flow-speed setting.
	var _filt_speed_pct: float = SkillTreeDatabase.max_effect("CellarFiltration", "SPEED", "percent", SkillTreeProgress.unlocked)
	var actual_flow = max_flow_per_min * flow_speed * (1.0 + _filt_speed_pct / 100.0)
	var remaining = batch_bbl - beer_filtered_bbl

	# ── Flow-through: pull from FV, push to BBT ──
	var filtered_this_tick: float = min(actual_flow, remaining)

	# If we have a source FV, actually drain it
	if source_fv != null and is_instance_valid(source_fv) and source_fv.has_method("drain_bbl"):
		var drained = source_fv.drain_bbl(filtered_this_tick)
		filtered_this_tick = drained  # can only filter what we actually pulled

	beer_filtered_bbl += filtered_this_tick

	# If we have a target BBT, push filtered beer into it
	if target_bbt != null and is_instance_valid(target_bbt):
		var pints_to_add = filtered_this_tick * 248.0  # PINTS_PER_BBL
		target_bbt.pints_remaining = minf(target_bbt.pints_remaining + pints_to_add, target_bbt.pints_total)

	# ── Calculate pressure rise (scaled to per-minute) ──
	var turbidity_multiplier = 1.0 + (incoming_turbidity * 2.0)
	var dose_protection = 1.0 - (de_dose_level * 0.6)
	var speed_multiplier = 0.5 + (flow_speed * 1.0)

	var pressure_rise = _psi_per_bbl * filtered_this_tick * turbidity_multiplier * dose_protection * speed_multiplier
	current_pressure_psi += pressure_rise

	# DE dose slowly depletes as beer flows through (scaled to per-minute)
	# CellarFiltration Efficiency skill tree: the same DE charge covers
	# more beer -- there's no real DE inventory to bill against yet, so
	# this shows up as the dose lasting longer / needing fewer re-doses.
	var _filt_eff_pct: float = SkillTreeDatabase.max_effect("CellarFiltration", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	de_dose_level = max(0.0, de_dose_level - (0.02 / 60.0) * flow_speed * (1.0 - _filt_eff_pct / 100.0))

	# ── Check pressure warnings ──
	var pressure_pct = current_pressure_psi / _max_psi
	if pressure_pct >= 1.0:
		_trigger_blowout()
		return
	elif pressure_pct >= 0.90:
		pressure_critical.emit(self)
	elif pressure_pct >= 0.70:
		pressure_warning.emit(self)

	# ── Check completion — stop at line hold % (needs push-out for the rest) ──
	var line_hold_bbl = batch_bbl * _line_hold_pct
	if beer_filtered_bbl >= line_hold_bbl or filtered_this_tick <= 0.0:
		_complete_run()
		return

	progress_update.emit(self)

# ─── Internal Events ───────────────────────────────────────────────────────

func _trigger_blowout() -> void:
	state = RunState.BLOWOUT_CLEANUP
	set_process(false)
	reset_count += 1
	var loss = filter_spec.total_beer_loss_bbl
	beer_lost_total_bbl += loss
	# The lost beer is subtracted from what's available to filter
	batch_bbl = max(0.0, batch_bbl - loss)
	blowout.emit(self, loss)

func _complete_run() -> void:
	state = RunState.COMPLETE
	set_process(false)

	# NOTE: Do NOT flush here — beer is held in the filter lines.
	# Player must press "Push Out Filter" to get the last 5-8% into the BBT.

	# Build run_data for FilteringSystem.apply_filter()
	var run_data = _build_run_data()

	# Report real filtered volume + a loss-based quality proxy to
	# LearningSystem — drives the player's Filtration skill/Level (a
	# mentor_only capability: no-ops silently until someone's taught you).
	var _ls = get_node_or_null("/root/LearningSystem")
	if _ls:
		var _thru: float = beer_filtered_bbl + beer_lost_total_bbl
		var _q: float = clampf(1.0 - (beer_lost_total_bbl / maxf(_thru, 1.0)), 0.0, 1.0)
		_ls.add_bbl_practice("filter", beer_filtered_bbl, _ls.PLAYER, _q)

	filter_complete.emit(self, run_data)

## Push all remaining beer from the FV through to the BBT.
## Fixes the bug where the filter hits 100% but BBT is not fully filled.
func _flush_remaining_to_bbt() -> void:
	# Drain any beer still left in FV
	if source_fv != null and is_instance_valid(source_fv) and source_fv.has_method("drain_bbl"):
		var leftover = source_fv.drain_bbl(999.0)  # drain everything remaining
		beer_filtered_bbl += leftover
		if target_bbt != null and is_instance_valid(target_bbt):
			var pints = leftover * 248.0
			target_bbt.pints_remaining = minf(target_bbt.pints_remaining + pints, target_bbt.pints_total)

	# Ensure BBT pints match what was filtered (fix rounding gaps)
	if target_bbt != null and is_instance_valid(target_bbt):
		var expected_pints = beer_filtered_bbl * 248.0
		if target_bbt.pints_remaining < expected_pints:
			target_bbt.pints_remaining = minf(expected_pints, target_bbt.pints_total)

func _build_run_data() -> Dictionary:
	var avg_pressure = current_pressure_psi / max(_max_psi, 1.0)
	return {
		"avg_pressure_pct": clamp(avg_pressure, 0.0, 1.0),
		"de_dose_level": de_dose_level,
		"resets": reset_count,
		"brewhouse_bbl": brewhouse_bbl,
		"beer_lost_bbl": beer_lost_total_bbl,
	}

# ─── Status Queries (for UI) ──────────────────────────────────────────────

func get_pressure_percent() -> float:
	return clamp(current_pressure_psi / max(_max_psi, 1.0), 0.0, 1.0)

func get_progress_percent() -> float:
	if batch_bbl <= 0:
		return 1.0
	return clamp(beer_filtered_bbl / batch_bbl, 0.0, 1.0)

func get_status_text() -> String:
	match state:
		RunState.IDLE:
			return "Ready to start"
		RunState.RUNNING:
			return "Filtering... %.0f%% done | Pressure: %.0f%%" % [
				get_progress_percent() * 100.0, get_pressure_percent() * 100.0]
		RunState.BLOWOUT_CLEANUP:
			return "BLOWOUT! Lost %.1f BBL. Clean and restart." % filter_spec.total_beer_loss_bbl
		RunState.COMPLETE:
			return "Complete! %d resets, %.1f BBL lost" % [reset_count, beer_lost_total_bbl]
	return ""

func get_pressure_description() -> String:
	var pct = get_pressure_percent()
	if pct < 0.40:
		return "Pressure is low — smooth flow"
	elif pct < 0.70:
		return "Pressure building — keep an eye on it"
	elif pct < 0.90:
		return "Pressure HIGH — slow down or add DE!"
	else:
		return "CRITICAL — about to blow!"
