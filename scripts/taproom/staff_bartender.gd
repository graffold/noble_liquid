# staff_bartender.gd — a hired bartender working the taproom on a bottle release day, so
# the player can stand at the folding table.
#
# They do the job for real: walk to a tap, pour from the keg that's on it into a clean
# glass, and carry it to whoever has waited longest. Tips are theirs. With nobody
# waiting they pick up empties and wash glasses. Lives in the taproom's ROOM frame
# (ReleaseDay adds it to TaproomSession), so it goes away at closing.
extends Node2D
class_name StaffBartender

const SPEED := 150.0
const HOME := Vector2(1700, 165)       # behind the bar
const BEHIND_Y := 165.0
const BAR := Rect2(1350, 215, 500, 30)
const AROUND_X := 1885.0               # the open end of the bar
const FLOOR_Y := 292.0
const CARRY := 4
const TAP_REACH := 62.0                # stand this far in front of a tap
const POUR_SLOW := 3.6                 # seconds a pint: brand new …
const POUR_FAST := 1.8                 # … to a master
const WASH_SECS := 5.0
const KEG_SECS := 8.0
const TEMP_CUT := 0.5                  # a temp's share of every pint

var emp: Employee = null
var _path: Array = []                  # room points still to walk
var _busy := 0.0                       # seconds left on pouring / washing
var _then := Callable()                # what happens once they've arrived and finished
var _target: Node = null               # who the pints are for
var _pints: Array = []
var _told := ""
var _say: Label = null

## Whoever tends bar today: a bartender, or someone on front of house this week, who
## isn't busy showing the release line around. Null when there's nobody.
static func pick(tree: SceneTree) -> Employee:
	var sr = tree.root.get_node_or_null("StaffRoster")
	var tes = tree.root.get_node_or_null("TaproomEventsState")
	var guide := ""
	if tes and not bool(tes.bottle_release.get("done", false)):
		guide = str(tes.bottle_release.get("guide", ""))
	var best: Employee = null
	for e: Employee in (sr.bartenders() if sr else []):
		if e.id != guide and (best == null or e.skill_in("draft_service") > best.skill_in("draft_service")):
			best = e
	return best

func setup(e: Employee) -> void:
	emp = e
	name = "StaffBartender"
	position = HOME
	z_index = 2
	add_child(ReleaseGuide.body_for(e))
	_say = ReleaseGuide.name_tag(e.employee_name)
	add_child(_say)

func _process(delta: float) -> void:
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		global_rotation = float(tv.angle)
	var step := SPEED * delta
	while step > 0.0 and not _path.is_empty():
		var to: Vector2 = _path[0]
		var d := position.distance_to(to)
		position = position.move_toward(to, step)
		step -= d
		if step >= 0.0:
			_path.pop_front()
	if not _path.is_empty():
		return
	if _busy > 0.0:
		_busy -= delta
		return
	if _then.is_valid():
		var act := _then
		_then = Callable()
		act.call()
		return
	_next_job()

func _do(to: Vector2, secs: float, act: Callable) -> void:
	_path = route(position, to)
	_busy = secs
	_then = act

## Round the end of the bar, never through it.
static func route(from: Vector2, to: Vector2) -> Array:
	if (from.y < BAR.position.y) == (to.y < BAR.position.y):
		return [to]
	var inside := Vector2(AROUND_X, BEHIND_Y)
	var outside := Vector2(AROUND_X, FLOOR_Y)
	return [inside, outside, to] if from.y < BAR.position.y else [outside, inside, to]

# ── What next ────────────────────────────────────────────────────────────────

func _next_job() -> void:
	var om = get_node_or_null("/root/OrderManager")
	var fi = get_node_or_null("/root/FloorInventory")
	if om == null or fi == null:
		return
	# Whoever is closest to giving up goes first.
	var waiting: Array = om.get_active_orders()
	waiting.sort_custom(func(a, b): return a["customer"].remaining_patience() < b["customer"].remaining_patience())
	if waiting.is_empty():
		if fi.total_dirty_glasses() > 0 or not fi.loose_glasses.is_empty():
			_do(HOME, WASH_SECS, func(): fi.staff_tidy_glasses())
		elif position.distance_to(HOME) > 1.0:
			_path = route(position, HOME)
		return
	var order: Dictionary = waiting[0]
	var tap := best_tap(str(order["beer_style"]))
	if tap == null:
		var keg = spare_keg()
		if keg != null:
			_do(HOME, KEG_SECS, _change_keg.bind(keg))
		else:
			_tell("We're out of beer for the taproom! Got a full keg anywhere?")
		return
	if tap._glass_options_for(null, "").is_empty():
		if fi.total_dirty_glasses() > 0 or not fi.loose_glasses.is_empty():
			_do(HOME, WASH_SECS, func(): fi.staff_tidy_glasses())
		else:
			_tell("We're out of glasses!")
		return
	_told = ""
	_target = order["customer"]
	_pints.clear()
	_go_pour(tap, mini(CARRY, maxi(1, (order["party_unserved"] as Array).size())))

