# watershed_editor.gd — Phase 2 landscaping mode for the outside map.
#
# A HUD "Landscaping" toggle drops you into edit mode: pick Dig / Fill / Trench,
# then click grid cells to reshape the land. Dig lowers a cell (water gathers),
# Fill raises it (berms/dams to divert), Trench cuts a fast-draining channel. Each
# action costs money (EconomyManager) + a little in-game time. While editing, an
# elevation overlay + hovered-cell highlight are drawn so you can read the terrain.
# The player can still walk around, so you edit cells near wherever you're standing.
extends Node2D

var _mgr
var _editing: bool = false
var _show_topo: bool = false
var _cell: Vector2i = Vector2i(-1, -1)    # tile under the cursor (highlighted)
var _flash_cell: Vector2i = Vector2i(-1, -1)
var _flash_t: float = 0.0

# Direct click/drag terraforming: pick a tool, then click or drag over the ground.
var _tool: String = ""                    # "" | "dig" | "fill" | "trench"
var _painting: bool = false               # left button held → paint a stroke
var _stroke: Dictionary = {}              # cells already touched this stroke
var _tool_buttons: Dictionary = {}        # tool_id -> Button (for selected state)

var _hud: CanvasLayer
var _palette: PanelContainer
var _balance_lbl: Label
var _topo_legend: PanelContainer

const DIG_COST := 40.0
const FILL_COST := 40.0
const TRENCH_COST := 70.0
const TIME_MIN := 20.0   # in-game minutes spent per action

# Brewery expansion starts OUT HERE: level the pad, then pour its foundation.
# Pouring raises the building (outside shell + interior walls); the floor is then
# finished inside (epoxy + drain). Ground must be dead flat under the whole pad.
const LEVEL_COST := 300.0       # one-click grade the whole pad flat (big pads are tedious by hand)
const LEVEL_MIN := 60.0
const PREP_COST := 250.0        # clear + gravel the leveled pad
const PREP_MIN := 45.0
const FOUNDATION_COST := 800.0
const FOUNDATION_MIN := 90.0

# Turn raw ground into new farmland — per 28px tile (paint with click/drag).
const FARMLAND_COST := 15.0
const FARMLAND_MIN := 3.0

# Grow a building one 100px square at a time (wall outside + floor inside).
const BUILD_COST := 150.0
const BUILD_MIN := 20.0
const PREPARE_MIN := 25.0
const HEAVY_MIN := 40.0
const RETROFIT_MIN := 35.0

## Display name for a pad, from the ExpansionDefs registry ("West Bay" etc).
func _pad_name(key: String) -> String:
	var bp: Array = ExpansionDefs.split_key(key)
	return ExpansionDefs.bay_def(bp[0], bp[1]).get("label", bp[1])

var _pad_buttons: Dictionary = {}   # bay_id -> Button
var _toggle_btn: Button             # "Landscaping"
var _topo_btn: Button               # "Topographic View"
var _prepare_btn: Button
var _level_btn: Button
var _heavy_btn: Button
var _retrofit_btn: Button
var _plot_hint: Label
var _build_wall: String = "wood"    # material picked for the next room square
var _build_floor: String = "concrete"
var _build_style: String = ""       # finished floor's look ("" for concrete)
var _wall_btn: Button
var _floor_btn: OptionButton

# Topographic color ramp, lowland → highland.
const TOPO_COLORS := [
	Color(0.20, 0.45, 0.55),   # 0 lowland (blue-green)
	Color(0.32, 0.55, 0.32),   # 1
	Color(0.66, 0.66, 0.32),   # 2
	Color(0.62, 0.45, 0.25),   # 3
	Color(0.82, 0.74, 0.62),   # 4 highland (light tan)
]

func _ready() -> void:
	z_index = 100          # edit overlay draws on top while editing
	_mgr = get_node_or_null("/root/WatershedManager")
	_build_hud()
	if _mgr and _mgr.has_signal("changed"):
		_mgr.changed.connect(queue_redraw)

