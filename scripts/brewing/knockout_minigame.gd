# knockout_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Knockout (KO) mini-game for Liquid Bliss brew day.
#
# CONCEPT:
#   After the boil & whirlpool, hot wort (~200°F) must be cooled to the
#   yeast's pitching temperature before entering the fermentor. The wort
#   flows through a plate heat exchanger with two coolant inputs:
#     • COLD WATER — same ground-water supply used during mash-in (~55°F)
#     • GLYCOL — chilled glycol from the brewery's glycol system (~28°F)
#
#   The player controls THREE things:
#     1. PUMP SPEED — how fast wort moves through the HX (scroll knob)
#     2. COLD WATER VALVE (multi-turn wheel) — base cooling
#     3. GLYCOL BALL VALVE (45° handle) — extra cooling power (lagers)
#        Ball valve: easy to slam open, hard to fine-tune
#
# PHASES:
#   1. PUSH-OUT — Hose is full of water. Player pushes water out with wort.
#      Water is clear; wort transitions to SRM color. If player has a
#      T-fitting + drain, they can divert water to drain. Otherwise water
#      goes straight into the FV (diluting gravity/ABV/IBUs).
#   2. PRIMING — HX stabilizes for a few seconds (no scoring yet)
#   3. SCORING — Temperature accuracy is measured and scored
#   4. COMPLETE — Results shown
#
# KO DURATION:
#   Based on boil kettle volume ÷ pump flow rate. Creative math scales
#   real-world minutes down to 15–30 seconds of gameplay.
#
# YEAST PITCHING:
#   - Packets: prompted before KO starts (instant use)
#   - Kegs: visual keg in mini-game, pitch button during KO, 3 sec to pitch.
#     Keg volume drains visually. Best to pitch when temp is at target.
#
# HEAT EXCHANGER MATH:
#   avg_coolant = weighted avg of cold water & glycol temps by flow
#   effectiveness = 1 - exp(-coolant_ratio × HX_FACTOR)  (capped at 0.97)
#   wort_out = WORT_IN - effectiveness × (WORT_IN - avg_coolant)
#
# SCORING:
#   Temperature accuracy (0–1) — how close the wort output stayed to pitch temp
#   Stall penalty — if wort flow drops below minimum, score is penalized
#   Overall score = temp_accuracy - stall_penalty
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name KnockoutMinigame

# ─── Signals ─────────────────────────────────────────────────────────────────

signal knockout_complete(result: Dictionary)
signal knockout_cancelled

# ─── Constants ───────────────────────────────────────────────────────────────

## Wort enters the heat exchanger at this temperature (just off boil)
const WORT_IN_TEMP_F: float = 200.0

## Coolant source temperatures
const COLD_WATER_TEMP_F: float = 55.0   # Ground water (same as mash-in)
const GLYCOL_TEMP_F: float     = 28.0   # Brewery glycol loop

## Pump / valve flow capacities (gallons per minute at 100%)
const PUMP_MAX_GPM: float       = 5.0   # Wort pump max throughput
const COLD_VALVE_MAX_GPM: float = 8.0   # Cold water — high capacity
const GLYCOL_VALVE_MAX_GPM: float = 3.0 # Glycol — smaller lines

## Pump: scroll-wheel turns to go 0→100%
const PUMP_TOTAL_TURNS: float    = 4.0
const PUMP_SCROLL_STEP: float    = 0.04  # per tick

## Cold water valve: multi-turn wheel (same as before)
const COLD_WHEEL_TOTAL_TURNS: float  = 3.0
const COLD_SCROLL_STEP: float        = 0.03

## Glycol BALL VALVE: 90° quarter-turn (9 o'clock closed → 12 o'clock open).
## Quick-opening characteristic — easy to slam fully open, hard to fine-tune.
## Non-linear flow curve: flow = angle^0.4 (most flow happens early in travel).
const GLYCOL_BALL_ANGLE_RANGE_DEG: float = 90.0  # 9 o'clock → 12 o'clock
const GLYCOL_BALL_SCROLL_STEP_DEG: float = 6.0   # degrees per scroll tick — slams open fast!

## Heat exchanger effectiveness factor
const HX_FACTOR: float = 0.7
const MAX_EFFECTIVENESS: float = 0.97

## Scoring tolerances
const TEMP_PERFECT_F: float     = 2.0
const TEMP_GOOD_F: float        = 5.0
const TEMP_MAX_PENALTY_F: float = 12.0

## Minimum wort flow — below this the transfer stalls
const MIN_WORT_FLOW_GPM: float     = 1.0
const STALL_PENALTY_PER_SEC: float = 0.04

## Minimum flow to register (prevents divide-by-zero)
const MIN_FLOW_GPM: float = 0.05

## Deadheading — pump running with no open pathway (discharge blocked).
## A brief deadhead while fumbling a valve is forgiven; sustained deadheading
## cooks the pump and accrues damage that persists on the WortPump part.
const DEADHEAD_PUMP_MIN: float        = 0.05  # pump considered "on" above this
const DEADHEAD_GRACE_SEC: float       = 0.75  # warn immediately, damage after this
const DEADHEAD_DAMAGE_PER_SEC: float  = 6.0   # ~15s full deadhead ≈ destroyed

## Screen shake when a deadhead begins (CanvasLayer offset jitter).
const SHAKE_DURATION_SEC: float = 0.2
const SHAKE_MAGNITUDE_PX: float = 8.0

## Cold water temperature drift
const COLD_DRIFT_MAX_F: float  = 2.0
const DRIFT_SPEED: float       = 0.6

## Priming phase duration (HX stabilizes)
const PRIMING_SEC: float = 3.0

## Push-out game duration (seconds) — NOT real physics, tuned for fun
const PUSH_OUT_FAST_SEC: float = 3.0   # at max pump
const PUSH_OUT_SLOW_SEC: float = 5.0   # at min viable pump (20%)

## Hose diameter (all connections are 1.5" tri-clamp)
const HOSE_DIAMETER_INCHES: float = 1.5

## Pixels per foot for converting hose path length to real feet
const PIXELS_PER_FOOT: float = 12.0

## Yeast pitch duration (seconds to empty a keg)
const YEAST_PITCH_DURATION_SEC: float = 3.0

# ─── State ───────────────────────────────────────────────────────────────────

enum Phase { READY, PUSH_OUT, PRIMING, SCORING, COMPLETE }

var _phase: int = Phase.READY

# Valve/pump positions: 0.0 = off/closed, 1.0 = full/open
var _pump_speed: float    = 0.0
var _cold_valve: float    = 0.0
var _glycol_valve: float  = 0.0

# Timer
var _elapsed_sec: float = 0.0

# Targets (set by start())
var _target_temp_f: float     = 68.0
var _recipe_name: String      = ""
var _style_name: String       = ""
var _yeast_name: String       = ""

# Volume data
var _boil_volume_bbl: float   = 5.0   # BBL in the boil kettle
var _wort_srm: float          = 8.0   # SRM of the wort (for color)
var _ko_duration_sec: float   = 20.0  # Calculated from volume / flow

# Hose push-out data
var _hose_length_ft: float    = 10.0  # Calculated from actual hose path
var _hose_volume_gal: float   = 0.0   # Calculated from length + diameter
var _hose_water_remaining_gal: float = 0.0  # How much water is left in hose
var _water_to_fv_gal: float   = 0.0   # Water that went into the FV
var _water_to_drain_gal: float = 0.0  # Water that went to drain
var _push_out_complete: bool  = false  # True once all water is pushed out

# Pathway detection — VisualValveManager mode (like waste-out minigame)
var _has_t_drain: bool        = false  # True if player built T + drain on KO path
var _flow_to_drain: bool      = false  # True if flow currently reaches drain
var _flow_to_fv: bool         = false  # True if flow currently reaches FV end
var _pathway_mode: bool       = false  # True when we have parts to display
var _pathway_parts: Array     = []     # All ConnectableParts on the KO path
var _pathway_valve_parts: Array = []   # Valve/toggleable parts for VisualValveManager
var _vessel_valve_node: TankValve = null  # BK output valve
var _drain_part: ConnectablePart = null   # The drain part (for does_flow_reach)
var _vis: VisualValveManager = null       # Pipeline diagram widget

# Deadheading — pump on with no open pathway
var _pump_part: WortPump   = null   # The physical pump that takes the damage
var _deadheading: bool     = false  # True this frame the pump is deadheading
var _deadhead_time: float  = 0.0    # Seconds spent in the current deadhead
var _shake_time: float     = 0.0    # Remaining screen-shake time

# Yeast pitching
var _yeast_source_type: String = ""    # "packet" or "keg"
var _yeast_keg: YeastKeg       = null  # Reference to the yeast keg (if pitching from keg)
var _yeast_pitched: bool       = false # True once yeast is fully pitched
var _yeast_pitching: bool      = false # True while actively pitching (3 sec)
var _yeast_pitch_progress: float = 0.0 # 0→1 over 3 seconds
var _yeast_keg_start_volume: float = 0.0  # Starting volume in the keg (for visual)
var _packet_pitched: bool      = false # True if packet was used before KO

# Diacetyl-Gone (ALDC) — poured in with the yeast at knockout
var _calls_for_aldc: bool   = false    # recipe flagged it → button flashes as a prompt
var _batch_bbl: float       = 5.0      # batch size, for the 5 oz/bbl target
var _aldc_dosed: bool       = false
var _aldc_accuracy: float   = 0.0      # pour quality 0–1 → enzyme strength
var _aldc_oz: float         = 0.0      # oz actually poured
var _aldc_pour_open: bool   = false    # true while the pour sub-minigame is open (freezes KO)
var _aldc_flash_time: float = 0.0

# Tracking for scoring
var _sample_count: int        = 0
var _temp_error_sum: float    = 0.0
var _stall_seconds: float     = 0.0
var _current_wort_out_temp: float = WORT_IN_TEMP_F
var _current_wort_flow: float = 0.0
var _filling_started: bool    = false

# Running average of wort output temp
var _temp_sample_sum: float   = 0.0
var _temp_sample_count: int   = 0

# Total wort transferred (for progress bar)
var _total_wort_transferred_gal: float = 0.0
var _total_wort_to_transfer_gal: float = 0.0

# Cold-water source temp for this run. Overwritten at start() with the live
# seasonal ground-water temp (colder in winter → easier to chill wort).
var _cold_base_f: float       = COLD_WATER_TEMP_F

# Cold water temperature drift
var _cold_temp_now: float     = COLD_WATER_TEMP_F
var _cold_drift_target: float = 0.0
var _cold_drift_current: float = 0.0
var _drift_timer: float       = 0.0

# Pitch temp when yeast was actually pitched (for quality scoring)
var _pitch_temp_actual: float = -1.0

# Two-stage HX + conveyor delay (water and glycol never mix; tweaks reach the
# outlet thermometer after the wort travels through the plates).
var _sim: KnockoutSim = KnockoutSim.new()
# In-world pathway visuals (see-through pipes, X / ▲ valves, dead legs).
var _overlay: KoPathwayOverlay = null
# HX diagram (temperature ribbon) + "change on the way" banner.
var _hx_view: KoHxView = null
var _incoming_label: Label = null
# "View pipes in brewery" — hides the panel so the real pathway shows.
var _bg: ColorRect = null
var _back_button: Button = null
var _brewery_view: bool = false

# ── In-world knockout (world_mode) ──────────────────────────────────────────
## Set BEFORE add_child: run KO live in the brewery (no pause, no full-screen
## panel). A slim HUD strip sits at the bottom; the HX close-up (dials + ribbon)
## opens from the Heat Exchanger fixture.
var world_mode: bool = false
var _controls_col: Control = null
var _hud: PanelContainer = null
var _closeup: PanelContainer = null
var _target_label: Label = null
var _bk_vessel: Node = null
## [{ "fmt": FermentorTank, "part": ConnectablePart or null (direct hose) }]
var _fv_links: Array = []
## Fermentors the open path is filling right now (live, from valve states).
var active_fvs: Array = []
## The tank this KO is filling (first one the open path reached once flowing).
var _last_target_fv = null
## Live KO network solve (KoTargets.solve) — FV hose ports are destinations.
var _ko_res: Dictionary = {}
## Tank levels: KO progress 0→1 (game-compressed), gallons each FV received.
var _ko_prog: float = 0.0
var _fv_gal: Dictionary = {}          # FermentorTank instance id → gallons
var _scoring_duration: float = 15.0
## Viewport picking settings to put back when the in-world KO ends.
var _pick_restore: Array = []
## HX close-up width (docked on the right).
const CLOSEUP_W := 540
## D-pad / arrow-key picker: the 3 dials + every valve on the KO path.
## [{ "kind": "dial"|"valve", "node": Node, "name": String }]
var _sel_items: Array = []
var _sel_idx: int = 0
var _sel_label: Label = null
var _sel_ring: Node2D = null
var _dpad_hold: float = 0.0          # how long ▲/▼ has been held (dial repeat)
var _dpad_rep: float = 0.0


## Pulsing ring over the valve the D-pad has picked (lives in the brewery).
class KoSelectRing extends Node2D:
	var target: Node2D = null
	var label: String = ""
	var _t: float = 0.0

	func _ready() -> void:
		z_as_relative = false
		z_index = 4000

	func _process(delta: float) -> void:
		_t += delta
		visible = target != null and is_instance_valid(target) and target.is_inside_tree()
		if visible:
			global_position = target.global_position
			queue_redraw()

	func _draw() -> void:
		var a: float = 0.6 + 0.35 * sin(_t * 7.0)
		draw_arc(Vector2.ZERO, 13.0, 0.0, TAU, 40, Color(0.05, 0.05, 0.05, 0.6), 5.0)
		draw_arc(Vector2.ZERO, 13.0, 0.0, TAU, 40, Color(1.0, 0.88, 0.2, a), 3.0)
		if label != "":
			var f: Font = ThemeDB.fallback_font
			var fs := 9
			var w: float = f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var p := Vector2(-w * 0.5, -19.0)
			draw_rect(Rect2(p + Vector2(-3, -9), Vector2(w + 6, 12)), Color(0.05, 0.05, 0.05, 0.8))
			draw_string(f, p, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.9, 0.35))


func _exit_tree() -> void:
	if world_mode:
		_ko_camera(false)
		_set_arrow_walk(true)
		if _sel_ring != null and is_instance_valid(_sel_ring):
			_sel_ring.queue_free()
		_sel_ring = null
	if not _pick_restore.is_empty():
		var vp := get_viewport()
		if vp:
			vp.physics_object_picking_sort = bool(_pick_restore[0])
			vp.physics_object_picking_first_only = bool(_pick_restore[1])
		_pick_restore = []
## Wort lost to the drain or split into a second FV during the wort phases.
var _lost_gal: float = 0.0


# ─── UI Nodes ────────────────────────────────────────────────────────────────

var _panel: PanelContainer

# Left info column
var _recipe_label: Label
var _style_label: Label
var _yeast_label: Label
var _target_temp_label: Label
var _min_flow_label: Label

# Center gauges
var _temp_gauge_bar: ProgressBar
var _temp_readout: Label
var _temp_status: Label
var _flow_gauge_bar: ProgressBar
var _flow_readout: Label
var _flow_status: Label
var _transfer_bar: ProgressBar
var _transfer_label: Label

# Sight glass (push-out color display)
var _sight_glass_rect: ColorRect
var _sight_glass_label: Label

# Section headers
var _flow_header: Label
var _temp_header: Label

# Right valve/pump controls
var _pump_wheel: ValveWheel
var _pump_pct_label: Label
var _pump_turns_label: Label
var _cold_wheel: ValveWheel
var _cold_pct_label: Label
var _cold_turns_label: Label
var _glycol_handle: BallValveHandle
var _glycol_pct_label: Label
var _glycol_angle_label: Label

# ── Keyboard control of the valves ────────────────────────────────────────
# Left/Right selects a dial (it blinks), Up/Down turns the selected dial.
# The mouse wheel / trackpad still turn whichever dial is hovered.
var _kb_dials: Array = []   # dials left→right, in selectable order
var _kb_sel: int = 0

# Phase / timer display
var _phase_timer_label: Label

# Push-out pathway controls
var _pathway_section: VBoxContainer  # Container for pipeline diagram
var _pathway_status_label: Label     # Flow direction status text

# Yeast pitching UI
var _yeast_section: VBoxContainer
var _pitch_button: Button
var _aldc_button: Button
var _yeast_keg_bar: ProgressBar
var _yeast_keg_label: Label
var _yeast_status_label: Label

# Bottom
var _instruction_label: Label
var _accuracy_label: Label
var _start_button: Button
var _close_button: Button

# Cold water temp display
var _cold_temp_hint: Label
var _cold_desc_label: Label    # cold valve "°F | gpm" caption

# ═══════════════════════════════════════════════════════════════════════════════
# INNER CLASS: ValveWheel — a custom drawn hand wheel you scroll to turn
# ═══════════════════════════════════════════════════════════════════════════════

## − / + button under a dial: tap = one notch, hold = keeps turning. Works with
## a mouse, a laptop trackpad tap, or a touch screen.
class NudgeButton extends Button:
	var dial: Control = null
	var dir: int = 1
	var _held: float = 0.0
	var _rep: float = 0.0

	func _init(p_dial: Control, p_dir: int) -> void:
		dial = p_dial
		dir = p_dir
		text = "+" if p_dir > 0 else "−"
		tooltip_text = "Open more" if p_dir > 0 else "Close more"
		custom_minimum_size = Vector2(38, 28)
		focus_mode = Control.FOCUS_NONE     # D-pad picking stays on the dials
		add_theme_font_size_override("font_size", 18)
		button_down.connect(func():
			_held = 0.0
			_rep = 0.0
			if is_instance_valid(dial):
				dial.nudge(dir))

	func _process(delta: float) -> void:
		if not button_pressed or not is_instance_valid(dial):
			return
		_held += delta
		if _held < 0.35:
			return
		_rep += delta
		while _rep >= 0.07:
			_rep -= 0.07
			dial.nudge(dir)


