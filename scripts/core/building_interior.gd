# building_interior.gd — the GENERIC interior build controller.
#
# Drop one under World in any expandable building's interior scene. It figures out
# which building it's in (_Defs.building_for_scene), renders the interior
# geometry for every poured expansion bay, and retracts the core wall behind each.
#
# Two finishes (from the registry):
#   • "slab"     (sour warehouse) — usable the moment it's poured; the floor + walls
#     just appear, no build-mode UI.
#   • "interior" (brewery)        — pours as a raw slab; a Build Mode adds Lay-Epoxy
#     and Add-Drain tools to finish it (rule #5).
#
# EXTENSION HOOKS (override in a subclass, e.g. brewery_build.gd for the cold box):
#   _build_extra_geo()   extra geometry each rebuild
#   _sync_bounds()       update equipment-placement bounds
#   _add_extra_tools(vb) extra Build-Mode buttons
#   _tool_info(id)       help text for a tool
#   _apply_extra(pos)    handle a click for a non-default tool
#   _draw_extra()        extra overlay drawing
#
# Subclasses extend this BY PATH (extends "res://scripts/core/building_interior.gd")
# and scenes reference it via its script path, so it needs no global class_name.
extends Node2D

# Reference ExpansionDefs via a preload constant, NOT its global class_name — a
# class_name used as a type fails to resolve when THIS script is a base class.
const _Defs = preload("res://scripts/data/expansion_defs.gd")

const _BlankFlash := preload("res://scripts/core/blank_square_flash.gd")
const _RoomFinishMenu := preload("res://scripts/ui/room_finish_menu.gd")

const WALL_T := 8.0
const BOUNDS_INSET := 20.0

const COLOR_WALL  := Color(0.35, 0.28, 0.22, 1)
const COLOR_SLAB  := Color(0.30, 0.28, 0.24, 1)    # raw concrete (interior finish)
const COLOR_EPOXY := Color(0.20, 0.34, 0.34, 1)    # fallback epoxy tint (no brand color)
const COLOR_FLOOR := Color(0.24, 0.20, 0.26, 1)    # finished floor (slab finish)
const COLOR_DRAIN := Color(0.10, 0.11, 0.12, 1)

# Per-cell floor build (brewery): laying epoxy over raw floor + adding drains.
const DRAIN_W := 11.0                              # channel width (≈ the loaded trench)
const BCELL_HALF := 50.0                           # half a 100px interior cell
const FLOOR_EPOXY_COST := 120.0
const FLOOR_EPOXY_MIN := 10.0
const FLOOR_EPOXY_PANELS := 2
const FLOOR_DRAIN_COST := 150.0
const FLOOR_DRAIN_MIN := 15.0

const EPOXY_PANELS := 6
const EPOXY_COST := 200.0
const EPOXY_MIN := 30.0
const DRAIN_COST := 150.0
const DRAIN_MIN := 20.0

var _building: String = ""
var _finish: String = "interior"
var _bays: Array = []

var _grid
var _gm                     # GameManager (for the brand color the epoxy floor uses)
var _geo: Node2D
var _floor_layer: Node2D   # expansion floors, drawn below the player
var _hover_cell: Vector2i = Vector2i(-9999, -9999)   # floor cell under the cursor
var _hover_sq = null                  # expansion square under the cursor (Vector2i), or null
var _editing: bool = false
var _tool: String = "epoxy"
var _hover: Rect2 = Rect2()
var _hud: CanvasLayer
var _palette: PanelContainer
var _toggle_btn: Button
var _info: Label
var _epoxy_color: Color = COLOR_EPOXY          # color new epoxy squares get
var _epoxy_color_btn: ColorSwatchButton

# Controller build mode (see _pad_begin)
const PAD_CURSOR_SPEED := 650.0      # px/s, left stick at full tilt
const PAD_REPEAT_DELAY := 0.30       # D-pad hold before it repeats
const PAD_REPEAT_RATE := 0.09
const PAD_REACH := 1400.0            # cursor stays within this of the player
var _pad_active: bool = false        # last input was a controller
var _pad_pos: Vector2 = Vector2.ZERO # world-space build cursor
var _pad_in_palette: bool = false    # Y: the highlight is in the palette menu
var _pad_dir_held: Vector2i = Vector2i.ZERO
var _pad_repeat_t: float = 0.0
var _pad_paint_cell: Vector2i = Vector2i(-9999, -9999)
var _pad_hint: Label
var _tool_btns: Dictionary = {}      # tool id → its toggle Button
var _tool_order: Array = []          # LB/RB cycle order

func _ready() -> void:
	z_index = 250
	var scene := get_tree().current_scene
	if scene == null:
		return
	_building = _Defs.building_for_scene(scene.scene_file_path)
	if _building == "":
		return   # not an expandable building's scene
	_finish = _Defs.finish_of(_building)
	_build_bays()
	_grid = get_node_or_null("/root/SiteGrid")
	_gm = get_node_or_null("/root/GameManager")
	# Repaint the epoxy floor live whenever the brand color changes (e.g. while
	# the player is dragging the picker on the "Name Your Brewery" screen or in
	# the Livery Editor) instead of waiting for a full grid rebuild.
	if _gm and _gm.has_signal("brand_color_changed") \
			and not _gm.brand_color_changed.is_connected(_on_brand_color_changed):
		_gm.brand_color_changed.connect(_on_brand_color_changed)
	# The interior floor model now renders the drain network + epoxy tint, so hide
	# the authored trench visual (brewery) — it'd otherwise double up.
	if _building == "brewery":
		var world0 := get_parent()
		for n in ["Brewery/TrenchDrain", "Brewery/TrenchLbl"]:
			var node = world0.get_node_or_null(n)
			if node:
				node.visible = false
	var world := get_parent()
	_geo = world.get_node_or_null("BuildingInteriorGeo")
	if _geo == null:
		_geo = Node2D.new()
		_geo.name = "BuildingInteriorGeo"
		_geo.z_index = 5
		_add_to_world(world, _geo)
	# Expansion FLOORS draw below the player (z -1) so the player + tanks are never
	# hidden under new floor tiles; walls/cold-box stay in _geo above them.
	_floor_layer = world.get_node_or_null("BuildingInteriorFloors")
	if _floor_layer == null:
		_floor_layer = Node2D.new()
		_floor_layer.name = "BuildingInteriorFloors"
		_floor_layer.z_index = -1
		_add_to_world(world, _floor_layer)
	if _finish == "interior":
		_build_hud()   # finishing tools only where a finish is required
		# No floor work while the taproom is open — hide Build Mode and close it.
		if _gm and _gm.has_signal("taproom_mode_changed"):
			_gm.taproom_mode_changed.connect(_on_taproom_mode_changed)
		_on_taproom_mode_changed(_taproom_is_open())
	if _grid and _grid.has_signal("changed"):
		_grid.changed.connect(_rebuild_all)
		# New squares flash, under the player, until their walls + floor are picked.
		var flash := _BlankFlash.new()
		flash.building = _building
		flash.cell_rect = func(c: Vector2i) -> Rect2: return _grid.interior_cell_rect(_building, c)
		flash.z_as_relative = false
		add_child(flash)
	call_deferred("_rebuild_all")

## World may still be setting up its children when we're one of them (the sour
## warehouse puts this node first): then add after it's done. _rebuild_all is
## deferred too and queued after, so the layers exist before anything draws.
func _add_to_world(world: Node, n: Node) -> void:
	if world.is_node_ready():
		world.add_child(n)
	else:
		world.add_child.call_deferred(n)

