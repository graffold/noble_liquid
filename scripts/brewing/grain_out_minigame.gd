# grain_out_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Grain-out mini-game for Liquid Bliss brew day.
#
# TOP-DOWN MASH TUN VIEW:
#   The player sees the mash tun from above — a circle with the rake arm
#   (straight line) spinning from the center.  A rectangle on the edge is
#   the man way door.  When the rake arm sweeps through the man way area
#   the player's garden rake can get STUCK.
#
#   Zones around the man way:
#     YELLOW = Warning  — rake is approaching, be careful
#     RED    = Danger   — rake is here, garden rake WILL get stuck
#
#   Player controls:
#     - Rake speed slider (0-100%)
#     - Hold [E] to insert garden rake and pull grain out
#     - Max pull scales with fill: 25 lbs (full) → 10 lbs (nearly empty)
#     - Passive grain pushed out by rakes scales: 20 lbs (full) → 2 lbs (empty)
#
# FOR LARGER SYSTEMS (50+ BBL):
#   Grain is removed via auger/CIP (automated). This minigame is 5/15 BBL only.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name GrainOutMinigame

# ─── Signals ─────────────────────────────────────────────────────────────────

signal grain_out_complete(result: Dictionary)
signal container_full(container_type: String)
signal rake_stuck()
signal rake_freed()

# ─── Constants ───────────────────────────────────────────────────────────────

## Minimum grain from the shortest tap.
const MIN_PULL_LBS: float = 1.5

## Max pull when mash tun is full (scales down as grain empties).
## Doubled because two rake arms = half the safe window to pull.
const MAX_PULL_FULL: float = 50.0
## Max pull when mash tun is nearly empty.
const MAX_PULL_EMPTY: float = 20.0

## Fallback max hold when rakes are OFF (0%). Arms still get tired.
const MAX_HOLD_RAKES_OFF: float = 3.0

## Allowed rake speed steps (discrete, not continuous).
const SPEED_STEPS: Array[int] = [0, 25, 50, 75, 100]

## Passive grain per rotation when full / nearly empty.
const PASSIVE_GRAIN_MAX: float = 40.0
const PASSIVE_GRAIN_MIN: float = 25.0

## Base duration of one full rake revolution (seconds).
const RAKE_CYCLE_SECONDS: float = 3.2

## Danger window — just the man way opening (very narrow).
const DANGER_WINDOW_FRACTION: float = 0.08

## Warning window — the approach zone around the man way.
const WARNING_WINDOW_FRACTION: float = 0.22

## Cooldown between pulls.
const PULL_COOLDOWN: float = 0.25

## E presses to free a stuck rake.
const STUCK_MASH_COUNT: int = 8

## Container capacities in lbs.
const CONTAINER_CAPACITY: Dictionary = {
	"drum_55gal":        105.0,
	"tote_275gal":       525.0,
	"hopper_self_dump":  4000.0,
}
const CONTAINER_NAMES: Dictionary = {
	"drum_55gal":        "55 Gal Drum",
	"tote_275gal":       "275 Gal Tote",
	"hopper_self_dump":  "Self-Dumping Hopper",
}
const DRUMS_PER_PALLET: int = 4

# ─── State Machine ──────────────────────────────────────────────────────────

enum Phase { MAN_WAY_CLOSED, RAKING, STUCK, BROKEN, SWAPPING_CONTAINER, COMPLETE }
var _phase: int = Phase.MAN_WAY_CLOSED

# ─── Session Data ────────────────────────────────────────────────────────────

var _total_grain_lbs: float = 0.0
var _grain_removed_lbs: float = 0.0
## Grain that overflowed (container full) onto the floor → becomes a SOLID mess.
var _grain_spilled_lbs: float = 0.0
var _container_type: String = "drum_55gal"
var _container_fill_lbs: float = 0.0
var _containers_used: int = 0
var _drums_on_pallet: int = 0

## Rake rotation (0.0 → 1.0 = one full turn). 0.5 = at man way.
var _rake_cycle_pos: float = 0.0
var _prev_cycle_pos: float = 0.0

## Rake speed percentage (0 = off, 100 = full speed).
var _rake_speed_pct: float = 100.0

var _pulling: bool = false
var _hold_time: float = 0.0
var _current_pull_lbs: float = 0.0
var _cooldown_timer: float = 0.0
var _stuck_count: int = 0
var _stuck_mash_presses: int = 0
var _size_bbl: int = 5
var _days_waiting: int = 0
var _rakes_broken: bool = false

## When stuck, the rake creeps forward slowly as the motor strains.
## Creep speed = 15% of the speed the rakes were running at.
const STUCK_CREEP_FRACTION: float = 0.15
## Jitter amplitude (visual only — makes the stuck rake look like it's struggling).
var _stuck_jitter: float = 0.0
var _stuck_jitter_timer: float = 0.0
## Speed the rakes were going when they got stuck (so creep is consistent).
var _stuck_speed_pct: float = 100.0

# ─── UI Nodes ────────────────────────────────────────────────────────────────

var _panel: PanelContainer
var _title_label: Label
var _phase_label: Label
var _mash_tun_visual: Control          # custom-drawn top-down mash tun
var _grain_bar: ColorRect              # vertical fill bar (custom, bottom-to-top)
var _grain_bar_frame: Control          # parent frame for the grain bar
var _grain_label: Label
var _passive_label: Label
var _max_pull_label: Label             # shows current max pull
var _container_bar: ProgressBar
var _container_label: Label
var _rake_speed_slider: HSlider
var _rake_speed_label: Label
var _rake_status_label: Label
var _danger_indicator: Label
var _speed_warning_label: Label        # "Grain dried — rakes must be 100%!"
var _instruction_label: Label
var _pull_button: Button
var _open_manway_button: Button
var _swap_container_button: Button
var _close_button: Button
var _emergency_stop_button: Button
var _stuck_label: Label
var _stuck_progress_label: Label

# ─── Inner class: Top-down mash tun drawing ─────────────────────────────────