## Click-and-drag (mouse or trackpad) up = open, down = close.
static func dial_drag(ctl: Control, event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		ctl.set_meta("drag_acc", 0.0)
		return event.pressed
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		var acc: float = float(ctl.get_meta("drag_acc", 0.0)) - event.relative.y + event.relative.x * 0.5
		while acc >= 6.0:
			ctl.nudge(1)
			acc -= 6.0
		while acc <= -6.0:
			ctl.nudge(-1)
			acc += 6.0
		ctl.set_meta("drag_acc", acc)
		return true
	if event is InputEventPanGesture:       # two-finger trackpad swipe
		var acc2: float = float(ctl.get_meta("pan_acc", 0.0)) - event.delta.y
		while acc2 >= 1.0:
			ctl.nudge(1)
			acc2 -= 1.0
		while acc2 <= -1.0:
			ctl.nudge(-1)
			acc2 += 1.0
		ctl.set_meta("pan_acc", acc2)
		return true
	return false


class ValveWheel extends Control:
	signal turned(open_pct: float)

	var wheel_radius: float = 55.0
	var total_turns: float  = 5.0
	var current_turns: float = 0.0
	var scroll_step: float  = 0.25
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

	## "wheel" (gate-valve handwheel), "pump" (centrifugal pump — turn the
	## round casing), "bibb" (inline pipe valve — turn the round handwheel).
	var look: String = "wheel"
	var _spin: float = 0.0

	func _draw() -> void:
		var center = size / 2.0
		var r = wheel_radius
		if look == "pump":
			_draw_pump(center, r)
			return
		if look == "bibb":
			_draw_bibb(center, r)
			return

		# Outer rim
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

		# Position indicator
		var pct_angle = -PI / 2.0 + (current_turns / total_turns) * TAU
		var dot_pos = center + Vector2.from_angle(pct_angle) * (r + 2)
		draw_circle(dot_pos, 4.0, Color(1.0, 1.0, 1.0, 0.9))

	func _process(delta: float) -> void:
		if look == "pump" and current_turns > 0.0:
			_spin += delta * 14.0 * (current_turns / total_turns)   # impeller speed = setting
			queue_redraw()
		elif look == "bibb" and current_turns > 0.0:
			_spin += delta
			queue_redraw()
		if selected:
			_blink += delta
			queue_redraw()

	## Hover / keyboard-selected rings + the setting dot on a ring of radius r.
	func _draw_marks(c: Vector2, r: float) -> void:
		if _hovered:
			draw_arc(c, r + 5, 0, TAU, 64, Color(1.0, 1.0, 1.0, 0.35), 2.0)
		if selected:
			var a: float = clampf(0.55 + 0.4 * sin(_blink * 7.0), 0.12, 0.95)
			draw_arc(c, r + 7, 0, TAU, 64, Color(1.0, 0.9, 0.2, a), 4.0)

	## CENTRIFUGAL PUMP: motor behind, round volute casing with the outlet
	## leaving tangentially up top. The round casing face is the knob you turn
	## (knurled rim + white setting dot); the impeller spins with the setting.
	func _draw_pump(c0: Vector2, r: float) -> void:
		var R: float = r * 0.78
		var c: Vector2 = c0 + Vector2(r * 0.18, r * 0.08)
		var ink := Color(0.08, 0.08, 0.09)
		# motor (finned can) behind, to the left
		var mot := Rect2(c.x - R - r * 0.55, c.y - R * 0.55, r * 0.7, R * 1.1)
		draw_rect(mot, Color(0.32, 0.34, 0.38))
		for i in 5:
			var fx: float = mot.position.x + 3.0 + i * (mot.size.x - 6.0) / 4.0
			draw_line(Vector2(fx, mot.position.y + 2), Vector2(fx, mot.end.y - 2), Color(0.22, 0.23, 0.26), 1.5)
		draw_rect(mot, ink, false, 1.5)
		# base / feet
		draw_rect(Rect2(mot.position.x - 2, c.y + R * 0.95, (c.x + R) - mot.position.x + 4, r * 0.12), Color(0.25, 0.26, 0.28))
		# outlet: leaves the casing tangentially at the top, toward the right
		var out_w: float = R * 0.42
		var o := Rect2(c.x, c.y - R, R * 1.05, out_w)
		draw_rect(o, Color(0.72, 0.74, 0.77))
		draw_rect(o, ink, false, 1.5)
		draw_rect(Rect2(o.end.x - 3, o.position.y - 3, 5, out_w + 6), Color(0.82, 0.84, 0.86))   # flange
		# volute casing (stainless) …
		draw_circle(c, R, Color(0.74, 0.76, 0.79))
		draw_arc(c, R, 0, TAU, 48, ink, 2.0)
		# … whose round FACE is the turnable knob, in the dial's colour
		var face: float = R * 0.78
		draw_circle(c, face, rim_color.darkened(0.15))
		var turn: float = (current_turns / total_turns) * TAU
		for i in 24:      # knurled grip that turns with the setting
			var a: float = turn + i * TAU / 24.0
			draw_line(c + Vector2.from_angle(a) * face * 0.86, c + Vector2.from_angle(a) * face, rim_color.lightened(0.3), 1.5)
		draw_arc(c, face, 0, TAU, 48, ink, 1.5)
		# impeller vanes (curved), spinning when the pump runs
		for i in 6:
			var a0: float = _spin + i * TAU / 6.0
			var p0: Vector2 = c + Vector2.from_angle(a0) * face * 0.22
			var p1: Vector2 = c + Vector2.from_angle(a0 + 0.5) * face * 0.5
			var p2: Vector2 = c + Vector2.from_angle(a0 + 0.8) * face * 0.72
			draw_polyline(PackedVector2Array([p0, p1, p2]), Color(0.95, 0.93, 0.88, 0.85), 2.0, true)
		draw_circle(c, face * 0.2, ink)                       # inlet eye
		draw_circle(c, face * 0.1, Color(0.5, 0.5, 0.52))
		# setting dot on the knob rim (0 = straight up)
		draw_circle(c + Vector2.from_angle(-PI / 2.0 + turn) * face * 0.93, 3.5, Color(1, 1, 1, 0.95))
		_draw_marks(c, R)

	## INLINE PIPE VALVE (cold water): the pipe runs straight through, a globe
	## body in the middle, bonnet + stem up, and the round handwheel on top —
	## the part you turn. Water moves through the pipe more as it opens.
	func _draw_bibb(c0: Vector2, r: float) -> void:
		var ink := Color(0.08, 0.08, 0.09)
		var steel := Color(0.74, 0.76, 0.79)
		var py: float = c0.y + r * 0.42
		var pw: float = r * 0.3
		# the pipe, straight through
		var pipe := Rect2(c0.x - r - 6, py - pw * 0.5, 2.0 * r + 12, pw)
		draw_rect(pipe, steel.darkened(0.08))
		draw_rect(pipe, ink, false, 1.2)
		# water moving inside (faster + more of it as it opens)
		var open_pct: float = current_turns / total_turns
		if open_pct > 0.0:
			var step: float = 9.0
			var off: float = fmod(_spin * (20.0 + 60.0 * open_pct), step)
			var x: float = pipe.position.x + off
			while x < pipe.end.x - 3.0:
				draw_line(Vector2(x, py), Vector2(minf(x + 2.0 + 4.0 * open_pct, pipe.end.x - 2.0), py),
					Color(0.45, 0.72, 1.0, 0.5 + 0.5 * open_pct), pw * 0.45)
				x += step
		# pipe flanges either side of the body
		for sx in [-1.0, 1.0]:
			draw_rect(Rect2(c0.x + sx * r * 0.55 - 2, py - pw * 0.85, 4, pw * 1.7), steel.lightened(0.1))
			draw_rect(Rect2(c0.x + sx * r * 0.55 - 2, py - pw * 0.85, 4, pw * 1.7), ink, false, 1.0)
		# globe body
		draw_circle(Vector2(c0.x, py), r * 0.36, steel)
		draw_arc(Vector2(c0.x, py), r * 0.36, 0, TAU, 32, ink, 1.5)
		# bonnet + stem up to the handwheel
		var hc: Vector2 = Vector2(c0.x, c0.y - r * 0.42)
		draw_rect(Rect2(c0.x - r * 0.14, py - r * 0.62, r * 0.28, r * 0.3), steel.darkened(0.12))
		draw_rect(Rect2(c0.x - r * 0.14, py - r * 0.62, r * 0.28, r * 0.3), ink, false, 1.2)
		draw_line(Vector2(c0.x, py - r * 0.6), hc, ink, 4.0)
		draw_line(Vector2(c0.x, py - r * 0.6), hc, steel.lightened(0.15), 2.0)
		# round handwheel (top view): THE part you turn
		var hr: float = r * 0.5
		var turn: float = open_pct * TAU
		draw_circle(hc, hr, rim_color.darkened(0.1))
		draw_arc(hc, hr, 0, TAU, 40, ink, 2.0)
		draw_arc(hc, hr * 0.8, 0, TAU, 40, rim_color.lightened(0.3), 1.5)
		for i in 4:        # spokes that turn with the setting
			var a: float = turn + i * TAU / 4.0
			draw_line(hc, hc + Vector2.from_angle(a) * hr * 0.8, rim_color.lightened(0.35), 2.0)
		draw_circle(hc, hr * 0.2, Color(0.85, 0.85, 0.85))
		draw_circle(hc + Vector2.from_angle(-PI / 2.0 + turn) * hr * 0.92, 3.0, Color(1, 1, 1, 0.95))
		_draw_marks(hc, hr)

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
				return
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				nudge(-1)
				accept_event()
				return
		if KnockoutMinigame.dial_drag(self, event):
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
# INNER CLASS: BallValveHandle — 45° quarter-turn ball valve
# Easy to slam open, hard to fine-tune. Non-linear feel.
# ═══════════════════════════════════════════════════════════════════════════════

class BallValveHandle extends Control:
	signal turned(open_pct: float)

	var handle_length: float = 50.0
	var current_angle_deg: float = 0.0   # 0 = closed (9 o'clock), 90 = open (12 o'clock)
	var scroll_step_deg: float = 3.0     # degrees per scroll tick — coarse!
	var handle_color: Color = Color(0.15, 0.7, 0.7)
	var _hovered: bool = false
	var selected: bool = false   # keyboard-selected (blinking highlight)
	var _blink: float = 0.0

	## Non-linear flow curve exponent.
	## < 1.0 = quick-opening (flow jumps up fast, then plateaus)
	## This means most of the flow change happens in the first half of rotation,
	## making it easy to slam open but very hard to land on a precise flow %.
	const FLOW_EXPONENT: float = 0.4

	func _init(length: float = 50.0, color: Color = Color(0.15, 0.7, 0.7)) -> void:
		handle_length = length
		handle_color = color
		custom_minimum_size = Vector2(length * 2 + 24, length * 2 + 24)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	## Convert angle position (0–90°) to flow percentage (0–1) using
	## a quick-opening curve.  flow = (angle/90)^0.4
	## At 10° → 39% flow,  30° → 63%,  45° → 73%,  60° → 83%,  90° → 100%
	func _angle_to_flow(angle_deg: float) -> float:
		var linear_pct: float = clampf(angle_deg / 90.0, 0.0, 1.0)
		return pow(linear_pct, FLOW_EXPONENT)

	func _draw() -> void:
		var center = size / 2.0

		# Draw the valve body (circle)
		draw_circle(center, handle_length * 0.25, Color(0.4, 0.4, 0.45))

		# Closed position indicator — 9 o'clock (pointing LEFT)
		var closed_end = center + Vector2.from_angle(PI) * handle_length * 0.8
		draw_line(center, closed_end, Color(0.7, 0.3, 0.25, 0.35), 2.0)

		# Open position indicator — 12 o'clock (pointing UP)
		var open_end = center + Vector2.from_angle(-PI / 2.0) * handle_length * 0.8
		draw_line(center, open_end, Color(0.3, 0.7, 0.35, 0.35), 2.0)

		# Small "C" and "O" labels at closed/open positions
		# (skip font rendering — just use colored dots as indicators)
		draw_circle(closed_end, 3.0, Color(0.7, 0.3, 0.25, 0.5))  # red dot at closed
		draw_circle(open_end, 3.0, Color(0.3, 0.7, 0.35, 0.5))    # green dot at open

		# Draw the handle at current angle
		# 9 o'clock (PI) → 12 o'clock (-PI/2) as angle goes 0→90
		# In screen coords (y-down), clockwise = increasing angle
		# PI + (current/90) × (PI/2) sweeps from left → up clockwise
		var handle_rad = PI + (current_angle_deg / 90.0) * (PI / 2.0)
		var handle_dir = Vector2.from_angle(handle_rad)
		var handle_end = center + handle_dir * handle_length
		var handle_w = max(4.0, handle_length * 0.12)

		# Color shifts from red (closed) through cyan to green (open)
		var angle_pct = current_angle_deg / 90.0
		var col: Color
		if angle_pct < 0.05:
			col = Color(0.7, 0.3, 0.25)       # red when closed
		elif angle_pct < 0.5:
			col = handle_color                  # cyan in the middle range
		else:
			col = handle_color.lerp(Color(0.3, 0.7, 0.35), (angle_pct - 0.5) / 0.5)

		draw_line(center, handle_end, col, handle_w)

		# Knob at the end of the handle
		draw_circle(handle_end, handle_w * 1.2, col.lightened(0.15))

		# Hover ring
		if _hovered:
			draw_arc(center, handle_length + 5, 0, TAU, 64, Color(1.0, 1.0, 1.0, 0.35), 2.0)

		# Blinking highlight when keyboard-selected.
		if selected:
			var a: float = clampf(0.55 + 0.4 * sin(_blink * 7.0), 0.12, 0.95)
			draw_arc(center, handle_length + 7, 0, TAU, 64, Color(1.0, 0.9, 0.2, a), 4.0)

		# Arc showing the 90° range from 9 o'clock to 12 o'clock
		# In Godot draw_arc, angles go counter-clockwise in y-up, but we're y-down
		# so we draw from PI to PI + PI/2 (= 3PI/2)
		draw_arc(center, handle_length * 0.6, PI, PI + PI / 2.0, 32,
				Color(1.0, 1.0, 1.0, 0.15), 1.5)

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

	## Turn the ball valve by one notch. dir = +1 opens, -1 closes.
	## Shared by the mouse wheel, trackpad, and the keyboard Up/Down keys.
	func nudge(dir: int) -> void:
		current_angle_deg = clampf(current_angle_deg + float(dir) * scroll_step_deg, 0.0, 90.0)
		turned.emit(_angle_to_flow(current_angle_deg))
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				nudge(1)
				accept_event()
				return
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				nudge(-1)
				accept_event()
				return
		if KnockoutMinigame.dial_drag(self, event):
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			_hovered = true
			queue_redraw()
		elif what == NOTIFICATION_MOUSE_EXIT:
			_hovered = false
			queue_redraw()

	## Returns the non-linear flow percentage (0–1), NOT the raw angle.
	func get_open_pct() -> float:
		return _angle_to_flow(current_angle_deg)

	func reset() -> void:
		current_angle_deg = 0.0
		queue_redraw()


# ═══════════════════════════════════════════════════════════════════════════════
# MAIN MINI-GAME
# ═══════════════════════════════════════════════════════════════════════════════

# ─── READY ───────────────────────────────────────────────────────────────────

func _ready() -> void:
	if world_mode:
		# In-world KO: the brewery keeps running — the player walks, clicks real
		# valves, and works the HX close-up. No pause, no full-screen panel.
		process_mode = Node.PROCESS_MODE_ALWAYS
		_sim.instant = true      # temp answers a valve / pump change right away
		# Clicks go to the TOPMOST thing under the mouse only (the lifted KO
		# valves), not whatever hose / tank / part happens to be behind it.
		var vp := get_viewport()
		_pick_restore = [vp.physics_object_picking_sort, vp.physics_object_picking_first_only]
		vp.physics_object_picking_sort = true
		vp.physics_object_picking_first_only = true
		_build_ui()
		_setup_world_ui()
		return
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()

# ─── PUBLIC API ──────────────────────────────────────────────────────────────

## Start the knockout minigame.
## config dictionary keys:
##   yeast_name: String — display name of the yeast
##   style_name: String — beer style
##   recipe_name: String — recipe display name
##   override_temp: float — override pitch temp (optional, -1 to auto)
##   boil_volume_bbl: float — BBL in the boil kettle
##   wort_srm: float — SRM of the wort
##   hose_path_points: PackedVector2Array — the hose path the player dragged
##   has_t_drain: bool — whether the KO pathway has a T + drain
##   yeast_source_type: String — "packet" or "keg"
##   yeast_keg: YeastKeg — reference to yeast keg (if source is keg)
##   packet_pitched: bool — true if packet was already used
func start(config: Dictionary) -> void:
	_recipe_name = config.get("recipe_name", "")
	_style_name = config.get("style_name", "")
	_yeast_name = config.get("yeast_name", "")
	_boil_volume_bbl = config.get("boil_volume_bbl", 5.0)
	_wort_srm = config.get("wort_srm", 8.0)
	_has_t_drain = config.get("has_t_drain", false)
	_yeast_source_type = config.get("yeast_source_type", "packet")
	_yeast_keg = config.get("yeast_keg", null)
	_packet_pitched = config.get("packet_pitched", false)
	_calls_for_aldc = config.get("calls_for_aldc", false)
	_batch_bbl = config.get("batch_bbl", _boil_volume_bbl)
	_pathway_parts = config.get("pathway_parts", [])
	_pathway_valve_parts = config.get("pathway_valve_parts", [])
	_vessel_valve_node = config.get("vessel_valve_node", null)
	_drain_part = config.get("drain_part", null)
	_pathway_mode = config.get("pathway_mode", false) and _pathway_parts.size() > 0

	# ── Set up VisualValveManager if we have pathway parts ──
	if _pathway_mode and _vis != null:
		_vis.setup(_pathway_parts, _pathway_valve_parts, "BK", _vessel_valve_node)
		_pathway_section.visible = true
	elif _pathway_section != null:
		_pathway_section.visible = false

	# Look up yeast pitch temperature
	var override_temp: float = config.get("override_temp", -1.0)
	var yeast = YeastDatabase.get_yeast_by_display(_yeast_name)
	if yeast != null and override_temp <= 0:
		_target_temp_f = yeast.pitch_temp_f
	elif override_temp > 0:
		_target_temp_f = override_temp
	else:
		_target_temp_f = 68.0

	# ── Calculate hose length from actual path ──
	var hose_path: PackedVector2Array = config.get("hose_path_points", PackedVector2Array())
	if hose_path.size() >= 2:
		var total_px: float = 0.0
		for i in range(hose_path.size() - 1):
			total_px += hose_path[i].distance_to(hose_path[i + 1])
		_hose_length_ft = total_px / PIXELS_PER_FOOT
	else:
		_hose_length_ft = 10.0  # fallback

	# Calculate hose volume: V = π × r² × L
	# diameter = 1.5 inches, so radius = 0.75 inches
	# Convert to gallons: 1 gallon = 231 cubic inches
	var radius_in: float = HOSE_DIAMETER_INCHES / 2.0
	var length_in: float = _hose_length_ft * 12.0  # feet to inches
	var volume_cubic_in: float = PI * radius_in * radius_in * length_in
	_hose_volume_gal = volume_cubic_in / 231.0
	_hose_water_remaining_gal = _hose_volume_gal
	_water_to_fv_gal = 0.0
	_water_to_drain_gal = 0.0
	_push_out_complete = false
	_flow_to_drain = false

	# Calculate total wort to transfer (BBL → gallons: 1 BBL = 31 gal)
	_total_wort_to_transfer_gal = _boil_volume_bbl * 31.0
	_total_wort_transferred_gal = 0.0

	# ── Calculate KO duration from volume ──
	# Real world: a 5 BBL batch at 5 gpm takes ~31 minutes.
	# We compress this to 15–30 seconds of gameplay.
	# Formula: game_duration = (volume_gal / max_gpm) × compression_factor
	# At max pump (5 gpm), 5 BBL (155 gal): 155/5 = 31 min → ~15 sec
	# At half pump (2.5 gpm), same batch: 155/2.5 = 62 min → ~30 sec
	# compression_factor ≈ 15 / 31 ≈ 0.484
	# But duration updates dynamically based on current pump speed.

	# Reset state
	_phase = Phase.READY
	_pump_speed = 0.0
	_cold_valve = 0.0
	_glycol_valve = 0.0
	_elapsed_sec = 0.0
	_sample_count = 0
	_temp_error_sum = 0.0
	_stall_seconds = 0.0
	_current_wort_out_temp = WORT_IN_TEMP_F
	_current_wort_flow = 0.0
	_filling_started = false
	_temp_sample_sum = 0.0
	_temp_sample_count = 0
	_yeast_pitched = false
	_yeast_pitching = false
	_yeast_pitch_progress = 0.0
	_pitch_temp_actual = -1.0

	# Locate the physical wort pump so deadheading can damage it.
	_pump_part = _find_wort_pump()
	_deadheading = false
	_deadhead_time = 0.0
	_shake_time = 0.0
	offset = Vector2.ZERO

	# Reset cold water drift. Base comes from the seasonal ground-water temp.
	_cold_base_f = _ground_water_temp()
	_cold_temp_now = _cold_base_f
	_cold_drift_target = 0.0
	_cold_drift_current = 0.0
	_drift_timer = 0.0
	_sim.cold_water_temp_f = _cold_base_f
	_sim.pump = 0.0
	_sim.water = 0.0
	_sim.glycol = 0.0
	_sim.reset(WORT_IN_TEMP_F)
	if _hx_view:
		_hx_view.setup(_sim, _target_temp_f)
	if _pathway_mode or world_mode:
		_overlay = KoPathwayOverlay.new()
		_overlay.name = "KoPathwayOverlay"
		add_child(_overlay)
		_overlay.setup(_pathway_parts, _vis, _drain_part, _wort_srm)
	if _cold_temp_hint:
		_cold_temp_hint.text = "Cold water: %.0f°F" % _cold_base_f
	if _cold_desc_label:
		_cold_desc_label.text = "%.0f°F | %.1f gpm" % [_cold_base_f, COLD_VALVE_MAX_GPM]

	# Yeast keg starting volume
	if _yeast_keg and _yeast_keg.stored_batch:
		# Use the keg capacity as reference (5 gal standard)
		_yeast_keg_start_volume = _yeast_keg.capacity_gallons
	else:
		_yeast_keg_start_volume = 5.0

	# Reset controls
	_pump_wheel.reset()
	_cold_wheel.reset()
	_glycol_handle.reset()

	# Update UI
	_recipe_label.text = "Recipe: %s" % _recipe_name if _recipe_name != "" else "Recipe: —"
	_style_label.text = "Style: %s" % _style_name
	_yeast_label.text = "Yeast: %s" % _yeast_name
	_target_temp_label.text = "Pitch Temp: %.0f°F" % _target_temp_f
	_min_flow_label.text = "Min Flow: %.1f gal/min" % MIN_WORT_FLOW_GPM

	_transfer_bar.max_value = _total_wort_to_transfer_gal
	_transfer_bar.value = 0.0
	_transfer_label.text = "0 / %.0f gal" % _total_wort_to_transfer_gal

	_temp_gauge_bar.min_value = _target_temp_f - 40.0
	_temp_gauge_bar.max_value = WORT_IN_TEMP_F + 10.0
	_temp_gauge_bar.value = WORT_IN_TEMP_F
	_temp_readout.text = "—°F"

	_flow_gauge_bar.min_value = 0.0
	_flow_gauge_bar.max_value = PUMP_MAX_GPM + 0.5
	_flow_gauge_bar.value = 0.0
	_flow_readout.text = "— gal/min"

	_pump_pct_label.text = "0%"
	_cold_pct_label.text = "0%"
	_glycol_pct_label.text = "0%"
	_pump_turns_label.text = "0.0 / %.0f turns" % PUMP_TOTAL_TURNS
	_cold_turns_label.text = "0.0 / %.0f turns" % COLD_WHEEL_TOTAL_TURNS
	_glycol_angle_label.text = "0° / 90°"

	_cold_temp_hint.text = "Cold water: %.0f°F" % _cold_base_f

	# Sight glass starts clear (water)
	_sight_glass_rect.color = Color(0.7, 0.85, 0.95, 0.6)  # clear water
	_sight_glass_label.text = "Water"

	# Pathway pipeline diagram
	if _pathway_mode:
		_pathway_section.visible = true
		# Flow direction is determined by VisualValveManager valve states
		_flow_to_drain = false
		_flow_to_fv = false
	else:
		if _pathway_section != null:
			_pathway_section.visible = false
		_flow_to_drain = false
		_flow_to_fv = true  # No pathway = everything goes straight to FV

	# Yeast section
	_update_yeast_ui_visibility()

	_phase_timer_label.text = ""
	_phase_timer_label.visible = false
	_accuracy_label.visible = false
	_start_button.visible = true
	_start_button.text = "Start Knockout"

	_transfer_bar.visible = false
	_transfer_label.visible = false
	_instruction_label.text = "Set your pump and valves, then press Start.\nHose: %.0f ft (%.2f gal water to push out)" % [_hose_length_ft, _hose_volume_gal]

	# Which fermentor(s) this pathway can fill — from the hose + parts on the FVs.
	_bk_vessel = config.get("bk_vessel", null)
	_fv_links = KoTargets.fv_links(_bk_vessel, _pathway_parts, get_tree())
	if _overlay:
		_overlay.bk_vessel = _bk_vessel   # so hoses off the kettle get tinted too

	if world_mode:
		_instruction_label.text = "Open the kettle valve and set your path, then press Start.  Hose: %.0f ft (%.2f gal water to push out)" % [_hose_length_ft, _hose_volume_gal]
		# Pump / water / glycol set ahead on a tank's Valve Control screen
		for which in dial_preset:
			set_dial(which, float(dial_preset[which]))
		_set_closeup(true)
		# The KO is run from the tank's Valve Control page (valves + pump + HX
		# + temp + what's in the line on one screen) — not the floor view.
		_open_valve_view.call_deferred()
		_set_arrow_walk(false)
		_start_button.text = "Start Knockout  [Start / Enter]"
		_sel_select(0)
		# re-fit once the HUD has laid out (its height sets the free space)
		get_tree().create_timer(0.15).timeout.connect(func():
			if is_instance_valid(self) and _ko_cam_on:
				_ko_camera(true))
		return
	get_tree().paused = true


## Backward-compatible start() for callers using the old signature.
## Wraps old positional args into the config dictionary.
func start_legacy(yeast_name: String, style_name: String, recipe_name: String = "",
		override_temp: float = -1.0) -> void:
	start({
		"yeast_name": yeast_name,
		"style_name": style_name,
		"recipe_name": recipe_name,
		"override_temp": override_temp,
	})


# ─── Frame Update ────────────────────────────────────────────────────────────

# ── Keyboard valve control ────────────────────────────────────────────────
# Left/Right pick a valve (it blinks); Up/Down turn the selected valve. The
# mouse wheel / trackpad still turn whichever valve is hovered.
# ─── In-world knockout UI ────────────────────────────────────────────────────

## Swap the full-screen panel for a slim HUD strip (bottom) + the HX close-up
## (right). Existing labels/bars/buttons are REPARENTED, so every bit of the
## KO logic that updates them keeps working unchanged.
func _setup_world_ui() -> void:
	if _bg:
		_bg.visible = false
	if _panel:
		_panel.visible = false

	# ── HUD strip ──
	_hud = PanelContainer.new()
	_hud.name = "KoHud"
	# Bottom-left, beside the HX panel (docked right) — never under it.
	_hud.anchor_left = 0.0
	_hud.anchor_right = 1.0
	_hud.anchor_top = 1.0
	_hud.anchor_bottom = 1.0
	_hud.offset_left = 10
	_hud.offset_right = -(CLOSEUP_W + 18)
	# Sits above the game's own bottom bar (clock + Save / Go to Bed).
	# (sized to its content, growing UP from the bottom edge)
	_hud.offset_top = -66
	_hud.offset_bottom = -66
	_hud.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hud.add_theme_stylebox_override("panel", _panel_style())
	add_child(_hud)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	_hud.add_child(v)

	var row1 := HBoxContainer.new()
	v.add_child(row1)
	_target_label = Label.new()
	_target_label.text = "KNOCKOUT"
	_target_label.add_theme_font_size_override("font_size", 15)
	_target_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(_target_label)
	_phase_timer_label.reparent(row1)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 14)
	v.add_child(row2)
	_temp_readout.reparent(row2)
	_temp_status.reparent(row2)
	_flow_readout.reparent(row2)
	_sight_glass_rect.custom_minimum_size = Vector2(70, 16)
	_sight_glass_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sight_glass_rect.reparent(row2)
	_sight_glass_label.reparent(row2)
	_transfer_bar.custom_minimum_size = Vector2(110, 12)
	_transfer_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_transfer_bar.reparent(row2)

	# Kept SHORT so the brewery (kettle → FV) stays in view above it.
	_incoming_label.reparent(v)
	_instruction_label.reparent(v)
	_instruction_label.add_theme_font_size_override("font_size", 12)
	var row3 := HBoxContainer.new()
	row3.alignment = BoxContainer.ALIGNMENT_CENTER
	row3.add_theme_constant_override("separation", 16)
	v.add_child(row3)
	_transfer_label.reparent(row3)
	_transfer_label.add_theme_font_size_override("font_size", 12)
	_accuracy_label.reparent(row3)
	_accuracy_label.add_theme_font_size_override("font_size", 12)
	# What the D-pad / arrow keys are working right now.
	_sel_label = Label.new()
	_sel_label.add_theme_font_size_override("font_size", 13)
	_sel_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.35))
	_sel_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_label.clip_text = true

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	v.add_child(btns)
	btns.add_child(_sel_label)
	_start_button.custom_minimum_size = Vector2(120, 28)
	_start_button.reparent(btns)
	var hx_btn := Button.new()
	hx_btn.text = "HX panel"
	hx_btn.pressed.connect(toggle_closeup)
	btns.add_child(hx_btn)
	_close_button.reparent(btns)

	# ── HX close-up: ribbon diagram + pump / water / glycol + yeast ──
	_closeup = PanelContainer.new()
	_closeup.name = "KoHxCloseup"
	# Docked right, below the brew-day step bar, above the bottom bar.
	_closeup.anchor_left = 1.0
	_closeup.anchor_right = 1.0
	_closeup.anchor_top = 0.0
	_closeup.anchor_bottom = 0.0
	_closeup.offset_left = -(CLOSEUP_W + 8)
	_closeup.offset_right = -8
	_closeup.offset_top = 78
	_closeup.offset_bottom = 78
	_closeup.add_theme_stylebox_override("panel", _panel_style())
	add_child(_closeup)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 4)
	_closeup.add_child(cv)
	var head := HBoxContainer.new()
	cv.add_child(head)
	var t := Label.new()
	t.text = "Heat Exchanger"
	t.add_theme_font_size_override("font_size", 16)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := Button.new()
	x.text = "Close  [Esc]"
	x.pressed.connect(func(): _set_closeup(false))
	head.add_child(x)
	_hx_view.custom_minimum_size = Vector2(CLOSEUP_W - 30, 150)
	_hx_view.reparent(cv)
	_controls_col.reparent(cv)
	_yeast_section.reparent(cv)
	# Open from the start: the pump starts at 0%, so the player needs it now.
	_closeup.visible = true
	_ko_camera(true)
	# The world ring that shows which valve the D-pad has picked.
	_sel_ring = KoSelectRing.new()
	_sel_ring.name = "KoSelectRing"
	var scn := get_tree().current_scene
	if scn:
		scn.add_child(_sel_ring)
	_sel_select(0)


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.06, 0.05, 0.97)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	sb.border_color = Color(0.45, 0.38, 0.25, 0.8)
	sb.set_border_width_all(1)
	return sb


