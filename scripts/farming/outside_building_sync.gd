# outside_building_sync.gd — keeps the OUTSIDE view of every expandable building in
# step with interior expansion. One node under World/Building in outside.tscn; it
# syncs ALL registered buildings (ExpansionDefs) each time SiteGrid changes.
#
# Two building KINDS (from the registry):
#   • "shell" (brewery) — a walk-in room: resize the Roof, regenerate the shell's
#     collision perimeter from the footprint (keeping the south entrance + east
#     service-window gaps), and slide the entrance door to the new south edge.
#   • "block" (sour warehouse, later malt house…) — a solid StaticBody2D on the
#     map: just resize its body ColorRect + collision box to the footprint.
#
# When a building grows, the reclaimed ground reads as building and the farm
# refuses to plant on it (farm_grid checks the same footprints).
extends Node2D

const WALL_T := 10.0
const WALL_COLOR := Color(0.35, 0.28, 0.22, 1)

# Brewery ("shell") specifics — measured from base so repeated _apply() calls set
# ABSOLUTE positions rather than accumulating.
const BASE_SOUTH_Y := 400.0
const DOOR_BASE := Vector2(1100, 412)
const DOOR_GAP_L := 1050.0
const DOOR_GAP_R := 1150.0
const SERVICE_GAP_T := 120.0
const SERVICE_GAP_B := 220.0
const ORIGINAL_WALLS := ["BWN", "BWW", "BWS1", "BWS2", "BWE1", "BWE2"]

const ROOM_FLOOR := Color(0.30, 0.25, 0.20, 1)

var _grid
var _shell: Node2D    # generated brewery perimeter collision
var _rooms: Node2D    # per-square room expansion (floor + outer walls)

func _ready() -> void:
	_grid = get_node_or_null("/root/SiteGrid")
	_shell = Node2D.new()
	_shell.name = "GeneratedShell"
	add_child(_shell)
	_rooms = Node2D.new()
	_rooms.name = "GeneratedRooms"
	add_child(_rooms)
	if _grid and _grid.has_signal("changed"):
		_grid.changed.connect(_apply)
	call_deferred("_apply")

func _apply() -> void:
	if _grid == null:
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	for b in ExpansionDefs.buildings():
		match ExpansionDefs.kind_of(b):
			"block": _sync_block(b, scene)
			_:       _sync_shell(b, scene)
	_rebuild_rooms()

## Per-square expansion for every building: floor fill + outer perimeter walls.
func _rebuild_rooms() -> void:
	for c in _rooms.get_children():
		c.queue_free()
	for b in ExpansionDefs.buildings():
		for cell in _grid.claimed_squares(b):
			var f: Rect2 = _grid.out_cell_rect(cell)
			var cr := ColorRect.new()
			cr.position = f.position
			cr.size = f.size
			cr.color = ExpansionDefs.floor_color(_grid.square_floor(b, cell))
			cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_rooms.add_child(cr)
			# SOLID collision over the whole square — outside the building is
			# impassable (enter via the door), so no walk-in pocket to get stuck in.
			var body := StaticBody2D.new()
			body.position = f.position + f.size * 0.5
			var cs := CollisionShape2D.new()
			var shape := RectangleShape2D.new()
			shape.size = f.size
			cs.shape = shape
			body.add_child(cs)
			_rooms.add_child(body)
		for edge in _grid.expansion_perimeter(b):
			_add_room_wall(_edge_rect(_grid.out_cell_rect(edge.cell), edge.dir),
				ExpansionDefs.wall_color(_grid.square_wall(b, edge.cell)))

func _edge_rect(r: Rect2, dir: Vector2i) -> Rect2:
	var t := WALL_T
	if dir.x == 1:  return Rect2(r.end.x - t, r.position.y, t, r.size.y)
	if dir.x == -1: return Rect2(r.position.x, r.position.y, t, r.size.y)
	if dir.y == 1:  return Rect2(r.position.x, r.end.y - t, r.size.x, t)
	return Rect2(r.position.x, r.position.y, r.size.x, t)

func _add_room_wall(r: Rect2, col: Color = WALL_COLOR) -> void:
	var cr := ColorRect.new()
	cr.position = r.position
	cr.size = r.size
	cr.color = col
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rooms.add_child(cr)
	var body := StaticBody2D.new()
	body.position = r.position + r.size * 0.5
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = r.size
	cs.shape = shape
	body.add_child(cs)
	_rooms.add_child(body)

