# own_line_builder.gd — laying out a bottling / canning line by hand: click to stand the filler
# and the unload table, click to lay each belt corner by corner (like the ropes for a bottle
# release, ReleaseLine), and put the labeler and packing table at the end of a belt.
#   OwnLineBuilder.start(line)             the whole line, picking up where it was left
#   OwnLineBuilder.start(line, belt)       just that belt again, between the same two machines
# Works on a copy; the line only changes for good (and gets paid for) when it's finished.
class_name OwnLineBuilder
extends Node

const GRID := 24.0
const MIN_LEG := 48.0
const FIRST_LEG := 72.0            # the first belt has to clear the unload table
const BELT_PRICE := 1.0            # a px of belt
const MAX_CORNERS := 16
const OK := ""
const SIDES := ["left", "top", "right", "bottom"]      # where a belt comes in, by the machine's turn

var line: PackagingLine
var draft: Dictionary
var only := -1                     # the one belt being laid again
var why := ""

var _was: Dictionary
var _was_at: Vector2
var _was_belt: Dictionary
var _solid: Array = []             # floor taken by other things
var _pallets: Array = []
var _strays: Array = []            # pallets that are no use to this line
var _bounds: Rect2
var _mouse := Vector2.INF          # floor point under the pointer, from the filler
var _plan: Dictionary = {}         # what a click would do now
var _turn := -1                    # which way the machine being placed runs (-1 = not said)
var _hud: CanvasLayer
var _text: Label
var _btns: Dictionary = {}
var _over: Button = null
var _plan_for_them: Dictionary = {}  # the layout shown to someone new (LineLesson.PLANS)

static func start(pl: PackagingLine, belt := -1) -> OwnLineBuilder:
	var tree := pl.get_tree()
	if tree.root.get_node_or_null("OwnLineBuilder") != null:
		return null
	var b := OwnLineBuilder.new()
	b.name = "OwnLineBuilder"
	b.line = pl
	b.only = belt
	tree.root.add_child(b)          # last child of root = first to see input
	return b

func _ready() -> void:
	_was = line.own
	_was_at = line.global_position
	draft = (line.own if line.is_own() else line.unfinished).duplicate(true)
	if draft.has("at"):
		line.global_position = Vector2(draft["at"][0], draft["at"][1])
	if draft.is_empty():
		draft = {"belts": [], "levels": {}, "paid": 0, "crew": ["", "", ""], "jobs": {"unload": [0], "filler": [1], "labeler": [1], "packer": [2], "empties": [0]}, "align": HeadAlign.fresh(line.line_type_export != PackagingLineSpec.CAN)}
	if only >= 0:
		_was_belt = draft["belts"][only].duplicate(true)
		draft["belts"][only]["pts"] = [_was_belt["pts"][0]]
		draft["belts"][only]["table"] = -1
		draft["belts"][only]["big"] = false
	line.drafting = true
	line.show_own(draft)                             # its own parts don't count as in the way
	_look_round()
	_build_hud()
	_find_plan()
	_show()

func _process(_d: float) -> void:
	if not is_instance_valid(line) or not line.is_inside_tree():
		queue_free()                                  # the player left the brewery

func _exit_tree() -> void:
	if is_instance_valid(_hud):
		_hud.queue_free()

## What else stands on the floor.
func _look_round() -> void:
	var vmm := get_node("/root/VesselMoveManager")
	_bounds = vmm.brewery_bounds()
	_pallets.clear()
	_strays.clear()
	for p: Node in get_tree().get_nodes_in_group("pallets"):
		if p is Pallet and not p.is_being_moved:
			var r: Rect2 = vmm._world_rect(p, Rect2(-p._pw() * 0.5, -p._pd() * 0.5, p._pw(), p._pd()))
			_pallets.append(r)
			if not line._pallet_fits_slot(p, false) and not line._pallet_fits_slot(p, true):
				_strays.append(r)
	_solid = ReleaseLine.obstacles(get_tree(), line).filter(func(r: Rect2) -> bool: return not r in _pallets)

