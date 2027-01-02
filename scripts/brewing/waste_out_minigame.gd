# waste_out_minigame.gd — Yeast Harvest Waste-Out Minigame
# ─────────────────────────────────────────────────────────────────────────────
# TWO MODES:
#
# A) PATHWAY MODE (player built T + drain + keg coupler on the FV):
#    Shows the VisualValveManager pipeline diagram with clickable valves.
#    Player opens the vessel valve, opens the drain valve to flush trub,
#    watches color in the sight glass (if present) or viscosity meter,
#    then closes drain and opens the keg coupler valve to collect good yeast.
#    Keg auto-stops when full (worse yields). Player can stop early.
#
# B) SIMPLE MODE (only a keg coupler, no drain branch):
#    ALL cone material goes straight into the keg — no waste-out possible.
#    Player gets a fair-quality result with high contamination.
#    Just a progress bar and auto-finish.
#
# Generation affects trub amount and transition clarity (same zones as before).
#
# SCORING (pathway mode):
#   - Trub sent to drain → good
#   - Good yeast sent to keg → good
#   - Trub sent to keg → contamination → viability penalty
#   - Good yeast sent to drain → wasted volume
#   - Keg fills up before player stops → auto-stop, worse yield
#
# SCORING (simple mode):
#   - Fixed fair result: ~70% capture, ~40% contamination
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name WasteOutMinigame

signal harvest_complete(result: Dictionary)
signal harvest_cancelled()
## Fires whenever what's flowing, or where it's going, changes — lets a teaching
## NPC comment live. zone: "trub"/"transition"/"good"/"tail"/"empty"/"none".
signal flow_state_changed(zone: String, to_drain: bool, to_keg: bool)

var _last_flow_key: String = ""

# ─── Configuration (set before calling open()) ──────────────────────────────

var generation: int = 1               # Yeast generation being harvested
var tank_volume_bbl: float = 5.0      # Fermentor volume for calculating harvest amount
var yeast_name: String = "Unknown"    # Display name of the yeast strain
var is_cone_to_cone: bool = false     # True if harvesting direct to another FMT

## Pathway mode configuration — set these before open() for full mode
var pathway_mode: bool = false
var has_sight_glass: bool = false
var pathway_parts: Array = []          # All ConnectableParts on the pathway
var pathway_valve_parts: Array = []    # Toggleable valve/drain parts
var vessel_valve_node = null            # The FV's TankValve node
var keg_coupler_part = null             # ConnectablePart (keg_coupler)
var drain_part = null                   # ConnectablePart (drain_hose)
var keg_capacity_pints: float = 40.0   # Yeast keg = 5 gal = 40 pints

# ─── Internal State ──────────────────────────────────────────────────────────

## Progress 0.0 → 1.0 as the cone drains
var _drain_progress: float = 0.0

## Drain speed (progress per second)
var _drain_speed: float = 0.0

## Total cone material (pints) — ~4% of batch volume
var _total_cone_pints: float = 0.0

## Zone boundaries (0.0 → 1.0 on progress)
var _trub_end: float = 0.30
var _good_start: float = 0.35
var _good_end: float = 0.70
var _tail_end: float = 0.80
var _transition_width: float = 0.05

## Flow tracking (pathway mode)
var _pints_to_keg: float = 0.0
var _trub_pints_to_keg: float = 0.0
var _good_pints_to_keg: float = 0.0
var _good_pints_to_drain: float = 0.0
var _keg_full: bool = false

## State flags
var _finished: bool = false
var _simple_started: bool = false

## Zone enum for readability
enum Zone { TRUB, TRANSITION, GOOD, TAIL, EMPTY }

# ─── UI References ──────────────────────────────────────────────────────────

var _vis: VisualValveManager = null  # Pipeline diagram (pathway mode)
var _stream_rect: ColorRect = null   # Sight glass color display
var _color_label: Label = null
var _viscosity_bar: ProgressBar = null
var _viscosity_label: Label = null
var _progress_bar: ProgressBar = null
var _progress_label: Label = null
var _status_label: Label = null
var _keg_label: Label = null         # "Keg: X / Y pints"
var _yeast_visual: Control = null    # Animated yeast slurry visual
var _health_label: Label = null      # "Dead Trub", "Healthy", etc.

