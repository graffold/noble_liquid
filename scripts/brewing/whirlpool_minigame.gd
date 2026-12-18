# whirlpool_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Whirlpool mini-game for Liquid Bliss brew day.
#
# CONCEPT:
#   After the boil, hot wort is spun in the whirlpool vessel to form a
#   trub cone in the center. The player controls a pump to spin the wort,
#   then picks a rest time for the cone to settle. Tighter cone = more
#   yield when transferring to the fermentor via KO.
#
# PHASES:
#   1. SPIN — Player controls pump flow via scroll wheel (5-20 game-minutes)
#   2. REST — Wort settles, trub cone forms (20-35 game-minutes, player picks)
#   3. COMPLETE — Results shown: cone quality, yield estimate
#
# DMS TRACKING:
#   Total time in whirlpool is tracked. If beer sits too long before KO
#   completes, DMS (dimethyl sulfide — cooked corn flavor) develops.
#   Lighter beers (low SRM) are more susceptible.
#     < 120 min total: no DMS
#     120-210 min: increasing chance, scaled by SRM
#     > 210 min: guaranteed DMS
#
# CONE QUALITY:
#   Scored from pump consistency during spin + rest duration.
#   Tight cone (high score): ~98% wort yield
#   Loose cone (low score): ~90% yield (trub gets into fermentor)
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name WhirlpoolMinigame

signal whirlpool_complete(result: Dictionary)
signal whirlpool_cancelled

enum Phase { READY, SPIN, REST, COMPLETE }

# ─── Config ──────────────────────────────────────────────────────────────────
const SPIN_MIN_MINUTES: float = 5.0
const SPIN_MAX_MINUTES: float = 20.0
const REST_MIN_MINUTES: float = 20.0
const REST_MAX_MINUTES: float = 35.0

const PUMP_MAX_GPM: float = 8.0
const PUMP_TOTAL_TURNS: float = 4.0
const PUMP_SCROLL_STEP: float = 0.15

# Ideal pump flow: 4-6 GPM gives best spin. Too low = weak vortex, too high = turbulent
const IDEAL_FLOW_MIN: float = 3.5
const IDEAL_FLOW_MAX: float = 6.5

# Time scaling: 1 real second = 2 game minutes during spin/rest
const TIME_SCALE: float = 2.0

# ─── State ───────────────────────────────────────────────────────────────────
var phase: int = Phase.READY
var _wort_srm: float = 8.0
var _recipe_name: String = ""
var _batch_bbl: float = 5.0

# Spin tracking
var _spin_elapsed_sec: float = 0.0       # real seconds in spin
var _spin_game_minutes: float = 0.0      # game minutes accumulated
var _pump_flow_gpm: float = 0.0          # current pump flow
var _flow_samples: Array = []            # flow rate samples for consistency scoring
var _flow_sample_timer: float = 0.0

# Rest tracking
var _rest_target_minutes: float = 25.0   # player-chosen rest time
var _rest_elapsed_sec: float = 0.0
var _rest_game_minutes: float = 0.0

# Results
var _cone_quality: float = 0.0           # 0-1, higher = tighter cone
var _yield_percent: float = 0.95         # wort yield after trub separation
var _total_whirlpool_minutes: float = 0.0

# Timestamp for DMS tracking (game hour when whirlpool started)
var _whirlpool_start_hour: int = 0

# ─── UI References ──────────────────────────────────────────────────────────
var _bg: ColorRect
var _panel: PanelContainer
var _vbox: VBoxContainer
var _title_label: Label
var _phase_label: Label
var _timer_label: Label
var _pump_label: Label
var _flow_label: Label
var _cone_visual: Control
var _pump_wheel: ValveWheel
# Keyboard valve control: Up/Down turn the (blinking) selected valve. The mouse
# wheel / trackpad still turn whichever valve is hovered.
var _kb_dials: Array = []
var _kb_sel: int = 0
var _rest_slider: HSlider
var _rest_value_label: Label
var _start_spin_btn: Button
var _start_rest_btn: Button
var _action_btn: Button
var _cancel_btn: Button
var _enzyme_btn: Button