func _build_bays() -> void:
	_bays.clear()
	for bay_id in _Defs.bays_of(_building):
		var d: Dictionary = _Defs.bay_def(_building, bay_id)
		_bays.append({
			"id": bay_id,
			"key": _Defs.make_key(_building, bay_id),
			"label": d.get("label", bay_id),
			"floor": d.get("interior_floor", Rect2()),
			"grow": d.get("side", ""),
			"core_wall": d.get("core_wall", ""),
		})

# ─── Geometry ─────────────────────────────────────────────────────────────────
func _rebuild_all() -> void:
	if _grid == null:
		return
	for c in _geo.get_children():
		c.queue_free()
	if _floor_layer:
		for c in _floor_layer.get_children():
			c.queue_free()
	for bay in _bays:
		var claimed: bool = _grid.bay_claimed(bay.key)
		if claimed:
			_build_bay_geo(bay)
		_set_core_wall(bay.core_wall, not claimed)
	_build_rooms()
	_place_exit_door()
	_build_floor_surfaces()
	_build_drains()
	_build_extra_geo()
	_sync_bounds()
	queue_redraw()

## Finished-floor looks (picked 11-07): greyscale detail textures tinted by each
## square's colour. 400 px tile drawn at scale 2 = 200 world px = 2 floor squares,
## world-aligned so neighbouring squares join seamlessly.
const FLOOR_STYLE_TEX := {
	"flake":  "res://assets/brewery/floor/floor_flake_epoxy.png",
	"hex":    "res://assets/brewery/floor/floor_hex_tile.png",
	"mosaic": "res://assets/brewery/floor/floor_hex_mosaic.png",
}
const FLOOR_STYLE_ORDER := ["flake", "hex", "mosaic"]
const FLOOR_STYLE_NAMES := _Defs.FLOOR_STYLE_NAMES
## Finishes that keep their own colour (the square's colour isn't applied).
const FLOOR_STYLE_UNTINTED := ["mosaic"]
var _floor_style: String = "flake"     # finish that Lay Floor / Restyle applies
var _floor_tex_cache: Dictionary = {}

func _floor_tex(style: String) -> Texture2D:
	if _floor_tex_cache.has(style):
		return _floor_tex_cache[style]
	var path: String = FLOOR_STYLE_TEX.get(style, FLOOR_STYLE_TEX["flake"])
	var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_floor_tex_cache[style] = tex
	return tex

## Paint the finished floor (core room + expansion squares), on the below-player layer: each square
## gets its finish texture (flake epoxy / hex tile) tinted by its own colour — the
## default floor teal unless the player restyled it. The floor does NOT follow the
## brand colour any more. Raw concrete cells are left showing the base floor.
func _build_floor_surfaces() -> void:
	var seam := _taproom_seam()
	for cell in _grid.epoxy_cells(_building):
		var r: Rect2 = _grid.ifloor_cell_rect(_building, cell)
		r = _stretch_to_seam(r, cell, seam)
		_add_finished_floor(r, _grid.ifloor_style(_building, cell), _grid.ifloor_color_str(_building, cell))
	# Expansion squares after the room, whose last row/column overhangs onto them.
	for sq in _grid.claimed_squares(_building):
		var sr: Rect2 = _grid.interior_cell_rect(_building, sq)
		if _grid.square_floor(_building, sq) == "epoxy":
			_add_finished_floor(sr, _grid.square_floor_style(_building, sq), _grid.square_floor_color_str(_building, sq))
		else:
			_add_floor_rect(sr, _Defs.floor_color(_grid.square_floor(_building, sq)))

## One finished floor square: its finish texture, tinted by `color_hex` ("" = floor teal).
func _add_finished_floor(r: Rect2, style: String, color_hex: String) -> void:
	var col: Color = Color.from_string(color_hex, COLOR_EPOXY) if color_hex != "" else COLOR_EPOXY
	var tex := _floor_tex(style)
	if style in FLOOR_STYLE_UNTINTED:
		col = Color.WHITE
	if tex == null:
		_add_floor_rect(r, col)
		return
	var poly := Polygon2D.new()
	poly.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	poly.texture = tex
	poly.texture_scale = Vector2(2.0, 2.0)
	poly.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	poly.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	poly.color = col
	(_floor_layer if _floor_layer else _geo).add_child(poly)

## The taproom floor starts part-way into the brewery's last column of 100 px floor
## squares (x 1150 vs the squares ending at 1120), which left a 30 px strip of bare
## background between the epoxy and the wood (user 11-08). Returns the taproom's left
## edge (or -1 when this scene has no taproom) so edge squares can reach it.
func _taproom_seam() -> float:
	var root_node: Node = owner if owner else (get_tree().current_scene if get_tree() else null)
	var tint := root_node.get_node_or_null("World/TaproomTint") as Control if root_node else null
	return tint.position.x if tint else -1.0

## Widen an epoxy square whose right-hand neighbour isn't finished floor so it meets
## the taproom seam, when that seam is less than one square away. (Where that overlaps
## the cold room, the cold room's own floor draws over it.)
func _stretch_to_seam(r: Rect2, cell: Vector2i, seam: float) -> Rect2:
	if seam < 0.0 or seam <= r.end.x or seam - r.end.x >= BCELL_HALF * 2.0 \
			or _grid.ifloor_is_epoxy(_building, cell + Vector2i(1, 0)):
		return r
	r.size.x = seam - r.position.x
	return r

## The floor no longer follows the brand colour (it defaults to the floor teal), so
## a brand-colour change has nothing to repaint here.
func _on_brand_color_changed(_c: Color) -> void:
	pass

## Draw the drain network: each drain cell = a hub + an arm toward every adjacent
## drain cell, so runs read as straight / 90° / T / cross automatically.
##
## Kept SIMPLE (user 11-07: white frame + grate bars were too busy): one dark slot
## with a hairline dull-steel edge so it still separates from every finish.
const COLOR_DRAIN_FRAME := Color(0.40, 0.43, 0.46, 1)
const DRAIN_FRAME := 1.0
func _build_drains() -> void:
	var half: float = BCELL_HALF   # arm reaches half a cell to meet the neighbour's arm
	var segs: Array = []            # [Rect2, horizontal?]
	for cell in _grid.idrain_cells(_building):
		var ctr: Vector2 = _grid.ifloor_cell_rect(_building, cell).get_center()
		segs.append([Rect2(ctr.x - DRAIN_W * 0.5, ctr.y - DRAIN_W * 0.5, DRAIN_W, DRAIN_W), true])
		if _grid.is_idrain(_building, cell + Vector2i(1, 0)):
			segs.append([Rect2(ctr.x, ctr.y - DRAIN_W * 0.5, half, DRAIN_W), true])
		if _grid.is_idrain(_building, cell + Vector2i(-1, 0)):
			segs.append([Rect2(ctr.x - half, ctr.y - DRAIN_W * 0.5, half, DRAIN_W), true])
		if _grid.is_idrain(_building, cell + Vector2i(0, 1)):
			segs.append([Rect2(ctr.x - DRAIN_W * 0.5, ctr.y, DRAIN_W, half), false])
		if _grid.is_idrain(_building, cell + Vector2i(0, -1)):
			segs.append([Rect2(ctr.x - DRAIN_W * 0.5, ctr.y - half, DRAIN_W, half), false])
	# Frames first, then every slot on top, so joined runs read as one channel.
	for s in segs:
		_add_floor_rect((s[0] as Rect2).grow(DRAIN_FRAME), COLOR_DRAIN_FRAME)
	for s in segs:
		_add_floor_rect(s[0], COLOR_DRAIN)

