# lauter_flow_panel.gd
# ─────────────────────────────────────────────────────────────────────────────
# Pop-up flow control panel for the lautering process.
# The player opens this by clicking the Mash Tun during lautering, or
# automatically when they press "Start Lautering".
#
# LAYOUT:
#   LEFT:   Vertical grain bed health bar (fills bottom-to-top, color-coded)
#   CENTER: Wort collected progress, clarity, timer, safe zone, status
#   RIGHT:  Two valve hand wheels (Runoff & Sparge) — scroll to turn
#
# The lauter simulation keeps running in the background even with this
# panel open. The player can close it and walk away at any time.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer

var _lauter: LauterMinigame = null

# UI nodes — left column (vertical health bar)
var _bed_health_draw: VerticalHealthBar
var _bed_health_label: Label

# UI nodes — center column
var _title_label: Label
var _thickness_label: Label
var _kettle_draw: MiniKettle
var _clarity_label: Label
var _timer_label: Label
var _stuck_label: Label
var _safe_zone_label: Label
var _status_label: Label

# UI nodes — right column (valve wheels)
var _runoff_wheel: FlowWheel
var _runoff_value_label: Label
var _sparge_wheel: FlowWheel
var _sparge_value_label: Label

# Keyboard valve control: Left/Right pick a valve (it blinks), Up/Down turn it.
# The mouse wheel / trackpad still turn whichever valve is hovered.
var _kb_dials: Array = []
var _kb_sel: int = 0

# ═══════════════════════════════════════════════════════════════════════════════
# INNER CLASS: VerticalHealthBar — custom drawn vertical bar (bottom-to-top)
# ═══════════════════════════════════════════════════════════════════════════════

class VerticalHealthBar extends Control:
	var value: float = 100.0    # 0-100
	var max_value: float = 100.0

	func _init() -> void:
		custom_minimum_size = Vector2(40, 260)

	func _draw() -> void:
		var w = size.x
		var h = size.y

		# Background (dark)
		draw_rect(Rect2(0, 0, w, h), Color(0.12, 0.1, 0.08))

		# Filled portion (bottom-to-top)
		var fill_ratio = clampf(value / max_value, 0.0, 1.0)
		var fill_h = h * fill_ratio

		# Color based on health level
		var bar_color: Color
		if value > 60:
			bar_color = Color(0.3, 0.75, 0.3)    # green
		elif value > 30:
			bar_color = Color(0.85, 0.7, 0.2)    # yellow
		else:
			bar_color = Color(0.9, 0.3, 0.2)     # red

		if fill_h > 0:
			draw_rect(Rect2(0, h - fill_h, w, fill_h), bar_color)

		# Border
		draw_rect(Rect2(0, 0, w, h), Color(0.5, 0.45, 0.35, 0.6), false, 2.0)

		# Danger zone line at 30%
		var danger_y = h - (h * 0.30)
		draw_line(Vector2(0, danger_y), Vector2(w, danger_y), Color(1.0, 0.4, 0.3, 0.4), 1.0)

	func set_health(val: float) -> void:
		value = val
		queue_redraw()

# ═══════════════════════════════════════════════════════════════════════════════
# INNER CLASS: MiniKettle — draws a small boil kettle with a rising fill level
# Matches the visual style of the in-world vessel (colored rectangle) but adds
# a liquid fill that rises from the bottom as wort is collected.
# ═══════════════════════════════════════════════════════════════════════════════

