# tank_paint_popup.gd — "Paint Tank" from a fermentor's menu (user 12-13), next to
# Rename. Three zones (Body / Dome & Seams / Pipes & Manway), each a colour chip +
# a finish (the can finishes). Previews live on the tank; Cancel puts it back.
# Buttons only (chips are focusable Buttons, finish is an OptionButton) so a pad
# can drive it (PadUI auto-focus).
class_name TankPaintPopup
extends CanvasLayer

var tank: Node = null
var _start: Dictionary = {}
var _work: Dictionary = {}
var _chips: Dictionary = {}        # zone → Array[Button]
var _fin: Dictionary = {}          # zone → OptionButton

static func open(t: Node) -> TankPaintPopup:
	var pp := TankPaintPopup.new()
	pp.tank = t
	t.get_tree().current_scene.add_child(pp)
	return pp

func _ready() -> void:
	name = "TankPaintPopup"
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_start = TankPaint.normalized(tank.get("paint"))
	_work = _start.duplicate(true)
	_build()

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	panel.custom_minimum_size = Vector2(430, 0)
	panel.offset_left = -460
	panel.offset_right = -24
	panel.offset_top = -250
	panel.offset_bottom = 250
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "Paint %s" % tank.get_display_name()
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var names := TankPaint.finish_names()
	var first: Control = null
	for zi in TankPaint.ZONES.size():
		var zone: String = TankPaint.ZONES[zi]
		var head := Label.new()
		head.text = TankPaint.ZONE_NAMES[zi]
		head.add_theme_font_size_override("font_size", 14)
		vb.add_child(head)
		var grid := GridContainer.new()
		grid.columns = 8
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		vb.add_child(grid)
		_chips[zone] = []
		for sw in TankPaint.SWATCHES:
			var b := Button.new()
			b.custom_minimum_size = Vector2(44, 26)
			b.tooltip_text = sw[0]
			b.focus_mode = Control.FOCUS_ALL
			var col: Color = sw[1]
			b.set_meta("col", col)
			b.pressed.connect(func(): _pick_color(zone, col))
			grid.add_child(b)
			_chips[zone].append(b)
			if first == null:
				first = b
		var row := HBoxContainer.new()
		var fl := Label.new()
		fl.text = "Finish"
		fl.custom_minimum_size = Vector2(60, 0)
		row.add_child(fl)
		var ob := OptionButton.new()
		for i in names.size():
			ob.add_item(names[i], i)
		ob.selected = int(_work[zone]["f"])
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.item_selected.connect(func(i: int): _pick_finish(zone, i))
		row.add_child(ob)
		vb.add_child(row)
		_fin[zone] = ob

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 8)
	vb.add_child(btns)
	for spec in [["Done", _done], ["Factory Look", _reset], ["Cancel", _cancel]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(110, 34)
		b.pressed.connect(spec[1])
		btns.add_child(b)
	_refresh_chips()
	if first:
		first.grab_focus.call_deferred()

func _chip_style(col: Color, on: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(3 if on else 1)
	sb.border_color = Color(1.0, 0.85, 0.3) if on else Color(0, 0, 0, 0.5)
	return sb

func _refresh_chips() -> void:
	for zone in TankPaint.ZONES:
		var cur := TankPaint.zone_color(_work, zone)
		for b in _chips[zone]:
			var col: Color = b.get_meta("col")
			var on := col.is_equal_approx(cur)
			b.add_theme_stylebox_override("normal", _chip_style(col, on))
			b.add_theme_stylebox_override("hover", _chip_style(col.lightened(0.12), on))
			b.add_theme_stylebox_override("pressed", _chip_style(col.darkened(0.1), true))
			var fs := _chip_style(col, on)
			fs.border_color = Color(1, 1, 1)
			fs.set_border_width_all(3)
			b.add_theme_stylebox_override("focus", fs)
		_fin[zone].selected = int(_work[zone]["f"])

func _preview() -> void:
	tank.call("set_paint", _work)
	_refresh_chips()

func _pick_color(zone: String, col: Color) -> void:
	_work[zone]["c"] = [col.r, col.g, col.b]
	_preview()

func _pick_finish(zone: String, i: int) -> void:
	_work[zone]["f"] = i
	_preview()

func _done() -> void:
	tank.call("set_paint", _work)
	_close()

func _reset() -> void:
	_work = TankPaint.default_paint()
	_preview()

func _cancel() -> void:
	tank.call("set_paint", _start)
	_close()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_cancel()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()