class MashTunDraw extends Control:
	## Set by the parent each frame, triggers redraw.
	var rake_angle_rad: float = 0.0      # current rake arm angle in radians
	var fill_ratio: float = 1.0          # 0 = empty, 1 = full
	var danger_fraction: float = 0.22    # danger arc width
	var warning_fraction: float = 0.38   # warning arc width
	var is_in_danger: bool = false
	var is_in_warning: bool = false
	var rake_stuck: bool = false
	var rakes_broken: bool = false
	var man_way_open: bool = false
	var rake_speed: float = 100.0
	var jitter_offset: float = 0.0     # visual jitter when stuck (radians)

	const TUN_RADIUS: float = 120.0
	const RAKE_WIDTH: float = 4.0
	## Man way angle: bottom of the circle (PI/2 in Godot draw coords = down).
	const MAN_WAY_ANGLE: float = PI / 2.0
	const MAN_WAY_WIDTH: float = 36.0
	const MAN_WAY_DEPTH: float = 18.0

	func _draw() -> void:
		var center := size / 2.0

		# ── Grain fill (circle inside the tun) ──
		var grain_color := Color(0.55, 0.42, 0.22, 0.3).lerp(
			Color(0.72, 0.58, 0.30, 0.95), fill_ratio)
		draw_circle(center, TUN_RADIUS - 4.0, grain_color)

		# ── Warning zone arcs (yellow) — BOTH sides of diameter ──
		var warn_half := warning_fraction * PI  # half-arc in radians
		# Primary side (at man way)
		_draw_arc_filled(center, TUN_RADIUS - 4.0,
			MAN_WAY_ANGLE - warn_half, MAN_WAY_ANGLE + warn_half,
			Color(0.95, 0.85, 0.15, 0.25), 48)
		# Opposite side (180° from man way)
		var opp_angle := MAN_WAY_ANGLE + PI
		_draw_arc_filled(center, TUN_RADIUS - 4.0,
			opp_angle - warn_half, opp_angle + warn_half,
			Color(0.95, 0.85, 0.15, 0.25), 48)

		# ── Danger zone arcs (red) — BOTH sides ──
		var danger_half := danger_fraction * PI
		_draw_arc_filled(center, TUN_RADIUS - 4.0,
			MAN_WAY_ANGLE - danger_half, MAN_WAY_ANGLE + danger_half,
			Color(0.9, 0.15, 0.1, 0.35), 32)
		_draw_arc_filled(center, TUN_RADIUS - 4.0,
			opp_angle - danger_half, opp_angle + danger_half,
			Color(0.9, 0.15, 0.1, 0.35), 32)

		# ── Tun outline (thick dark circle) ──
		draw_arc(center, TUN_RADIUS, 0, TAU, 64,
			Color(0.15, 0.15, 0.15), 5.0, true)

		# ── Center hub ──
		draw_circle(center, 8.0, Color(0.3, 0.3, 0.32))
		draw_circle(center, 6.0, Color(0.45, 0.45, 0.48))

		# ── Man way rectangle ──
		var mw_dir := Vector2(cos(MAN_WAY_ANGLE), sin(MAN_WAY_ANGLE))
		var mw_perp := Vector2(-mw_dir.y, mw_dir.x)
		var mw_center := center + mw_dir * TUN_RADIUS
		var mw_color := Color(0.2, 0.2, 0.22) if not man_way_open else Color(0.4, 0.35, 0.2)
		# Draw as a rotated quad
		var hw := MAN_WAY_WIDTH / 2.0
		var hd := MAN_WAY_DEPTH / 2.0
		var corners: PackedVector2Array = PackedVector2Array([
			mw_center + mw_perp * hw - mw_dir * hd,
			mw_center + mw_perp * hw + mw_dir * hd,
			mw_center - mw_perp * hw + mw_dir * hd,
			mw_center - mw_perp * hw - mw_dir * hd,
		])
		draw_colored_polygon(corners, mw_color)
		# Man way outline
		for i in range(4):
			draw_line(corners[i], corners[(i + 1) % 4],
				Color(0.1, 0.1, 0.1), 2.0, true)

		# ── Rake arm — FULL DIAMETER (line through center, both sides) ──
		var draw_angle := rake_angle_rad + jitter_offset
		var arm_len := TUN_RADIUS - 8.0
		var rake_end_a := center + Vector2(cos(draw_angle), sin(draw_angle)) * arm_len
		var rake_end_b := center - Vector2(cos(draw_angle), sin(draw_angle)) * arm_len

		var rake_color: Color
		if rakes_broken:
			rake_color = Color(0.4, 0.15, 0.1)   # dark red — broken/dead
		elif rake_stuck:
			rake_color = Color(1.0, 0.2, 0.15)   # bright red when stuck
		elif is_in_danger:
			rake_color = Color(1.0, 0.3, 0.2)    # red in danger zone
		elif is_in_warning:
			rake_color = Color(0.95, 0.8, 0.15)  # yellow in warning zone
		elif rake_speed <= 0.0:
			rake_color = Color(0.5, 0.5, 0.55)   # grey when stopped
		else:
			rake_color = Color(0.2, 0.6, 1.0)    # blue normally

		# Draw the full diameter line
		draw_line(rake_end_a, rake_end_b, rake_color, RAKE_WIDTH, true)
		# Small circles at both ends
		draw_circle(rake_end_a, 5.0, rake_color)
		draw_circle(rake_end_b, 5.0, rake_color)

		# ── "MAN WAY" label ──
		if man_way_open:
			# Draw a small label near the man way
			var label_pos := mw_center + mw_dir * (MAN_WAY_DEPTH + 8.0) - Vector2(28, 6)
			draw_string(ThemeDB.fallback_font, label_pos, "MAN WAY",
				HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(0.8, 0.75, 0.5))

	## Draw a filled arc (pie slice) from start_angle to end_angle.
	func _draw_arc_filled(center: Vector2, radius: float,
			start_angle: float, end_angle: float, color: Color, segments: int) -> void:
		var points := PackedVector2Array()
		points.append(center)
		for i in range(segments + 1):
			var t := float(i) / float(segments)
			var angle := lerpf(start_angle, end_angle, t)
			points.append(center + Vector2(cos(angle), sin(angle)) * radius)
		if points.size() >= 3:
			draw_colored_polygon(points, color)

# ─── Difficulty Scaling ─────────────────────────────────────────────────────

func _effective_rake_cycle() -> float:
	return maxf(RAKE_CYCLE_SECONDS - (_days_waiting * 0.5), 1.8)

func _effective_danger_fraction() -> float:
	return minf(DANGER_WINDOW_FRACTION + (_days_waiting * 0.06), 0.44)

func _effective_warning_fraction() -> float:
	return minf(WARNING_WINDOW_FRACTION + (_days_waiting * 0.08), 0.55)

func _effective_stuck_mash_count() -> int:
	return mini(STUCK_MASH_COUNT + (_days_waiting * 4), 20)

