# watershed_editor.gd — the outside map's Landscaping menu (+ the Topographic View).
#
# The ground outside can only become two things, plus a third once you brew big:
#   • Farmland         — click / drag tiles to turn them into farm plots.
#   • Add to Building  — pick walls + a floor (room_finish_picker.gd), then click
#                        squares touching the brewery. Squares added before both are
#                        picked go up BLANK (white, slowly flashing: see
#                        blank_square_flash.gd) and fill in once they are. The sour
#                        warehouse grows here too, one whole wing at a time.
#   • Outside Tank Farm — only shown once the brewhouse can fill it (TankFarm).
# Everything costs money (EconomyManager) + a little in-game time.
extends Node2D

const RoomFinishPicker := preload("res://scripts/ui/room_finish_picker.gd")
const BlankSquareFlash := preload("res://scripts/core/blank_square_flash.gd")
const BUILDING := "brewery"

var _mgr
var _grid
var _editing: bool = false
var _show_topo: bool = false
var _flash: Node2D                        # the slow pulse on unfinished squares

# Pick a tool, then click or drag over the ground.
var _tool: String = ""                    # "" | "farmland" | "build" | "tankfarm"
var _painting: bool = false               # left button held → paint a stroke
var _stroke: Dictionary = {}              # cells already touched this stroke
var _tool_buttons: Dictionary = {}        # tool_id -> Button (for selected state)
var _open_squares: Array = []             # squares the brewery could grow onto right now

var _hud: CanvasLayer
var _palette: PanelContainer
var _hint: Label
var _finish: RoomFinishPicker       # walls + floor for new squares
var _balance_lbl: Label
var _topo_legend: PanelContainer
var _toggle_btn: Button             # "Landscaping"
var _topo_btn: Button               # "Topographic View"

# Turn raw ground into new farmland — per farm tile (paint with click/drag).
const FARMLAND_COST := 15.0
const FARMLAND_MIN := 3.0

# Grow the brewery one 100px square at a time (walls + floor can add to this).
const BUILD_COST := 150.0
const BUILD_MIN := 20.0

# A sour warehouse wing: ground levelled, foundation poured, shell up, in one go.
const WING_COST := 1050.0
const WING_MIN := 135.0
const TANK_FARM_MIN := 135.0

const HINTS := {
	"": "Pick what this ground should become.",
	"farmland": "Click or drag over open ground to make farm tiles.",
	"build": "Pick walls and a floor, then click squares touching the brewery.",
	"tankfarm": "Point at open ground touching the brewery, then click. Its door faces south.",
}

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
	_grid = get_node_or_null("/root/SiteGrid")
	_build_hud()
	if _mgr and _mgr.has_signal("changed"):
		_mgr.changed.connect(queue_redraw)
	if _grid:
		_grid.changed.connect(_on_grid_changed)
		_flash = BlankSquareFlash.new()
		_flash.building = BUILDING
		_flash.cell_rect = _grid.out_cell_rect
		_flash.z_as_relative = false
		_flash.z_index = 7            # just over the brewery's exterior sprite (z 6)
		add_child(_flash)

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
	_palette.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_palette.offset_top = -56.0
	_palette.offset_bottom = -56.0      # sits above the Landscaping / Topographic buttons
	_palette.visible = false
	_hud.add_child(_palette)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_palette.add_child(vb)
	_hint = Label.new()
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 14)
	vb.add_child(_hint)

	_finish = RoomFinishPicker.new()
	_finish.building = BUILDING
	_finish.compact = true
	_finish.visible = false
	_finish.add_walls()
	_finish.add_floors()
	_finish.picked.connect(_on_finish_picked)
	vb.add_child(_finish)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row)
	_add_tool_btn(row, "farmland", "Farmland  $%d/tile" % int(FARMLAND_COST))
	_add_tool_btn(row, "build", "Add to Building  $%d/sq" % int(BUILD_COST))
	_add_tool_btn(row, "tankfarm", "Outside Tank Farm  $%d" % int(TankFarmPlacer.cost()))
	_balance_lbl = Label.new()
	_balance_lbl.add_theme_color_override("font_color", NLStyle.MINT)
	row.add_child(_balance_lbl)
	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(80, 40)
	done.pressed.connect(_toggle_edit)
	row.add_child(done)