# ── What's next ───────────────────────────────────────────────────

func stage() -> String:
	if only >= 0:
		return "join"
	if not draft.has("placed"):
		return "filler"
	if not draft.has("unload"):
		return "unload"
	if draft["belts"].size() == 1:
		return "join"
	if not draft.has("labeler"):
		return "labeler"
	return "done" if draft.has("packer") else "packer"

## The belt being laid.
func belt_no() -> int:
	return only if only >= 0 else draft["belts"].size() - 1

func _pts() -> Array:
	return draft["belts"][belt_no()]["pts"]

func _end() -> Vector2:
	var p: Array = _pts()[-1]
	return Vector2(float(p[0]), float(p[1]))

func _last_dir() -> Vector2:
	if _pts().size() < 2:
		return Vector2.ZERO
	return (_end() - Vector2(float(_pts()[-2][0]), float(_pts()[-2][1]))).normalized()

## The machine this belt has to reach: [where it goes in, which way, the machine's floor].
func _target() -> Array:
	var i := belt_no()
	if i == 0:
		var f := OwnLineArt.face(draft)
		return [-f * _half(), f, _filler_box()]
	var m: Array = draft["labeler" if i == 1 else "packer"]
	var dir := OwnLineArt.way(m)
	return [OwnLineArt.spot(m) - dir * OwnLineArt.HALF, dir, OwnLineArt.body(OwnLineArt.spot(m), dir, OwnLineArt.HALF, OwnLineArt.DEEP)]

func _filler_box() -> Rect2:
	return OwnLineArt.filler_box(draft, _half())

func _half() -> float:
	return OwnLineArt.half_filler(line.line_type_export)

func _pads() -> int:
	return OwnLineArt.CASE_PADS

# ── Is there room? ────────────────────────────────────────────────

## "" when `r` (from the filler) is clear floor. `skip`: parts of this line that may touch it.
func _room(r: Rect2, skip: Array = [], pallets := true) -> String:
	var w := Rect2(r.position + line.global_position, r.size).grow(-1.0)
	if not _bounds.encloses(w):
		return "That's into the wall."
	if _solid.any(func(o: Rect2) -> bool: return w.intersects(o)):
		return "Something's in the way there."
	if (_pallets if pallets else _strays).any(func(o: Rect2) -> bool: return w.intersects(o)):
		return "There's a pallet in the way. Move it with the forklift first."
	var parts := OwnLineArt.floor_of(draft, _pads())
	if draft.has("placed"):
		parts.append(["filler", _filler_box(), -1])
	for f: Array in parts:
		if not f[0] in skip and (f[1] as Rect2).grow(-1.0).intersects(r.grow(-1.0)):
			return "Too close to the rest of the line."
	return OK

## "" when a belt can run straight from `a` to `b`. `dir` is the way it was going.
func _leg_problem(a: Vector2, b: Vector2, dir: Vector2, joins := false) -> String:
	var go := (b - a).normalized()
	var first := _pts().size() == 1 and dir == Vector2.ZERO
	var from_table: bool = int(draft["belts"][belt_no()]["table"]) == _pts().size() - 1 and dir == _last_dir()
	var need := FIRST_LEG if first and belt_no() == 0 else (LineSim.table_r(draft["belts"][belt_no()]) + 24.0 if from_table else MIN_LEG)
	if a.distance_to(b) < need:
		return "Point further away to lay the belt."
	if dir.dot(go) < -0.9:
		return "A belt can't double back on itself."
	if first and belt_no() > 0 and go.dot(_way_out()) < 0.9:
		return "It comes out of the machine on the %s. Go straight on first." % SIDES[(OwnLineArt.turn_to(_way_out()) + 2) % 4]
	var trim := 1.0
	if first and belt_no() == 0:
		trim = OwnLineArt.HALF + 1.0
	elif from_table:
		trim = LineSim.table_r(draft["belts"][belt_no()]) + 1.0
	elif not first:
		trim = OwnLineArt.LANE_HALF + 1.0
	return _room(OwnLineArt.lane_box(a + go * trim, b + (Vector2.ZERO if joins else go * OwnLineArt.LANE_HALF)), ["unload"] if first else [])