# ─── Setup ───────────────────────────────────────────────────────────────────

func open() -> void:
	name = "WasteOutMinigame"
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	_calculate_zones()

	# Drain speed: ~15 seconds for a 5 BBL tank
	_drain_speed = 1.0 / (15.0 * clampf(tank_volume_bbl / 5.0, 0.8, 3.0))

	# Total cone material: ~4% of batch
	_total_cone_pints = cone_pints(tank_volume_bbl)

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	if pathway_mode:
		_build_pathway_ui()
	else:
		_build_simple_ui()

static func cone_pints(bbl: float) -> float:
	return bbl * 31.0 * 0.04 * 8.0  # bbl→gal→pints * 4%

func _calculate_zones() -> void:
	if generation <= 3:
		_trub_end = 0.28
		_good_start = 0.32
		_good_end = 0.72
		_tail_end = 0.78
		_transition_width = 0.04
	elif generation <= 5:
		_trub_end = 0.34
		_good_start = 0.40
		_good_end = 0.68
		_tail_end = 0.76
		_transition_width = 0.06
	elif generation <= 7:
		_trub_end = 0.38
		_good_start = 0.44
		_good_end = 0.64
		_tail_end = 0.74
		_transition_width = 0.08
	elif generation <= 9:
		_trub_end = 0.44
		_good_start = 0.50
		_good_end = 0.60
		_tail_end = 0.70
		_transition_width = 0.10
	else:
		_trub_end = 0.50
		_good_start = 0.56
		_good_end = 0.56
		_tail_end = 0.66
		_transition_width = 0.14

# ─── Zone Helper ─────────────────────────────────────────────────────────────

func _get_zone() -> int:
	var p: float = _drain_progress
	if p < _trub_end:
		return Zone.TRUB
	elif p < _good_start:
		return Zone.TRANSITION
	elif p < _good_end:
		return Zone.GOOD
	elif p < _tail_end:
		return Zone.TAIL
	else:
		return Zone.EMPTY

# ═════════════════════════════════════════════════════════════════════════════
# PATHWAY MODE — Full pipeline with valve control
# ═════════════════════════════════════════════════════════════════════════════