func _add_tool_btn(row: HBoxContainer, tool_id: String, text: String) -> void:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(170, 40)
	b.pressed.connect(func(): _select_tool(tool_id))
	row.add_child(b)
	_tool_buttons[tool_id] = b

func _toggle_edit() -> void:
	_editing = not _editing
	_palette.visible = _editing
	# Leaving (or entering) edit mode disarms the tool + cancels any drag stroke.
	_painting = false
	_stroke.clear()
	_arm("")
	if _editing:
		_refresh_balance()
		_on_grid_changed()
		var guide = get_node_or_null("/root/BuildGuide")
		if guide and guide.has_method("arm"):
			guide.arm()   # opening a build mode starts the first-build walkthrough

func _toggle_topo() -> void:
	_show_topo = not _show_topo
	_topo_legend.visible = _show_topo
	queue_redraw()

func _refresh_balance() -> void:
	var em = get_node_or_null("/root/EconomyManager")
	_balance_lbl.text = "  $%.0f  " % (em.money if em else 0.0)

## The tank farm isn't on the menu until the brewhouse is big enough, and there's one.
func _refresh_tank_farm_btn() -> void:
	(_tool_buttons["tankfarm"] as Button).visible = TankFarm.available(self) and _grid.tank_farms.is_empty()

func _on_grid_changed() -> void:
	if not _editing:
		return
	_refresh_tank_farm_btn()
	_open_squares.clear()
	var seen := {}
	for sq in _grid.building_squares(BUILDING):
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var c: Vector2i = sq + d
			if not seen.has(c):
				seen[c] = true
				if _grid.can_claim_square(BUILDING, c):
					_open_squares.append(c)
	queue_redraw()

# ─── Tools ────────────────────────────────────────────────────────────────────

func _select_tool(tool_id: String) -> void:
	# Toggle: clicking the active tool again puts the tools away.
	_arm("" if _tool == tool_id else tool_id)

func _arm(tool_id: String) -> void:
	_tool = tool_id
	for id in _tool_buttons:
		(_tool_buttons[id] as Button).set_pressed_no_signal(id == _tool)
	_hint.text = HINTS[_tool]
	_finish.visible = _tool == "build"
	queue_redraw()

func _process(_delta: float) -> void:
	if _editing and _tool != "":
		queue_redraw()   # the cursor outline follows the mouse

# Uses _input (not _unhandled_input) so it beats the player's click handler, which
# marks mouse clicks handled. When we act on a field click we consume it too, so
# the player doesn't also react. Clicks over the palette are left for the buttons.
func _input(event: InputEvent) -> void:
	if not _editing or MenuStack.is_open():
		return
	if not (event is InputEventMouseButton or event is InputEventMouseMotion):
		return
	if _over_my_ui(get_viewport().get_mouse_position()) or MenuStack.pointer_over_ui():
		return   # pointer is over a palette/button — let the UI handle it
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_painting = false
		if event.pressed:
			if _finish_square_at_cursor():
				get_viewport().set_input_as_handled()
				return
			if _tool == "":
				return
			_painting = _tool != "tankfarm"
			_stroke.clear()
			_paint_at_cursor()
		elif _tool == "":
			return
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

## Apply the armed tool under the cursor, once per cell per drag stroke.
func _paint_at_cursor() -> void:
	match _tool:
		"farmland": _paint_farmland()
		"build": _paint_build()
		"tankfarm": _place_tank_farm()

## Clicked a flashing square: fill it in with the picked walls + floor.
func _finish_square_at_cursor() -> bool:
	if _tool not in ["", "build"]:
		return false
	var cell: Vector2i = _grid.out_cell_at(get_global_mouse_position())
	if not _grid.is_square_blank(BUILDING, cell):
		return false
	if _tool == "":
		_arm("build")   # show the choices
	if _finish.is_complete():
		_fill_in([cell])
	else:
		_toast("Pick its walls and floor in the menu below.")
	return true

## Once walls and a floor are both picked, every flashing square gets them.
func _on_finish_picked() -> void:
	if not _finish.is_complete():
		return
	(_tool_buttons["build"] as Button).text = "Add to Building  $%d/sq" % int(BUILD_COST + _finish.new_square_cost())
	var blank: Array = _grid.blank_squares(BUILDING)
	if not blank.is_empty():
		_fill_in(blank)