# ─── "block" buildings (solid StaticBody2D) ──────────────────────────────────
func _sync_block(b: String, scene: Node) -> void:
	var node = scene.get_node_or_null(ExpansionDefs.outside_node_of(b))
	if node == null:
		return
	var fp: Rect2 = _grid.outside_building_footprint(b)
	var origin: Vector2 = node.position
	var v = node.get_node_or_null("V")
	if v:
		v.offset_left = fp.position.x - origin.x
		v.offset_top = fp.position.y - origin.y
		v.offset_right = fp.end.x - origin.x
		v.offset_bottom = fp.end.y - origin.y
	var c = node.get_node_or_null("C")
	if c and c.shape is RectangleShape2D:
		c.shape.size = fp.size
		c.position = fp.get_center() - origin

# ─── "shell" buildings (brewery walk-in room) ────────────────────────────────
func _sync_shell(b: String, scene: Node) -> void:
	var bld = scene.get_node_or_null(ExpansionDefs.outside_node_of(b))
	if bld == null:
		return
	var fp: Rect2 = _grid.outside_building_footprint(b)
	# 1) Roof.
	var roof = bld.get_node_or_null("Roof")
	if roof:
		roof.offset_left = fp.position.x
		roof.offset_top = fp.position.y
		roof.offset_right = fp.end.x
		roof.offset_bottom = fp.end.y
	# 2) Hide the hardcoded walls (generated perimeter replaces them).
	for wname in ORIGINAL_WALLS:
		var w = bld.get_node_or_null(wname)
		if w:
			w.visible = false
			for ch in w.get_children():
				if ch is CollisionShape2D:
					ch.set_deferred("disabled", true)
	# 3) Regenerate the collision perimeter from the footprint.
	_rebuild_shell(fp)
	# 4) Relocate the entrance door + sidewalk + label to the new south edge — the
	# footprint's, pushed further out by any squares built straight in front of the
	# door (else the trigger sits buried under those squares' solid collision).
	var door_pos: Vector2 = DOOR_BASE + Vector2(0, fp.end.y - BASE_SOUTH_Y)
	if _grid.has_method("outside_entrance_pos"):
		door_pos = _grid.outside_entrance_pos(b)
	var south_delta: float = door_pos.y - DOOR_BASE.y
	var door = bld.get_node_or_null("DoorToInside")
	if door:
		door.position = door_pos
	var side = bld.get_node_or_null("Sidewalk")
	if side:
		side.offset_top = 397.0 + south_delta
		side.offset_bottom = 427.0 + south_delta
	var lbl = bld.get_node_or_null("EnterLbl")
	if lbl:
		lbl.offset_top = 428.0 + south_delta
		lbl.offset_bottom = 446.0 + south_delta

func _rebuild_shell(fp: Rect2) -> void:
	for c in _shell.get_children():
		c.queue_free()
	var l := fp.position.x
	var t := fp.position.y
	var r := fp.end.x
	var b := fp.end.y
	_add_wall(Rect2(l, t, r - l, WALL_T))                       # north
	_add_wall(Rect2(l, t, WALL_T, b - t))                       # west
	_add_span(true, b - WALL_T, WALL_T, l, r, DOOR_GAP_L, DOOR_GAP_R)      # south + door gap
	_add_span(false, r - WALL_T, WALL_T, t, b, SERVICE_GAP_T, SERVICE_GAP_B)  # east + service gap

## Wall along one axis from `a`→`b`, leaving a gap between `gap0` and `gap1`.
func _add_span(horiz: bool, fixed: float, thick: float, a: float, b: float, gap0: float, gap1: float) -> void:
	var s0: float = clampf(gap0, a, b)
	var s1: float = clampf(gap1, a, b)
	if s0 - a > 2.0:
		_add_wall(_axis_rect(horiz, fixed, thick, a, s0))
	if b - s1 > 2.0:
		_add_wall(_axis_rect(horiz, fixed, thick, s1, b))

func _axis_rect(horiz: bool, fixed: float, thick: float, from: float, to: float) -> Rect2:
	if horiz:
		return Rect2(from, fixed, to - from, thick)
	return Rect2(fixed, from, thick, to - from)

func _add_wall(r: Rect2) -> void:
	var cr := ColorRect.new()
	cr.position = r.position
	cr.size = r.size
	cr.color = WALL_COLOR
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shell.add_child(cr)
	var body := StaticBody2D.new()
	body.position = r.position + r.size * 0.5
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = r.size
	cs.shape = shape
	body.add_child(cs)
	_shell.add_child(body)
