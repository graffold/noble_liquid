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

## Which way each end points. 0-3 are the original four (A/B run, C branch):
##   0 = A left,  B right, C down     1 = A left,  B right, C up
##   2 = A up,    B down,  C left     3 = A up,    B down,  C right
## 4-7 are the same with the run reversed, so ANY end can face ANY way
## (user 12-18: "each one of the 3 ends can go on the tank or part"):
##   4 = A right, B left,  C down     5 = A right, B left,  C up
##   6 = A down,  B up,    C left     7 = A down,  B up,    C right
## 1 = branch UP is how a header T hangs under a tank.
@export var orientation: int = 0

## Unit direction of each end [A, B, C] for an orientation.
const ORIENT_DIRS := [
	[Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN],
	[Vector2.LEFT, Vector2.RIGHT, Vector2.UP],
	[Vector2.UP, Vector2.DOWN, Vector2.LEFT],
	[Vector2.UP, Vector2.DOWN, Vector2.RIGHT],
	[Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN],
	[Vector2.RIGHT, Vector2.LEFT, Vector2.UP],
	[Vector2.DOWN, Vector2.UP, Vector2.LEFT],
	[Vector2.DOWN, Vector2.UP, Vector2.RIGHT],
]

func _ready() -> void:
	part_key = "t_fitting"
	super._ready()

func _raw_port_positions() -> Array:
	var run: float = T_BODY_WIDTH / 2.0 + PORT_RADIUS
	var br: float = T_BRANCH_LENGTH + PORT_RADIUS
	var dirs: Array = ORIENT_DIRS[clampi(orientation, 0, ORIENT_DIRS.size() - 1)]
	return [
		(dirs[0] as Vector2) * run,     # Port A (run end)
		(dirs[1] as Vector2) * run,     # Port B (run end)
		(dirs[2] as Vector2) * br,      # Port C (branch)
	]

## The orientations where end `port` (0 A, 1 B, 2 C) faces `dir` — always two:
## the other ends can sit either way round. `pick` (0 / 1) chooses between them
## (the builder's Turn).
static func orientation_facing(port: int, dir: Vector2, pick: int = 0) -> int:
	var want: Vector2 = _cardinal(dir)
	var hits: Array = []
	for o in ORIENT_DIRS.size():
		if (ORIENT_DIRS[o][clampi(port, 0, 2)] as Vector2).is_equal_approx(want):
			hits.append(o)
	if hits.is_empty():
		return 0
	return int(hits[posmod(pick, hits.size())])

static func _cardinal(d: Vector2) -> Vector2:
	if d.length() < 0.001:
		return Vector2.DOWN
	if absf(d.x) >= absf(d.y):
		return Vector2.RIGHT if d.x > 0.0 else Vector2.LEFT
	return Vector2.DOWN if d.y > 0.0 else Vector2.UP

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
