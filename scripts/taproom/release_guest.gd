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
var _path: Array = []           # world points still to walk

func _ready() -> void:
	super()
	# Not a seat / pint customer: keep the serve and to-go systems off them.
	remove_from_group("customers")
	remove_from_group("pad_y_target")
	add_to_group("release_guests")
	if patience_bar:
		patience_bar.visible = false

## Walk in from the door to a spot in the line.
func join_line(spot: Vector2, home: Vector2) -> void:
	_exit_pos = home
	step = Step.TO_LINE
	_path = _plan_route(global_position, spot)

## The line moved up.
func move_to_spot(spot: Vector2) -> void:
	if step == Step.TO_LINE and _path.size() > 1:
		_path[_path.size() - 1] = spot
	elif step != Step.GOING_HOME:
		_path = [spot]

func go_home(line: String = "") -> void:
	step = Step.GOING_HOME
	if line != "":
		_show_speech(line)
	else:
		_hide_speech()
	_path = [_exit_pos]
	for r in _avoid_rects():
		var rr: Rect2 = r
		if _segment_hits_rect(global_position, _exit_pos, rr):
			_path.push_front(Vector2(rr.end.x if _exit_pos.x >= rr.get_center().x else rr.position.x, rr.end.y))

func at_spot() -> bool:
	return step == Step.IN_LINE and _path.is_empty()

func say(line: String) -> void:
	_show_speech(line)

func _process(delta: float) -> void:
	_face_view()
	if _path.is_empty():
		return
	var target: Vector2 = _path[0]
	global_position = global_position.move_toward(target, LINE_SPEED * delta)
	if global_position.distance_to(target) > 1.0:
		return
	_path.pop_front()
	if not _path.is_empty():
		return
	if step == Step.GOING_HOME:
		queue_free()
	else:
		step = Step.IN_LINE

## Clicks / pad Y never open the pint picker on a release guest.
func _input(_event: InputEvent) -> void:
	pass

func pad_y_range() -> float:
	return 0.0
