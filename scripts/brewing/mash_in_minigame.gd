# mash_in_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Mash-in mini-game for Liquid Bliss brew day.
#
# CONCEPT:
#   The grain has been weighed and milled. Now the player adds water to the
#   mash tun by controlling two globe valves with hand wheels:
#     • HOT WATER valve (large wheel) — controls flow rate primarily
#     • COLD WATER valve (small wheel) — fine-tunes temperature
#   The player hovers over a valve wheel and scrolls to turn it open/closed.
#   Each wheel takes several full rotations to go from shut to wide open,
#   giving fine-grained control.
#
# VALVE MATH (175°F hot, 55°F cold):
#   Both wide open → (4×175 + 1.5×55) / 5.5 = 142°F — too cold for any style!
#   So the player MUST balance: mostly hot, a little cold to trim temp down.
#   Example for 152°F target:  hot ~50%, cold ~32%  →  flow ~2.5 gpm
#
# SCORING:
#   Temperature accuracy (0–1) — how close average temp stayed to target
#   Flow rate accuracy (0–1)   — how close average flow stayed to target
#   Overall score = 60% temp + 40% flow
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name MashInMinigame

# ─── Signals ─────────────────────────────────────────────────────────────────

signal mash_in_complete(temp_accuracy: float, flow_accuracy: float, overall: float)
signal mash_in_cancelled

# ─── Constants ───────────────────────────────────────────────────────────────

## Water source temperatures
const HOT_WATER_TEMP_F: float  = 175.0   # Hot liquor tank temperature
const COLD_WATER_TEMP_F: float = 55.0    # Ground water temperature

## Valve flow capacities (gallons per minute at 100% open)
## Hot wide open = 8 gpm — 2-3× faster than target, way too fast!
const HOT_VALVE_MAX_GPM: float  = 8.0    # Big valve — oversized, must throttle
const COLD_VALVE_MAX_GPM: float = 1.5    # Small valve — trim/temp control

## Hand wheel turns to go from closed → wide open
const HOT_WHEEL_TOTAL_TURNS: float  = 5.0   # Big wheel — 5 full rotations
const COLD_WHEEL_TOTAL_TURNS: float = 3.0   # Small wheel — 3 full rotations

## How much each scroll tick rotates (fraction of a full turn)
## Hot wheel: 5 turns total, so 0.05 / 5 = 1% per tick
## Cold wheel: 3 turns total, so 0.03 / 3 = 1% per tick
const HOT_SCROLL_STEP: float  = 0.05   # 1% of hot valve per scroll tick
const COLD_SCROLL_STEP: float = 0.03   # 1% of cold valve per scroll tick

## Scoring tolerances
const TEMP_PERFECT_F: float     = 1.0    # ±1°F = perfect
const TEMP_GOOD_F: float        = 3.0    # ±3°F = good
const TEMP_MAX_PENALTY_F: float = 8.0    # beyond this = 0 score

const FLOW_PERFECT_GPM: float     = 0.2  # ±0.2 gal/min = perfect (green)
const FLOW_GOOD_GPM: float       = 0.5   # ±0.5 gal/min = good (yellow); beyond = red

## Time-in-band scoring penalties (subtracted from a perfect 1.0 per channel)
## Each channel (temp / flow) is scored on how long it spent yellow/red and how
## many separate times it slipped out of green — NOT on average error. This makes
## brief excursions actually count instead of being washed out by averaging.
const YELLOW_TIME_RATE: float  = 0.02   # penalty per second held in yellow
const RED_TIME_RATE: float     = 0.06   # penalty per second held in red (3× yellow)
const YELLOW_ENTRY_COST: float = 0.03   # penalty each time a channel slips into yellow
const RED_ENTRY_COST: float    = 0.06   # penalty each time a channel slips into red

## Band hysteresis — must improve this far past a boundary before dropping back a
## band, so a value hovering on the edge can't spam the entry counter.
const TEMP_BAND_HYSTERESIS_F: float   = 0.1
const FLOW_BAND_HYSTERESIS_GPM: float = 0.03

## Gameplay timing
const FILLING_TO_FALSE_BOTTOM_SEC: float  = 5.0    # First 5 sec = filling to false bottom, no scoring
const SCORING_SEC: float = 15.0   # Next 15 sec = counts toward score
const TOTAL_GAME_SEC: float = 20.0  # 5 + 15 = 20 seconds total

## Incoming water temp drift — simulates real-world fluctuation
const HOT_DRIFT_MAX_F: float   = 4.0    # hot water can drift ±4°F from base
const COLD_DRIFT_MAX_F: float  = 2.0    # cold water drifts ±2°F
const DRIFT_SPEED: float       = 0.6    # how fast the drift wanders (lower = slower)

## Minimum flow to register (prevents divide-by-zero on temp calc)
const MIN_FLOW_GPM: float = 0.05

## Conversion constants
const LBS_PER_QUART: float  = 2.083
const LBS_PER_GALLON: float = 8.33

# ─── State ───────────────────────────────────────────────────────────────────

enum Phase { READY, FILLING_TO_FALSE_BOTTOM, SCORING, COMPLETE }

var _phase: int = Phase.READY

# Valve positions: 0.0 = fully closed, 1.0 = fully open
var _hot_valve: float  = 0.0
var _cold_valve: float = 0.0

# Timer
var _elapsed_sec: float = 0.0

# Targets (set by start())
var _target_temp_f: float     = 152.0
var _target_flow_gpm: float   = 2.0
var _target_volume_gal: float = 50.0
var _recipe_name: String      = ""
var _style_name: String       = ""

# Tracking for scoring
var _filled_gal: float        = 0.0
var _current_mix_temp: float  = 0.0
var _current_flow_gpm: float  = 0.0
var _filling_started: bool    = false
var _grain_lbs: float         = 0.0

# Time-in-band scoring trackers (per channel). Band: 0 = green, 1 = yellow, 2 = red.
# Only accumulate during the SCORING phase while water is actually flowing.
var _temp_yellow_time: float   = 0.0
var _temp_red_time: float      = 0.0
var _temp_yellow_entries: int  = 0
var _temp_red_entries: int     = 0
var _temp_band: int            = 0   # current (hysteresis-committed) band
var _temp_excursion_worst: int = 0   # worst band reached since last leaving green

