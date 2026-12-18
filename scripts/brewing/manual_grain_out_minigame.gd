# manual_grain_out_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# MANUAL grain-out mini-game — for the 5 BBL nano brewhouse ONLY.
#
# The 5 BBL rig has NO mechanical rake arms. There is no motor spinning a rake
# through the mash, so there is NOTHING to get the garden rake stuck on. It is
# just the player, a hand rake, and their own two arms.
#
# TOP-DOWN MASH TUN VIEW:
#   The player sees the mash tun from above — a circle of spent grain with the
#   man way door on the near edge.  A hand rake reaches in from the man way.
#
#   Core loop — PACE YOURSELF:
#     - Open the man way [E]
#     - HOLD [E] to rake grain toward the man way and out into the container.
#     - Raking is physical labor: it burns STAMINA.  Raking hard drains your
#       arms; the harder you go the slower each stroke pulls.
#     - RELEASE [E] to catch your breath — stamina recovers.
#     - Gas out completely and you're WINDED: the rake stops and the stamina bar
#       flashes until it's back to 70% — the window stays open, just wait.
#   The efficient run is rhythmic bursts + short rests, NOT mashing the button.
#
#   Dried-on grain (left overnight) rakes slower and tires you faster.
#
#   NO rake arm, NO danger zone, NO stuck rake, NO broken rakes, NO e-stop,
#   NO speed slider.  Those all belong to the mechanical (15 BBL+) rig.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name ManualGrainOutMinigame

# ─── Signals ─────────────────────────────────────────────────────────────────

signal grain_out_complete(result: Dictionary)
signal container_full(container_type: String)
## Closed before the tun was empty: how much has been raked out in total so far,
## and how much of THIS session's grain went on the floor.
signal grain_out_paused(removed_lbs: float, spilled_lbs: float)

# ─── Constants ───────────────────────────────────────────────────────────────

## Grain raked out per second at FULL effectiveness (fresh arms, fresh grain).
const RAKE_LBS_PER_SEC: float = 48.0   # was 24 — halved the hand-rake time (user 2026-11-05: too tedious)

## Stamina pool (arms).  0 = winded.
const STAMINA_MAX: float = 100.0
## Stamina burned per second while actively raking.
const STAMINA_DRAIN: float = 26.0
## Stamina recovered per second while resting (not raking).
const STAMINA_RECOVER: float = 34.0

## Above this stamina you rake at full effectiveness; below it, strokes weaken.
const GOOD_STAMINA: float = 55.0
## Weakest a NON-winded stroke gets (as a fraction of full rate).
const MIN_EFFECTIVE: float = 0.35
## Effectiveness while WINDED — nothing: you have to stop and breathe.
const WINDED_EFFECTIVE: float = 0.0
## Once winded, you must recover to this much stamina to rake normally again.
const WINDED_RECOVER_TO: float = 70.0

## Container capacities in lbs (shared with the mechanical rig).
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

enum Phase { MAN_WAY_CLOSED, RAKING, SWAPPING_CONTAINER, COMPLETE }
var _phase: int = Phase.MAN_WAY_CLOSED

# ─── Session Data ────────────────────────────────────────────────────────────

var _total_grain_lbs: float = 0.0
var _grain_removed_lbs: float = 0.0
## Grain that overflowed a full container onto the floor → becomes a SOLID mess.
var _grain_spilled_lbs: float = 0.0
var _container_type: String = "drum_55gal"
var _container_fill_lbs: float = 0.0
var _containers_used: int = 0
var _drums_on_pallet: int = 0
var _size_bbl: int = 5
var _days_waiting: int = 0

## Arms.
var _stamina: float = STAMINA_MAX
var _winded: bool = false
var _flash_t: float = 0.0
var _closed: bool = false
## True while the player holds [E] to rake.
var _raking: bool = false
## How badly the player over-exerted (times they gassed out) — used for grading.
var _gassed_count: int = 0

## Visual stroke phase (0→1 loops while raking; drives the rake in/out swing).
var _stroke_phase: float = 0.0

# ─── UI Nodes ────────────────────────────────────────────────────────────────

