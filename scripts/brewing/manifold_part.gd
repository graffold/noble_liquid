# manifold_part.gd — Manifold (multi-outlet distribution header)
# 3ft long horizontal header pipe with 4, 6, 8, or 12 branch outlets.
# 1.5" tri-clamp connections everywhere.
#
# Port 0 = Main Inlet (left ferrule end of the header)
# Port 1 = Pass-through (right ferrule end of the header)
# Ports 2..N+1 = Branch Outlets (coming off the SIDE of the header, downward)
#
# Reference: real brewery manifolds are a horizontal pipe with side-mounted
# branch stubs, each with a tri-clamp ferrule flare at the end.
# Both ends of the header also have ferrules.
#
# Used for cellar loops — connect multiple FMTs/BBTs to a shared
# KO line, CIP line, or racking arm line.
extends ConnectablePart
class_name ManifoldPart

## Number of branch outlets (set by part_key during _ready)
var outlet_count: int = 4

## Visual constants
const MANIFOLD_DRAW_LENGTH: float = 60.0    # 3ft header pipe length in pixels
const HEADER_THICKNESS: float = 7.0         # Main header pipe thickness
const BRANCH_LENGTH: float = 10.0           # How far branch stubs extend down (side)
const BRANCH_THICKNESS: float = 5.0         # Branch stub pipe width
const FERRULE_FLARE: float = 2.0            # Extra width for ferrule flare
const FERRULE_LEN: float = 2.5             # Length of the flared ferrule section

func _ready() -> void:
	outlet_count = 4
	super._ready()

func _raw_port_positions() -> Array:
	var positions: Array = []
	var half_len = MANIFOLD_DRAW_LENGTH / 2.0

	# Port 0: Main Inlet (left ferrule end)
	positions.append(Vector2(-half_len - FERRULE_LEN - PORT_RADIUS, 0))

	# Port 1: Pass-through (right ferrule end)
	positions.append(Vector2(half_len + FERRULE_LEN + PORT_RADIUS, 0))

	# Ports 2..N+1: Branch outlets (evenly spaced, coming off the bottom/side)
	var usable_length = MANIFOLD_DRAW_LENGTH * 0.85  # Leave margin at ends
	var start_x = -usable_length / 2.0
	var spacing = usable_length / max(outlet_count - 1, 1)
	if outlet_count == 1:
		spacing = 0.0

	for i in range(outlet_count):
		var x = start_x + spacing * i
		positions.append(Vector2(x, BRANCH_LENGTH + FERRULE_LEN + PORT_RADIUS))

	return positions

func _draw_part() -> void:
	var half_len = MANIFOLD_DRAW_LENGTH / 2.0
	var half_header = HEADER_THICKNESS / 2.0

	# ── Main header pipe (horizontal) ──
	_draw_pipe_segment(
		Vector2(-half_len, 0),
		Vector2(half_len, 0),
		half_header
	)

	# Highlight line along header (pipe sheen)
	draw_line(
		Vector2(-half_len + 2, -half_header + 2),
		Vector2(half_len - 2, -half_header + 2),
		PART_COLOR.lightened(0.15), 1.0
	)

	# ── Ferrule flares on both ends of header ──
	# Left ferrule (inlet)
	_draw_ferrule_h(Vector2(-half_len, 0), -1)
	# Right ferrule (pass-through)
	_draw_ferrule_h(Vector2(half_len, 0), 1)

	# ── Branch stubs coming off the side (downward) ──
	var usable_length = MANIFOLD_DRAW_LENGTH * 0.85
	var start_x = -usable_length / 2.0
	var spacing = usable_length / max(outlet_count - 1, 1)
	if outlet_count == 1:
		spacing = 0.0
	var half_branch = BRANCH_THICKNESS / 2.0

	for i in range(outlet_count):
		var x = start_x + spacing * i

		# Branch stub pipe going down from header
		_draw_pipe_segment(
			Vector2(x, half_header - 1),
			Vector2(x, BRANCH_LENGTH),
			half_branch
		)

		# Weld ring where branch meets header
		draw_arc(Vector2(x, half_header), half_branch + 1.5,
			0, PI, 10, PART_COLOR.darkened(0.1), 1.5)

		# Ferrule flare at bottom of each branch
		_draw_ferrule_v(Vector2(x, BRANCH_LENGTH), 1)

	# ── Label ──
	var label_text = "MF-%d" % outlet_count
	if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
		Vector2(-half_len + 4, -half_header - 6), label_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.7, 0.68, 0.6, _current_alpha))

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
	for i in range(pts.size()):
		draw_line(pts[i], pts[(i + 1) % pts.size()], PART_COLOR.darkened(0.25), 1.0)

## Horizontal ferrule flare (dir = -1 for left, +1 for right)
func _draw_ferrule_h(center: Vector2, dir: int) -> void:
	var half_pipe = HEADER_THICKNESS / 2.0
	var half_ferrule = half_pipe + FERRULE_FLARE
	var flare_end = center + Vector2(dir * FERRULE_LEN, 0)

	var pts = PackedVector2Array([
		center + Vector2(0, -half_pipe),
		flare_end + Vector2(0, -half_ferrule),
		flare_end + Vector2(0, half_ferrule),
		center + Vector2(0, half_pipe),
	])
	var cols = PackedColorArray([
		PART_COLOR.lightened(0.05), PART_COLOR.lightened(0.12),
		PART_COLOR.lightened(0.12), PART_COLOR.lightened(0.05),
	])
	draw_polygon(pts, cols)
	for i in range(pts.size()):
		draw_line(pts[i], pts[(i + 1) % pts.size()], PART_COLOR.darkened(0.2), 1.0)
	# Ferrule lip
	draw_line(flare_end + Vector2(0, -half_ferrule),
		flare_end + Vector2(0, half_ferrule),
		PART_COLOR.lightened(0.25), 2.0)

## Vertical ferrule flare (dir = +1 for downward)
func _draw_ferrule_v(center: Vector2, dir: int) -> void:
	var half_pipe = BRANCH_THICKNESS / 2.0
	var half_ferrule = half_pipe + FERRULE_FLARE
	var flare_end = center + Vector2(0, dir * FERRULE_LEN)

	var pts = PackedVector2Array([
		center + Vector2(-half_pipe, 0),
		flare_end + Vector2(-half_ferrule, 0),
		flare_end + Vector2(half_ferrule, 0),
		center + Vector2(half_pipe, 0),
	])
	var cols = PackedColorArray([
		PART_COLOR.lightened(0.05), PART_COLOR.lightened(0.12),
		PART_COLOR.lightened(0.12), PART_COLOR.lightened(0.05),
	])
	draw_polygon(pts, cols)
	for i in range(pts.size()):
		draw_line(pts[i], pts[(i + 1) % pts.size()], PART_COLOR.darkened(0.2), 1.0)
	# Ferrule lip
	draw_line(flare_end + Vector2(-half_ferrule, 0),
		flare_end + Vector2(half_ferrule, 0),
		PART_COLOR.lightened(0.25), 2.0)