# ─── HUD ──────────────────────────────────────────────────────────────────────
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 55   # above the date/time HUD so the palette isn't bled through
	add_child(_hud)

	var toggle := Button.new()
	toggle.text = "Landscaping"
	toggle.anchor_top = 1.0
	toggle.anchor_bottom = 1.0
	toggle.offset_top = -44.0
	toggle.offset_bottom = -8.0
	toggle.offset_left = 12.0
	toggle.offset_right = 150.0
	toggle.pressed.connect(_toggle_edit)
	_hud.add_child(toggle)
	_toggle_btn = toggle

	var topo_btn := Button.new()
	topo_btn.text = "Topographic View"
	topo_btn.anchor_top = 1.0
	topo_btn.anchor_bottom = 1.0
	topo_btn.offset_top = -44.0
	topo_btn.offset_bottom = -8.0
	topo_btn.offset_left = 158.0
	topo_btn.offset_right = 320.0
	topo_btn.pressed.connect(_toggle_topo)
	_hud.add_child(topo_btn)
	_topo_btn = topo_btn

	# Topo legend (Low → High swatches), shown only in topographic view.
	_topo_legend = PanelContainer.new()
	_topo_legend.offset_left = 12.0
	_topo_legend.offset_top = 12.0
	_topo_legend.visible = false
	_hud.add_child(_topo_legend)
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 4)
	_topo_legend.add_child(lrow)
	var low_lbl := Label.new()
	low_lbl.text = "Lowland"
	low_lbl.add_theme_font_size_override("font_size", 11)
	lrow.add_child(low_lbl)
	for tcol in TOPO_COLORS:
		var sw := ColorRect.new()
		sw.color = tcol
		sw.custom_minimum_size = Vector2(22, 16)
		lrow.add_child(sw)
	var high_lbl := Label.new()
	high_lbl.text = "Highland"
	high_lbl.add_theme_font_size_override("font_size", 11)
	lrow.add_child(high_lbl)

	_palette = PanelContainer.new()
	_palette.anchor_top = 1.0
	_palette.anchor_bottom = 1.0
	_palette.anchor_left = 0.5
	_palette.anchor_right = 0.5
	_palette.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_palette.offset_top = -248.0
	_palette.offset_bottom = -10.0
	_palette.visible = false
	# Solid background so the date/time HUD behind it doesn't show through.
	var pal_bg := StyleBoxFlat.new()
	pal_bg.bg_color = Color(0.12, 0.11, 0.09, 0.98)
	pal_bg.border_color = Color(0.40, 0.35, 0.25, 0.9)
	pal_bg.set_border_width_all(1)
	pal_bg.set_corner_radius_all(6)
	pal_bg.set_content_margin_all(8)
	_palette.add_theme_stylebox_override("panel", pal_bg)
	_hud.add_child(_palette)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_palette.add_child(row)

	var hint := Label.new()
	hint.text = "Pick a tool, then click or drag the ground: "
	hint.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	hint.add_theme_font_size_override("font_size", 12)
	row.add_child(hint)

	for spec in [["dig", "Dig  $%d" % int(DIG_COST)], ["fill", "Fill  $%d" % int(FILL_COST)], ["trench", "Trench  $%d" % int(TRENCH_COST)]]:
		var tool_id: String = spec[0]
		var b := Button.new()
		b.text = spec[1]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(120, 40)
		b.pressed.connect(func(): _select_tool(tool_id))
		row.add_child(b)
		_tool_buttons[tool_id] = b

	var farm_btn := Button.new()
	farm_btn.text = "Farmland  $%d/tile" % int(FARMLAND_COST)
	farm_btn.toggle_mode = true
	farm_btn.custom_minimum_size = Vector2(150, 40)
	farm_btn.pressed.connect(func(): _select_tool("farmland"))
	row.add_child(farm_btn)
	_tool_buttons["farmland"] = farm_btn

	var build_btn := Button.new()
	build_btn.text = "Build Room  $%d/sq" % int(BUILD_COST)
	build_btn.toggle_mode = true
	build_btn.custom_minimum_size = Vector2(150, 40)
	build_btn.pressed.connect(func(): _select_tool("build"))
	row.add_child(build_btn)
	_tool_buttons["build"] = build_btn

	_balance_lbl = Label.new()
	_balance_lbl.add_theme_color_override("font_color", Color(0.5, 0.85, 0.5))
	row.add_child(_balance_lbl)

	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(80, 40)
	done.pressed.connect(_toggle_edit)
	row.add_child(done)

	# Plot row: brewery-adjacent ground uses Prepare for Expansion instead of Dig / Level Ground.
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	prow.alignment = BoxContainer.ALIGNMENT_CENTER
	_plot_hint = Label.new()
	_plot_hint.text = "Plot: "
	_plot_hint.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	_plot_hint.add_theme_font_size_override("font_size", 12)
	prow.add_child(_plot_hint)
	_prepare_btn = Button.new()
	_prepare_btn.custom_minimum_size = Vector2(210, 36)
	_prepare_btn.pressed.connect(_prepare_hovered_plot)
	prow.add_child(_prepare_btn)
	_level_btn = Button.new()
	_level_btn.text = "Level Ground  $%d" % int(LEVEL_COST)
	_level_btn.custom_minimum_size = Vector2(170, 36)
	_level_btn.pressed.connect(_level_hovered_ground)
	prow.add_child(_level_btn)
	_heavy_btn = Button.new()
	_heavy_btn.custom_minimum_size = Vector2(230, 36)
	_heavy_btn.pressed.connect(_heavy_hovered_plot)
	prow.add_child(_heavy_btn)
	_retrofit_btn = Button.new()
	_retrofit_btn.custom_minimum_size = Vector2(230, 36)
	_retrofit_btn.pressed.connect(_retrofit_hovered_roof)
	prow.add_child(_retrofit_btn)

	# Second row: pour a brewery-expansion foundation on the leveled pad.
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 8)
	frow.alignment = BoxContainer.ALIGNMENT_CENTER
	# Third row: material picker for the Build Room tool (wall + floor).
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 8)
	mrow.alignment = BoxContainer.ALIGNMENT_CENTER
	var mhint := Label.new()
	mhint.text = "Build with: "
	mhint.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	mhint.add_theme_font_size_override("font_size", 12)
	mrow.add_child(mhint)
	_wall_btn = Button.new()
	_wall_btn.custom_minimum_size = Vector2(150, 34)
	_wall_btn.pressed.connect(_cycle_wall)
	mrow.add_child(_wall_btn)
	_floor_btn = OptionButton.new()
	_floor_btn.custom_minimum_size = Vector2(180, 34)
	for ch in ExpansionDefs.FLOOR_CHOICES:
		var fc: float = ExpansionDefs.floor_cost(ch.floor)
		_floor_btn.add_item("Floor: %s%s%s" % [ch.label, "" if fc == 0.0 else " +$%d" % int(fc),
			"  (tanks OK)" if ch.floor == "epoxy" else ""])
	_floor_btn.item_selected.connect(_pick_floor)
	mrow.add_child(_floor_btn)
	_refresh_material_btns()

	var vb := VBoxContainer.new()
	# Re-parent: wrap the existing row + the foundation + material rows in a VBox.
	_palette.remove_child(row)
	vb.add_child(row)
	vb.add_child(prow)
	vb.add_child(frow)
	vb.add_child(mrow)
	_palette.add_child(vb)

	var fhint := Label.new()
	fhint.text = "Expansion pad: "
	fhint.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	fhint.add_theme_font_size_override("font_size", 12)
	frow.add_child(fhint)
	for key in ExpansionDefs.all_bay_keys():
		var b := Button.new()
		b.custom_minimum_size = Vector2(190, 36)
		b.pressed.connect(func(): _pad_action(key))
		frow.add_child(b)
		_pad_buttons[key] = b
	_refresh_pad_buttons()

