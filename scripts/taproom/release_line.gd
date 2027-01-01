# release_line.gd — where people stand for a bottle release, and the belt barriers.
#
# The player maps the line from the folding table backwards: each click stands
# another corner of retractable belts. People come in at the front door, walk to
# the far end of the belts and follow them to the table. Any line that doesn't fit
# between the belts trails back to the door; past that, people wait outside.
#
# The whole line is ONE path, measured in pixels from the table (0) to the door
# (total): a guest is just a distance along it (see ReleaseGuest), so everybody
# follows the belts round every corner. Corners are stored in the release
# (TaproomEventsState.bottle_release["belts"]) and saved with it.
extends Node2D
class_name ReleaseLine

const SPOT_GAP := 46.0            # one person every … px
const FIRST_GAP := 46.0           # table edge → first person's centre
const GRID := 24.0                # corners snap to this, so neighbouring rows share a belt
const HALF_W := 24.0              # path → belt
const MIN_SEG := 48.0
const MAX_CORNERS := 24
const MAX_BELT := 2400.0          # total px of line you have belts for
const FEET := Vector2(0, 28)      # a person's centre → the floor they stand on
const POST_H := 26.0
const POST_EVERY := 120.0
const LANE_WEIGHT := 30.0         # crossing belts is possible, but a long way round is better
const ROOM := Rect2(20, 20, 1980, 1180)
const BREWHOUSE_REACH := 80.0     # floor beside a brewhouse vessel that counts as passing it
const DOOR_STEP := Vector2(0, -60)

const BELT := Color(0.66, 0.14, 0.16)
const POST := Color(0.20, 0.20, 0.23)

## The way people walk has changed (belts moved, or something was put down on it).
signal path_changed

var table: FoldingTable = null
var blocked := false              # no way in from the door without stepping over the belts
var editing := false

var _pts: PackedVector2Array = []
var _at: PackedFloat32Array = []  # distance from the table of each of _pts
var _belt_len := 0.0
var past_brewhouse := false       # the belts run by the brewhouse
var _brewhouse: Array = []
var _seen := 0
var _astar: AStarGrid2D = null
var _back: Node2D = null
var _front: Node2D = null

# edit mode
var _catcher: Node = null
var _hint: CanvasLayer = null
var _hint_lbl: Label = null
var _undo_btn: Button = null
var _done_btn: Button = null
var _mouse := Vector2.INF         # floor point under the pointer
var _why := ""
var _live := false                # editing while people are in line: they stay on the old
var _draft: PackedVector2Array = []   # belts until the new ones (the draft) are finished
var placing_sign := false         # choosing who the "line ends here" sign goes behind
var _floor_sig := 0

func _ready() -> void:
	name = "ReleaseLine"
	_back = _layer(1)             # belts up-screen of the line: behind the people
	_front = _layer(3)            # belts down-screen: in front of them

func _layer(z: int) -> Node2D:
	var n := Node2D.new()
	n.z_index = z
	n.draw.connect(_draw_belts.bind(n, z == 3))
	add_child(n)
	return n

func _exit_tree() -> void:
	_live = false                 # an unfinished change is dropped
	stop_editing()
	_close_tools()

func _process(_d: float) -> void:
	if table == null or not is_instance_valid(table):
		return
	var tv := get_node_or_null("/root/TaproomView")
	var now: int = [_state().get("belts", []), front_spot(), tv != null and bool(tv.turned)].hash()
	if now != _seen:
		_seen = now
		rebuild()
	if placing_sign:
		_redraw()                 # the person picked keeps moving

func _state() -> Dictionary:
	var tes = get_node_or_null("/root/TaproomEventsState")
	return tes.bottle_release if tes else {}

# ── The path ─────────────────────────────────────────────────────────────────

## Where the person being served stands.
func front_spot() -> Vector2:
	var fwd: Vector2 = table.front_vec()
	var fp: Vector2 = table.footprint()
	return table.global_position + fwd * (absf(fwd.x) * fp.x * 0.5 + absf(fwd.y) * fp.y * 0.5 + FIRST_GAP)

