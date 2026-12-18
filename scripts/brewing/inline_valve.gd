# inline_valve.gd — Butterfly Valve (inline flow control)
# 2 ports (inline). Player clicks to toggle open/closed.
# When OPEN: flow passes through. When CLOSED: flow is blocked.
#
# Used to control pathways:
#   - Open valve to FMT + open waste out valve → drain bad yeast
#   - Close waste out, open valve to Yeast Keg → collect good yeast
#   - Close all → stop flow entirely
#
# INTERACTION:
#   - LEFT-CLICK to toggle open/closed
#   - Visual handle rotates smoothly between open (straight up) and closed (sideways)
#   - Green glow when flow is actively passing through
#   - Red blocked indicator when closed and flow is trying to reach it
#   - Status label always visible: "OPEN" / "CLOSED"
#
# Draws the same butterfly valve style as the tank valves (two triangles).
extends ConnectablePart
class_name InlineValve

## Old red/green butterfly wedges + "OPEN/CLOSED" text. Off: the shared valve
## badge (red X shut / green handle + ▲ open) shows the state everywhere.
const LEGACY_VALVE_ART := false

const VALVE_BODY_WIDTH: float = 15.0
const VALVE_BODY_HEIGHT: float = 8.0
const TRI_SIZE: float = 5.0
const GAP: float = 2.0

## Smooth handle rotation (radians). 0 = straight up (open), ~0.7 = tilted (closed)
var _handle_angle: float = 0.7   # Start closed
var _target_handle_angle: float = 0.7
const HANDLE_OPEN_ANGLE: float = 0.0
const HANDLE_CLOSED_ANGLE: float = 0.7

## Flow glow animation
var _flow_glow_pulse: float = 0.0
const FLOW_GLOW_SPEED: float = 3.0

func _ready() -> void:
	part_key = "butterfly_valve"
	super._ready()
	# Set initial handle angle based on is_open state
	_handle_angle = HANDLE_OPEN_ANGLE if is_open else HANDLE_CLOSED_ANGLE
	_target_handle_angle = _handle_angle

func _process(delta: float) -> void:
	super._process(delta)

	# Smooth handle rotation
	_target_handle_angle = HANDLE_OPEN_ANGLE if is_open else HANDLE_CLOSED_ANGLE
	if abs(_handle_angle - _target_handle_angle) > 0.01:
		_handle_angle = lerp(_handle_angle, _target_handle_angle, delta * 10.0)
		queue_redraw()

	# Pulse the flow glow when active
	if has_meta("flow_active") and get_meta("flow_active"):
		_flow_glow_pulse += FLOW_GLOW_SPEED * delta
		if _flow_glow_pulse > TAU:
			_flow_glow_pulse -= TAU
		queue_redraw()

## 0 = horizontal run, 1 = upright (e.g. on a tank's drop pipe).
@export var orientation: int = 0

func _raw_port_positions() -> Array:
	var h: float = VALVE_BODY_WIDTH / 2.0 + PORT_RADIUS
	if orientation == 1:
		return [Vector2(0, -h), Vector2(0, h)]
	return [
		Vector2(-h, 0),   # Side A (left)
		Vector2(h, 0),    # Side B (right)
	]

func _flat_rotation() -> float:
	return PI * 0.5 if orientation == 1 else 0.0

