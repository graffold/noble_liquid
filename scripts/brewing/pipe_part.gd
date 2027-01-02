# pipe_part.gd — Straight stainless pipe sections (3ft, 6ft, 9ft)
# 1.5" diameter with tri-clamp ends on both sides.
# These are rigid pipes (not flexible hoses) — works like a hose but overhead-routable.
#
# Player is 6ft tall, so:
#   3ft pipe — short run between fittings, under-tank connections
#   6ft pipe — player-height vertical runs
#   9ft pipe — tall enough to route hoses overhead (3ft clearance above player)
#
# Orientation:
#   0 = horizontal (left to right)
#   1 = vertical (top to bottom)
extends ConnectablePart
class_name PipePart

## Pipe length in feet (set by part_key during _ready)
var pipe_length_ft: int = 3

## Visual pixels per foot for drawing
const PIXELS_PER_FOOT: float = 6.0
const PIPE_DRAW_THICKNESS: float = 6.0

## Orientation: 0 = horizontal, 1 = vertical
@export var orientation: int = 0

## > 0 = an auto-laid run (HeaderRouter) exactly this many px port-to-port,
## whatever the stock length. Its flow length is length_ft_override. Saved.
var span_px: float = 0.0

## Port-to-port span of the stock-length pipe art used to draw long runs.
const SPAN_REF_PX := 40.0
## Ends of the stock art kept unstretched (ferrule + a bit of pipe).
const SPAN_END_KEEP := 8.0

func _ready() -> void:
	# Determine length from key
	match part_key:
		"pipe_3ft":
			pipe_length_ft = 3
		"pipe_6ft":
			pipe_length_ft = 6
		"pipe_9ft":
			pipe_length_ft = 9
	super._ready()

func _raw_port_positions() -> Array:
	var half_len = (pipe_length_ft * PIXELS_PER_FOOT) / 2.0
	if orientation == 0:
		# Horizontal
		return [
			Vector2(-half_len - PORT_RADIUS, 0),   # End A (left)
			Vector2(half_len + PORT_RADIUS, 0),    # End B (right)
		]
	else:
		# Vertical
		return [
			Vector2(0, -half_len - PORT_RADIUS),   # End A (top)
			Vector2(0, half_len + PORT_RADIUS),    # End B (bottom)
		]

func _get_port_positions() -> Array:
	if span_px <= 0.0:
		return super._get_port_positions()
	var h: float = span_px * 0.5
	if orientation == 0:
		return [Vector2(-h, 0), Vector2(h, 0)]
	return [Vector2(0, -h), Vector2(0, h)]

func _draw_part() -> void:
	var half_len = (pipe_length_ft * PIXELS_PER_FOOT) / 2.0
	if span_px > 0.0:
		half_len = maxf(span_px * 0.5 - PORT_RADIUS, 1.0)
	var half_thick = PIPE_DRAW_THICKNESS / 2.0

	if orientation == 0:
		# Horizontal pipe
		var pipe_rect = Rect2(-half_len, -half_thick, half_len * 2.0, PIPE_DRAW_THICKNESS)
		draw_rect(pipe_rect, PART_COLOR, true)
		draw_rect(pipe_rect, PART_COLOR.darkened(0.3), false, 1.5)

		# Tri-clamp ferrule rings at each end
		_draw_ferrule(Vector2(-half_len, 0), true)
		_draw_ferrule(Vector2(half_len, 0), true)

		# Center line detail (weld seam look)
		draw_line(Vector2(-half_len + 4, 0), Vector2(half_len - 4, 0),
			PART_COLOR.lightened(0.15), 1.0)
	else:
		# Vertical pipe
		var pipe_rect = Rect2(-half_thick, -half_len, PIPE_DRAW_THICKNESS, half_len * 2.0)
		draw_rect(pipe_rect, PART_COLOR, true)
		draw_rect(pipe_rect, PART_COLOR.darkened(0.3), false, 1.5)

		# Tri-clamp ferrule rings at each end
		_draw_ferrule(Vector2(0, -half_len), false)
		_draw_ferrule(Vector2(0, half_len), false)

		# Center line detail
		draw_line(Vector2(0, -half_len + 4), Vector2(0, half_len - 4),
			PART_COLOR.lightened(0.15), 1.0)

	# Length label
	var label_text = "%dft" % pipe_length_ft
	if span_px > 0.0:
		label_text = "%.0fft" % maxf(length_ft_override, 0.5)
	var label_pos: Vector2
	if orientation == 0:
		label_pos = Vector2(-8, -half_thick - 6)
	else:
		label_pos = Vector2(half_thick + 4, 4)
	if not _ko_quiet(): draw_string(ThemeDB.fallback_font, label_pos, label_text,
		HORIZONTAL_ALIGNMENT_CENTER, -1, 9, Color(0.7, 0.68, 0.6, _current_alpha))

	# Height indicator for 9ft pipes (overhead routing)
	if pipe_length_ft == 9 and orientation == 1:
		var arrow_col = Color(0.5, 0.7, 0.9, 0.7 * _current_alpha)
		if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
			Vector2(-16, -half_len - PORT_RADIUS - 8), "OVERHEAD",
			HORIZONTAL_ALIGNMENT_CENTER, -1, 8, arrow_col)

