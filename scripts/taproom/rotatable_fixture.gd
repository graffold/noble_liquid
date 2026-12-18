extends Node2D
class_name RotatableFixture
## A movable fixture that can also be ROTATED (user 11-09: the glass sink and glass
## storage can be moved and turned). Attached at runtime to the fixture's root node
## (GlassStorage / Dishwasher) by `RotatableFixture.adopt()`.
##
## The root's origin is the PIVOT = the floor point under the footprint centre, so a
## turn spins in place. `facing` = the way the FRONT points (south = toward the
## camera, the default build). VesselMoveManager calls rotate_front_cw() on R / pad Y
## while moving; the art (GlassStorageArt / the sink sprite) listens to
## facing_changed. FixtureMover saves the facing with the position.

signal facing_changed(facing: String)

const ORDER := ["south", "west", "north", "east"]

var facing := "south"
## Floor footprint (game px) when facing south / north; swapped for east / west.
var footprint_ns := Vector2(100, 30)
## True floor size given in footprint_ns (see footprint()) — used by the workshops.
var foreshorten := false
## Walk-up zone size (along the front, out from it) and labels.
var interact_ns := Vector2(120, 44)
var solid_path := ""
var interact_path := ""
var title_path := ""
var hint_path := ""
## Extra lift for labels when the front faces north (the unit's height is in the way).
var north_label_lift := 50.0

## Turn `node` (a plain Node2D fixture root) into a RotatableFixture in place.
static func adopt(node: Node2D, cfg: Dictionary) -> Node2D:
	if node.get_script() != load("res://scripts/taproom/rotatable_fixture.gd"):
		var pos := node.position
		node.set_script(load("res://scripts/taproom/rotatable_fixture.gd"))
		node.position = pos
	for k in cfg:
		node.set(k, cfg[k])
	node.call("apply_facing")
	return node

func rotate_front_cw() -> void:
	set_facing(ORDER[(ORDER.find(facing) + 1) % ORDER.size()])

func set_facing(f: String) -> void:
	if not ORDER.has(f):
		return
	facing = f
	apply_facing()
	facing_changed.emit(f)

func is_sideways() -> bool:
	return facing == "west" or facing == "east"

## Screen footprint. With `foreshorten` set, footprint_ns is the TRUE floor size (both
## axes at 53.33 px/m) and the 30° camera shows depth at half size (sin 30°): facing
## south/north the depth is y×0.5; turned sideways the along-wall length becomes depth.
func footprint() -> Vector2:
	if foreshorten:
		return Vector2(footprint_ns.y, footprint_ns.x * 0.5) if is_sideways() else Vector2(footprint_ns.x, footprint_ns.y * 0.5)
	return Vector2(footprint_ns.y, footprint_ns.x) if is_sideways() else footprint_ns

func front_vec() -> Vector2:
	match facing:
		"west": return Vector2(-1, 0)
		"north": return Vector2(0, -1)
		"east": return Vector2(1, 0)
	return Vector2(0, 1)

## Lay out the hidden footprint rect (VesselMoveManager's ghost + placement), the
## solid body, the walk-up zone and the labels for the current facing.
func apply_facing() -> void:
	var fp := footprint()
	var fv := _use_side()
	var vis := get_node_or_null("Visual") as ColorRect
	if vis:
		vis.size = fp
		vis.position = -fp * 0.5
		vis.visible = false
		vis.set_meta("keep_hidden", true)
	var solid := get_node_or_null(solid_path) as Node2D
	if solid:
		solid.position = Vector2.ZERO
		var col := solid.get_node_or_null("Col") as CollisionShape2D
		if col:
			col.position = Vector2.ZERO
			var r := RectangleShape2D.new()
			r.size = fp
			col.shape = r
	var half_out: float = (fp.y if not is_sideways() else fp.x) * 0.5
	var ia := get_node_or_null(interact_path) as Node2D
	if ia:
		var isz := Vector2(interact_ns.y, interact_ns.x) if is_sideways() else interact_ns
		ia.position = fv * (half_out + interact_ns.y * 0.5 - 6.0)
		var col := ia.get_node_or_null("Col") as CollisionShape2D
		if col:
			col.position = Vector2.ZERO
			var r := RectangleShape2D.new()
			r.size = isz
			col.shape = r
	# labels just outside the front edge (the hint may be a child of the interact zone)
	var lift := north_label_lift if fv.y < -0.5 else 0.0   # labels north of the unit clear its height
	var base: Vector2 = fv * (half_out + 10.0 + lift)
	if is_sideways():
		base += Vector2(0, -8)
	_place_label(get_node_or_null(title_path) as Control, base, 0.0)
	_place_label(get_node_or_null(hint_path) as Control, base, 14.0)

func _place_label(c: Control, base: Vector2, dy: float) -> void:
	if c == null:
		return
	var w: float = c.size.x
	var p: Vector2 = base + Vector2(0, dy)
	if base.x < -1.0:
		p.x -= w                         # labels on the unit's left side
	elif base.x <= 1.0:
		p.x -= w * 0.5                   # above / below: centred
	# the hint may live under the interact zone — convert to its parent's space
	var par := c.get_parent() as Node2D
	if par != null and par != self:
		p -= par.position
	c.position = p

## Inner faces of the shared brewery/taproom room's outer walls.
const ROOM := Rect2(20, 20, 1980, 1180)

## Which side the player uses it from: the front, unless the front is up against a
## wall (e.g. the workshops pushed back to the south wall, user 11-09) — then the
## walk-up zone + labels go on the opposite, room side.
func _use_side() -> Vector2:
	var fv := front_vec()
	if not is_inside_tree():
		return fv
	var fp := footprint()
	var half_out: float = (fp.y if not is_sideways() else fp.x) * 0.5
	var probe: Vector2 = to_global(fv * (half_out + 24.0))   # to_global: may sit in the turned taproom
	if not ROOM.has_point(probe):
		return -fv
	# Inside the walk-in cold box its walls count too (user 11-30: the hop scale's
	# front faced the cooler's south wall with a 34 px gap — too tight for the
	# player, so A/E at the scale did nothing). Need room for the player's body.
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("cold_box_rect"):
		var cold: Rect2 = sg.cold_box_rect()
		if cold.has_point(global_position):
			var clear: Vector2 = to_global(fv * (half_out + PLAYER_CLEARANCE))
			if not cold.has_point(clear):
				return -fv
	return fv

## Body depth the player needs to stand at a fixture's use side (player box ≈ 44 px).
const PLAYER_CLEARANCE := 46.0