func _toggle_edit() -> void:
	_editing = not _editing
	_palette.visible = _editing
	# Leaving (or entering) edit mode disarms the tool + cancels any drag stroke.
	_tool = ""
	_painting = false
	_stroke.clear()
	_cell = Vector2i(-1, -1)
	for id in _tool_buttons:
		(_tool_buttons[id] as Button).button_pressed = false
	if _editing:
		_refresh_balance()
		_refresh_pad_buttons()
		_refresh_plot_buttons()
		var guide = get_node_or_null("/root/BuildGuide")
		if guide and guide.has_method("arm"):
			guide.arm()   # opening a build mode starts the first-build walkthrough
	queue_redraw()

func _toggle_topo() -> void:
	_show_topo = not _show_topo
	_topo_legend.visible = _show_topo
	queue_redraw()

func _refresh_balance() -> void:
	var em = get_node_or_null("/root/EconomyManager")
	_balance_lbl.text = "  $%.0f  " % (em.money if em else 0.0)

# ─── Direct click/drag terraforming ───────────────────────────────────────────
# Pick Dig/Fill/Trench, then click a tile — or hold and drag to paint a whole area.
# The tile under the CURSOR is highlighted; mouse→world uses the same
# get_global_mouse_position() the vessel mover relies on.

func _select_tool(tool_id: String) -> void:
	# Toggle: clicking the active tool again puts the tools away.
	if _tool == tool_id:
		_tool = ""
		_cell = Vector2i(-1, -1)   # no tool armed → drop the hover highlight
	else:
		_tool = tool_id
	for id in _tool_buttons:
		(_tool_buttons[id] as Button).button_pressed = (id == _tool)
	if _tool == "build":
		_toast("Build Room: set Wall + Floor in the palette's bottom row (epoxy or tile = tanks OK), then click a square next to a building.")
	queue_redraw()

func _cursor_cell() -> Vector2i:
	if _mgr == null:
		return Vector2i(-1, -1)
	return _mgr.world_to_cell(get_global_mouse_position())

func _process(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - delta)
		queue_redraw()
	# Highlight the tile under the cursor while a tool is armed.
	if _editing and _mgr != null:
		_refresh_plot_buttons()
		if _tool != "":
			if _tool == "farmland" or _tool == "build":
				# These have their own fine cursor; redraw to track the mouse.
				if _cell != Vector2i(-1, -1):
					_cell = Vector2i(-1, -1)
				queue_redraw()
			else:
				var cc := _cursor_cell()
				if cc != _cell:
					_cell = cc
					queue_redraw()

# Uses _input (not _unhandled_input) so it beats the player's click handler, which
# marks mouse clicks handled. When we act on a field click we consume it too, so
# the player doesn't also react. Clicks over the palette are left for the buttons.
func _input(event: InputEvent) -> void:
	if not _editing or _tool == "":
		return
	if not (event is InputEventMouseButton or event is InputEventMouseMotion):
		return
	if _over_my_ui(get_viewport().get_mouse_position()) or MenuStack.pointer_over_ui():
		return   # pointer is over a palette/button — let the UI handle it
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_painting = true
			_stroke.clear()
			_paint_at_cursor()
		else:
			_painting = false
			_stroke.clear()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _painting:
		_paint_at_cursor()
		get_viewport().set_input_as_handled()

