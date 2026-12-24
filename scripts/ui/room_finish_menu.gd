# room_finish_menu.gd — pick the walls + floor of blank building squares (the ones
# that flash). Outside, Landscaping's "Done with Footprint" opens it for the whole
# footprint at once. Inside, clicking a blank square in Build Mode opens it for that
# square, or every blank one.
extends CanvasLayer

signal built     # the whole footprint has its walls + floor

const Picker := preload("res://scripts/ui/room_finish_picker.gd")

var _building := ""
var _cell = null                # the square clicked, null = the whole footprint
var _pick: Picker

var _one_btn: Button
var _all_btn: Button
var _msg: Label

func setup(building: String, cell = null) -> void:
	_building = building
	_cell = cell

func _ready() -> void:
	layer = 70
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var title := _label(vb, "Pick a floor and walls" if _cell == null else "Finish the new room", 24)
	title.add_theme_color_override("font_color", NLStyle.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_pick = Picker.new()
	_pick.building = _building
	vb.add_child(_pick)
	var blank: Array = SiteGrid.blank_squares(_building)
	if blank.any(func(c): return SiteGrid.is_wall_blank(_building, c)):
		_pick.add_walls()
	if blank.any(func(c): return SiteGrid.is_floor_blank(_building, c)):
		_pick.add_floors()
	_pick.picked.connect(_refresh)

	_msg = _label(vb, "")
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	if _cell != null:
		_one_btn = _button(row, func(): _fill([_cell]))
	_all_btn = _button(row, func(): _fill(SiteGrid.blank_squares(_building)))
	_button(row, queue_free).text = "Back" if _cell == null else "Close"
	_refresh()
	MenuStack.push()   # PadUI highlights the first button for controller players

func _exit_tree() -> void:
	MenuStack.pop()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()

func _label(parent: Node, text: String, font_size: int = 16) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	parent.add_child(l)
	return l

func _button(parent: Node, on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(110, 40)
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b

# ─── Paying + filling ─────────────────────────────────────────────────────────

func _refresh() -> void:
	var blank: Array = SiteGrid.blank_squares(_building)
	if _cell == null:
		_all_btn.text = "Build It  $%d" % int(_pick.total(blank))
		_all_btn.disabled = not _pick.is_complete()
		_msg.text = "For all %d new squares." % blank.size() if blank.size() > 1 else "For your new square."
		return
	_one_btn.text = "This square  $%d" % int(_pick.cost(_cell))
	_one_btn.disabled = not _pick.changes(_cell)
	_all_btn.text = "All %d blank squares  $%d" % [blank.size(), int(_pick.total(blank))]
	_all_btn.disabled = not blank.any(_pick.changes)
	_all_btn.visible = blank.size() > 1
	_msg.text = "Pick a look, then choose where to use it."

func _fill(cells: Array) -> void:
	if not _pick.buy(cells):
		_msg.text = "Not enough money. You need $%d." % int(_pick.total(cells))
	elif _cell == null:
		built.emit()
		queue_free()
	elif not SiteGrid.is_square_blank(_building, _cell):
		queue_free()
	else:
		_refresh()