# Which core wall(s) to retract per expanded side (both main.tscn + sour use these).
const SIDE_WALLS := {"W": ["WallLeft"], "E": ["WallRight"], "N": ["WallTop"], "S": ["WallBotL", "WallBotR"]}

## Render per-square room expansion INSIDE: the outer walls of each claimed square
## (floors are in _build_floor_surfaces), and retract the core wall on expanded sides.
func _build_rooms() -> void:
	var claimed: Array = _grid.claimed_squares(_building)
	if claimed.is_empty():
		return
	var door_moved: bool = _exit_door_moved()
	var door_cell: Vector2i = _grid.interior_exit_cell(_building) if door_moved else Vector2i(-9999, -9999)
	for edge in _grid.expansion_perimeter(_building):
		# The square the exit door moved to keeps its south face open — that's the door.
		if door_moved and edge.cell == door_cell and edge.dir == Vector2i(0, 1):
			continue
		var f: Rect2 = _grid.interior_cell_rect(_building, edge.cell)
		_add_wall(_edge_rect_int(f, edge.dir), _Defs.wall_color(_grid.square_wall(_building, edge.cell)))
	# Open the core wall ONLY where an expansion square attaches (a doorway), keeping
	# the rest solid so the player can't walk out into the void beside the expansion.
	var sides: Dictionary = _grid.expanded_sides(_building)
	for s in sides:
		for wn in SIDE_WALLS.get(s, []):
			_set_core_wall(wn, false)   # hide the hardcoded wall; we regenerate it
		_gen_edge_wall(s)

## Regenerate one room-edge wall as segments, leaving gaps where expansion squares
## attach (plus the exit door). `side` is "N"/"E"/"S"/"W".
func _gen_edge_wall(side: String) -> void:
	var ir: Rect2 = _Defs.interior_rect(_building)
	var horizontal: bool = (side == "N" or side == "S")
	var fixed: float
	var a: float
	var b: float
	match side:
		"S": fixed = ir.end.y - WALL_T; a = ir.position.x; b = ir.end.x
		"N": fixed = ir.position.y;      a = ir.position.x; b = ir.end.x
		"W": fixed = ir.position.x;      a = ir.position.y; b = ir.end.y
		"E": fixed = ir.end.x - WALL_T;  a = ir.position.y; b = ir.end.y
	# Gaps (along-edge [lo,hi] ranges): each attached square + the exit door.
	var gaps: Array = []
	for cell in _grid.claimed_squares(_building):
		if _square_on_side(cell, side, ir):
			var r: Rect2 = _grid.interior_cell_rect(_building, cell)
			gaps.append([r.position.x, r.end.x] if horizontal else [r.position.y, r.end.y])
	var door: Dictionary = _Defs.def(_building).get("exit_door", {})
	# Once the exit has moved out to the expansion's south face, the old opening
	# would only leave a hole beside the squares — wall it like the rest.
	if String(door.get("side", "")) == side and not _exit_door_moved():
		gaps.append([float(door.get("lo", 0.0)), float(door.get("hi", 0.0))])
	gaps.sort_custom(func(g1, g2): return g1[0] < g2[0])
	var x: float = a
	for g in gaps:
		if g[0] > x + 1.0:
			_add_wall(_edge_seg(horizontal, fixed, x, g[0]))
		x = maxf(x, g[1])
	if b > x + 1.0:
		_add_wall(_edge_seg(horizontal, fixed, x, b))

## True when squares are built straight south of the exit, so the exit door moves
## out to the far face of that stack (walk-in "shell" buildings — the brewery).
func _exit_door_moved() -> bool:
	if _Defs.kind_of(_building) != "shell" or not _grid.has_method("interior_exit_depth"):
		return false
	return _grid.interior_exit_depth(_building) > 0

## Put World/DoorToOutside (+ its EXIT label) where SiteGrid says the exit is: the
## authored spot on the room's south wall, or the south face of the squares built in
## front of it. Absolute each rebuild, so it also moves back if squares go away.
func _place_exit_door() -> void:
	if _Defs.kind_of(_building) != "shell" or not _grid.has_method("interior_exit_pos"):
		return
	var world := get_parent()
	var door := world.get_node_or_null("DoorToOutside") as Node2D
	if door == null:
		return
	var p: Vector2 = _grid.interior_exit_pos(_building)
	door.position = p
	var lbl := world.get_node_or_null("ExitLbl") as Control
	if lbl:   # authored at (965..1035, 1178..1194) for a door at (1000, 1204)
		lbl.offset_left = p.x - 35.0
		lbl.offset_right = p.x + 35.0
		lbl.offset_top = p.y - 26.0
		lbl.offset_bottom = p.y - 10.0

## Only a square whose edge DIRECTLY TOUCHES the room edge should punch a doorway —
## squares further out (or offset) connect through their neighbour, not the room, so
## opening the wall there would leave a hole over the void.
func _square_on_side(cell: Vector2i, side: String, ir: Rect2) -> bool:
	var r: Rect2 = _grid.interior_cell_rect(_building, cell)
	match side:
		"S": return absf(r.position.y - ir.end.y) < 1.0
		"N": return absf(r.end.y - ir.position.y) < 1.0
		"W": return absf(r.end.x - ir.position.x) < 1.0
		"E": return absf(r.position.x - ir.end.x) < 1.0
	return false

func _edge_seg(horizontal: bool, fixed: float, from: float, to: float) -> Rect2:
	if horizontal:
		return Rect2(from, fixed, to - from, WALL_T)
	return Rect2(fixed, from, WALL_T, to - from)

func _edge_rect_int(r: Rect2, dir: Vector2i) -> Rect2:
	if dir.x == 1:  return Rect2(r.end.x - WALL_T, r.position.y, WALL_T, r.size.y)
	if dir.x == -1: return Rect2(r.position.x, r.position.y, WALL_T, r.size.y)
	if dir.y == 1:  return Rect2(r.position.x, r.end.y - WALL_T, r.size.x, WALL_T)
	return Rect2(r.position.x, r.position.y, r.size.x, WALL_T)

