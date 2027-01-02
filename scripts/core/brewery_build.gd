# brewery_build.gd — the BREWERY's interior build controller.
#
# A thin subclass of BuildingInterior: the generic base handles expansion bays
# (render poured slabs, retract core walls, Build-Mode epoxy + drain). This adds
# the brewery-only COLD BOX — its geometry, its doors (a door may face brewery
# interior only, never the outside wall — free-standing 4, one outer wall 3,
# corner 2, always ≥1), and extending its footprint — plus the brewery's
# equipment-placement bounds. Spawned into main.tscn/World by main_scene.gd.
extends "res://scripts/core/building_interior.gd"

const COLD_WALL_T := 6.0
const COLD_DOOR_GAP := 90.0   # wide enough to bring a 64px pallet through

const COLOR_COLD_FLOOR := Color(0.34, 0.48, 0.62, 1)   # "deep cooler blue" walk-in floor (picked 11-06)
const COLOR_COLD_WALL  := Color(0.20, 0.40, 0.50, 1)
const COLOR_COLD_DOOR  := Color(0.25, 0.50, 0.60, 1)
# Door markings — so a cold-box door reads as a DOOR, not a gap in the wall.
const COLOR_DOOR_JAMB   := Color(0.95, 0.78, 0.18, 1)    # safety-yellow frame posts
const COLOR_DOOR_STRIP  := Color(0.62, 0.90, 1.00, 1)    # strip-curtain threshold
const COLOR_DOOR_SLAT   := Color(0.30, 0.62, 0.78, 1)    # curtain slat lines
const COLOR_DOOR_MAT    := Color(0.45, 0.85, 1.00, 0.22) # floor glow either side
const DOOR_JAMB_W := 6.0
const DOOR_MAT_DEPTH := 22.0
const DOOR_APPROACH := 40.0   # px outside a door that must be clear (e.g. of the bar)

# The core interior footprint (brewery + taproom) before any expansion — used to
# decide which cold-box sides face inside (door-legal) vs the outside wall.
const CORE_INTERIOR := Rect2(20, 20, 1980, 1180)

const DOOR_COST := 120.0
const DOOR_MIN := 15.0
const ROOF_MIN := 35.0
const COLDEXT_COST := 700.0
const COLDEXT_MIN := 45.0
const COLD_EXT_STEP := 100.0   # px the cold box grows per $700 extend
const PX_PER_FT := 20.0        # world px per "foot" for the sq-ft readout

# When an extend is blocked by equipment, we highlight (in _draw_extra) the strip that
# must be cleared + each blocking piece, for a few seconds.
var _block_strip: Rect2 = Rect2()
var _block_equip: Array = []      # Array[Rect2]
var _block_until: float = 0.0     # msec; 0 = nothing highlighted

func _process(_dt: float) -> void:
	super._process(_dt)   # controller build cursor
	if _block_until > 0.0 and float(Time.get_ticks_msec()) > _block_until:
		_block_until = 0.0
		_block_strip = Rect2()
		_block_equip = []
		queue_redraw()

## The Construction skill tree's current % bonus for one branch ("SPEED" /
## "EFFICIENCY" / "QUALITY" / "QUANTITY") — 0 if nothing's unlocked yet.
func _construction_pct(branch: String) -> float:
	return SkillTreeDatabase.max_effect("Construction", branch, "percent", SkillTreeProgress.unlocked)

## Square footage of the current cold box (for the extend readout).
func _cold_sqft() -> int:
	var cr: Array = _grid.cold_rect
	return int(round((float(cr[2]) / PX_PER_FT) * (float(cr[3]) / PX_PER_FT)))

func _ready() -> void:
	super._ready()
	# The dynamic cold box (rendered from cold_rect) fully replaces the authored
	# ColdStorage room, so hide its static walls/floor/door — otherwise, once the box
	# is extended, the original walls linger inside it as a "wall within a wall".
	# (keg_storage_manager only reads CSFloor's POSITION, which survives being hidden.)
	var world := get_parent()
	var cs = world.get_node_or_null("ColdStorage") if world else null
	if cs != null:
		for nm in ["CSWTop", "CSWLeft", "CSWRight", "CSWBotL", "CSWBotR", "CSFloor", "CSDoor", "CSDoorLbl"]:
			var node = cs.get_node_or_null(nm)
			if node == null:
				continue
			node.visible = false
			for ch in node.get_children():
				if ch is CollisionShape2D:
					ch.set_deferred("disabled", true)

# ─── Hooks into the generic controller ───────────────────────────────────────
func _build_extra_geo() -> void:
	_build_cold_geo()
	_update_cool_label()

const COOL_UNIT_COST := 1200.0
const COOL_UNIT_MIN := 40.0
var _cool_lbl: Label = null