## Which way the machine this belt starts from sends things.
func _way_out() -> Vector2:
	return OwnLineArt.way(draft["labeler"]) if belt_no() == 2 else OwnLineArt.face(draft)

# ── Where the pointer is ──────────────────────────────────────────

func point_to(world: Vector2) -> void:
	_mouse = world - line.global_position if world != Vector2.INF else Vector2.INF
	_think()

func _snap(p: Vector2) -> Vector2:
	return p.snapped(Vector2(GRID, GRID))

## Works out what a click here does: {"why", "rects", and what to change}.
func _think() -> void:
	_plan = {"why": "", "rects": []}
	if _mouse != Vector2.INF:
		match stage():
			"filler":
				var at := _snap(_mouse)
				_plan["at"] = at
				_plan["turn"] = maxi(_turn, 0)
				_plan["rects"] = [OwnLineArt.filler_box({"face": _plan["turn"]}, _half(), at)]
				_plan["why"] = _room(_plan["rects"][0], [], false)
			"unload":
				var at := _snap(_mouse)
				var piece := [at.x, at.y, _turn if _turn >= 0 else (2 if at.x > 0.0 else 0)]
				_plan["unload"] = piece
				_plan["rects"] = [OwnLineArt.body(at, OwnLineArt.way(piece), OwnLineArt.HALF, OwnLineArt.UNLOAD_DEEP), OwnLineArt.pad_box(OwnLineArt.pad_at(piece, -1.0))]
				_plan["why"] = _all_clear(_plan["rects"], false)
			"join", "labeler", "packer":
				_think_belt()
	why = _plan["why"]
	line.own_art().ghost = _plan["rects"]
	line.own_art().ghost_ok = why == OK
	line.own_art().queue_redraw()
	_say()

func _all_clear(rects: Array, pallets := true) -> String:
	for r: Rect2 in rects:
		var no := _room(r, [], pallets)
		if no != OK:
			return no
	return OK

func _think_belt() -> void:
	if stage() == "join":
		var t := _target()
		if (t[2] as Rect2).grow(12.0).has_point(_mouse + Vector2(0, OwnLineArt.BELT * 0.5)):
			var way := join_way(t[0], t[1])
			_plan["join"] = way[0]
			_plan["why"] = way[1]
			_plan["rects"] = _lanes(way[0])
			return
	var to := next_corner()
	_plan["to"] = to
	_plan["rects"] = _lanes([to])
	_plan["why"] = _leg_problem(_end(), to, _last_dir()) if _pts().size() < MAX_CORNERS else "That's enough corners."

func _lanes(points: Array) -> Array:
	var out: Array = []
	var a := _end()
	for p: Vector2 in points:
		out.append(OwnLineArt.lane_box(a, p))
		a = p
	return out

## Straight out from the last corner, whichever way the pointer is most.
func next_corner() -> Vector2:
	var d := _mouse + Vector2(0, OwnLineArt.BELT * 0.5) - _end()      # the belt is drawn above its floor
	var on := _snap(_end() + d)
	return Vector2(on.x, _end().y) if absf(d.x) >= absf(d.y) else Vector2(_end().x, on.y)