func _build_pathway_ui() -> void:
	# Dim background
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	# Main panel — tall to fit pipeline + meters
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(620, 620)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -310
	panel.offset_top = -310
	panel.offset_right = 310
	panel.offset_bottom = 310
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Yeast Harvest — Waste Out"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var info := Label.new()
	info.text = "%s — Gen %d" % [yeast_name, generation]
	info.add_theme_font_size_override("font_size", 13)
	info.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(info)

	var hint := Label.new()
	hint.text = "Open drain valve to flush trub. Watch the color, then switch flow to the keg."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	vbox.add_child(HSeparator.new())

	# ── Sight Glass + Viscosity Row ──
	var meters_row := HBoxContainer.new()
	meters_row.add_theme_constant_override("separation", 12)
	vbox.add_child(meters_row)

	# Sight Glass (only if present)
	if has_sight_glass:
		var sg_vbox := VBoxContainer.new()
		sg_vbox.add_theme_constant_override("separation", 4)
		sg_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		meters_row.add_child(sg_vbox)

		var sg_header := Label.new()
		sg_header.text = "Sight Glass"
		sg_header.add_theme_font_size_override("font_size", 12)
		sg_header.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		sg_vbox.add_child(sg_header)

		_stream_rect = ColorRect.new()
		_stream_rect.custom_minimum_size = Vector2(0, 60)
		_stream_rect.color = Color(0.15, 0.10, 0.05)
		_stream_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sg_vbox.add_child(_stream_rect)

		_color_label = Label.new()
		_color_label.text = "No flow"
		_color_label.add_theme_font_size_override("font_size", 11)
		_color_label.add_theme_color_override("font_color", Color(0.5, 0.48, 0.4))
		_color_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sg_vbox.add_child(_color_label)
	else:
		var no_sg := Label.new()
		no_sg.text = "No sight glass — flying blind!\nWatch the viscosity meter."
		no_sg.add_theme_font_size_override("font_size", 11)
		no_sg.add_theme_color_override("font_color", Color(0.85, 0.6, 0.3))
		no_sg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		no_sg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		meters_row.add_child(no_sg)

	# Viscosity
	var visc_vbox := VBoxContainer.new()
	visc_vbox.add_theme_constant_override("separation", 4)
	visc_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meters_row.add_child(visc_vbox)

	var visc_header := Label.new()
	visc_header.text = "Viscosity"
	visc_header.add_theme_font_size_override("font_size", 12)
	visc_header.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	visc_vbox.add_child(visc_header)

	var visc_bar_row := HBoxContainer.new()
	visc_vbox.add_child(visc_bar_row)

	var thin_lbl := Label.new()
	thin_lbl.text = "Thin"
	thin_lbl.add_theme_font_size_override("font_size", 10)
	thin_lbl.add_theme_color_override("font_color", Color(0.5, 0.48, 0.4))
	visc_bar_row.add_child(thin_lbl)

	_viscosity_bar = ProgressBar.new()
	_viscosity_bar.max_value = 100.0
	_viscosity_bar.value = 0.0
	_viscosity_bar.custom_minimum_size = Vector2(120, 18)
	_viscosity_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	visc_bar_row.add_child(_viscosity_bar)

	var thick_lbl := Label.new()
	thick_lbl.text = "Thick"
	thick_lbl.add_theme_font_size_override("font_size", 10)
	thick_lbl.add_theme_color_override("font_color", Color(0.5, 0.48, 0.4))
	visc_bar_row.add_child(thick_lbl)

	_viscosity_label = Label.new()
	_viscosity_label.text = "—"
	_viscosity_label.add_theme_font_size_override("font_size", 11)
	_viscosity_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	_viscosity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	visc_vbox.add_child(_viscosity_label)

	# ── Yeast Visual ──
	var yeast_row := HBoxContainer.new()
	yeast_row.add_theme_constant_override("separation", 8)
	vbox.add_child(yeast_row)

	_yeast_visual = _YeastSlurryVisual.new()
	_yeast_visual.custom_minimum_size = Vector2(80, 60)
	yeast_row.add_child(_yeast_visual)

	var health_vbox := VBoxContainer.new()
	health_vbox.add_theme_constant_override("separation", 2)
	health_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	yeast_row.add_child(health_vbox)

	var yeast_header := Label.new()
	yeast_header.text = "Yeast Slurry"
	yeast_header.add_theme_font_size_override("font_size", 12)
	yeast_header.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	health_vbox.add_child(yeast_header)

	_health_label = Label.new()
	_health_label.text = "Waiting for flow..."
	_health_label.add_theme_font_size_override("font_size", 13)
	_health_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	_health_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	health_vbox.add_child(_health_label)

	vbox.add_child(HSeparator.new())

	# ── Pipeline Diagram (VisualValveManager) ──
	var pipe_header := Label.new()
	pipe_header.text = "Pipeline — Click valves to control flow"
	pipe_header.add_theme_font_size_override("font_size", 12)
	pipe_header.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	pipe_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(pipe_header)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 160)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vbox.add_child(scroll)

	_vis = VisualValveManager.new()
	_vis.setup(pathway_parts, pathway_valve_parts, "FMT", vessel_valve_node)
	scroll.add_child(_vis)

	vbox.add_child(HSeparator.new())

	# ── Progress + Keg + Status ──
	_progress_bar = ProgressBar.new()
	_progress_bar.max_value = 100.0
	_progress_bar.value = 0.0
	_progress_bar.custom_minimum_size = Vector2(0, 12)
	_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(_progress_bar)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 16)
	vbox.add_child(bottom_row)

	_progress_label = Label.new()
	_progress_label.text = "Cone: 0%"
	_progress_label.add_theme_font_size_override("font_size", 11)
	_progress_label.add_theme_color_override("font_color", Color(0.5, 0.48, 0.4))
	bottom_row.add_child(_progress_label)

	_keg_label = Label.new()
	_keg_label.text = "Keg: 0 / %.0f pints" % keg_capacity_pints
	_keg_label.add_theme_font_size_override("font_size", 11)
	_keg_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	_keg_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_keg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bottom_row.add_child(_keg_label)

	# Status
	_status_label = Label.new()
	_status_label.text = "Open the vessel valve and drain valve to start flushing trub."
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	# Cancel
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel Harvest"
	cancel_btn.custom_minimum_size = Vector2(0, 34)
	cancel_btn.pressed.connect(_on_cancel)
	vbox.add_child(cancel_btn)