func _update_cool_label() -> void:
	if _cool_lbl == null or not is_instance_valid(_cool_lbl) or _grid == null:
		return
	var have: int = int(_grid.cold_units)
	var need: int = int(_grid.cold_units_needed())
	if have >= need:
		_cool_lbl.text = "Cooling: %d / %d units  (%d sq ft) — cold" % [have, need, _cold_sqft()]
		_cool_lbl.add_theme_color_override("font_color", Color(0.6, 0.9, 1.0))
	else:
		_cool_lbl.text = "Cooling: %d / %d units — UNDER-COOLED" % [have, need]
		_cool_lbl.add_theme_color_override("font_color", Color(1.0, 0.65, 0.3))

func _add_cooling_unit() -> void:
	if _grid.cold_units >= _grid.COLD_UNITS_MAX:
		_flash("The cold box can't hold more cooling units."); return
	if _grid.cold_units >= _grid.cold_units_needed():
		_flash("The room is already fully cooled — extend it before adding more units."); return
	var eff_pct: float = _construction_pct("EFFICIENCY")
	if not _spend(COOL_UNIT_COST * (1.0 - eff_pct / 100.0), COOL_UNIT_MIN):
		return
	_grid.add_cold_unit()
	var need: int = _grid.cold_units_needed()
	_flash("Cooling unit installed (%d / %d)%s" % [_grid.cold_units, need,
		" — room is cold." if _grid.cold_units >= need else " — still needs more."])

## Equipment can be placed anywhere on the brewery floor + any usable expansion bay.
func _sync_bounds() -> void:
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm == null:
		return
	var bounds: Rect2 = vmm.FLOOR_BOUNDS
	for bay in _bays:
		if _grid.bay_usable(bay.key):
			bounds = bounds.merge((bay.floor as Rect2).grow(-BOUNDS_INSET))
	# Tanks/equipment can only be placed on EPOXY floor — only those squares extend
	# the placement area (concrete-floored rooms stay walkable but not buildable).
	for cell in _grid.claimed_squares(_building):
		if _grid.square_floor(_building, cell) == "epoxy":
			var r: Rect2 = _grid.interior_cell_rect(_building, cell)
			bounds = bounds.merge(r.grow(-BOUNDS_INSET))
	vmm.brewery_bounds_override = bounds