func _set_closeup(on: bool) -> void:
	if _closeup:
		_closeup.visible = on
	if _hud:
		_hud.offset_right = -(CLOSEUP_W + 18) if on else -10
	_ko_camera(true)


## KO running → camera zoomed to fit the work (kettle, path, FVs) in the screen
## space the panels leave free. `running` false (KO over) → player's view back.
func _ko_camera(running: bool) -> void:
	if not is_inside_tree():
		return
	var scn = get_tree().current_scene
	if scn == null or not scn.has_method("set_ko_view"):
		return
	if not running:
		_ko_cam_on = false
		scn.set_ko_view(false)
		return
	_ko_cam_on = true
	var r: Rect2 = _ko_focus_rect()
	var free: Rect2 = _ko_free_rect()
	var z: float = 1.9
	if r.size.x > 1.0 and r.size.y > 1.0:
		# capped lower now the view follows the player, so the path stays around you
		z = clampf(minf(free.size.x / r.size.x, free.size.y / r.size.y), 1.2, 1.7)
	scn.set_ko_view(true, z)


var _ko_cam_on: bool = false

## World rect around everything the KO touches: kettle, path parts, FV(s).
func _ko_focus_rect() -> Rect2:
	var pts: Array = []
	var kv = _ko_vessel_valve()
	if kv != null and is_instance_valid(kv):
		pts.append(kv.global_position)
	if _bk_vessel != null and is_instance_valid(_bk_vessel):
		pts.append((_bk_vessel as Node2D).global_position)
	for p in _pathway_parts:
		if p != null and is_instance_valid(p):
			pts.append((p as Node2D).global_position)
	for l in _fv_links:
		var f = l.get("fmt")
		if f != null and is_instance_valid(f):
			pts.append((f as Node2D).global_position)
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	# kettle outlet + valves + FV name labels; the kettle top can go off-screen
	return r.grow_individual(60, 30, 60, 55)


## Screen rect the KO panels leave open (between the step bar, HX panel, HUD).
func _ko_free_rect() -> Rect2:
	var vs: Vector2 = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280, 720)
	var right: float = vs.x - (float(CLOSEUP_W + 16) if is_closeup_open() else 0.0)
	var bottom: float = vs.y - 66.0 - (_hud.size.y if _hud else 130.0)
	return Rect2(0, 74, right, maxf(bottom - 74, 100))


## Every frame: steer the camera so the work sits in the middle of the free
## space, wherever the player walks.
func _ko_cam_frame(delta: float) -> void:
	if not _ko_cam_on:
		return
	var cam: Camera2D = get_viewport().get_camera_2d()
	if cam == null:
		return
	# The camera FOLLOWS the player as usual (user 11-30: holding the view on the
	# kettle→FV work made the brewery slide back the way you walked — walking felt
	# inverted). The offset only shifts the player into the middle of the space
	# the HUD / HX panels leave free; it never depends on where the player is.
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var free: Rect2 = _ko_free_rect()
	var z: float = maxf(cam.zoom.x, 0.1)
	var want: Vector2 = (vs * 0.5 - free.get_center()) / z
	cam.offset = cam.offset.lerp(want, minf(1.0, delta * 5.0))


## Open / close the HX close-up (the Heat Exchanger fixture calls this).
func toggle_closeup() -> void:
	if _closeup:
		_set_closeup(not _closeup.visible)


func is_closeup_open() -> bool:
	return _closeup != null and _closeup.visible


## Which fermentor(s) the open path is filling right now (valve states live).
func _update_targets() -> void:
	active_fvs.clear()
	var vessel_open: bool = bk_valve_open()
	for l in _fv_links:
		var f = l.get("fmt")
		if f == null or not is_instance_valid(f):
			continue
		var part = l.get("part")
		var reached: bool = false
		if part == null:
			reached = vessel_open
		elif not _ko_res.is_empty() and is_instance_valid(part):
			reached = vessel_open and (_ko_res["passes"] as Dictionary).has(part.get_instance_id())
		elif _vis != null and is_instance_valid(part):
			reached = vessel_open and _vis.does_flow_pass(part)
		# The fermentor's own inlet valve (where the hose lands) must be open too.
		var fv_valve = l.get("valve")
		if fv_valve != null and is_instance_valid(fv_valve) and not bool(fv_valve.is_open):
			reached = false
		if reached and f not in active_fvs:
			active_fvs.append(f)
	if active_fvs.size() >= 1 and _phase != Phase.READY:
		_last_target_fv = active_fvs[0] if _last_target_fv == null or _last_target_fv not in active_fvs else _last_target_fv
	if _target_label == null:
		return
	var col := Color(0.9, 0.85, 0.7)
	var txt: String
	if _fv_links.is_empty():
		txt = "KNOCKOUT — no fermentor hooked up. Run a hose from the pathway to an FV."
		col = Color(1.0, 0.5, 0.35)
	elif active_fvs.is_empty():
		txt = "KNOCKOUT — not filling a fermentor yet. Open the valve to your FV."
		col = Color(1.0, 0.75, 0.3)
		if _flow_to_drain:
			txt = "KNOCKOUT — flowing to the DRAIN"
			col = Color(0.5, 0.8, 1.0)
	elif active_fvs.size() == 1:
		var f = active_fvs[0]
		txt = "KNOCKOUT → FV #%d" % int(f.get("tank_id"))
		col = Color(0.5, 1.0, 0.55)
		if f.get("state") != FermentorTank.FermentorState.EMPTY or not bool(f.get("is_clean")):
			txt += "  — that tank isn't empty and clean!"
			col = Color(1.0, 0.45, 0.35)
	else:
		var names: Array = []
		for f in active_fvs:
			names.append("FV #%d" % int(f.get("tank_id")))
		txt = "SPLIT FLOW → %s — beer is being lost! Close all but one." % " + ".join(names)
		col = Color(1.0, 0.45, 0.35)
	if _lost_gal > 0.05:
		txt += "   (lost %.1f gal)" % _lost_gal
	_target_label.text = txt
	_target_label.add_theme_color_override("font_color", col)


## How far through the transfer we are (0 → 1). KO time is compressed, so this
## follows the phases (priming ≈ first 8%, scoring the rest) — it only moves
## while wort is actually flowing (a stall freezes the phase clock).
func ko_progress() -> float:
	match _phase:
		Phase.PRIMING:
			return 0.08 * clampf(_elapsed_sec / PRIMING_SEC, 0.0, 1.0)
		Phase.SCORING:
			return 0.08 + 0.92 * clampf(_elapsed_sec / maxf(_scoring_duration, 0.1), 0.0, 1.0)
		Phase.COMPLETE:
			return 1.0
	return 0.0


## Wort left in the kettle / whirlpool.
func kettle_gal() -> float:
	return _total_wort_to_transfer_gal * (1.0 - _ko_prog)


## Gallons a given fermentor has received so far this knockout.
func fv_gallons(fv) -> float:
	return float(_fv_gal.get(fv.get_instance_id(), 0.0)) if fv != null else 0.0


## Move this frame's wort out of the kettle into whichever FV(s) the open path
## feeds. With more than one outlet open it splits evenly (drain / extra FV /
## open stub shares are the lost wort).
func _update_levels() -> void:
	var p: float = ko_progress()
	var dp: float = p - _ko_prog
	if dp <= 0.0:
		return
	_ko_prog = p
	var gal: float = dp * _total_wort_to_transfer_gal
	var outlets: int = active_fvs.size() + (1 if _flow_to_drain else 0)
	if not _ko_res.is_empty():
		outlets = maxi(outlets, int(_ko_res["active_exits"]))
	if outlets <= 0 or active_fvs.is_empty():
		return
	for f in active_fvs:
		if is_instance_valid(f):
			var id: int = f.get_instance_id()
			_fv_gal[id] = float(_fv_gal.get(id, 0.0)) + gal / float(outlets)


