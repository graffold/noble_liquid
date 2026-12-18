# elbow_part.gd — 90° Elbow
# 2 ports arranged at a right angle. Used to change direction of a pathway.
#
# KEY FEATURE: Two elbows can create an "up and over" pathway:
#   Elbow 1 (ground → up)  +  Elbow 2 (up → out horizontally)
#   = an elevated section that players and forklifts can walk under.
#
# When the pathway goes up, everything connected to the elevated section
# turns transparent when the player, forklift, or pallet jack approaches.
#
# Orientation determines which way the elbow faces:
#   0 = inlet left,  outlet up     (ground to up)
#   1 = inlet down,  outlet right  (up to horizontal)
#   2 = inlet right, outlet down   (horizontal to down)
#   3 = inlet up,    outlet left   (down to horizontal)
extends ConnectablePart
class_name ElbowPart

## Which way the elbow faces (0-3, rotates 90° each step)
@export var orientation: int = 0

const ELBOW_SIZE: float = 10.0
const PIPE_THICKNESS: float = 6.0

func _ready() -> void:
	part_key = "elbow_90"
	super._ready()

func _raw_port_positions() -> Array:
	# Port positions rotate with orientation
	match orientation:
		0:  # inlet left, outlet up
			return [
				Vector2(-ELBOW_SIZE - PORT_RADIUS, 0),   # inlet (left)
				Vector2(0, -ELBOW_SIZE - PORT_RADIUS),    # outlet (up)
			]
		1:  # inlet down, outlet right
			return [
				Vector2(0, ELBOW_SIZE + PORT_RADIUS),     # inlet (down)
				Vector2(ELBOW_SIZE + PORT_RADIUS, 0),     # outlet (right)
			]
		2:  # inlet right, outlet down
			return [
				Vector2(ELBOW_SIZE + PORT_RADIUS, 0),     # inlet (right)
				Vector2(0, ELBOW_SIZE + PORT_RADIUS),     # outlet (down)
			]
		3:  # inlet up, outlet left
			return [
				Vector2(0, -ELBOW_SIZE - PORT_RADIUS),    # inlet (up)
				Vector2(-ELBOW_SIZE - PORT_RADIUS, 0),    # outlet (left)
			]
		# 0-3 only make two corner shapes (left+up, right+down); the auto
		# header (HeaderRouter) needs the other two corners as well.
		4:  # inlet left, outlet down
			return [
				Vector2(-ELBOW_SIZE - PORT_RADIUS, 0),    # inlet (left)
				Vector2(0, ELBOW_SIZE + PORT_RADIUS),     # outlet (down)
			]
		5:  # inlet up, outlet right
			return [
				Vector2(0, -ELBOW_SIZE - PORT_RADIUS),    # inlet (up)
				Vector2(ELBOW_SIZE + PORT_RADIUS, 0),     # outlet (right)
			]
	return [Vector2(-ELBOW_SIZE, 0), Vector2(0, -ELBOW_SIZE)]

## Orientation whose two ports point along `a` and `b` (unit grid directions,
## e.g. Vector2.LEFT + Vector2.DOWN). -1 if they aren't a right angle.
static func orientation_for(a: Vector2, b: Vector2) -> int:
	var shapes := {
		0: [Vector2.LEFT, Vector2.UP], 2: [Vector2.RIGHT, Vector2.DOWN],
		4: [Vector2.LEFT, Vector2.DOWN], 5: [Vector2.UP, Vector2.RIGHT],
	}
	for o in shapes:
		var s: Array = shapes[o]
		if (s[0] == a and s[1] == b) or (s[0] == b and s[1] == a):
			return o
	return -1

func _draw_part() -> void:
	var positions = _get_port_positions()
	var p0 = positions[0]
	var p1 = positions[1]

	# Draw the two pipe sections meeting at the corner
	var corner = Vector2.ZERO
	var half_thick = PIPE_THICKNESS / 2.0

	# Pipe from port 0 to corner
	_draw_pipe_segment(p0, corner, half_thick)

	# Pipe from corner to port 1
	_draw_pipe_segment(corner, p1, half_thick)

	# Corner reinforcement (rounded corner piece)
	draw_circle(corner, half_thick + 2, PART_COLOR.lightened(0.05))
	draw_arc(corner, half_thick + 2, 0, TAU, 16, PART_COLOR.darkened(0.2), 1.5)

	# Elevation indicator — if this elbow goes up, show an arrow
	if elevation > 0:
		var arrow_col = Color(0.5, 0.7, 0.9, 0.7 * _current_alpha)
		if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
			Vector2(-3, -ELBOW_SIZE - PORT_RADIUS - 4), "UP",
			HORIZONTAL_ALIGNMENT_CENTER, -1, 7, arrow_col)

func _draw_pipe_segment(from: Vector2, to: Vector2, half_width: float) -> void:
	var dir = (to - from).normalized()
	var perp = Vector2(-dir.y, dir.x)

	var pts = PackedVector2Array([
		from + perp * half_width,
		to + perp * half_width,
		to - perp * half_width,
		from - perp * half_width,
	])
	var cols = PackedColorArray([PART_COLOR, PART_COLOR, PART_COLOR, PART_COLOR])
	draw_polygon(pts, cols)

	# Outline
	for i in range(pts.size()):
		draw_line(pts[i], pts[(i + 1) % pts.size()], PART_COLOR.darkened(0.3), 1.5)

## Cycle through orientations (for placement UI)
func rotate_elbow() -> void:
	orientation = (orientation + 1) % 6
	queue_redraw()

## Mark this elbow as elevating (going up from ground level)
func set_elevated(elev: int) -> void:
	elevation = elev
	queue_redraw()