class MiniKettle extends Control:
	var fill_percent: float = 0.0    # 0-100
	var kettle_label: String = "Boil Kettle"

	func _init() -> void:
		custom_minimum_size = Vector2(140, 180)

	func _draw() -> void:
		var w = size.x
		var h = size.y

		# Kettle dimensions (centered, with padding for label space)
		var pad_top = 20.0     # space for title above
		var pad_bot = 30.0     # space for % label below
		var pad_side = 10.0
		var kx = pad_side
		var ky = pad_top
		var kw = w - pad_side * 2.0
		var kh = h - pad_top - pad_bot

		# ── Kettle body (steel grey background — same as vessel EMPTY color) ──
		var steel_color = Color(0.50, 0.52, 0.56, 1.0)
		draw_rect(Rect2(kx, ky, kw, kh), steel_color)

		# ── Wort fill (rises from bottom, color shifts amber → bright gold) ──
		var t = clampf(fill_percent / 100.0, 0.0, 1.0)
		var fill_h = kh * t
		if fill_h > 0:
			# Same color ramp as vessel.gd set_fill_percent: dim amber → bright gold
			var wort_color = Color(0.7, 0.50, 0.15).lerp(Color(1.0, 0.9, 0.4), t)
			draw_rect(Rect2(kx, ky + kh - fill_h, kw, fill_h), wort_color)

		# ── Kettle rim (top edge — slightly lighter, like a lip) ──
		var rim_h = 4.0
		draw_rect(Rect2(kx - 2, ky - rim_h, kw + 4, rim_h), Color(0.6, 0.62, 0.66))

		# ── Kettle border ──
		draw_rect(Rect2(kx, ky, kw, kh), Color(0.65, 0.63, 0.58, 0.7), false, 2.0)

		# ── Legs (two small rectangles at the bottom) ──
		var leg_w = 8.0
		var leg_h = 10.0
		var leg_y = ky + kh
		draw_rect(Rect2(kx + kw * 0.2 - leg_w / 2.0, leg_y, leg_w, leg_h), Color(0.45, 0.45, 0.48))
		draw_rect(Rect2(kx + kw * 0.8 - leg_w / 2.0, leg_y, leg_w, leg_h), Color(0.45, 0.45, 0.48))

		# ── Title label (above kettle) ──
		var font = ThemeDB.fallback_font
		var font_size = 12
		var title_pos = Vector2(w / 2.0, ky - rim_h - 4)
		draw_string(font, title_pos, kettle_label, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, Color(0.75, 0.7, 0.6))

		# ── Fill percentage (centered inside kettle, large text) ──
		var pct_font_size = 22
		var pct_text = "%d%%" % int(fill_percent)
		var pct_y = ky + kh / 2.0 + 8.0
		# Text color: bright on dark wort, dark on empty steel
		var text_color: Color
		if t > 0.4:
			text_color = Color(1.0, 1.0, 1.0, 0.95)
		else:
			text_color = Color(1.0, 0.95, 0.7, 0.9)
		draw_string(font, Vector2(w / 2.0, pct_y), pct_text, HORIZONTAL_ALIGNMENT_CENTER, w, pct_font_size, text_color)

	func set_fill(pct: float) -> void:
		fill_percent = clampf(pct, 0.0, 100.0)
		queue_redraw()

# ═══════════════════════════════════════════════════════════════════════════════
# INNER CLASS: FlowWheel — a hand wheel you scroll to control flow rate
# Same feel as the mash-in globe valve wheels.
# ═══════════════════════════════════════════════════════════════════════════════

