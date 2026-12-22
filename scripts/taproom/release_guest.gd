# release_guest.gd — someone who came for the BOTTLE RELEASE, not for a seat.
# Same look as every taproom customer (CustomerBase), but they walk to a spot in
# the line at the folding table, buy, and go home. ReleaseDay owns and moves them.
extends CustomerBase
class_name ReleaseGuest

enum Step { TO_LINE, IN_LINE, GOING_HOME }

const LINE_SPEED := 95.0

## Units each type would like before price is considered. Flippers always take the
## per-person limit (handled in ReleaseDay.units_wanted).
const DESIRE := {
	CustomerType.WHALE: 4.0,
	CustomerType.COLLECTOR: 2.0,
	CustomerType.ENTHUSIAST: 2.0,
	CustomerType.REGULAR: 1.5,
	CustomerType.TOURIST: 1.0,
	CustomerType.CASUAL_DRINKER: 1.0,
}
## How much an over-the-odds price puts them off (1 = 50% too dear → half walk).
const PRICE_SENSE := {
	CustomerType.WHALE: 0.35,
	CustomerType.COLLECTOR: 0.5,
	CustomerType.ENTHUSIAST: 0.8,
	CustomerType.REGULAR: 1.0,
	CustomerType.TOURIST: 1.0,
	CustomerType.CASUAL_DRINKER: 1.4,
	CustomerType.FLIPPER: 1.2,      # no profit, no point
}

var step: int = Step.TO_LINE
var wants := -1                 # units they ask for; -1 = not at the table yet
var bought := 0
var queue: ReleaseLine = null
var line_d := 0.0               # how far from the table, along the line
var spot_d := 0.0               # where in the line they should be
var _path: Array = []           # world points still to walk on the way home

func _ready() -> void:
	super()
	# Not a seat / pint customer: keep the serve and to-go systems off them.
	remove_from_group("customers")
	remove_from_group("pad_y_target")
	add_to_group("release_guests")
	if patience_bar:
		patience_bar.visible = false

## Come in at the door and follow the line to a spot in it.
func join_line(q: ReleaseLine, spot: float) -> void:
	queue = q
	step = Step.TO_LINE
	line_d = q.total()
	spot_d = spot
	global_position = q.point_at(line_d)

## The line moved up.
func move_to_spot(spot: float) -> void:
	spot_d = spot

func go_home(line: String = "") -> void:
	step = Step.GOING_HOME
	if line != "":
		_show_speech(line)
	else:
		_hide_speech()
	_path = Array(queue.route(global_position, queue.door()))

func at_spot() -> bool:
	return step == Step.IN_LINE and line_d <= spot_d

func say(line: String) -> void:
	_show_speech(line)

func _process(delta: float) -> void:
	_face_view()
	if step != Step.GOING_HOME:
		if queue == null or not is_instance_valid(queue):
			return
		line_d = move_toward(line_d, spot_d, LINE_SPEED * delta)
		global_position = queue.point_at(line_d)
		if line_d <= spot_d:
			step = Step.IN_LINE
		return
	var left := LINE_SPEED * delta
	while left > 0.0 and not _path.is_empty():
		var target: Vector2 = _path[0]
		var d := global_position.distance_to(target)
		global_position = global_position.move_toward(target, left)
		left -= d
		if left >= 0.0:
			_path.pop_front()
	if _path.is_empty():
		queue_free()

## Clicks / pad Y never open the pint picker on a release guest.
func _input(_event: InputEvent) -> void:
	pass

func pad_y_range() -> float:
	return 0.0