## The kettle / whirlpool outlet valve node (TankValve), if any.
func _ko_vessel_valve():
	if _vessel_valve_node != null and is_instance_valid(_vessel_valve_node):
		return _vessel_valve_node
	if _bk_vessel != null and is_instance_valid(_bk_vessel):
		var ov = _bk_vessel.get_node_or_null("OutputValve")
		if ov is TankValve:
			return ov
	return null

## The kettle / whirlpool outlet valve (where the KO hose starts) — open?
func bk_valve_open() -> bool:
	if _vis != null and _vis.get("_vessel_valve") != null:
		return _vis.is_vessel_valve_open()
	if _bk_vessel != null and is_instance_valid(_bk_vessel):
		var ov = _bk_vessel.get_node_or_null("OutputValve")
		if ov is TankValve:
			return ov.is_open
	return true

## Wort (not push-out water) going anywhere but the one target tank is lost:
## down the drain, or into a second fermentor (split flow).
func _account_losses(gal: float) -> void:
	if gal <= 0.0:
		return
	var outlets: int = active_fvs.size() + (1 if _flow_to_drain else 0)
	if not _ko_res.is_empty():
		# Every exit the network has right now: FVs, drain, open pipe stubs.
		outlets = maxi(outlets, int(_ko_res["active_exits"]))
	if outlets <= 0:
		return
	if active_fvs.is_empty():
		_lost_gal += gal                       # all to drain / open stubs
	else:
		_lost_gal += gal * float(outlets - 1) / float(outlets)

## Hide the KO panel to look at the real pipes (the sim keeps running).
func _set_brewery_view(on: bool) -> void:
	_brewery_view = on
	if _bg:
		_bg.visible = not on
	if _panel:
		_panel.visible = not on
	if _back_button:
		_back_button.visible = on

func _unhandled_input(event: InputEvent) -> void:
	if _aldc_pour_open:
		return
	if world_mode:
		return   # keys + pad are taken in _input (world mode)
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_V:
		_set_brewery_view(not _brewery_view)
		get_viewport().set_input_as_handled()
		return
	if _kb_dials.is_empty() or _brewery_view:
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
			_kb_turn(1)   # echo allowed → hold to keep turning
			get_viewport().set_input_as_handled()
		KEY_DOWN, KEY_S:
			_kb_turn(-1)
			get_viewport().set_input_as_handled()

## Controller, in-world KO: the D-pad works the pumps AND the real valves —
## ◀ ▶ picks (Pump → Cold water → Glycol → kettle outlet → path valves → FV
## valve), ▲ ▼ turns the dial / opens or shuts the valve. Taken in _input so
## nothing else (camera zoom, menu focus) sees these presses.
## Keyboard (user 11-30: no mouse): the ARROW keys do the same as the D-pad —
## they stop walking the player for the whole KO (WASD still walks) — and
## Enter / pad Start presses Start Knockout. Completion auto-closes after the score.
func _input(event: InputEvent) -> void:
	if not world_mode or _aldc_pour_open:
		return
	if _is_start_press(event):
		if _phase == Phase.READY and _start_button != null and _start_button.visible:
			_on_start_pressed()
		elif _phase == Phase.COMPLETE:
			_on_close()
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if _phase == Phase.COMPLETE:
		return
	if event is InputEventKey and event.pressed:
		var wk := event as InputEventKey
		match wk.keycode:
			KEY_ESCAPE:
				if is_closeup_open():
					_set_closeup(false)
					get_viewport().set_input_as_handled()
			KEY_LEFT, KEY_RIGHT:
				if not wk.echo:
					_sel_step(-1 if wk.keycode == KEY_LEFT else 1)
				get_viewport().set_input_as_handled()
			KEY_UP, KEY_DOWN:
				# hold to keep turning a dial; a valve / button goes once per press
				if not wk.echo:
					_sel_turn(1 if wk.keycode == KEY_UP else -1)
				elif _sel_kind() == "dial":
					_sel_turn(1 if wk.keycode == KEY_UP else -1, 1)   # key repeat fine-tunes
				get_viewport().set_input_as_handled()
		return
	if not (event is InputEventJoypadButton):
		return
	# (12-11) user: "right stick moves the mouse arrow, but clicking on valves
	# does nothing". With the right-stick pointer out (PadUI cursor mode), A is
	# the mouse button — let it through so PadUI clicks the valve under it.
	var jb := event as InputEventJoypadButton
	if jb.button_index == JOY_BUTTON_A:
		var pad = get_node_or_null("/root/PadUI")
		if pad != null and bool(pad.get("_cursor_mode")):
			return
	if not event.pressed:
		return
	match jb.button_index:
		JOY_BUTTON_DPAD_LEFT:
			_sel_step(-1)
		JOY_BUTTON_DPAD_RIGHT:
			_sel_step(1)
		JOY_BUTTON_DPAD_UP:
			_sel_turn(1)
			_dpad_hold = 0.0
			_dpad_rep = 0.0
		JOY_BUTTON_DPAD_DOWN:
			_sel_turn(-1)
			_dpad_hold = 0.0
			_dpad_rep = 0.0
		JOY_BUTTON_A:
			# Valve view: A opens / shuts the valve the D-pad picked (it used to
			# fall through to whatever button had focus — "Open All").
			if _valve_view == null or not is_instance_valid(_valve_view):
				return
			if _sel_kind() == "valve":
				var n = picked_node()
				if n != null and is_instance_valid(n):
					_sel_turn(-1 if bool(n.get("is_open")) else 1)
			elif _sel_kind() == "button":
				_sel_turn(1)
			# on a dial A does nothing (up / down turns it) — still eaten
		_:
			return
	get_viewport().set_input_as_handled()


## Every valve on the KO path, in flow order.
func _ko_valve_items() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var kv = _ko_vessel_valve()
	if kv != null and is_instance_valid(kv):
		out.append({"kind": "valve", "node": kv, "name": "Kettle outlet"})
		seen[kv.get_instance_id()] = true
	for p in _pathway_valve_parts:
		if p == null or not is_instance_valid(p) or not p.has_method("_toggle_valve") or str(p.get("part_key")) == "drain_hose":
			continue
		if seen.has(p.get_instance_id()):
			continue
		seen[p.get_instance_id()] = true
		var key: String = str(p.get("part_key"))
		var nm: String = "Drain" if "drain" in key else key.replace("_", " ").capitalize()
		out.append({"kind": "valve", "node": p, "name": nm})
	for l in _fv_links:
		var v = l.get("valve")
		var f = l.get("fmt")
		if v == null or not is_instance_valid(v) or seen.has(v.get_instance_id()):
			continue
		seen[v.get_instance_id()] = true
		var tid: int = int(f.get("tank_id")) if f != null and is_instance_valid(f) else 0
		out.append({"kind": "valve", "node": v, "name": "FV %d valve" % tid})
	return out


func _sel_rebuild() -> void:
	var cur = _sel_items[_sel_idx].get("node") if _sel_idx < _sel_items.size() else null
	_sel_items.clear()
	var names := ["PUMP", "COLD H2O", "GLYCOL"]
	for i in range(_kb_dials.size()):
		if is_instance_valid(_kb_dials[i]):
			_sel_items.append({"kind": "dial", "node": _kb_dials[i], "name": names[i] if i < names.size() else "Dial"})
	# The HX panel's buttons, so a pad / keyboard can press them too.
	for b in [_pitch_button, _aldc_button]:
		if b != null and is_instance_valid(b) and b.visible and b.is_visible_in_tree():
			_sel_items.append({"kind": "button", "node": b, "name": str(b.text).replace("  ★", "")})
	_sel_items.append_array(_ko_valve_items())
	_sel_idx = 0
	for i in range(_sel_items.size()):
		if _sel_items[i]["node"] == cur:
			_sel_idx = i


func _sel_kind() -> String:
	if _sel_idx < 0 or _sel_idx >= _sel_items.size():
		return ""
	return str(_sel_items[_sel_idx]["kind"])


func _sel_select(idx: int) -> void:
	_sel_rebuild()
	if _sel_items.is_empty():
		return
	_sel_idx = wrapi(idx, 0, _sel_items.size())
	var it: Dictionary = _sel_items[_sel_idx]
	for i in range(_kb_dials.size()):
		var d = _kb_dials[i]
		if is_instance_valid(d):
			d.set_selected(it["kind"] == "dial" and d == it["node"])
			if d == it["node"]:
				_kb_sel = i
	if _sel_ring != null and is_instance_valid(_sel_ring):
		_sel_ring.target = it["node"] if it["kind"] == "valve" else null
		_sel_ring.label = str(it["name"])
	# A valve off-screen behind the panel? open the panel only for dials / buttons.
	if it["kind"] != "valve" and not is_closeup_open():
		_set_closeup(true)
	_sel_update_label()


func _sel_step(d: int) -> void:
	_sel_rebuild()
	_sel_select(_sel_idx + d)


## One D-pad tap / arrow press turns a WHEEL this many notches (a mouse-wheel
## notch is only 1% — user 11-30: pad taps looked like they did nothing).
const PAD_TAP_NOTCHES := 5

func _sel_turn(dir: int, notches: int = PAD_TAP_NOTCHES) -> void:
	if _sel_idx < 0 or _sel_idx >= _sel_items.size():
		return
	var it: Dictionary = _sel_items[_sel_idx]
	var n = it["node"]
	if n == null or not is_instance_valid(n):
		_sel_select(_sel_idx)
		return
	if it["kind"] == "dial":
		# the glycol ball valve's notch is already coarse (6°) — one per press
		for i in range(notches if n is ValveWheel else 1):
			n.nudge(dir)
	elif it["kind"] == "button":
		if dir > 0 and not bool(n.disabled):
			n.pressed.emit()
	else:
		var want_open: bool = dir > 0
		if bool(n.get("is_open")) != want_open:
			if n.has_method("toggle_open"):
				n.toggle_open()
			elif n.has_method("_toggle_valve"):
				n._toggle_valve()
	_sel_update_label()


func _sel_update_label() -> void:
	if _sel_label == null or _sel_idx >= _sel_items.size() or _phase == Phase.COMPLETE:
		return
	var it: Dictionary = _sel_items[_sel_idx]
	var state: String = ""
	if it["kind"] == "valve" and is_instance_valid(it["node"]):
		state = "  — OPEN (Down shuts)" if bool(it["node"].get("is_open")) else "  — SHUT (Up opens)"
	elif it["kind"] == "dial":
		state = "  (Up / Down turns)"
	elif it["kind"] == "button" and is_instance_valid(it["node"]):
		state = "  (not yet)" if bool(it["node"].disabled) else "  (Up presses it)"
	var txt := "◀ ▶ picks:  %s%s" % [str(it["name"]), state]
	if _phase == Phase.READY:
		txt += "     ·  Start / Enter = Start Knockout"
	_sel_label.text = txt


## Pad Start (☰) or Enter / keypad Enter, pressed.
func _is_start_press(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_START
	if event is InputEventKey:
		var k := event as InputEventKey
		return k.pressed and not k.echo and (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER)
	return false


## During the in-world KO the arrow keys work the KO, so they stop walking the
## player (WASD still walks). Restored when the KO closes.
var _arrow_walk_saved: Array = []

func _set_arrow_walk(enabled: bool) -> void:
	if enabled:
		for pair in _arrow_walk_saved:
			if InputMap.has_action(pair[0]) and not InputMap.action_has_event(pair[0], pair[1]):
				InputMap.action_add_event(pair[0], pair[1])
		_arrow_walk_saved.clear()
		return
	var arrows := [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]
	for a in ["move_up", "move_down", "move_left", "move_right"]:
		if not InputMap.has_action(a):
			continue
		for ev in InputMap.action_get_events(a):
			if ev is InputEventKey and ((ev as InputEventKey).physical_keycode in arrows \
					or (ev as InputEventKey).keycode in arrows):
				InputMap.action_erase_event(a, ev)
				_arrow_walk_saved.append([a, ev])


## Holding D-pad Up / Down keeps turning a dial (no repeat for valves).
func _sel_hold(delta: float) -> void:
	var dir := 0
	for dev in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP):
			dir = 1
		elif Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_DOWN):
			dir = -1
	if dir == 0 or _sel_kind() != "dial":
		_dpad_hold = 0.0
		return
	_dpad_hold += delta
	if _dpad_hold < 0.3:
		return
	_dpad_rep += delta
	while _dpad_rep >= 0.05:
		_dpad_rep -= 0.05
		_sel_turn(dir, 2)        # held: ~40%/s on a wheel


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
	# Freeze the whole knockout sim while the ALDC pour sub-minigame is open.
	if _aldc_pour_open:
		return
	# Controller: left stick = pump wheel, right stick = cold wheel, LB/RB = glycol.
	if not world_mode:
		PadUI.drive_dials(_kb_dials, delta)
	if world_mode:
		_sel_hold(delta)
		_ko_cam_frame(delta)
		_sel_update_label()          # valve clicked / button enabled / phase moved on
		# Real valves get clicked in the brewery — re-solve the path every frame,
		# with each fermentor hose port as a destination gated by its inlet valve.
		if _vis != null and _pathway_mode:
			_vis._compute_flow()
			_ko_res = KoTargets.solve(_pathway_parts, _vis.get("_root_part"),
				int(_vis.get("_root_entry_port")), _ko_vessel_valve(), _fv_links)
		_update_targets()

	# Flash the ALDC button when the recipe calls for it but it isn't dosed yet.
	if _calls_for_aldc and not _aldc_dosed and _aldc_button != null and _aldc_button.visible \
			and not _aldc_button.disabled:
		_aldc_flash_time += delta
		var pulse: float = 0.5 + 0.5 * sin(_aldc_flash_time * 6.0)
		_aldc_button.modulate = Color(1.0, 1.0, 1.0).lerp(Color(0.5, 1.0, 0.4), pulse)
	elif _aldc_button != null:
		_aldc_button.modulate = Color(1, 1, 1)

	# ── Update cold water temperature drift ──
	if _phase == Phase.PUSH_OUT or _phase == Phase.PRIMING or _phase == Phase.SCORING:
		_drift_timer -= delta
		if _drift_timer <= 0.0:
			_drift_timer = randf_range(2.0, 4.0)
			_cold_drift_target = randf_range(-COLD_DRIFT_MAX_F, COLD_DRIFT_MAX_F)

		_cold_drift_current = lerp(_cold_drift_current, _cold_drift_target, DRIFT_SPEED * delta)
		_cold_temp_now = _cold_base_f + _cold_drift_current
		_cold_temp_hint.text = "Cold water: %.1f°F" % _cold_temp_now

	# ── Always compute valve readings so gauges are live ──
	var wort_flow = _pump_speed * PUMP_MAX_GPM
	var cold_flow = _cold_valve * COLD_VALVE_MAX_GPM
	var glycol_flow = _glycol_valve * GLYCOL_VALVE_MAX_GPM
	_current_wort_flow = wort_flow

	# ── Two-stage heat exchanger with conveyor delay (KnockoutSim) ──
	# Water (stage 1) then glycol (stage 2) — they never mix. Wort only moves
	# through the plates while it has somewhere to go, so a deadhead or a
	# closed pathway freezes the conveyor (last frame's path state is fine).
	var ko_running: bool = _phase == Phase.PUSH_OUT or _phase == Phase.PRIMING or _phase == Phase.SCORING
	var wort_moving: bool = ko_running and (_flow_to_drain or _flow_to_fv)
	_sim.pump = _pump_speed if wort_moving else 0.0
	_sim.water = _cold_valve
	_sim.glycol = _glycol_valve
	_sim.cold_water_temp_f = _cold_temp_now
	_sim.step(delta)
	if wort_moving or _filling_started:
		_current_wort_out_temp = _sim.outlet_temp_f
	else:
		_current_wort_out_temp = WORT_IN_TEMP_F
	_update_incoming_banner(ko_running and wort_flow >= MIN_FLOW_GPM)
	if _overlay:
		_overlay.update_state(wort_moving, _sim.outlet_temp_f, _target_temp_f,
			_phase == Phase.PUSH_OUT and _hose_water_remaining_gal > 0.0, _deadheading, _ko_res)
	if _overlay and world_mode:
		var all_fvs: Array = []
		for l in _fv_links:
			if is_instance_valid(l.get("fmt")) and l["fmt"] not in all_fvs:
				all_fvs.append(l["fmt"])
		_update_levels()
		var prog: float = _ko_prog
		_overlay.set_fv_targets(all_fvs, active_fvs, prog)
		_overlay.set_levels(_bk_vessel, kettle_gal(), _total_wort_to_transfer_gal, all_fvs,
			active_fvs, _fv_gal, wort_moving)

	# Always update gauge visuals
	_update_gauges()

	# ── Yeast pitching progress ──
	if _yeast_pitching and not _yeast_pitched:
		_yeast_pitch_progress += delta / YEAST_PITCH_DURATION_SEC
		if _yeast_pitch_progress >= 1.0:
			_yeast_pitch_progress = 1.0
			_yeast_pitched = true
			_yeast_pitching = false
			_pitch_temp_actual = _current_wort_out_temp
			_pitch_button.text = "Pitched!"
			_pitch_button.disabled = true
			_yeast_status_label.text = "Yeast pitched at %.1f°F" % _pitch_temp_actual
			_yeast_status_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
		_update_yeast_keg_visual()

	# Only advance game during active phases
	if _phase != Phase.PUSH_OUT and _phase != Phase.PRIMING and _phase != Phase.SCORING:
		return

	# ── Update pathway flow direction from VisualValveManager ──
	# A path is "open" only when wort can actually LEAVE the pipeline somewhere
	# (drain, fermentor, keg, or an open stub). Vessel valve open but every
	# downstream valve shut = no exit = the pump dead-heads.
	if _pathway_mode and _vis != null:
		var vessel_open: bool = _vis.is_vessel_valve_open()
		var has_path: bool = _vis.has_open_flow_path()
		_flow_to_drain = _drain_part != null and _vis.does_flow_pass(_drain_part)
		_flow_to_fv = has_path and not _flow_to_drain
		# Update status label
		if _pathway_status_label != null:
			if not vessel_open:
				_pathway_status_label.text = "BK valve CLOSED — no flow"
				_pathway_status_label.add_theme_color_override("font_color", Color(0.9, 0.3, 0.3))
			elif not has_path:
				_pathway_status_label.text = "No flow path — open a valve!"
				_pathway_status_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.2))
			elif _flow_to_drain:
				_pathway_status_label.text = "Flow → DRAIN"
				_pathway_status_label.add_theme_color_override("font_color", Color(0.3, 0.8, 1.0))
			else:
				_pathway_status_label.text = "Flow → FERMENTOR"
				_pathway_status_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
	elif not _pathway_mode:
		_flow_to_fv = true  # No pathway = straight to FV
	# In the brewery the hose-end valves are real: a shut kettle outlet or a shut
	# fermentor inlet means the wort has nowhere to go.
	if world_mode and not _ko_res.is_empty():
		# Same solve as the pipes/hoses: FV hose ports are exits only while that
		# FV's inlet valve is open; any OTHER exit is the drain or an open stub.
		var exits: int = int(_ko_res["active_exits"])
		_flow_to_drain = _drain_part != null and is_instance_valid(_drain_part) \
			and (_ko_res["passes"] as Dictionary).has(_drain_part.get_instance_id())
		# Any other way out — an open valve with nothing on it, a second drain
		# hose — pours on the floor: it works like a drain (water pushed out
		# there is NOT watering down the beer; wort there is lost).
		var spill: bool = exits - active_fvs.size() - (1 if _flow_to_drain else 0) > 0
		_flow_to_drain = _flow_to_drain or spill
		_flow_to_fv = not active_fvs.is_empty()
	elif world_mode and not _fv_links.is_empty() and active_fvs.is_empty():
		_flow_to_fv = false
	if world_mode and not bk_valve_open():
		_flow_to_fv = false
		_flow_to_drain = false

	# ── Deadhead check — pump running with nowhere for the wort to go ──
	_update_deadhead(delta)

	# ── No open path → wort cannot move. Freeze the run until the player opens
	#    a pathway. The pump keeps taking damage (handled in _update_deadhead).
	var has_flow_path: bool = _flow_to_drain or _flow_to_fv
	if not has_flow_path:
		_transfer_label.text = "⛔ Transfer stalled — open a pathway"
		return

	_elapsed_sec += delta
	_filling_started = true

	# ── Calculate gallons transferred this frame ──
	var gal_this_frame: float = wort_flow * delta / 60.0  # gpm → gal/sec → gal/frame
	if world_mode and _phase != Phase.PUSH_OUT:
		_account_losses(gal_this_frame)

	# ══════════════════════════════════════════════════════════════════
	# PHASE: PUSH-OUT — water in the hose being pushed out by wort
	# ══════════════════════════════════════════════════════════════════
	if _phase == Phase.PUSH_OUT:
		# Need flow AND a path for water to go somewhere
		var has_any_flow_path: bool = _flow_to_drain or _flow_to_fv
		if wort_flow >= MIN_FLOW_GPM and _hose_water_remaining_gal > 0.0 and has_any_flow_path:
			# Game-speed push-out: drain hose in 3–5 sec based on pump speed
			var pump_factor = clampf(_pump_speed, 0.2, 1.0)
			var push_out_sec = lerp(PUSH_OUT_SLOW_SEC, PUSH_OUT_FAST_SEC, (pump_factor - 0.2) / 0.8)
			var drain_rate = _hose_volume_gal / push_out_sec  # gal/sec to finish in time
			var water_pushed = minf(drain_rate * delta, _hose_water_remaining_gal)
			_hose_water_remaining_gal -= water_pushed

			if _flow_to_drain:
				_water_to_drain_gal += water_pushed
			else:
				_water_to_fv_gal += water_pushed

			# Update sight glass color — blend from water to wort color
			var push_progress = 1.0 - (_hose_water_remaining_gal / _hose_volume_gal)
			_update_sight_glass_color(push_progress)

		# Check if push-out is complete
		if _hose_water_remaining_gal <= 0.001:
			_push_out_complete = true
			_hose_water_remaining_gal = 0.0
			_sight_glass_label.text = "Wort"
			_phase = Phase.PRIMING
			_elapsed_sec = 0.0
			_instruction_label.text = "Wort flowing! HX priming — dial in your temp. Scoring starts in %.0f sec." % PRIMING_SEC
			_phase_timer_label.visible = true

		# Update transfer display
		_transfer_label.text = "Pushing water: %.1f gal left in hose" % _hose_water_remaining_gal
		_transfer_bar.value = _total_wort_transferred_gal
		_phase_timer_label.text = "PUSH-OUT — clear the hose!"
		_phase_timer_label.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))

	# ══════════════════════════════════════════════════════════════════
	# PHASE: PRIMING — HX stabilizes
	# ══════════════════════════════════════════════════════════════════
	elif _phase == Phase.PRIMING:
		_total_wort_transferred_gal += gal_this_frame
		var remaining = PRIMING_SEC - _elapsed_sec
		_transfer_bar.value = _total_wort_transferred_gal
		_transfer_label.text = "HX Priming: %.0f sec  |  Scoring in %.0f sec" % [_elapsed_sec, maxf(remaining, 0)]
		if remaining > 0:
			_phase_timer_label.text = "HEAT EXCHANGER PRIMING — %.0f sec" % ceilf(remaining)
			_phase_timer_label.add_theme_color_override("font_color", Color(0.9, 0.75, 0.3))
		if _elapsed_sec >= PRIMING_SEC:
			_phase = Phase.SCORING
			_elapsed_sec = 0.0
			_sample_count = 0
			_temp_error_sum = 0.0
			_stall_seconds = 0.0
			_instruction_label.text = "SCORING — hold that pitch temp!"
			if _yeast_source_type == "keg" and not _yeast_pitched:
				_instruction_label.text += "\nPitch yeast when temp is right!"
			_phase_timer_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))

	# ══════════════════════════════════════════════════════════════════
	# PHASE: SCORING — temperature accuracy matters
	# ══════════════════════════════════════════════════════════════════
	elif _phase == Phase.SCORING:
		_total_wort_transferred_gal += gal_this_frame
		_transfer_bar.value = _total_wort_transferred_gal

		# ── Dynamic scoring duration based on pump speed ──
		# At max pump, scoring lasts ~10 sec (fast KO ≈ 16 sec total)
		# At min pump, scoring lasts ~25 sec (slow KO ≈ 33 sec total)
		var pump_factor = clampf(_pump_speed, 0.2, 1.0)
		var scoring_duration = lerp(25.0, 10.0, (pump_factor - 0.2) / 0.8)
		_scoring_duration = scoring_duration

		var remaining = scoring_duration - _elapsed_sec
		_phase_timer_label.text = "SCORING — %.0f sec" % ceilf(maxf(remaining, 0))
		_transfer_label.text = "Scoring: %.0f / %.0f sec | %.0f gal transferred" % [
			_elapsed_sec, scoring_duration, _total_wort_transferred_gal]

		# Sample for scoring
		if _current_wort_flow >= MIN_FLOW_GPM:
			_sample_count += 1
			_temp_error_sum += abs(_current_wort_out_temp - _target_temp_f)
			_temp_sample_sum += _current_wort_out_temp
			_temp_sample_count += 1

		# Track stall time
		if _current_wort_flow < MIN_WORT_FLOW_GPM:
			_stall_seconds += delta

		if _elapsed_sec >= scoring_duration:
			_complete_knockout()

