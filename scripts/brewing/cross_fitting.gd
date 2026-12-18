# cross_fitting.gd — Cross Fitting (4-way splitter/merger)
# Has 4 ports arranged in a + shape:
#   Port A (north/up)
#   Port B (east/right)
#   Port C (south/down)
#   Port D (west/left)
#
# Looks like two pipes crossing through each other — round pipe body
# with flared tri-clamp ferrule ends on all 4 exits.
# Reference: standard 1.5" sanitary stainless cross fitting.
extends ConnectablePart
class_name CrossFitting

const CROSS_ARM_LENGTH: float = 11.0
const PIPE_THICKNESS: float = 6.0
const FERRULE_WIDTH: float = 8.0      # Flared ferrule end is wider than pipe
const FERRULE_LEN: float = 2.5        # How long the flared section is

func _ready() -> void:
	part_key = "cross_fitting"
	super._ready()

func _raw_port_positions() -> Array:
	return [
		Vector2(0, -CROSS_ARM_LENGTH - PORT_RADIUS),    # Port A (north)
		Vector2(CROSS_ARM_LENGTH + PORT_RADIUS, 0),     # Port B (east)
		Vector2(0, CROSS_ARM_LENGTH + PORT_RADIUS),     # Port C (south)
		Vector2(-CROSS_ARM_LENGTH - PORT_RADIUS, 0),    # Port D (west)
	]

func _draw_part() -> void:
	var half_pipe = PIPE_THICKNESS / 2.0
	var _half_ferrule = FERRULE_WIDTH / 2.0

	# ── Pipe body: two crossing pipe segments ──

	# Horizontal pipe (west to east)
	_draw_pipe_segment(
		Vector2(-CROSS_ARM_LENGTH, 0),
		Vector2(CROSS_ARM_LENGTH, 0),
		half_pipe
	)

	# Vertical pipe (north to south)
	_draw_pipe_segment(
		Vector2(0, -CROSS_ARM_LENGTH),
		Vector2(0, CROSS_ARM_LENGTH),
		half_pipe
	)

	# ── Center junction: rounded weld bulge where pipes meet ──
	draw_circle(Vector2.ZERO, half_pipe + 2, PART_COLOR.lightened(0.08))
	draw_arc(Vector2.ZERO, half_pipe + 2, 0, TAU, 20, PART_COLOR.darkened(0.15), 1.5)

	# ── Tri-clamp ferrule flares on each end ──
	# North ferrule
	_draw_ferrule_vertical(Vector2(0, -CROSS_ARM_LENGTH), -1)
	# South ferrule
	_draw_ferrule_vertical(Vector2(0, CROSS_ARM_LENGTH), 1)
	# East ferrule
	_draw_ferrule_horizontal(Vector2(CROSS_ARM_LENGTH, 0), 1)
	# West ferrule
	_draw_ferrule_horizontal(Vector2(-CROSS_ARM_LENGTH, 0), -1)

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

	# Subtle highlight line along the top edge (pipe sheen)
	draw_line(from + perp * (half_width - 1), to + perp * (half_width - 1),
		PART_COLOR.lightened(0.15), 1.0)

	# Outline
	for i in range(pts.size()):
		draw_line(pts[i], pts[(i + 1) % pts.size()], PART_COLOR.darkened(0.25), 1.0)

## Draw a flared ferrule end on a vertical arm (dir = -1 for north, +1 for south)
func _draw_ferrule_vertical(center: Vector2, dir: int) -> void:
	var half_pipe = PIPE_THICKNESS / 2.0
	var half_ferrule = FERRULE_WIDTH / 2.0
	var flare_start = center
	var flare_end = center + Vector2(0, dir * FERRULE_LEN)

	# Trapezoidal flare: pipe width → ferrule width
	var pts = PackedVector2Array([
		flare_start + Vector2(-half_pipe, 0),
		flare_end + Vector2(-half_ferrule, 0),
		flare_end + Vector2(half_ferrule, 0),
		flare_start + Vector2(half_pipe, 0),
	])
	var cols = PackedColorArray([
		PART_COLOR.lightened(0.05), PART_COLOR.lightened(0.12),
		PART_COLOR.lightened(0.12), PART_COLOR.lightened(0.05),
	])
	draw_polygon(pts, cols)
	for i in range(pts.size()):
		draw_line(pts[i], pts[(i + 1) % pts.size()], PART_COLOR.darkened(0.2), 1.0)

	# Ferrule lip ring
	draw_line(flare_end + Vector2(-half_ferrule, 0),
		flare_end + Vector2(half_ferrule, 0),
		PART_COLOR.lightened(0.25), 2.0)

## Draw a flared ferrule end on a horizontal arm (dir = -1 for west, +1 for east)
func _draw_ferrule_horizontal(center: Vector2, dir: int) -> void:
	var half_pipe = PIPE_THICKNESS / 2.0
	var half_ferrule = FERRULE_WIDTH / 2.0
	var flare_start = center
	var flare_end = center + Vector2(dir * FERRULE_LEN, 0)

	# Trapezoidal flare: pipe width → ferrule width
	var pts = PackedVector2Array([
		flare_start + Vector2(0, -half_pipe),
		flare_end + Vector2(0, -half_ferrule),
		flare_end + Vector2(0, half_ferrule),
		flare_start + Vector2(0, half_pipe),
	])
	var cols = PackedColorArray([
		PART_COLOR.lightened(0.05), PART_COLOR.lightened(0.12),
		PART_COLOR.lightened(0.12), PART_COLOR.lightened(0.05),
	])
	draw_polygon(pts, cols)
	for i in range(pts.size()):
		draw_line(pts[i], pts[(i + 1) % pts.size()], PART_COLOR.darkened(0.2), 1.0)

	# Ferrule lip ring
	draw_line(flare_end + Vector2(0, -half_ferrule),
		flare_end + Vector2(0, half_ferrule),
		PART_COLOR.lightened(0.25), 2.0)