func _go_pour(tap: Node2D, left: int) -> void:
	var room := get_parent() as Node2D
	var at := room.to_local(tap.global_position) + Vector2(0, TAP_REACH)
	var skill: float = clampf(emp.skill_in("draft_service") / 100.0, 0.0, 1.0)
	_do(at, lerpf(POUR_SLOW, POUR_FAST, skill), func():
		if is_instance_valid(tap):
			var pint: Dictionary = tap.staff_pour("perfect" if randf() < lerpf(0.6, 0.98, skill) else "underpour")
			if not pint.is_empty():
				_pints.append(pint)
				if left > 1:
					_go_pour(tap, left - 1)
					return
		_carry_out())

func _carry_out() -> void:
	if _pints.is_empty():
		return
	if not is_instance_valid(_target):
		_put_down()
		return
	var at: Vector2 = (get_parent() as Node2D).to_local((_target as Node2D).global_position)
	# Bar stools are served over the bar; everyone else gets it brought to them.
	if BAR.grow_individual(0, 0, 0, 45).has_point(at):
		at = Vector2(at.x, BEHIND_Y)
	else:
		at += Vector2(0, -30) if at.y > FLOOR_Y else Vector2.ZERO
	_do(at, 0.3, _hand_over)

func _hand_over() -> void:
	var om = get_node_or_null("/root/OrderManager")
	while not _pints.is_empty() and is_instance_valid(_target) and om.serve_by_staff(_target, _pints[0], TEMP_CUT if emp.id == "release_temp" else 0.0):
		_pints.pop_front()
	_put_down()

## Called away (to show the line around, say).
func leave() -> void:
	_put_down()
	queue_free()

## They left, or you got there first: the spare pints wait on the bar for the next person.
func _put_down() -> void:
	var om = get_node_or_null("/root/OrderManager")
	for p in _pints:
		if om.bar_is_full():
			get_node("/root/FloorInventory").soil_glass(str(p["glass_id"]))
		else:
			om.stage_pint(p)
	_pints.clear()

## Every tap's dry: hook up a full keg from the building.
func _change_keg(keg) -> void:
	var tls = get_node_or_null("/root/TapLineState")
	if not is_instance_valid(keg) or keg.is_on_tap or keg.is_being_carried:
		return
	for t in get_tree().get_nodes_in_group("tap_handles"):
		if t.get("bb_container") or not t.get("back_bar") or t.tap_slot == null or (tls and tls.is_offline(String(t.name))):
			continue
		if t.tap_slot.connected_keg != null:
			t.tap_slot.eject_keg_to_floor()
		if t.tap_slot.snap_loose_keg(keg):
			_tell("The taps ran dry, so I hooked up a keg of %s." % str(keg.batch_data.get("recipe_name", "beer")))
		return

## Fullest keg standing about that isn't the serving station's (null = none).
func spare_keg():
	var st = get_tree().get_first_node_in_group("release_station")
	var taken = st.find_keg() if st else null
	var best = null
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if k is BeerKeg and k != taken and not k.is_queued_for_deletion() and k.state == BeerKeg.KegState.FULL and k.pints_in_keg >= 1.0 \
				and not k.is_being_carried and not k.is_on_tap and not k.has_meta("patio_bay") \
				and (best == null or k.pints_in_keg > best.pints_in_keg):
			best = k
	return best

## The tap whose beer is closest to what they asked for (null = nothing to pour).
func best_tap(style: String) -> Node2D:
	var tls = get_node_or_null("/root/TapLineState")
	var best: Node2D = null
	var best_fit := -INF
	for t in get_tree().get_nodes_in_group("tap_handles"):
		if t.get("bb_container") or not t.get("back_bar") or t.tap_slot == null \
				or t.tap_slot.get_remaining_oz() < t.PINT_OZ or (tls and tls.is_offline(String(t.name))):
			continue
		var fit: float = StyleSimilarity.substitution_penalty(style, t._current_beer_style())
		if fit > best_fit:
			best_fit = fit
			best = t
	return best

func _tell(msg: String) -> void:
	_busy = 1.0
	if msg == _told:
		return
	_told = msg
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.show_toast("%s: \"%s\"" % [emp.employee_name, msg], 5.0)