class FlowWheel extends Control:
	signal turned(open_pct: float)

	var wheel_radius: float = 50.0
	var total_turns: float  = 4.0     # 4 full rotations for 0-100%
	var current_turns: float = 0.0
	var scroll_step: float  = 0.04    # ~1% per scroll tick
	var rim_color: Color    = Color(0.7, 0.55, 0.3)
	var spoke_color: Color  = Color(0.8, 0.65, 0.4)
	var _hovered: bool      = false
	var _disabled: bool     = false
	var selected: bool      = false   # keyboard-selected (blinking highlight)
	var _blink: float       = 0.0

	func _init(radius: float = 50.0, turns: float = 4.0,
			color: Color = Color(0.7, 0.55, 0.3)) -> void:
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

		# Dim the wheel if disabled (stuck state)
		var alpha = 0.35 if _disabled else 1.0
		var rc = Color(rim_color.r, rim_color.g, rim_color.b, alpha)
		var sc = Color(spoke_color.r, spoke_color.g, spoke_color.b, alpha)

		# Outer rim (thick ring)
		var rim_w = r * 0.14
		draw_arc(center, r, 0, TAU, 64, rc, rim_w)

		# Inner hub
		draw_circle(center, r * 0.18, rc)

		# Spokes — 5 spokes that rotate with current_turns
		var angle_offset = current_turns * TAU
		var spoke_count = 5
		for i in range(spoke_count):
			var angle = angle_offset + i * (TAU / float(spoke_count))
			var inner_pt = center + Vector2.from_angle(angle) * r * 0.22
			var outer_pt = center + Vector2.from_angle(angle) * (r - rim_w * 0.6)
			draw_line(inner_pt, outer_pt, sc, max(2.0, r * 0.06))

		# Highlight ring when hovered (and not disabled)
		if _hovered and not _disabled:
			draw_arc(center, r + 5, 0, TAU, 64, Color(1.0, 1.0, 1.0, 0.35), 2.0)

		# Blinking highlight when keyboard-selected (even while disabled, so the
		# player can still see which valve the keys point at).
		if selected:
			var a: float = clampf(0.55 + 0.4 * sin(_blink * 7.0), 0.12, 0.95)
			draw_arc(center, r + 7, 0, TAU, 64, Color(1.0, 0.9, 0.2, a), 4.0)

		# Position indicator — small dot on rim showing valve position (0-100%)
		var pct_angle = -PI / 2.0 + (current_turns / total_turns) * TAU
		var dot_pos = center + Vector2.from_angle(pct_angle) * (r + 2)
		draw_circle(dot_pos, 4.0, Color(1.0, 1.0, 1.0, 0.9 * alpha))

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
		if _disabled:
			return
		current_turns = clampf(current_turns + float(dir) * scroll_step, 0.0, total_turns)
		turned.emit(current_turns / total_turns * 100.0)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if _disabled:
			return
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
		return (current_turns / total_turns) * 100.0

	func set_open_pct(pct: float) -> void:
		current_turns = clampf(pct / 100.0, 0.0, 1.0) * total_turns
		queue_redraw()

	func set_disabled(val: bool) -> void:
		_disabled = val
		if _disabled:
			mouse_default_cursor_shape = Control.CURSOR_ARROW
		else:
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		queue_redraw()

# ═══════════════════════════════════════════════════════════════════════════════
# MAIN PANEL
# ═══════════════════════════════════════════════════════════════════════════════

func _ready() -> void:
	name = "LauterFlowPanel"
	layer = 90
	# Does NOT pause the game — player can close and walk away
	process_mode = Node.PROCESS_MODE_ALWAYS

	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()

	_build_ui()

func bind_to_lauter(lauter: LauterMinigame) -> void:
	_lauter = lauter
	if _lauter == null:
		return

	# Set initial wheel positions to match current rates
	_runoff_wheel.set_open_pct(_lauter.runoff_rate)
	_sparge_wheel.set_open_pct(_lauter.sparge_rate)

	# Set title
	if _lauter.recipe_name != "":
		_title_label.text = "LAUTERING — %s" % _lauter.recipe_name
	else:
		_title_label.text = "LAUTERING"

	# Set thickness info
	var params = LauterMinigame.THICKNESS_PARAMS.get(
		_lauter.thickness,
		LauterMinigame.THICKNESS_PARAMS[MashCalculator.MashThickness.STANDARD])
	_thickness_label.text = params.get("label", "")

	# Set kettle label to match the actual destination vessel. The lauter sim is a
	# CHILD of its own manager, so resolve THAT rig's manager (concurrent brews).
	var bm = _lauter.get_parent() if _lauter != null else null
	if not (bm is BrewhouseManager):
		var bm_nodes = get_tree().get_nodes_in_group("brewhouse_manager")
		bm = bm_nodes[0] if not bm_nodes.is_empty() else null
	if bm is BrewhouseManager:
		_kettle_draw.kettle_label = bm.vessel_display_name(bm.lauter_destination_vessel())

	_update_ui()

func _process(delta: float) -> void:
	# Controller: left stick = runoff wheel, right stick = sparge wheel.
	PadUI.drive_dials(_kb_dials, delta)
	_update_ui()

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