var _flow_yellow_time: float   = 0.0
var _flow_red_time: float      = 0.0
var _flow_yellow_entries: int  = 0
var _flow_red_entries: int     = 0
var _flow_band: int            = 0
var _flow_excursion_worst: int = 0

# Cold-water source temp for this run. Defaults to the const but is overwritten
# at start() with the live seasonal ground-water temp from WeatherManager.
var _cold_base_f: float       = COLD_WATER_TEMP_F

# Incoming water temperature drift (smooth wandering)
var _hot_temp_now: float      = HOT_WATER_TEMP_F
var _cold_temp_now: float     = COLD_WATER_TEMP_F
var _hot_drift_target: float  = 0.0   # where the drift is heading
var _cold_drift_target: float = 0.0
var _hot_drift_current: float = 0.0   # current offset from base
var _cold_drift_current: float = 0.0
var _drift_timer: float       = 0.0   # time until next drift target change

# ─── UI Nodes ────────────────────────────────────────────────────────────────

var _panel: PanelContainer

# Left info column
var _recipe_label: Label
var _style_label: Label
var _target_temp_label: Label
var _target_flow_label: Label
var _thickness_label: Label

# Center gauges
var _temp_gauge_bar: ProgressBar
var _temp_readout: Label
var _temp_status: Label
var _flow_gauge_bar: ProgressBar
var _flow_readout: Label
var _flow_status: Label
var _fill_bar: ProgressBar
var _fill_label: Label

# Right valve hand wheels
var _hot_wheel: ValveWheel
var _hot_pct_label: Label
var _hot_turns_label: Label
var _cold_wheel: ValveWheel
var _cold_pct_label: Label
var _cold_turns_label: Label

# Keyboard valve control: Left/Right pick a valve (it blinks), Up/Down turn it.
# The mouse wheel / trackpad still turn whichever valve is hovered.
var _kb_dials: Array = []
var _kb_sel: int = 0
var _cold_info_label: Label    # "Hot water / Cold water" temps (left column)
var _cold_desc_label: Label    # cold valve "°F | gpm" caption

# Phase / timer display
var _phase_timer_label: Label

# Section headers (for highlight system)
var _flow_header: Label
var _temp_header: Label
var _flow_locked_in: bool = false   # true once flow is on-target

# Bottom
var _instruction_label: Label
var _accuracy_label: Label
var _start_button: Button
var _close_button: Button
var _enzyme_button: Button

# ═══════════════════════════════════════════════════════════════════════════════
# INNER CLASS: ValveWheel — a custom drawn hand wheel you scroll to turn
# ═══════════════════════════════════════════════════════════════════════════════

class ValveWheel extends Control:
	signal turned(open_pct: float)

	var wheel_radius: float = 55.0
	var total_turns: float  = 5.0
	var current_turns: float = 0.0
	var scroll_step: float  = 0.25    # turns per scroll tick
	var rim_color: Color    = Color(0.8, 0.3, 0.2)
	var spoke_color: Color  = Color(0.9, 0.4, 0.3)
	var _hovered: bool      = false
	var selected: bool      = false   # keyboard-selected (blinking highlight)
	var _blink: float       = 0.0

	func _init(radius: float = 55.0, turns: float = 5.0,
			color: Color = Color(0.8, 0.3, 0.2)) -> void:
		wheel_radius = radius
		total_turns = turns
		rim_color = color
		spoke_color = color.lightened(0.2)
		custom_minimum_size = Vector2(radius * 2 + 24, radius * 2 + 24)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var center = size / 2.0
		var r = wheel_radius

		# Outer rim (thick ring)
		var rim_w = r * 0.14
		draw_arc(center, r, 0, TAU, 64, rim_color, rim_w)

		# Inner hub
		draw_circle(center, r * 0.18, rim_color)

		# Spokes — 5 spokes that rotate with current_turns
		var angle_offset = current_turns * TAU
		var spoke_count = 5
		for i in range(spoke_count):
			var angle = angle_offset + i * (TAU / float(spoke_count))
			var inner_pt = center + Vector2.from_angle(angle) * r * 0.22
			var outer_pt = center + Vector2.from_angle(angle) * (r - rim_w * 0.6)
			draw_line(inner_pt, outer_pt, spoke_color, max(2.0, r * 0.06))

		# Highlight ring when hovered
		if _hovered:
			draw_arc(center, r + 5, 0, TAU, 64, Color(1.0, 1.0, 1.0, 0.35), 2.0)

		# Blinking highlight when keyboard-selected — so the player always knows
		# which valve their Up/Down keys are turning.
		if selected:
			var a: float = clampf(0.55 + 0.4 * sin(_blink * 7.0), 0.12, 0.95)
			draw_arc(center, r + 7, 0, TAU, 64, Color(1.0, 0.9, 0.2, a), 4.0)

		# Position indicator — small dot on rim showing valve position (0-100%)
		var pct_angle = -PI / 2.0 + (current_turns / total_turns) * TAU
		var dot_pos = center + Vector2.from_angle(pct_angle) * (r + 2)
		draw_circle(dot_pos, 4.0, Color(1.0, 1.0, 1.0, 0.9))

	func _process(delta: float) -> void:
		if selected:
			_blink += delta
			queue_redraw()

	func set_selected(v: bool) -> void:
		if selected == v:
			return
		selected = v
		_blink = 0.0
		queue_redraw()

	## Turn the valve by one notch. dir = +1 opens, -1 closes.
	## Shared by the mouse wheel, trackpad, and the keyboard Up/Down keys.
	func nudge(dir: int) -> void:
		current_turns = clampf(current_turns + float(dir) * scroll_step, 0.0, total_turns)
		turned.emit(current_turns / total_turns)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				nudge(1)
				accept_event()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				nudge(-1)
				accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			_hovered = true
			queue_redraw()
		elif what == NOTIFICATION_MOUSE_EXIT:
			_hovered = false
			queue_redraw()

	func get_open_pct() -> float:
		return current_turns / total_turns

	func reset() -> void:
		current_turns = 0.0
		queue_redraw()