## The belt corners, table end first. Just the front spot when there are no belts —
## or when they were laid for somewhere the table no longer stands.
func corners() -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in (_state().get("belts", []) as Array):
		out.append(Vector2(float(c[0]), float(c[1])))
	if out.size() < 2 or out[0].distance_to(front_spot()) > 1.0:
		return PackedVector2Array([front_spot()])
	return out

## The corners being worked on.
func _edited() -> PackedVector2Array:
	return _draft if _live else corners()

func has_belts() -> bool:
	return corners().size() > 1

func _store(c: PackedVector2Array) -> void:
	if _live:
		_draft = c
		_redraw()
		return
	if c.size() < 2:
		_state().erase("belts")
	else:
		var a: Array = []
		for p in c:
			a.append([p.x, p.y])
		_state()["belts"] = a
	rebuild()

func clear_belts() -> void:
	_store(PackedVector2Array())

# ── Last time's layout ───────────────────────────────────────────────────────

func _turn() -> float:
	return Vector2.DOWN.angle_to(table.front_vec())

## Keep this line for next time, measured from the table so it can stand anywhere.
func remember_layout() -> void:
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes == null or not has_belts():
		return
	tes.release_layout = []
	var c := corners()
	for i in range(1, c.size()):
		var off := (c[i] - c[0]).rotated(-_turn()).round()
		tes.release_layout.append([off.x, off.y])

func has_layout() -> bool:
	var tes = get_node_or_null("/root/TaproomEventsState")
	return tes != null and not tes.release_layout.is_empty()

## Put last time's belts back up. Stops where something's now in the way; returns
## true when the whole line fitted.
func use_layout() -> bool:
	clear_belts()
	for o in get_node("/root/TaproomEventsState").release_layout:
		var to := (front_spot() + Vector2(float(o[0]), float(o[1])).rotated(_turn())).round()
		if corner_problem(to) != "":
			return false
		var c := corners()
		c.append(to)
		_store(c)
	return true

## The table was put down somewhere else → its belts come down.
func on_table_moved() -> void:
	if _state().has("belts") and not has_belts():
		clear_belts()
		_toast("The belts came down with the table. Set up the line again.")

func door() -> Vector2:
	var d := get_tree().current_scene.get_node_or_null("World/DoorToOutside") as Node2D
	return d.global_position if d else Vector2(1000, 1204)

## Work the whole path out again: belts, then the clearest way back to the door.
func rebuild() -> void:
	var c := corners()
	var was := _pts
	_build_grid(c)
	_belt_len = _length(c)
	var way := route(c[c.size() - 1], door())
	blocked = false
	if c.size() > 1:
		for i in range(1, way.size()):
			var a := way[i - 1]
			for k in range(1, 9):
				var p := a.lerp(way[i], k / 8.0)
				if p.distance_to(c[c.size() - 1]) > HALF_W * 2.2 and _in_lane(p, c):
					blocked = true
	_pts = c.duplicate()
	for i in range(1, way.size()):
		_pts.append(way[i])
	_at = PackedFloat32Array([0.0])
	for i in range(1, _pts.size()):
		_at.append(_at[i - 1] + _pts[i].distance_to(_pts[i - 1]))
	_brewhouse = brewhouse_rects()
	past_brewhouse = false
	var at := 0.0
	while c.size() > 1 and at <= _belt_len:
		past_brewhouse = past_brewhouse or by_brewhouse(point_at(at))
		at += GRID
	if not _state().is_empty():
		_state()["past_brewhouse"] = past_brewhouse      # no brewing on the day (TaproomEventsState)
	_redraw()
	if _pts != was:
		path_changed.emit()

static func _length(c: PackedVector2Array) -> float:
	var n := 0.0
	for i in range(1, c.size()):
		n += c[i].distance_to(c[i - 1])
	return n

## Something was put down or taken away (a pallet, say) → find the way round it again.
func check_floor() -> void:
	var sig := obstacles(get_tree()).map(func(r): return Rect2i(r)).hash()
	if sig != _floor_sig:
		_floor_sig = sig
		rebuild()

func brewhouse_rects() -> Array:
	var vmm = get_node_or_null("/root/VesselMoveManager")
	var out: Array = []
	for v in get_tree().get_nodes_in_group("vessels"):
		if v is Node2D and v.is_visible_in_tree() and vmm != null:
			var r: Rect2 = vmm._object_floor_rect(v)
			if r.size != Vector2.ZERO:
				out.append(r.grow(BREWHOUSE_REACH))
	return out