func _add_extra_tools(vb: VBoxContainer) -> void:
	_add_gear_tool(vb)
	_add_tool_btn(vb, "Cold Door  ($%d)" % int(DOOR_COST), "door")
	_add_tool_btn(vb, "Reinforce Roof  ($%d)" % int(_grid.ROOF_RETROFIT_COST), "roof")
	# Extend the cold box in whichever direction the player wants — longer (N/S) or
	# wider (E/W). Each press buys one COLD_EXT_STEP-deep strip for $700; the strip's
	# area (sq ft) depends on the side's length, so the player shapes the room.
	var lbl := Label.new()
	lbl.text = "Extend Cold Box ($%d each):" % int(COLDEXT_COST)
	lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(lbl)
	for pair in [[[3, "◀ Wider"], [1, "Wider ▶"]], [[0, "▲ Longer"], [2, "Longer ▼"]]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		vb.add_child(row)
		for spec in pair:
			var dir: int = spec[0]
			var b := Button.new()
			b.text = spec[1]
			b.add_theme_font_size_override("font_size", 11)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.pressed.connect(func(): _extend_cold(dir))
			row.add_child(b)
	# Cooling: one ceiling unit per SiteGrid.COLD_SQFT_PER_UNIT of cold-box floor.
	_cool_lbl = Label.new()
	_cool_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(_cool_lbl)
	var ub := Button.new()
	ub.text = "Add Cooling Unit  ($%d)" % int(COOL_UNIT_COST)
	ub.tooltip_text = "Hang another ceiling evaporator. Each one cools %d sq ft of cold box." % int(_grid.COLD_SQFT_PER_UNIT)
	ub.add_theme_font_size_override("font_size", 11)
	ub.pressed.connect(_add_cooling_unit)
	vb.add_child(ub)
	_update_cool_label()

func _tool_info(tool_id: String) -> String:
	if tool_id == "door":
		return "Door: click a cold-box wall that faces the brewery."
	if tool_id == "roof":
		return "Reinforce Roof: click a square so tanks of %d BBL and up can stand there." % TankFarm.OUTDOOR_ROOF_MIN_BBL
	if tool_id == "gear":
		return "Click the floor to put it down (R / X turns it). Click gear to pick it up, money back."
	return super._tool_info(tool_id)

func _apply_extra(pos: Vector2) -> void:
	if _tool == "door":
		_do_door(pos)
	elif _tool == "roof":
		_do_roof(pos)
	elif _tool == "gear":
		_do_gear(pos)

# ─── Gear (CellarGear) ───────────────────────────────────────────────────────
var _gear_pick: OptionButton
var _gear_flip: bool = false

func _add_gear_tool(vb: VBoxContainer) -> void:
	_add_tool_btn(vb, "Place Gear", "gear")
	_gear_pick = OptionButton.new()
	_gear_pick.add_theme_font_size_override("font_size", 11)
	for id: String in CellarGear.ITEMS:
		_gear_pick.add_item("%s  $%d" % [CellarGear.ITEMS[id]["name"], int(CellarGear.price(id))])
	_gear_pick.select(0)
	_gear_pick.item_selected.connect(func(_i: int): _select_tool("gear"))
	vb.add_child(_gear_pick)

func _gear_id() -> String:
	return CellarGear.ITEMS.keys()[_gear_pick.selected]

func _input(event: InputEvent) -> void:
	if _editing and _tool == "gear" and not _pad_in_palette \
			and ((event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X)):
		_gear_flip = not _gear_flip
		queue_redraw()
		get_viewport().set_input_as_handled()
		return
	super._input(event)

## Why the picked gear can't go down at `pos` ("" = it can).
func _gear_block(pos: Vector2) -> String:
	var foot := CellarGear.foot_at(_gear_id(), pos, _gear_flip)
	var cr: Array = _grid.cold_rect
	if Rect2(cr[0], cr[1], cr[2], cr[3]).grow(COLD_WALL_T).intersects(foot):
		return "Not in the cold box"
	for p: Vector2 in [foot.position, foot.end, Vector2(foot.end.x, foot.position.y), Vector2(foot.position.x, foot.end.y)]:
		if not _cell_in_room(_grid.ifloor_cell_at(_building, p)) and _grid.expansion_square_at(_building, p) == null:
			return "Gear goes on the brewery floor"
	return CellarGear.blocked(get_tree(), _gear_id(), pos, _gear_flip)

func _do_gear(pos: Vector2) -> void:
	var em = get_node_or_null("/root/EconomyManager")
	var there := CellarGear.at(get_tree(), pos)
	if there != null and there.busy_reason() != "":
		_flash(there.busy_reason())
		return
	if there != null:                       # pick it up: it's in hand for the next click
		_gear_pick.select(CellarGear.ITEMS.keys().find(there.item))
		_gear_flip = there.flipped
		there.take_away()
		if em:
			em.refund(CellarGear.price(there.item))
		_flash("Picked up: %s. Click to put it down somewhere else." % CellarGear.ITEMS[there.item]["name"])
		queue_redraw()
		return
	var id := _gear_id()
	pos = CellarGear.settle(get_tree(), id, pos)
	var why := _gear_block(pos)
	if why != "":
		_flash("%s." % why); return
	if em:
		if not em.can_afford(CellarGear.price(id)):
			_flash("Can't afford $%d." % int(CellarGear.price(id))); return
		em.spend_money(CellarGear.price(id))
	CellarGear.put(get_tree(), id, pos, _gear_flip)
	_flash("%s put out. Click it again to pick it up." % CellarGear.ITEMS[id]["name"])
	queue_redraw()

func _draw_gear() -> void:
	var pos: Vector2 = _pad_pos if _pad_active else get_global_mouse_position()
	var there := CellarGear.at(get_tree(), pos)
	if there != null:
		var tr := CellarGear.foot_at(there.item, there.global_position, there.flipped).grow(4.0)
		draw_rect(tr, NLStyle.GOLD, false, 2.5)
		_draw_cursor_label(tr, "Pick up", NLStyle.GOLD)
		return
	var id := _gear_id()
	pos = CellarGear.settle(get_tree(), id, pos)
	var why := _gear_block(pos)
	var foot := CellarGear.foot_at(id, pos, _gear_flip)
	var col := Color(0.35, 0.9, 0.5) if why == "" else Color(0.95, 0.35, 0.3)
	draw_rect(foot, Color(col, 0.2), true)
	draw_rect(foot, col, false, 2.0)
	draw_texture_rect(CellarGear.texture_of(id), CellarGear.art_rect(id, pos, _gear_flip), false, Color(1, 1, 1, 0.85) if why == "" else Color(1, 0.6, 0.6, 0.7))
	if why != "":
		_draw_cursor_label(foot, why, col)

func _do_roof(pos: Vector2) -> void:
	var sq = _grid.square_at_interior(_building, pos)
	if sq == null:
		_flash("Click a square inside the brewery."); return
	if _grid.is_tank_roof(_building, sq):
		_flash("The roof over that square is already reinforced."); return
	if not _spend(_grid.ROOF_RETROFIT_COST, ROOF_MIN):
		return
	_grid.retrofit_tank_roof(_building, sq)
	_flash("Roof reinforced. A big tank can go on top of it, and the floor underneath stays free.")

## Reinforced squares in blue, the one under the cursor outlined.
func _draw_roof_squares() -> void:
	for cell in _grid.building_squares(_building):
		if _grid.is_tank_roof(_building, cell):
			draw_rect(_grid.interior_cell_rect(_building, cell).grow(-3.0), Color(0.45, 0.75, 0.95, 0.25))
	var sq = _grid.square_at_interior(_building, _pad_pos if _pad_active else get_global_mouse_position())
	if sq != null:
		var ok: bool = not _grid.is_tank_roof(_building, sq)
		draw_rect(_grid.interior_cell_rect(_building, sq), Color(0.35, 0.9, 0.5) if ok else Color(0.95, 0.35, 0.3), false, 2.5)

func _draw_extra() -> void:
	_draw_block_highlight()
	if _tool == "roof":
		_draw_roof_squares()
	elif _tool == "gear":
		_draw_gear()
	if _tool != "door":
		return
	var cr: Array = _grid.cold_rect
	var rect := Rect2(cr[0], cr[1], cr[2], cr[3])
	draw_rect(rect.grow(2), Color(0.4, 0.7, 0.85, 0.5), false, 2.0)
	for side in range(4):
		var ok: bool = _side_allows_door(side)
		var mid := _side_midpoint(rect, side)
		if ok:
			var dc := _door_center(rect, side)
			mid = Vector2(dc, mid.y) if (side == 0 or side == 2) else Vector2(mid.x, dc)
		draw_circle(mid, 7.0, Color(0.4, 0.85, 0.5, 0.9) if ok else Color(0.85, 0.35, 0.3, 0.9))

## After a blocked extend: outline the strip that must be clear (amber) and flag every
## piece of equipment sitting in it (red), with a caption.
func _draw_block_highlight() -> void:
	if _block_until <= 0.0:
		return
	draw_rect(_block_strip, Color(0.95, 0.55, 0.15, 0.16), true)
	draw_rect(_block_strip, Color(1.0, 0.65, 0.2, 0.95), false, 3.0)
	for r in _block_equip:
		var er: Rect2 = (r as Rect2).grow(4.0)
		draw_rect(er, Color(1.0, 0.3, 0.25, 0.28), true)
		draw_rect(er, Color(1.0, 0.4, 0.3, 1.0), false, 3.0)
	var msg := "Clear this area to expand the cold box"
	var ts: Vector2 = ThemeDB.fallback_font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
	var c := _block_strip.get_center()
	var origin := Vector2(c.x - ts.x * 0.5, _block_strip.position.y - 10.0)
	draw_rect(Rect2(origin - Vector2(8, ts.y - 2.0), ts + Vector2(16, 10)), Color(0.05, 0.05, 0.06, 0.9), true)
	draw_string(ThemeDB.fallback_font, origin, msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.78, 0.42))