func start(config: Dictionary) -> void:
	_wort_srm = config.get("wort_srm", 8.0)
	_recipe_name = config.get("recipe_name", "Unknown")
	_batch_bbl = config.get("bbl", 5.0)

	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		_whirlpool_start_hour = tm.total_day_count() * 24 + tm.hour

	_build_ui()
	phase = Phase.READY

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	get_tree().paused = true

func _build_ui() -> void:
	layer = 91
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	name = "WhirlpoolMinigame"

	_bg = ColorRect.new()
	_bg.color = Color(0.03, 0.03, 0.05, 1.0)
	_bg.anchor_right = 1.0
	_bg.anchor_bottom = 1.0
	_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(_bg)   # 12-08 chalkboard look instead of a black screen

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(520, 520)
	_panel.anchor_left = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -260
	_panel.offset_top = -260
	_panel.offset_right = 260
	_panel.offset_bottom = 260
	add_child(_panel)

	_vbox = VBoxContainer.new()
	_vbox.add_theme_constant_override("separation", 8)
	_panel.add_child(_vbox)

	# Title
	_title_label = Label.new()
	_title_label.text = "Whirlpool — %s" % _recipe_name
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vbox.add_child(_title_label)

	# Phase label
	_phase_label = Label.new()
	_phase_label.text = "Ready to spin"
	_phase_label.add_theme_font_size_override("font_size", 14)
	_phase_label.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vbox.add_child(_phase_label)

	# Timer
	_timer_label = Label.new()
	_timer_label.text = "0:00"
	_timer_label.add_theme_font_size_override("font_size", 24)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vbox.add_child(_timer_label)

	_vbox.add_child(HSeparator.new())

	# ── Pump Section ──
	var pump_section := VBoxContainer.new()
	pump_section.add_theme_constant_override("separation", 4)
	_vbox.add_child(pump_section)

	_pump_label = Label.new()
	_pump_label.text = "Pump"
	_pump_label.add_theme_font_size_override("font_size", 13)
	_pump_label.add_theme_color_override("font_color", Color(0.9, 0.5, 0.15))
	_pump_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pump_section.add_child(_pump_label)

	var pump_row := HBoxContainer.new()
	pump_row.add_theme_constant_override("separation", 16)
	pump_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pump_section.add_child(pump_row)

	_pump_wheel = ValveWheel.new(50.0, PUMP_TOTAL_TURNS, Color(0.9, 0.5, 0.15))
	_pump_wheel.scroll_step = PUMP_SCROLL_STEP
	_pump_wheel.turned.connect(_on_pump_turned)
	pump_row.add_child(_pump_wheel)

	_kb_dials = [_pump_wheel]
	_kb_select(0)

	var flow_col := VBoxContainer.new()
	pump_row.add_child(flow_col)

	_flow_label = Label.new()
	_flow_label.text = "0.0 GPM"
	_flow_label.add_theme_font_size_override("font_size", 16)
	_flow_label.custom_minimum_size = Vector2(100, 0)
	flow_col.add_child(_flow_label)

	var ideal_hint := Label.new()
	ideal_hint.text = "Ideal: %.1f–%.1f GPM" % [IDEAL_FLOW_MIN, IDEAL_FLOW_MAX]
	ideal_hint.add_theme_font_size_override("font_size", 10)
	ideal_hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.4))
	flow_col.add_child(ideal_hint)

	# ── Cone Visual (simple colored rect that fills based on quality) ──
	_cone_visual = _ConeVisual.new()
	_cone_visual.custom_minimum_size = Vector2(200, 80)
	_vbox.add_child(_cone_visual)

	_vbox.add_child(HSeparator.new())

	# ── Rest Time Picker (hidden until spin complete) ──
	var rest_section := VBoxContainer.new()
	rest_section.name = "RestSection"
	rest_section.add_theme_constant_override("separation", 6)
	rest_section.visible = false
	_vbox.add_child(rest_section)

	var rest_title := Label.new()
	rest_title.text = "Rest Time"
	rest_title.add_theme_font_size_override("font_size", 14)
	rest_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rest_section.add_child(rest_title)

	var slider_row := HBoxContainer.new()
	slider_row.add_theme_constant_override("separation", 8)
	slider_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rest_section.add_child(slider_row)

	var min_lbl := Label.new()
	min_lbl.text = "%d min" % int(REST_MIN_MINUTES)
	min_lbl.add_theme_font_size_override("font_size", 11)
	slider_row.add_child(min_lbl)

	_rest_slider = HSlider.new()
	_rest_slider.min_value = REST_MIN_MINUTES
	_rest_slider.max_value = REST_MAX_MINUTES
	_rest_slider.value = 25.0
	_rest_slider.step = 1.0
	_rest_slider.custom_minimum_size = Vector2(200, 20)
	_rest_slider.value_changed.connect(func(v): _rest_value_label.text = "%d min" % int(v))
	slider_row.add_child(_rest_slider)

	var max_lbl := Label.new()
	max_lbl.text = "%d min" % int(REST_MAX_MINUTES)
	max_lbl.add_theme_font_size_override("font_size", 11)
	slider_row.add_child(max_lbl)

	_rest_value_label = Label.new()
	_rest_value_label.text = "25 min"
	_rest_value_label.add_theme_font_size_override("font_size", 16)
	_rest_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rest_section.add_child(_rest_value_label)

	_start_rest_btn = Button.new()
	_start_rest_btn.text = "Start Rest"
	_start_rest_btn.custom_minimum_size = Vector2(0, 36)
	_start_rest_btn.pressed.connect(_begin_rest)
	rest_section.add_child(_start_rest_btn)

	rest_section.add_child(HSeparator.new())

	# ── Buttons ──
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_vbox.add_child(btn_row)

	_start_spin_btn = Button.new()
	_start_spin_btn.text = "Start Spin"
	_start_spin_btn.custom_minimum_size = Vector2(140, 40)
	_start_spin_btn.pressed.connect(_begin_spin)
	btn_row.add_child(_start_spin_btn)

	# Add Enzymes — whirlpool-stage (Flock-Hard). Only before the spin starts.
	_enzyme_btn = Button.new()
	_enzyme_btn.text = "Add Enzymes"
	_enzyme_btn.custom_minimum_size = Vector2(130, 40)
	_enzyme_btn.tooltip_text = "Dose whirlpool-stage enzymes (e.g. Flock-Hard) before you spin."
	_enzyme_btn.pressed.connect(_open_enzyme_panel)
	btn_row.add_child(_enzyme_btn)

	_action_btn = Button.new()
	_action_btn.text = "Stop Spin"
	_action_btn.custom_minimum_size = Vector2(140, 40)
	_action_btn.visible = false
	_action_btn.pressed.connect(_stop_spin)
	btn_row.add_child(_action_btn)

	_cancel_btn = Button.new()
	_cancel_btn.text = "Cancel"
	_cancel_btn.custom_minimum_size = Vector2(100, 40)
	_cancel_btn.pressed.connect(_cancel)
	btn_row.add_child(_cancel_btn)