## The "safe window" — how long the rake stays OUT of the danger zone per
## revolution.  This is the max time a player can hold [E] before the rake
## comes around and gets stuck.  Slower rakes = more time per pull.
##   safe_window = cycle_time * (1.0 - danger_fraction)
## When rakes are OFF (0%), we use a fixed cap (MAX_HOLD_RAKES_OFF).
func _effective_max_hold() -> float:
	if _rake_speed_pct <= 0.0:
		return MAX_HOLD_RAKES_OFF
	var speed_mult := _rake_speed_pct / 100.0
	var cycle_time := _effective_rake_cycle() / speed_mult
	var safe_fraction := 1.0 - _effective_danger_fraction()
	return cycle_time * safe_fraction

## Grain per second is calculated so that a PERFECT hold (full safe window)
## gives exactly the current max pull. Shorter holds = less grain.
## Formula: rate = (max_pull - MIN_PULL_LBS) / safe_window
func _effective_grain_per_second() -> float:
	var max_pull := _effective_max_pull()
	var max_hold := _effective_max_hold()
	var rate := (max_pull - MIN_PULL_LBS) / max_hold
	return maxf(rate, 1.0)  # floor so it never feels completely stuck

## Max pull scales with fill: 25 lbs when full → 10 lbs when nearly empty.
func _effective_max_pull() -> float:
	var fill_ratio := _get_fill_ratio()
	var base := lerpf(MAX_PULL_EMPTY, MAX_PULL_FULL, fill_ratio)
	# Overnight penalty: each day reduces by 15%
	if _days_waiting > 0:
		base *= maxf(1.0 - (_days_waiting * 0.15), 0.5)
	return base

## Passive grain per rotation scales with fill level.
## Speed does NOT reduce per-rotation amount — it just means fewer rotations.
## Returns 0 if rakes are broken or stopped (e-stop).
func _effective_passive_grain() -> float:
	if _rakes_broken or _rake_speed_pct <= 0.0:
		return 0.0
	var fill_ratio := _get_fill_ratio()
	var base := lerpf(PASSIVE_GRAIN_MIN, PASSIVE_GRAIN_MAX, fill_ratio)
	if _days_waiting > 0:
		base *= maxf(1.0 - (_days_waiting * 0.25), 0.3)
	return maxf(base, 0.0)

func _get_fill_ratio() -> float:
	if _total_grain_lbs <= 0.0:
		return 0.0
	return clampf((_total_grain_lbs - _grain_removed_lbs) / _total_grain_lbs, 0.0, 1.0)

# ─── READY ───────────────────────────────────────────────────────────────────

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()