# ═══════════════════════════════════════════════════════════════════════════════
# MAIN MINI-GAME
# ═══════════════════════════════════════════════════════════════════════════════

# ─── READY ───────────────────────────────────────────────────────────────────

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()

# ─── PUBLIC API ──────────────────────────────────────────────────────────────

func start(grain_lbs: float, style_name: String, recipe_name: String = "",
		override_temp: float = -1.0, override_thickness: float = -1.0) -> void:

	_recipe_name = recipe_name
	_style_name = style_name
	_grain_lbs = grain_lbs

	# Look up mash profile for the style
	var profile = BeerStyleDatabase.get_mash_profile(style_name)
	_target_temp_f = profile.recommended_temp_f if override_temp <= 0 else override_temp
	var thickness = profile.mash_thickness_qt_lb if override_thickness <= 0 else override_thickness

	# Target flow rate scales with thickness: thin mash → faster, thick → slower
	# Thickness ranges from ~1.0 (thick) to ~2.0 (thin) qt/lb
	# Map to flow: 1.0 qt/lb → 1.8 gpm, 2.0 qt/lb → 3.2 gpm
	var thickness_norm = clamp((thickness - 1.0) / 1.0, 0.0, 1.0)
	_target_flow_gpm = lerp(1.8, 3.2, thickness_norm)

	# Volume for the fill bar display (total water needed)
	_target_volume_gal = (thickness * grain_lbs) / 4.0

	# Reset state
	_phase = Phase.READY
	_hot_valve = 0.0
	_cold_valve = 0.0
	_filled_gal = 0.0
	_elapsed_sec = 0.0
	_reset_band_tracking()
	_current_mix_temp = 0.0
	_current_flow_gpm = 0.0
	_filling_started = false
	_flow_locked_in = false

	# Reset temperature drift. Cold-water base comes from the seasonal
	# ground-water temp (warmer in summer → less trim authority on the cold valve).
	_cold_base_f = _ground_water_temp()
	_hot_temp_now = HOT_WATER_TEMP_F
	_cold_temp_now = _cold_base_f
	_refresh_cold_water_labels()
	_hot_drift_target = 0.0
	_cold_drift_target = 0.0
	_hot_drift_current = 0.0
	_cold_drift_current = 0.0
	_drift_timer = 0.0

	# Reset wheels
	_hot_wheel.reset()
	_cold_wheel.reset()

	# Update UI
	_recipe_label.text = "Recipe: %s" % _recipe_name if _recipe_name != "" else "Recipe: —"
	_style_label.text = "Style: %s" % _style_name
	_target_temp_label.text = "Target Temp: %.0f°F" % _target_temp_f
	_target_flow_label.text = "Target Flow: %.1f gal/min" % _target_flow_gpm
	_thickness_label.text = "Thickness: %.2f qt/lb" % thickness

	_fill_bar.max_value = TOTAL_GAME_SEC
	_fill_bar.value = 0.0
	_fill_label.text = "0 / %.0f sec" % TOTAL_GAME_SEC

	_temp_gauge_bar.min_value = _target_temp_f - 25.0
	_temp_gauge_bar.max_value = _target_temp_f + 25.0
	_temp_gauge_bar.value = _target_temp_f
	_temp_readout.text = "—°F"

	_flow_gauge_bar.min_value = 0.0
	_flow_gauge_bar.max_value = HOT_VALVE_MAX_GPM + COLD_VALVE_MAX_GPM
	_flow_gauge_bar.value = 0.0
	_flow_readout.text = "— gal/min"

	_hot_pct_label.text = "0%"
	_cold_pct_label.text = "0%"
	_hot_turns_label.text = "0.0 / %.0f turns" % HOT_WHEEL_TOTAL_TURNS
	_cold_turns_label.text = "0.0 / %.0f turns" % COLD_WHEEL_TOTAL_TURNS

	_phase_timer_label.text = ""
	_phase_timer_label.visible = false
	_accuracy_label.visible = false
	_start_button.visible = true
	_start_button.text = "Start Filling"
	if _enzyme_button:
		_enzyme_button.visible = true

	# Before starting: only show flow gauge + valve %. Hide temp section.
	_temp_gauge_bar.visible = false
	_temp_readout.visible = false
	_temp_status.visible = false
	_temp_header.visible = false
	_fill_bar.visible = false
	_fill_label.visible = false
	_instruction_label.text = "Set your flow rate — scroll the hot valve (pad: left stick = hot, right stick = cold). Press Start when ready."

	get_tree().paused = true

# ─── Frame Update ────────────────────────────────────────────────────────────

# ── Keyboard valve control ────────────────────────────────────────────────
# Left/Right pick a valve (it blinks); Up/Down turn the selected valve. The
# mouse wheel / trackpad still turn whichever valve is hovered.
func _unhandled_input(event: InputEvent) -> void:
	if _kb_dials.is_empty():
		return
	if not (event is InputEventKey) or not event.pressed:
		return
	var key := event as InputEventKey
	match key.keycode:
		KEY_LEFT, KEY_A:
			if not key.echo:
				_kb_select(_kb_sel - 1)
				get_viewport().set_input_as_handled()
		KEY_RIGHT, KEY_D:
			if not key.echo:
				_kb_select(_kb_sel + 1)
				get_viewport().set_input_as_handled()
		KEY_UP, KEY_W:
			_kb_turn(1)
			get_viewport().set_input_as_handled()
		KEY_DOWN, KEY_S:
			_kb_turn(-1)
			get_viewport().set_input_as_handled()

func _kb_select(idx: int) -> void:
	if _kb_dials.is_empty():
		return
	_kb_sel = wrapi(idx, 0, _kb_dials.size())
	for i in _kb_dials.size():
		var d = _kb_dials[i]
		if is_instance_valid(d):
			d.set_selected(i == _kb_sel)

func _kb_turn(dir: int) -> void:
	if _kb_sel < 0 or _kb_sel >= _kb_dials.size():
		return
	var d = _kb_dials[_kb_sel]
	if is_instance_valid(d):
		d.nudge(dir)