var _panel: PanelContainer
var _title_label: Label
var _phase_label: Label
var _mash_tun_visual: Control          # custom-drawn top-down mash tun + hand rake
var _grain_bar: ColorRect              # vertical fill bar (custom, bottom-to-top)
var _grain_bar_frame: Control
var _grain_label: Label
var _stamina_bar: ProgressBar
var _stamina_label: Label
var _container_bar: ProgressBar
var _container_label: Label
var _status_label: Label
var _instruction_label: Label
var _rake_button: Button
var _open_manway_button: Button
var _swap_container_button: Button
var _close_button: Button

# ─── Inner class: Top-down mash tun + hand rake drawing ─────────────────────

class ManualTunDraw extends Control:
	var fill_ratio: float = 1.0          # 0 = empty, 1 = full
	var man_way_open: bool = false
	var raking: bool = false
	var winded: bool = false
	var stroke_phase: float = 0.0        # 0→1 loop; drives rake in/out
	var stamina_ratio: float = 1.0

	const TUN_RADIUS: float = 120.0
	## Man way at the bottom of the circle (PI/2 in Godot draw coords = down).
	const MAN_WAY_ANGLE: float = PI / 2.0
	const MAN_WAY_WIDTH: float = 40.0
	const MAN_WAY_DEPTH: float = 18.0

	func _draw() -> void:
		var center := size / 2.0

		# ── Grain fill (circle inside the tun) ──
		var grain_color := Color(0.5, 0.4, 0.22, 0.35).lerp(
			Color(0.72, 0.58, 0.30, 0.95), fill_ratio)
		draw_circle(center, TUN_RADIUS - 4.0, grain_color)

		# ── Raked "clear" wedge near the man way (grows as grain empties) ──
		# Shows the near side getting scraped down to the false bottom first.
		if fill_ratio < 0.98:
			var clear_span := lerpf(0.06, 0.9, 1.0 - fill_ratio) * PI
			_draw_arc_filled(center, TUN_RADIUS - 6.0,
				MAN_WAY_ANGLE - clear_span, MAN_WAY_ANGLE + clear_span,
				Color(0.28, 0.24, 0.19, 0.6), 40)

		# ── Tun outline (thick dark circle) ──
		draw_arc(center, TUN_RADIUS, 0, TAU, 64, Color(0.15, 0.15, 0.15), 5.0, true)

		# ── Center drain hub ──
		draw_circle(center, 7.0, Color(0.28, 0.28, 0.30))
		draw_circle(center, 5.0, Color(0.42, 0.42, 0.45))

		# ── Man way rectangle ──
		var mw_dir := Vector2(cos(MAN_WAY_ANGLE), sin(MAN_WAY_ANGLE))
		var mw_perp := Vector2(-mw_dir.y, mw_dir.x)
		var mw_center := center + mw_dir * TUN_RADIUS
		var mw_color := Color(0.2, 0.2, 0.22) if not man_way_open else Color(0.4, 0.35, 0.2)
		var hw := MAN_WAY_WIDTH / 2.0
		var hd := MAN_WAY_DEPTH / 2.0
		var corners: PackedVector2Array = PackedVector2Array([
			mw_center + mw_perp * hw - mw_dir * hd,
			mw_center + mw_perp * hw + mw_dir * hd,
			mw_center - mw_perp * hw + mw_dir * hd,
			mw_center - mw_perp * hw - mw_dir * hd,
		])
		draw_colored_polygon(corners, mw_color)
		for i in range(4):
			draw_line(corners[i], corners[(i + 1) % 4], Color(0.1, 0.1, 0.1), 2.0, true)

		# ── Hand rake reaching in from the man way ──
		if man_way_open:
			_draw_hand_rake(center, mw_dir, mw_perp)

		# ── "MAN WAY" label ──
		if man_way_open:
			var label_pos := mw_center + mw_dir * (MAN_WAY_DEPTH + 8.0) - Vector2(28, 6)
			draw_string(ThemeDB.fallback_font, label_pos, "MAN WAY",
				HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(0.8, 0.75, 0.5))

	## The player's hand rake — head inside the tun, handle out through the man way.
	## While raking it strokes IN toward the center and back OUT (pulling grain).
	func _draw_hand_rake(center: Vector2, mw_dir: Vector2, mw_perp: Vector2) -> void:
		# Stroke: reach deep (in) then pull toward the man way (out).
		# stroke_phase 0 = fully out (at man way), 0.5 = reached deepest in.
		var reach := 0.0
		if raking:
			reach = sin(stroke_phase * PI)     # 0→1→0 over a stroke
		var deep := TUN_RADIUS - 26.0
		var near := 34.0
		# Rake head position along the man-way axis (mw_dir points OUT/down,
		# so INTO the tun is -mw_dir).
		var head_dist := lerpf(near, deep, reach)   # px from center toward man way? no:
		# head sits at distance (TUN_RADIUS - head_dist) inward from man way edge.
		var head := center + mw_dir * (TUN_RADIUS - head_dist)
		var handle := center + mw_dir * (TUN_RADIUS + 34.0)

		var rake_col := Color(0.55, 0.4, 0.25) if not winded else Color(0.45, 0.42, 0.4)

		# Handle (shaft)
		draw_line(handle, head, rake_col, 5.0, true)
		# Grip knob
		draw_circle(handle, 6.0, rake_col.darkened(0.1))
		# Rake head (a bar across, with tines)
		var head_hw := MAN_WAY_WIDTH * 0.5
		var tip_a := head + mw_perp * head_hw
		var tip_b := head - mw_perp * head_hw
		draw_line(tip_a, tip_b, Color(0.32, 0.3, 0.32), 5.0, true)
		# Tines
		var tine_dir := -mw_dir   # point into the grain (further in)
		for t in range(5):
			var f := float(t) / 4.0
			var base := tip_a.lerp(tip_b, f)
			draw_line(base, base + tine_dir * 12.0, Color(0.32, 0.3, 0.32), 3.0, true)

		# ── Grain being dragged out — a few clumps trailing behind the head ──
		if raking and reach > 0.15:
			var pull := 1.0 - reach     # clumps stronger on the OUT pull
			for k in range(4):
				var kf := float(k) / 3.0
				var along := lerpf(TUN_RADIUS - head_dist, TUN_RADIUS + 6.0, kf * pull)
				var jitter := mw_perp * sin((stroke_phase + kf) * TAU) * 6.0
				var clump := center + mw_dir * along + jitter
				draw_circle(clump, lerpf(4.0, 2.0, kf), Color(0.7, 0.56, 0.3, 0.8 * pull))

	## Draw a filled arc (pie slice) from start_angle to end_angle.
	func _draw_arc_filled(c: Vector2, radius: float,
			start_angle: float, end_angle: float, color: Color, segments: int) -> void:
		var points := PackedVector2Array()
		points.append(c)
		for i in range(segments + 1):
			var t := float(i) / float(segments)
			var angle := lerpf(start_angle, end_angle, t)
			points.append(c + Vector2(cos(angle), sin(angle)) * radius)
		if points.size() >= 3:
			draw_colored_polygon(points, color)