# ─── BUILD UI ────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Semi-transparent background (NOT fully blocking — player can see the world)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	# Click background to close
	bg.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_close()
	)

	# Main panel — wider to fit 3-column layout
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(820, 500)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -410
	panel.offset_top = -250
	panel.offset_right = 410
	panel.offset_bottom = 250
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 6)
	panel.add_child(outer_vbox)

	# ── Title row ──
	_title_label = Label.new()
	_title_label.text = "LAUTERING"
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(_title_label)

	_thickness_label = Label.new()
	_thickness_label.text = ""
	_thickness_label.add_theme_font_size_override("font_size", 13)
	_thickness_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	_thickness_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(_thickness_label)

	# ── 3-column layout ──
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	outer_vbox.add_child(columns)

	# ════════════════════════════════════════════════════════════════════
	# LEFT COLUMN — Vertical Grain Bed Health Bar
	# ════════════════════════════════════════════════════════════════════
	var left_col := VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(80, 0)
	left_col.add_theme_constant_override("separation", 4)
	left_col.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.add_child(left_col)

	var bed_title := Label.new()
	bed_title.text = "GRAIN\nBED"
	bed_title.add_theme_font_size_override("font_size", 12)
	bed_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	bed_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(bed_title)

	_bed_health_draw = VerticalHealthBar.new()
	_bed_health_draw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left_col.add_child(_bed_health_draw)

	_bed_health_label = Label.new()
	_bed_health_label.text = "100%"
	_bed_health_label.add_theme_font_size_override("font_size", 16)
	_bed_health_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	_bed_health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_col.add_child(_bed_health_label)

	# ════════════════════════════════════════════════════════════════════
	# CENTER COLUMN — Wort progress, clarity, safe zone, status
	# ════════════════════════════════════════════════════════════════════
	var center_col := VBoxContainer.new()
	center_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_col.add_theme_constant_override("separation", 6)
	columns.add_child(center_col)

	# Mini boil kettle (visual fill level replaces the old progress bar)
	_kettle_draw = MiniKettle.new()
	_kettle_draw.kettle_label = "Boil Kettle"
	_kettle_draw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	center_col.add_child(_kettle_draw)

	# Info row: Clarity + Timer + Stuck
	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 20)
	center_col.add_child(info_row)

	_clarity_label = Label.new()
	_clarity_label.text = "Clarity: 100%"
	_clarity_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.5))
	info_row.add_child(_clarity_label)

	_timer_label = Label.new()
	_timer_label.text = "Time: 0s"
	_timer_label.add_theme_color_override("font_color", Color(0.7, 0.75, 0.8))
	info_row.add_child(_timer_label)

	_stuck_label = Label.new()
	_stuck_label.text = ""
	_stuck_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	info_row.add_child(_stuck_label)

	# Safe zone hint (updates every frame since safe_max is dynamic)
	_safe_zone_label = Label.new()
	_safe_zone_label.text = ""
	_safe_zone_label.add_theme_font_size_override("font_size", 14)
	_safe_zone_label.add_theme_color_override("font_color", Color(0.5, 0.8, 0.5))
	_safe_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_safe_zone_label)

	# Spacer
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 4)
	center_col.add_child(spacer)

	# Status
	_status_label = Label.new()
	_status_label.text = "Scroll the valve wheels to adjust flow rates."
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(_status_label)

	# Instruction hint
	var hint := Label.new()
	hint.text = "Scroll over a hand wheel to turn the valve open or closed"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.55, 0.5, 0.42))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_col.add_child(hint)

	# ════════════════════════════════════════════════════════════════════
	# RIGHT COLUMN — Valve Hand Wheels
	# ════════════════════════════════════════════════════════════════════
	var right_col := VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(260, 0)
	right_col.add_theme_constant_override("separation", 4)
	columns.add_child(right_col)

	var valve_title := Label.new()
	valve_title.text = "── Flow Valves ──"
	valve_title.add_theme_font_size_override("font_size", 14)
	valve_title.add_theme_color_override("font_color", Color(0.85, 0.75, 0.5))
	valve_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_col.add_child(valve_title)

	# Two wheels side by side
	var wheel_row := HBoxContainer.new()
	wheel_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wheel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	wheel_row.add_theme_constant_override("separation", 16)
	right_col.add_child(wheel_row)

	# ── Runoff Valve (wort out) — copper/orange ──
	var runoff_col := VBoxContainer.new()
	runoff_col.alignment = BoxContainer.ALIGNMENT_CENTER
	runoff_col.add_theme_constant_override("separation", 3)
	wheel_row.add_child(runoff_col)

	var runoff_title := Label.new()
	runoff_title.text = "RUNOFF"
	runoff_title.add_theme_font_size_override("font_size", 14)
	runoff_title.add_theme_color_override("font_color", Color(0.9, 0.6, 0.25))
	runoff_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	runoff_col.add_child(runoff_title)

	var runoff_sub := Label.new()
	runoff_sub.text = "(wort out)"
	runoff_sub.add_theme_font_size_override("font_size", 11)
	runoff_sub.add_theme_color_override("font_color", Color(0.6, 0.5, 0.35))
	runoff_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	runoff_col.add_child(runoff_sub)

	_runoff_wheel = FlowWheel.new(55.0, 4.0, Color(0.85, 0.55, 0.2))
	_runoff_wheel.scroll_step = 0.04   # ~1% per scroll tick
	_runoff_wheel.turned.connect(_on_runoff_wheel_turned)
	runoff_col.add_child(_runoff_wheel)

	_runoff_value_label = Label.new()
	_runoff_value_label.text = "0%"
	_runoff_value_label.add_theme_font_size_override("font_size", 18)
	_runoff_value_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.25))
	_runoff_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	runoff_col.add_child(_runoff_value_label)

	# ── Sparge Valve (water in) — blue ──
	var sparge_col := VBoxContainer.new()
	sparge_col.alignment = BoxContainer.ALIGNMENT_CENTER
	sparge_col.add_theme_constant_override("separation", 3)
	wheel_row.add_child(sparge_col)

	var sparge_title := Label.new()
	sparge_title.text = "SPARGE"
	sparge_title.add_theme_font_size_override("font_size", 14)
	sparge_title.add_theme_color_override("font_color", Color(0.35, 0.6, 0.95))
	sparge_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sparge_col.add_child(sparge_title)

	var sparge_sub := Label.new()
	sparge_sub.text = "(water in)"
	sparge_sub.add_theme_font_size_override("font_size", 11)
	sparge_sub.add_theme_color_override("font_color", Color(0.35, 0.45, 0.6))
	sparge_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sparge_col.add_child(sparge_sub)

	_sparge_wheel = FlowWheel.new(50.0, 4.0, Color(0.25, 0.45, 0.85))
	_sparge_wheel.scroll_step = 0.04
	_sparge_wheel.turned.connect(_on_sparge_wheel_turned)
	sparge_col.add_child(_sparge_wheel)

	# Register the valves for keyboard selection (runoff left, sparge right) and
	# highlight the first so Up/Down has a visible target.
	_kb_dials = [_runoff_wheel, _sparge_wheel]
	_kb_select(0)

	_sparge_value_label = Label.new()
	_sparge_value_label.text = "0%"
	_sparge_value_label.add_theme_font_size_override("font_size", 18)
	_sparge_value_label.add_theme_color_override("font_color", Color(0.35, 0.6, 0.95))
	_sparge_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sparge_col.add_child(_sparge_value_label)

	# ════════════════════════════════════════════════════════════════════
	# BOTTOM ROW — Close button
	# ════════════════════════════════════════════════════════════════════
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	outer_vbox.add_child(btn_row)

	var close_btn := Button.new()
	close_btn.text = "Close (lautering continues)"
	close_btn.custom_minimum_size = Vector2(260, 44)
	close_btn.pressed.connect(_close)
	btn_row.add_child(close_btn)