func _process(delta: float) -> void:
	# Controller: left stick turns the HOT valve, right stick the COLD valve.
	PadUI.drive_dials(_kb_dials, delta)
	# ── Update incoming water temperature drift ──
	# Only drift during active phases (FILLING_TO_FALSE_BOTTOM / SCORING)
	if _phase == Phase.FILLING_TO_FALSE_BOTTOM or _phase == Phase.SCORING:
		_drift_timer -= delta
		if _drift_timer <= 0.0:
			# Pick new drift targets every 2-4 seconds
			_drift_timer = randf_range(2.0, 4.0)
			_hot_drift_target = randf_range(-HOT_DRIFT_MAX_F, HOT_DRIFT_MAX_F)
			_cold_drift_target = randf_range(-COLD_DRIFT_MAX_F, COLD_DRIFT_MAX_F)

		# Smoothly move current drift toward target
		_hot_drift_current = lerp(_hot_drift_current, _hot_drift_target, DRIFT_SPEED * delta)
		_cold_drift_current = lerp(_cold_drift_current, _cold_drift_target, DRIFT_SPEED * delta)
		_hot_temp_now = HOT_WATER_TEMP_F + _hot_drift_current
		_cold_temp_now = _cold_base_f + _cold_drift_current

	# Always compute valve readings so gauges are live (even in READY)
	var hot_flow = _hot_valve * HOT_VALVE_MAX_GPM
	var cold_flow = _cold_valve * COLD_VALVE_MAX_GPM
	_current_flow_gpm = hot_flow + cold_flow

	if _current_flow_gpm >= MIN_FLOW_GPM:
		_current_mix_temp = (hot_flow * _hot_temp_now + cold_flow * _cold_temp_now) / _current_flow_gpm
	elif not _filling_started:
		_current_mix_temp = 0.0

	# Always update gauge visuals
	_update_gauges()

	# Only advance timer during FILLING_TO_FALSE_BOTTOM and SCORING
	if _phase != Phase.FILLING_TO_FALSE_BOTTOM and _phase != Phase.SCORING:
		return

	_elapsed_sec += delta
	_filling_started = true

	# Track water added (for thickness calculation at the end)
	var added_gal = (_current_flow_gpm / 60.0) * delta
	_filled_gal += added_gal

	if _phase == Phase.FILLING_TO_FALSE_BOTTOM:
		var remaining = FILLING_TO_FALSE_BOTTOM_SEC - _elapsed_sec
		_fill_bar.value = _elapsed_sec
		_fill_label.text = "Filling to false bottom: %.0f sec  |  Scoring in %.0f sec" % [_elapsed_sec, maxf(remaining, 0)]
		if remaining > 0:
			_phase_timer_label.text = "FILLING TO FALSE BOTTOM — %.0f sec" % ceilf(remaining)
			_phase_timer_label.add_theme_color_override("font_color", Color(0.9, 0.75, 0.3))
		if _elapsed_sec >= FILLING_TO_FALSE_BOTTOM_SEC:
			# Transition to scoring phase
			_phase = Phase.SCORING
			_elapsed_sec = 0.0
			_reset_band_tracking()
			_instruction_label.text = "SCORING — keep temp and flow on target!"
			_phase_timer_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))

	elif _phase == Phase.SCORING:
		var remaining = SCORING_SEC - _elapsed_sec
		_phase_timer_label.text = "SCORING — %.0f sec" % ceilf(remaining)
		_fill_label.text = "Scoring: %.0f / %.0f sec" % [_elapsed_sec, SCORING_SEC]

		# Sample for scoring (only when water is flowing)
		if _current_flow_gpm >= MIN_FLOW_GPM:
			var temp_diff = abs(_current_mix_temp - _target_temp_f)
			_temp_band = _track_band(temp_diff, TEMP_PERFECT_F, TEMP_GOOD_F,
				TEMP_BAND_HYSTERESIS_F, _temp_band, delta, _TEMP_CHANNEL)
			var flow_diff = abs(_current_flow_gpm - _target_flow_gpm)
			_flow_band = _track_band(flow_diff, FLOW_PERFECT_GPM, FLOW_GOOD_GPM,
				FLOW_BAND_HYSTERESIS_GPM, _flow_band, delta, _FLOW_CHANNEL)

		# Update fill bar as a timer bar
		_fill_bar.value = FILLING_TO_FALSE_BOTTOM_SEC + _elapsed_sec

		if _elapsed_sec >= SCORING_SEC:
			_complete_mash_in()

# ─── Gauge Updates ───────────────────────────────────────────────────────────