# ─── Difficulty Scaling (dried-on grain) ────────────────────────────────────

## Dried grain rakes slower.  1.0 fresh → down to 0.4 after several days.
func _dried_removal_mult() -> float:
	if _days_waiting <= 0:
		return 1.0
	return maxf(1.0 - (_days_waiting * 0.18), 0.4)

## Dried grain tires your arms faster.
func _dried_drain_mult() -> float:
	if _days_waiting <= 0:
		return 1.0
	return 1.0 + (_days_waiting * 0.25)

## How effective the current stroke is, given stamina + winded state.
func _stroke_effectiveness() -> float:
	if _winded:
		return WINDED_EFFECTIVE
	var e := clampf(_stamina / GOOD_STAMINA, 0.0, 1.0)
	return lerpf(MIN_EFFECTIVE, 1.0, e)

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
	_panel.custom_minimum_size = Vector2(700, 560)
	_panel.anchor_left = 0.5;  _panel.anchor_right = 0.5
	_panel.anchor_top = 0.5;   _panel.anchor_bottom = 0.5
	_panel.offset_left = -350;  _panel.offset_right = 350
	_panel.offset_top = -280;   _panel.offset_bottom = 280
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

	_grain_bar_frame = Control.new()
	_grain_bar_frame.custom_minimum_size = Vector2(55, 0)
	_grain_bar_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_child(_grain_bar_frame)

	var bar_bg := ColorRect.new()
	bar_bg.color = Color(0.12, 0.12, 0.14, 1.0)
	bar_bg.anchor_right = 1.0;  bar_bg.anchor_bottom = 1.0
	_grain_bar_frame.add_child(bar_bg)

	_grain_bar = ColorRect.new()
	_grain_bar.color = Color(0.72, 0.55, 0.25, 1.0)
	_grain_bar.anchor_left = 0.0
	_grain_bar.anchor_right = 1.0
	_grain_bar.anchor_top = 0.0
	_grain_bar.anchor_bottom = 1.0
	_grain_bar.offset_left = 2;  _grain_bar.offset_right = -2
	_grain_bar.offset_top = 0;   _grain_bar.offset_bottom = -2
	_grain_bar_frame.add_child(_grain_bar)

	var outline_style := StyleBoxFlat.new()
	outline_style.bg_color = Color(0, 0, 0, 0)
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

	# ═══════════════════════════════════════════════════════════════════════
	# CENTER: Top-down mash tun visual
	# ═══════════════════════════════════════════════════════════════════════
	var center_col := VBoxContainer.new()
	center_col.add_theme_constant_override("separation", 4)
	center_col.custom_minimum_size = Vector2(280, 0)
	main_hbox.add_child(center_col)

	_mash_tun_visual = ManualTunDraw.new()
	_mash_tun_visual.custom_minimum_size = Vector2(280, 280)
	_mash_tun_visual.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_col.add_child(_mash_tun_visual)

	_status_label = Label.new()
	_status_label.text = "Fresh arms"
	_status_label.add_theme_font_size_override("font_size", 15)
	_status_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_status_label)

	# ═══════════════════════════════════════════════════════════════════════
	# RIGHT COLUMN: Info + buttons
	# ═══════════════════════════════════════════════════════════════════════
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 6)
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_hbox.add_child(right_col)

	_title_label = Label.new()
	_title_label.text = "GRAIN OUT — BY HAND"
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_col.add_child(_title_label)

	_phase_label = Label.new()
	_phase_label.text = "No power rakes on the 5 BBL — it's all you."
	_phase_label.add_theme_font_size_override("font_size", 13)
	_phase_label.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_col.add_child(_phase_label)

	right_col.add_child(HSeparator.new())

	# ── Stamina (arms) ──
	var stam_row := HBoxContainer.new()
	stam_row.add_theme_constant_override("separation", 6)
	right_col.add_child(stam_row)

	var stam_lbl := Label.new()
	stam_lbl.text = "Arms:"
	stam_lbl.add_theme_font_size_override("font_size", 12)
	stam_lbl.custom_minimum_size = Vector2(48, 0)
	stam_row.add_child(stam_lbl)

	_stamina_bar = ProgressBar.new()
	_stamina_bar.custom_minimum_size = Vector2(0, 22)
	_stamina_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stamina_bar.min_value = 0.0
	_stamina_bar.max_value = STAMINA_MAX
	_stamina_bar.value = STAMINA_MAX
	_stamina_bar.show_percentage = false
	stam_row.add_child(_stamina_bar)

	_stamina_label = Label.new()
	_stamina_label.text = "100%"
	_stamina_label.add_theme_font_size_override("font_size", 12)
	_stamina_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	_stamina_label.custom_minimum_size = Vector2(42, 0)
	_stamina_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stam_row.add_child(_stamina_label)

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
	_open_manway_button.custom_minimum_size = Vector2(180, 40)
	_open_manway_button.pressed.connect(_on_open_manway)
	# No button takes the pad highlight: A / E already opens, rakes and swaps, and a
	# highlighted Cancel got "pressed" by the same A that rakes — closing mid grain-out.
	_open_manway_button.focus_mode = Control.FOCUS_NONE
	btn_row.add_child(_open_manway_button)

	_rake_button = Button.new()
	_rake_button.text = "Hold [E] to Rake"
	_rake_button.custom_minimum_size = Vector2(180, 44)
	_rake_button.visible = false
	# Button is a visual affordance only — actual raking is the held [E] key.
	_rake_button.focus_mode = Control.FOCUS_NONE
	btn_row.add_child(_rake_button)

	var btn_row2 := HBoxContainer.new()
	btn_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row2.add_theme_constant_override("separation", 8)
	right_col.add_child(btn_row2)

	_swap_container_button = Button.new()
	_swap_container_button.text = "Swap Container [E]"
	_swap_container_button.custom_minimum_size = Vector2(180, 40)
	_swap_container_button.visible = false
	_swap_container_button.pressed.connect(_on_swap_container)
	_swap_container_button.focus_mode = Control.FOCUS_NONE
	btn_row2.add_child(_swap_container_button)

	_close_button = Button.new()
	_close_button.text = "Cancel"
	_close_button.custom_minimum_size = Vector2(90, 34)
	_close_button.pressed.connect(_on_close)
	_close_button.focus_mode = Control.FOCUS_NONE   # B / Esc still cancel (PadUI presses it)
	btn_row2.add_child(_close_button)