func _build_ui() -> void:
	# ── Dimmed fullscreen background ──
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	# ── Main panel ──
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(740, 580)
	_panel.anchor_left = 0.5;  _panel.anchor_right = 0.5
	_panel.anchor_top = 0.5;   _panel.anchor_bottom = 0.5
	_panel.offset_left = -370;  _panel.offset_right = 370
	_panel.offset_top = -290;   _panel.offset_bottom = 290
	add_child(_panel)

	var main_hbox := HBoxContainer.new()
	main_hbox.add_theme_constant_override("separation", 16)
	_panel.add_child(main_hbox)

	# ═══════════════════════════════════════════════════════════════════════
	# LEFT COLUMN: Vertical grain bar + labels
	# ═══════════════════════════════════════════════════════════════════════
	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 4)
	left_col.custom_minimum_size = Vector2(75, 0)
	main_hbox.add_child(left_col)

	var grain_title := Label.new()
	grain_title.text = "MASH\nTUN"
	grain_title.add_theme_font_size_override("font_size", 11)
	grain_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	grain_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(grain_title)

	# Vertical grain bar — custom ColorRect that fills from bottom to top.
	# We use a Control as the frame, and a ColorRect inside that anchors to
	# the BOTTOM and resizes upward based on fill ratio.
	_grain_bar_frame = Control.new()
	_grain_bar_frame.custom_minimum_size = Vector2(55, 0)
	_grain_bar_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_child(_grain_bar_frame)

	# Dark background behind the bar
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(0.12, 0.12, 0.14, 1.0)
	bar_bg.anchor_right = 1.0;  bar_bg.anchor_bottom = 1.0
	_grain_bar_frame.add_child(bar_bg)

	# The fill rect — anchored to bottom, grows upward
	_grain_bar = ColorRect.new()
	_grain_bar.color = Color(0.72, 0.55, 0.25, 1.0)  # warm grain color
	# Anchor to full width, bottom of parent
	_grain_bar.anchor_left = 0.0
	_grain_bar.anchor_right = 1.0
	_grain_bar.anchor_top = 0.0    # will be set dynamically (0.0 = full, 1.0 = empty)
	_grain_bar.anchor_bottom = 1.0
	_grain_bar.offset_left = 2;  _grain_bar.offset_right = -2  # small inset
	_grain_bar.offset_top = 0;   _grain_bar.offset_bottom = -2
	_grain_bar_frame.add_child(_grain_bar)

	# Outline around the bar frame (using a StyleBoxFlat)
	var outline_style := StyleBoxFlat.new()
	outline_style.bg_color = Color(0, 0, 0, 0)  # transparent fill
	outline_style.border_color = Color(0.45, 0.4, 0.3, 0.8)
	outline_style.set_border_width_all(2)
	var outline_panel := Panel.new()
	outline_panel.add_theme_stylebox_override("panel", outline_style)
	outline_panel.anchor_right = 1.0; outline_panel.anchor_bottom = 1.0
	outline_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grain_bar_frame.add_child(outline_panel)

	_grain_label = Label.new()
	_grain_label.text = "0 lbs"
	_grain_label.add_theme_font_size_override("font_size", 11)
	_grain_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	_grain_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_grain_label)

	_passive_label = Label.new()
	_passive_label.text = ""
	_passive_label.add_theme_font_size_override("font_size", 10)
	_passive_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	_passive_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_passive_label)

	_max_pull_label = Label.new()
	_max_pull_label.text = ""
	_max_pull_label.add_theme_font_size_override("font_size", 10)
	_max_pull_label.add_theme_color_override("font_color", Color(0.6, 0.75, 0.9))
	_max_pull_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_max_pull_label)

	# ═══════════════════════════════════════════════════════════════════════
	# CENTER: Top-down mash tun visual
	# ═══════════════════════════════════════════════════════════════════════
	var center_col := VBoxContainer.new()
	center_col.add_theme_constant_override("separation", 4)
	center_col.custom_minimum_size = Vector2(280, 0)
	main_hbox.add_child(center_col)

	_mash_tun_visual = MashTunDraw.new()
	_mash_tun_visual.custom_minimum_size = Vector2(280, 280)
	_mash_tun_visual.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_col.add_child(_mash_tun_visual)

	# Danger indicator text below the visual
	_danger_indicator = Label.new()
	_danger_indicator.text = "SAFE"
	_danger_indicator.add_theme_font_size_override("font_size", 15)
	_danger_indicator.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	_danger_indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_danger_indicator)

	# ═══════════════════════════════════════════════════════════════════════
	# RIGHT COLUMN: Controls, info, buttons
	# ═══════════════════════════════════════════════════════════════════════
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 5)
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_hbox.add_child(right_col)

	# Title
	_title_label = Label.new()
	_title_label.text = "GRAIN OUT"
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_col.add_child(_title_label)

	_phase_label = Label.new()
	_phase_label.text = "Open the man way to begin"
	_phase_label.add_theme_font_size_override("font_size", 13)
	_phase_label.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_col.add_child(_phase_label)

	right_col.add_child(HSeparator.new())

	# ── Rake Speed Slider ──
	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 6)
	right_col.add_child(speed_row)

	var speed_lbl := Label.new()
	speed_lbl.text = "Speed:"
	speed_lbl.add_theme_font_size_override("font_size", 12)
	speed_lbl.custom_minimum_size = Vector2(48, 0)
	speed_row.add_child(speed_lbl)

	_rake_speed_slider = HSlider.new()
	_rake_speed_slider.min_value = 0.0
	_rake_speed_slider.max_value = 100.0
	_rake_speed_slider.step = 25.0  # discrete steps: 0, 25, 50, 75, 100
	_rake_speed_slider.value = 100.0
	_rake_speed_slider.tick_count = 5  # show tick marks at each step
	_rake_speed_slider.ticks_on_borders = true
	_rake_speed_slider.custom_minimum_size = Vector2(0, 24)
	_rake_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rake_speed_slider.value_changed.connect(_on_rake_speed_changed)
	speed_row.add_child(_rake_speed_slider)

	_rake_speed_label = Label.new()
	_rake_speed_label.text = "100%"
	_rake_speed_label.add_theme_font_size_override("font_size", 13)
	_rake_speed_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	_rake_speed_label.custom_minimum_size = Vector2(42, 0)
	_rake_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	speed_row.add_child(_rake_speed_label)

	_rake_status_label = Label.new()
	_rake_status_label.text = "Rakes: 100%"
	_rake_status_label.add_theme_font_size_override("font_size", 12)
	_rake_status_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	_rake_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_col.add_child(_rake_status_label)

	# Speed warning (only visible when overnight grain + wrong speed)
	_speed_warning_label = Label.new()
	_speed_warning_label.text = "Grain dried overnight — rakes must be at 100%!"
	_speed_warning_label.add_theme_font_size_override("font_size", 11)
	_speed_warning_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.2))
	_speed_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_speed_warning_label.visible = false
	right_col.add_child(_speed_warning_label)

	# ── Container progress ──
	right_col.add_child(HSeparator.new())

	var cont_row := HBoxContainer.new()
	cont_row.add_theme_constant_override("separation", 6)
	right_col.add_child(cont_row)

	_container_label = Label.new()
	_container_label.text = "Container:"
	_container_label.add_theme_font_size_override("font_size", 12)
	_container_label.custom_minimum_size = Vector2(72, 0)
	cont_row.add_child(_container_label)

	_container_bar = ProgressBar.new()
	_container_bar.custom_minimum_size = Vector2(0, 22)
	_container_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_container_bar.show_percentage = false
	cont_row.add_child(_container_bar)

	# ── Stuck / status labels ──
	_stuck_label = Label.new()
	_stuck_label.text = ""
	_stuck_label.add_theme_font_size_override("font_size", 15)
	_stuck_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	_stuck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stuck_label.visible = false
	right_col.add_child(_stuck_label)

	_stuck_progress_label = Label.new()
	_stuck_progress_label.text = ""
	_stuck_progress_label.add_theme_font_size_override("font_size", 13)
	_stuck_progress_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.3))
	_stuck_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stuck_progress_label.visible = false
	right_col.add_child(_stuck_progress_label)

	right_col.add_child(HSeparator.new())

	# ── Instruction ──
	_instruction_label = Label.new()
	_instruction_label.text = "Press [E] to open the mash side man way."
	_instruction_label.add_theme_font_size_override("font_size", 13)
	_instruction_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	_instruction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_instruction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_col.add_child(_instruction_label)

	# ── Buttons ──
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 8)
	right_col.add_child(btn_row)

	_open_manway_button = Button.new()
	_open_manway_button.text = "Open Man Way [E]"
	_open_manway_button.custom_minimum_size = Vector2(170, 40)
	_open_manway_button.pressed.connect(_on_open_manway)
	btn_row.add_child(_open_manway_button)

	_pull_button = Button.new()
	_pull_button.text = "Hold [E] to Rake"
	_pull_button.custom_minimum_size = Vector2(170, 44)
	_pull_button.visible = false
	_pull_button.pressed.connect(_on_pull_pressed)
	btn_row.add_child(_pull_button)

	var btn_row2 := HBoxContainer.new()
	btn_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row2.add_theme_constant_override("separation", 8)
	right_col.add_child(btn_row2)

	_swap_container_button = Button.new()
	_swap_container_button.text = "Swap Container [E]"
	_swap_container_button.custom_minimum_size = Vector2(170, 40)
	_swap_container_button.visible = false
	_swap_container_button.pressed.connect(_on_swap_container)
	btn_row2.add_child(_swap_container_button)

	_emergency_stop_button = Button.new()
	_emergency_stop_button.text = "EMERGENCY STOP"
	_emergency_stop_button.custom_minimum_size = Vector2(170, 44)
	_emergency_stop_button.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	_emergency_stop_button.visible = false
	_emergency_stop_button.pressed.connect(_on_emergency_stop)
	btn_row2.add_child(_emergency_stop_button)

	_close_button = Button.new()
	_close_button.text = "Cancel"
	_close_button.custom_minimum_size = Vector2(80, 34)
	_close_button.pressed.connect(_on_close)
	btn_row2.add_child(_close_button)

# ─── PUBLIC API ──────────────────────────────────────────────────────────────