## True only if the pointer is over this editor's own controls (not any full-screen
## HUD like a day/night overlay — gui_get_hovered_control() would catch those too).
func _over_my_ui(mp: Vector2) -> bool:
	if _palette and _palette.visible and _palette.get_global_rect().has_point(mp):
		return true
	if _toggle_btn and _toggle_btn.get_global_rect().has_point(mp):
		return true
	if _topo_btn and _topo_btn.get_global_rect().has_point(mp):
		return true
	return false

## Apply the armed tool to the cell under the cursor, once per cell per drag stroke.
func _paint_at_cursor() -> void:
	if _tool == "farmland":
		_paint_farmland()
		return
	if _tool == "build":
		_paint_build()
		return
	var cell := _cursor_cell()
	if cell.x < 0 or not _mgr.in_bounds(cell.x, cell.y):
		return
	if _stroke.has(cell):
		return   # already shaped this tile in the current stroke
	_stroke[cell] = true
	if _watershed_cell_near_brewery(cell):
		_toast("Near the brewery, use Prepare for Expansion instead of Dig / Level Ground.")
		return
	_apply_tool(cell, _tool)

## Claim the 100px square under the cursor as a new room square for whichever
## building it can extend (wall outside + floor inside).
func _paint_build() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return
	var cell: Vector2i = sg.out_cell_at(get_global_mouse_position())
	if _stroke.has(cell):
		return
	_stroke[cell] = true
	# Don't wall the player in — refuse the square they're standing on (or next to).
	var pm = get_node_or_null("/root/PlayerMover")
	var pl = pm.player if pm else null
	if pl != null:
		var pcell: Vector2i = sg.out_cell_at(pl.global_position)
		if cell == pcell:
			_toast("Move off that spot first — you'd wall yourself in.")
			return
	for b in ExpansionDefs.buildings():
		if sg.can_claim_square(b, cell):
			var base_cost: float = BUILD_COST + ExpansionDefs.wall_cost(_build_wall) \
				+ ExpansionDefs.floor_cost(_build_floor)
			var eff_pct: float = _construction_pct("EFFICIENCY")
			var quality_pct: float = _construction_pct("QUALITY")
			var free_square: bool = quality_pct > 0.0 and randf() * 100.0 < quality_pct
			var cost: float = 0.0 if free_square else base_cost * (1.0 - eff_pct / 100.0)
			if not _charge(cost, _build_minutes()):
				return
			sg.claim_square(b, cell, _build_wall, _build_floor, _build_style)
			_refresh_balance()
			var msg := "Room added (%s walls, %s floor) to the %s." % [
				ExpansionDefs.wall_label(_build_wall), ExpansionDefs.FLOOR_STYLE_NAMES.get(_build_style, "Concrete"),
				ExpansionDefs.def(b).get("label", b)]
			if free_square:
				msg += "  Free — nice build!"
			# QUANTITY: chance to also claim the next square over, free.
			var quantity_pct: float = _construction_pct("QUANTITY")
			if quantity_pct > 0.0 and randf() * 100.0 < quantity_pct:
				var bonus_cell: Vector2i = cell + Vector2i(1, 0)
				if sg.can_claim_square(b, bonus_cell):
					sg.claim_square(b, bonus_cell, _build_wall, _build_floor, _build_style)
					msg += "  Bonus square claimed free!"
			_toast(msg)
			return
	_toast("Build only next to an existing building.")

## The Construction skill tree's current % bonus for one branch ("SPEED" /
## "EFFICIENCY" / "QUALITY" / "QUANTITY") — 0 if nothing's unlocked yet.
func _construction_pct(branch: String) -> float:
	return SkillTreeDatabase.max_effect("Construction", branch, "percent", SkillTreeProgress.unlocked)

## In-game minutes a Build Room click costs, shaved down by Construction SPEED.
func _build_minutes() -> float:
	return maxf(4.0, BUILD_MIN * (1.0 - _construction_pct("SPEED") / 100.0))

## WALL_ORDER minus "cinderblock" until its Construction blueprint is unlocked.
func _available_wall_order() -> Array:
	var out: Array = []
	for w in ExpansionDefs.WALL_ORDER:
		if w == "cinderblock" and not SkillTreeProgress.is_unlocked(
				"Construction_blueprints_cinderblock_structures"):
			continue
		out.append(w)
	return out

func _cycle_wall() -> void:
	var order: Array = _available_wall_order()
	var i: int = order.find(_build_wall)
	_build_wall = order[(i + 1) % order.size()]
	_refresh_material_btns()

func _pick_floor(i: int) -> void:
	_build_floor = ExpansionDefs.FLOOR_CHOICES[i].floor
	_build_style = ExpansionDefs.FLOOR_CHOICES[i].style