# ─── PUBLIC API ──────────────────────────────────────────────────────────────

## already_removed = lbs a previous (closed) grain-out raked out of this tun.
func start(grain_lbs: float, container_key: String = "drum_55gal",
		bbl_size: int = 5, days_waiting: int = 0, already_removed: float = 0.0) -> void:
	_total_grain_lbs = grain_lbs
	_grain_removed_lbs = clampf(already_removed, 0.0, grain_lbs)
	_grain_spilled_lbs = 0.0
	_container_type = container_key
	_container_fill_lbs = 0.0
	_containers_used = 0
	_drums_on_pallet = 0
	_size_bbl = bbl_size
	_days_waiting = days_waiting
	_stamina = STAMINA_MAX
	_winded = false
	_raking = false
	_gassed_count = 0
	_stroke_phase = 0.0
	_phase = Phase.MAN_WAY_CLOSED

	_grain_bar.anchor_top = 0.0
	_update_grain_display()

	var cap = CONTAINER_CAPACITY.get(_container_type, 105.0)
	_container_bar.max_value = cap
	_container_bar.value = 0.0
	_container_label.text = "%s:" % CONTAINER_NAMES.get(_container_type, "Container")

	get_tree().paused = true

	if _days_waiting > 0:
		_title_label.text = "GRAIN OUT — %d DAY(S) OLD!" % _days_waiting
		_title_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.2))
		_phase_label.text = "Dried and caked on — rakes slow, tires you fast!"
		_phase_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.3))

	print("[ManualGrainOutMinigame] Started: %.1f lbs, container=%s, bbl=%d, days=%d" % [
		grain_lbs, container_key, bbl_size, days_waiting])