func start(grain_lbs: float, container_key: String = "drum_55gal",
		bbl_size: int = 5, days_waiting: int = 0) -> void:
	_total_grain_lbs = grain_lbs
	_grain_removed_lbs = 0.0
	_grain_spilled_lbs = 0.0
	_container_type = container_key
	_container_fill_lbs = 0.0
	_containers_used = 0
	_drums_on_pallet = 0
	_stuck_count = 0
	_stuck_mash_presses = 0
	_size_bbl = bbl_size
	_days_waiting = days_waiting
	_rake_speed_pct = 100.0
	_pulling = false
	_hold_time = 0.0
	_current_pull_lbs = 0.0
	_cooldown_timer = 0.0
	_rake_cycle_pos = 0.0
	_prev_cycle_pos = 0.0
	_phase = Phase.MAN_WAY_CLOSED

	# Init UI — grain bar starts full (anchor_top = 0.0)
	_grain_bar.anchor_top = 0.0
	_update_grain_display()

	var cap = CONTAINER_CAPACITY.get(_container_type, 105.0)
	_container_bar.max_value = cap
	_container_bar.value = 0.0
	_container_label.text = "%s:" % CONTAINER_NAMES.get(_container_type, "Container")

	_rake_speed_slider.value = 100.0

	get_tree().paused = true

	if _days_waiting > 0:
		_title_label.text = "GRAIN OUT — %d DAY(S) OLD!" % _days_waiting
		_title_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.2))
		_phase_label.text = "Grain dried and caked on — harder!"
		_phase_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.3))

	print("[GrainOutMinigame] Started: %.1f lbs, container=%s, bbl=%d, days=%d" % [
		grain_lbs, container_key, bbl_size, days_waiting])

# ─── MAN WAY ─────────────────────────────────────────────────────────────────

func _on_open_manway() -> void:
	if _phase != Phase.MAN_WAY_CLOSED:
		return
	_phase = Phase.RAKING
	if _days_waiting > 0:
		_phase_label.text = "Man way OPEN — caked grain!"
		_phase_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.2))
		_instruction_label.text = "Dried overnight — slower pulls, faster rakes!"
	else:
		_phase_label.text = "Man way OPEN — rake it out!"
		_instruction_label.text = "Hold [E] to pull grain. Watch the rake arm!"
	_open_manway_button.visible = false
	_pull_button.visible = true
	_emergency_stop_button.visible = true
	_rake_speed_slider.editable = (_days_waiting <= 0)
	_update_rake_status()
	_update_info_labels()
	# Update the visual to show man way open
	if _mash_tun_visual is MashTunDraw:
		(_mash_tun_visual as MashTunDraw).man_way_open = true

# ─── RAKE PULL ───────────────────────────────────────────────────────────────

func _on_pull_pressed() -> void:
	_start_pull()

func _start_pull() -> void:
	if _phase != Phase.RAKING and _phase != Phase.BROKEN:
		return
	if _pulling or _cooldown_timer > 0.0:
		return
	_pulling = true
	_hold_time = 0.0
	_current_pull_lbs = MIN_PULL_LBS
	_pull_button.disabled = true
	_instruction_label.text = "Holding... release [E]!  (%.1f lbs)" % _current_pull_lbs

func _update_hold(delta: float) -> void:
	_hold_time += delta
	var max_pull = _effective_max_pull()
	_current_pull_lbs = clampf(
		MIN_PULL_LBS + _hold_time * _effective_grain_per_second(),
		MIN_PULL_LBS, max_pull)
	_instruction_label.text = "Holding... release [E]!  (%.1f / %.0f lbs)" % [
		_current_pull_lbs, max_pull]
	if _hold_time >= _effective_max_hold():
		_complete_pull()

func _complete_pull() -> void:
	var pulled = _current_pull_lbs
	_pulling = false
	_hold_time = 0.0
	_current_pull_lbs = 0.0
	_cooldown_timer = PULL_COOLDOWN
	_pull_button.disabled = false

	_add_grain_to_container(pulled)

	if _grain_removed_lbs >= _total_grain_lbs:
		_on_grain_out_complete()
		return
	var cap = CONTAINER_CAPACITY.get(_container_type, 105.0)
	if _container_fill_lbs >= cap:
		_on_container_full()
		return
	_instruction_label.text = "Pulled %.1f lbs! Hold [E] again." % pulled
	_update_info_labels()

func _add_grain_to_container(lbs: float) -> void:
	var cap = CONTAINER_CAPACITY.get(_container_type, 105.0)
	var space = cap - _container_fill_lbs
	var remaining = _total_grain_lbs - _grain_removed_lbs
	var handled = min(lbs, remaining)          # grain actually leaving the tun
	var into_container = min(handled, space)   # what the container can hold
	var spilled = handled - into_container      # overflow → onto the floor
	if handled <= 0.0:
		return
	_grain_removed_lbs += handled
	_container_fill_lbs += into_container
	_grain_spilled_lbs += spilled
	if spilled > 0.0:
		print("[GrainOutMinigame] Container full — %.1f lbs of grain on the floor!" % spilled)
	_update_grain_display()
	_update_container_display()

# ─── PASSIVE GRAIN ───────────────────────────────────────────────────────────

func _on_passive_grain_drop() -> void:
	if _phase == Phase.COMPLETE or _phase == Phase.MAN_WAY_CLOSED:
		return
	if _phase == Phase.SWAPPING_CONTAINER:
		return
	_add_grain_to_container(_effective_passive_grain())
	_update_info_labels()
	if _grain_removed_lbs >= _total_grain_lbs:
		_on_grain_out_complete()
		return
	var cap = CONTAINER_CAPACITY.get(_container_type, 105.0)
	if _container_fill_lbs >= cap and _phase == Phase.RAKING:
		_on_container_full()

# ─── STUCK RAKE ──────────────────────────────────────────────────────────────

func _on_rake_stuck() -> void:
	_phase = Phase.STUCK
	_pulling = false
	_hold_time = 0.0
	_current_pull_lbs = 0.0
	_stuck_count += 1
	_stuck_mash_presses = 0
	_stuck_speed_pct = _rake_speed_pct  # remember speed for creep calculation
	_stuck_jitter_timer = 0.0
	_stuck_jitter = 0.0
	_pull_button.visible = false
	_pull_button.disabled = true
	_rake_speed_slider.editable = false
	_stuck_label.text = "RAKE STUCK! Free it before the other arm hits danger!"
	_stuck_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	_stuck_label.visible = true
	_update_stuck_progress()
	_stuck_progress_label.visible = true
	_instruction_label.text = "Mash [E] FAST! Rakes will break if the other side hits danger!"
	# Update visual
	if _mash_tun_visual is MashTunDraw:
		(_mash_tun_visual as MashTunDraw).rake_stuck = true
	rake_stuck.emit()