func _refresh_material_btns() -> void:
	if _wall_btn:
		var wc: float = ExpansionDefs.wall_cost(_build_wall)
		_wall_btn.text = "Wall: %s%s" % [ExpansionDefs.wall_label(_build_wall), "" if wc == 0.0 else " +$%d" % int(wc)]

## Convert the 28px farm tile under the cursor into farmland, if it's clear of any
## building footprint and taproom seating.
func _paint_farmland() -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		return
	var cell: Vector2i = fs.cell_at_world(get_global_mouse_position())
	if _stroke.has(cell):
		return
	_stroke[cell] = true
	if fs.has_tile(cell.x, cell.y):
		return   # already farmland
	var rect := Rect2(fs.ORIGIN + Vector2(cell) * fs.CELL_PX, Vector2(fs.CELL_PX, fs.CELL_PX))
	if _farm_tile_blocked(rect):
		_toast("Can't put farmland there — a building or taproom seating is in the way.")
		return
	if not _charge(FARMLAND_COST, FARMLAND_MIN):
		return
	fs.convert(cell.x, cell.y)
	_refresh_balance()
	_toast("Farmland laid — walk onto it and press E to plow & plant.")

## True if a farm tile's world rect overlaps any building footprint or a taproom
## outdoor-seating table.
func _farm_tile_blocked(rect: Rect2) -> bool:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("outside_building_blocks") and sg.outside_building_blocks(rect):
		return true
	var scene := get_tree().current_scene
	# the farm outbuildings (malt house + hop house, moved east of the creek 11-30)
	for path in ["World/MaltHouse", "World/Pelletizer"]:
		var ob = scene.get_node_or_null(path) if scene else null
		var ov = ob.get_node_or_null("V") if ob else null
		if ov and Rect2(ob.global_position + Vector2(ov.offset_left, ov.offset_top),
				Vector2(ov.offset_right - ov.offset_left, ov.offset_bottom - ov.offset_top + 40.0)).intersects(rect):
			return true
	var bar = scene.get_node_or_null("World/OutsideBar") if scene else null
	if bar:
		for t in bar.get_children():
			if t is StaticBody2D:
				var v = t.get_node_or_null("V")
				if v:
					var wr := Rect2(t.global_position + Vector2(v.offset_left, v.offset_top),
						Vector2(v.offset_right - v.offset_left, v.offset_bottom - v.offset_top))
					if wr.intersects(rect):
						return true
	return false

func _apply_tool(cell: Vector2i, tool: String) -> void:
	var cost := _cost_for(tool)
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("can_afford") and not em.can_afford(cost):
		_painting = false
		_toast("Not enough money — need $%d" % int(cost))
		return
	if em and em.has_method("spend_money"):
		em.spend_money(cost)
	match tool:
		"fill":   _mgr.raise_ground(cell.x, cell.y)
		"trench": _mgr.make_trench(cell.x, cell.y)
		_:        _mgr.dig(cell.x, cell.y)
	_flash_cell = cell
	_flash_t = 0.5
	_advance_time(TIME_MIN)
	_refresh_balance()
	_refresh_pad_buttons()   # leveling may have made a pad ready to prep/pour
	queue_redraw()

## True if every watershed cell under a bay's outside pad shares one elevation —
## i.e. the ground is dead flat and ready for a foundation.
func _region_is_flat(key: String) -> bool:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null or _mgr == null:
		return false
	var bp: Array = ExpansionDefs.split_key(key)
	var region: Rect2 = sg.outside_bay_region(bp[0], bp[1])
	if region.size == Vector2.ZERO:
		return false
	var c0: Vector2i = _mgr.world_to_cell(region.position)
	var c1: Vector2i = _mgr.world_to_cell(region.end - Vector2(1, 1))
	var first := -999
	for cr in range(mini(c0.y, c1.y), maxi(c0.y, c1.y) + 1):
		for cc in range(mini(c0.x, c1.x), maxi(c0.x, c1.x) + 1):
			if not _mgr.in_bounds(cc, cr):
				continue
			var e: int = _mgr.elevation_at(cc, cr)
			if first == -999:
				first = e
			elif e != first:
				return false
	return first != -999

## Grade every watershed cell under a pad to one uniform elevation (rounded average).
func _level_region(key: String) -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null or _mgr == null:
		return
	var bp: Array = ExpansionDefs.split_key(key)
	var region: Rect2 = sg.outside_bay_region(bp[0], bp[1])
	if region.size == Vector2.ZERO:
		return
	var c0: Vector2i = _mgr.world_to_cell(region.position)
	var c1: Vector2i = _mgr.world_to_cell(region.end - Vector2(1, 1))
	var y0: int = mini(c0.y, c1.y)
	var y1: int = maxi(c0.y, c1.y)
	var x0: int = mini(c0.x, c1.x)
	var x1: int = maxi(c0.x, c1.x)
	var total := 0
	var n := 0
	for cr in range(y0, y1 + 1):
		for cc in range(x0, x1 + 1):
			if _mgr.in_bounds(cc, cr):
				total += _mgr.elevation_at(cc, cr)
				n += 1
	if n == 0:
		return
	var target: int = int(round(float(total) / float(n)))
	for cr2 in range(y0, y1 + 1):
		for cc2 in range(x0, x1 + 1):
			if _mgr.in_bounds(cc2, cr2):
				_mgr.set_elevation(cc2, cr2, target)