func _build_bay_geo(bay: Dictionary) -> void:
	var f: Rect2 = bay.floor
	if f.size == Vector2.ZERO:
		return
	var interior_finish := _finish == "interior"
	var col := COLOR_FLOOR
	if interior_finish:
		col = COLOR_EPOXY if _grid.bay_is_epoxied(bay.key) else COLOR_SLAB
	_add_rect(f, col)
	if interior_finish and _grid.bay_has_drain(bay.key):
		var d := f.get_center()
		_add_rect(Rect2(d.x - 14, d.y - 14, 28, 28), COLOR_DRAIN)
	match bay.grow:
		"W":
			_add_wall(Rect2(f.position.x - WALL_T, f.position.y - WALL_T, WALL_T, f.size.y + WALL_T * 2))
			_add_wall(Rect2(f.position.x - WALL_T, f.position.y - WALL_T, f.size.x + WALL_T, WALL_T))
			_add_wall(Rect2(f.position.x - WALL_T, f.end.y, f.size.x + WALL_T, WALL_T))
		"E":
			_add_wall(Rect2(f.end.x, f.position.y - WALL_T, WALL_T, f.size.y + WALL_T * 2))
			_add_wall(Rect2(f.position.x, f.position.y - WALL_T, f.size.x + WALL_T, WALL_T))
			_add_wall(Rect2(f.position.x, f.end.y, f.size.x + WALL_T, WALL_T))
		"N":
			_add_wall(Rect2(f.position.x - WALL_T, f.position.y - WALL_T, f.size.x + WALL_T * 2, WALL_T))
			_add_wall(Rect2(f.position.x - WALL_T, f.position.y, WALL_T, f.size.y))
			_add_wall(Rect2(f.end.x, f.position.y, WALL_T, f.size.y))
		"S":
			_add_wall(Rect2(f.position.x - WALL_T, f.end.y, f.size.x + WALL_T * 2, WALL_T))
			_add_wall(Rect2(f.position.x - WALL_T, f.position.y, WALL_T, f.size.y))
			_add_wall(Rect2(f.end.x, f.position.y, WALL_T, f.size.y))
	if interior_finish and not _grid.bay_usable(bay.key):
		_add_rect(f, Color(0.9, 0.7, 0.2, 0.08))

func _set_core_wall(node_name: String, active: bool) -> void:
	if node_name == "":
		return
	var w = get_parent().get_node_or_null(node_name)
	if w == null:
		return
	w.visible = active
	for child in w.get_children():
		if child is CollisionShape2D:
			child.set_deferred("disabled", not active)

func _add_rect(r: Rect2, col: Color) -> void:
	var cr := ColorRect.new()
	cr.position = r.position
	cr.size = r.size
	cr.color = col
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_geo.add_child(cr)

## Floor tile on the below-player layer (so the player/tanks aren't hidden under it).
func _add_floor_rect(r: Rect2, col: Color) -> void:
	var cr := ColorRect.new()
	cr.position = r.position
	cr.size = r.size
	cr.color = col
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(_floor_layer if _floor_layer else _geo).add_child(cr)

func _add_wall(r: Rect2, col: Color = COLOR_WALL) -> void:
	_add_rect(r, col)
	var body := StaticBody2D.new()
	body.position = r.position + r.size * 0.5
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = r.size
	cs.shape = shape
	body.add_child(cs)
	_geo.add_child(body)

# ─── Overridable hooks ───────────────────────────────────────────────────────
func _build_extra_geo() -> void: pass
func _sync_bounds() -> void: pass
func _add_extra_tools(_vb: VBoxContainer) -> void: pass
func _apply_extra(_pos: Vector2) -> void: pass
func _draw_extra() -> void: pass
func _tool_info(tool_id: String) -> String:
	match tool_id:
		"epoxy": return "Lay Floor: click a raw floor square to finish it (Flake Epoxy or Hex Tile — tanks can go on either)."
		"drain": return "Drain: click finished floor next to an existing drain to extend the run (straight / 90° / T / cross)."
		"recolor": return "Restyle: click a finished floor square to give it the finish + color above — handy for stripes, borders, checkerboards."
	return ""

# ─── Build mode (interior finish only) ───────────────────────────────────────
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 40
	add_child(_hud)
	var toggle := Button.new()
	toggle.text = "Build Mode"
	toggle.anchor_top = 1.0
	toggle.anchor_bottom = 1.0
	toggle.offset_top = -44.0
	toggle.offset_bottom = -8.0
	toggle.offset_left = 12.0
	toggle.offset_right = 132.0
	toggle.pressed.connect(_toggle_edit)
	# Mouse-only: a controller's A (interact) must never land on this HUD button
	# while walking around — that's how players kept ending up in epoxy mode.
	toggle.focus_mode = Control.FOCUS_NONE
	_hud.add_child(toggle)
	_toggle_btn = toggle

	_palette = PanelContainer.new()
	_palette.anchor_top = 1.0
	_palette.anchor_bottom = 1.0
	_palette.offset_left = 140.0
	_palette.offset_top = -200.0
	_palette.offset_bottom = -8.0
	_palette.grow_vertical = Control.GROW_DIRECTION_BEGIN   # taller palette grows up, not off-screen
	_palette.visible = false
	_hud.add_child(_palette)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	_palette.add_child(vb)
	# Controller help line (shown only while using a pad).
	_pad_hint = Label.new()
	_pad_hint.add_theme_font_size_override("font_size", 11)
	_pad_hint.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	_pad_hint.custom_minimum_size = Vector2(220, 0)
	_pad_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pad_hint.visible = false
	vb.add_child(_pad_hint)
	_add_tool_btn(vb, "Lay Floor  (%d panels, $%d)" % [FLOOR_EPOXY_PANELS, int(FLOOR_EPOXY_COST)], "epoxy")
	# Finish for new floor + the restyle tools: Flake Epoxy (default) or Hex Tile.
	var finish_row := HBoxContainer.new()
	finish_row.add_theme_constant_override("separation", 6)
	vb.add_child(finish_row)
	var flbl := Label.new()
	flbl.text = "Finish"
	flbl.add_theme_font_size_override("font_size", 11)
	finish_row.add_child(flbl)
	var finish_opt := OptionButton.new()
	finish_opt.add_theme_font_size_override("font_size", 11)
	for st in FLOOR_STYLE_ORDER:
		finish_opt.add_item(FLOOR_STYLE_NAMES[st])
	finish_opt.select(0)
	finish_opt.item_selected.connect(func(i: int): _floor_style = FLOOR_STYLE_ORDER[i])
	finish_row.add_child(finish_opt)
	# Color new floor squares. Defaults to the floor teal (not the brand colour);
	# change it to make a new stretch of floor a different color.
	var epoxy_row := HBoxContainer.new()
	epoxy_row.add_theme_constant_override("separation", 6)
	vb.add_child(epoxy_row)
	var elbl := Label.new()
	elbl.text = "Floor color"
	elbl.add_theme_font_size_override("font_size", 11)
	epoxy_row.add_child(elbl)
	_epoxy_color = COLOR_EPOXY
	_epoxy_color_btn = ColorSwatchButton.new()
	_epoxy_color_btn.custom_minimum_size = Vector2(64, 22)
	_epoxy_color_btn.color = _epoxy_color
	_epoxy_color_btn.color_changed.connect(func(c: Color): _epoxy_color = c)
	epoxy_row.add_child(_epoxy_color_btn)

	# Recolor tools — repaint floor that's ALREADY epoxy (no panels/cost), so
	# the player can freely restyle or lay out patterns after the fact.
	_add_tool_btn(vb, "Restyle Square", "recolor")
	var recolor_all_btn := Button.new()
	recolor_all_btn.text = "Restyle All Floor"
	recolor_all_btn.tooltip_text = "Set every finished floor square in this room to the finish + color above."
	recolor_all_btn.pressed.connect(_recolor_all_epoxy)
	vb.add_child(recolor_all_btn)

	_add_tool_btn(vb, "Add Drain  ($%d)" % int(FLOOR_DRAIN_COST), "drain")
	_add_extra_tools(vb)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 11)
	_info.custom_minimum_size = Vector2(220, 40)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.text = "Epoxy a floor square to make it brewery floor (tanks need it); run drains out from an existing drain."
	vb.add_child(_info)
	var close_btn := Button.new()
	close_btn.text = "Close  [Esc]"   # PadUI shows [B] on a controller
	close_btn.pressed.connect(_close_edit)
	vb.add_child(close_btn)
	_select_tool(_tool)   # light up the default tool's button