## Called when the opposite end of the diameter enters the danger zone while stuck.
## The rakes are BROKEN — player must finish graining out manually (no passive grain).
## Rakes must be repaired (minigame + parts cost) before brewing again.
func _on_rakes_broken() -> void:
	_phase = Phase.BROKEN
	_rakes_broken = true
	_rake_speed_pct = 0.0
	_rake_speed_slider.value = 0.0
	_rake_speed_slider.editable = false
	_stuck_jitter = 0.0

	# Update visuals
	if _mash_tun_visual is MashTunDraw:
		var vis := _mash_tun_visual as MashTunDraw
		vis.rake_stuck = false
		vis.rakes_broken = true

	# UI feedback
	_stuck_label.text = "RAKES BROKEN!"
	_stuck_label.add_theme_color_override("font_color", Color(1.0, 0.1, 0.05))
	_stuck_label.visible = true
	_stuck_progress_label.text = "No passive grain — manual pulls only."
	_stuck_progress_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.15))
	_stuck_progress_label.visible = true
	_phase_label.text = "RAKES BROKEN — Finish manually!"
	_phase_label.add_theme_color_override("font_color", Color(1.0, 0.2, 0.1))
	_instruction_label.text = "Hold [E] to pull grain. No rakes to help you."
	_rake_status_label.text = "Rakes: BROKEN"
	_rake_status_label.add_theme_color_override("font_color", Color(1.0, 0.1, 0.05))
	_rake_speed_label.text = "X"
	_rake_speed_label.add_theme_color_override("font_color", Color(1.0, 0.1, 0.05))

	# Re-show pull button so player can still manually grain out
	_pull_button.visible = true
	_pull_button.disabled = false

	print("[GrainOutMinigame] RAKES BROKEN — motor forced other arm into danger zone.")

func _on_stuck_mash_e() -> void:
	if _phase != Phase.STUCK:
		return
	_stuck_mash_presses += 1
	_update_stuck_progress()
	if _stuck_mash_presses >= _effective_stuck_mash_count():
		_phase = Phase.RAKING
		_stuck_jitter = 0.0
		_stuck_jitter_timer = 0.0
		_stuck_label.text = "Rake freed!"
		_stuck_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
		_stuck_progress_label.visible = false
		_pull_button.visible = true
		_pull_button.disabled = false
		# If overnight, keep slider locked to 100%
		_rake_speed_slider.editable = (_days_waiting <= 0)
		if _days_waiting > 0:
			_rake_speed_pct = 100.0
			_rake_speed_slider.value = 100.0
		_instruction_label.text = "Freed! Hold [E] to keep pulling."
		_update_rake_status()
		if _mash_tun_visual is MashTunDraw:
			(_mash_tun_visual as MashTunDraw).rake_stuck = false
		rake_freed.emit()

func _update_stuck_progress() -> void:
	var total = _effective_stuck_mash_count()
	var left = total - _stuck_mash_presses
	var bar = ""
	for i in range(total):
		bar += "|" if i < _stuck_mash_presses else "."
	_stuck_progress_label.text = "[%s]  %d more" % [bar, left]

# ─── EMERGENCY STOP ──────────────────────────────────────────────────────────

## Immediately kills the rakes. Prevents a break if hit while stuck.
## After e-stop, rakes stay off for the rest of the grain out — player must
## finish manually with zero passive grain (same as broken, but rakes aren't
## damaged and don't need repair).
func _on_emergency_stop() -> void:
	_rake_speed_pct = 0.0
	_rake_speed_slider.value = 0.0
	_rake_speed_slider.editable = false
	_emergency_stop_button.visible = false

	# If we were STUCK, the e-stop freed the situation (no break).
	if _phase == Phase.STUCK:
		_phase = Phase.RAKING
		_stuck_jitter = 0.0
		_stuck_jitter_timer = 0.0
		_stuck_label.text = "E-STOP — Rakes off, no damage!"
		_stuck_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2))
		_stuck_label.visible = true
		_stuck_progress_label.visible = false
		if _mash_tun_visual is MashTunDraw:
			(_mash_tun_visual as MashTunDraw).rake_stuck = false
		_pull_button.visible = true
		_pull_button.disabled = false
	else:
		_stuck_label.text = "E-STOP — Rakes off"
		_stuck_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2))
		_stuck_label.visible = true

	_phase_label.text = "Rakes stopped — manual pulls only"
	_phase_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2))
	_instruction_label.text = "No passive grain. Hold [E] to pull manually."
	_rake_status_label.text = "Rakes: E-STOP"
	_rake_status_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.1))
	_rake_speed_label.text = "OFF"
	_rake_speed_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.1))
	_update_info_labels()

# ─── RAKE SPEED ──────────────────────────────────────────────────────────────

func _on_rake_speed_changed(value: float) -> void:
	if _phase == Phase.STUCK:
		_rake_speed_slider.value = _rake_speed_pct
		return

	# Overnight grain: rakes MUST be at 100% — dried grain won't move slower
	if _days_waiting > 0 and int(value) != 100:
		_rake_speed_slider.value = 100.0
		_speed_warning_label.visible = true
		return

	_speed_warning_label.visible = false
	_rake_speed_pct = value
	_rake_speed_label.text = "%d%%" % int(value)
	_update_rake_status()
	_update_info_labels()

# ─── CONTAINER ───────────────────────────────────────────────────────────────

func _on_container_full() -> void:
	_phase = Phase.SWAPPING_CONTAINER
	_containers_used += 1
	_pull_button.visible = false
	_rake_speed_slider.editable = false
	_swap_container_button.visible = true
	var cname = CONTAINER_NAMES.get(_container_type, "Container")
	if _container_type == "drum_55gal":
		_drums_on_pallet += 1
		if _drums_on_pallet >= DRUMS_PER_PALLET:
			_instruction_label.text = "%s full! Pallet %d/%d. [E] swap pallet." % [
				cname, _drums_on_pallet, DRUMS_PER_PALLET]
		else:
			_instruction_label.text = "%s #%d full (%d/%d). [E] next drum." % [
				cname, _drums_on_pallet, _drums_on_pallet, DRUMS_PER_PALLET]
	else:
		_instruction_label.text = "%s full! [E] to swap." % cname
	_phase_label.text = "Container Full — [E] to Swap"
	container_full.emit(_container_type)