## One button per pad, advancing the build sequence: level → PREP → POUR.
func _pad_action(key: String) -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return
	var nm := _pad_name(key)
	if sg.bay_claimed(key):
		_toast("%s pad already has a foundation." % nm)
		return
	if not _region_is_flat(key):
		# Grade the whole pad flat in one action (hand-leveling a big pad is tedious).
		if not _charge(LEVEL_COST, LEVEL_MIN):
			return
		_level_region(key)
		_refresh_balance()
		_refresh_pad_buttons()
		_toast("%s pad graded level — now prep it." % nm)
		queue_redraw()
		return
	if not sg.is_pad_prepped(key):
		# Step: PREP (clear + gravel the level pad).
		if not _charge(PREP_COST, PREP_MIN):
			return
		sg.set_pad_prepped(key, true)
		_toast("%s prepped — gravel base down. Now pour the foundation." % nm)
	else:
		# Step: POUR foundation (raises the shell here + interior walls on entry).
		if not _charge(FOUNDATION_COST, FOUNDATION_MIN):
			return
		sg.claim_bay(key)
		_toast("%s foundation poured! Finish the floor inside — epoxy + drain." % nm)
	_refresh_balance()
	_refresh_pad_buttons()
	queue_redraw()

## Spend money + time; false (with a toast) if unaffordable.
func _charge(cost: float, minutes: float) -> bool:
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("can_afford") and not em.can_afford(cost):
		_toast("Not enough money — need $%d" % int(cost))
		return false
	if em and em.has_method("spend_money"):
		em.spend_money(cost)
	_advance_time(minutes)
	return true

## Relabel + enable/disable each pad button for its current build stage.
func _cursor_out_cell() -> Vector2i:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return Vector2i(-999, -999)
	return sg.out_cell_at(get_global_mouse_position())

func _watershed_cell_near_brewery(cell: Vector2i) -> bool:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null or _mgr == null:
		return false
	var origin: Vector2 = _mgr.cell_origin(cell.x, cell.y)
	var rect := Rect2(origin, Vector2(_mgr.CELL_PX, _mgr.CELL_PX))
	var c0: Vector2i = sg.out_cell_at(rect.position)
	var c1: Vector2i = sg.out_cell_at(rect.end - Vector2(1, 1))
	for r in range(mini(c0.y, c1.y), maxi(c0.y, c1.y) + 1):
		for c in range(mini(c0.x, c1.x), maxi(c0.x, c1.x) + 1):
			if sg.is_near_brewery(Vector2i(c, r)):
				return true
	return false

func _refresh_plot_buttons() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null or _prepare_btn == null:
		return
	var cell: Vector2i = _cursor_out_cell()
	var actions: Array = sg.plot_actions_for(cell)
	var near: bool = sg.is_near_brewery(cell)
	_prepare_btn.visible = near
	_level_btn.visible = not near
	_prepare_btn.text = "Prepare for Expansion  $%d" % int(sg.PREPARE_EXPANSION_COST)
	_prepare_btn.disabled = not sg.can_claim_square("brewery", cell)
	_prepare_btn.tooltip_text = "Join this plot to the brewery. Newly adjacent outer plots become eligible next."
	_level_btn.disabled = near
	_level_btn.tooltip_text = "Level Ground is for plots away from the brewery."
	_heavy_btn.text = "Heavy Foundation  $%d" % int(sg.HEAVY_FOUNDATION_COST)
	_heavy_btn.disabled = sg.is_building_square("brewery", cell) or sg.is_heavy_prep(cell)
	_heavy_btn.tooltip_text = "Reinforced earth for outdoor / roof-supported tanks. Costs more than building expansion."
	_retrofit_btn.text = "Retrofit Tank Roof  $%d" % int(sg.ROOF_RETROFIT_COST)
	_retrofit_btn.disabled = not sg.is_building_square("brewery", cell) or sg.is_tank_roof("brewery", cell)
	_retrofit_btn.tooltip_text = "Reinforce this existing roof section so outdoor/roof tanks can mount here."
	if _plot_hint:
		var bits: PackedStringArray = PackedStringArray()
		for a in actions:
			bits.append(str(a))
		_plot_hint.text = "Plot: %s" % ", ".join(bits)

func _prepare_hovered_plot() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return
	var cell: Vector2i = _cursor_out_cell()
	if not sg.is_near_brewery(cell):
		_toast("Prepare for Expansion only works on plots next to the brewery.")
		return
	if not sg.can_claim_square("brewery", cell):
		_toast("That plot can't join the brewery yet.")
		return
	if not _charge(sg.PREPARE_EXPANSION_COST, PREPARE_MIN):
		return
	if not sg.prepare_for_expansion(cell, _build_wall, _build_floor, _build_style):
		_toast("Couldn't prepare that plot.")
		return
	_refresh_balance()
	_refresh_plot_buttons()
	_toast("Prepared for expansion — that square is now part of the brewery.")
	queue_redraw()