## The last corners into a machine at `goal`, going in the way it runs: [points, "" or why not].
func join_way(goal: Vector2, dir: Vector2) -> Array:
	var from := _end()
	var turn := goal - dir * dir.dot(goal - from)
	var pts: Array = [goal] if from.distance_to(turn) < 0.5 else [turn, goal]
	if (goal - from).dot(dir) < MIN_LEG:
		return [pts, "The belt has to come in on the %s. Bring it round there first." % SIDES[OwnLineArt.turn_to(dir)]]
	var a := from
	var was := _last_dir()
	for p: Vector2 in pts:
		var no := _leg_problem(a, p, was, p == goal)
		if no != OK:
			return [pts, no]
		was = (p - a).normalized()
		a = p
	return [pts, OK]

# ── Doing it ──────────────────────────────────────────────────────

func click() -> bool:
	if _mouse == Vector2.INF or stage() == "done":
		return false
	_look_round()                                    # a forklift may have been by
	_think()
	if why != OK:
		_toast(why)
		return false
	if _plan.has("at"):
		line.global_position += _plan["at"]
		draft["placed"] = true
		draft["face"] = _plan["turn"]
		_turn = -1
	elif _plan.has("unload"):
		draft["unload"] = _plan["unload"]
		_turn = -1
		draft["belts"] = [LineSim.new_belt([[_plan["unload"][0], _plan["unload"][1]]], LineSim.WIDE)]
	elif _plan.has("join"):
		for p: Vector2 in _plan["join"]:
			_lay(p)
		if only >= 0:
			_finish()
			return true
		draft["belts"].append(LineSim.new_belt([[_way_out_of_filler().x, _way_out_of_filler().y]], LineSim.WIDE))
	elif _plan.has("to"):
		_lay(_plan["to"])
	_mouse = Vector2.INF
	_show()
	return true

func _way_out_of_filler() -> Vector2:
	return OwnLineArt.face(draft) * _half()

## Turn the filler or unload table round before putting it down.
func turn_it() -> void:
	if stage() in ["filler", "unload"]:
		_turn = posmod((int(_plan["turn"]) if _plan.has("turn") else (int(_plan["unload"][2]) if _plan.has("unload") else maxi(_turn, 0))) + 1, 4)
		_think()

func _lay(p: Vector2) -> void:
	var pts := _pts()
	# carrying straight on just stretches the last stretch
	if pts.size() > 1 and _last_dir().dot((p - _end()).normalized()) > 0.9 and int(draft["belts"][belt_no()]["table"]) != pts.size() - 1:
		pts[-1] = [p.x, p.y]
	else:
		pts.append([p.x, p.y])

## Why the labeler / packing table can't stand at the end of the belt ("" = it can).
func machine_problem() -> String:
	if not stage() in ["labeler", "packer"]:
		return "Nothing to put there yet."
	if int(draft["belts"][belt_no()]["table"]) == _pts().size() - 1:
		return "Lay a stretch of belt after the round table first."
	var floor_ := _machine_floor()
	var no := _room(floor_[0])
	return no if no != OK else _all_clear(floor_.slice(1), false)      # the pallet may stand there already

func _machine_floor() -> Array:
	var at := _end() + _last_dir() * OwnLineArt.HALF
	var out := [OwnLineArt.body(at + _last_dir(), _last_dir(), OwnLineArt.HALF, OwnLineArt.DEEP)]
	if stage() == "packer":
		for p: Vector2 in OwnLineArt.out_pads_of({"packer": [at.x, at.y, OwnLineArt.turn_to(_last_dir())]}, _pads()):
			out.append(OwnLineArt.pad_box(p))
	return out

func put_machine() -> bool:
	var no := machine_problem()
	if no != OK:
		_toast(no)
		return false
	var m := stage()
	var dir := _last_dir()
	var at := _end() + dir * OwnLineArt.HALF
	draft[m] = [at.x, at.y, OwnLineArt.turn_to(dir)]
	if m == "labeler":
		var out := at + dir * OwnLineArt.HALF
		draft["belts"].append(LineSim.new_belt([[out.x, out.y]], 1))
		_show()
	else:
		_finish()
	return true