## Amber "change on the way" while a different temperature is still travelling
## through the plates. Deliberately no countdown — the player reads the gauge.
func _update_incoming_banner(running: bool) -> void:
	if _incoming_label == null:
		return
	if running and _sim.change_incoming():
		_incoming_label.text = "Change on the way. Watch the outlet temp and let it settle before you tweak again."
		_incoming_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	elif running:
		_incoming_label.text = "Outlet steady."
		_incoming_label.add_theme_color_override("font_color", Color(0.6, 0.75, 0.6))
	else:
		_incoming_label.text = ""

# ─── Deadheading ─────────────────────────────────────────────────────────────

## Detect deadheading (pump running, no open pathway), shake the screen on the
## rising edge, accrue pump damage past the grace window, and flash a warning.
func _update_deadhead(delta: float) -> void:
	# Deadheading requires a built pathway that is currently closed off. With no
	# pathway at all, wort goes straight to the FV, so the pump cannot deadhead.
	var has_flow_path: bool = _flow_to_drain or _flow_to_fv
	var pump_on: bool = _pump_speed > DEADHEAD_PUMP_MIN
	var plumbed: bool = _pathway_mode or (world_mode and not _fv_links.is_empty())
	var now_deadheading: bool = plumbed and pump_on and not has_flow_path

	# Rising edge → kick off a short screen shake.
	if now_deadheading and not _deadheading:
		_shake_time = SHAKE_DURATION_SEC
	_deadheading = now_deadheading

	if now_deadheading:
		_deadhead_time += delta
		# Damage only after the grace window — brief fumbles are free.
		if _deadhead_time > DEADHEAD_GRACE_SEC:
			if _pump_part == null or not is_instance_valid(_pump_part):
				_pump_part = _find_wort_pump()
			if _pump_part != null:
				_pump_part.add_deadhead_damage(DEADHEAD_DAMAGE_PER_SEC * delta)
		_show_deadhead_warning()
	else:
		_deadhead_time = 0.0

	# Decay the screen shake (CanvasLayer offset jitter).
	if _shake_time > 0.0:
		_shake_time -= delta
		if _shake_time <= 0.0:
			_shake_time = 0.0
			offset = Vector2.ZERO
		else:
			var mag: float = SHAKE_MAGNITUDE_PX * (_shake_time / SHAKE_DURATION_SEC)
			offset = Vector2(randf_range(-mag, mag), randf_range(-mag, mag))


func _show_deadhead_warning() -> void:
	if _pathway_status_label == null:
		return
	var blink: bool = fmod(_elapsed_sec, 0.4) < 0.2
	_pathway_status_label.text = "⚠ Pump dead-heading — outlet is blocked or all valves are fully closed"
	_pathway_status_label.add_theme_color_override("font_color",
		Color(1.0, 0.25, 0.2) if blink else Color(1.0, 0.6, 0.2))


func _find_wort_pump() -> WortPump:
	for e in get_tree().get_nodes_in_group("damageable_equipment"):
		if e is WortPump:
			return e
	return null


# ─── Sight Glass Color ──────────────────────────────────────────────────────

func _update_sight_glass_color(push_progress: float) -> void:
	# push_progress: 0 = all water, 1 = all wort
	var water_color = Color(0.7, 0.85, 0.95, 0.6)
	var wort_color = _srm_to_color(_wort_srm)

	# Transition happens mostly in the 0.3 → 0.8 range (realistic mixing zone)
	var blend: float = 0.0
	if push_progress < 0.3:
		blend = 0.0
	elif push_progress < 0.8:
		blend = (push_progress - 0.3) / 0.5
	else:
		blend = 1.0

	_sight_glass_rect.color = water_color.lerp(wort_color, blend)

	if blend < 0.2:
		_sight_glass_label.text = "Water"
		_sight_glass_label.add_theme_color_override("font_color", Color(0.5, 0.7, 0.85))
	elif blend < 0.8:
		_sight_glass_label.text = "Turning..."
		_sight_glass_label.add_theme_color_override("font_color", Color(0.9, 0.8, 0.4))
	else:
		_sight_glass_label.text = "Wort"
		_sight_glass_label.add_theme_color_override("font_color", Color(0.85, 0.65, 0.3))


## SRM to Color conversion (matches recipe_creation.gd)
static func _srm_to_color(srm: float) -> Color:
	var s = clamp(srm, 1.0, 40.0)
	var r_val = 1.0; var g_val = 1.0; var b_val = 0.0
	if s <= 10.0: r_val = 1.0
	elif s <= 20.0: r_val = 1.0 - (s - 10.0) * 0.03
	elif s <= 30.0: r_val = 0.7 - (s - 20.0) * 0.04
	else: r_val = max(0.3 - (s - 30.0) * 0.025, 0.08)
	if s <= 6.0: g_val = 0.95 - (s - 1.0) * 0.04
	elif s <= 12.0: g_val = 0.75 - (s - 6.0) * 0.06
	elif s <= 20.0: g_val = 0.39 - (s - 12.0) * 0.03
	elif s <= 30.0: g_val = 0.15 - (s - 20.0) * 0.012
	else: g_val = max(0.03 - (s - 30.0) * 0.003, 0.02)
	if s <= 5.0: b_val = 0.15 - (s - 1.0) * 0.02
	else: b_val = max(0.07 - (s - 5.0) * 0.002, 0.01)
	return Color(clamp(r_val, 0.0, 1.0), clamp(g_val, 0.0, 1.0), clamp(b_val, 0.0, 1.0), 1.0)


# ─── Gauge Updates ───────────────────────────────────────────────────────────

func _update_gauges() -> void:
	# ── Wort Flow gauge ──
	_flow_gauge_bar.value = _current_wort_flow
	_flow_readout.text = "%.2f gal/min" % _current_wort_flow
	if _current_wort_flow < MIN_FLOW_GPM:
		_flow_status.text = "No flow!"
		_flow_status.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
		_flow_readout.add_theme_color_override("font_color", Color(0.6, 0.6, 0.5))
	elif _current_wort_flow < MIN_WORT_FLOW_GPM:
		_flow_status.text = "TOO SLOW — stalling!"
		_flow_status.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
		_flow_readout.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	else:
		_flow_status.text = "OK"
		_flow_status.add_theme_color_override("font_color", Color(0.5, 0.75, 0.5))
		_flow_readout.add_theme_color_override("font_color", Color(0.7, 0.7, 0.6))

	# Flow header
	_flow_header.text = "WORT FLOW (PUMP)"
	_flow_header.add_theme_color_override("font_color", Color(0.6, 0.6, 0.5))
	_flow_header.add_theme_font_size_override("font_size", 14)

	# Temperature header
	_temp_header.text = "▶ WORT OUTPUT TEMP ◀"
	_temp_header.add_theme_color_override("font_color", Color(1.0, 0.7, 0.3))
	_temp_header.add_theme_font_size_override("font_size", 16)

	# ── Temperature gauge ──
	if _current_wort_flow >= MIN_FLOW_GPM:
		_temp_gauge_bar.value = _current_wort_out_temp
		_temp_readout.text = "%.1f°F" % _current_wort_out_temp
		var temp_diff = abs(_current_wort_out_temp - _target_temp_f)
		if temp_diff <= TEMP_PERFECT_F:
			_temp_status.text = "PERFECT"
			_temp_status.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3))
			_temp_readout.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3))
		elif temp_diff <= TEMP_GOOD_F:
			_temp_status.text = "Good"
			_temp_status.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
			_temp_readout.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		else:
			# Red is reserved for path problems — off-target uses the temperature
			# colours (orange hot / blue cold), same as the tags in the brewery.
			var tc: Color = KnockoutSim.temp_color(_current_wort_out_temp, _target_temp_f)
			_temp_status.text = "Too hot!" if _current_wort_out_temp > _target_temp_f else "Too cold!"
			_temp_status.add_theme_color_override("font_color", tc)
			_temp_readout.add_theme_color_override("font_color", tc)
	else:
		_temp_gauge_bar.value = WORT_IN_TEMP_F
		_temp_readout.text = "—°F"
		_temp_status.text = "No flow"
		_temp_status.add_theme_color_override("font_color", Color(0.6, 0.6, 0.5))
		_temp_readout.add_theme_color_override("font_color", Color(0.6, 0.6, 0.5))

	# ── Control readouts ──
	_pump_pct_label.text = "%d%%" % int(_pump_speed * 100.0)
	_cold_pct_label.text = "%d%%" % int(_cold_valve * 100.0)
	_glycol_pct_label.text = "%d%%" % int(_glycol_valve * 100.0)
	_pump_turns_label.text = "%.1f / %.0f turns" % [_pump_wheel.current_turns, PUMP_TOTAL_TURNS]
	_cold_turns_label.text = "%.1f / %.0f turns" % [_cold_wheel.current_turns, COLD_WHEEL_TOTAL_TURNS]
	_glycol_angle_label.text = "%.0f° / 90°" % _glycol_handle.current_angle_deg


# ─── Yeast UI ───────────────────────────────────────────────────────────────

func _update_yeast_ui_visibility() -> void:
	if _yeast_source_type == "keg" and _yeast_keg != null:
		_yeast_section.visible = true
		_pitch_button.visible = true
		_pitch_button.disabled = (_phase == Phase.READY or _phase == Phase.PUSH_OUT)
		_pitch_button.text = "Pitch Yeast"
		_yeast_keg_bar.visible = true
		_yeast_keg_bar.max_value = _yeast_keg_start_volume
		_yeast_keg_bar.value = _yeast_keg_start_volume
		_yeast_keg_label.text = "Keg: %.1f / %.1f gal" % [_yeast_keg_start_volume, _yeast_keg_start_volume]
		_yeast_status_label.text = "Ready to pitch"
		_yeast_status_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.5))
	elif _packet_pitched:
		_yeast_section.visible = true
		_pitch_button.visible = false
		_yeast_keg_bar.visible = false
		_yeast_keg_label.text = ""
		_yeast_status_label.text = "Packet pitched (pre-KO)"
		_yeast_status_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
		_yeast_pitched = true
	else:
		_yeast_section.visible = true
		_yeast_status_label.text = "No yeast selected"
		_yeast_status_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))
		_pitch_button.visible = false
		_yeast_keg_bar.visible = false
		_yeast_keg_label.text = ""

func _update_yeast_keg_visual() -> void:
	if _yeast_keg == null:
		return
	var remaining = _yeast_keg_start_volume * (1.0 - _yeast_pitch_progress)
	_yeast_keg_bar.value = remaining
	_yeast_keg_label.text = "Keg: %.1f / %.1f gal" % [remaining, _yeast_keg_start_volume]

	if _yeast_pitching:
		_yeast_status_label.text = "Pitching... %.0f%%" % (_yeast_pitch_progress * 100.0)
		_yeast_status_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))


# ─── Completion ──────────────────────────────────────────────────────────────