func _level_hovered_ground() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	var cell: Vector2i = _cursor_out_cell()
	if sg != null and sg.is_near_brewery(cell):
		_toast("Near the brewery, use Prepare for Expansion instead of Dig / Level Ground.")
		return
	var wcell := _cursor_cell()
	if wcell.x < 0 or _mgr == null or not _mgr.in_bounds(wcell.x, wcell.y):
		_toast("Hover a ground plot to Level Ground.")
		return
	if not _charge(LEVEL_COST, LEVEL_MIN):
		return
	var elev: int = _mgr.elevation_at(wcell.x, wcell.y)
	_mgr.set_elevation(wcell.x, wcell.y, elev)
	_refresh_balance()
	_toast("Level Ground — plot graded.")
	queue_redraw()

func _heavy_hovered_plot() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return
	var cell: Vector2i = _cursor_out_cell()
	if sg.is_building_square("brewery", cell):
		_toast("That's already building — retrofit the roof instead.")
		return
	if sg.is_heavy_prep(cell):
		_toast("That pad already has a heavy foundation.")
		return
	if not _charge(sg.HEAVY_FOUNDATION_COST, HEAVY_MIN):
		return
	if not sg.heavy_prep_square(cell):
		_toast("Heavy foundation only next to a building.")
		return
	_refresh_balance()
	_refresh_plot_buttons()
	_toast("Heavy foundation in — outdoor/roof tanks can sit on this reinforced pad.")
	queue_redraw()

func _retrofit_hovered_roof() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return
	var cell: Vector2i = _cursor_out_cell()
	if not sg.is_building_square("brewery", cell):
		_toast("Hover an existing brewery roof square to retrofit it.")
		return
	if sg.is_tank_roof("brewery", cell):
		_toast("That roof section is already tank-ready.")
		return
	if not _charge(sg.ROOF_RETROFIT_COST, RETROFIT_MIN):
		return
	if not sg.retrofit_tank_roof("brewery", cell):
		_toast("Couldn't retrofit that roof section.")
		return
	_refresh_balance()
	_refresh_plot_buttons()
	_toast("Tank roof retrofitted — this section can hold outdoor/roof tanks.")
	queue_redraw()

func _refresh_pad_buttons() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	for key in _pad_buttons:
		var b: Button = _pad_buttons[key]
		var nm := _pad_name(key)
		if sg == null:
			continue
		if sg.bay_claimed(key):
			b.text = "%s: built ✓" % nm
			b.disabled = true
		elif not _region_is_flat(key):
			b.text = "Level %s Pad  $%d" % [nm, int(LEVEL_COST)]
			b.disabled = false
		elif not sg.is_pad_prepped(key):
			b.text = "Prep %s  $%d" % [nm, int(PREP_COST)]
			b.disabled = false
		else:
			b.text = "Pour %s  $%d" % [nm, int(FOUNDATION_COST)]
			b.disabled = false

func _cost_for(tool: String) -> float:
	match tool:
		"fill":   return FILL_COST
		"trench": return TRENCH_COST
		_:        return DIG_COST

func _advance_time(minutes: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		tm._day_timer += (minutes / 1440.0) * float(tm.REAL_SECONDS_PER_DAY)

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg)

# ─── Overlays ─────────────────────────────────────────────────────────────────
func _draw() -> void:
	if _mgr == null:
		return
	if _editing:
		_draw_edit_overlay()
	elif _show_topo:
		_draw_topo()

## The landscaping overlay — plain elevation tint + grid + hovered-cell outline.
func _draw_edit_overlay() -> void:
	var cols: int = _mgr.COLS
	var rows: int = _mgr.ROWS
	var cell: float = _mgr.CELL_PX
	var max_tier: float = float(_mgr.MAX_TIER)
	for r in rows:
		for c in cols:
			var pos: Vector2 = _mgr.cell_origin(c, r)
			var rect := Rect2(pos, Vector2(cell, cell))
			var e: int = _mgr.elevation_at(c, r)
			var f := float(e) / max_tier
			var col := Color(0.18, 0.22, 0.38).lerp(Color(0.56, 0.46, 0.28), f)
			draw_rect(rect, Color(col.r, col.g, col.b, 0.45))
			draw_rect(rect, Color(0, 0, 0, 0.25), false, 1.0)   # grid line
			if bool(_mgr.is_trench(c, r)):
				draw_rect(rect.grow(-cell * 0.3), Color(0.15, 0.3, 0.62, 0.85))
	# Highlight the tile under the cursor — the one the armed tool will shape.
	if _cell.x >= 0:
		var hpos: Vector2 = _mgr.cell_origin(_cell.x, _cell.y)
		draw_rect(Rect2(hpos, Vector2(cell, cell)), Color(1.0, 1.0, 0.35, 0.95), false, 4.0)
	# Brief flash where an action just landed.
	if _flash_t > 0.0 and _flash_cell.x >= 0:
		var fpos: Vector2 = _mgr.cell_origin(_flash_cell.x, _flash_cell.y)
		draw_rect(Rect2(fpos, Vector2(cell, cell)), Color(1.0, 0.95, 0.4, (_flash_t / 0.5) * 0.65))
	# Expansion pads — where the brewery can grow. Green when level (ready to pour),
	# amber when the ground still needs flattening. Poured pads are skipped.
	_draw_expansion_pads()
	# Farmland brush: outline the 28px tile under the cursor (green if placeable, red if blocked).
	if _tool == "farmland":
		_draw_farmland_cursor()
	# Build tool: show claimed room squares + the 100px cell under the cursor.
	if _tool == "build":
		_draw_build_grid()