func table_problem() -> String:
	if not stage() in ["join", "labeler", "packer"]:
		return "Lay some belt first."
	var b: Dictionary = draft["belts"][belt_no()]
	var grow: bool = _on_table() and not b.get("big", false)
	if int(b["table"]) >= 0 and not grow:
		return "There's already a round table on this belt."
	var r := LineSim.BIG_R if grow else LineSim.TABLE_R
	var n := _pts().size()
	if n < 2 or _end().distance_to(Vector2(float(_pts()[-2][0]), float(_pts()[-2][1]))) < r + (OwnLineArt.HALF if n == 2 and belt_no() == 0 else 0.0) + 20.0:
		return "The belt up to it needs to be a bit longer."
	var beyond := _last_dir()
	# the belt already takes the side it comes from
	var box := OwnLineArt.box(_end(), r, r)
	for f: Array in OwnLineArt.floor_of(draft, _pads()):
		var mine: bool = (f[0] == "table" and grow and int(f[2]) == belt_no()) or f[0] == "belt" and int(f[2]) == belt_no() and (f[1] as Rect2).grow(1.0).has_point(_end() - beyond)
		if not mine and (f[1] as Rect2).grow(-1.0).intersects(box):
			return "A round table doesn't fit there."
	var w := Rect2(box.position + line.global_position, box.size).grow(-1.0)
	if not _bounds.encloses(w) or _filler_box().intersects(box) or (_solid + _pallets).any(func(o: Rect2) -> bool: return w.intersects(o)):
		return "A round table doesn't fit there."
	return OK

## The belt being laid ends at a round table: it can still be swapped for a big one.
func _on_table() -> bool:
	return int(draft["belts"][belt_no()]["table"]) == _pts().size() - 1 and _pts().size() > 1

func put_table() -> bool:
	var no := table_problem()
	if no != OK:
		_toast(no)
		return false
	draft["belts"][belt_no()]["big"] = _on_table()
	draft["belts"][belt_no()]["table"] = _pts().size() - 1
	_show()
	return true

## Take back the last thing.
func undo() -> void:
	var belts: Array = draft["belts"]
	if only < 0 and draft.has("packer"):
		draft.erase("packer")
	elif belts.is_empty():
		draft.erase("placed")
	elif int(belts[belt_no()]["table"]) == _pts().size() - 1 and _pts().size() > 1:
		belts[belt_no()]["table"] = -1
		belts[belt_no()]["big"] = false
	elif _pts().size() > 1:
		_pts().pop_back()
	elif only < 0:
		belts.pop_back()
		match belts.size():
			2: draft.erase("labeler")
			1: _pts().pop_back()
			0: draft.erase("unload")
	_show()

func _show() -> void:
	line.show_own(draft)
	line.own_art().show_pads = _pads()
	_show_plan()
	_think()

# ── Showing someone new where things could go ─────────────────────

## The nearest spot where one of the simple layouts fits, or the one they're already following.
func _find_plan() -> void:
	_plan_for_them = {}
	if only >= 0 or not LineLesson.tips_on(get_tree()) or stage() == "done":
		return
	var spots: Array = [Vector2.ZERO]
	if stage() == "filler":
		for y in range(-720, 721, 48):
			for x in range(-720, 721, 48):
				spots.append(Vector2(x, y))
		spots.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length_squared() < b.length_squared())
	for off: Vector2 in spots:
		for p: Dictionary in LineLesson.PLANS:
			if LineLesson.follows(draft, p) and _plan_fits(LineLesson.layout(p, _half()), off):
				_plan_for_them = {"at": off, "plan": p}
				return

func _plan_fits(whole: Dictionary, off: Vector2) -> bool:
	return _plan_floor(whole).all(func(f: Array) -> bool:
		var w := Rect2((f[1] as Rect2).position + off + line.global_position, (f[1] as Rect2).size).grow(-1.0)
		return _bounds.encloses(w) and not (_solid + (_strays if f[0] == "pad" else _pallets)).any(func(o: Rect2) -> bool: return w.intersects(o)))