func _fill_in(cells: Array) -> void:
	var cost: float = _finish.total(cells)
	if _finish.buy(cells):
		_refresh_balance()
		_toast("Walls and floor are in.")
	else:
		_toast("Not enough money for the walls and floor. You need $%d." % int(cost))

## Add the 100px square under the cursor to the brewery (blank if no walls + floor are
## picked yet), or pour the sour warehouse wing under it.
func _paint_build() -> void:
	var cell: Vector2i = _grid.out_cell_at(get_global_mouse_position())
	if _stroke.has(cell):
		return
	var first: bool = _stroke.is_empty()
	_stroke[cell] = true
	var wing := _wing_at_cursor()
	if wing != "":
		if first:
			_build_wing(wing)
		return
	if not _grid.can_claim_square(BUILDING, cell):
		if first:   # dragging past the edge shouldn't nag
			_toast("That's already part of the brewery." if _grid.is_building_square(BUILDING, cell)
				else "New squares have to touch the brewery.")
		return
	# Don't wall the player in — refuse the square they're standing on.
	var pm = get_node_or_null("/root/PlayerMover")
	var pl = pm.player if pm else null
	if pl != null and cell == _grid.out_cell_at(pl.global_position):
		_toast("Move off that spot first — you'd wall yourself in.")
		return
	var free_square: bool = _roll("QUALITY")
	var cost: float = 0.0 if free_square else (BUILD_COST + _finish.new_square_cost()) * (1.0 - _construction_pct("EFFICIENCY") / 100.0)
	if not _charge(cost, _build_minutes()):
		_painting = false
		return
	_grid.claim_square(BUILDING, cell, ExpansionDefs.BLANK, ExpansionDefs.BLANK)
	var added := [cell]
	var msg := "Square added." if _finish.is_complete() else "Square added. Pick its walls and floor to finish it."
	if free_square:
		msg += "  Free — nice build!"
	# QUANTITY: chance to also get the next square over, free.
	var bonus_cell: Vector2i = cell + Vector2i(1, 0)
	if _grid.can_claim_square(BUILDING, bonus_cell) and _roll("QUANTITY"):
		_grid.claim_square(BUILDING, bonus_cell, ExpansionDefs.BLANK, ExpansionDefs.BLANK)
		added.append(bonus_cell)
		msg += "  Bonus square, free!"
	if _finish.is_complete():
		_finish.apply(added)
	_refresh_balance()
	_toast(msg)

func _roll(branch: String) -> bool:
	var pct: float = _construction_pct(branch)
	return pct > 0.0 and randf() * 100.0 < pct

## The Construction skill tree's current % bonus for one branch ("SPEED" /
## "EFFICIENCY" / "QUALITY" / "QUANTITY") — 0 if nothing's unlocked yet.
func _construction_pct(branch: String) -> float:
	return SkillTreeDatabase.max_effect("Construction", branch, "percent", SkillTreeProgress.unlocked)

## In-game minutes one new square costs, shaved down by Construction SPEED.
func _build_minutes() -> float:
	return maxf(4.0, BUILD_MIN * (1.0 - _construction_pct("SPEED") / 100.0))

# ── Sour warehouse wings (its bays in ExpansionDefs) ──

## The unbuilt sour warehouse wing under the cursor ("sour:east"), or "".
func _wing_at_cursor() -> String:
	for key in ExpansionDefs.all_bay_keys():
		if not _grid.bay_claimed(key) and _wing_rect(key).has_point(get_global_mouse_position()):
			return key
	return ""

func _wing_rect(key: String) -> Rect2:
	var bp: Array = ExpansionDefs.split_key(key)
	return _grid.outside_bay_region(bp[0], bp[1])

func _build_wing(key: String) -> void:
	if _ground_taken(_wing_rect(key)):
		_toast("Something is already standing there.")
		return
	if not _charge(WING_COST, WING_MIN):
		return
	_level_region(key)
	_grid.claim_bay(key)
	_refresh_balance()
	_toast("%s built." % ExpansionDefs.bay_def("sour", ExpansionDefs.split_key(key)[1]).get("label", "New wing"))

## Grade every watershed cell under a wing to one uniform elevation (rounded average).
func _level_region(key: String) -> void:
	if _mgr == null:
		return
	var region: Rect2 = _wing_rect(key)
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