# ─── Cold-box geometry ───────────────────────────────────────────────────────
func _build_cold_geo() -> void:
	var cr: Array = _grid.cold_rect
	var rect := Rect2(cr[0], cr[1], cr[2], cr[3])
	# Floor goes on the BELOW-equipment layer so the cold box never paints over the
	# sink / tap / tanks that sit inside or under it (walls still draw above).
	_add_cold_floor(rect)
	_cold_doors = {}
	for side in range(4):
		var has_door: bool = _grid.has_cold_door_side(side) and _side_allows_door(side)
		_build_cold_side(rect, side, has_door)
	_build_cold_art(rect)

## Doors placed on this rebuild: side -> centre along that side (fed to ColdRoomArt).
var _cold_doors: Dictionary = {}
const ColdRoomArt := preload("res://scripts/core/cold_room_art.gd")

## Look "A" (stainless walk-in): panel walls + strip doors below people, frosted roof
## + ceiling cooling units above them. Rebuilt with everything else, so it always
## matches the live cold_rect / doors / unit count.
func _build_cold_art(rect: Rect2) -> void:
	for lay in ["walls", "roof"]:
		var art = ColdRoomArt.new()
		art.name = "ColdRoom_" + lay
		art.layer = lay
		art.room = rect
		art.doors = _cold_doors.duplicate()
		art.door_gap = COLD_DOOR_GAP
		art.units = int(_grid.cold_units)
		art.units_needed = int(_grid.cold_units_needed())
		if lay == "roof":
			art.z_index = 90          # _geo is z 5 → 95: above people/tanks, below the mode tint
		_geo.add_child(art)

## Collision-only cold wall — the look is drawn by ColdRoomArt.
func _add_cold_wall(r: Rect2) -> void:
	var body := StaticBody2D.new()
	body.position = r.position + r.size * 0.5
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = r.size
	cs.shape = shape
	body.add_child(cs)
	_geo.add_child(body)

