# room_finish_menu.gd — pick the walls + floor of a blank building square (the ones
# that flash). Opened by clicking one inside in Build Mode; outside, the same choices
# sit in the Landscaping menu (room_finish_picker.gd).
# Fills just that square, or every blank square at once.
extends CanvasLayer

const Picker := preload("res://scripts/ui/room_finish_picker.gd")

var _building := ""
var _cell := Vector2i.ZERO
var _pick: Picker

var _one_btn: Button
var _all_btn: Button
var _msg: Label

func setup(building: String, cell: Vector2i) -> void:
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

	var title := _label(vb, "Finish the new room", 24)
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
	_one_btn = _button(row, func(): _fill([_cell]))
	_all_btn = _button(row, func(): _fill(SiteGrid.blank_squares(_building)))
	_button(row, queue_free).text = "Close"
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
	_one_btn.text = "This square  $%d" % int(_pick.cost(_cell))
	_one_btn.disabled = not _pick.changes(_cell)
	_all_btn.text = "All %d blank squares  $%d" % [blank.size(), int(_pick.total(blank))]
	_all_btn.disabled = not blank.any(_pick.changes)
	_all_btn.visible = blank.size() > 1
	_msg.text = "Pick a look, then choose where to use it."

func _fill(cells: Array) -> void:
	if not _pick.buy(cells):
		_msg.text = "Not enough money. You need $%d." % int(_pick.total(cells))
	elif not SiteGrid.is_square_blank(_building, _cell):
		queue_free()
	else:
		_refresh()