func _add_tool_btn(vb: VBoxContainer, label: String, tool_id: String) -> void:
	var b := Button.new()
	b.text = label
	b.toggle_mode = true
	b.pressed.connect(func():
		_select_tool(tool_id)
		if _pad_in_palette:
			_leave_palette())   # picked a tool from the menu → straight back to the floor
	vb.add_child(b)
	_tool_btns[tool_id] = b
	_tool_order.append(tool_id)

func _select_tool(tool_id: String) -> void:
	_tool = tool_id
	for id in _tool_btns:
		(_tool_btns[id] as Button).set_pressed_no_signal(id == tool_id)
	_flash(_tool_info(tool_id))
	queue_redraw()

func _taproom_is_open() -> bool:
	return _gm != null and _gm.has_method("is_taproom_mode") and _gm.is_taproom_mode()

func _close_edit() -> void:
	if _editing:
		_toggle_edit()

func _on_taproom_mode_changed(open: bool) -> void:
	if open:
		_close_edit()
	if _toggle_btn:
		_toggle_btn.visible = not open

func _toggle_edit() -> void:
	if not _editing and _taproom_is_open():
		return   # the floor can't be changed while the taproom is open
	_editing = not _editing
	if _palette:
		_palette.visible = _editing
	if _editing:
		var guide = get_node_or_null("/root/BuildGuide")
		if guide and guide.has_method("arm"):
			guide.arm()   # opening a build mode starts the first-build walkthrough
		_pad_begin()
	else:
		# drop any palette button the controller highlight sat on, so a later
		# A press can't re-trigger a hidden tool
		var f: Control = get_viewport().gui_get_focus_owner()
		if f != null and _palette != null and _palette.is_ancestor_of(f):
			f.release_focus()
		_pad_end()
	_refresh_pad_hint()
	queue_redraw()

# ─── Controller build mode ───────────────────────────────────────────────────
# Back (View) opens Build Mode. On the floor: left stick glides a cursor, D-pad
# hops one square (hold to repeat), A uses the tool (hold A + move to paint a
# run), LB/RB cycle tools, Y jumps into the palette menu (colour, Change All,
# cold-box extend…), B closes. The player stands still and the camera follows
# the cursor. Mouse still works exactly as before.
func _can_open_from_pad() -> bool:
	if _hud == null or _taproom_is_open() or get_tree().paused:
		return false
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return false
	var pm = get_node_or_null("/root/PlayerMover")
	if pm == null or pm.player == null or int(pm.mode) != 0:
		return false   # no player, or on the forklift / pallet jack
	return get_viewport().gui_get_focus_owner() == null

func _pad_begin() -> void:
	_pad_in_palette = false
	_pad_dir_held = Vector2i.ZERO
	_pad_paint_cell = Vector2i(-9999, -9999)
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.player:
		_pad_pos = pm.player.global_position
		if _grid != null:
			var c: Vector2i = _grid.ifloor_cell_at(_building, _pad_pos)
			if _cell_in_room(c):
				_pad_pos = _grid.ifloor_cell_rect(_building, c).get_center()
	if _pad_active:
		_pad_lock(true)
		_update_hover(_pad_pos)

func _pad_end() -> void:
	_pad_in_palette = false
	_pad_lock(false)

## Freeze the player + hand the camera to the cursor (or give both back).
func _pad_lock(on: bool) -> void:
	var pm = get_node_or_null("/root/PlayerMover")
	if pm == null:
		return
	pm.movement_locked = on
	if not on and pm.camera != null and is_instance_valid(pm.camera):
		pm.camera.offset = Vector2.ZERO

func _set_pad_active(on: bool) -> void:
	if _pad_active == on:
		return
	_pad_active = on
	if _editing:
		_pad_lock(on)
		if on:
			_update_hover(_pad_pos)
	_refresh_pad_hint()
	queue_redraw()

func _refresh_pad_hint() -> void:
	if _pad_hint == null:
		return
	_pad_hint.visible = _pad_active and _editing
	if _pad_in_palette:
		_pad_hint.text = "MENU — D-pad pick · A press · Y / B back to the floor"
	else:
		_pad_hint.text = "Stick / D-pad move · A use (hold to paint) · LB/RB tool · Y menu · B close"

func _enter_palette() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	var t: Control = ms._find_focus_target(_palette) if ms else null
	if t == null:
		return
	_pad_in_palette = true
	_pad_dir_held = Vector2i.ZERO
	t.grab_focus()
	_refresh_pad_hint()

func _leave_palette() -> void:
	_pad_in_palette = false
	var f: Control = get_viewport().gui_get_focus_owner()
	if f != null:
		f.release_focus()
	_refresh_pad_hint()

func _cycle_tool(step: int) -> void:
	if _tool_order.is_empty():
		return
	var i: int = maxi(0, _tool_order.find(_tool))
	_select_tool(_tool_order[posmod(i + step, _tool_order.size())])

## D-pad direction held on any pad (Vector2i.ZERO = none).
func _dpad_dir() -> Vector2i:
	var d := Vector2i.ZERO
	for p in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_LEFT):  d.x = -1
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_RIGHT): d.x = 1
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_UP):    d.y = -1
		if Input.is_joy_button_pressed(p, JOY_BUTTON_DPAD_DOWN):  d.y = 1
	return d

func _pad_a_held() -> bool:
	for p in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(p, JOY_BUTTON_A):
			return true
	return false

## Hop the cursor one floor square (snaps to square centres).
func _pad_step(d: Vector2i) -> void:
	if _grid == null:
		_pad_pos += Vector2(d) * BCELL_HALF * 2.0
		return
	var c: Vector2i = _grid.ifloor_cell_at(_building, _pad_pos) + d
	_pad_pos = _grid.ifloor_cell_rect(_building, c).get_center()

func _process(delta: float) -> void:
	if not _editing:
		return
	# A real mouse move hands control back to the mouse (PadUI tracks the device).
	var pad_ui = get_node_or_null("/root/PadUI")
	if _pad_active and pad_ui != null and not pad_ui.using_pad:
		_set_pad_active(false)
	if not _pad_active or _pad_in_palette:
		return
	if _epoxy_color_btn != null and _epoxy_color_btn.is_open():
		return
	var before := _pad_pos
	# Left stick: smooth glide (good for the cold-box door, long runs).
	var st: Vector2 = pad_ui.stick(false) if pad_ui != null else Vector2.ZERO
	if st != Vector2.ZERO:
		_pad_pos += st * PAD_CURSOR_SPEED * delta
	# D-pad: one square per press, repeating while held.
	var d := _dpad_dir()
	if d == Vector2i.ZERO:
		_pad_dir_held = Vector2i.ZERO
	elif d != _pad_dir_held:
		_pad_dir_held = d
		_pad_repeat_t = PAD_REPEAT_DELAY
		_pad_step(d)
	else:
		_pad_repeat_t -= delta
		if _pad_repeat_t <= 0.0:
			_pad_repeat_t = PAD_REPEAT_RATE
			_pad_step(d)
	# Keep the cursor within reach of the player.
	var pm = get_node_or_null("/root/PlayerMover")
	var ppos: Vector2 = pm.player.global_position if pm and pm.player else _pad_pos
	var off: Vector2 = (_pad_pos - ppos).limit_length(PAD_REACH)
	_pad_pos = ppos + off
	if _pad_pos != before:
		_update_hover(_pad_pos)
		# Hold A + move = paint a run of squares.
		if _pad_a_held() and _tool in ["epoxy", "recolor", "drain"] and _grid != null:
			var c: Vector2i = _grid.ifloor_cell_at(_building, _pad_pos)
			if c != _pad_paint_cell:
				_pad_paint_cell = c
				_apply_at(_pad_pos)
	# Camera eases over to the cursor so it never leaves the screen.
	if pm and pm.camera != null and is_instance_valid(pm.camera):
		pm.camera.offset = pm.camera.offset.lerp(off, minf(1.0, delta * 6.0))
	queue_redraw()