## Sealed blue-grey concrete with saw-cut joints (picked 11-07 to match the detail
## of the taproom wood floor). Same scale as the wood: 512 px tile = 256 world px,
## world-aligned so it stays seamless when the cold box is extended. Falls back to
## the flat colour if the texture is missing.
const COLD_FLOOR_TEX := "res://assets/cold/floor/cooler_sealed_concrete.png"

func _add_cold_floor(rect: Rect2) -> void:
	if not ResourceLoader.exists(COLD_FLOOR_TEX):
		_add_floor_rect(rect, COLOR_COLD_FLOOR)
		return
	var poly := Polygon2D.new()
	poly.name = "ColdFloor"
	poly.polygon = PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
			rect.end, Vector2(rect.position.x, rect.end.y)])
	poly.texture = load(COLD_FLOOR_TEX)
	poly.texture_scale = Vector2(2.0, 2.0)
	poly.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	poly.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	(_floor_layer if _floor_layer else _geo).add_child(poly)

func _build_cold_side(rect: Rect2, side: int, door: bool) -> void:
	var horizontal: bool = (side == 0 or side == 2)
	var wall_rect: Rect2
	match side:
		0: wall_rect = Rect2(rect.position.x, rect.position.y - COLD_WALL_T, rect.size.x, COLD_WALL_T)
		2: wall_rect = Rect2(rect.position.x, rect.end.y, rect.size.x, COLD_WALL_T)
		3: wall_rect = Rect2(rect.position.x - COLD_WALL_T, rect.position.y, COLD_WALL_T, rect.size.y)
		1: wall_rect = Rect2(rect.end.x, rect.position.y, COLD_WALL_T, rect.size.y)
	if not door:
		_add_cold_wall(wall_rect)
		return
	var half := COLD_DOOR_GAP * 0.5
	var c := _door_center(rect, side)
	_cold_doors[side] = c
	var gap_rect: Rect2
	if horizontal:
		var w1 := (c - half) - wall_rect.position.x
		var w2 := wall_rect.end.x - (c + half)
		if w1 > 2: _add_cold_wall(Rect2(wall_rect.position.x, wall_rect.position.y, w1, wall_rect.size.y))
		if w2 > 2: _add_cold_wall(Rect2(c + half, wall_rect.position.y, w2, wall_rect.size.y))
		gap_rect = Rect2(c - half, wall_rect.position.y, COLD_DOOR_GAP, wall_rect.size.y)
	else:
		var h1 := (c - half) - wall_rect.position.y
		var h2 := wall_rect.end.y - (c + half)
		if h1 > 2: _add_cold_wall(Rect2(wall_rect.position.x, wall_rect.position.y, wall_rect.size.x, h1))
		if h2 > 2: _add_cold_wall(Rect2(wall_rect.position.x, c + half, wall_rect.size.x, h2))
		gap_rect = Rect2(wall_rect.position.x, c - half, wall_rect.size.x, COLD_DOOR_GAP)
	_mark_cold_door(gap_rect, side)

## Where along a side the door sits (x for N/S walls, y for E/W). Centred on the wall
## unless something (the bar counter) blocks the walk-up — then it slides to the
## nearest clear spot, e.g. the east door lands in the staff corridor behind the bar.
func _door_center(rect: Rect2, side: int) -> float:
	var horizontal: bool = (side == 0 or side == 2)
	var half := COLD_DOOR_GAP * 0.5
	var lo: float = (rect.position.x if horizontal else rect.position.y) + half
	var hi: float = (rect.end.x if horizontal else rect.end.y) - half
	var mid: float = (lo + hi) * 0.5
	if hi <= lo:
		return mid
	var blockers := _door_blockers()
	if blockers.is_empty():
		return mid
	var best: float = mid
	var best_d: float = INF
	var c: float = lo
	while c <= hi + 0.01:
		var approach := _door_approach(rect, side, c, DOOR_APPROACH)
		var clear := true
		for b in blockers:
			if approach.intersects(b):
				clear = false
				break
		if clear and absf(c - mid) < best_d:
			best_d = absf(c - mid)
			best = c
		c += 5.0
	return best

## The floor strip just outside a door centred at `c` on `side`, `depth` px deep.
func _door_approach(rect: Rect2, side: int, c: float, depth: float) -> Rect2:
	var half := COLD_DOOR_GAP * 0.5
	var t := COLD_WALL_T
	match side:
		0: return Rect2(c - half, rect.position.y - t - depth, COLD_DOOR_GAP, depth)
		2: return Rect2(c - half, rect.end.y + t, COLD_DOOR_GAP, depth)
		3: return Rect2(rect.position.x - t - depth, c - half, depth, COLD_DOOR_GAP)
		_: return Rect2(rect.end.x + t, c - half, depth, COLD_DOOR_GAP)