# ── Outside tank farm ──

func _place_tank_farm() -> void:
	var placer := get_node_or_null("../TankFarmPlacer") as TankFarmPlacer
	if placer == null:
		return
	var plan: Dictionary = placer.plan_at(get_global_mouse_position())
	var why := _tank_farm_problem(plan)
	if why != "":
		_toast(why)
		return
	if not _charge(TankFarmPlacer.cost(), TANK_FARM_MIN):
		return
	placer.place(plan)
	_arm("")
	_refresh_balance()
	_toast("Outside tank farm built. Go in through its south door, or from inside the brewery.")

func _tank_farm_problem(plan: Dictionary) -> String:
	if plan.why == "" and _ground_taken(plan.rect):
		return "Something is already standing there."
	return plan.why

# ── Farmland ──

## Convert the farm tile under the cursor into farmland, if it's clear of any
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
	if _ground_taken(rect):
		_toast("Can't put farmland there — a building or taproom seating is in the way.")
		return
	if not _charge(FARMLAND_COST, FARMLAND_MIN):
		return
	fs.convert(cell.x, cell.y)
	_refresh_balance()
	_toast("Farmland laid — walk onto it and press E to plow & plant.")

## True if this ground is under a building, the tank farm, a farm outbuilding or a
## taproom outdoor-seating table.
func _ground_taken(rect: Rect2) -> bool:
	if _grid.outside_building_blocks(rect):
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
	if _editing:
		match _tool:
			"farmland": _draw_farmland_cursor()
			"build": _draw_build_grid()
			"tankfarm": _draw_tank_farm_ghost()
	if _show_topo and _mgr != null:
		_draw_topo()

const OK_COL := Color(0.45, 0.85, 0.4, 0.95)
const BAD_COL := Color(0.85, 0.35, 0.3, 0.95)

func _outline(r: Rect2, col: Color, fill: float, width: float) -> void:
	draw_rect(r, Color(col.r, col.g, col.b, fill))
	draw_rect(r, col, false, width)

## Every square the brewery can grow onto (faint), the sour warehouse wings, and the
## square under the cursor: green = can build, gold = click to finish it, red = no.
func _draw_build_grid() -> void:
	for cell in _open_squares:
		_outline(_grid.out_cell_rect(cell).grow(-4.0), Color(OK_COL, 0.45), 0.08, 2.0)
	var wing := _wing_at_cursor()
	for key in ExpansionDefs.all_bay_keys():
		if not _grid.bay_claimed(key):
			var wr := _wing_rect(key)
			_outline(wr, OK_COL if key == wing else Color(OK_COL, 0.45), 0.20 if key == wing else 0.08, 3.0)
			draw_string(ThemeDB.fallback_font, wr.position + Vector2(10, 40), "Wing\n$%d" % int(WING_COST), HORIZONTAL_ALIGNMENT_LEFT, -1, 32, OK_COL)
	if wing != "":
		return
	var cur: Vector2i = _grid.out_cell_at(get_global_mouse_position())
	var col := BAD_COL
	if _grid.is_square_blank(BUILDING, cur):
		col = NLStyle.GOLD
	elif _grid.can_claim_square(BUILDING, cur):
		col = OK_COL
	_outline(_grid.out_cell_rect(cur), col, 0.25, 4.0)

func _draw_tank_farm_ghost() -> void:
	var placer := get_node_or_null("../TankFarmPlacer") as TankFarmPlacer
	if placer == null:
		return
	var plan: Dictionary = placer.plan_at(get_global_mouse_position())
	_outline(plan.rect, OK_COL if _tank_farm_problem(plan) == "" else BAD_COL, 0.35, 4.0)

func _draw_farmland_cursor() -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		return
	var cell: Vector2i = fs.cell_at_world(get_global_mouse_position())
	var rect := Rect2(fs.ORIGIN + Vector2(cell) * fs.CELL_PX, Vector2(fs.CELL_PX, fs.CELL_PX))
	var placeable: bool = not fs.has_tile(cell.x, cell.y) and not _ground_taken(rect)
	var col := Color(0.45, 0.85, 0.4, 0.95) if placeable else Color(0.85, 0.35, 0.3, 0.95)
	draw_rect(rect, Color(col.r, col.g, col.b, 0.18))
	draw_rect(rect, col, false, 2.0)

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