# ─── Pathway Mode Process ────────────────────────────────────────────────────

func _process(delta: float) -> void:
	if _finished:
		return

	if pathway_mode:
		_process_pathway(delta)
	else:
		_process_simple(delta)

func _process_pathway(delta: float) -> void:
	if _vis == null:
		return

	# Check where flow is going
	var vessel_open: bool = _vis.is_vessel_valve_open()
	var to_drain: bool = vessel_open and drain_part != null and _vis.does_flow_reach(drain_part)
	var to_keg: bool = vessel_open and keg_coupler_part != null and _vis.does_flow_reach(keg_coupler_part)

	var is_flowing: bool = vessel_open and (to_drain or to_keg)
	_emit_flow_state("none" if not is_flowing else _zone_name(_get_zone()), to_drain, to_keg)

	# Update status text based on flow state
	if not vessel_open:
		_set_status("Vessel valve closed — no flow.", Color(0.9, 0.6, 0.3))
	elif not to_drain and not to_keg:
		_set_status("All valves closed downstream — open drain or keg valve.", Color(0.9, 0.6, 0.3))
	elif to_drain and to_keg:
		_set_status("WARNING: Flow to drain AND keg! Close one valve!", Color(0.9, 0.3, 0.2))
	elif to_drain:
		var zone = _get_zone()
		if zone == Zone.TRUB or zone == Zone.TRANSITION:
			_set_status("Flushing trub to drain... good.", Color(0.7, 0.85, 0.5))
		elif zone == Zone.GOOD:
			_set_status("Good yeast flowing to drain! Switch to keg!", Color(0.9, 0.3, 0.2))
		else:
			_set_status("Thin yeast flowing to drain.", Color(0.7, 0.65, 0.55))
	elif to_keg:
		var zone = _get_zone()
		if zone == Zone.TRUB or zone == Zone.TRANSITION:
			_set_status("Trub going into keg — contamination!", Color(0.9, 0.4, 0.3))
		elif zone == Zone.GOOD:
			_set_status("COLLECTING — good yeast flowing to keg!", Color(0.4, 0.9, 0.4))
		elif zone == Zone.TAIL:
			_set_status("Thinning out — close keg valve soon.", Color(0.95, 0.85, 0.3))
		else:
			_set_status("Watery — just beer/water going to keg.", Color(0.7, 0.65, 0.55))

	if not is_flowing:
		# Update meters even when paused (show current state)
		_update_pathway_meters()
		return

	# Advance drain progress
	var progress_delta: float = _drain_speed * delta
	_drain_progress = clampf(_drain_progress + progress_delta, 0.0, 1.0)

	# How many pints flowed this frame
	var pints_this_frame: float = _total_cone_pints * progress_delta

	# Distribute pints based on flow state
	var zone: int = _get_zone()
	if to_drain and to_keg:
		# Split 50/50 — bad situation (multi-path)
		_add_pints_to_keg(pints_this_frame * 0.5, zone)
		_add_pints_to_drain(pints_this_frame * 0.5, zone)
	elif to_keg:
		_add_pints_to_keg(pints_this_frame, zone)
	elif to_drain:
		_add_pints_to_drain(pints_this_frame, zone)

	# Update visuals
	_update_pathway_meters()

	# Check keg full
	if _pints_to_keg >= keg_capacity_pints:
		_pints_to_keg = keg_capacity_pints
		_keg_full = true
		_finish_pathway_harvest()
		return

	# Check cone empty
	if _drain_progress >= 1.0:
		_finish_pathway_harvest()