func _on_pump_turned(open_pct: float) -> void:
	_pump_flow_gpm = open_pct * PUMP_MAX_GPM
	_flow_label.text = "%.1f GPM" % _pump_flow_gpm

	# Color feedback: green in ideal range, yellow outside
	if _pump_flow_gpm >= IDEAL_FLOW_MIN and _pump_flow_gpm <= IDEAL_FLOW_MAX:
		_flow_label.add_theme_color_override("font_color", Color(0.4, 0.85, 0.4))
	elif _pump_flow_gpm > 0.5:
		_flow_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.3))
	else:
		_flow_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))

## Open the whirlpool-stage enzyme panel (Flock-Hard). Writes dose flags onto the
## brewhouse manager's active_recipe, read when the cone quality is finalized.
func _open_enzyme_panel() -> void:
	var bm = _find_brewhouse_manager()
	if bm == null or not (bm.active_recipe is Dictionary):
		return
	var panel := EnzymeStagePanel.new()
	panel.name = "EnzymeStagePanel"
	panel.open(EnzymeDatabase.STAGE_WHIRLPOOL, _batch_bbl, bm.active_recipe)
	get_tree().current_scene.add_child(panel)

func _begin_spin() -> void:
	if _pump_flow_gpm < 0.5:
		_phase_label.text = "Open the pump first!"
		return
	if _enzyme_btn:
		_enzyme_btn.visible = false
	phase = Phase.SPIN
	_spin_elapsed_sec = 0.0
	_spin_game_minutes = 0.0
	_flow_samples.clear()
	_start_spin_btn.visible = false
	_action_btn.visible = true
	_action_btn.text = "Stop Spin"
	_action_btn.disabled = true  # Must spin at least SPIN_MIN_MINUTES
	_phase_label.text = "Spinning wort..."
	_cancel_btn.visible = false

