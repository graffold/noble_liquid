# gauge_style_panel.gd — NFSU2-style "custom gauges" screen, opened from the
# driving pause menu. Live preview gauge on the left; face art / colours on the
# right. Every change writes GameManager.gauge_style straight away, so the real
# dash behind the menu updates too (and it rides along in the save).
# Close with Done, Esc/Start or B.
# ─────────────────────────────────────────────────────────────────────────────
class_name GaugeStylePanel
extends Control

signal closed

const FACE_SWATCHES := [["Midnight", "050812b8"], ["Carbon", "1b1b1ee8"], ["Smoked", "00000066"],
	["White", "f2f0e8f2"], ["Blood", "4a0810d8"], ["Violet", "240a44d8"]]
const RIM_SWATCHES := [["Neon Blue", "40d9ff"], ["Toxic", "39ff6a"], ["Purple", "b45cff"],
	["Amber", "ff9a1f"], ["Red", "ff2a3a"], ["White", "ffffff"]]
const NEEDLE_SWATCHES := [["Orange", "ff5a1f"], ["Red", "ff1f2f"], ["Yellow", "ffd21f"],
	["Ice", "40d9ff"], ["Pink", "ff4fd8"], ["White", "ffffff"]]
const NUMBER_SWATCHES := [["White", "ffffff"], ["Ice", "40d9ff"], ["Toxic", "39ff6a"],
	["Purple", "b45cff"], ["Amber", "ff9a1f"], ["Black", "101014"]]
# dropdowns for the NUMBERS column: [label, value]
const NUM_FONTS := [["Classic", "classic"], ["Racing (bold)", "racing"], ["Sport (italic)", "sport"], ["Digital (LCD)", "digital"]]
const NUM_SIZES := [["Small", "small"], ["Normal", "normal"], ["Large", "large"]]
const UNITS := [["MPH", "mph"], ["KM/H", "kmh"]]
const SPEEDO_MAX := [["Auto (fits the car)", "auto"], ["120", "120"], ["160", "160"], ["200", "200"], ["240", "240"], ["300", "300"]]

var _face_opt : OptionButton = null
var _face_keys : Array = []
var _alpha : HSlider = null
var _pickers : Dictionary = {}       # style key -> ColorSwatchButton
var _choices : Dictionary = {}       # style key -> [OptionButton, values]
var _done : Button = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	panel.add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	margin.add_child(outer)

	var title := Label.new()
	title.text = "CUSTOM GAUGES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	outer.add_child(title)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	outer.add_child(row)

	# live preview (a CarGauge with no car — its needles sweep on their own)
	var holder := Control.new()
	var g := CarGauge.new()
	g.preview = true
	holder.add_child(g)
	holder.custom_minimum_size = Vector2(CarGauge.SPEEDO_R * 2.0 + CarGauge.SMALL_R * 4.0 + CarGauge.GAP * 2.0 + 8.0,
		CarGauge.SPEEDO_R * 2.0 + 8.0)
	row.add_child(holder)

	var opts := VBoxContainer.new()
	opts.add_theme_constant_override("separation", 10)
	row.add_child(opts)

	var st : Dictionary = CarGauge.get_style()

	# face art
	opts.add_child(_label("SPEEDO FACE ART"))
	_face_opt = OptionButton.new()
	_face_keys = ["brewery"]
	_face_opt.add_item("Brewery Logo")
	var gm = get_node_or_null("/root/GameManager")
	if gm != null:
		for e in gm.saved_logos:
			if e is Dictionary and str(e.get("name", "")) != "":
				_face_opt.add_item("Logo: " + str(e["name"]))
				_face_keys.append("logo:" + str(e["name"]))
	_face_opt.add_item("None")
	_face_keys.append("none")
	_face_opt.select(maxi(_face_keys.find(str(st["face"])), 0))
	_face_opt.item_selected.connect(func(i: int): _set_style("face", _face_keys[i]))
	opts.add_child(_face_opt)

	opts.add_child(_label("ART OPACITY"))
	_alpha = HSlider.new()
	_alpha.min_value = 0.1
	_alpha.max_value = 1.0
	_alpha.step = 0.05
	_alpha.value = float(st["art_alpha"])
	_alpha.custom_minimum_size = Vector2(260, 24)
	_alpha.value_changed.connect(func(v: float): _set_style("art_alpha", v))
	opts.add_child(_alpha)

	_swatch_row(opts, "FACE COLOR", "face_color", FACE_SWATCHES, st)
	_swatch_row(opts, "RIM GLOW", "rim", RIM_SWATCHES, st)
	_swatch_row(opts, "NEEDLE", "needle", NEEDLE_SWATCHES, st)

	# NUMBERS column: colour (Auto = light/dark to suit the face), typeface, size, units, speedo dial top
	var nums := VBoxContainer.new()
	nums.add_theme_constant_override("separation", 10)
	row.add_child(nums)
	_swatch_row(nums, "NUMBER COLOR", "num_color", NUMBER_SWATCHES, st, true)
	_choice(nums, "NUMBER STYLE", "num_font", NUM_FONTS, st)
	_choice(nums, "NUMBER SIZE", "num_size", NUM_SIZES, st)
	_choice(nums, "SPEED UNITS", "units", UNITS, st)
	_choice(nums, "SPEEDO TOP SPEED", "speedo_max", SPEEDO_MAX, st)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	outer.add_child(btns)
	var reset := Button.new()
	reset.text = "Reset to Default"
	reset.custom_minimum_size = Vector2(200, 40)
	reset.pressed.connect(_reset)
	btns.add_child(reset)
	_done = Button.new()
	_done.text = "Done"
	_done.custom_minimum_size = Vector2(200, 40)
	_done.pressed.connect(_close)
	btns.add_child(_done)

	_face_opt.grab_focus.call_deferred()