func _add_pints_to_keg(pints: float, zone: int) -> void:
	_pints_to_keg += pints
	match zone:
		Zone.TRUB:
			_trub_pints_to_keg += pints
		Zone.TRANSITION:
			_trub_pints_to_keg += pints * 0.5
			_good_pints_to_keg += pints * 0.5
		Zone.GOOD:
			_good_pints_to_keg += pints
		Zone.TAIL:
			# Tail = weak/diluted cells, partial value
			_good_pints_to_keg += pints * 0.3
		Zone.EMPTY:
			pass  # Just beer/water — dilution

func _add_pints_to_drain(pints: float, zone: int) -> void:
	match zone:
		Zone.GOOD:
			_good_pints_to_drain += pints
		Zone.TRANSITION:
			_good_pints_to_drain += pints * 0.3
		_:
			pass  # Trub/tail to drain is fine

# ─── Pathway Visual Updates ──────────────────────────────────────────────────

func _update_pathway_meters() -> void:
	var p: float = _drain_progress

	var vessel_open: bool = _vis.is_vessel_valve_open() if _vis else false
	var any_flow: bool = vessel_open and (
		(drain_part != null and _vis.does_flow_reach(drain_part)) or
		(keg_coupler_part != null and _vis.does_flow_reach(keg_coupler_part)))

	# Sight glass color (only if present)
	var color_data: Array = _get_stream_color(p)
	if _stream_rect:
		if any_flow and p > 0.001:
			_stream_rect.color = color_data[0]
			if _color_label:
				_color_label.text = color_data[1]
		else:
			_stream_rect.color = Color(0.15, 0.10, 0.08, 0.3)

	# Viscosity meter
	if _viscosity_bar:
		var visc_val: float = _get_viscosity(p)
		_viscosity_bar.value = visc_val
		if _viscosity_label:
			_viscosity_label.text = _get_viscosity_text(p)

	# Progress bar + labels
	if _progress_bar:
		_progress_bar.value = p * 100.0
	if _progress_label:
		_progress_label.text = "Cone: %d%%" % int(p * 100.0)
	if _keg_label:
		_keg_label.text = "Keg: %.1f / %.0f pints" % [_pints_to_keg, keg_capacity_pints]

	# Yeast visual + health label
	var zone = _get_zone()
	if _yeast_visual and _yeast_visual is _YeastSlurryVisual:
		_yeast_visual.zone = zone
		_yeast_visual.progress = p
		_yeast_visual.is_flowing = any_flow
		_yeast_visual.queue_redraw()

	if _health_label:
		if not any_flow:
			_health_label.text = "No flow"
			_health_label.add_theme_color_override("font_color", Color(0.5, 0.48, 0.4))
		else:
			var health_info: Array = _get_yeast_health_text(zone)
			_health_label.text = health_info[0]
			_health_label.add_theme_color_override("font_color", health_info[1])


func _on_cancel() -> void:
	harvest_cancelled.emit()
	_close_menu()
# ─── Simple Mode ─────────────────────────────────────────────────────────────

func _build_simple_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 260)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -200
	panel.offset_top = -130
	panel.offset_right = 200
	panel.offset_bottom = 130
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Yeast Harvest — Simple Mode"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var info := Label.new()
	info.text = "No drain branch — all cone material goes to keg.\nResult will have higher contamination."
	info.add_theme_font_size_override("font_size", 12)
	info.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(info)

	_progress_bar = ProgressBar.new()
	_progress_bar.custom_minimum_size = Vector2(350, 24)
	_progress_bar.max_value = 100.0
	vbox.add_child(_progress_bar)

	_status_label = Label.new()
	_status_label.text = "Draining cone into keg..."
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_status_label)

	_simple_started = true