func _stop_spin() -> void:
	if _spin_game_minutes < SPIN_MIN_MINUTES:
		return
	# Show rest picker
	phase = Phase.READY  # Pause while player picks rest time
	_action_btn.visible = false
	var rest_section = _vbox.get_node_or_null("RestSection")
	if rest_section:
		rest_section.visible = true
	_phase_label.text = "Choose rest time"

	# Calculate spin consistency score
	var _spin_score := _calculate_spin_score()
	_cone_visual.set_spin_score(_spin_score)

func _begin_rest() -> void:
	_rest_target_minutes = _rest_slider.value
	# Hand off rest to BrewhouseManager so it runs in background
	var spin_score = _calculate_spin_score()
	var bm = _find_brewhouse_manager()
	if bm:
		bm.start_whirlpool_rest(spin_score, _spin_game_minutes, _rest_target_minutes, _wort_srm, _whirlpool_start_hour)
	# Close the overlay — player can walk around while wort rests
	_finish_after_spin(spin_score)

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

## Close the minigame after spin, emitting a partial result so vessel_interaction
## can advance the step to KNOCKOUT. Rest runs in the background via BrewhouseManager.
func _finish_after_spin(spin_score: float) -> void:
	var result: Dictionary = {
		"cone_quality": spin_score,  # preliminary — finalized when KO starts
		"yield_percent": 0.95,
		"spin_minutes": _spin_game_minutes,
		"rest_minutes": _rest_target_minutes,  # target, not actual yet
		"total_whirlpool_minutes": _spin_game_minutes + _rest_target_minutes,
		"whirlpool_start_hour": _whirlpool_start_hour,
		"wort_srm": _wort_srm,
		"rest_in_background": true,  # flag so vessel_interaction knows rest is background
	}
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	get_tree().paused = false
	whirlpool_complete.emit(result)
	queue_free()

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
	# Controller: left stick turns the pump wheel.
	PadUI.drive_dials(_kb_dials, delta)
	match phase:
		Phase.SPIN:
			_spin_elapsed_sec += delta
			_spin_game_minutes = _spin_elapsed_sec * TIME_SCALE

			# Sample flow for consistency scoring
			_flow_sample_timer += delta
			if _flow_sample_timer >= 0.25:
				_flow_sample_timer = 0.0
				_flow_samples.append(_pump_flow_gpm)

			# Update timer display
			var mins = int(_spin_game_minutes)
			var secs = int(fmod(_spin_game_minutes * 60.0 / TIME_SCALE, 60.0))
			_timer_label.text = "%d:%02d  (%.0f min)" % [mins, secs, _spin_game_minutes]

			# Enable stop button after minimum spin time
			if _spin_game_minutes >= SPIN_MIN_MINUTES and _action_btn.disabled:
				_action_btn.disabled = false

			# Auto-stop at max spin time
			if _spin_game_minutes >= SPIN_MAX_MINUTES:
				_stop_spin()

			# Update cone visual during spin
			_cone_visual.set_spin_progress(clampf(_spin_game_minutes / SPIN_MAX_MINUTES, 0.0, 1.0))

		Phase.REST:
			_rest_elapsed_sec += delta
			_rest_game_minutes = _rest_elapsed_sec * TIME_SCALE

			var remaining = _rest_target_minutes - _rest_game_minutes
			if remaining <= 0.0:
				_complete_whirlpool()
				return

			var mins = int(remaining)
			_timer_label.text = "%d min remaining" % maxf(mins, 0)
			_phase_label.text = "Resting — cone settling..."

			# Animate cone tightening during rest
			var rest_progress = clampf(_rest_game_minutes / _rest_target_minutes, 0.0, 1.0)
			_cone_visual.set_rest_progress(rest_progress)