func _update_gauges() -> void:
	# ── Flow gauge (player focuses on this FIRST) ──
	_flow_gauge_bar.value = _current_flow_gpm
	_flow_readout.text = "%.2f gal/min" % _current_flow_gpm
	var flow_diff = abs(_current_flow_gpm - _target_flow_gpm)
	var flow_on_target := false
	if _current_flow_gpm < MIN_FLOW_GPM:
		_flow_status.text = "No flow!"
		_flow_status.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
		_flow_readout.add_theme_color_override("font_color", Color(0.6, 0.6, 0.5))
	elif flow_diff <= FLOW_PERFECT_GPM:
		_flow_status.text = "PERFECT"
		_flow_status.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3))
		_flow_readout.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3))
		flow_on_target = true
	elif flow_diff <= FLOW_GOOD_GPM:
		_flow_status.text = "Good"
		_flow_status.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		_flow_readout.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		flow_on_target = true
	else:
		_flow_status.text = "Off target!"
		_flow_status.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
		_flow_readout.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))

	# ── Highlight system: flow first, then temp ──
	# Once flow is on target, unlock the temp highlight
	if flow_on_target and not _flow_locked_in:
		_flow_locked_in = true
	elif not flow_on_target:
		_flow_locked_in = false

	# Update header highlights
	if not _flow_locked_in:
		# Flow is the focus — bright header, arrow indicator
		_flow_header.text = "▶ FLOW RATE ◀"
		_flow_header.add_theme_color_override("font_color", Color(0.4, 0.85, 1.0))
		_flow_header.add_theme_font_size_override("font_size", 16)
		# Temp is dimmed until flow is set
		_temp_header.text = "TEMPERATURE"
		_temp_header.add_theme_color_override("font_color", Color(0.5, 0.45, 0.35))
		_temp_header.add_theme_font_size_override("font_size", 14)
	else:
		# Flow is good — show checkmark, dim it
		_flow_header.text = "✓ FLOW RATE"
		_flow_header.add_theme_color_override("font_color", Color(0.3, 0.8, 0.3))
		_flow_header.add_theme_font_size_override("font_size", 15)
		# Now highlight temp
		_temp_header.text = "▶ TEMPERATURE ◀"
		_temp_header.add_theme_color_override("font_color", Color(1.0, 0.7, 0.3))
		_temp_header.add_theme_font_size_override("font_size", 16)

	# ── Temperature gauge ──
	_temp_gauge_bar.value = _current_mix_temp if _current_flow_gpm >= MIN_FLOW_GPM else _temp_gauge_bar.min_value
	if _current_flow_gpm >= MIN_FLOW_GPM:
		_temp_readout.text = "%.1f°F" % _current_mix_temp
		var temp_diff = abs(_current_mix_temp - _target_temp_f)
		if temp_diff <= TEMP_PERFECT_F:
			_temp_status.text = "PERFECT"
			_temp_status.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3))
			_temp_readout.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3))
		elif temp_diff <= TEMP_GOOD_F:
			_temp_status.text = "Good"
			_temp_status.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
			_temp_readout.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		else:
			_temp_status.text = "Off target!"
			_temp_status.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
			_temp_readout.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	else:
		_temp_readout.text = "—°F"
		_temp_status.text = "No flow"
		_temp_status.add_theme_color_override("font_color", Color(0.6, 0.6, 0.5))
		_temp_readout.add_theme_color_override("font_color", Color(0.6, 0.6, 0.5))

	# ── Valve readouts ──
	_hot_pct_label.text = "%d%%" % int(_hot_valve * 100.0)
	_cold_pct_label.text = "%d%%" % int(_cold_valve * 100.0)
	_hot_turns_label.text = "%.1f / %.0f turns" % [_hot_wheel.current_turns, HOT_WHEEL_TOTAL_TURNS]
	_cold_turns_label.text = "%.1f / %.0f turns" % [_cold_wheel.current_turns, COLD_WHEEL_TOTAL_TURNS]

# ─── Completion ──────────────────────────────────────────────────────────────

func _complete_mash_in() -> void:
	_phase = Phase.COMPLETE

	# Close any excursion still open at the buzzer (counts its worst band reached)
	_close_excursion(_TEMP_CHANNEL)
	_close_excursion(_FLOW_CHANNEL)

	var temp_accuracy = _channel_score(_temp_yellow_time, _temp_red_time,
		_temp_yellow_entries, _temp_red_entries)
	var flow_accuracy = _channel_score(_flow_yellow_time, _flow_red_time,
		_flow_yellow_entries, _flow_red_entries)

	var overall = temp_accuracy * 0.6 + flow_accuracy * 0.4

	_instruction_label.text = "Mash-in complete!"
	_start_button.visible = false

	_accuracy_label.visible = true
	var grade: String
	var col: Color
	if overall >= 0.95:
		grade = "PERFECT!"
		col = Color(0.4, 1.0, 0.4)
	elif overall >= 0.70:
		grade = "Good!"
		col = Color(1.0, 0.9, 0.3)
	elif overall >= 0.40:
		grade = "Needs work"
		col = Color(1.0, 0.6, 0.3)
	else:
		grade = "Poor mash-in"
		col = Color(1.0, 0.4, 0.3)

	_accuracy_label.add_theme_color_override("font_color", col)
	_accuracy_label.text = "%s\nTemp: %.0f%%   Flow: %.0f%%   Overall: %.0f%%" % [
		grade, temp_accuracy * 100.0, flow_accuracy * 100.0, overall * 100.0
	]

	_close_button.text = "Done"
	mash_in_complete.emit(temp_accuracy, flow_accuracy, overall)

# ─── Time-in-Band Scoring ────────────────────────────────────────────────────

const _TEMP_CHANNEL: int = 0
const _FLOW_CHANNEL: int = 1

## Zero all per-channel band trackers. Called at start and at the scoring transition.
func _reset_band_tracking() -> void:
	_temp_yellow_time = 0.0
	_temp_red_time = 0.0
	_temp_yellow_entries = 0
	_temp_red_entries = 0
	_temp_band = 0
	_temp_excursion_worst = 0
	_flow_yellow_time = 0.0
	_flow_red_time = 0.0
	_flow_yellow_entries = 0
	_flow_red_entries = 0
	_flow_band = 0
	_flow_excursion_worst = 0

## Advance one channel's trackers by `delta` and return its new (committed) band.
## Accumulates time in yellow/red and counts ONE entry per excursion out of green,
## charged for the worst band reached (green→yellow→red = a single red entry).
func _track_band(diff: float, perfect: float, good: float, margin: float,
		cur_band: int, delta: float, channel: int) -> int:
	# Raw band from current error
	var raw: int
	if diff <= perfect:
		raw = 0
	elif diff <= good:
		raw = 1
	else:
		raw = 2

	# Hysteresis: worsening switches immediately; improving needs `margin` past boundary
	var band := raw
	if raw < cur_band:
		if diff <= perfect - margin:
			band = 0
		elif diff <= good - margin:
			band = 1
		else:
			band = cur_band

	if channel == _TEMP_CHANNEL:
		if band == 1: _temp_yellow_time += delta
		elif band == 2: _temp_red_time += delta
		if band > _temp_excursion_worst: _temp_excursion_worst = band
		if band == 0: _close_excursion(_TEMP_CHANNEL)
	else:
		if band == 1: _flow_yellow_time += delta
		elif band == 2: _flow_red_time += delta
		if band > _flow_excursion_worst: _flow_excursion_worst = band
		if band == 0: _close_excursion(_FLOW_CHANNEL)
	return band

## Bank the entry for the worst band reached in the channel's current excursion
## (if any), then reset it. Idempotent when no excursion is open.
func _close_excursion(channel: int) -> void:
	if channel == _TEMP_CHANNEL:
		if _temp_excursion_worst == 2: _temp_red_entries += 1
		elif _temp_excursion_worst == 1: _temp_yellow_entries += 1
		_temp_excursion_worst = 0
	else:
		if _flow_excursion_worst == 2: _flow_red_entries += 1
		elif _flow_excursion_worst == 1: _flow_yellow_entries += 1
		_flow_excursion_worst = 0