func _process_simple(delta: float) -> void:
	if _finished or not _simple_started:
		return
	_drain_progress += _drain_speed * delta
	if _progress_bar:
		_progress_bar.value = _drain_progress * 100.0
	if _drain_progress >= 1.0:
		_drain_progress = 1.0
		_finish_simple_harvest()

func _finish_simple_harvest() -> void:
	_finished = true
	# Simple mode: fixed fair result with high contamination
	var capture_pct := 0.70
	var contamination := 0.40
	var harvested_pints := _total_cone_pints * capture_pct
	var result := {
		"yeast_name": yeast_name,
		"generation": generation,
		"harvested_pints": harvested_pints,
		"contamination": contamination,
		"capture_efficiency": capture_pct,
		"good_capture": capture_pct,
		"good_zone_scale": _good_zone_scale(),
		"grade": "Fair (no drain)",
		"mode": "simple",
	}
	_set_status("Done! Keg filled.", Color(0.5, 0.9, 0.5))
	await get_tree().create_timer(1.5).timeout
	harvest_complete.emit(result)
	_close_menu()

# ─── Pathway Finish ──────────────────────────────────────────────────────────

func _finish_pathway_harvest() -> void:
	_finished = true

	# Calculate quality
	var total_to_keg := _pints_to_keg
	if total_to_keg <= 0.0:
		harvest_cancelled.emit()
		_close_menu()
		return

	var good_ratio = _good_pints_to_keg / max(total_to_keg, 0.001)
	var contamination = _trub_pints_to_keg / max(total_to_keg, 0.001)
	var available: float = _available_good_pints()
	var wasted = _good_pints_to_drain / max(available, 0.001)  # fraction of good yeast lost
	var good_capture: float = clampf(_good_pints_to_keg / max(available, 0.001), 0.0, 1.0)
	var beer_pints: float = maxf(total_to_keg - _good_pints_to_keg - _trub_pints_to_keg, 0.0)

	var result := {
		"yeast_name": yeast_name,
		"generation": generation,
		"harvested_pints": total_to_keg,
		"contamination": contamination,
		"capture_efficiency": good_ratio,
		"good_capture": good_capture,
		"good_zone_scale": _good_zone_scale(),
		"beer_pints_to_keg": beer_pints,
		"wasted_good_yeast": wasted,
		"keg_full": _keg_full,
		"grade": _grade_for(good_capture, contamination),
		"mode": "pathway",
	}

	_set_status("Harvest complete!", Color(0.5, 0.9, 0.5))
	await get_tree().create_timer(1.5).timeout
	harvest_complete.emit(result)
	_close_menu()

# ─── Helpers ─────────────────────────────────────────────────────────────────

func _zone_name(zone: int) -> String:
	match zone:
		Zone.TRUB: return "trub"
		Zone.TRANSITION: return "transition"
		Zone.GOOD: return "good"
		Zone.TAIL: return "tail"
	return "empty"

func _emit_flow_state(zone: String, to_drain: bool, to_keg: bool) -> void:
	var key: String = "%s|%s|%s" % [zone, to_drain, to_keg]
	if key == _last_flow_key:
		return
	_last_flow_key = key
	flow_state_changed.emit(zone, to_drain, to_keg)

## Pints of collectable yeast in this cone, weighted the same way
## _add_pints_to_keg credits them (transition half, tail 30%).
func _available_good_pints() -> float:
	var span: float = (_good_end - _good_start) \
		+ 0.5 * (_good_start - _trub_end) \
		+ 0.3 * (_tail_end - _good_end)
	return _total_cone_pints * maxf(span, 0.0)

## How big this generation's collectable layer is next to young (gen 1-3)
## yeast. Tired yeast leaves less to catch even with perfect valve work.
func _good_zone_scale() -> float:
	var young: float = (0.72 - 0.32) + 0.5 * (0.32 - 0.28) + 0.3 * (0.78 - 0.72)
	return clampf(_available_good_pints() / maxf(_total_cone_pints * young, 0.001), 0.0, 1.0)

