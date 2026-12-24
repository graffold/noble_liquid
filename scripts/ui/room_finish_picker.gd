# room_finish_picker.gd — the Walls + Floor choices for blank building squares, and
# paying for them. Used by the Landscaping menu outside (watershed_editor.gd) and the
# Build Mode pop-up inside (room_finish_menu.gd).
extends VBoxContainer

signal picked

const FLOOR_TEX := {
	"flake": "res://assets/brewery/floor/floor_flake_epoxy.png",
	"hex": "res://assets/brewery/floor/floor_hex_tile.png",
	"mosaic": "res://assets/brewery/floor/floor_hex_mosaic.png",
}

var building := "brewery"
var compact := false            # one slim line per row, for the Landscaping menu
var wall := ""                  # "" = not picked yet
var floor_pick: Dictionary = {} # one of ExpansionDefs.FLOOR_CHOICES, {} = not picked yet

func _ready() -> void:
	add_theme_constant_override("separation", 6 if compact else 10)

func add_walls() -> void:
	var row := _row("Walls")
	for w in ExpansionDefs.WALL_ORDER:
		# Cinderblock comes with its Construction blueprint.
		if w == "cinderblock" and not SkillTreeProgress.is_unlocked("Construction_blueprints_cinderblock_structures"):
			continue
		_choice(row, ExpansionDefs.wall_label(w), ExpansionDefs.wall_cost(w), _swatch(ExpansionDefs.wall_color(w)), func(): wall = w)

func add_floors() -> void:
	var row := _row("Floor" if compact else "Floor  (tanks can stand on everything but concrete)")
	for ch in ExpansionDefs.FLOOR_CHOICES:
		var icon: Texture2D = load(FLOOR_TEX[ch.style]) if FLOOR_TEX.has(ch.style) else _swatch(ExpansionDefs.floor_color(ch.floor))
		_choice(row, ch.label, ExpansionDefs.floor_cost(ch.floor), icon, func(): floor_pick = ch)

func _row(title: String) -> HBoxContainer:
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 14 if compact else 16)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.set_meta("group", ButtonGroup.new())
	if compact:
		l.custom_minimum_size.x = 44
		row.add_child(l)
	else:
		add_child(l)
	add_child(row)
	return row

func _choice(row: HBoxContainer, text: String, cost: float, icon: Texture2D, on_pick: Callable) -> void:
	var b := Button.new()
	var price := "included" if cost == 0.0 else "+$%d" % int(cost)
	var words := text + (" " if compact else "\n") + price
	b.text = words
	b.icon = icon
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width", 24 if compact else 40)
	b.custom_minimum_size = Vector2(190, 36) if compact else Vector2(175, 64)
	if compact:
		b.add_theme_font_size_override("font_size", 14)
	b.toggle_mode = true
	b.button_group = row.get_meta("group")
	b.toggled.connect(func(on: bool): b.text = ("✓ " if on else "") + words)
	b.pressed.connect(func():
		on_pick.call()
		picked.emit())
	row.add_child(b)

func _swatch(col: Color) -> Texture2D:
	var img := Image.create(40, 40, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)

# ─── Paying + filling ─────────────────────────────────────────────────────────

## Both walls and a floor picked?
func is_complete() -> bool:
	return wall != "" and not floor_pick.is_empty()

## What the picked look adds to the price of one brand new square (before perks).
func new_square_cost() -> float:
	return ExpansionDefs.wall_cost(wall) + ExpansionDefs.floor_cost(floor_pick.floor) if is_complete() else 0.0

## Would the current pick fill in anything on this square?
func changes(cell: Vector2i) -> bool:
	return (wall != "" and SiteGrid.is_wall_blank(building, cell)) \
		or (not floor_pick.is_empty() and SiteGrid.is_floor_blank(building, cell))

func cost(cell: Vector2i) -> float:
	var c := 0.0
	if wall != "" and SiteGrid.is_wall_blank(building, cell):
		c += ExpansionDefs.wall_cost(wall)
	if not floor_pick.is_empty() and SiteGrid.is_floor_blank(building, cell):
		c += ExpansionDefs.floor_cost(floor_pick.floor)
	return c * (1.0 - _construction_pct("EFFICIENCY") / 100.0)

func total(cells: Array) -> float:
	return cells.reduce(func(sum: float, c: Vector2i) -> float: return sum + cost(c), 0.0)

## Put the picked look on these squares without charging.
func apply(cells: Array) -> void:
	SiteGrid.fill_squares(building, cells, wall, floor_pick.get("floor", ""), floor_pick.get("style", ""))

## Pay for the picked look and put it on. False (and nothing happens) if it's too dear.
func buy(cells: Array) -> bool:
	if not EconomyManager.can_afford(total(cells)):
		return false
	# Construction QUALITY: each square has a chance to cost nothing.
	var free_pct := _construction_pct("QUALITY")
	var paid := cells.filter(func(_c): return not (free_pct > 0.0 and randf() * 100.0 < free_pct))
	EconomyManager.spend_money(total(paid))
	apply(cells)
	return true

func _construction_pct(branch: String) -> float:
	return SkillTreeDatabase.max_effect("Construction", branch, "percent", SkillTreeProgress.unlocked)