func by_brewhouse(p: Vector2) -> bool:
	return _brewhouse.any(func(r): return r.has_point(p + FEET))

## Beside the line at distance `d`, just outside the belts.
func beside(d: float) -> Vector2:
	var p := point_at(d)
	var dir := (point_at(minf(d + 6.0, total())) - point_at(maxf(d - 6.0, 0.0))).normalized()
	return p + dir.orthogonal() * (HALF_W + 14.0)

func station_on_line() -> bool:
	var st = get_tree().get_first_node_in_group("release_station")
	var at := 0.0
	while st != null and at <= total():
		if st.near(point_at(at)):
			return true
		at += GRID
	return false

## What makes this line nicer (or worse) to wait in, for the table's menu.
func perks() -> Array:
	var out: Array = []
	if station_on_line():
		var st = get_tree().get_first_node_in_group("release_station")
		out.append("Serving station: +%d%% patience. %s" % [roundi(ReleaseDay.STATION_BOOST * 100), st.line_tip()] if st.find_keg() != null
				else "The serving station needs a full keg beside it.")
	if past_brewhouse:
		out.append("Past the brewhouse: +%d%% patience, but no brewing that day" % roundi(ReleaseDay.BREWHOUSE_BOOST * 100))
	if table.guide() != null:
		out.append("Tours: +%d%% patience" % roundi(ReleaseDay.TOUR_BOOST * 100))
	return out

## Distance from the table to the door along the line.
func total() -> float:
	return _at[_at.size() - 1] if not _at.is_empty() else 0.0

func point_at(d: float) -> Vector2:
	if _pts.is_empty():
		return Vector2.ZERO
	for i in range(1, _pts.size()):
		if d <= _at[i]:
			var seg := _at[i] - _at[i - 1]
			return _pts[i - 1].lerp(_pts[i], (d - _at[i - 1]) / seg if seg > 0.0 else 1.0)
	return _pts[_pts.size() - 1]

static func spot(i: int) -> float:
	return i * SPOT_GAP

## How many people fit indoors, between the belts and trailing back to the door.
func capacity() -> int:
	return maxi(1, int((total() - 60.0) / SPOT_GAP) + 1)

func belt_capacity() -> int:
	return int(_length(_edited()) / SPOT_GAP) + 1

func _in_lane(p: Vector2, c: PackedVector2Array) -> bool:
	for i in range(1, c.size()):
		if Geometry2D.get_closest_point_to_segment(p, c[i - 1], c[i]).distance_to(p) < HALF_W - 2.0:
			return true
	return false

# ── Finding a way round things ───────────────────────────────────────────────

## Floor taken up by equipment, furniture and pallets (world rects).
static func obstacles(tree: SceneTree, skip: Node = null) -> Array:
	var out: Array = []
	var vmm = tree.root.get_node_or_null("VesselMoveManager")
	if vmm == null:
		return out
	var nodes: Array = []
	for g in ["movable_fixtures", "packaging_lines", "fermentor_tanks", "bright_tanks", "vessels", "filters", "taproom_tables", "pallets", "swing_panels", "forklifts", CellarGear.SOLID_GROUP]:
		nodes.append_array(tree.get_nodes_in_group(g))
	var bar = tree.current_scene.get_node_or_null("World/Taproom/BarCounter") if tree.current_scene else null
	if bar != null:
		nodes.append(bar)
	for n in nodes:
		if n == skip or not n is Node2D or n.is_queued_for_deletion():
			continue
		var r: Rect2 = vmm._object_floor_rect(n)
		if n is Pallet:
			if bool(n.is_being_moved):
				continue
			r = vmm._world_rect(n, Rect2(-n._pw() * 0.5, -n._pd() * 0.5, n._pw(), n._pd()))
		if r.size != Vector2.ZERO:
			out.append(r)
	var sg = tree.root.get_node_or_null("SiteGrid")
	if sg != null and sg.get("cold_rect") is Array and (sg.cold_rect as Array).size() == 4:
		var cr: Array = sg.cold_rect
		out.append(Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3])))
	return out