func _plan_floor(whole: Dictionary) -> Array:
	return [["filler", _filler_box(), -1]] + OwnLineArt.floor_of(whole, _pads())

## The next click the plan wants, or INF.
func plan_click() -> Vector2:
	if _plan_for_them.is_empty() or stage() == "done":
		return Vector2.INF
	return _plan_for_them["at"] if stage() == "filler" else LineLesson.next_click(draft, _plan_for_them["plan"])

func _show_plan() -> void:
	var art := line.own_art()
	art.advice = []
	art.advice_at = Vector2.INF
	if only >= 0 or not LineLesson.tips_on(get_tree()):
		return
	var on_it: bool = not _plan_for_them.is_empty() and (stage() == "filler" or LineLesson.follows(draft, _plan_for_them["plan"]))
	if stage() != "filler" and (not on_it or _plan_for_them["at"] != Vector2.ZERO):
		_find_plan()                                 # they went their own way: does another one fit?
	if _plan_for_them.is_empty() or stage() == "done":
		return
	for f: Array in _plan_floor(LineLesson.layout(_plan_for_them["plan"], _half())):
		art.advice.append(Rect2((f[1] as Rect2).position + _plan_for_them["at"], (f[1] as Rect2).size))
	art.advice_at = plan_click()
	if stage() in ["join", "labeler", "packer"] and art.advice_at != Vector2.INF:
		art.advice_at.y -= OwnLineArt.BELT * 0.5      # the belt is drawn above its floor

func _toggle_tips() -> void:
	LineLesson.set_tips(get_tree(), not LineLesson.tips_on(get_tree()))
	_find_plan()
	_show()

# ── Paying for it, and stopping ───────────────────────────────────

## Everything on the line at its price. It all comes back when it's taken apart.
static func price(d: Dictionary) -> int:
	var n := 0.0
	for b: Dictionary in d["belts"]:
		var pts: Array = b["pts"]
		for k in range(1, pts.size()):
			n += Vector2(float(pts[k][0]), float(pts[k][1])).distance_to(Vector2(float(pts[k - 1][0]), float(pts[k - 1][1]))) * BELT_PRICE
		n += (LineSim.BIG_PRICE if b.get("big", false) else LineSim.TABLE_PRICE) if int(b["table"]) >= 0 else 0
		n += int(LineSim.DROPS.get(b.get("drop", "ramp"), {}).get("price", 0))
		n += LineSim.EYE_PRICE if b.get("eye", false) else 0
	for m: String in d["levels"]:
		if LineSim.LEVELS.has(m):
			n += LineSim.LEVELS[m][int(d["levels"][m])]["price"]
	var ring := RingFiller.is_on(d)
	n += RingFiller.price(d["ring"]) if ring else 0
	for h: String in d.get("heads", {}) if not ring else {}:
		n += maxi(int(d["heads"][h]) - int(LineSim.HEADS[h]["start"]), 0) * int(LineSim.HEADS[h]["price"])
	if int(d["levels"].get("packer", 0)) == LineSim.CELL:
		n += PackCell.price(d.get("cell", {}))
	n += HeadAlign.price(d.get("align", {})) if not ring else 0
	n += LineSim.STACKER_PRICE if d.get("stacker", false) else 0
	n += LineStock.ROLLER_PRICE if d.get("roller", false) else 0
	return roundi(n)

## Pay for what's new on `d`, or get money back for what's gone. False = can't afford it.
static func settle(d: Dictionary, em: Node) -> bool:
	var due := price(d) - int(d.get("paid", 0))
	if due > 0 and not em.spend_money(due):
		return false
	if due < 0:
		em.money -= due                   # their own money back, not income
		em.money_changed.emit(em.money)
	d["paid"] = price(d)
	return true