func _complete_knockout() -> void:
	_phase = Phase.COMPLETE
	_deadheading = false
	# Normal wear: every knockout runs the wort pump (seal + gaskets, PumpState).
	if _pump_part == null or not is_instance_valid(_pump_part):
		_pump_part = _find_wort_pump()
	if _pump_part != null and _pump_part.has_method("add_use_wear"):
		_pump_part.add_use_wear(1.0)
	_shake_time = 0.0
	offset = Vector2.ZERO

	# Temperature accuracy is the main score
	var temp_accuracy = 0.0
	if _sample_count > 0:
		var avg_temp_err = _temp_error_sum / float(_sample_count)
		temp_accuracy = _calc_accuracy(avg_temp_err, TEMP_PERFECT_F, TEMP_GOOD_F, TEMP_MAX_PENALTY_F)

	# Stall penalty
	var stall_penalty = _stall_seconds * STALL_PENALTY_PER_SEC

	# Overall = temp accuracy minus stall penalty
	var overall = clampf(temp_accuracy - stall_penalty, 0.0, 1.0)

	# Calculate the actual average KO temperature achieved
	var actual_ko_temp = _target_temp_f
	if _temp_sample_count > 0:
		actual_ko_temp = _temp_sample_sum / float(_temp_sample_count)

	# ── Water dilution calculations ──
	# Total volume in FV = wort + water that went to FV
	var wort_volume_gal = _total_wort_to_transfer_gal
	var total_fv_volume_gal = wort_volume_gal + _water_to_fv_gal
	var dilution_ratio = wort_volume_gal / total_fv_volume_gal if total_fv_volume_gal > 0 else 1.0

	# Build result dictionary
	var result := {
		"temp_accuracy": temp_accuracy,
		"overall": overall,
		"actual_ko_temp": actual_ko_temp,
		"water_to_fv_gal": _water_to_fv_gal,
		"water_to_drain_gal": _water_to_drain_gal,
		"dilution_ratio": dilution_ratio,  # 1.0 = no dilution, <1.0 = diluted
		"hose_length_ft": _hose_length_ft,
		"hose_volume_gal": _hose_volume_gal,
		"yeast_pitched": _yeast_pitched,
		"pitch_temp_actual": _pitch_temp_actual,
		"yeast_source_type": _yeast_source_type,
		"total_wort_transferred_gal": _total_wort_transferred_gal,
		"stall_seconds": _stall_seconds,
		"aldc_dosed": _aldc_dosed,
		"aldc_accuracy": _aldc_accuracy,
		"aldc_oz": _aldc_oz,
		"aldc_called_for": _calls_for_aldc,
		# In-world KO: the tank the open path actually filled + wort lost to the
		# drain / a second FV (split flow).
		"target_fv": _last_target_fv if _last_target_fv != null and is_instance_valid(_last_target_fv) else null,
		"lost_gal": _lost_gal,
	}

	_instruction_label.text = "Knockout complete!"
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
		grade = "Poor knockout"
		col = Color(1.0, 0.4, 0.3)

	# Build results text
	var result_text = "%s\nTemp: %.0f%%   Overall: %.0f%%\nActual KO Temp: %.1f°F" % [
		grade, temp_accuracy * 100.0, overall * 100.0, actual_ko_temp
	]
	if _stall_seconds > 0.5:
		result_text += "\nStall penalty: -%.0f%% (flow too slow for %.1f sec)" % [
			stall_penalty * 100.0, _stall_seconds
		]
	if _water_to_fv_gal > 0.01:
		result_text += "\nWater in FV: %.2f gal (dilution: %.1f%%)" % [
			_water_to_fv_gal, (1.0 - dilution_ratio) * 100.0
		]
	if _water_to_drain_gal > 0.01:
		result_text += "\nWater to drain: %.2f gal (saved!)" % _water_to_drain_gal
	if _aldc_dosed:
		result_text += "\nDiacetyl-Gone: %.0f oz dosed (%.0f%% on target)" % [_aldc_oz, _aldc_accuracy * 100.0]
	elif _calls_for_aldc:
		result_text += "\nDiacetyl-Gone: NOT dosed (recipe called for it)"
	if not _yeast_pitched:
		result_text += "\nWARNING: Yeast not pitched!"
	elif _pitch_temp_actual > 0 and abs(_pitch_temp_actual - _target_temp_f) > 3.0:
		result_text += "\nYeast pitched at %.1f°F (target was %.0f°F)" % [_pitch_temp_actual, _target_temp_f]

	_accuracy_label.add_theme_color_override("font_color", col)
	_accuracy_label.text = result_text

	# KO is complete as soon as the transfer finishes — show the score and
	# close without a second Done click. The notice stays up briefly so the
	# player can read temp / overall, then the minigame frees itself.
	_close_button.text = "Knockout complete"
	_close_button.visible = false
	if world_mode and _sel_label != null:
		_sel_label.text = "Knockout complete"
	knockout_complete.emit(result)
	var gm_ko = get_node_or_null("/root/GameManager")
	if gm_ko and gm_ko.has_method("show_toast"):
		gm_ko.show_toast("Knockout complete — %s" % grade, 4.0)
	get_tree().create_timer(2.4).timeout.connect(func():
		if is_instance_valid(self) and _phase == Phase.COMPLETE:
			_on_close()
	)


# ─── Accuracy Calculation ────────────────────────────────────────────────────

static func _calc_accuracy(avg_error: float, perfect: float, good: float, max_pen: float) -> float:
	if avg_error <= perfect:
		return 1.0
	if avg_error <= good:
		return lerp(1.0, 0.7, (avg_error - perfect) / (good - perfect))
	if avg_error <= max_pen:
		return lerp(0.7, 0.0, (avg_error - good) / (max_pen - good))
	return 0.0

# ─── Public Getters ─────────────────────────────────────────────────────────

func get_actual_ko_temp() -> float:
	if _temp_sample_count > 0:
		return _temp_sample_sum / float(_temp_sample_count)
	return _target_temp_f

# ─── Button / Control Callbacks ──────────────────────────────────────────────

func _on_start_pressed() -> void:
	if _phase == Phase.READY:
		_phase = Phase.PUSH_OUT
		_elapsed_sec = 0.0
		_start_button.visible = false
		_phase_timer_label.visible = true
		_transfer_bar.visible = true
		_transfer_label.visible = true

		if _hose_volume_gal < 0.01:
			# Negligible hose — skip push-out
			_push_out_complete = true
			_phase = Phase.PRIMING
			_instruction_label.text = "Wort flowing! HX priming — dial in your valves!"
		else:
			_instruction_label.text = "Push water out of the hose! Watch the sight glass color."
			if _pathway_mode and _has_t_drain:
				_instruction_label.text += "\nUse the pipeline valves: drain first, then switch flow to FV."
			elif _has_t_drain:
				_instruction_label.text += "\nDivert to DRAIN until you see wort, then switch to FV."

		# Enable yeast pitch button during active phases
		if _yeast_source_type == "keg" and _yeast_keg != null:
			_pitch_button.disabled = false

func _on_close() -> void:
	if _phase != Phase.COMPLETE:
		knockout_cancelled.emit()
	if world_mode:
		queue_free()
		return
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()

# ─── Shared HX dials (also worked from a tank's Valve Control screen) ────────

## Dial settings made BEFORE a knockout (Valve Control screen): "pump" /
## "cold" in turns, "glycol" in degrees. A KO starts with these.
static var dial_preset: Dictionary = {}

## The in-world knockout running right now, or null.
static func running(tree: SceneTree) -> Node:
	var ko = tree.root.get_node_or_null("KnockoutMinigame")
	return ko if ko != null and not ko.is_queued_for_deletion() and ko.get("world_mode") else null

## Dial position: pump / cold in turns, glycol in degrees.
func dial_raw(which: String) -> float:
	match which:
		"pump":
			return _pump_wheel.current_turns
		"cold":
			return _cold_wheel.current_turns
		"glycol":
			return _glycol_handle.current_angle_deg
	return 0.0

## Set a dial (same units as dial_raw) exactly as if it had been turned.
func set_dial(which: String, raw: float) -> void:
	match which:
		"pump":
			_pump_wheel.current_turns = clampf(raw, 0.0, PUMP_TOTAL_TURNS)
			_pump_wheel.queue_redraw()
			_pump_wheel.turned.emit(_pump_wheel.get_open_pct())
		"cold":
			_cold_wheel.current_turns = clampf(raw, 0.0, COLD_WHEEL_TOTAL_TURNS)
			_cold_wheel.queue_redraw()
			_cold_wheel.turned.emit(_cold_wheel.get_open_pct())
		"glycol":
			_glycol_handle.current_angle_deg = clampf(raw, 0.0, 90.0)
			_glycol_handle.queue_redraw()
			_glycol_handle.turned.emit(_glycol_handle.get_open_pct())

## ─── KO run from the tank's Valve Control page ───────────────────────────────

var _valve_view: Node = null       # the popup layer while the KO is shown there

## Open the target tank's Valve Control as THE knockout screen. The floor HUD
## and HX close-up hide while it's up ("Floor view" brings them back).
func _open_valve_view() -> void:
	if not is_inside_tree() or _phase == Phase.COMPLETE:
		return
	var fv = null
	for l in _fv_links:
		var f = l.get("fmt")
		if f != null and is_instance_valid(f):
			fv = f
			break
	if fv == null:
		return          # no parts on a tank → the floor view it is
	for c in fv.get_children():
		if c.has_method("open_ko_valve_view"):
			_valve_view = c.open_ko_valve_view(self)
			break
	if _valve_view == null:
		return
	if _hud:
		_hud.visible = false
	if _closeup:
		_closeup.visible = false
	_ko_camera(false)

## The Valve Control page closed ("Floor view") — floor HUD + HX panel back.
func valve_view_closed() -> void:
	_valve_view = null
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if _hud:
		_hud.visible = true
	_set_closeup(true)

func is_complete() -> bool:
	return _phase == Phase.COMPLETE

func is_ready_to_start() -> bool:
	return _phase == Phase.READY

## Big status for the valve view: temp, target, phase words.
func ko_status() -> Dictionary:
	return {
		"phase": int(_phase),
		"flowing": _current_wort_flow >= MIN_FLOW_GPM and _phase != Phase.READY,
		"out_f": _current_wort_out_temp,
		"target_f": _target_temp_f,
		"flow_gpm": _current_wort_flow,
		"phase_text": _phase_timer_label.text if _phase_timer_label and _phase_timer_label.visible else "",
		"instruction": _instruction_label.text if _instruction_label else "",
		"accuracy": _accuracy_label.text if _accuracy_label and _accuracy_label.visible else "",
		"transfer": _transfer_label.text if _transfer_label and _transfer_label.visible else "",
		"to_drain": _flow_to_drain,
		"to_fv": _flow_to_fv,
		"target": _target_label.text if _target_label else "",
	}

## What's in the line right now: {state: ""/"Water"/"Turning..."/"Wort", color}
func line_liquid() -> Dictionary:
	if _phase == Phase.READY or _current_wort_flow < MIN_FLOW_GPM:
		return {"state": "", "color": Color(0, 0, 0, 0)}
	if _phase == Phase.PUSH_OUT:
		return {"state": _sight_glass_label.text, "color": _sight_glass_rect.color}
	return {"state": "Wort", "color": _srm_to_color(_wort_srm)}

## Tank levels for the valve view, 0..1: the kettle / whirlpool emptying and
## the KO tank filling (to ~85 % = a full batch, headspace on top).
func ko_levels(fv) -> Dictionary:
	var total: float = maxf(_total_wort_to_transfer_gal, 0.01)
	var k: float = clampf(kettle_gal() / total, 0.0, 1.0)
	if _phase == Phase.READY or _phase == Phase.PUSH_OUT:
		k = 1.0
	var f: float = 0.0
	if fv != null and is_instance_valid(fv):
		f = clampf(fv_gallons(fv) / total, 0.0, 1.0) * 0.85
	return {"kettle": k, "fv": f}

## What the D-pad / arrow picker has picked (dial or valve node).
func picked_node() -> Node:
	if _sel_idx >= 0 and _sel_idx < _sel_items.size():
		return _sel_items[_sel_idx].get("node")
	return null

func press_start() -> void:
	_on_start_pressed()

func press_close() -> void:
	_on_close()


## The knockout's status across the top of the Valve Control page: BIG temp
## (orange too hot / green on target / blue too cold), what's in the line
## (water → wort, with what to do about it), phase + instructions, buttons.
## A real-looking sight glass: steel ends + tri-clamp rings, glass tube with
## cage rods, filled with what's in the line (clear water → wort colour);
## bubbles drift through while it flows. Empty glass when nothing flows.
class SightGlassView extends Control:
	var liquid: Color = Color(0, 0, 0, 0)
	var flowing: bool = false
	## where the player can see the line: "glass" (sight glass), "drain"
	## (drain hose outlet), "open_end" (an open valve with nothing on it) or
	## "none" (no way to see it — only the temperature to go by).
	var mode: String = "glass"
	var _t: float = 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(170, 50)

	func _process(delta: float) -> void:
		_t += delta
		if flowing:
			queue_redraw()

	func _draw() -> void:
		match mode:
			"drain":
				_draw_outlet(true)
				return
			"open_end":
				_draw_outlet(false)
				return
			"none":
				var gc := Color(0.3, 0.3, 0.3)
				draw_rect(Rect2(22, size.y * 0.2, size.x - 44, size.y * 0.6), Color(0.13, 0.13, 0.13))
				draw_rect(Rect2(22, size.y * 0.2, size.x - 44, size.y * 0.6), gc, false, 1.5)
				draw_string(ThemeDB.fallback_font, Vector2(0, size.y * 0.5 + 8), "?",
					HORIZONTAL_ALIGNMENT_CENTER, size.x, 26, Color(0.55, 0.55, 0.55))
				return
		_draw_glass()

	## Drain hose (true) or open valve end (false) with what pours out of it.
	func _draw_outlet(hose: bool) -> void:
		var ink := Color(0.08, 0.08, 0.09)
		var steel := Color(0.76, 0.78, 0.81)
		var h: float = size.y
		var out_pt: Vector2
		if hose:
			# black hose dropping in from the left, nozzle over a floor drain
			var pts := PackedVector2Array([Vector2(0, h * 0.25), Vector2(size.x * 0.35, h * 0.25),
				Vector2(size.x * 0.5, h * 0.35), Vector2(size.x * 0.5, h * 0.45)])
			draw_polyline(pts, ink, 9.0, true)
			draw_polyline(pts, Color(0.2, 0.2, 0.22), 6.0, true)
			out_pt = Vector2(size.x * 0.5, h * 0.48)
		else:
			# pipe from the left, valve body + green handle (open), open end
			draw_rect(Rect2(0, h * 0.2, size.x * 0.52, h * 0.18), steel)
			draw_rect(Rect2(0, h * 0.2, size.x * 0.52, h * 0.18), ink, false, 1.2)
			draw_rect(Rect2(size.x * 0.22, h * 0.1, 16, h * 0.38), steel.darkened(0.1))
			draw_rect(Rect2(size.x * 0.22, h * 0.1, 16, h * 0.38), ink, false, 1.2)
			draw_line(Vector2(size.x * 0.22 - 6, h * 0.08), Vector2(size.x * 0.22 + 22, h * 0.08), Color(0.45, 1.0, 0.35), 3.0)
			out_pt = Vector2(size.x * 0.52 + 3, h * 0.29)
		# floor + drain grate
		var gy: float = h - 5.0
		draw_line(Vector2(size.x * 0.3, gy), Vector2(size.x * 0.75, gy), Color(0.35, 0.35, 0.37), 3.0)
		for i in 4:
			draw_line(Vector2(size.x * 0.42 + i * 6, gy - 2), Vector2(size.x * 0.42 + i * 6, gy + 2), ink, 1.0)
		if liquid.a > 0.0 and flowing:
			var c := Color(liquid.r, liquid.g, liquid.b, 1.0)
			draw_line(out_pt, Vector2(out_pt.x, gy - 1), c, 5.0)
			for i in 4:
				var y: float = fmod(_t * 70.0 + i * 9.0, gy - out_pt.y)
				draw_circle(Vector2(out_pt.x + sin(i * 1.7) * 3.0, out_pt.y + y), 1.8, c.lightened(0.25))
			draw_line(Vector2(out_pt.x - 14, gy - 1), Vector2(out_pt.x + 14, gy - 1), c, 3.0)   # puddle

	func _draw_glass() -> void:
		var ink := Color(0.08, 0.08, 0.09)
		var steel := Color(0.76, 0.78, 0.81)
		var h: float = size.y
		var cy: float = h * 0.5
		var end_w: float = 22.0
		var tube := Rect2(end_w, cy - h * 0.3, size.x - end_w * 2.0, h * 0.6)
		# liquid (or empty glass)
		if liquid.a > 0.0:
			draw_rect(tube, Color(liquid.r, liquid.g, liquid.b, 1.0))
			if flowing:      # bubbles drifting downstream
				for i in 6:
					var x: float = tube.position.x + fmod(_t * 60.0 + i * 31.0, tube.size.x)
					var y: float = tube.position.y + tube.size.y * (0.25 + 0.5 * fmod(i * 0.37, 1.0))
					draw_circle(Vector2(x, y), 1.6 + fmod(i * 0.7, 1.4), Color(1, 1, 1, 0.55))
		else:
			draw_rect(tube, Color(0.16, 0.18, 0.2))
		# glass shine + edges
		draw_rect(Rect2(tube.position + Vector2(0, 3), Vector2(tube.size.x, 3)), Color(1, 1, 1, 0.35))
		draw_rect(tube, Color(0.85, 0.92, 0.98, 0.9), false, 1.5)
		# cage rods across the front
		for fy in [0.12, 0.88]:
			draw_line(Vector2(tube.position.x, tube.position.y + tube.size.y * fy),
				Vector2(tube.end.x, tube.position.y + tube.size.y * fy), steel, 2.0)
		# steel ends + tri-clamp rings
		for left in [true, false]:
			var x0: float = 0.0 if left else size.x - end_w
			var body := Rect2(x0, cy - h * 0.38, end_w, h * 0.76)
			draw_rect(body, steel)
			draw_rect(body, ink, false, 1.5)
			var rx: float = (x0 + end_w - 5.0) if left else (x0 + 2.0)
			draw_rect(Rect2(rx, cy - h * 0.48, 3.0, h * 0.96), steel.lightened(0.15))
			draw_rect(Rect2(rx, cy - h * 0.48, 3.0, h * 0.96), ink, false, 1.0)
			# the pipe stub leaving each end
			var px: float = -10.0 if left else size.x
			draw_rect(Rect2(px, cy - h * 0.12, 10.0, h * 0.24), steel.darkened(0.1))


