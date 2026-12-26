# color_dialog.gd  (class_name ColorDialog)
# ─────────────────────────────────────────────────────────────────────────────
# The game's one colour-picking dialog: centred, modal, with Apply / Cancel, and
# usable with ONLY a controller. Mouse players get the full ColorPicker (wheel,
# eyedropper, saved swatches); pad players get three big sliders under it —
# Hue / Shade / Brightness — that D-pad up/down picks and the stick or D-pad
# turns (held = keeps turning, further tilt = faster).
#
#   var d := ColorDialog.open(host, Color.RED, "Brand Colour")
#   d.changed.connect(preview)     # live, while adjusting
#   d.applied.connect(keep)        # Apply / Start
#   d.cancelled.connect(revert)    # Cancel / B / Esc
#
# Usually reached through ColorSwatchButton rather than directly.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name ColorDialog

signal changed(color: Color)
signal applied(color: Color)
signal cancelled()

const SLIDE_PER_SEC := 0.45     # slider travel per second at full tilt

var _initial := Color.WHITE
var _title := "Pick a Colour"
var _edit_alpha := false
var _beside := false            # right edge and no dimming, to see the thing change colour
var _cp: ColorPicker = null
var _sliders: Array = []        # [hue, shade, brightness] HSliders
var _syncing := false
var _done := false


static func open(host: Node, initial: Color, title: String = "Pick a Colour", edit_alpha: bool = false, beside: bool = false) -> ColorDialog:
	var d := ColorDialog.new()
	d._initial = initial
	d._title = title
	d._edit_alpha = edit_alpha
	d._beside = beside
	host.add_child(d)
	return d


func _ready() -> void:
	layer = 125
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build()


func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.0 if _beside else 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	if _beside:
		panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 32)
		panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var title := Label.new()
	title.text = _title
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var swatches := _build_swatches(vb)

	_cp = ColorPicker.new()
	_cp.color = _initial
	_cp.edit_alpha = _edit_alpha
	_cp.custom_minimum_size = Vector2(300, 0)
	LiveryPalette.configure(_cp)
	# Opening Swatches / Recent Colors grows the picker; uncapped, that pushed
	# Apply / Cancel off the bottom of the screen. Scroll the picker instead.
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vp_h := get_viewport().get_visible_rect().size.y
	sc.custom_minimum_size = Vector2(0, clampf(vp_h - 380.0, 180.0, 560.0))
	sc.add_child(_cp)
	vb.add_child(sc)
	_cp.color_changed.connect(func(c: Color):
		if _syncing:
			return
		_sync_sliders(c)
		changed.emit(c))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	vb.add_child(grid)
	for nm in ["Hue", "Shade", "Brightness"]:
		var l := Label.new()
		l.text = nm
		l.custom_minimum_size = Vector2(90, 0)
		grid.add_child(l)
		var s := HSlider.new()
		s.min_value = 0.0
		s.max_value = 1.0
		s.step = 0.005
		s.custom_minimum_size = Vector2(220, 28)
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.focus_mode = Control.FOCUS_ALL
		s.value_changed.connect(func(_v): _on_slider())
		grid.add_child(s)
		_sliders.append(s)
	_sync_sliders(_initial)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	vb.add_child(btns)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(0, 38)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(_cancel)
	btns.add_child(cancel)
	var apply := Button.new()
	apply.text = "Apply"
	apply.custom_minimum_size = Vector2(0, 38)
	apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	apply.pressed.connect(_apply)
	btns.add_child(apply)

	var hint := Label.new()
	hint.text = "pad: up/down pick a slider · stick / D-pad left-right adjust · Start apply · B cancel"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)

	# Hue slider first, so the pad lands somewhere useful (not deep in the picker)
	_sliders[0].call_deferred("grab_focus")
	# The picker's own controls come before the sliders in the tree, so wire
	# the slider column to the buttons for clean up/down navigation.
	for i in _sliders.size():
		var s: HSlider = _sliders[i]
		s.focus_neighbor_top = s.get_path_to(_sliders[i - 1]) if i > 0 else NodePath()
		s.focus_neighbor_bottom = s.get_path_to(_sliders[i + 1]) if i < _sliders.size() - 1 else s.get_path_to(apply)
	apply.focus_neighbor_top = apply.get_path_to(_sliders[_sliders.size() - 1])
	cancel.focus_neighbor_top = cancel.get_path_to(_sliders[_sliders.size() - 1])
	# Up from Hue reaches the saved swatches (pad); down from them returns to Hue.
	if not swatches.is_empty():
		_sliders[0].focus_neighbor_top = _sliders[0].get_path_to(swatches[0])
		for b: Button in swatches:
			b.focus_neighbor_bottom = b.get_path_to(_sliders[0])