func _draw_build_grid() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return
	# Already-claimed room squares (soft green).
	for b in ExpansionDefs.buildings():
		for cell in sg.claimed_squares(b):
			draw_rect(sg.out_cell_rect(cell), Color(0.40, 0.85, 0.50, 0.22))
	# Cursor cell — green if it can extend a building, else red.
	var cur: Vector2i = sg.out_cell_at(get_global_mouse_position())
	var ok := false
	for b in ExpansionDefs.buildings():
		if sg.can_claim_square(b, cur):
			ok = true
			break
	var col := Color(0.45, 0.85, 0.4, 0.95) if ok else Color(0.85, 0.35, 0.3, 0.95)
	draw_rect(sg.out_cell_rect(cur), Color(col.r, col.g, col.b, 0.20))
	draw_rect(sg.out_cell_rect(cur), col, false, 2.0)

func _draw_farmland_cursor() -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		return
	var cell: Vector2i = fs.cell_at_world(get_global_mouse_position())
	var rect := Rect2(fs.ORIGIN + Vector2(cell) * fs.CELL_PX, Vector2(fs.CELL_PX, fs.CELL_PX))
	var placeable: bool = not fs.has_tile(cell.x, cell.y) and not _farm_tile_blocked(rect)
	var col := Color(0.45, 0.85, 0.4, 0.95) if placeable else Color(0.85, 0.35, 0.3, 0.95)
	draw_rect(rect, Color(col.r, col.g, col.b, 0.18))
	draw_rect(rect, col, false, 2.0)

func _draw_expansion_pads() -> void:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null:
		return
	for key in ExpansionDefs.all_bay_keys():
		if sg.bay_claimed(key):
			continue
		var bp: Array = ExpansionDefs.split_key(key)
		var region: Rect2 = sg.outside_bay_region(bp[0], bp[1])
		if region.size == Vector2.ZERO:
			continue
		# Three stages: needs leveling (amber) → ready to prep (blue) → prepped/pour (green).
		var col: Color
		var stage: String
		if not _region_is_flat(key):
			col = Color(0.9, 0.65, 0.25, 0.95); stage = "needs flattening"
		elif not sg.is_pad_prepped(key):
			col = Color(0.45, 0.7, 0.95, 0.95); stage = "LEVEL — ready to prep"
		else:
			col = Color(0.4, 0.85, 0.5, 0.95); stage = "PREPPED — ready to pour"
		draw_rect(region, Color(col.r, col.g, col.b, 0.12))
		draw_rect(region, col, false, 3.0)
		draw_string(ThemeDB.fallback_font, region.position + Vector2(10, 26), "%s — %s" % [_pad_name(key).to_upper(), stage], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)

## Topographic view — highland/lowland color ramp + contour lines on tier edges.
func _draw_topo() -> void:
	var cols: int = _mgr.COLS
	var rows: int = _mgr.ROWS
	var cell: float = _mgr.CELL_PX
	var last: int = TOPO_COLORS.size() - 1
	for r in rows:
		for c in cols:
			var pos: Vector2 = _mgr.cell_origin(c, r)
			var e: int = _mgr.elevation_at(c, r)
			var col: Color = TOPO_COLORS[clampi(e, 0, last)]
			draw_rect(Rect2(pos, Vector2(cell, cell)), Color(col.r, col.g, col.b, 0.5))
	# Contour lines wherever the elevation tier changes between neighbors.
	var line_col := Color(0.08, 0.08, 0.08, 0.6)
	for r in rows:
		for c in cols:
			var pos: Vector2 = _mgr.cell_origin(c, r)
			var e: int = _mgr.elevation_at(c, r)
			if c + 1 < cols and _mgr.elevation_at(c + 1, r) != e:
				draw_line(pos + Vector2(cell, 0), pos + Vector2(cell, cell), line_col, 2.0)
			if r + 1 < rows and _mgr.elevation_at(c, r + 1) != e:
				draw_line(pos + Vector2(0, cell), pos + Vector2(cell, cell), line_col, 2.0)
