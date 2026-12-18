# t_fitting.gd — T-Fitting (3-way splitter/merger)
# Has 3 ports arranged in a T shape:
#   Port A (left)  — straight through
#   Port B (right) — straight through
#   Port C (bottom) — branch off
#
# Example: Port A → FMT bottom cone, Port B → Yeast Keg, Port C → Waste Out valve
# Player opens valve to FMT, opens waste out valve → bad yeast drains.
# Then closes waste out, opens yeast keg valve → good yeast flows to keg.
extends ConnectablePart
class_name TFitting

const T_BODY_WIDTH: float = 20.0
const T_BODY_HEIGHT: float = 7.0
const T_BRANCH_LENGTH: float = 10.0

## Which way the branch (port C) points. The run (A/B) is horizontal for 0/1,
## vertical for 2/3. 1 = branch UP is how a header T hangs under a tank.
##   0 = branch down   1 = branch up   2 = branch left   3 = branch right
@export var orientation: int = 0

func _ready() -> void:
	part_key = "t_fitting"
	super._ready()

func _raw_port_positions() -> Array:
	var run: float = T_BODY_WIDTH / 2.0 + PORT_RADIUS
	var br: float = T_BRANCH_LENGTH + PORT_RADIUS
	match orientation:
		1:
			return [Vector2(-run, 0), Vector2(run, 0), Vector2(0, -br)]
		2:
			return [Vector2(0, -run), Vector2(0, run), Vector2(-br, 0)]
		3:
			return [Vector2(0, -run), Vector2(0, run), Vector2(br, 0)]
	return [
		Vector2(-run, 0),     # Port A (left)
		Vector2(run, 0),      # Port B (right)
		Vector2(0, br),       # Port C (branch, down)
	]

func _draw_part() -> void:
	if orientation != 0:
		# Flat fallback (headless / before the toon bake): a stub per port.
		var c := PART_COLOR
		for p in _get_port_positions():
			draw_line(Vector2.ZERO, p, c, T_BODY_HEIGHT)
		draw_circle(Vector2.ZERO, T_BODY_HEIGHT / 2.0 + 2, c.lightened(0.1))
		return
	# Horizontal bar (A to B)
	var h_rect = Rect2(
		-T_BODY_WIDTH / 2.0, -T_BODY_HEIGHT / 2.0,
		T_BODY_WIDTH, T_BODY_HEIGHT
	)
	draw_rect(h_rect, PART_COLOR, true)
	draw_rect(h_rect, PART_COLOR.darkened(0.3), false, 1.5)

	# Vertical branch (down from center)
	var v_rect = Rect2(
		-T_BODY_HEIGHT / 2.0, 0,
		T_BODY_HEIGHT, T_BRANCH_LENGTH
	)
	draw_rect(v_rect, PART_COLOR, true)
	draw_rect(v_rect, PART_COLOR.darkened(0.3), false, 1.5)

	# Junction circle in the center (reinforcement ring)
	draw_circle(Vector2.ZERO, T_BODY_HEIGHT / 2.0 + 2, PART_COLOR.lightened(0.1))
	draw_arc(Vector2.ZERO, T_BODY_HEIGHT / 2.0 + 2, 0, TAU, 16, PART_COLOR.darkened(0.2), 1.5)

	# Label
	if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
		Vector2(-3, -T_BODY_HEIGHT / 2.0 - 2), "T",
		HORIZONTAL_ALIGNMENT_CENTER, -1, 8, Color(0.7, 0.68, 0.6, _current_alpha))