## Always-visible row of the player's saved colours (most recent first). One
## click applies that colour and closes — the picker's own Swatches / Recent
## sections start folded, so players never found them. Returns the buttons.
func _build_swatches(parent: Control) -> Array:
	var out: Array = []
	out.append_array(_add_swatch_row(parent, "Standard colours — click to use", LiveryPalette.preset_colors()))
	var saved := LiveryPalette.get_colors()
	if saved.is_empty():
		var empty := Label.new()
		empty.text = "Saved colours — colours you apply will show up here"
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", Color(0.75, 0.72, 0.62))
		parent.add_child(empty)
	else:
		out.append_array(_add_swatch_row(parent, "Saved colours — click to use", saved))
	return out


func _add_swatch_row(parent: Control, title: String, colors: Array) -> Array:
	var head := Label.new()
	head.text = title
	head.add_theme_font_size_override("font_size", 12)
	head.add_theme_color_override("font_color", Color(0.75, 0.72, 0.62))
	parent.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 12
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	parent.add_child(grid)
	var out: Array = []
	for hexs in colors:
		var c := Color.from_string(str(hexs), Color.WHITE)
		var b := Button.new()
		b.custom_minimum_size = Vector2(26, 26)
		b.focus_mode = Control.FOCUS_ALL
		b.tooltip_text = "#" + c.to_html(false).to_upper()
		for st: String in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = c
			sb.set_corner_radius_all(3)
			var hot := st != "normal"
			sb.set_border_width_all(3 if hot else 1)
			sb.border_color = Color(1, 0.85, 0.3) if hot else Color(0, 0, 0, 0.6)
			b.add_theme_stylebox_override(st, sb)
		b.pressed.connect(func():
			_syncing = true
			_cp.color = c
			_syncing = false
			_apply())
		grid.add_child(b)
		out.append(b)
	return out


func current() -> Color:
	return _cp.color if _cp else _initial


func _on_slider() -> void:
	if _syncing:
		return
	var c := Color.from_hsv(_sliders[0].value, _sliders[1].value, _sliders[2].value, current().a)
	_syncing = true
	_cp.color = c
	_syncing = false
	changed.emit(c)


func _sync_sliders(c: Color) -> void:
	if _sliders.size() < 3:
		return
	# keep the hue where it was on greys (hue is meaningless there)
	if c.s > 0.001:
		_sliders[0].set_value_no_signal(c.h)
	_sliders[1].set_value_no_signal(c.s)
	_sliders[2].set_value_no_signal(c.v)


func _process(delta: float) -> void:
	# Held stick / D-pad keeps a focused slider turning (pads don't auto-repeat).
	var f := get_viewport().gui_get_focus_owner()
	if not (f in _sliders):
		return
	var x := 0.0
	var pads: Array = Input.get_connected_joypads()
	if pads.is_empty():
		pads = [0]   # Input still tracks device 0 before it reports in
	for p in pads:
		var ax := Input.get_joy_axis(p, JOY_AXIS_LEFT_X)
		if absf(ax) > 0.25:
			x += (absf(ax) - 0.25) / 0.75 * signf(ax)
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT): x += 0.5
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT):  x -= 0.5
	if x != 0.0:
		(f as HSlider).value += clampf(x, -1.0, 1.0) * SLIDE_PER_SEC * delta


func _input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		_cancel(); get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_START:
		_apply(); get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed and not e.echo and (e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER) \
			and not (get_viewport().gui_get_focus_owner() is LineEdit):
		_apply(); get_viewport().set_input_as_handled()
	# The focused slider is turned in _process — keep the stick from also
	# nudging it (or stepping focus sideways) through the GUI.
	elif e is InputEventJoypadMotion and e.axis == JOY_AXIS_LEFT_X \
			and get_viewport().gui_get_focus_owner() in _sliders:
		get_viewport().set_input_as_handled()


func _apply() -> void:
	if _done:
		return
	_done = true
	var c := current()
	LiveryPalette.remember(c)
	if not _cp.get_recent_presets().has(c):
		_cp.add_recent_preset(c)   # shared across pickers for the session
	applied.emit(c)
	queue_free()


func _cancel() -> void:
	if _done:
		return
	_done = true
	cancelled.emit()
	queue_free()