# ─── MAN WAY ─────────────────────────────────────────────────────────────────

func _on_open_manway() -> void:
	if _phase != Phase.MAN_WAY_CLOSED:
		return
	_phase = Phase.RAKING
	_phase_label.text = "Man way OPEN — rake it out by hand!"
	_instruction_label.text = "HOLD [E] to rake. Release to rest your arms."
	_open_manway_button.visible = false
	_rake_button.visible = true
	if _mash_tun_visual is ManualTunDraw:
		(_mash_tun_visual as ManualTunDraw).man_way_open = true

# ─── CONTAINER ───────────────────────────────────────────────────────────────

func _add_grain_to_container(lbs: float) -> void:
	var cap = CONTAINER_CAPACITY.get(_container_type, 105.0)
	var space = cap - _container_fill_lbs
	var remaining = _total_grain_lbs - _grain_removed_lbs
	var handled = min(lbs, remaining)
	var into_container = min(handled, space)
	var spilled = handled - into_container
	if handled <= 0.0:
		return
	_grain_removed_lbs += handled
	_container_fill_lbs += into_container
	_grain_spilled_lbs += spilled
	if spilled > 0.0:
		print("[ManualGrainOutMinigame] Container full — %.1f lbs on the floor!" % spilled)
	_update_grain_display()
	_update_container_display()