func _draw_ferrule(pos: Vector2, is_horizontal: bool) -> void:
	## Draw a small tri-clamp ferrule ring at the given position
	var ring_size = PIPE_DRAW_THICKNESS / 2.0 + 3
	if is_horizontal:
		draw_line(pos + Vector2(0, -ring_size), pos + Vector2(0, ring_size),
			PART_COLOR.lightened(0.2), 2.5)
	else:
		draw_line(pos + Vector2(-ring_size, 0), pos + Vector2(ring_size, 0),
			PART_COLOR.lightened(0.2), 2.5)

## Long auto-laid runs: baking the whole run would need a huge texture, so bake
## a stock SPAN_REF_PX pipe once and draw it 3-sliced — both ferrule ends as
## baked, the plain middle stretched along the pipe.
func _draw_toon_body() -> bool:
	if span_px <= SPAN_REF_PX:
		return super._draw_toon_body()
	var horiz: bool = orientation == 0
	var r: float = SPAN_REF_PX * 0.5
	var ref_ports: Array = [Vector2(-r, 0), Vector2(r, 0)] if horiz else [Vector2(0, -r), Vector2(0, r)]
	var art: Dictionary = PartArtBaker.request(part_key, ref_ports, "", _art_extra(), queue_redraw)
	if art.is_empty():
		return false
	var tex: Texture2D = art["tex"]
	var h: float = art["half"]
	var k: float = float(tex.get_width()) / (h * 2.0)    # texture px per screen px
	var s: float = span_px * 0.5
	var cut: float = r - SPAN_END_KEEP                   # ref art: |x| > cut = an end
	# [ref screen range] → [target screen range] along the pipe axis
	var slices: Array = [
		[-h, -cut, -s - (h - r), -s + SPAN_END_KEEP],
		[-cut, cut, -s + SPAN_END_KEEP, s - SPAN_END_KEEP],
		[cut, h, s - SPAN_END_KEEP, s + (h - r)],
	]
	draw_set_transform_matrix(get_global_transform().affine_inverse() * Transform2D(0.0, global_position))
	for sl in slices:
		var a0: float = sl[0]
		var a1: float = sl[1]
		var b0: float = sl[2]
		var b1: float = sl[3]
		var src: Rect2
		var dst: Rect2
		if horiz:
			src = Rect2((a0 + h) * k, 0.0, (a1 - a0) * k, h * 2.0 * k)
			dst = Rect2(b0, -h, b1 - b0, h * 2.0)
		else:
			src = Rect2(0.0, (a0 + h) * k, h * 2.0 * k, (a1 - a0) * k)
			dst = Rect2(-h, b0, h * 2.0, b1 - b0)
		draw_texture_rect_region(tex, dst, src)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	return true

## Cycle between horizontal and vertical orientation
func rotate_pipe() -> void:
	orientation = (orientation + 1) % 2
	queue_redraw()