## Convert a channel's accumulated time + entry counts into a 0–1 accuracy score.
func _channel_score(yellow_time: float, red_time: float,
		yellow_entries: int, red_entries: int) -> float:
	var penalty := yellow_time * YELLOW_TIME_RATE \
		+ red_time * RED_TIME_RATE \
		+ float(yellow_entries) * YELLOW_ENTRY_COST \
		+ float(red_entries) * RED_ENTRY_COST
	return clampf(1.0 - penalty, 0.0, 1.0)

# ─── Button / Wheel Callbacks ────────────────────────────────────────────────

## Open the mash-stage enzyme panel (Lauter-Fast, Extra-Extract). Writes dose flags
## onto the brewhouse manager's active_recipe, read at lauter + fermentation.
func _open_enzyme_panel() -> void:
	var bm = _find_brewhouse_manager()
	if bm == null or not (bm.active_recipe is Dictionary):
		return
	var bbl: float = float(bm.active_recipe.get("bbl", bm.size_bbl if "size_bbl" in bm else 5.0))
	var panel := EnzymeStagePanel.new()
	panel.name = "EnzymeStagePanel"
	panel.open(EnzymeDatabase.STAGE_MASH, maxf(bbl, 0.1), bm.active_recipe)
	get_tree().current_scene.add_child(panel)

## Bound to THIS brew's manager at launch (concurrent brews on multiple rigs).
var _bm: BrewhouseManager = null

func _find_brewhouse_manager() -> BrewhouseManager:
	# The manager that launched this minigame wins (correct with concurrent brews).
	if _bm != null and is_instance_valid(_bm):
		return _bm
	var nodes = get_tree().get_nodes_in_group("brewhouse_manager")
	# Fallback (single brewhouse): prefer the one that's actually brewing.
	for n in nodes:
		if n is BrewhouseManager and n.is_brewing:
			return n
	return nodes[0] as BrewhouseManager if nodes.size() > 0 else null

func _on_start_pressed() -> void:
	if _phase == Phase.READY:
		_phase = Phase.FILLING_TO_FALSE_BOTTOM
		_elapsed_sec = 0.0
		_start_button.visible = false
		if _enzyme_button:
			_enzyme_button.visible = false
		_phase_timer_label.visible = true
		# Reveal temp gauges and fill bar now that filling has started
		_temp_header.visible = true
		_temp_gauge_bar.visible = true
		_temp_readout.visible = true
		_temp_status.visible = true
		_fill_bar.visible = true
		_fill_label.visible = true
		_instruction_label.text = "Filling to false bottom — dial in your valves! Scoring starts in 5 sec."

func _on_close() -> void:
	if _phase != Phase.COMPLETE:
		mash_in_cancelled.emit()
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()

func _on_hot_wheel_turned(open_pct: float) -> void:
	_hot_valve = open_pct

## Current seasonal ground-water temp from WeatherManager (falls back to the
## const if the autoload isn't present, e.g. in isolated test scenes).
func _ground_water_temp() -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	if wm and wm.has_method("ground_water_temp_f"):
		return wm.ground_water_temp_f()
	return COLD_WATER_TEMP_F

func _refresh_cold_water_labels() -> void:
	if _cold_info_label:
		_cold_info_label.text = "Hot water: %.0f°F\nCold water: %.0f°F" % [HOT_WATER_TEMP_F, _cold_base_f]
	if _cold_desc_label:
		_cold_desc_label.text = "%.0f°F  |  %.1f gpm" % [_cold_base_f, COLD_VALVE_MAX_GPM]

func _on_cold_wheel_turned(open_pct: float) -> void:
	_cold_valve = open_pct

# ─── Public Getters (call after mash_in_complete signal) ────────────────────

func get_actual_water_ratio() -> float:
	if _grain_lbs <= 0.0:
		return MashCalculator.THICKNESS_RATIOS[MashCalculator.MashThickness.STANDARD]
	var water_lbs = _filled_gal * LBS_PER_GALLON
	return water_lbs / _grain_lbs

func get_actual_thickness_tier() -> int:
	return MashCalculator.actual_thickness_tier(get_actual_water_ratio())

func did_thickness_drift() -> bool:
	var profile = BeerStyleDatabase.get_mash_profile(_style_name)
	var style_ratio = profile.mash_thickness_qt_lb * LBS_PER_QUART
	var target_tier = MashCalculator.actual_thickness_tier(style_ratio)
	return get_actual_thickness_tier() != target_tier