## Solid things a door must not open straight into (world rects).
func _door_blockers() -> Array:
	var out: Array = []
	var world := get_parent()
	if world == null:
		return out
	var bar = world.get_node_or_null("Taproom/BarCounter")
	if bar != null:
		var vis = bar.get_node_or_null("Visual")
		if vis is ColorRect:
			# The bar plus everything south of it (the customer side) — a cold door
			# next to the bar must open BEHIND it, into the staff corridor.
			# Worked in the bar's own (room) frame — World/Taproom is turned (TaproomView):
			# the counter plus the seating in front of it (room y up to 600), as a world box.
			var cr := vis as ColorRect
			var reach: float = maxf(cr.size.y, 600.0 - (bar as Node2D).position.y - cr.position.y)
			out.append(cr.get_global_transform() * Rect2(Vector2.ZERO, Vector2(cr.size.x, reach)))
	return out

## Dress a door opening: yellow jambs, a bright strip-curtain threshold, a floor glow
## on both sides and a "COLD STORAGE" sign pointing in.
func _mark_cold_door(gap: Rect2, side: int) -> void:
	# Floor glow inside + outside (below-player layer).
	var inside: Rect2
	var outside: Rect2
	match side:
		0:
			outside = Rect2(gap.position.x, gap.position.y - DOOR_MAT_DEPTH, gap.size.x, DOOR_MAT_DEPTH)
			inside = Rect2(gap.position.x, gap.end.y, gap.size.x, DOOR_MAT_DEPTH)
		2:
			inside = Rect2(gap.position.x, gap.position.y - DOOR_MAT_DEPTH, gap.size.x, DOOR_MAT_DEPTH)
			outside = Rect2(gap.position.x, gap.end.y, gap.size.x, DOOR_MAT_DEPTH)
		3:
			outside = Rect2(gap.position.x - DOOR_MAT_DEPTH, gap.position.y, DOOR_MAT_DEPTH, gap.size.y)
			inside = Rect2(gap.end.x, gap.position.y, DOOR_MAT_DEPTH, gap.size.y)
		_:
			inside = Rect2(gap.position.x - DOOR_MAT_DEPTH, gap.position.y, DOOR_MAT_DEPTH, gap.size.y)
			outside = Rect2(gap.end.x, gap.position.y, DOOR_MAT_DEPTH, gap.size.y)
	_add_floor_rect(inside, COLOR_DOOR_MAT)
	_add_floor_rect(outside, COLOR_DOOR_MAT)
	# Frame + PVC strip curtain are drawn by ColdRoomArt (look A).
	if side == 2:   # south door: the sign sits below the wall's front face
		outside = Rect2(outside.position + Vector2(0, ColdRoomArt.F), outside.size)
	# Sign on the outside face, arrow pointing into the cold box.
	# East door opens behind the bar — no sign there; that spot holds the
	# taproom open/closed sign (World/Taproom/BarSign).
	if side == 1:
		return
	var arrow: String = ["▼", "◀", "▲", "▶"][side]
	var sign_pos: Vector2
	match side:
		0: sign_pos = Vector2(gap.get_center().x, outside.position.y - 10.0)
		2: sign_pos = Vector2(gap.get_center().x, outside.end.y + 10.0)
		# E/W: above the opening, beside the wall (keeps clear of the tap labels).
		3: sign_pos = Vector2(gap.position.x - 58.0, gap.position.y - 14.0)
		_: sign_pos = Vector2(gap.end.x + 58.0, gap.position.y - 14.0)
	_add_door_sign(arrow + " COLD STORAGE", sign_pos)

func _add_door_sign(text: String, center: Vector2) -> void:
	var lb := Label.new()
	lb.text = text
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 11)
	lb.add_theme_color_override("font_color", Color(0.78, 0.96, 1.0))
	lb.add_theme_color_override("font_outline_color", Color(0.02, 0.07, 0.12))
	lb.add_theme_constant_override("outline_size", 4)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.size = Vector2(110, 18)
	lb.position = center - lb.size * 0.5
	_geo.add_child(lb)

# ─── Cold-box door legality + editing ────────────────────────────────────────
func _building_contains(pt: Vector2) -> bool:
	if CORE_INTERIOR.has_point(pt):
		return true
	for bay in _bays:
		if _grid.bay_claimed(bay.key) and (bay.floor as Rect2).has_point(pt):
			return true
	return false

func _side_allows_door(side: int) -> bool:
	var cr: Array = _grid.cold_rect
	var rect := Rect2(cr[0], cr[1], cr[2], cr[3])
	var out := 14.0
	var sample: Vector2
	match side:
		0: sample = Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y - out)
		1: sample = Vector2(rect.end.x + out, rect.position.y + rect.size.y * 0.5)
		2: sample = Vector2(rect.position.x + rect.size.x * 0.5, rect.end.y + out)
		3: sample = Vector2(rect.position.x - out, rect.position.y + rect.size.y * 0.5)
	return _building_contains(sample)

