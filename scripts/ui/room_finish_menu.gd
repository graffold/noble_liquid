# room_finish_menu.gd — pick the walls + floor of a blank building square (the ones
# that flash). Opened by clicking one, outside in Landscaping or inside in Build Mode.
# Fills just that square, or every blank square at once.
extends CanvasLayer

const FLOOR_TEX := {
	"flake": "res://assets/brewery/floor/floor_flake_epoxy.png",
	"hex": "res://assets/brewery/floor/floor_hex_tile.png",
	"mosaic": "res://assets/brewery/floor/floor_hex_mosaic.png",
}

var _building := ""
var _cell := Vector2i.ZERO
var _wall := ""                 # "" = not picked yet
var _floor: Dictionary = {}     # one of ExpansionDefs.FLOOR_CHOICES, {} = not picked yet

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

	var blank: Array = SiteGrid.blank_squares(_building)
	if blank.any(func(c): return SiteGrid.is_wall_blank(_building, c)):
		_label(vb, "Walls")
		var walls := _choice_row(vb)
		for w in ExpansionDefs.WALL_ORDER:
			# Cinderblock comes with its Construction blueprint.
			if w == "cinderblock" and not SkillTreeProgress.is_unlocked("Construction_blueprints_cinderblock_structures"):
				continue
			_choice(walls, ExpansionDefs.wall_label(w), ExpansionDefs.wall_cost(w), _swatch(ExpansionDefs.wall_color(w)), func(): _wall = w)
	if blank.any(func(c): return SiteGrid.is_floor_blank(_building, c)):
		_label(vb, "Floor  (tanks can stand on everything but concrete)")
		var floors := _choice_row(vb)
		for ch in ExpansionDefs.FLOOR_CHOICES:
			var icon: Texture2D = load(FLOOR_TEX[ch.style]) if FLOOR_TEX.has(ch.style) else _swatch(ExpansionDefs.floor_color(ch.floor))
			_choice(floors, ch.label, ExpansionDefs.floor_cost(ch.floor), icon, func(): _floor = ch)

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

func _choice_row(parent: Node) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.set_meta("group", ButtonGroup.new())
	parent.add_child(row)
	return row

func _choice(row: HBoxContainer, text: String, cost: float, icon: Texture2D, on_pick: Callable) -> void:
	var b := _button(row, func():
		on_pick.call()
		_refresh())
	var price := "included" if cost == 0.0 else "+$%d" % int(cost)
	b.text = "%s\n%s" % [text, price]
	b.toggled.connect(func(on: bool): b.text = ("✓ %s\n%s" if on else "%s\n%s") % [text, price])
	b.icon = icon
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width", 40)
	b.custom_minimum_size = Vector2(175, 64)
	b.toggle_mode = true
	b.button_group = row.get_meta("group")

func _swatch(col: Color) -> Texture2D:
	var img := Image.create(40, 40, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)

# ─── Paying + filling ─────────────────────────────────────────────────────────

func _construction_pct(branch: String) -> float:
	return SkillTreeDatabase.max_effect("Construction", branch, "percent", SkillTreeProgress.unlocked)

## Would the current pick fill in anything on this square?
func _changes(cell: Vector2i) -> bool:
	return (_wall != "" and SiteGrid.is_wall_blank(_building, cell)) \
		or (not _floor.is_empty() and SiteGrid.is_floor_blank(_building, cell))

func _cost(cell: Vector2i) -> float:
	var c := 0.0
	if _wall != "" and SiteGrid.is_wall_blank(_building, cell):
		c += ExpansionDefs.wall_cost(_wall)
	if not _floor.is_empty() and SiteGrid.is_floor_blank(_building, cell):
		c += ExpansionDefs.floor_cost(_floor.floor)
	return c * (1.0 - _construction_pct("EFFICIENCY") / 100.0)

func _total(cells: Array) -> float:
	return cells.reduce(func(sum: float, c: Vector2i) -> float: return sum + _cost(c), 0.0)

func _refresh() -> void:
	var blank: Array = SiteGrid.blank_squares(_building)
	_one_btn.text = "This square  $%d" % int(_cost(_cell))
	_one_btn.disabled = not _changes(_cell)
	_all_btn.text = "All %d blank squares  $%d" % [blank.size(), int(_total(blank))]
	_all_btn.disabled = not blank.any(_changes)
	_all_btn.visible = blank.size() > 1
	_msg.text = "Pick a look, then choose where to use it."

func _fill(cells: Array) -> void:
	var em = get_node("/root/EconomyManager")
	var full := _total(cells)
	if not em.can_afford(full):
		_msg.text = "Not enough money. You need $%d." % int(full)
		return
	# Construction QUALITY: each square has a chance to cost nothing.
	var free_pct := _construction_pct("QUALITY")
	var paid := cells.filter(func(_c): return not (free_pct > 0.0 and randf() * 100.0 < free_pct))
	em.spend_money(_total(paid))
	SiteGrid.fill_squares(_building, cells, _wall, _floor.get("floor", ""), _floor.get("style", ""))
	if not SiteGrid.is_square_blank(_building, _cell):
		queue_free()
		return
	_refresh()