# ─── Interaction ─────────────────────────────────────────────────────────────
# Uses _input (NOT _unhandled_input): a full-screen HUD Control eats clicks during
# GUI processing, so _unhandled_input never fired here — that's why placing epoxy /
# drains "did nothing". We beat the HUD, skip clicks over our own palette, and consume
# a field click so the player doesn't also react. (Same fix as watershed_editor.)
func _input(event: InputEvent) -> void:
	# Back (View) on a pad opens / closes Build Mode.
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK:
		if _hud == null:
			return
		if _editing:
			if _epoxy_color_btn != null and _epoxy_color_btn.is_open():
				return
			_close_edit()
			get_viewport().set_input_as_handled()
		elif _can_open_from_pad():
			_set_pad_active(true)
			_toggle_edit()
			get_viewport().set_input_as_handled()
		return
	if not _editing:
		return
	# The colour dialog is controller-driven on its own — leave it every input.
	if _epoxy_color_btn != null and _epoxy_color_btn.is_open():
		return
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		var pad_ui = get_node_or_null("/root/PadUI")
		if pad_ui:
			pad_ui.using_pad = true   # we swallow these, so PadUI may not see them
		_set_pad_active(true)
	# B (controller) / Esc: back out of the palette menu, else close Build Mode
	# (the palette isn't a MenuStack menu, so PadUI's B-fallback never reaches it).
	if event.is_action_pressed("ui_cancel"):
		if _pad_in_palette:
			_leave_palette()
		else:
			_close_edit()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton:
		_pad_button(event)
		return
	if not (event is InputEventMouseButton or event is InputEventMouseMotion):
		return
	if event is InputEventMouseButton:
		_set_pad_active(false)
	elif _pad_active:
		return   # pad cursor owns the hover; PadUI's right-stick pointer warps land here
	if _over_my_ui(get_viewport().get_mouse_position()) or MenuStack.pointer_over_ui():
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_apply_at(get_global_mouse_position())
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		_update_hover(get_global_mouse_position())

## Face / shoulder / D-pad buttons while Build Mode is open on a pad.
func _pad_button(event: InputEventJoypadButton) -> void:
	if _pad_in_palette:
		# The GUI drives the palette (D-pad focus, A presses); Y hops back out.
		if event.pressed and event.button_index == JOY_BUTTON_Y:
			_leave_palette()
			get_viewport().set_input_as_handled()
		return
	match event.button_index:
		JOY_BUTTON_A:
			if event.pressed and _grid != null:
				_pad_paint_cell = _grid.ifloor_cell_at(_building, _pad_pos)
				_apply_at(_pad_pos)
		JOY_BUTTON_LEFT_SHOULDER:
			if event.pressed: _cycle_tool(-1)
		JOY_BUTTON_RIGHT_SHOULDER:
			if event.pressed: _cycle_tool(1)
		JOY_BUTTON_Y:
			if event.pressed: _enter_palette()
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			pass   # polled in _process (step + repeat)
		_:
			return   # Start (pause) etc. carry on as normal
	get_viewport().set_input_as_handled()

## True only if the pointer is over this build mode's own controls (palette / toggle),
## so those buttons keep working; never checks gui_get_hovered_control (the HUD spans
## the whole screen and would swallow every field click).
func _over_my_ui(mp: Vector2) -> bool:
	if _palette and _palette.visible and _palette.get_global_rect().has_point(mp):
		return true
	if _toggle_btn and _toggle_btn.get_global_rect().has_point(mp):
		return true
	# The epoxy colour dialog sits over the palette — while it's open,
	# leave all clicks to it so picking a color doesn't paint the floor.
	if _epoxy_color_btn != null and _epoxy_color_btn.is_open():
		return true
	return false

func _apply_at(pos: Vector2) -> void:
	var sq = _grid.expansion_square_at(_building, pos)
	if sq != null and _grid.is_square_blank(_building, sq):
		var menu := _RoomFinishMenu.new()   # still blank: pick its walls + floor first
		menu.setup(_building, sq)
		get_tree().current_scene.add_child(menu)
		return
	match _tool:
		"epoxy":   _do_epoxy(pos)
		"drain":   _do_drain(pos)
		"recolor": _do_recolor(pos)
		_:         _apply_extra(pos)

func _bay_at(pos: Vector2) -> Dictionary:
	for bay in _bays:
		if (bay.floor as Rect2).has_point(pos):
			return bay
	return {}

## The Construction skill tree's current % bonus for one branch ("SPEED" /
## "EFFICIENCY" / "QUALITY" / "QUANTITY") — 0 if nothing's unlocked yet.
func _construction_pct(branch: String) -> float:
	return SkillTreeDatabase.max_effect("Construction", branch, "percent", SkillTreeProgress.unlocked)

func _do_epoxy(pos: Vector2) -> void:
	# An expansion square (outside the original room): finish its floor in place.
	var sq = _grid.expansion_square_at(_building, pos)
	if sq != null:
		_epoxy_expansion_square(sq)
		return
	var cell: Vector2i = _grid.ifloor_cell_at(_building, pos)
	if not _cell_in_room(cell):
		_flash("Click a square inside the brewery floor."); return
	if _grid.ifloor_is_epoxy(_building, cell):
		_flash("That square is already epoxy."); return
	var cells: Array = [cell]
	# Epoxy-Floor Tank Rooms (Construction blueprint): lay a whole 2x2 block at once.
	if SkillTreeProgress.is_unlocked("Construction_blueprints_epoxy_floor_tank_rooms"):
		for off in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			var c2: Vector2i = cell + off
			if _cell_in_room(c2) and not _grid.ifloor_is_epoxy(_building, c2):
				cells.append(c2)
	var n: int = cells.size()
	var eff_pct: float = _construction_pct("EFFICIENCY")
	var speed_pct: float = _construction_pct("SPEED")
	var quality_pct: float = _construction_pct("QUALITY")
	var free_panels: bool = quality_pct > 0.0 and randf() * 100.0 < quality_pct
	var raw_panels: float = FLOOR_EPOXY_PANELS * n * (1.0 - eff_pct / 100.0)
	var panels_needed: int = 0 if free_panels else maxi(1, int(round(raw_panels)))
	var cost: float = 0.0 if free_panels else FLOOR_EPOXY_COST * n * (1.0 - eff_pct / 100.0)
	var minutes: float = maxf(2.0, FLOOR_EPOXY_MIN * (1.0 - speed_pct / 100.0))
	var inv = get_node_or_null("/root/CraftingInventory")
	if panels_needed > 0 and inv and inv.get_count("epoxy_panel") < panels_needed:
		_flash("Need %d Epoxy Panels (have %d)." % [panels_needed, inv.get_count("epoxy_panel")]); return
	if not _spend(cost, minutes):
		return
	if inv and panels_needed > 0:
		inv.remove("epoxy_panel", panels_needed)
	for c in cells:
		_grid.set_ifloor_surface(_building, c, "epoxy", _epoxy_color.to_html())
		_grid.set_ifloor_style(_building, c, _floor_style)
	# QUANTITY: chance at one more free tile just past the block.
	var quantity_pct: float = _construction_pct("QUANTITY")
	var bonus: bool = false
	if quantity_pct > 0.0 and randf() * 100.0 < quantity_pct:
		for off2 in [Vector2i(2, 0), Vector2i(-1, 0), Vector2i(0, 2), Vector2i(0, -1)]:
			var bc: Vector2i = cell + off2
			if _cell_in_room(bc) and not _grid.ifloor_is_epoxy(_building, bc):
				_grid.set_ifloor_surface(_building, bc, "epoxy", _epoxy_color.to_html())
				_grid.set_ifloor_style(_building, bc, _floor_style)
				bonus = true
				break
	var msg := "%s laid on %d square%s — brewery floor now (tanks OK; drains can run here)." % [
		FLOOR_STYLE_NAMES.get(_floor_style, "Floor"), n, "" if n == 1 else "s"]
	if free_panels:
		msg += "  Materials refunded!"
	if bonus:
		msg += "  Bonus square, free!"
	_flash(msg)