func _finish() -> void:
	if not settle(draft, get_node("/root/EconomyManager")):
		_toast("You can't afford all of that yet ($%d)." % (price(draft) - int(draft["paid"])))
		if only >= 0:
			_pts().resize(1)
		else:
			draft.erase("packer")
		_show()
		return
	draft.erase("at")
	if draft.has("live"):                 # what was on the belts stays on them
		for i in 3:
			var long := OwnLineBuilder.price({"belts": [{"pts": draft["belts"][i]["pts"], "table": -1}], "levels": {}}) / BELT_PRICE
			for c: Array in draft["live"]["belts"][i]:
				c[0] = minf(float(c[0]), long)
			if int(draft["belts"][i]["table"]) < 0:
				for c in draft["live"]["tables"][i]:
					draft["live"]["belts"][i].append([0.0, 0.0, 0.0])
				draft["live"]["tables"][i] = []
	line.unfinished = {}
	line.drafting = false
	line.own_art().ghost = []
	_hide_plan()
	line.own_art().show_pads = 0
	if line.global_position.distance_to(_was_at) > 1.0:
		get_node("/root/VesselMoveManager")._disconnect_plumbing(line)
	line.keep_own(draft)
	_leave()
	OwnLineMenu.open(line)

## Done, finished or not: an unfinished line is put aside for later.
func stop() -> void:
	if stage() == "done":
		_finish()
		return
	line.own_art().ghost = []
	_hide_plan()
	line.own_art().show_pads = 0
	if only < 0 and draft.has("placed"):
		draft["at"] = [line.global_position.x, line.global_position.y]
		if _was.is_empty():
			line.unfinished = draft
			_toast("Not finished yet, so the old line is back for now. Pick this up again from its menu.")
	line.drafting = false
	line.global_position = _was_at
	line.show_own(_was)
	if line.is_own():
		line.keep_own(_was)
	_leave()

func _hide_plan() -> void:
	line.own_art().advice = []
	line.own_art().advice_at = Vector2.INF

func _leave() -> void:
	set_process_input(false)
	queue_free()

func _toast(msg: String) -> void:
	get_node("/root/GameManager").show_toast(msg, 4.0)

# ── Input (the same keys as laying a bottle release line) ─────────

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_over = null
		for b: Button in _btns.values():
			if b.visible and b.get_global_rect().has_point(event.position):
				_over = b
		point_to(Vector2.INF if _over != null else _floor_at(event.position))
		return
	var pad: int = event.button_index if event is InputEventJoypadButton and event.pressed else -1
	var key: int = event.physical_keycode if event is InputEventKey and event.pressed and not event.echo else 0
	var mouse: int = event.button_index if event is InputEventMouseButton and event.pressed else -1
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and (_over != null or MenuStack.pointer_over_ui()):
		return                                           # the button gets this click
	if _over != null and pad == JOY_BUTTON_A:
		get_viewport().set_input_as_handled()
		if not _over.disabled:
			_over.pressed.emit()
		return
	var vp := get_viewport()
	if mouse == MOUSE_BUTTON_LEFT:
		point_to(_floor_at(event.position))
		click()
	elif mouse == MOUSE_BUTTON_RIGHT or pad == JOY_BUTTON_X:
		undo()
	elif key == KEY_Q or pad == JOY_BUTTON_Y:
		put_machine()
	elif key == KEY_R or pad == JOY_BUTTON_RIGHT_SHOULDER:
		turn_it()
	elif key == KEY_T or pad == JOY_BUTTON_LEFT_SHOULDER:
		put_table()
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		stop()
	elif event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		click()
	else:
		return
	vp.set_input_as_handled()