func _on_swap_container() -> void:
	if _phase != Phase.SWAPPING_CONTAINER:
		return
	if _container_type == "drum_55gal" and _drums_on_pallet >= DRUMS_PER_PALLET:
		_drums_on_pallet = 0
	_container_fill_lbs = 0.0
	_update_container_display()
	# Return to BROKEN if rakes were broken, otherwise normal RAKING
	if _rakes_broken:
		_phase = Phase.BROKEN
		_swap_container_button.visible = false
		_pull_button.visible = true
		_rake_speed_slider.editable = false
		_phase_label.text = "RAKES BROKEN — manual pulls only"
		_phase_label.add_theme_color_override("font_color", Color(1.0, 0.2, 0.1))
		_instruction_label.text = "Fresh container. Hold [E] to pull."
	else:
		_phase = Phase.RAKING
		_swap_container_button.visible = false
		_pull_button.visible = true
		_rake_speed_slider.editable = (_days_waiting <= 0)
		_phase_label.text = "Man way OPEN — rake it out!"
		_instruction_label.text = "Fresh container. Hold [E] to rake!"
	_stuck_label.visible = false

# ─── COMPLETION ──────────────────────────────────────────────────────────────

func _on_grain_out_complete() -> void:
	_phase = Phase.COMPLETE
	_pull_button.visible = false
	_swap_container_button.visible = false
	_emergency_stop_button.visible = false
	_stuck_progress_label.visible = false
	_rake_speed_pct = 0.0
	_rake_speed_slider.value = 0.0
	_rake_speed_slider.editable = false

	_phase_label.text = "GRAIN OUT COMPLETE!"
	_phase_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))

	var grade: String;  var col: Color
	if _stuck_count == 0:
		grade = "Clean run!";  col = Color(0.4, 1.0, 0.4)
	elif _stuck_count <= 2:
		grade = "%d stuck rake(s)" % _stuck_count;  col = Color(1.0, 0.9, 0.3)
	else:
		grade = "Rough — %d stuck" % _stuck_count;  col = Color(1.0, 0.5, 0.3)

	_stuck_label.text = grade
	_stuck_label.add_theme_color_override("font_color", col)
	_stuck_label.visible = true
	_instruction_label.text = "Clean! %d container(s). [E] to finish." % _containers_used
	_close_button.text = "Done [E]"
	_update_grain_display()
	_update_container_display()

	grain_out_complete.emit({
		"stuck_count": _stuck_count,
		"containers_used": _containers_used,
		"container_type": _container_type,
		"total_grain_lbs": _total_grain_lbs,
		"rakes_broken": _rakes_broken,
		"grain_spilled_lbs": _grain_spilled_lbs,
	})

# ─── FRAME UPDATE ────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _phase == Phase.COMPLETE or _phase == Phase.MAN_WAY_CLOSED:
		_sync_visual()
		return

	# ── BROKEN: rakes are dead, no rotation, manual pulls only ──
	if _phase == Phase.BROKEN:
		_sync_visual()
		_update_danger_indicator()
		# Handle active hold (manual pulls still work)
		if _pulling:
			if Input.is_action_pressed("interact"):
				_update_hold(delta)
			else:
				_complete_pull()
		if _cooldown_timer > 0.0:
			_cooldown_timer -= delta
			if _cooldown_timer <= 0.0:
				_cooldown_timer = 0.0
		return

	# ── STUCK: rake creeps forward slowly, jitters, check for break ──
	if _phase == Phase.STUCK:
		# Creep the rake forward slowly (motor is straining)
		var creep_speed := (_stuck_speed_pct / 100.0) * STUCK_CREEP_FRACTION
		_rake_cycle_pos += (delta / _effective_rake_cycle()) * creep_speed
		if _rake_cycle_pos >= 1.0:
			_rake_cycle_pos -= 1.0

		# Jitter — rapid small oscillation to look like it's struggling
		_stuck_jitter_timer += delta * 18.0
		_stuck_jitter = sin(_stuck_jitter_timer) * 0.04  # ~2.3 degrees

		# Check if the OPPOSITE end of the diameter has entered the danger zone.
		# The opposite end is at cycle_pos + 0.5.
		var opposite_pos := fmod(_rake_cycle_pos + 0.5, 1.0)
		var danger_half := _effective_danger_fraction() / 2.0
		if opposite_pos >= (0.5 - danger_half) and opposite_pos <= (0.5 + danger_half):
			_on_rakes_broken()

		_sync_visual()
		_update_danger_indicator()
		return

	# ── Normal: Advance rake rotation ──
	if _rake_speed_pct > 0.0 and not _rakes_broken:
		var speed_mult = _rake_speed_pct / 100.0
		_prev_cycle_pos = _rake_cycle_pos
		_rake_cycle_pos += (delta / _effective_rake_cycle()) * speed_mult
		if _rake_cycle_pos >= 1.0:
			_rake_cycle_pos -= 1.0
		# Passive grain check — each arm passing the man way dumps grain.
		# Primary arm passes at cycle_pos 0.5, opposite arm at 0.0 (wrapped).
		var pass_offset = _effective_danger_fraction() / 2.0
		var pass_a = 0.5 + pass_offset  # primary arm exits man way
		var pass_b = pass_offset         # opposite arm exits man way (0.0 + offset)

		# Primary arm
		if _prev_cycle_pos < pass_a and _rake_cycle_pos >= pass_a:
			_on_passive_grain_drop()
		# Opposite arm (handle wrap-around: prev near 1.0, current near 0.0)
		if _prev_cycle_pos > 0.5:
			# no wrap this frame for opposite arm
			if _rake_cycle_pos >= pass_b and _prev_cycle_pos < pass_b:
				_on_passive_grain_drop()
		else:
			if _prev_cycle_pos < pass_b and _rake_cycle_pos >= pass_b:
				_on_passive_grain_drop()

	# ── Handle active hold ──
	if _pulling:
		if Input.is_action_pressed("interact"):
			_update_hold(delta)
		else:
			_complete_pull()
		if _pulling and _rake_speed_pct > 0.0 and _is_in_danger_zone():
			_on_rake_stuck()
			_sync_visual()
			return

	# ── Pull cooldown ──
	if _cooldown_timer > 0.0:
		_cooldown_timer -= delta
		if _cooldown_timer <= 0.0:
			_cooldown_timer = 0.0

	# ── Sync the visual every frame ──
	_sync_visual()
	_update_danger_indicator()