func _allowed_door_sides() -> Array:
	var out: Array = []
	for s in range(4):
		if _side_allows_door(s):
			out.append(s)
	return out

func _do_door(pos: Vector2) -> void:
	var cr: Array = _grid.cold_rect
	var rect := Rect2(cr[0], cr[1], cr[2], cr[3])
	var side := _nearest_cold_side(rect, pos)
	if side < 0:
		_flash("Click near a cold-box wall."); return
	if not _side_allows_door(side):
		_flash("That wall faces the outside — no door allowed there."); return
	var turning_on: bool = not _grid.has_cold_door_side(side)
	if turning_on and not _spend(DOOR_COST, DOOR_MIN):
		return
	var ok: bool = _grid.set_cold_door_side(side, turning_on, true)
	if not ok:
		if not turning_on:
			_flash("A cold box must keep at least one door.")
		return
	_flash("Cold-box door " + ("added." if turning_on else "removed."))

## Nearest cold side to a click, if within ~40px of the rect edge (-1 otherwise).
func _nearest_cold_side(rect: Rect2, pos: Vector2) -> int:
	if not rect.grow(40.0).has_point(pos):
		return -1
	var d := [
		absf(pos.y - rect.position.y),   # N
		absf(pos.x - rect.end.x),        # E
		absf(pos.y - rect.end.y),        # S
		absf(pos.x - rect.position.x),   # W
	]
	var best := 0
	for i in range(1, 4):
		if d[i] < d[best]:
			best = i
	return best

## Grow the cold box one strip in a chosen side (0=N,1=E,2=S,3=W) for $700, as long
## as it stays inside the brewery. The strip's area depends on the side's length, so
## the player shapes the room — longer (N/S) or wider (E/W).
func _extend_cold(dir: int) -> void:
	var cr: Array = _grid.cold_rect
	var rect := Rect2(cr[0], cr[1], cr[2], cr[3])
	# Packaging Cold-Storage Rooms (Construction blueprint): a bigger strip per extend.
	var step: float = COLD_EXT_STEP
	if SkillTreeProgress.is_unlocked("Construction_blueprints_packaging_cold_storage_rooms"):
		step = COLD_EXT_STEP * 1.5
	var grown := rect
	match dir:
		0: grown = Rect2(rect.position.x, rect.position.y - step, rect.size.x, rect.size.y + step)
		2: grown = Rect2(rect.position.x, rect.position.y, rect.size.x, rect.size.y + step)
		3: grown = Rect2(rect.position.x - step, rect.position.y, rect.size.x + step, rect.size.y)
		1: grown = Rect2(rect.position.x, rect.position.y, rect.size.x + step, rect.size.y)
	# Keep it inside the brewery room. A side may sit flush on the building wall (the
	# north edge does by default) — its cold wall then just backs onto the outer wall.
	if not CORE_INTERIOR.encloses(grown):
		_flash("Can't extend that way — the cold box would run past the brewery wall."); return
	# The cold box is its OWN room: it can't swallow brewhouse equipment. Only the
	# newly-added strip is checked (so a legacy overlap doesn't lock every direction).
	var strip: Rect2 = _extend_strip(rect, dir, step)
	var blockers: Array = _blocking_equipment(strip)
	if not blockers.is_empty():
		# Show the player exactly what to move + the area that must be clear.
		_block_strip = strip
		_block_equip = blockers
		_block_until = float(Time.get_ticks_msec()) + 5000.0
		queue_redraw()
		_flash("Need this area clear to expand — move the highlighted equipment out of the way.")
		return
	var eff_pct: float = _construction_pct("EFFICIENCY")
	var speed_pct: float = _construction_pct("SPEED")
	var quality_pct: float = _construction_pct("QUALITY")
	var free_extend: bool = quality_pct > 0.0 and randf() * 100.0 < quality_pct
	var cost: float = 0.0 if free_extend else COLDEXT_COST * (1.0 - eff_pct / 100.0)
	var minutes: float = maxf(10.0, COLDEXT_MIN * (1.0 - speed_pct / 100.0))
	if not _spend(cost, minutes):
		return
	_block_strip = Rect2(); _block_equip = []; _block_until = 0.0   # cleared
	var added: int = int(round((step / PX_PER_FT) *
		((grown.size.x if (dir == 0 or dir == 2) else grown.size.y) / PX_PER_FT)))
	_grid.cold_rect = [grown.position.x, grown.position.y, grown.size.x, grown.size.y]
	_grid.prune_cold_doors(_allowed_door_sides())   # drop any now-exterior doors
	_grid.changed.emit()
	var msg := "Cold box +%d sq ft (now %d sq ft). Add doors on brewery-facing walls." % [
		added, _cold_sqft()]
	if free_extend:
		msg += "  Free extend!"
	if not _grid.cold_is_cooled():
		msg += "  Needs %d cooling unit%s (has %d) — add one, or kegs in here will warm." % [
			_grid.cold_units_needed(), "" if _grid.cold_units_needed() == 1 else "s", _grid.cold_units]
	_flash(msg)