func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 13)
	l.modulate = Color(0.75, 0.85, 0.95)
	return l

## A dropdown for one style key; `items` = [[label, value], ...].
func _choice(parent: Control, title: String, key: String, items: Array, st: Dictionary) -> void:
	parent.add_child(_label(title))
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(220, 30)
	var values : Array = []
	for it in items:
		ob.add_item(str(it[0]))
		values.append(str(it[1]))
	ob.select(maxi(values.find(str(st.get(key, values[0]))), 0))
	ob.item_selected.connect(func(i: int): _set_style(key, values[i]))
	parent.add_child(ob)
	_choices[key] = [ob, values]

## A row of preset colour chips + a custom picker (shares the livery brand palette).
## `auto` adds an "Auto" chip first (style value "auto").
func _swatch_row(parent: Control, title: String, key: String, swatches: Array, st: Dictionary, auto: bool = false) -> void:
	parent.add_child(_label(title))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	parent.add_child(h)
	if auto:
		var ab := Button.new()
		ab.text = "Auto"
		ab.tooltip_text = "Light or dark to suit the face colour"
		ab.custom_minimum_size = Vector2(52, 28)
		ab.pressed.connect(func(): _set_style(key, "auto"))
		h.add_child(ab)
	for sw in swatches:
		var col := Color.from_string(str(sw[1]), Color.WHITE)
		var b := Button.new()
		b.tooltip_text = str(sw[0])
		b.custom_minimum_size = Vector2(34, 28)
		var shown := Color(col, maxf(col.a, 0.85))
		for state: String in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = shown
			sb.set_corner_radius_all(5)
			if state != "normal":
				sb.set_border_width_all(3)
				sb.border_color = Color.WHITE
			b.add_theme_stylebox_override(state, sb)
		var hex : String = str(sw[1])
		b.pressed.connect(func():
			_set_style(key, hex)
			(_pickers[key] as ColorSwatchButton).color = Color.from_string(hex, Color.WHITE))
		h.add_child(b)
	var cpb := ColorSwatchButton.new()
	cpb.custom_minimum_size = Vector2(44, 28)
	cpb.tooltip_text = "Custom colour"
	cpb.edit_alpha = key == "face_color"
	cpb.color = Color.from_string(str(st[key]), Color.WHITE)
	cpb.color_changed.connect(func(c: Color): _set_style(key, c.to_html(key == "face_color")))
	h.add_child(cpb)
	_pickers[key] = cpb

func _set_style(key: String, value: Variant) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm == null:
		return
	var st : Dictionary = gm.gauge_style.duplicate()
	st[key] = value
	gm.gauge_style = st

func _reset() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.gauge_style = {}
	var st : Dictionary = CarGauge.get_style()
	_face_opt.select(maxi(_face_keys.find(str(st["face"])), 0))
	_alpha.set_value_no_signal(float(st["art_alpha"]))
	for key in _pickers:
		(_pickers[key] as ColorSwatchButton).color = Color.from_string(str(st[key]), Color.WHITE)
	for key in _choices:
		var ob : OptionButton = _choices[key][0]
		ob.select(maxi((_choices[key][1] as Array).find(str(st[key])), 0))

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if e.is_action_pressed("pause") or e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	closed.emit()
	queue_free()