func _grade_for(good_capture: float, contamination: float) -> String:
	if good_capture >= 0.85 and contamination <= 0.05:
		return "Excellent"
	if good_capture >= 0.65 and contamination <= 0.15:
		return "Good"
	if good_capture >= 0.40 and contamination <= 0.30:
		return "Fair"
	return "Poor"

func _set_status(text: String, color: Color = Color(0.9, 0.85, 0.7)) -> void:
	if _status_label:
		_status_label.text = text
		_status_label.add_theme_color_override("font_color", color)

func _get_stream_color(progress: float) -> Array:
	# Returns [Color, String label] based on where we are in the drain
	var zone = _get_zone()
	match zone:
		Zone.TRUB:
			var t = progress / max(_trub_end, 0.01)
			var c = Color(0.25, 0.18, 0.10).lerp(Color(0.35, 0.28, 0.18), t)
			return [c, "Dark trub"]
		Zone.TRANSITION:
			return [Color(0.55, 0.45, 0.30), "Transition"]
		Zone.GOOD:
			return [Color(0.85, 0.82, 0.70), "Creamy yeast"]
		Zone.TAIL:
			return [Color(0.70, 0.68, 0.55), "Thinning out"]
		Zone.EMPTY:
			return [Color(0.45, 0.40, 0.30, 0.4), "Empty"]
	return [Color(0.3, 0.25, 0.18), "Unknown"]

## Viscosity value (0-100) based on drain progress.
func _get_viscosity(p: float) -> float:
	var zone = _get_zone()
	match zone:
		Zone.TRUB:
			return 85.0 + (p / max(_trub_end, 0.01)) * 10.0  # Very thick trub
		Zone.TRANSITION:
			return 70.0 - ((p - _trub_end) / max(_good_start - _trub_end, 0.01)) * 20.0
		Zone.GOOD:
			return 45.0 + sin(p * 10.0) * 5.0  # Nice creamy consistency
		Zone.TAIL:
			return 25.0 - ((p - _good_end) / max(_tail_end - _good_end, 0.01)) * 10.0
		Zone.EMPTY:
			return 5.0
	return 50.0

## Viscosity text label.
func _get_viscosity_text(p: float) -> String:
	var v = _get_viscosity(p)
	if v > 80.0:
		return "Very thick — heavy trub"
	elif v > 60.0:
		return "Thick — mixed material"
	elif v > 35.0:
		return "Creamy — good yeast"
	elif v > 15.0:
		return "Thin — diluting"
	else:
		return "Watery — mostly beer"

## Health text + color for each zone.
func _get_yeast_health_text(zone: int) -> Array:
	match zone:
		Zone.TRUB:
			return ["Dead cells & trub — dump this!\nDark, chunky, dead yeast and hop debris.", Color(0.85, 0.35, 0.25)]
		Zone.TRANSITION:
			return ["Transition — getting cleaner.\nMix of dead and live cells.", Color(0.9, 0.75, 0.3)]
		Zone.GOOD:
			return ["Healthy yeast! Collect this!\nCreamy white, active cells.", Color(0.4, 0.9, 0.4)]
		Zone.TAIL:
			return ["Thinning out — fewer cells.\nMostly beer with sparse yeast.", Color(0.8, 0.75, 0.5)]
		Zone.EMPTY:
			return ["Empty — just beer/water.", Color(0.5, 0.48, 0.4)]
	return ["—", Color(0.5, 0.48, 0.4)]

func _close_menu() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	queue_free()

# ═════════════════════════════════════════════════════════════════════════════
# Yeast Slurry Visual — draws animated yeast particles in a small window
# ═════════════════════════════════════════════════════════════════════════════