func _draw_part() -> void:
	var center = Vector2.ZERO
	# The valve state is shown by the shared badge (ConnectablePart: red X shut, green handle + ▲ open) — the body stays plain, in AND out of a knockout.
	if _ko_quiet() or not LEGACY_VALVE_ART:
		var body := Rect2(-VALVE_BODY_WIDTH / 2.0, -VALVE_BODY_HEIGHT / 2.0, VALVE_BODY_WIDTH, VALVE_BODY_HEIGHT)
		draw_rect(body, PART_COLOR.darkened(0.1), true)
		draw_rect(body, PART_COLOR.darkened(0.3), false, 1.5)
		return
	var is_flow_active: bool = has_meta("flow_active") and get_meta("flow_active")
	var is_flow_blocked: bool = has_meta("flow_blocked") and get_meta("flow_blocked")

	# ── Flow glow (drawn BEHIND everything) ──
	if is_flow_active and is_open:
		var glow_alpha = 0.15 + 0.10 * sin(_flow_glow_pulse)
		var glow_color = Color(0.25, 0.75, 0.40, glow_alpha)
		var glow_rect = Rect2(
			-VALVE_BODY_WIDTH / 2.0 - 4, -VALVE_BODY_HEIGHT / 2.0 - 4,
			VALVE_BODY_WIDTH + 8, VALVE_BODY_HEIGHT + 8
		)
		draw_rect(glow_rect, glow_color, true)
	elif is_flow_blocked and not is_open:
		# Red glow for blocked
		var glow_color = Color(0.70, 0.25, 0.20, 0.15)
		var glow_rect = Rect2(
			-VALVE_BODY_WIDTH / 2.0 - 4, -VALVE_BODY_HEIGHT / 2.0 - 4,
			VALVE_BODY_WIDTH + 8, VALVE_BODY_HEIGHT + 8
		)
		draw_rect(glow_rect, glow_color, true)

	# ── Background pipe section ──
	var pipe_rect = Rect2(
		-VALVE_BODY_WIDTH / 2.0, -VALVE_BODY_HEIGHT / 2.0,
		VALVE_BODY_WIDTH, VALVE_BODY_HEIGHT
	)
	var pipe_color = PART_COLOR.darkened(0.1)
	if is_flow_active and is_open:
		pipe_color = Color(0.35, 0.55, 0.40, 0.9)  # slightly green-tinted
	draw_rect(pipe_rect, pipe_color, true)
	draw_rect(pipe_rect, PART_COLOR.darkened(0.3), false, 1.5)

	# ── Butterfly valve triangles ──
	var col: Color
	var outline_col: Color
	var status_text: String

	if is_open:
		col = VALVE_OPEN_COLOR
		outline_col = VALVE_OPEN_COLOR.darkened(0.3)
		status_text = "OPEN"
		if is_flow_active:
			col = Color(0.30, 0.80, 0.40)  # brighter green when flow is passing
	else:
		col = VALVE_CLOSED_COLOR
		outline_col = VALVE_CLOSED_COLOR.darkened(0.3)
		status_text = "CLOSED"
		if is_flow_blocked:
			col = Color(0.80, 0.25, 0.20)  # brighter red when blocking flow

	# Left triangle (pointing right)
	var left_tri = PackedVector2Array([
		Vector2(center.x - GAP - TRI_SIZE, center.y - TRI_SIZE / 2.0),
		Vector2(center.x - GAP - TRI_SIZE, center.y + TRI_SIZE / 2.0),
		Vector2(center.x - GAP, center.y),
	])
	draw_polygon(left_tri, PackedColorArray([col, col, col]))
	draw_line(left_tri[0], left_tri[1], outline_col, 1.5)
	draw_line(left_tri[1], left_tri[2], outline_col, 1.5)
	draw_line(left_tri[2], left_tri[0], outline_col, 1.5)

	# Right triangle (pointing left)
	var right_tri = PackedVector2Array([
		Vector2(center.x + GAP + TRI_SIZE, center.y - TRI_SIZE / 2.0),
		Vector2(center.x + GAP + TRI_SIZE, center.y + TRI_SIZE / 2.0),
		Vector2(center.x + GAP, center.y),
	])
	draw_polygon(right_tri, PackedColorArray([col, col, col]))
	draw_line(right_tri[0], right_tri[1], outline_col, 1.5)
	draw_line(right_tri[1], right_tri[2], outline_col, 1.5)
	draw_line(right_tri[2], right_tri[0], outline_col, 1.5)

	# ── Handle (smoothly animated rotation) ──
	var handle_base = Vector2(center.x, center.y - TRI_SIZE / 2.0 - 2)
	var handle_length = 6.0
	# Angle 0 = straight up, positive = tilted right
	var handle_dir = Vector2(sin(_handle_angle), -cos(_handle_angle))
	var handle_top = handle_base + handle_dir * handle_length
	draw_line(handle_base, handle_top, outline_col, 2.0)
	draw_circle(handle_top, 2.0, col)
	# Small knob at base
	draw_circle(handle_base, 1.5, outline_col)

	# ── Status label below ──
	var label_color = col.lightened(0.2) * Color(1, 1, 1, _current_alpha)
	if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
		Vector2(-7, VALVE_BODY_HEIGHT / 2.0 + 10), status_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, label_color)

	# ── "Click to toggle" hint when hovered ──
	if _hovered_port < 0 and _click_area:
		# We'll rely on the base class hover detection
		pass

	# ── Blocked X indicator when flow can't pass ──
	if is_flow_blocked and not is_open:
		var x_size = 5.0
		var x_col = Color(0.90, 0.20, 0.15, 0.9)
		draw_line(center + Vector2(-x_size, -x_size), center + Vector2(x_size, x_size), x_col, 2.5)
		draw_line(center + Vector2(x_size, -x_size), center + Vector2(-x_size, x_size), x_col, 2.5)