func _on_container_full() -> void:
	_phase = Phase.SWAPPING_CONTAINER
	_raking = false
	_containers_used += 1
	_rake_button.visible = false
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
	_phase = Phase.RAKING
	_swap_container_button.visible = false
	_rake_button.visible = true
	_phase_label.text = "Man way OPEN — rake it out by hand!"
	_instruction_label.text = "Fresh container. HOLD [E] to rake."

# ─── COMPLETION ──────────────────────────────────────────────────────────────

func _on_grain_out_complete() -> void:
	_phase = Phase.COMPLETE
	_raking = false
	_rake_button.visible = false
	_swap_container_button.visible = false

	_phase_label.text = "GRAIN OUT COMPLETE!"
	_phase_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))

	var grade: String;  var col: Color
	if _gassed_count == 0:
		grade = "Paced it perfectly!";  col = Color(0.4, 1.0, 0.4)
	elif _gassed_count <= 2:
		grade = "Winded %d time(s)" % _gassed_count;  col = Color(1.0, 0.9, 0.3)
	else:
		grade = "Gassed out %d times — pace it!" % _gassed_count;  col = Color(1.0, 0.5, 0.3)

	_status_label.text = grade
	_status_label.add_theme_color_override("font_color", col)
	_instruction_label.text = "Done! %d container(s). [E] to finish." % _containers_used
	_close_button.text = "Done [E]"
	_update_grain_display()
	_update_container_display()
	if _mash_tun_visual is ManualTunDraw:
		(_mash_tun_visual as ManualTunDraw).raking = false

	grain_out_complete.emit({
		"stuck_count": 0,
		"containers_used": _containers_used,
		"container_type": _container_type,
		"total_grain_lbs": _total_grain_lbs,
		"rakes_broken": false,          # no mechanical rakes to break
		"gassed_count": _gassed_count,
		"grain_spilled_lbs": _grain_spilled_lbs,
	})

# ─── FRAME UPDATE ────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _phase == Phase.RAKING:
		# Are we raking?  Held [E] AND not fully out of a valid state.
		var want_rake := Input.is_action_pressed("interact")
		# Winded = arms are done: holding [E] / A does nothing until stamina is
		# back to WINDED_RECOVER_TO (it refills even while held).
		_raking = want_rake and not _winded

		if _raking:
			# Burn stamina.
			_stamina = maxf(_stamina - STAMINA_DRAIN * _dried_drain_mult() * delta, 0.0)
			if _stamina <= 0.0 and not _winded:
				_winded = true
				_gassed_count += 1
			# Advance the visual stroke (faster = snappier while fresh).
			var stroke_speed := lerpf(1.4, 2.6, clampf(_stamina / STAMINA_MAX, 0.0, 1.0))
			_stroke_phase = fmod(_stroke_phase + delta * stroke_speed, 1.0)
			# Rake grain out this frame.
			var pulled := RAKE_LBS_PER_SEC * _stroke_effectiveness() * _dried_removal_mult() * delta
			_add_grain_to_container(pulled)

			# Finished?
			if _grain_removed_lbs >= _total_grain_lbs:
				_on_grain_out_complete()
				return
			# Container full?
			var cap = CONTAINER_CAPACITY.get(_container_type, 105.0)
			if _container_fill_lbs >= cap:
				_on_container_full()
				return
		else:
			# Rest — recover.
			_stamina = minf(_stamina + STAMINA_RECOVER * delta, STAMINA_MAX)
			if _winded and _stamina >= WINDED_RECOVER_TO:
				_winded = false

		# Winded: the stamina bar flashes until you can pull again
		_flash_t = (_flash_t + delta) if _winded else 0.0
		_stamina_bar.modulate = Color(1.0, 0.45, 0.4).lerp(Color.WHITE, 0.5 + 0.5 * cos(_flash_t * TAU * 2.5)) \
				if _winded else Color.WHITE
		_update_stamina_display()
		_update_status_label()

	_sync_visual()