func _calculate_spin_score() -> float:
	if _flow_samples.is_empty():
		return 0.0

	# Score based on: average flow in ideal range + consistency (low variance)
	var avg_flow: float = 0.0
	for f in _flow_samples:
		avg_flow += f
	avg_flow /= _flow_samples.size()

	# Flow quality: how close to ideal range center (5.0 GPM)
	var ideal_center: float = (IDEAL_FLOW_MIN + IDEAL_FLOW_MAX) / 2.0
	var flow_dev: float = absf(avg_flow - ideal_center)
	var flow_score: float = clampf(1.0 - flow_dev / 4.0, 0.0, 1.0)

	# Consistency: standard deviation of flow samples
	var variance: float = 0.0
	for f in _flow_samples:
		variance += (f - avg_flow) * (f - avg_flow)
	variance /= _flow_samples.size()
	var stddev: float = sqrt(variance)
	var consistency_score: float = clampf(1.0 - stddev / 2.0, 0.0, 1.0)

	# Duration bonus: longer spin (closer to max) is slightly better
	var duration_score: float = clampf(_spin_game_minutes / SPIN_MAX_MINUTES, 0.0, 1.0)

	# Weighted: 40% flow quality, 40% consistency, 20% duration
	return flow_score * 0.4 + consistency_score * 0.4 + duration_score * 0.2

func _complete_whirlpool() -> void:
	phase = Phase.COMPLETE

	# Calculate cone quality from spin score + rest duration
	var spin_score: float = _calculate_spin_score()

	# Rest duration bonus: longer rest = tighter cone (diminishing returns)
	# 20 min = 0.6, 25 min = 0.75, 30 min = 0.88, 35 min = 1.0
	var rest_score: float = clampf((_rest_target_minutes - REST_MIN_MINUTES) / (REST_MAX_MINUTES - REST_MIN_MINUTES), 0.0, 1.0)
	rest_score = 0.6 + rest_score * 0.4  # Range: 0.6 to 1.0

	# Cone quality: 60% spin, 40% rest
	_cone_quality = spin_score * 0.6 + rest_score * 0.4

	# Flock-Hard (flocculation aid) dosed in the whirlpool → tighter trub cone and
	# better yeast flocculation, so both cone quality and harvest yield rise.
	var fh_bm = _find_brewhouse_manager()
	if fh_bm != null and fh_bm.active_recipe is Dictionary:
		var fh_strength: float = EnzymeDatabase.brew_strength(fh_bm.active_recipe, "flock_hard")
		if fh_strength > 0.0:
			var cbonus: float = float(EnzymeDatabase.get_by_id("flock_hard").get("effect", {}).get("cone_quality_bonus", 0.0))
			_cone_quality = clampf(_cone_quality + cbonus * fh_strength, 0.0, 1.0)

	# Yield: tight cone (1.0) = 98%, loose cone (0.0) = 88%
	_yield_percent = 0.88 + _cone_quality * 0.10

	# Total whirlpool time so far (KO time will be added later)
	_total_whirlpool_minutes = _spin_game_minutes + _rest_target_minutes

	# Cone grade
	var grade: String = _cone_grade(_cone_quality)

	# Update UI with results
	_phase_label.text = "Whirlpool complete!"
	_timer_label.text = "%.0f min total" % _total_whirlpool_minutes

	_cone_visual.set_final_quality(_cone_quality)

	# Show results
	var rest_section = _vbox.get_node_or_null("RestSection")
	if rest_section:
		rest_section.visible = false

	var results_vbox := VBoxContainer.new()
	results_vbox.add_theme_constant_override("separation", 4)
	# Insert before button row
	_vbox.add_child(results_vbox)
	_vbox.move_child(results_vbox, _vbox.get_child_count() - 1)

	_add_result_row(results_vbox, "Cone Quality", "%s (%.0f%%)" % [grade, _cone_quality * 100.0])
	_add_result_row(results_vbox, "Wort Yield", "%.1f%%" % (_yield_percent * 100.0))
	_add_result_row(results_vbox, "Spin Time", "%.0f min" % _spin_game_minutes)
	_add_result_row(results_vbox, "Rest Time", "%.0f min" % _rest_target_minutes)

	# Replace buttons with "Proceed to Knockout"
	_action_btn.visible = true
	_action_btn.text = "Proceed to Knockout"
	_action_btn.disabled = false
	_action_btn.pressed.disconnect(_stop_spin)
	_action_btn.pressed.connect(_finish)
	_cancel_btn.visible = true