# ─── "Own room" rule: the cold box can't be grown over brewhouse equipment ──────
## The just-added strip on `side` of `rect` (dir 0=N,1=E,2=S,3=W), `step` px deep.
func _extend_strip(rect: Rect2, dir: int, step: float = COLD_EXT_STEP) -> Rect2:
	match dir:
		0: return Rect2(rect.position.x, rect.position.y - step, rect.size.x, step)
		2: return Rect2(rect.position.x, rect.end.y, rect.size.x, step)
		3: return Rect2(rect.position.x - step, rect.position.y, step, rect.size.y)
		_: return Rect2(rect.end.x, rect.position.y, step, rect.size.y)

## Every placed piece of brewhouse equipment (tanks, brewhouse vessels, sink, fixtures).
func _equipment_nodes() -> Array:
	var out: Array = []
	# "vessels" = the brewhouse vessels (mash/lauter/boil/whirl/holding), whether the
	# brewhouse is the hand-placed one or built dynamically by BrewhouseBuilder.
	for g in ["fermentor_tanks", "bright_tanks", "swing_panels", "movable_fixtures", "packaging_lines", "vessels", CellarGear.SOLID_GROUP]:
		out.append_array(get_tree().get_nodes_in_group(g))
	var scene := get_tree().current_scene
	if scene:
		for nm in ["GrainScale", "PartsSink"]:
			var v = scene.find_child(nm, true, false)
			if v != null:
				out.append(v)
		# Taproom fixtures: the cold box can't be extended over the bar, the taps,
		# glass storage or the seating.
		var tap = scene.get_node_or_null("World/Taproom")
		if tap:
			for ch in tap.get_children():
				var n := String(ch.name)
				if n == "BarCounter" or n == "GlassStorage" or n.begins_with("TapHandle") \
						or n.begins_with("Table") or n.begins_with("Stool"):
					out.append(ch)
	return out.filter(func(n): return not RoofTank.is_hung(n))      # roof tanks take no floor

## World rect of an equipment node (from its Visual/first ColorRect child), or a
## small box at its origin as a fallback.
func _equip_rect(node) -> Rect2:
	if node is Control:   # e.g. taproom stools (plain ColorRects)
		if node is Label:
			return Rect2()
		return (node as Control).get_global_transform() * Rect2(Vector2.ZERO, (node as Control).size)   # rotation-aware (turned taproom)
	if not (node is Node2D):
		return Rect2()
	if node.has_method("reserved_rect"):   # packaging line: machine + pallet pads
		var rr: Rect2 = node.reserved_rect()
		return Rect2((node as Node2D).global_position + rr.position, rr.size)
	var vis = node.get_node_or_null("Visual")
	if vis == null:
		for c in node.get_children():
			if c is ColorRect:
				vis = c
				break
	if vis is ColorRect:
		return (node as Node2D).get_global_transform() * Rect2(-vis.size * 0.5, vis.size)   # rotation-aware
	return Rect2((node as Node2D).global_position - Vector2(24, 24), Vector2(48, 48))

## Rects of every NON-cold-box-allowed equipment piece overlapping `rect` (empty = clear).
func _blocking_equipment(rect: Rect2) -> Array:
	var out: Array = []
	for node in _equipment_nodes():
		if node == null or not is_instance_valid(node):
			continue
		if _is_cold_box_item(node):
			continue
		var r: Rect2 = _equip_rect(node)
		if rect.intersects(r):
			out.append(r)
	return out

## Equipment may sit in the cold box only if it OPTS IN — via the "cold_box_ok" group
## or a truthy `cold_box_allowed` property. Nothing opts in yet, so the room stays
## equipment-free until a piece is tagged.
func _is_cold_box_item(node) -> bool:
	if node == null:
		return false
	if node.is_in_group("cold_box_ok"):
		return true
	var v = node.get("cold_box_allowed")
	return v != null and bool(v)

func _side_midpoint(rect: Rect2, side: int) -> Vector2:
	match side:
		0: return Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y)
		1: return Vector2(rect.end.x, rect.position.y + rect.size.y * 0.5)
		2: return Vector2(rect.position.x + rect.size.x * 0.5, rect.end.y)
		_: return Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5)
