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

## Seconds each type will stand in line before giving up.
const PATIENCE := {
	CustomerType.WHALE: 150.0,
	CustomerType.COLLECTOR: 135.0,
	CustomerType.ENTHUSIAST: 120.0,
	CustomerType.REGULAR: 112.0,
	CustomerType.CASUAL_DRINKER: 90.0,
	CustomerType.TOURIST: 75.0,
	CustomerType.FLIPPER: 60.0,
}

var step: int = Step.TO_LINE
var wants := -1                 # units they ask for; -1 = not at the table yet
var bought := 0
var came_at := 0.0              # when they turned up (seconds from opening)
var patience := 0.0             # seconds of waiting left in them
var full_patience := 1.0
var perks := {}                 # nice things about the line they've already enjoyed
var drinks := 0
var extra := 0                  # bottles the drinks talked them into
var next_offer := 0.0
var _react_t := 0.0
var queue: ReleaseLine = null
var line_d := 0.0               # how far from the table, along the line
var spot_d := 0.0               # where in the line they should be
var to_bar := false             # turned away by the sign: having a pint instead
var _detour: Array = []         # points to walk to get back onto a line that moved
var _path: Array = []           # world points still to walk on the way home

func _ready() -> void:
	super()
	# Not a seat / pint customer: keep the serve and to-go systems off them.
	remove_from_group("customers")
	remove_from_group("pad_y_target")
	add_to_group("release_guests")
	full_patience = float(PATIENCE.get(customer_type, 100.0))
	patience = full_patience
	if patience_bar:
		patience_bar.visible = false

## Come in at the door and follow the line to a spot in it.
func join_line(q: ReleaseLine, spot: float) -> void:
	queue = q
	step = Step.TO_LINE
	line_d = q.total()
	spot_d = spot
	global_position = q.point_at(line_d)
	q.path_changed.connect(_on_path_changed)

## The belts moved: walk over to the nearest bit of the new line that's still behind
## (or at) our place in it, then carry on along it.
func _on_path_changed() -> void:
	if step == Step.GOING_HOME:
		return
	if _detour.is_empty() and queue.point_at(line_d).distance_to(global_position) < 2.0:
		return
	var best := minf(spot_d, queue.total())
	var best_gap := INF
	var at := best
	while at <= queue.total():
		var gap := queue.point_at(at).distance_to(global_position)
		if gap < best_gap:
			best_gap = gap
			best = at
		at += 12.0
	line_d = best
	step = Step.TO_LINE
	var to := queue.point_at(best)
	_detour = [to] if best_gap < 48.0 else Array(queue.route(global_position, to))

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

## Something about the line cheered them up. Each thing works once.
func boost(kind: String, share: float) -> bool:
	if perks.has(kind):
		return false
	perks[kind] = true
	patience += full_patience * share
	return true

## Time passes in line (`rate` > 1 = worse). False once they've had enough.
func wait(secs: float, rate: float = 1.0) -> bool:
	patience -= secs * rate
	return patience > 0.0

## A quick remark. Never talks over the order they're giving at the table.
func react(line: String) -> void:
	if wants < 0:
		_show_speech(line)
		_react_t = 2.0

func say(line: String) -> void:
	_show_speech(line)

func _process(delta: float) -> void:
	_face_view()
	if _react_t > 0.0:
		_react_t -= delta
		if _react_t <= 0.0 and wants < 0 and step != Step.GOING_HOME:
			_hide_speech()
	if patience_bar:
		var left_share := patience / full_patience
		patience_bar.visible = step != Step.GOING_HOME and left_share < 0.6
		patience_bar.value = clampf(left_share, 0.0, 1.0) * 100.0
		patience_bar.modulate = Color(0.9, 0.2, 0.2) if left_share < 0.3 else Color(0.95, 0.80, 0.1)
	if step != Step.GOING_HOME:
		if queue == null or not is_instance_valid(queue):
			return
		if not _detour.is_empty():
			_walk(_detour, delta)
			return
		line_d = move_toward(line_d, spot_d, LINE_SPEED * delta)
		global_position = queue.point_at(line_d)
		if line_d <= spot_d:
			step = Step.IN_LINE
		return
	_walk(_path, delta)
	if _path.is_empty():
		if to_bar:
			var rd = get_tree().get_first_node_in_group("release_day")
			if rd != null:
				rd.to_taproom(customer_type)
		queue_free()

func _walk(path: Array, delta: float) -> void:
	var left := LINE_SPEED * delta
	while left > 0.0 and not path.is_empty():
		var target: Vector2 = path[0]
		var d := global_position.distance_to(target)
		global_position = global_position.move_toward(target, left)
		left -= d
		if left >= 0.0:
			path.pop_front()

## Clicks / pad Y never open the pint picker on a release guest.
func _input(_event: InputEvent) -> void:
	pass

func pad_y_range() -> float:
	return 0.0