func _cell(floor_pt: Vector2) -> Vector2i:
	return Vector2i(((floor_pt - ROOM.position) / GRID).floor()).clamp(Vector2i.ZERO, _astar.region.size - Vector2i.ONE)

func _build_grid(c: PackedVector2Array) -> void:
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(Vector2i.ZERO, Vector2i((ROOM.size / GRID).floor()))
	_astar.cell_size = Vector2(GRID, GRID)
	_astar.offset = ROOM.position + Vector2(GRID, GRID) * 0.5
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	var rects := obstacles(get_tree())
	for y in _astar.region.size.y:
		for x in _astar.region.size.x:
			var id := Vector2i(x, y)
			var p := _astar.get_point_position(id)
			for r in rects:
				if (r as Rect2).grow(12.0).has_point(p):
					_astar.set_point_solid(id)
					break
			if c.size() > 1 and _in_lane(p - FEET, c):
				_astar.set_point_weight_scale(id, LANE_WEIGHT)

## A walk from `a` to `b` (people's centres) round equipment and, if it can, belts.
func route(a: Vector2, b: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array([a])
	var is_door := b.distance_to(door()) < 1.0
	var goal := b + DOOR_STEP if is_door else b
	if _astar != null:
		var from := _cell(a + FEET)
		var to := _cell(goal + FEET)
		_astar.set_point_solid(from, false)
		_astar.set_point_solid(to, false)
		var ids := _astar.get_id_path(from, to)
		for i in range(1, ids.size() - 1):
			if ids[i] - ids[i - 1] != ids[i + 1] - ids[i]:      # corners only
				out.append(_astar.get_point_position(ids[i]) - FEET)
	out.append(goal)
	if is_door:
		out.append(b)
	return out

# ── Laying the belts ─────────────────────────────────────────────────────────

## Point-and-click: each click adds a corner, starting from the table. `live` = people
## are in line, so nothing moves until you're done.
func start_editing(live: bool = false) -> void:
	if editing or placing_sign:
		return
	editing = true
	_live = live
	_store(corners())
	_open_tools()

func _open_tools() -> void:
	_catcher = _EditCatcher.new()
	_catcher.line = self
	get_tree().root.add_child(_catcher)          # last child of root = first to see input
	_hint = CanvasLayer.new()
	_hint.name = "LineHint"
	_hint.layer = 80
	_hint_lbl = Label.new()
	_hint_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hint_lbl.offset_top = 10
	_hint_lbl.offset_bottom = 60
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override("font_size", 16)
	_hint_lbl.add_theme_color_override("font_color", Color(1.0, 0.95, 0.8))
	_hint_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_hint_lbl.add_theme_constant_override("outline_size", 5)
	_hint.add_child(_hint_lbl)
	if editing:
		_undo_btn = _tool_button("UndoRope", -122.0, undo_corner)
		_done_btn = _tool_button("DoneRope", 122.0, stop_editing)
	get_tree().root.add_child(_hint)
	_mouse = Vector2.INF
	_over_btn = null
	_refresh_hint()

func _tool_button(nm: String, x: float, act: Callable) -> Button:
	var b := Button.new()
	b.name = nm
	b.focus_mode = Control.FOCUS_NONE      # A on a pad places corners; X undoes, B is done
	b.set_anchors_preset(Control.PRESET_CENTER_TOP)
	b.grow_horizontal = Control.GROW_DIRECTION_BOTH
	b.offset_left = x
	b.offset_right = x
	b.offset_top = 122      # clear of the toast, which takes clicks
	b.custom_minimum_size = Vector2(230, 40)
	b.pressed.connect(act)
	_hint.add_child(b)
	return b

func stop_editing() -> void:
	if not editing:
		return
	editing = false
	_close_tools()
	if _live:
		_live = false
		if _draft != corners():
			_store(_draft)
	if blocked and has_belts():
		_toast("People can't reach the end of the line without stepping over the belts. Leave them a way in from the door.")

func _close_tools() -> void:
	placing_sign = false
	for n in [_catcher, _hint]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	_catcher = null
	_hint = null
	_undo_btn = null
	_done_btn = null
	_redraw()

# ── Putting up the "line ends here" sign ─────────────────────────────────────

func start_sign() -> void:
	if editing or placing_sign:
		return
	placing_sign = true
	_open_tools()

## Whoever in line the pointer is nearest to (null = nobody in line).
func sign_pick() -> ReleaseGuest:
	var rd := table._release()
	var best: ReleaseGuest = null
	var best_d := INF
	if rd != null and _mouse != Vector2.INF:
		for g in rd.line:
			var d: float = g.global_position.distance_to(_mouse)
			if d < best_d:
				best_d = d
				best = g
	return best

func place_sign() -> bool:
	var g := sign_pick()
	if g == null or not table._release().put_up_sign(g):
		return false
	_close_tools()
	return true

class _EditCatcher extends Node:
	var line: ReleaseLine = null
	func _input(event: InputEvent) -> void:
		if line != null and is_instance_valid(line):
			line._edit_input(event)

var _over_btn: Button = null           # the "Undo last rope" / "Done" button under the pointer

func _edit_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_over_btn = null
		for b: Button in [_undo_btn, _done_btn]:
			if b != null and b.get_global_rect().has_point(event.position):
				_over_btn = b
		point_to(Vector2.INF if _over_btn != null else _floor_at(event.position))
		return
	if _over_btn != null:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			return                                       # the button gets this click
		if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
			get_viewport().set_input_as_handled()
			if not _over_btn.disabled:
				_over_btn.pressed.emit()
			return
	var done := false
	if placing_sign:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			point_to(_floor_at(event.position))
			place_sign()
			done = true
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT \
				or event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			_close_tools()
			done = true
		elif event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
			place_sign()
			done = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		point_to(_floor_at(event.position))
		add_corner()
		done = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		undo_corner()
		done = true
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X:
		undo_corner()
		done = true
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		stop_editing()
		done = true
	elif event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		add_corner()
		done = true
	if done and is_inside_tree():
		get_viewport().set_input_as_handled()

func _floor_at(screen: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen

func point_to(floor_pt: Vector2) -> void:
	_mouse = floor_pt
	_refresh_hint()
	_redraw()

## The corner the pointer is asking for: straight out from the last one, snapped.
func next_corner() -> Vector2:
	var c := _edited()
	var last := c[c.size() - 1]
	var d := (_mouse - _down() * FEET.y) - last
	if absf(d.x) >= absf(d.y):
		return last + Vector2(snappedf(d.x, GRID), 0)
	return last + Vector2(0, snappedf(d.y, GRID))

## "" when a belt run from the last corner to `to` is fine, else why not.
func corner_problem(to: Vector2) -> String:
	var c := _edited()
	var from := c[c.size() - 1]
	if from.distance_to(to) < MIN_SEG:
		return "Point further away to stretch the belt."
	if c.size() > MAX_CORNERS:
		return "That's every post you have."
	if _length(c) + from.distance_to(to) > MAX_BELT:
		return "You're out of belt."
	if c.size() > 1 and (c[c.size() - 2] - from).normalized().dot((to - from).normalized()) > 0.9:
		return "The line can't double back on itself."
	for i in range(1, c.size() - 1):
		var near := Geometry2D.get_closest_points_between_segments(from, to, c[i - 1], c[i])
		if near[0].distance_to(near[1]) < HALF_W * 2.0 - 1.0:
			return "Too close to the rest of the line."
	var lane := Rect2(from + FEET, Vector2.ZERO).expand(to + FEET).grow(HALF_W - 4.0)
	if not ROOM.encloses(lane):
		return "That's into the wall."
	for r in obstacles(get_tree()):
		if lane.intersects(r):
			return "Something's in the way. The line needs open floor."
	return ""

func add_corner() -> bool:
	if _mouse == Vector2.INF:
		return false
	var to := next_corner()
	var why := corner_problem(to)
	if why != "":
		_toast(why)
		return false
	var c := _edited()
	# carrying straight on just stretches the last run
	if c.size() > 1 and (c[c.size() - 1] - c[c.size() - 2]).normalized().dot((to - c[c.size() - 1]).normalized()) > 0.9:
		c[c.size() - 1] = to
	else:
		c.append(to)
	_store(c)
	_refresh_hint()
	return true

func undo_corner() -> void:
	var c := _edited()
	if c.size() > 1:
		c.remove_at(c.size() - 1)
		_store(c)
	_refresh_hint()

func _refresh_hint() -> void:
	if _hint_lbl == null or not is_instance_valid(_hint_lbl):
		return
	var pad = get_node_or_null("/root/PadUI")
	var on_pad: bool = pad != null and bool(pad.using_pad)
	if placing_sign:
		_hint_lbl.text = "Who's the last person getting a bottle? Count carefully!\n" + ("Right stick: pick someone  •  A: put the sign behind them  •  B: never mind" if on_pad else "Click them: the sign goes behind  •  Esc: never mind")
		return
	if _undo_btn != null:
		_undo_btn.text = "Undo last rope  (%s)" % ("X" if on_pad else "Right-click")
		_undo_btn.disabled = _edited().size() <= 1
		_done_btn.text = "Done  (%s)" % ("B" if on_pad else "Esc")
	_why = corner_problem(next_corner()) if _mouse != Vector2.INF else ""
	var keys := "Right stick: aim  •  A: add a corner  •  X: undo  •  B: done" if on_pad else "Click: add a corner  •  Right-click: undo  •  Esc: done"
	_hint_lbl.text = "%s\n%s" % [keys, _why if _why != "" else "Belts hold %d people. %s" % [belt_capacity() if _edited().size() > 1 else 0,
			"The line moves over when you're done." if _live else "Leave a way in from the door."]]

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 4.0)

# ── Drawing ──────────────────────────────────────────────────────────────────

func _redraw() -> void:
	if _back != null:
		_back.queue_redraw()
		_front.queue_redraw()

## Screen-down as a world direction (the open taproom's view is turned).
func _down() -> Vector2:
	var tv := get_node_or_null("/root/TaproomView")
	return Vector2.DOWN.rotated(float(tv.angle)) if tv != null and bool(tv.turned) else Vector2.DOWN

func _draw_belts(on: Node2D, front: bool) -> void:
	if table == null or not is_instance_valid(table):
		return
	var c := _edited()
	if _live and has_belts() and c != corners():
		_draw_lane(on, front, corners(), Color(BELT, 0.25), Color(POST, 0.25))   # where they still are
	if c.size() > 1:
		_draw_lane(on, front, c, BELT, POST)
	if placing_sign and front:
		var g := sign_pick()
		if g != null:
			on.draw_arc(g.global_position + _down() * FEET.y, 22.0, 0.0, TAU, 24, Color(0.35, 0.9, 0.4, 0.9), 3.0)
	if editing and _mouse != Vector2.INF:
		var to := next_corner()
		if to.distance_to(c[c.size() - 1]) > 1.0:
			var col := Color(0.35, 0.9, 0.4, 0.75) if _why == "" else Color(0.95, 0.3, 0.25, 0.75)
			_draw_lane(on, front, PackedVector2Array([c[c.size() - 1], to]), col, col)

func _draw_lane(on: Node2D, front: bool, c: PackedVector2Array, belt: Color, post: Color) -> void:
	var down := _down()
	var up := -down * POST_H
	for s in [-1.0, 1.0]:
		var edge := PackedVector2Array()
		for i in c.size():
			var n := Vector2.ZERO
			if i > 0:
				n += (c[i] - c[i - 1]).normalized().orthogonal()
			if i < c.size() - 1:
				var m := (c[i + 1] - c[i]).normalized().orthogonal()
				if n.distance_to(m) > 0.1:
					n += m
			edge.append(c[i] + down * FEET.y + n * HALF_W * s)
		for i in range(1, edge.size()):
			var out: Vector2 = (c[i] - c[i - 1]).normalized().orthogonal() * float(s)
			if (out.dot(down) > 0.5) != front:
				continue
			var a := edge[i - 1]
			var b := edge[i]
			on.draw_line(a + up * 0.86, b + up * 0.86, belt, 5.0)
			on.draw_line(a + up * 0.95, b + up * 0.95, belt.lightened(0.25), 1.0)
			var n_posts := maxi(1, ceili(a.distance_to(b) / POST_EVERY))
			for k in n_posts + 1:
				var p := a.lerp(b, float(k) / n_posts)
				on.draw_circle(p, 5.0, post.darkened(0.3))
				on.draw_line(p, p + up, post, 3.5)
				on.draw_circle(p + up, 2.5, post.lightened(0.35))