## What finishing one bare expansion square costs: the same money as picking a finished
## floor when building it outside, and like there, no epoxy panels.
func _expansion_floor_cost() -> float:
	return _Defs.floor_cost("epoxy") * (1.0 - _construction_pct("EFFICIENCY") / 100.0)

## Finish one claimed EXPANSION square (built with a concrete floor); the square's
## wall material is kept.
func _epoxy_expansion_square(sq: Vector2i) -> void:
	if _grid.square_floor(_building, sq) == "epoxy":
		_flash("That square is already finished — use Restyle Square to change its look."); return
	var minutes: float = maxf(2.0, FLOOR_EPOXY_MIN * (1.0 - _construction_pct("SPEED") / 100.0))
	if not _spend(_expansion_floor_cost(), minutes):
		return
	_grid.set_square_finish(_building, sq, _floor_style, _epoxy_color.to_html())
	_flash("%s laid on the new square — tanks OK here now." % FLOOR_STYLE_NAMES.get(_floor_style, "Floor"))

## Repaint one already-epoxied square to the current epoxy color — no panels
## or cost, this is just restyling floor the player already built. Lets the
## player build patterns (stripes, borders, a checkerboard) tile by tile.
func _do_recolor(pos: Vector2) -> void:
	var sq = _grid.expansion_square_at(_building, pos)
	if sq != null:
		if _grid.square_floor(_building, sq) != "epoxy":
			_epoxy_expansion_square(sq)   # bare: lay the picked floor (paid) in one click
			return
		_grid.set_square_finish(_building, sq, _floor_style, _epoxy_color.to_html())
		_flash("Floor square restyled (%s)." % FLOOR_STYLE_NAMES.get(_floor_style, ""))
		return
	var cell: Vector2i = _grid.ifloor_cell_at(_building, pos)
	if not _cell_in_room(cell):
		_flash("Click a square inside the brewery floor."); return
	if not _grid.ifloor_is_epoxy(_building, cell):
		_flash("Only finished floor can be restyled — lay floor here first."); return
	_grid.set_ifloor_style(_building, cell, _floor_style, _epoxy_color.to_html())
	_flash("Floor square restyled (%s)." % FLOOR_STYLE_NAMES.get(_floor_style, ""))

## Restyle every finished square in this room to the current finish + colour at once.
func _recolor_all_epoxy() -> void:
	if _grid and _grid.has_method("set_all_epoxy_style"):
		_grid.set_all_epoxy_style(_building, _floor_style, _epoxy_color.to_html())
		var msg := "All floor restyled (%s)." % FLOOR_STYLE_NAMES.get(_floor_style, "")
		var bare := 0
		for sq in _grid.claimed_squares(_building):
			if _grid.square_floor(_building, sq) != "epoxy":
				bare += 1
		if bare > 0:
			msg += "  %d new square%s still bare concrete — click there to lay floor ($%d each)." % [bare, " is" if bare == 1 else "s are", int(_expansion_floor_cost())]
		_flash(msg)

func _do_drain(pos: Vector2) -> void:
	if _grid.expansion_square_at(_building, pos) != null:
		_flash("Drains only run inside the original room for now."); return
	var cell: Vector2i = _grid.ifloor_cell_at(_building, pos)
	if not _cell_in_room(cell) or _grid.is_idrain(_building, cell):
		_flash("There's already a drain there."); return
	if not _grid.ifloor_is_epoxy(_building, cell):
		_flash("Drains go in epoxy floor — lay epoxy here first."); return
	if not _grid.can_place_idrain(_building, cell):
		_flash("Build out from an existing drain — the run must stay connected to the outlet."); return
	var eff_pct: float = _construction_pct("EFFICIENCY")
	var speed_pct: float = _construction_pct("SPEED")
	var quality_pct: float = _construction_pct("QUALITY")
	var free_drain: bool = quality_pct > 0.0 and randf() * 100.0 < quality_pct
	var cost: float = 0.0 if free_drain else FLOOR_DRAIN_COST * (1.0 - eff_pct / 100.0)
	var minutes: float = maxf(3.0, FLOOR_DRAIN_MIN * (1.0 - speed_pct / 100.0))
	if not _spend(cost, minutes):
		return
	_grid.place_idrain(_building, cell)
	_flash("Drain added%s. Messes clean faster the closer they are to a drain." % (
		"  — free!" if free_drain else ""))

func _cell_in_room(cell: Vector2i) -> bool:
	var d: Vector2i = _grid.ifloor_dims(_building)
	return cell.x >= 0 and cell.y >= 0 and cell.x < d.x and cell.y < d.y

func _spend(money: float, minutes: float) -> bool:
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("can_afford") and not em.can_afford(money):
		_flash("Can't afford $%d." % int(money)); return false
	if em and em.has_method("spend_money"):
		em.spend_money(money)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(minutes)
	return true

func _flash(msg: String) -> void:
	if _info and msg != "":
		_info.text = msg

# ─── Overlay ─────────────────────────────────────────────────────────────────
func _update_hover(pos: Vector2) -> void:
	var bay := _bay_at(pos)
	_hover = (bay.floor as Rect2) if not bay.is_empty() else Rect2()
	if _grid != null:
		_hover_cell = _grid.ifloor_cell_at(_building, pos)
		_hover_sq = _grid.expansion_square_at(_building, pos)
	queue_redraw()

