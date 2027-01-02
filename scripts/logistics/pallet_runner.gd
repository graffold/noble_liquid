# pallet_runner.gd — someone from a player's own bottling line taking a pallet somewhere: fresh
# empties to the line, or full cases to the cold room (and a bare pallet back). They walk the
# same routes, lift the same way and pick the same places as the auto forklift; only slower.
# With "samples" they take a few from the filler to the lab instead, and come back. With "caps" or
# "labels" (LineStock) they bring a box from the supply rack. The line's forklift driver does the
# pallets on a forklift.
#   PalletRunner.send(line, "empties" | "cases" | "samples" | "caps" | "labels", person)      null = there's nothing to fetch,
#                                                             or nowhere to put it
class_name PalletRunner
extends AutoForklift

const PACE := 170.0
const DRIVING := 300.0
const Forklift := preload("res://scripts/logistics/forklift.gd")
const AT_LAB := 4.0                # seconds they're in there
const AT_SHELF := 1.0

var line: PackagingLine
var trip := ""
var person := 0
var _wait := AT_LAB
var _home := false                 # job done, walking back
var _left := Vector2.INF           # last place, to see which way they're facing
var _pose := "walk_down"
var _flip := false
var _step := 0.0

static func send(pl: PackagingLine, what: String, who: int, from: Vector2) -> PalletRunner:
	var r := PalletRunner.new()
	r.line = pl
	r.trip = what
	r.person = who
	r.dock = from + (OwnLineArt.PARK if r.drives() else Vector2.ZERO)
	r._wait = AT_LAB if what == "samples" else AT_SHELF
	r.speed = DRIVING if r.drives() else PACE
	r.name = "PalletRunner%d" % who
	pl.add_child(r)
	r.global_position = r.dock
	if not r._pick_job():
		pl.remove_child(r)
		r.free()
		return null
	return r

func drives() -> bool:
	return _pallets() and line._run.sim.driver() == person

func _pallets() -> bool:
	return trip in ["empties", "cases"]

func _ready() -> void:
	z_index = 3                    # not in "auto_forklifts": it's a person

func _pick_job() -> bool:
	if _home:
		return false
	if not _pallets():
		var there: Node2D = line.get_tree().current_scene.find_child("QALabDoor", true, false) if trip == "samples" else _rack()
		if there == null:
			return false
		if state == State.IDLE and not _path.is_empty():
			return true
		if there is SupplyRack:                        # either side of it will do
			return _set_path_to(there.global_position + Vector2(0, 34)) or _set_path_to(there.global_position + Vector2(0, -34))
		return _set_path_to(there.global_position + (Vector2(0, 40) if trip == "samples" else Vector2(-45, -70)))      # the storage is a row of pallets
	var j := {"kind": "infeed" if trip == "empties" else "outfeed", "line": line}
	if trip == "empties":
		j["pallet"] = _find_empties(line._run.expected_empties_var())
		j["spot"] = line._in_pad_offsets()[0]
	else:
		var s: Variant = line.slot_at(true)
		j["pallet"] = s["pallet"] if s != null else null
		if j["pallet"] != null:
			line._stamp_beer_data(j["pallet"])         # so it's stacked on the same beer
			var to := _cooler_destination(j["pallet"])
			if to.is_empty():
				return false
			j.merge(to)
	if j["pallet"] == null:
		return false
	_start(j)
	return state == State.TO_PICK

## The nearest supply rack, or the storage when there's none out.
func _rack() -> Node2D:
	var best := line.get_tree().current_scene.find_child("KegsStorage", true, false) as Node2D
	var far := INF
	for r: Node2D in line.get_tree().get_nodes_in_group("supply_racks"):
		if r.global_position.distance_to(dock) < far:
			far = r.global_position.distance_to(dock)
			best = r
	return best

# The forklift stops with its forks at the pallet, not on top of it, and carries it out in front.

func _start(j: Dictionary) -> void:
	super(j)
	if state == State.TO_PICK:
		_stop_short()

func _lift() -> void:
	super()
	if state == State.TO_DROP:
		_stop_short()

func _stop_short() -> void:
	var cut: float = Forklift.FORK_DISTANCE if drives() else 0.0
	while cut > 0.0 and not _path.is_empty():
		var end := _path[_path.size() - 1]
		var before := _path[_path.size() - 2] if _path.size() > 1 else global_position
		if end.distance_to(before) > cut:
			_path[_path.size() - 1] = end.move_toward(before, cut)
			return
		cut -= end.distance_to(before)
		_path.remove_at(_path.size() - 1)

func _carry_pallet() -> void:
	super()
	if drives() and carried != null and is_instance_valid(carried):
		carried.global_position = global_position + Vector2.UP.rotated(_heading) * Forklift.FORK_DISTANCE + Vector2(0, -8)
		carried.z_index = z_index + (1 if cos(_heading) < 0.0 else -1)          # nearer us than the truck, or behind it

func _release_carried(at: Vector2) -> void:
	if drives() and state == State.LOWERING and at == global_position and job.get("kind") == "infeed":
		at = job.line.global_position + job.spot
	super(at)

func _finish() -> void:
	var was := job
	super()
	if _home or was.is_empty():
		return
	_home = true
	if not _set_path_to(dock):
		_path = PackedVector2Array([dock])

func _physics_process(delta: float) -> void:
	if _left == Vector2.INF:
		_left = global_position
	if not _pallets():
		_poll = 1.0                                    # no pallets for them
	super(delta * get_node("/root/TimeManager").time_scale)
	if not _pallets() and not _home and _path.is_empty():
		_wait -= delta * get_node("/root/TimeManager").time_scale
		visible = trip != "samples"
		if _wait <= 0.0:
			visible = true
			_home = true
			if not _set_path_to(dock):
				_path = PackedVector2Array([dock])
	var went := global_position - _left
	_left = global_position
	if went.length() > 0.1:
		_step += delta
		if absf(went.x) > absf(went.y):
			_pose = "walk_side"
			_flip = went.x < 0.0
		else:
			_pose = "walk_down" if went.y > 0.0 else "walk_up"
	if _home and _path.is_empty() and state == State.IDLE:
		set_physics_process(false)
		line.runner_back(self)

func _exit_tree() -> void:
	_release_carried(global_position)                  # never leave with it
	super()

func _draw() -> void:
	if drives():
		OwnLineArt.draw_truck(self, Vector2.ZERO, _heading, person)
		return
	var pics := OwnLineArt.folk(person, _pose)
	if pics.is_empty():
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1 if _flip else 1, 1))
	draw_circle(Vector2(0, 2), 10.0, Color(0, 0, 0, 0.2))
	var t: Texture2D = pics[int(_step * CharacterBuilder.WALK_FPS) % pics.size()]
	draw_texture(t, Vector2(-t.get_width() * 0.5, 4.0 - t.get_height()))
	draw_set_transform(Vector2.ZERO)
	if _home and not _pallets() and trip != "samples" and _pose != "walk_up":
		var box := OwnLineArt.pic("label_roll" if trip == "labels" else "carton")
		draw_texture_rect(box, Rect2(-box.get_size() * 0.25 + Vector2(0, -16), box.get_size() * 0.5), false)