# ─── INPUT ───────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if not event.is_action("interact"):
		return
	if event.is_pressed() and not event.is_echo():
		match _phase:
			Phase.MAN_WAY_CLOSED:
				_on_open_manway();  get_viewport().set_input_as_handled()
			Phase.RAKING:
				_start_pull();  get_viewport().set_input_as_handled()
			Phase.STUCK:
				_on_stuck_mash_e();  get_viewport().set_input_as_handled()
			Phase.BROKEN:
				_start_pull();  get_viewport().set_input_as_handled()
			Phase.SWAPPING_CONTAINER:
				_on_swap_container();  get_viewport().set_input_as_handled()
			Phase.COMPLETE:
				_on_close();  get_viewport().set_input_as_handled()

# ─── DANGER ZONE ─────────────────────────────────────────────────────────────

## Check BOTH ends of the diameter — either side in the danger zone = stuck.
func _is_in_danger_zone() -> bool:
	var half = _effective_danger_fraction() / 2.0
	# Primary end
	var primary_in = _rake_cycle_pos >= (0.5 - half) and _rake_cycle_pos <= (0.5 + half)
	# Opposite end (180° away)
	var opposite_pos = fmod(_rake_cycle_pos + 0.5, 1.0)
	var opposite_in = opposite_pos >= (0.5 - half) and opposite_pos <= (0.5 + half)
	return primary_in or opposite_in

## Check BOTH ends for warning zone too.
func _is_in_warning_zone() -> bool:
	var half = _effective_warning_fraction() / 2.0
	var primary_in = _rake_cycle_pos >= (0.5 - half) and _rake_cycle_pos <= (0.5 + half)
	var opposite_pos = fmod(_rake_cycle_pos + 0.5, 1.0)
	var opposite_in = opposite_pos >= (0.5 - half) and opposite_pos <= (0.5 + half)
	return primary_in or opposite_in

# ─── SYNC VISUAL ─────────────────────────────────────────────────────────────

func _sync_visual() -> void:
	if not (_mash_tun_visual is MashTunDraw):
		return
	var vis := _mash_tun_visual as MashTunDraw
	# Convert cycle position to radians.
	# cycle_pos 0.5 = man way (PI/2 in draw coords = bottom).
	vis.rake_angle_rad = (_rake_cycle_pos * TAU) - (PI / 2.0)
	vis.fill_ratio = _get_fill_ratio()
	vis.danger_fraction = _effective_danger_fraction()
	vis.warning_fraction = _effective_warning_fraction()
	vis.is_in_danger = _is_in_danger_zone()
	vis.is_in_warning = _is_in_warning_zone() and not _is_in_danger_zone()
	vis.rake_speed = _rake_speed_pct
	vis.rakes_broken = _rakes_broken
	vis.jitter_offset = _stuck_jitter
	vis.queue_redraw()

# ─── UI UPDATES ──────────────────────────────────────────────────────────────

func _update_grain_display() -> void:
	var remaining = max(_total_grain_lbs - _grain_removed_lbs, 0.0)
	var pct = 0
	if _total_grain_lbs > 0.0:
		pct = int((remaining / _total_grain_lbs) * 100.0)
	_grain_label.text = "%.0f lbs\n%d%%" % [remaining, pct]

	# Update vertical bar: anchor_top controls how much is filled.
	# anchor_top = 0.0 means full (bar fills entire height from bottom).
	# anchor_top = 1.0 means empty (bar has zero height).
	var fill_ratio := _get_fill_ratio()
	_grain_bar.anchor_top = 1.0 - fill_ratio  # full = top at 0, empty = top at 1

	# Color shifts from warm grain (full) to dull empty
	_grain_bar.color = Color(0.72, 0.55, 0.25, 1.0).lerp(
		Color(0.45, 0.35, 0.2, 0.8), 1.0 - fill_ratio)

func _update_container_display() -> void:
	_container_bar.value = _container_fill_lbs
	var cname = CONTAINER_NAMES.get(_container_type, "Container")
	if _container_type == "drum_55gal":
		_container_label.text = "%s (%d/%d):" % [cname, _drums_on_pallet, DRUMS_PER_PALLET]
	else:
		_container_label.text = "%s:" % cname

func _update_danger_indicator() -> void:
	if _rake_speed_pct <= 0.0:
		_danger_indicator.text = "RAKES OFF — Safe"
		_danger_indicator.add_theme_color_override("font_color", Color(0.5, 0.7, 1.0))
	elif _is_in_danger_zone():
		_danger_indicator.text = "!! DANGER !!"
		_danger_indicator.add_theme_color_override("font_color", Color(1.0, 0.3, 0.2))
	elif _is_in_warning_zone():
		_danger_indicator.text = "CAUTION — Rake approaching"
		_danger_indicator.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
	else:
		_danger_indicator.text = "SAFE — Hold [E] to pull"
		_danger_indicator.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))

func _update_rake_status() -> void:
	var s = int(_rake_speed_pct)
	if s <= 0:
		_rake_status_label.text = "Rakes: OFF"
		_rake_status_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
		_rake_speed_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	elif s < 30:
		_rake_status_label.text = "Rakes: SLOW (%d%%)" % s
		_rake_status_label.add_theme_color_override("font_color", Color(0.5, 0.7, 1.0))
		_rake_speed_label.add_theme_color_override("font_color", Color(0.5, 0.7, 1.0))
	elif s < 70:
		_rake_status_label.text = "Rakes: MEDIUM (%d%%)" % s
		_rake_status_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		_rake_speed_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
	else:
		_rake_status_label.text = "Rakes: FAST (%d%%)" % s
		_rake_status_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
		_rake_speed_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	_rake_speed_label.text = "%d%%" % s

func _update_info_labels() -> void:
	if _passive_label:
		var pg = _effective_passive_grain()
		_passive_label.text = "%.1f lbs/arm" % pg if pg > 0.0 else "0 lbs/arm"
	if _max_pull_label:
		var mh = _effective_max_hold()
		_max_pull_label.text = "Max: %.0f lbs (%.1fs)" % [_effective_max_pull(), mh]

# ─── CLOSE ───────────────────────────────────────────────────────────────────

func _on_close() -> void:
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()
                                                                                                                                      