# ─── BUILD UI ────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# ── Dimmed fullscreen background ──
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	# ── Main panel ──
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(860, 560)
	_panel.anchor_left   = 0.5
	_panel.anchor_top    = 0.5
	_panel.anchor_right  = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left   = -430
	_panel.offset_top    = -280
	_panel.offset_right  = 430
	_panel.offset_bottom = 280
	add_child(_panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 6)
	_panel.add_child(outer_vbox)

	# ── Title ──
	var title := Label.new()
	title.text = "MASH IN"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Scroll over a hand wheel to turn the valve open or closed"
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.75, 0.7, 0.6))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(subtitle)

	# ── Main 3-column layout ──
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	outer_vbox.add_child(columns)

	# ════════════════════════════════════════════════════════════════════
	# LEFT COLUMN — Recipe info & targets
	# ════════════════════════════════════════════════════════════════════
	var left_col := VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(190, 0)
	left_col.add_theme_constant_override("separation", 5)
	columns.add_child(left_col)

	var info_title := Label.new()
	info_title.text = "── Brew Info ──"
	info_title.add_theme_font_size_override("font_size", 14)
	info_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	info_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(info_title)

	_recipe_label = Label.new()
	_recipe_label.text = "Recipe: —"
	_recipe_label.add_theme_font_size_override("font_size", 13)
	left_col.add_child(_recipe_label)

	_style_label = Label.new()
	_style_label.text = "Style: —"
	_style_label.add_theme_font_size_override("font_size", 13)
	left_col.add_child(_style_label)

	var spacer1 := Control.new()
	spacer1.custom_minimum_size = Vector2(0, 6)
	left_col.add_child(spacer1)

	var targets_title := Label.new()
	targets_title.text = "── Targets ──"
	targets_title.add_theme_font_size_override("font_size", 14)
	targets_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	targets_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(targets_title)

	_target_temp_label = Label.new()
	_target_temp_label.text = "Target Temp: —°F"
	_target_temp_label.add_theme_font_size_override("font_size", 14)
	_target_temp_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	left_col.add_child(_target_temp_label)

	_target_flow_label = Label.new()
	_target_flow_label.text = "Target Flow: — gal/min"
	_target_flow_label.add_theme_font_size_override("font_size", 14)
	_target_flow_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	left_col.add_child(_target_flow_label)

	_thickness_label = Label.new()
	_thickness_label.text = "Thickness: — qt/lb"
	_thickness_label.add_theme_font_size_override("font_size", 13)
	_thickness_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	left_col.add_child(_thickness_label)

	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(0, 6)
	left_col.add_child(spacer2)

	var hint_title := Label.new()
	hint_title.text = "── Hints ──"
	hint_title.add_theme_font_size_override("font_size", 14)
	hint_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	hint_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(hint_title)

	var hint1 := Label.new()
	hint1.text = "1. Set flow rate first\n   (hot valve)\n2. Then adjust temp\n   (cold valve trims down)\nBoth wide open = too cold!"
	hint1.add_theme_font_size_override("font_size", 12)
	hint1.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	hint1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_col.add_child(hint1)

	_cold_info_label = Label.new()
	_cold_info_label.text = "Hot water: %.0f°F\nCold water: %.0f°F" % [HOT_WATER_TEMP_F, _cold_base_f]
	_cold_info_label.add_theme_font_size_override("font_size", 12)
	_cold_info_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	left_col.add_child(_cold_info_label)

	# ════════════════════════════════════════════════════════════════════
	# CENTER COLUMN — Gauges & fill progress
	# ════════════════════════════════════════════════════════════════════
	var center_col := VBoxContainer.new()
	center_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_col.add_theme_constant_override("separation", 6)
	columns.add_child(center_col)

	# Flow Rate Gauge (ON TOP — player dials flow first)
	_flow_header = Label.new()
	var flow_header := _flow_header
	flow_header.text = "▶ FLOW RATE"
	flow_header.add_theme_font_size_override("font_size", 15)
	flow_header.add_theme_color_override("font_color", Color(0.4, 0.7, 1.0))
	flow_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(flow_header)

	_flow_gauge_bar = ProgressBar.new()
	_flow_gauge_bar.custom_minimum_size = Vector2(0, 26)
	_flow_gauge_bar.min_value = 0.0
	_flow_gauge_bar.max_value = 5.5
	_flow_gauge_bar.value = 0.0
	_flow_gauge_bar.show_percentage = false
	center_col.add_child(_flow_gauge_bar)

	var flow_row := HBoxContainer.new()
	flow_row.alignment = BoxContainer.ALIGNMENT_CENTER
	flow_row.add_theme_constant_override("separation", 16)
	center_col.add_child(flow_row)

	_flow_readout = Label.new()
	_flow_readout.text = "— gal/min"
	_flow_readout.add_theme_font_size_override("font_size", 22)
	flow_row.add_child(_flow_readout)

	_flow_status = Label.new()
	_flow_status.text = ""
	_flow_status.add_theme_font_size_override("font_size", 16)
	flow_row.add_child(_flow_status)

	# Temperature Gauge (below flow — player adjusts temp after flow is set)
	_temp_header = Label.new()
	var temp_header := _temp_header
	temp_header.text = "TEMPERATURE"
	temp_header.add_theme_font_size_override("font_size", 15)
	temp_header.add_theme_color_override("font_color", Color(0.6, 0.5, 0.4))
	temp_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(temp_header)

	_temp_gauge_bar = ProgressBar.new()
	_temp_gauge_bar.custom_minimum_size = Vector2(0, 26)
	_temp_gauge_bar.min_value = 130.0
	_temp_gauge_bar.max_value = 190.0
	_temp_gauge_bar.value = 152.0
	_temp_gauge_bar.show_percentage = false
	center_col.add_child(_temp_gauge_bar)

	var temp_row := HBoxContainer.new()
	temp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	temp_row.add_theme_constant_override("separation", 16)
	center_col.add_child(temp_row)

	_temp_readout = Label.new()
	_temp_readout.text = "—°F"
	_temp_readout.add_theme_font_size_override("font_size", 22)
	temp_row.add_child(_temp_readout)

	_temp_status = Label.new()
	_temp_status.text = ""
	_temp_status.add_theme_font_size_override("font_size", 16)
	temp_row.add_child(_temp_status)

	# Mash Tun Fill Progress
	var fill_header := Label.new()
	fill_header.text = "MASH TUN"
	fill_header.add_theme_font_size_override("font_size", 15)
	fill_header.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	fill_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(fill_header)

	_fill_bar = ProgressBar.new()
	_fill_bar.custom_minimum_size = Vector2(0, 30)
	_fill_bar.min_value = 0.0
	_fill_bar.max_value = 100.0
	_fill_bar.value = 0.0
	_fill_bar.show_percentage = false
	center_col.add_child(_fill_bar)

	_fill_label = Label.new()
	_fill_label.text = "Mash Tun: 0.0 / 0.0 gal"
	_fill_label.add_theme_font_size_override("font_size", 14)
	_fill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_fill_label)

	# Phase/timer label (visible during FILLING_TO_FALSE_BOTTOM and SCORING)
	_phase_timer_label = Label.new()
	_phase_timer_label.text = ""
	_phase_timer_label.add_theme_font_size_override("font_size", 18)
	_phase_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase_timer_label.visible = false
	center_col.add_child(_phase_timer_label)

	_accuracy_label = Label.new()
	_accuracy_label.text = ""
	_accuracy_label.add_theme_font_size_override("font_size", 18)
	_accuracy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_accuracy_label.visible = false
	center_col.add_child(_accuracy_label)

	# ════════════════════════════════════════════════════════════════════
	# RIGHT COLUMN — Globe valve hand wheels
	# ════════════════════════════════════════════════════════════════════
	var right_col := VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(260, 0)
	right_col.add_theme_constant_override("separation", 4)
	columns.add_child(right_col)

	var valve_title := Label.new()
	valve_title.text = "── Globe Valves ──"
	valve_title.add_theme_font_size_override("font_size", 14)
	valve_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	valve_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_col.add_child(valve_title)

	# Two wheels side by side — hot is bigger
	var wheel_row := HBoxContainer.new()
	wheel_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wheel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	wheel_row.add_theme_constant_override("separation", 16)
	right_col.add_child(wheel_row)

	# ── Hot Water Valve (LARGE wheel) ──
	var hot_col := VBoxContainer.new()
	hot_col.alignment = BoxContainer.ALIGNMENT_CENTER
	hot_col.add_theme_constant_override("separation", 3)
	wheel_row.add_child(hot_col)

	var hot_title := Label.new()
	hot_title.text = "HOT"
	hot_title.add_theme_font_size_override("font_size", 15)
	hot_title.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	hot_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hot_col.add_child(hot_title)

	# Big hand wheel: radius 60, 5 turns, red
	_hot_wheel = ValveWheel.new(60.0, HOT_WHEEL_TOTAL_TURNS, Color(0.85, 0.3, 0.2))
	_hot_wheel.scroll_step = HOT_SCROLL_STEP
	_hot_wheel.turned.connect(_on_hot_wheel_turned)
	hot_col.add_child(_hot_wheel)

	_hot_pct_label = Label.new()
	_hot_pct_label.text = "0%"
	_hot_pct_label.add_theme_font_size_override("font_size", 16)
	_hot_pct_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))
	_hot_pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hot_col.add_child(_hot_pct_label)

	_hot_turns_label = Label.new()
	_hot_turns_label.text = "0.0 / 5 turns"
	_hot_turns_label.add_theme_font_size_override("font_size", 11)
	_hot_turns_label.add_theme_color_override("font_color", Color(0.6, 0.5, 0.4))
	_hot_turns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hot_col.add_child(_hot_turns_label)

	var hot_desc := Label.new()
	hot_desc.text = "%.0f°F  |  %.1f gpm" % [HOT_WATER_TEMP_F, HOT_VALVE_MAX_GPM]
	hot_desc.add_theme_font_size_override("font_size", 11)
	hot_desc.add_theme_color_override("font_color", Color(0.55, 0.45, 0.38))
	hot_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hot_col.add_child(hot_desc)

	# ── Cold Water Valve (SMALL wheel) ──
	var cold_col := VBoxContainer.new()
	cold_col.alignment = BoxContainer.ALIGNMENT_CENTER
	cold_col.add_theme_constant_override("separation", 3)
	wheel_row.add_child(cold_col)

	var cold_title := Label.new()
	cold_title.text = "COLD"
	cold_title.add_theme_font_size_override("font_size", 15)
	cold_title.add_theme_color_override("font_color", Color(0.3, 0.6, 1.0))
	cold_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(cold_title)

	# Small hand wheel: radius 40, 3 turns, blue
	_cold_wheel = ValveWheel.new(40.0, COLD_WHEEL_TOTAL_TURNS, Color(0.25, 0.45, 0.85))
	_cold_wheel.scroll_step = COLD_SCROLL_STEP
	_cold_wheel.turned.connect(_on_cold_wheel_turned)
	cold_col.add_child(_cold_wheel)

	# Register the valves for keyboard selection (hot on the left, cold on the
	# right) and highlight the first so Up/Down has a visible target.
	_kb_dials = [_hot_wheel, _cold_wheel]
	_kb_select(0)

	_cold_pct_label = Label.new()
	_cold_pct_label.text = "0%"
	_cold_pct_label.add_theme_font_size_override("font_size", 16)
	_cold_pct_label.add_theme_color_override("font_color", Color(0.3, 0.6, 1.0))
	_cold_pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(_cold_pct_label)

	_cold_turns_label = Label.new()
	_cold_turns_label.text = "0.0 / 3 turns"
	_cold_turns_label.add_theme_font_size_override("font_size", 11)
	_cold_turns_label.add_theme_color_override("font_color", Color(0.4, 0.5, 0.6))
	_cold_turns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(_cold_turns_label)

	_cold_desc_label = Label.new()
	_cold_desc_label.text = "%.0f°F  |  %.1f gpm" % [_cold_base_f, COLD_VALVE_MAX_GPM]
	_cold_desc_label.add_theme_font_size_override("font_size", 11)
	_cold_desc_label.add_theme_color_override("font_color", Color(0.38, 0.45, 0.55))
	_cold_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(_cold_desc_label)

	# ════════════════════════════════════════════════════════════════════
	# BOTTOM ROW — Instructions + buttons
	# ════════════════════════════════════════════════════════════════════
	_instruction_label = Label.new()
	_instruction_label.text = "Waiting for recipe..."
	_instruction_label.add_theme_font_size_override("font_size", 14)
	_instruction_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	_instruction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_instruction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer_vbox.add_child(_instruction_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	outer_vbox.add_child(btn_row)

	_start_button = Button.new()
	_start_button.text = "Start Filling"
	_start_button.custom_minimum_size = Vector2(180, 44)
	_start_button.visible = false
	_start_button.pressed.connect(_on_start_pressed)
	btn_row.add_child(_start_button)

	# Add Enzymes — mash-stage (Lauter-Fast, Extra-Extract). Only before filling.
	_enzyme_button = Button.new()
	_enzyme_button.text = "Add Enzymes"
	_enzyme_button.custom_minimum_size = Vector2(150, 44)
	_enzyme_button.visible = false
	_enzyme_button.tooltip_text = "Dose mash-stage enzymes (Lauter-Fast, Extra-Extract) before you start filling."
	_enzyme_button.pressed.connect(_open_enzyme_panel)
	btn_row.add_child(_enzyme_button)

	_close_button = Button.new()
	_close_button.text = "Cancel"
	_close_button.custom_minimum_size = Vector2(100, 36)
	_close_button.pressed.connect(_on_close)
	btn_row.add_child(_close_button)