func _finish() -> void:
	var result: Dictionary = {
		"cone_quality": _cone_quality,
		"yield_percent": _yield_percent,
		"spin_minutes": _spin_game_minutes,
		"rest_minutes": _rest_target_minutes,
		"total_whirlpool_minutes": _total_whirlpool_minutes,
		"whirlpool_start_hour": _whirlpool_start_hour,
		"wort_srm": _wort_srm,
	}

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	get_tree().paused = false
	whirlpool_complete.emit(result)
	queue_free()

func _cancel() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	get_tree().paused = false
	whirlpool_cancelled.emit()
	queue_free()

func _cone_grade(quality: float) -> String:
	if quality >= 0.9:
		return "Excellent"
	elif quality >= 0.75:
		return "Good"
	elif quality >= 0.55:
		return "Fair"
	else:
		return "Loose"

func _add_result_row(parent: VBoxContainer, label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(140, 0)
	row.add_child(lbl)
	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 14)
	val.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)


## Calculate DMS level based on total time in whirlpool + KO, scaled by SRM.
## Called after KO completes with the total elapsed minutes.
static func calculate_dms(total_minutes: float, srm: float) -> float:
	if total_minutes <= 120.0:
		return 0.0  # Clean — under 2 hours

	# SRM scale: lighter beers (SRM 2-5) = full risk, darker (SRM 30+) = 20% risk
	var srm_factor: float = clampf(1.0 - (srm - 5.0) / 30.0, 0.2, 1.0)

	if total_minutes >= 210.0:
		# Guaranteed DMS — severity scales with how far past 3.5 hours
		var severity: float = clampf((total_minutes - 210.0) / 60.0, 0.3, 1.0)
		return clampf(severity * srm_factor, 0.0, 1.0)
	else:
		# 120-210 min: increasing chance
		var risk: float = (total_minutes - 120.0) / 90.0  # 0 at 120, 1 at 210
		# Use risk as probability — but for gameplay, treat it as level
		return clampf(risk * 0.5 * srm_factor, 0.0, 0.5)


# ─────────────────────────────────────────────────────────────────────────────
# Inner class: Cone Visual — simple drawn representation of the trub cone
# ─────────────────────────────────────────────────────────────────────────────
class _ConeVisual extends Control:
	var _spin_progress: float = 0.0
	var _rest_progress: float = 0.0
	var _spin_score: float = 0.0
	var _final_quality: float = -1.0  # -1 = not finalized

	func set_spin_progress(p: float) -> void:
		_spin_progress = p
		queue_redraw()

	func set_spin_score(s: float) -> void:
		_spin_score = s
		queue_redraw()

	func set_rest_progress(p: float) -> void:
		_rest_progress = p
		queue_redraw()

	func set_final_quality(q: float) -> void:
		_final_quality = q
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var cx: float = w / 2.0
		var cy: float = h / 2.0

		# Vessel outline (simple oval)
		draw_rect(Rect2(cx - 80, cy - 30, 160, 60), Color(0.15, 0.14, 0.12))
		draw_rect(Rect2(cx - 80, cy - 30, 160, 60), Color(0.3, 0.28, 0.24), false, 1.5)

		# Wort fill
		draw_rect(Rect2(cx - 78, cy - 28, 156, 56), Color(0.6, 0.4, 0.1, 0.3))

		# Trub cone — gets tighter with quality
		var quality: float = _final_quality if _final_quality >= 0.0 else _spin_score * _rest_progress
		if quality > 0.0 or _spin_progress > 0.1:
			# Cone width: loose = wide (60px), tight = narrow (15px)
			var cone_width: float = lerpf(60.0, 15.0, quality)
			# Cone height grows with progress
			var progress: float = maxf(_spin_progress, _rest_progress)
			var cone_h: float = 40.0 * progress
			var cone_color := Color(0.45, 0.3, 0.15, 0.7 + quality * 0.3)

			# Draw triangle
			var pts := PackedVector2Array([
				Vector2(cx - cone_width / 2.0, cy + 25),
				Vector2(cx + cone_width / 2.0, cy + 25),
				Vector2(cx, cy + 25 - cone_h),
			])
			draw_colored_polygon(pts, cone_color)

		# Label
		var label_text: String = ""
		if _final_quality >= 0.0:
			if _final_quality >= 0.9:
				label_text = "Tight Cone"
			elif _final_quality >= 0.7:
				label_text = "Good Cone"
			elif _final_quality >= 0.5:
				label_text = "Fair Cone"
			else:
				label_text = "Loose Cone"
		elif _spin_progress > 0.0:
			label_text = "Spinning..."
		draw_string(ThemeDB.fallback_font, Vector2(cx - 30, cy - 32),
			label_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 11,
			Color(0.7, 0.65, 0.55))