# ─── WHEEL CALLBACKS ────────────────────────────────────────────────────────

func _on_runoff_wheel_turned(pct: float) -> void:
	if _lauter:
		_lauter.set_runoff_rate(pct)

func _on_sparge_wheel_turned(pct: float) -> void:
	if _lauter:
		_lauter.set_sparge_rate(pct)

# ─── UI UPDATE ───────────────────────────────────────────────────────────────

func _update_ui() -> void:
	if _lauter == null:
		return

	# ── Vertical grain bed health ──
	_bed_health_draw.set_health(_lauter.bed_health)
	_bed_health_label.text = "%d%%" % int(_lauter.bed_health)
	if _lauter.bed_health > 60:
		_bed_health_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	elif _lauter.bed_health > 30:
		_bed_health_label.add_theme_color_override("font_color", Color(0.9, 0.8, 0.3))
	else:
		_bed_health_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))

	# ── Wort collected (mini kettle fill) ──
	_kettle_draw.set_fill(_lauter.wort_collected)

	# ── Clarity ──
	_clarity_label.text = "Clarity: %d%%" % int(_lauter.clarity * 100)
	if _lauter.clarity > 0.8:
		_clarity_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.5))
	elif _lauter.clarity > 0.5:
		_clarity_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.3))
	else:
		_clarity_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))

	# ── Timer ──
	_timer_label.text = "Time: %ds" % int(_lauter.elapsed)

	# ── Stuck counter ──
	if _lauter.stuck_count > 0:
		_stuck_label.text = "Stuck: %dx (-%d min)" % [_lauter.stuck_count, _lauter.stuck_count * LauterMinigame.STUCK_TIME_PENALTY_MIN]
	else:
		_stuck_label.text = ""

	# ── Valve readouts ──
	_runoff_value_label.text = "%d%%" % int(_lauter.runoff_rate)
	_sparge_value_label.text = "%d%%" % int(_lauter.sparge_rate)

	# ── Safe zone (dynamic — widens as wort drains) ──
	var safe = _lauter.get_safe_zone()
	_safe_zone_label.text = "Safe runoff: %d%% – %d%%  (widens as wort drains)" % [int(safe["min"]), int(safe["max"])]

	# Color runoff value: green in safe zone, orange/red outside
	if _lauter.runoff_rate >= safe["min"] and _lauter.runoff_rate <= safe["max"]:
		_runoff_value_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	else:
		_runoff_value_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3))

	# ── Sync wheels during stuck state (forced to 0) ──
	if _lauter.is_stuck():
		_runoff_wheel.set_disabled(true)
		_sparge_wheel.set_disabled(true)
		_runoff_wheel.set_open_pct(0.0)
		_sparge_wheel.set_open_pct(0.0)
	else:
		_runoff_wheel.set_disabled(false)
		_sparge_wheel.set_disabled(false)
		# Sync wheel to actual rate (e.g. after unstuck auto-reset)
		if abs(_runoff_wheel.get_open_pct() - _lauter.runoff_rate) > 2.0:
			_runoff_wheel.set_open_pct(_lauter.runoff_rate)
		if abs(_sparge_wheel.get_open_pct() - _lauter.sparge_rate) > 2.0:
			_sparge_wheel.set_open_pct(_lauter.sparge_rate)

	# ── Status text ──
	match _lauter.state:
		LauterMinigame.LauterState.STUCK:
			_status_label.text = "STUCK MASH! Grain bed compacted. Waiting to recover... (%d%% health needed)" % int(LauterMinigame.UNSTUCK_HEALTH)
			_status_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
		LauterMinigame.LauterState.COMPLETE:
			_status_label.text = "Lautering complete! Wort collected. Close this panel."
			_status_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
		LauterMinigame.LauterState.RUNNING:
			var recovery_threshold = safe["max"] * 0.20
			if _lauter.runoff_rate > safe["max"]:
				_status_label.text = "Runoff too fast! Grain bed compacting..."
				_status_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.3))
			elif _lauter.bed_health < 100 and _lauter.runoff_rate > recovery_threshold:
				_status_label.text = "Bed damaged — drop below %d%% runoff to recover!" % int(recovery_threshold)
				_status_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.3))
			elif _lauter.bed_health < 100 and _lauter.runoff_rate <= recovery_threshold:
				_status_label.text = "Grain bed recovering... keep it slow."
				_status_label.add_theme_color_override("font_color", Color(0.5, 0.85, 0.5))
			else:
				_status_label.text = "Looking good. Close this panel to walk around — lautering continues!"
				_status_label.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))

# ─── CLOSE ──────────────────────────────────────────────────────────────────

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()

# ─── HELPERS ─────────────────────────────────────────────────────────────────

func _section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	return lbl