func _floor_at(screen: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen

# ── What it says at the top ───────────────────────────────────────

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "OwnLineHint"
	_hud.layer = 80
	var back := PanelContainer.new()
	back.set_anchors_preset(Control.PRESET_CENTER_TOP)
	back.grow_horizontal = Control.GROW_DIRECTION_BOTH
	back.offset_top = 64
	_hud.add_child(back)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	back.add_child(v)
	_text = Label.new()
	_text.custom_minimum_size = Vector2(760, 44)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 15)
	v.add_child(_text)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	for b: Array in [["undo", undo], ["machine", put_machine], ["table", put_table], ["turn", turn_it], ["tips", _toggle_tips], ["done", stop]]:
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(110 if b[0] == "tips" else 180, 36)
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(b[1])
		h.add_child(btn)
		_btns[b[0]] = btn
	get_tree().root.add_child.call_deferred(_hud)

func _say() -> void:
	if _text == null:
		return
	var pad: bool = get_node("/root/PadUI").using_pad
	var st := stage()
	var can := LineSim.new({"belts": []}, line.line_type_export == PackagingLineSpec.BOTTLE).thing()
	var what: String = {
		"filler": "Click where the filler should stand. Empties come in on the %s and full ones go out on the %s." % [SIDES[maxi(_turn, 0)], SIDES[(maxi(_turn, 0) + 2) % 4]],
		"unload": "Click where the unload table should stand. The pallet of empty %s goes beside it. It's higher than the filler, so give the belt room to slope down." % can,
		"join": "Lay the belt: click for each corner, then click the filler to join it up." if belt_no() <= 0 and st == "join" else "Lay the belt again: click for each corner, then click the machine to join it up.",
		"labeler": "Now the belt out of the filler. Room here keeps the filler going. Turn it back on itself to make a U, so people have less walking. Then put the labeler at its end.",
		"packer": "Last belt, to the packing table. Close to the unload table, one person can do both.",
		"done": "Your line is laid out. Undo takes it back a step at a time, from the end."}[st]
	var tips := only < 0 and LineLesson.tips_on(get_tree())
	if tips:
		what = LineLesson.BUILD.get(st, what)
		if st in ["labeler", "packer"] and plan_click() == Vector2.INF and not _plan_for_them.is_empty():
			what = "That's far enough. Press Q to put the %s here." % ("labeler" if st == "labeler" else "packing table")
	if pad:
		what = what.replace("ress Q", "ress Y")
		what = what.replace("Click", "Press A").replace("click", "press A")
	_text.text = what + "\n" + (why if why != OK else "Belts and extras so far: $%d. You get it back if you take the line apart." % price(draft))
	_text.add_theme_color_override("font_color", NLStyle.PEACH if why != OK else NLStyle.CHALK)
	_btns["tips"].visible = only < 0
	_btns["tips"].text = "Hide tips" if tips else "Show tips"
	_btns["undo"].text = "Undo  (%s)" % ("X" if pad else "Right-click")
	_btns["undo"].disabled = st == "filler" or (only >= 0 and _pts().size() < 2)
	_btns["machine"].visible = st in ["labeler", "packer"]
	_btns["machine"].text = "%s here  (%s)" % ["Labeler" if st == "labeler" else "Packing table", "Y" if pad else "Q"]
	_btns["machine"].disabled = _btns["machine"].visible and machine_problem() != OK
	_btns["table"].visible = st in ["join", "labeler", "packer"]
	var big: bool = _btns["table"].visible and _on_table()
	_btns["table"].text = "%s $%d  (%s)" % ["Make it a big one" if big else "Round table here", LineSim.BIG_PRICE if big else LineSim.TABLE_PRICE, "LB" if pad else "T"]
	_btns["table"].disabled = _btns["table"].visible and table_problem() != OK
	_btns["turn"].visible = st in ["filler", "unload"]
	_btns["turn"].text = "Turn it round  (%s)" % ("RB" if pad else "R")
	_btns["done"].text = "%s  (%s)" % ["Done" if st == "done" else ("Never mind" if only >= 0 or _was != {} else "Finish later"), "B" if pad else "Esc"]