## The knockout's status across the top of the Valve Control page:
##   [phase + what to do]   [ BIG TEMP | SIGHT GLASS ]   [Start / Cancel]
## Temp: orange too hot / green on target / blue too cold. The sight glass
## shows what's in the line (water → wort) and what to do about it.
class KoStatus extends PanelContainer:
	var ko: Node = null
	var vis: Control = null
	var fv: Node = null
	var _temp: Label
	var _temp_word: Label
	var _target: Label
	var _glass: SightGlassView
	var _view_title: Label
	var _line: Label
	var _phase: Label
	var _instr: Label
	var _start: Button
	var _cancel: Button

	func _init(p_ko: Node, p_vis: Control, p_fv: Node = null) -> void:
		ko = p_ko
		vis = p_vis
		fv = p_fv
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.1, 0.09, 0.08)
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(8)
		add_theme_stylebox_override("panel", sb)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		add_child(row)
		# LEFT: phase + instruction
		var pcol := VBoxContainer.new()
		pcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pcol.size_flags_stretch_ratio = 1.0
		row.add_child(pcol)
		_phase = Label.new()
		_phase.add_theme_font_size_override("font_size", 14)
		_phase.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pcol.add_child(_phase)
		_instr = Label.new()
		_instr.add_theme_font_size_override("font_size", 12)
		_instr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_instr.add_theme_color_override("font_color", Color(0.85, 0.8, 0.68))
		pcol.add_child(_instr)
		# CENTRE: big temp + the sight glass (what's in the line)
		var centre := VBoxContainer.new()
		centre.add_theme_constant_override("separation", 2)
		row.add_child(centre)
		var crow := HBoxContainer.new()
		crow.alignment = BoxContainer.ALIGNMENT_CENTER
		crow.add_theme_constant_override("separation", 22)
		centre.add_child(crow)
		var tcol := VBoxContainer.new()
		tcol.add_theme_constant_override("separation", 0)
		crow.add_child(tcol)
		_temp = Label.new()
		_temp.add_theme_font_size_override("font_size", 40)
		_temp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tcol.add_child(_temp)
		_temp_word = Label.new()
		_temp_word.add_theme_font_size_override("font_size", 16)
		_temp_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tcol.add_child(_temp_word)
		_target = Label.new()
		_target.add_theme_font_size_override("font_size", 12)
		_target.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_target.add_theme_color_override("font_color", Color(0.7, 0.66, 0.58))
		tcol.add_child(_target)
		var gcol := VBoxContainer.new()
		gcol.alignment = BoxContainer.ALIGNMENT_CENTER
		crow.add_child(gcol)
		var lt := Label.new()
		lt.text = "IN THE LINE"
		_view_title = lt
		lt.add_theme_font_size_override("font_size", 11)
		lt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lt.add_theme_color_override("font_color", Color(0.7, 0.66, 0.58))
		gcol.add_child(lt)
		_glass = SightGlassView.new()
		gcol.add_child(_glass)
		_line = Label.new()
		_line.add_theme_font_size_override("font_size", 14)
		_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		centre.add_child(_line)
		# RIGHT: buttons
		var bcol := VBoxContainer.new()
		bcol.alignment = BoxContainer.ALIGNMENT_CENTER
		bcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bcol.size_flags_stretch_ratio = 1.0
		row.add_child(bcol)
		_start = Button.new()
		_start.text = "Start Knockout"
		_start.custom_minimum_size = Vector2(150, 34)
		_start.size_flags_horizontal = Control.SIZE_SHRINK_END
		_start.pressed.connect(func():
			if is_instance_valid(ko):
				ko.press_start())
		bcol.add_child(_start)
		_cancel = Button.new()
		_cancel.text = "Cancel"
		_cancel.custom_minimum_size = Vector2(150, 30)
		_cancel.size_flags_horizontal = Control.SIZE_SHRINK_END
		_cancel.pressed.connect(func():
			if is_instance_valid(ko):
				ko.press_close())
		bcol.add_child(_cancel)

	func _process(_dt: float) -> void:
		if ko == null or not is_instance_valid(ko):
			return
		var s: Dictionary = ko.ko_status()
		var done: bool = ko.is_complete()
		_start.visible = ko.is_ready_to_start()
		_cancel.text = "Cancel"
		_cancel.visible = not done
		# temperature
		var tgt: float = s["target_f"]
		_target.text = "pitch at %.0f°F" % tgt
		if s["flowing"]:
			var t: float = s["out_f"]
			var d: float = t - tgt
			var col: Color
			if d > 2.0:
				col = Color(1.0, 0.55, 0.2)
				_temp_word.text = "TOO HOT"
			elif d < -2.0:
				col = Color(0.45, 0.72, 1.0)
				_temp_word.text = "TOO COLD"
			else:
				col = Color(0.45, 1.0, 0.5)
				_temp_word.text = "ON TARGET ✓"
			_temp.text = "%.0f°F" % t
			_temp.add_theme_color_override("font_color", col)
			_temp_word.add_theme_color_override("font_color", col)
		else:
			_temp.text = "—°F"
			_temp.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
			_temp_word.text = "no flow" if not done else ""
			_temp_word.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
		# Where can the player SEE the line? sight glass > drain hose > an open
		# valve end > nowhere (then only the temp to go by).
		var view: Dictionary = {"kind": "sight_glass", "flowing": true}
		if vis != null and is_instance_valid(vis) and vis.has_method("color_view"):
			vis._compute_flow()      # valves change from the D-pad / floor too, not only clicks here
			view = vis.color_view()
		var kind: String = str(view["kind"])
		var seen: bool = bool(view["flowing"])
		var liq: Dictionary = ko.line_liquid()
		var st: String = str(liq.get("state", ""))
		_glass.mode = {"sight_glass": "glass", "drain": "drain", "open_end": "open_end", "none": "none"}[kind]
		_view_title.text = {"sight_glass": "SIGHT GLASS", "drain": "AT THE DRAIN HOSE",
			"open_end": "AT THE OPEN VALVE", "none": "CAN'T SEE THE LINE"}[kind]
		var show: bool = st != "" and seen and kind != "none"
		_glass.liquid = liq["color"] if show else Color(0, 0, 0, 0)
		_glass.flowing = show and bool(s["flowing"])
		_glass.queue_redraw()
		var grey := Color(0.6, 0.6, 0.55)
		var red := Color(1.0, 0.45, 0.35)
		if kind == "none":
			if vis != null and is_instance_valid(vis) and vis.has_method("free_valve_shut") and vis.free_valve_shut():
				_line.text = "Can't see it — open the valve with nothing on it to check (it pours on the floor)."
			else:
				_line.text = "No way to see the colour — no sight glass or drain hose. Go by the temp."
			_line.add_theme_color_override("font_color", grey)
		elif st == "":
			_line.text = "Empty — start the pump" if not done else "—"
			_line.add_theme_color_override("font_color", grey)
		elif not s["to_drain"] and not s["to_fv"]:
			_line.text = "Nowhere to go! Open the valve to the drain (or one to the floor), or your FV."
			_line.add_theme_color_override("font_color", red)
		elif not seen:
			_line.text = "Nothing coming out of the %s to see." % ("drain hose" if kind == "drain" else "sight glass") \
				if kind != "sight_glass" else "Nothing flowing through the sight glass."
			_line.add_theme_color_override("font_color", grey)
		elif st == "Water":
			if s["to_fv"] and not s["to_drain"]:
				_line.text = "WATER — going into your FV! Send it to the drain."
				_line.add_theme_color_override("font_color", red)
			else:
				_line.text = "WATER — let it go to the drain"
				_line.add_theme_color_override("font_color", Color(0.55, 0.78, 1.0))
		elif st == "Wort":
			if s["to_drain"]:
				_line.text = "WORT — it's going down the drain! Switch to the FV."
				_line.add_theme_color_override("font_color", red)
			else:
				_line.text = "WORT — into the FV"
				_line.add_theme_color_override("font_color", Color(0.95, 0.7, 0.3))
		else:
			_line.text = "TURNING — wort is coming! Get ready to switch to the FV."
			_line.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		# phase + instruction (+ score when done)
		_phase.text = str(s["accuracy"]) if done else (str(s["phase_text"]) if str(s["phase_text"]) != "" else str(s["target"]))
		_phase.add_theme_color_override("font_color", Color(0.5, 1.0, 0.55) if done else Color(0.9, 0.85, 0.7))
		_instr.text = str(s["instruction"]).split("\n")[0]
		if kind != "sight_glass":   # say what they CAN watch
			_instr.text = _instr.text.replace("Watch the sight glass color.",
				{"drain": "Watch what comes out of the drain hose.",
				"open_end": "Watch what pours out of the open valve.",
				"none": "You can't see it — go by the temp."}[kind])
		# The diagram: pipes show the colour only through a SIGHT GLASS; a drain
		# hose / open valve shows its stream; + what the D-pad picked.
		if vis != null and is_instance_valid(vis):
			var c: Color = liq["color"] if (st != "" and kind == "sight_glass" and seen) else Color(0, 0, 0, 0)
			var spill: Color = liq["color"] if st != "" else Color(0, 0, 0, 0)
			var pick = ko.picked_node()
			if vis.get("liquid_color") != c or vis.get("picked") != pick or vis.get("liquid_state") != st \
					or vis.get("spill_color") != spill:
				vis.set("liquid_color", c)
				vis.set("liquid_state", st if kind == "sight_glass" else "")
				vis.set("spill_color", spill)
				vis.set("picked", pick)
				vis.queue_redraw()
			# the kettle empties and the tank fills as the wort moves
			var lv: Dictionary = ko.ko_levels(fv)
			if absf(float(vis.get("kettle_level")) - lv["kettle"]) > 0.002 or absf(float(vis.get("tank_level")) - lv["fv"]) > 0.002:
				vis.set("kettle_level", lv["kettle"])
				vis.set("tank_level", lv["fv"])
				vis.set("wort_color", KnockoutMinigame._srm_to_color(ko._wort_srm))
				vis.queue_redraw()


## What the HX is doing now (for the Valve Control screen).
func hx_readout() -> Dictionary:
	return {
		"started": _phase != Phase.READY,
		"out_f": _current_wort_out_temp,
		"target_f": _target_temp_f,
		"flow_gpm": _current_wort_flow,
	}


## Pump, cold-water and glycol dials for OTHER screens (a tank's Valve
## Control). During a knockout they turn the real KO dials; before one they
## set dial_preset so the KO starts there.
class HxControls extends VBoxContainer:
	var _dials: Dictionary = {}          # which → dial Control
	var _pct: Dictionary = {}            # which → Label
	var _readout: Label = null
	var _vis: Control = null             # the valve diagram (pump / HX tags)
	const SPEC := {
		"pump":   ["PUMP", Color(0.9, 0.5, 0.15)],
		"cold":   ["COLD H₂O", Color(0.25, 0.45, 0.85)],
		"glycol": ["GLYCOL", Color(0.15, 0.7, 0.7)],
	}

	func _init(vis: Control = null, show_readout: bool = true) -> void:
		_vis = vis
		add_theme_constant_override("separation", 2)
		# ONE compact row (the valve diagram above needs the height):
		#   PUMP  [−] (wheel) [+] 25%   COLD H₂O …   GLYCOL …
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 22)
		add_child(row)
		for which in ["pump", "cold", "glycol"]:
			var col := VBoxContainer.new()
			col.alignment = BoxContainer.ALIGNMENT_CENTER
			col.add_theme_constant_override("separation", 0)
			row.add_child(col)
			var t := Label.new()
			t.add_theme_color_override("font_color", SPEC[which][1])
			t.add_theme_font_size_override("font_size", 13)
			t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(t)
			var d: Control
			if which == "glycol":
				d = BallValveHandle.new(24.0, SPEC[which][1])
				d.scroll_step_deg = GLYCOL_BALL_SCROLL_STEP_DEG
			else:
				d = ValveWheel.new(34.0, PUMP_TOTAL_TURNS if which == "pump" else COLD_WHEEL_TOTAL_TURNS, SPEC[which][1])
				d.scroll_step = PUMP_SCROLL_STEP if which == "pump" else COLD_SCROLL_STEP
				d.look = "pump" if which == "pump" else "bibb"
			var w: String = which
			d.turned.connect(func(_p): _changed(w))
			var nr := HBoxContainer.new()
			nr.alignment = BoxContainer.ALIGNMENT_CENTER
			nr.add_theme_constant_override("separation", 4)
			var minus := NudgeButton.new(d, -1)
			var plus := NudgeButton.new(d, 1)
			minus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			plus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			nr.add_child(minus)
			nr.add_child(d)
			nr.add_child(plus)
			col.add_child(nr)
			_dials[which] = d
			_pct[which] = t      # the title line carries the %: "PUMP 25%"
		_readout = Label.new()
		_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_readout.add_theme_font_size_override("font_size", 13)
		add_child(_readout)
		_readout.visible = show_readout   # the KO status bar shows the big temp instead

	func _ready() -> void:
		# start from the running KO's dials, or the saved preset
		var ko = KnockoutMinigame.running(get_tree())
		for which in _dials:
			var raw: float = ko.dial_raw(which) if ko else float(KnockoutMinigame.dial_preset.get(which, 0.0))
			_put(which, raw)

	func _raw(which: String) -> float:
		var d = _dials[which]
		return d.current_angle_deg if which == "glycol" else d.current_turns

	func _put(which: String, raw: float) -> void:
		var d = _dials[which]
		if which == "glycol":
			d.current_angle_deg = raw
		else:
			d.current_turns = raw
		d.queue_redraw()

	func _changed(which: String) -> void:
		var raw: float = _raw(which)
		var ko = KnockoutMinigame.running(get_tree())
		if ko:
			ko.set_dial(which, raw)
		KnockoutMinigame.dial_preset[which] = raw

	func _process(_dt: float) -> void:
		var ko = KnockoutMinigame.running(get_tree())
		for which in _dials:
			if ko:
				var r: float = ko.dial_raw(which)
				if absf(r - _raw(which)) > 0.001:
					_put(which, r)      # turned on the HX panel / D-pad
			_pct[which].text = "%s  %d%%" % [SPEC[which][0], int(round(_dials[which].get_open_pct() * 100.0))]
			if ko and which in ["pump", "cold", "glycol"]:
				var kd = ko._kb_dials[["pump", "cold", "glycol"].find(which)]
				if is_instance_valid(kd):
					_dials[which].set_selected(kd.selected)   # the D-pad picker
		var info: Dictionary = ko.hx_readout() if ko else {}
		if ko and bool(info.get("started", false)) and float(info.get("flow_gpm", 0.0)) > 0.01:
			var out_f: float = info["out_f"]
			var tgt: float = info["target_f"]
			var diff: float = out_f - tgt
			_readout.text = "Wort out of the HX: %.0f°F  (pitch at %.0f°F)  ·  %.2f gal/min" % [out_f, tgt, info["flow_gpm"]]
			_readout.add_theme_color_override("font_color",
				Color(1.0, 0.55, 0.2) if diff > 3.0 else (Color(0.45, 0.75, 1.0) if diff < -3.0 else Color(0.5, 1.0, 0.55)))
		elif ko:
			_readout.text = "Knockout ready — press Start on the KO bar."
			_readout.add_theme_color_override("font_color", Color(0.85, 0.82, 0.7))
		else:
			_readout.text = "Set these ahead — the knockout starts with them."
			_readout.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
		if _vis != null and is_instance_valid(_vis):
			var pp: float = _dials["pump"].get_open_pct()
			var hf: float = float(info.get("out_f", -1.0)) if ko and bool(info.get("started", false)) else -1.0
			if absf(float(_vis.get("pump_pct")) - pp) > 0.001 or absf(float(_vis.get("hx_out_f")) - hf) > 0.5:
				_vis.set("pump_pct", pp)
				_vis.set("hx_out_f", hf)
				_vis.queue_redraw()


func _on_pump_wheel_turned(open_pct: float) -> void:
	# A failed pump (worn-out seal or gaskets) only manages half its flow.
	if _pump_part == null or not is_instance_valid(_pump_part):
		_pump_part = _find_wort_pump()
	var mult: float = _pump_part.flow_mult() if _pump_part != null and _pump_part.has_method("flow_mult") else 1.0
	_pump_speed = open_pct * mult

## Current seasonal ground-water temp from WeatherManager (falls back to the
## const if the autoload isn't present, e.g. in isolated test scenes).
func _ground_water_temp() -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	if wm and wm.has_method("ground_water_temp_f"):
		return wm.ground_water_temp_f()
	return COLD_WATER_TEMP_F

func _on_cold_wheel_turned(open_pct: float) -> void:
	_cold_valve = open_pct

func _on_glycol_handle_turned(open_pct: float) -> void:
	_glycol_valve = open_pct

# Pathway flow direction is now determined by VisualValveManager valve states.
# No manual buttons needed — player clicks valves in the pipeline diagram.

func _on_pitch_yeast_pressed() -> void:
	if _yeast_pitched or _yeast_pitching:
		return
	if _phase == Phase.READY or _phase == Phase.PUSH_OUT:
		return

	_yeast_pitching = true
	_yeast_pitch_progress = 0.0
	_pitch_button.text = "Pitching..."
	_pitch_button.disabled = true

# ─── Diacetyl-Gone (ALDC) dosing ─────────────────────────────────────────────

## Oz of Diacetyl-Gone the player has in stock.
func _available_aldc_oz() -> float:
	var ii = get_node_or_null("/root/IngredientInventory")
	return float(ii.diacetyl_gone_oz) if ii else 0.0

## Set the ALDC button's label/enabled state for the current situation.
func _refresh_aldc_button() -> void:
	if _aldc_button == null:
		return
	var stock: float = _available_aldc_oz()
	if _aldc_dosed:
		_aldc_button.text = "ALDC Added (%.0f oz)" % _aldc_oz
		_aldc_button.disabled = true
		_aldc_button.tooltip_text = "Diacetyl-Gone poured in with the yeast (%.0f%% on target)." % (_aldc_accuracy * 100.0)
		_aldc_button.visible = true
	elif stock <= 0.0:
		# Show it (greyed) only if the recipe asked for it, so the player learns why.
		_aldc_button.text = "Diacetyl-Gone — none in stock"
		_aldc_button.disabled = true
		_aldc_button.tooltip_text = "This recipe calls for ALDC but you have none. Order Diacetyl-Gone from the office computer (Buy Equipment → Brewing Additives)." if _calls_for_aldc else ""
		_aldc_button.visible = _calls_for_aldc
	else:
		var rate: float = float(EnzymeDatabase.get_by_id("aldc").get("dose_per_bbl", 5.0))
		_aldc_button.text = "Add Diacetyl-Gone" + ("  ★" if _calls_for_aldc else "")
		_aldc_button.disabled = false
		_aldc_button.tooltip_text = "Pour ALDC enzyme in with the yeast (~%.0f oz/bbl) to stop diacetyl before it forms." % rate
		_aldc_button.visible = true

## Open the liquid-pour sub-minigame to dose ALDC.
func _on_aldc_pressed() -> void:
	if _aldc_dosed or _aldc_pour_open:
		return
	if _available_aldc_oz() <= 0.0:
		return
	_aldc_pour_open = true
	var e: Dictionary = EnzymeDatabase.get_by_id("aldc")
	var rate: float = float(e.get("dose_per_bbl", 5.0))
	var pour := EnzymePourMinigame.new()
	pour.name = "EnzymePourMinigame"
	# Configure BEFORE add_child — _ready() builds the UI synchronously on add.
	pour.start({
		"target_oz": rate * _batch_bbl,
		"batch_bbl": _batch_bbl,
		"available_oz": _available_aldc_oz(),
		"rate_per_bbl": rate,
		"title": "Pour %s (%s)" % [e.get("brand", "Diacetyl-Gone"), e.get("real_name", "ALDC")],
		"subtitle": "Added with the yeast at knockout — stops diacetyl before it forms.",
		"accent": e.get("color", "bfd94a"),
	})
	get_tree().root.add_child(pour)
	pour.pour_complete.connect(_on_aldc_pour_complete)
	pour.pour_cancelled.connect(func():
		_aldc_pour_open = false
	)

func _on_aldc_pour_complete(accuracy: float, oz_poured: float) -> void:
	_aldc_pour_open = false
	_aldc_dosed = true
	_aldc_accuracy = accuracy
	_aldc_oz = oz_poured
	var ii = get_node_or_null("/root/IngredientInventory")
	if ii:
		ii.diacetyl_gone_oz = maxf(0.0, float(ii.diacetyl_gone_oz) - oz_poured)
		if ii.has_signal("inventory_changed"):
			ii.inventory_changed.emit()
	_refresh_aldc_button()
	print("[KnockoutMinigame] ALDC dosed: %.1f oz, accuracy %.0f%%" % [oz_poured, accuracy * 100.0])