class _YeastSlurryVisual extends Control:
	var zone: int = 0  # WasteOutMinigame.Zone
	var progress: float = 0.0
	var is_flowing: bool = false

	func _draw() -> void:
		var w = size.x
		var h = size.y

		# Background (glass container look)
		draw_rect(Rect2(0, 0, w, h), Color(0.10, 0.09, 0.07))
		draw_rect(Rect2(2, 2, w - 4, h - 4), Color(0.14, 0.12, 0.10))

		if not is_flowing:
			draw_string(ThemeDB.fallback_font, Vector2(w / 2 - 16, h / 2 + 4),
				"---", HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color(0.4, 0.38, 0.34))
			return

		# Liquid fill based on progress (fills from bottom)
		var fill_h = h - 4
		var fill_rect = Rect2(2, 2, w - 4, fill_h)

		# Background liquid color based on zone
		var liquid_col: Color = _zone_liquid_color()
		draw_rect(fill_rect, liquid_col)

		# Draw yeast particles/blobs
		# Seed the "random" positions from progress so they animate
		var particle_count: int = _zone_particle_count()
		var base_seed: float = progress * 137.0
		for i in range(particle_count):
			var seed_val: float = base_seed + float(i) * 31.7
			var px: float = 4.0 + fmod(sin(seed_val * 1.3) * 0.5 + 0.5, 1.0) * (w - 8.0)
			# Particles float/sink based on zone
			var py_base: float = fmod(cos(seed_val * 0.7) * 0.5 + 0.5, 1.0)
			# In trub zone, particles sink to bottom; in good zone, more evenly spread
			if zone == 0:  # TRUB
				py_base = 0.5 + py_base * 0.5  # bottom half
			elif zone == 2:  # GOOD
				py_base = 0.15 + py_base * 0.7  # spread out
			var py: float = 4.0 + py_base * (h - 8.0)
			var radius: float = _zone_particle_size(seed_val)
			var col: Color = _zone_particle_color(seed_val)
			draw_circle(Vector2(px, py), radius, col)

		# Glass border
		draw_rect(Rect2(0, 0, w, h), Color(0.35, 0.32, 0.28), false, 1.5)

	func _zone_liquid_color() -> Color:
		match zone:
			0:  # TRUB
				return Color(0.18, 0.12, 0.06)  # Dark murky brown
			1:  # TRANSITION
				return Color(0.30, 0.25, 0.15)  # Brownish
			2:  # GOOD
				return Color(0.65, 0.62, 0.50)  # Creamy off-white
			3:  # TAIL
				return Color(0.50, 0.48, 0.38)  # Pale yellowish
			4:  # EMPTY
				return Color(0.40, 0.38, 0.30, 0.3)  # Pale beer
		return Color(0.2, 0.18, 0.12)

	func _zone_particle_count() -> int:
		match zone:
			0: return 18   # Lots of chunky dead cells
			1: return 14   # Mixed
			2: return 12   # Uniform healthy cells
			3: return 6    # Sparse
			4: return 2    # Almost none
		return 8

	func _zone_particle_size(seed_val: float) -> float:
		var base: float = fmod(abs(sin(seed_val * 2.1)), 1.0)
		match zone:
			0:  # TRUB — big chunky debris
				return 3.0 + base * 4.0
			1:  # TRANSITION — mixed sizes
				return 2.0 + base * 3.0
			2:  # GOOD — uniform small cells
				return 1.5 + base * 1.5
			3:  # TAIL — tiny scattered
				return 1.0 + base * 1.0
			4:  # EMPTY
				return 0.8
		return 2.0

	func _zone_particle_color(seed_val: float) -> Color:
		var t: float = fmod(abs(cos(seed_val * 1.8)), 1.0)
		match zone:
			0:  # TRUB — dark brown/green dead cells, some dark chunks
				return Color(0.30, 0.22, 0.10).lerp(Color(0.20, 0.25, 0.12), t)
			1:  # TRANSITION — brown to tan
				return Color(0.45, 0.35, 0.20).lerp(Color(0.60, 0.55, 0.40), t)
			2:  # GOOD — creamy white healthy cells
				return Color(0.90, 0.88, 0.78).lerp(Color(0.95, 0.92, 0.82), t)
			3:  # TAIL — pale, sparse
				return Color(0.75, 0.72, 0.60).lerp(Color(0.65, 0.62, 0.50), t)
			4:  # EMPTY — faint
				return Color(0.50, 0.48, 0.40, 0.4)
		return Color(0.5, 0.45, 0.35)