# ─── INPUT ───────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if not event.is_action("interact"):
		return
	# Raking is a HELD key, polled in _process — don't consume held presses here.
	if not (event.is_pressed() and not event.is_echo()):
		return
	match _phase:
		Phase.MAN_WAY_CLOSED:
			_on_open_manway();  get_viewport().set_input_as_handled()
		Phase.SWAPPING_CONTAINER:
			_on_swap_container();  get_viewport().set_input_as_handled()
		Phase.COMPLETE:
			_on_close();  get_viewport().set_input_as_handled()
		# Phase.RAKING: the press starts a hold handled by _process; don't
		# consume it so the held state keeps polling.

# ─── SYNC VISUAL ─────────────────────────────────────────────────────────────

func _sync_visual() -> void:
	if not (_mash_tun_visual is ManualTunDraw):
		return
	var vis := _mash_tun_visual as ManualTunDraw
	vis.fill_ratio = _get_fill_ratio()
	vis.raking = _raking and _phase == Phase.RAKING
	vis.winded = _winded
	vis.stroke_phase = _stroke_phase
	vis.stamina_ratio = clampf(_stamina / STAMINA_MAX, 0.0, 1.0)
	vis.queue_redraw()

# ─── UI UPDATES ──────────────────────────────────────────────────────────────

func _update_grain_display() -> void:
	var remaining = max(_total_grain_lbs - _grain_removed_lbs, 0.0)
	var pct = 0
	if _total_grain_lbs > 0.0:
		pct = int((remaining / _total_grain_lbs) * 100.0)
	_grain_label.text = "%.0f lbs\n%d%%" % [remaining, pct]
	var fill_ratio := _get_fill_ratio()
	_grain_bar.anchor_top = 1.0 - fill_ratio
	_grain_bar.color = Color(0.72, 0.55, 0.25, 1.0).lerp(
		Color(0.45, 0.35, 0.2, 0.8), 1.0 - fill_ratio)

func _update_container_display() -> void:
	_container_bar.value = _container_fill_lbs
	var cname = CONTAINER_NAMES.get(_container_type, "Container")
	if _container_type == "drum_55gal":
		_container_label.text = "%s (%d/%d):" % [cname, _drums_on_pallet, DRUMS_PER_PALLET]
	else:
		_container_label.text = "%s:" % cname

func _update_stamina_display() -> void:
	_stamina_bar.value = _stamina
	var pct := int((_stamina / STAMINA_MAX) * 100.0)
	_stamina_label.text = "%d%%" % pct
	var col: Color
	if _winded:
		col = Color(1.0, 0.3, 0.25)
	elif _stamina < 30.0:
		col = Color(1.0, 0.5, 0.2)
	elif _stamina < GOOD_STAMINA:
		col = Color(1.0, 0.9, 0.3)
	else:
		col = Color(0.4, 0.9, 0.4)
	_stamina_label.add_theme_color_override("font_color", col)

func _update_status_label() -> void:
	if _winded:
		_status_label.text = "WINDED — wait for %d%% stamina to pull again" % int(WINDED_RECOVER_TO / STAMINA_MAX * 100.0)
		_status_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.25))
	elif _raking:
		if _stamina < GOOD_STAMINA:
			_status_label.text = "Tiring — ease up soon"
			_status_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
		else:
			_status_label.text = "Raking strong"
			_status_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	else:
		if _stamina >= STAMINA_MAX - 0.5:
			_status_label.text = "Fresh arms"
		else:
			_status_label.text = "Catching your breath…"
		_status_label.add_theme_color_override("font_color", Color(0.5, 0.8, 1.0))

# ─── CLOSE ───────────────────────────────────────────────────────────────────

func _on_close() -> void:
	if _closed:
		return
	_closed = true
	if _phase != Phase.COMPLETE and _grain_removed_lbs > 0.0:
		grain_out_paused.emit(_grain_removed_lbs, _grain_spilled_lbs)
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()