# ─── BUILD UI ────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# ── Dimmed fullscreen background ──
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	_bg = bg

	# ── Main panel ──
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(1180, 620)
	_panel.anchor_left   = 0.5
	_panel.anchor_top    = 0.0
	_panel.anchor_right  = 0.5
	_panel.anchor_bottom = 0.0
	_panel.offset_left   = -590
	_panel.offset_top    = 10
	_panel.offset_right  = 590
	_panel.offset_bottom = 630
	add_child(_panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 5)
	_panel.add_child(outer_vbox)

	# ── Title ──
	var title := Label.new()
	title.text = "KNOCKOUT"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Cool the wort — pump controls flow, valves control cooling"
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.75, 0.7, 0.6))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(subtitle)

	# ── Main 3-column layout ──
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.clip_contents = true
	columns.add_theme_constant_override("separation", 12)
	outer_vbox.add_child(columns)

	# ════════════════════════════════════════════════════════════════════
	# LEFT COLUMN — Recipe info, targets, sight glass, yeast
	# ════════════════════════════════════════════════════════════════════
	var left_col := VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(420, 0)
	left_col.add_theme_constant_override("separation", 2)
	columns.add_child(left_col)

	var info_title := Label.new()
	info_title.text = "── Brew Info ──"
	info_title.add_theme_font_size_override("font_size", 14)
	info_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	info_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(info_title)

	_recipe_label = Label.new()
	_recipe_label.text = "Recipe: —"
	_recipe_label.add_theme_font_size_override("font_size", 12)
	left_col.add_child(_recipe_label)

	_style_label = Label.new()
	_style_label.text = "Style: —"
	_style_label.add_theme_font_size_override("font_size", 12)
	left_col.add_child(_style_label)

	_yeast_label = Label.new()
	_yeast_label.text = "Yeast: —"
	_yeast_label.add_theme_font_size_override("font_size", 12)
	left_col.add_child(_yeast_label)

	var targets_title := Label.new()
	targets_title.text = "── Targets ──"
	targets_title.add_theme_font_size_override("font_size", 14)
	targets_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	targets_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(targets_title)

	_target_temp_label = Label.new()
	_target_temp_label.text = "Pitch Temp: —°F"
	_target_temp_label.add_theme_font_size_override("font_size", 14)
	_target_temp_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	left_col.add_child(_target_temp_label)

	_min_flow_label = Label.new()
	_min_flow_label.text = "Min Flow: %.1f gal/min" % MIN_WORT_FLOW_GPM
	_min_flow_label.add_theme_font_size_override("font_size", 12)
	_min_flow_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	left_col.add_child(_min_flow_label)

	# ── Sight Glass ──
	var sg_title := Label.new()
	sg_title.text = "── Sight Glass ──"
	sg_title.add_theme_font_size_override("font_size", 14)
	sg_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	sg_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(sg_title)

	_sight_glass_rect = ColorRect.new()
	_sight_glass_rect.custom_minimum_size = Vector2(0, 24)
	_sight_glass_rect.color = Color(0.7, 0.85, 0.95, 0.6)
	left_col.add_child(_sight_glass_rect)

	_sight_glass_label = Label.new()
	_sight_glass_label.text = "Water"
	_sight_glass_label.add_theme_font_size_override("font_size", 13)
	_sight_glass_label.add_theme_color_override("font_color", Color(0.5, 0.7, 0.85))
	_sight_glass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_sight_glass_label)

	# ── Pipeline Diagram (VisualValveManager) ──
	_pathway_section = VBoxContainer.new()
	_pathway_section.add_theme_constant_override("separation", 4)
	_pathway_section.visible = false  # shown when pathway_mode is true
	left_col.add_child(_pathway_section)

	var pipe_header := Label.new()
	pipe_header.text = "── Pipeline ──"
	pipe_header.add_theme_font_size_override("font_size", 14)
	pipe_header.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	pipe_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pathway_section.add_child(pipe_header)

	var pipe_hint := Label.new()
	pipe_hint.text = "Click valves to control flow"
	pipe_hint.add_theme_font_size_override("font_size", 11)
	pipe_hint.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	pipe_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pathway_section.add_child(pipe_hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(400, 130)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_pathway_section.add_child(scroll)

	_vis = VisualValveManager.new()
	_vis.display_scale = 1.0
	scroll.add_child(_vis)

	_pathway_status_label = Label.new()
	_pathway_status_label.text = "Open BK valve to start flow"
	_pathway_status_label.add_theme_font_size_override("font_size", 13)
	_pathway_status_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	_pathway_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pathway_section.add_child(_pathway_status_label)

	# ── Yeast Pitching Section ──
	_yeast_section = VBoxContainer.new()
	_yeast_section.add_theme_constant_override("separation", 3)
	left_col.add_child(_yeast_section)

	var yeast_title := Label.new()
	yeast_title.text = "── Yeast ──"
	yeast_title.add_theme_font_size_override("font_size", 14)
	yeast_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	yeast_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_yeast_section.add_child(yeast_title)

	_yeast_status_label = Label.new()
	_yeast_status_label.text = "No yeast"
	_yeast_status_label.add_theme_font_size_override("font_size", 12)
	_yeast_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_yeast_section.add_child(_yeast_status_label)

	_yeast_keg_bar = ProgressBar.new()
	_yeast_keg_bar.custom_minimum_size = Vector2(0, 20)
	_yeast_keg_bar.min_value = 0.0
	_yeast_keg_bar.max_value = 5.0
	_yeast_keg_bar.value = 5.0
	_yeast_keg_bar.show_percentage = false
	_yeast_keg_bar.visible = false
	_yeast_section.add_child(_yeast_keg_bar)

	_yeast_keg_label = Label.new()
	_yeast_keg_label.text = ""
	_yeast_keg_label.add_theme_font_size_override("font_size", 11)
	_yeast_keg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_yeast_section.add_child(_yeast_keg_label)

	_pitch_button = Button.new()
	_pitch_button.text = "Pitch Yeast"
	_pitch_button.custom_minimum_size = Vector2(140, 34)
	_pitch_button.visible = false
	_pitch_button.pressed.connect(_on_pitch_yeast_pressed)
	_yeast_section.add_child(_pitch_button)

	# ── Diacetyl-Gone (ALDC) — dose it in with the yeast ──
	_aldc_button = Button.new()
	_aldc_button.custom_minimum_size = Vector2(180, 34)
	_aldc_button.pressed.connect(_on_aldc_pressed)
	_yeast_section.add_child(_aldc_button)
	_refresh_aldc_button()

	# ── Hints ──
	var hint2 := Label.new()
	hint2.text = "Wort in: %.0f°F\nGlycol: %.0f°F" % [WORT_IN_TEMP_F, GLYCOL_TEMP_F]
	hint2.add_theme_font_size_override("font_size", 11)
	hint2.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	left_col.add_child(hint2)

	_cold_temp_hint = Label.new()
	_cold_temp_hint.text = "Cold water: %.0f°F" % COLD_WATER_TEMP_F
	_cold_temp_hint.add_theme_font_size_override("font_size", 11)
	_cold_temp_hint.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	left_col.add_child(_cold_temp_hint)

	# ════════════════════════════════════════════════════════════════════
	# CENTER COLUMN — Gauges & transfer progress
	# ════════════════════════════════════════════════════════════════════
	var center_col := VBoxContainer.new()
	center_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_col.add_theme_constant_override("separation", 5)
	columns.add_child(center_col)

	# Wort Flow Gauge
	_flow_header = Label.new()
	_flow_header.text = "WORT FLOW (PUMP)"
	_flow_header.add_theme_font_size_override("font_size", 15)
	_flow_header.add_theme_color_override("font_color", Color(0.4, 0.7, 1.0))
	_flow_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_flow_header)

	_flow_gauge_bar = ProgressBar.new()
	_flow_gauge_bar.custom_minimum_size = Vector2(0, 24)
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
	_flow_readout.add_theme_font_size_override("font_size", 20)
	flow_row.add_child(_flow_readout)

	_flow_status = Label.new()
	_flow_status.text = ""
	_flow_status.add_theme_font_size_override("font_size", 15)
	flow_row.add_child(_flow_status)

	# Temperature Gauge
	_temp_header = Label.new()
	_temp_header.text = "WORT OUTPUT TEMP"
	_temp_header.add_theme_font_size_override("font_size", 15)
	_temp_header.add_theme_color_override("font_color", Color(0.6, 0.5, 0.4))
	_temp_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_temp_header)

	_temp_gauge_bar = ProgressBar.new()
	_temp_gauge_bar.custom_minimum_size = Vector2(0, 24)
	_temp_gauge_bar.min_value = 30.0
	_temp_gauge_bar.max_value = 210.0
	_temp_gauge_bar.value = 200.0
	_temp_gauge_bar.show_percentage = false
	center_col.add_child(_temp_gauge_bar)

	var temp_row := HBoxContainer.new()
	temp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	temp_row.add_theme_constant_override("separation", 16)
	center_col.add_child(temp_row)

	_temp_readout = Label.new()
	_temp_readout.text = "—°F"
	_temp_readout.add_theme_font_size_override("font_size", 20)
	temp_row.add_child(_temp_readout)

	_temp_status = Label.new()
	_temp_status.text = ""
	_temp_status.add_theme_font_size_override("font_size", 15)
	temp_row.add_child(_temp_status)

	# Two-stage HX diagram: temperature ribbon of wort travelling to the outlet
	_hx_view = KoHxView.new()
	_hx_view.custom_minimum_size = Vector2(0, 150)
	center_col.add_child(_hx_view)

	# "Change on the way" banner — never shows a time; watch the outlet settle.
	_incoming_label = Label.new()
	_incoming_label.text = ""
	_incoming_label.add_theme_font_size_override("font_size", 13)
	_incoming_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_incoming_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	center_col.add_child(_incoming_label)

	# Transfer Progress
	var transfer_header := Label.new()
	transfer_header.text = "TRANSFER"
	transfer_header.add_theme_font_size_override("font_size", 14)
	transfer_header.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	transfer_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(transfer_header)

	_transfer_bar = ProgressBar.new()
	_transfer_bar.custom_minimum_size = Vector2(0, 26)
	_transfer_bar.min_value = 0.0
	_transfer_bar.max_value = 100.0
	_transfer_bar.value = 0.0
	_transfer_bar.show_percentage = false
	center_col.add_child(_transfer_bar)

	_transfer_label = Label.new()
	_transfer_label.text = ""
	_transfer_label.add_theme_font_size_override("font_size", 13)
	_transfer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_transfer_label)

	# Phase/timer label
	_phase_timer_label = Label.new()
	_phase_timer_label.text = ""
	_phase_timer_label.add_theme_font_size_override("font_size", 17)
	_phase_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase_timer_label.visible = false
	center_col.add_child(_phase_timer_label)

	_accuracy_label = Label.new()
	_accuracy_label.text = ""
	_accuracy_label.add_theme_font_size_override("font_size", 16)
	_accuracy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_accuracy_label.visible = false
	center_col.add_child(_accuracy_label)

	# ════════════════════════════════════════════════════════════════════
	# RIGHT COLUMN — Pump + two valve controls
	# ════════════════════════════════════════════════════════════════════
	var right_col := VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(360, 0)
	right_col.add_theme_constant_override("separation", 3)
	columns.add_child(right_col)
	_controls_col = right_col

	var valve_title := Label.new()
	valve_title.text = "── Controls ──"
	valve_title.add_theme_font_size_override("font_size", 14)
	valve_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	valve_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_col.add_child(valve_title)

	# Three controls side by side
	var wheel_row := HBoxContainer.new()
	wheel_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wheel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	wheel_row.add_theme_constant_override("separation", 10)
	right_col.add_child(wheel_row)

	# ── Pump Speed (replaces wort valve) ──
	var pump_col := VBoxContainer.new()
	pump_col.alignment = BoxContainer.ALIGNMENT_CENTER
	pump_col.add_theme_constant_override("separation", 2)
	wheel_row.add_child(pump_col)

	var pump_title := Label.new()
	pump_title.text = "PUMP"
	pump_title.add_theme_font_size_override("font_size", 14)
	pump_title.add_theme_color_override("font_color", Color(1.0, 0.6, 0.2))
	pump_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pump_col.add_child(pump_title)

	_pump_wheel = ValveWheel.new(50.0, PUMP_TOTAL_TURNS, Color(0.9, 0.5, 0.15))
	_pump_wheel.look = "pump"          # centrifugal pump: turn the round casing
	_pump_wheel.scroll_step = PUMP_SCROLL_STEP
	_pump_wheel.turned.connect(_on_pump_wheel_turned)
	pump_col.add_child(_pump_wheel)
	pump_col.add_child(_nudge_row(_pump_wheel))

	_pump_pct_label = Label.new()
	_pump_pct_label.text = "0%"
	_pump_pct_label.add_theme_font_size_override("font_size", 15)
	_pump_pct_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.2))
	_pump_pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pump_col.add_child(_pump_pct_label)

	_pump_turns_label = Label.new()
	_pump_turns_label.text = "0.0 / 4 turns"
	_pump_turns_label.add_theme_font_size_override("font_size", 10)
	_pump_turns_label.add_theme_color_override("font_color", Color(0.55, 0.45, 0.38))
	_pump_turns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pump_col.add_child(_pump_turns_label)

	var pump_desc := Label.new()
	pump_desc.text = "%.1f gpm max" % PUMP_MAX_GPM
	pump_desc.add_theme_font_size_override("font_size", 10)
	pump_desc.add_theme_color_override("font_color", Color(0.5, 0.42, 0.35))
	pump_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pump_col.add_child(pump_desc)

	# ── Cold Water Valve (multi-turn wheel, blue) ──
	var cold_col := VBoxContainer.new()
	cold_col.alignment = BoxContainer.ALIGNMENT_CENTER
	cold_col.add_theme_constant_override("separation", 2)
	wheel_row.add_child(cold_col)

	var cold_title := Label.new()
	cold_title.text = "COLD H₂O"
	cold_title.add_theme_font_size_override("font_size", 14)
	cold_title.add_theme_color_override("font_color", Color(0.3, 0.6, 1.0))
	cold_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(cold_title)

	_cold_wheel = ValveWheel.new(42.0, COLD_WHEEL_TOTAL_TURNS, Color(0.25, 0.45, 0.85))
	_cold_wheel.look = "bibb"          # inline pipe valve: turn the round handwheel
	_cold_wheel.scroll_step = COLD_SCROLL_STEP
	_cold_wheel.turned.connect(_on_cold_wheel_turned)
	cold_col.add_child(_cold_wheel)
	cold_col.add_child(_nudge_row(_cold_wheel))

	_cold_pct_label = Label.new()
	_cold_pct_label.text = "0%"
	_cold_pct_label.add_theme_font_size_override("font_size", 15)
	_cold_pct_label.add_theme_color_override("font_color", Color(0.3, 0.6, 1.0))
	_cold_pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(_cold_pct_label)

	_cold_turns_label = Label.new()
	_cold_turns_label.text = "0.0 / 3 turns"
	_cold_turns_label.add_theme_font_size_override("font_size", 10)
	_cold_turns_label.add_theme_color_override("font_color", Color(0.4, 0.5, 0.6))
	_cold_turns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(_cold_turns_label)

	_cold_desc_label = Label.new()
	_cold_desc_label.text = "%.0f°F | %.1f gpm" % [_cold_base_f, COLD_VALVE_MAX_GPM]
	_cold_desc_label.add_theme_font_size_override("font_size", 10)
	_cold_desc_label.add_theme_color_override("font_color", Color(0.38, 0.45, 0.55))
	_cold_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cold_col.add_child(_cold_desc_label)

	# ── Glycol BALL VALVE (45° handle, cyan) ──
	var glycol_col := VBoxContainer.new()
	glycol_col.alignment = BoxContainer.ALIGNMENT_CENTER
	glycol_col.add_theme_constant_override("separation", 2)
	wheel_row.add_child(glycol_col)

	var glycol_title := Label.new()
	glycol_title.text = "GLYCOL"
	glycol_title.add_theme_font_size_override("font_size", 14)
	glycol_title.add_theme_color_override("font_color", Color(0.2, 0.85, 0.85))
	glycol_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glycol_col.add_child(glycol_title)

	var glycol_type := Label.new()
	glycol_type.text = "(ball valve)"
	glycol_type.add_theme_font_size_override("font_size", 10)
	glycol_type.add_theme_color_override("font_color", Color(0.4, 0.6, 0.6))
	glycol_type.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glycol_col.add_child(glycol_type)

	_glycol_handle = BallValveHandle.new(40.0, Color(0.15, 0.7, 0.7))
	_glycol_handle.scroll_step_deg = GLYCOL_BALL_SCROLL_STEP_DEG  # 3° per tick — coarse
	_glycol_handle.turned.connect(_on_glycol_handle_turned)
	glycol_col.add_child(_glycol_handle)
	glycol_col.add_child(_nudge_row(_glycol_handle))

	# Register the valves for keyboard selection (left→right) and highlight the
	# first one so the player can see the Up/Down keys have a target.
	_kb_dials = [_pump_wheel, _cold_wheel, _glycol_handle]
	_kb_select(0)

	_glycol_pct_label = Label.new()
	_glycol_pct_label.text = "0%"
	_glycol_pct_label.add_theme_font_size_override("font_size", 15)
	_glycol_pct_label.add_theme_color_override("font_color", Color(0.2, 0.85, 0.85))
	_glycol_pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glycol_col.add_child(_glycol_pct_label)

	_glycol_angle_label = Label.new()
	_glycol_angle_label.text = "0° / 90°"
	_glycol_angle_label.add_theme_font_size_override("font_size", 10)
	_glycol_angle_label.add_theme_color_override("font_color", Color(0.3, 0.55, 0.55))
	_glycol_angle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glycol_col.add_child(_glycol_angle_label)

	var glycol_desc := Label.new()
	glycol_desc.text = "%.0f°F | %.1f gpm" % [GLYCOL_TEMP_F, GLYCOL_VALVE_MAX_GPM]
	glycol_desc.add_theme_font_size_override("font_size", 10)
	glycol_desc.add_theme_color_override("font_color", Color(0.28, 0.45, 0.48))
	glycol_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glycol_col.add_child(glycol_desc)

	# ════════════════════════════════════════════════════════════════════
	# BOTTOM ROW — Instructions + buttons
	# ════════════════════════════════════════════════════════════════════
	_instruction_label = Label.new()
	_instruction_label.text = "Waiting for recipe..."
	_instruction_label.add_theme_font_size_override("font_size", 13)
	_instruction_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	_instruction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_instruction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer_vbox.add_child(_instruction_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	outer_vbox.add_child(btn_row)

	_start_button = Button.new()
	_start_button.text = "Start Knockout"
	_start_button.custom_minimum_size = Vector2(180, 44)
	_start_button.visible = false
	_start_button.pressed.connect(_on_start_pressed)
	btn_row.add_child(_start_button)

	_close_button = Button.new()
	_close_button.text = "Cancel"
	_close_button.custom_minimum_size = Vector2(100, 36)
	_close_button.pressed.connect(_on_close)
	btn_row.add_child(_close_button)

	# Look at the real pipes in the brewery (see-through, X / ▲ valves)
	var look_btn := Button.new()
	look_btn.text = "View pipes in brewery [V]"
	look_btn.custom_minimum_size = Vector2(200, 36)
	look_btn.pressed.connect(func(): _set_brewery_view(true))
	btn_row.add_child(look_btn)

	_back_button = Button.new()
	_back_button.text = "Back to controls [V]"
	_back_button.custom_minimum_size = Vector2(200, 40)
	_back_button.anchor_left = 0.5
	_back_button.anchor_right = 0.5
	_back_button.anchor_top = 1.0
	_back_button.anchor_bottom = 1.0
	_back_button.offset_left = -100
	_back_button.offset_right = 100
	_back_button.offset_top = -56
	_back_button.offset_bottom = -16
	_back_button.visible = false
	_back_button.pressed.connect(func(): _set_brewery_view(false))
	add_child(_back_button)


## − / + buttons under a dial (trackpad / mouse friendly).
func _nudge_row(dial: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	row.add_child(NudgeButton.new(dial, -1))
	row.add_child(NudgeButton.new(dial, 1))
	return row