# ─────────────────────────────────────────────────────────────────────────────
# Inner class: ValveWheel — scroll wheel control (same as KO minigame)
# ─────────────────────────────────────────────────────────────────────────────
class ValveWheel extends Control:
	signal turned(open_pct: float)
	var _radius: float = 40.0
	var _max_turns: float = 4.0
	var current_turns: float = 0.0
	var scroll_step: float = 0.1
	var _color: Color = Color.WHITE
	var _hover: bool = false
	var selected: bool = false   # keyboard-selected (blinking highlight)
	var _blink: float = 0.0

	func _init(radius: float = 40.0, max_turns: float = 4.0, color: Color = Color.WHITE) -> void:
		_radius = radius
		_max_turns = max_turns
		_color = color
		custom_minimum_size = Vector2(radius * 2, radius * 2)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func reset() -> void:
		current_turns = 0.0
		turned.emit(0.0)
		queue_redraw()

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
		current_turns = clampf(current_turns + float(dir) * scroll_step, 0.0, _max_turns)
		turned.emit(current_turns / _max_turns)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			if event.pressed:
				if event.button_index == MOUSE_BUTTON_WHEEL_UP:
					nudge(1)
					accept_event()
				elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					nudge(-1)
					accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			_hover = true
			queue_redraw()
		elif what == NOTIFICATION_MOUSE_EXIT:
			_hover = false
			queue_redraw()

	func _draw() -> void:
		var cx: float = size.x / 2.0
		var cy: float = size.y / 2.0
		var r: float = _radius - 4.0
		var bg_color := Color(0.12, 0.11, 0.10) if not _hover else Color(0.18, 0.16, 0.14)
		draw_circle(Vector2(cx, cy), r + 2, bg_color)
		draw_arc(Vector2(cx, cy), r, 0.0, TAU, 48, Color(0.3, 0.28, 0.24), 2.0)
		var fill_angle: float = (current_turns / _max_turns) * TAU
		if fill_angle > 0.01:
			draw_arc(Vector2(cx, cy), r - 3, -PI / 2.0, -PI / 2.0 + fill_angle, 32, _color, 4.0)
		var needle_angle: float = -PI / 2.0 + fill_angle
		var needle_end := Vector2(cx + cos(needle_angle) * (r - 8), cy + sin(needle_angle) * (r - 8))
		draw_line(Vector2(cx, cy), needle_end, _color, 2.0)
		draw_circle(Vector2(cx, cy), 4.0, _color)
		# Blinking highlight when keyboard-selected.
		if selected:
			var a: float = clampf(0.55 + 0.4 * sin(_blink * 7.0), 0.12, 0.95)
			draw_arc(Vector2(cx, cy), r + 4, 0.0, TAU, 48, Color(1.0, 0.9, 0.2, a), 4.0)