## Green/red preview of the floor square the epoxy / drain tool would act on. When
## the drain tool is valid, also previews the actual drain shape (hub + arms toward
## the drains it'll join — straight / corner / T / cross). When invalid, spells out
## WHY right at the cursor so it's fool-proof.
func _draw_floor_cursor() -> void:
	if _hover_sq != null:
		_draw_expansion_cursor(_hover_sq)
		return
	if not _cell_in_room(_hover_cell):
		return
	var rc: Rect2 = _grid.ifloor_cell_rect(_building, _hover_cell)
	var ok: bool
	var reason: String = ""
	match _tool:
		"epoxy":
			ok = not _grid.ifloor_is_epoxy(_building, _hover_cell)
			if not ok:
				reason = "Already epoxy floor"
		"recolor":
			ok = _grid.ifloor_is_epoxy(_building, _hover_cell)
			if not ok:
				reason = "Lay epoxy here first"
		_:
			ok = _grid.can_place_idrain(_building, _hover_cell)
			if not ok:
				reason = _drain_block_reason(_hover_cell)
	var col := Color(0.35, 0.9, 0.5, 1.0) if ok else Color(0.95, 0.35, 0.3, 1.0)
	draw_rect(rc, Color(col.r, col.g, col.b, 0.20), true)
	draw_rect(rc, col, false, 2.5)
	if (_tool == "epoxy" or _tool == "recolor") and ok:
		# Swatch of the exact color this square would get.
		draw_rect(rc.grow(-8.0), Color(_epoxy_color.r, _epoxy_color.g, _epoxy_color.b, 0.85), true)
	if _tool == "drain" and ok:
		_draw_drain_preview(_hover_cell)
	if reason != "":
		_draw_cursor_label(rc, reason, col)

## Same preview for a square of the new, built-on part of the building.
func _draw_expansion_cursor(sq: Vector2i) -> void:
	if _grid.is_square_blank(_building, sq):
		var br: Rect2 = _grid.interior_cell_rect(_building, sq)
		draw_rect(br, NLStyle.GOLD, false, 2.5)
		_draw_cursor_label(br, "Click to pick walls + floor", NLStyle.GOLD)
		return
	var done: bool = _grid.square_floor(_building, sq) == "epoxy"
	var reason := ""
	match _tool:
		"epoxy":
			if done:
				reason = "Already finished — use Restyle"
		"recolor":
			pass   # bare squares get the picked floor laid
		_:
			reason = "Drains only run in the original room"
	var ok := reason == ""
	var col := Color(0.35, 0.9, 0.5, 1.0) if ok else Color(0.95, 0.35, 0.3, 1.0)
	var rc: Rect2 = _grid.interior_cell_rect(_building, sq)
	draw_rect(rc, Color(col.r, col.g, col.b, 0.20), true)
	draw_rect(rc, col, false, 2.5)
	if ok:
		draw_rect(rc.grow(-8.0), Color(_epoxy_color.r, _epoxy_color.g, _epoxy_color.b, 0.85), true)
		if not done:
			_draw_cursor_label(rc, "Lay %s here: $%d" % [FLOOR_STYLE_NAMES.get(_floor_style, "floor"), int(_expansion_floor_cost())], col)
	else:
		_draw_cursor_label(rc, reason, col)

## Ghost of the drain that would be laid here: a centre hub plus an arm toward each
## adjacent existing drain, so the corner / T / cross it forms is visible before click.
func _draw_drain_preview(cell: Vector2i) -> void:
	var ctr: Vector2 = _grid.ifloor_cell_rect(_building, cell).get_center()
	var col := Color(0.45, 0.95, 1.0, 0.95)
	draw_rect(Rect2(ctr.x - DRAIN_W * 0.5, ctr.y - DRAIN_W * 0.5, DRAIN_W, DRAIN_W), col)
	if _grid.is_idrain(_building, cell + Vector2i(1, 0)):
		draw_rect(Rect2(ctr.x, ctr.y - DRAIN_W * 0.5, BCELL_HALF, DRAIN_W), col)
	if _grid.is_idrain(_building, cell + Vector2i(-1, 0)):
		draw_rect(Rect2(ctr.x - BCELL_HALF, ctr.y - DRAIN_W * 0.5, BCELL_HALF, DRAIN_W), col)
	if _grid.is_idrain(_building, cell + Vector2i(0, 1)):
		draw_rect(Rect2(ctr.x - DRAIN_W * 0.5, ctr.y, DRAIN_W, BCELL_HALF), col)
	if _grid.is_idrain(_building, cell + Vector2i(0, -1)):
		draw_rect(Rect2(ctr.x - DRAIN_W * 0.5, ctr.y - BCELL_HALF, DRAIN_W, BCELL_HALF), col)

## Why the drain tool can't act on this cell (only called when it's invalid).
func _drain_block_reason(cell: Vector2i) -> String:
	if _grid.is_idrain(_building, cell):
		return "Already a drain here"
	if not _grid.ifloor_is_epoxy(_building, cell):
		return "Lay epoxy here first"
	return "Must be connected to a drain"

## A small captioned box just above the hovered square (world space).
func _draw_cursor_label(rc: Rect2, text: String, col: Color) -> void:
	var fsize: int = 16
	var ts: Vector2 = ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var pad: float = 6.0
	var box := Rect2(rc.position.x, rc.position.y - ts.y - pad * 2.0 - 6.0, ts.x + pad * 2.0, ts.y + pad * 2.0)
	draw_rect(box, Color(0.05, 0.05, 0.06, 0.88), true)
	draw_rect(box, col, false, 1.5)
	draw_string(ThemeDB.fallback_font, Vector2(box.position.x + pad, box.position.y + pad + ts.y * 0.78),
		text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)

func _draw() -> void:
	if not _editing:
		return
	for bay in _bays:
		var f: Rect2 = bay.floor
		var claimed: bool = _grid.bay_claimed(bay.key)
		var usable: bool = claimed and _grid.bay_usable(bay.key)
		var col := Color(0.9, 0.8, 0.35, 0.9)
		if usable:
			col = Color(0.4, 0.85, 0.5, 0.9)
		elif claimed:
			col = Color(0.9, 0.55, 0.25, 0.95)
		_draw_dashed_rect(f, col, 3.0)
		var state := "no foundation — pour it outside"
		if usable:
			state = "usable floor"
		elif claimed:
			state = ("epoxy — needs drain" if _grid.bay_is_epoxied(bay.key) else "raw slab")
		draw_string(ThemeDB.fallback_font, f.position + Vector2(10, 24), "%s\n(%s)" % [bay.label, state], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col)
	if _hover.size != Vector2.ZERO:
		draw_rect(_hover, Color(1, 1, 1, 0.10), true)
	if _grid != null and (_tool == "epoxy" or _tool == "drain" or _tool == "recolor"):
		_draw_floor_cursor()
	_draw_extra()
	if _pad_active and not _pad_in_palette:
		_draw_pad_crosshair()

## The controller cursor itself (the square highlight shows what it acts on;
## this marks the exact point — what the cold-box door tool uses).
func _draw_pad_crosshair() -> void:
	var c := _pad_pos
	var col := Color(1.0, 0.9, 0.4, 0.95)
	draw_arc(c, 10.0, 0.0, TAU, 24, Color(0, 0, 0, 0.6), 4.0)
	draw_arc(c, 10.0, 0.0, TAU, 24, col, 2.0)
	for v in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		draw_line(c + v * 14.0, c + v * 22.0, col, 2.0)

func _draw_dashed_rect(r: Rect2, col: Color, width: float) -> void:
	var dash: float = 14.0
	var corners: Array = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in range(4):
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var seg: Vector2 = b - a
		var seg_len: float = seg.length()
		var dir: Vector2 = seg / maxf(seg_len, 0.001)
		var t: float = 0.0
		while t < seg_len:
			var t2: float = minf(t + dash, seg_len)
			draw_line(a + dir * t, a + dir * t2, col, width)
			t += dash * 2.0
