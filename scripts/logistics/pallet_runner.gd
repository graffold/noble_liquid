# pallet_runner.gd — someone from a player's own bottling line taking a pallet somewhere: fresh
# empties to the line, or full cases to the cold room (and a bare pallet back). They walk the
# same routes, lift the same way and pick the same places as the auto forklift; only slower.
# With "samples" they take a few from the filler to the lab instead, and come back.
#   PalletRunner.send(line, "empties" | "cases" | "samples", person)      null = there's nothing to fetch,
#                                                             or nowhere to put it
class_name PalletRunner
extends AutoForklift

const PACE := 170.0
const AT_LAB := 4.0                # seconds they're in there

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
	r.dock = from
	r.speed = PACE
	r.name = "PalletRunner%d" % who
	pl.add_child(r)
	r.global_position = from
	if not r._pick_job():
		pl.remove_child(r)
		r.free()
		return null
	return r

func _ready() -> void:
	z_index = 3                    # not in "auto_forklifts": it's a person

func _pick_job() -> bool:
	if _home:
		return false
	if trip == "samples":
		var door: Node2D = line.get_tree().current_scene.find_child("QALabDoor", true, false)
		return door != null and (state == State.IDLE and not _path.is_empty() or _set_path_to(door.global_position + Vector2(0, 40)))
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
	if trip == "samples":
		_poll = 1.0                                    # no pallets for them
	super(delta * get_node("/root/TimeManager").time_scale)
	if trip == "samples" and not _home and _path.is_empty():
		_wait -= delta * get_node("/root/TimeManager").time_scale
		visible = false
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
	var pics := OwnLineArt.folk(person, _pose)
	if pics.is_empty():
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1 if _flip else 1, 1))
	draw_circle(Vector2(0, 2), 10.0, Color(0, 0, 0, 0.2))
	var t: Texture2D = pics[int(_step * CharacterBuilder.WALK_FPS) % pics.size()]
	draw_texture(t, Vector2(-t.get_width() * 0.5, 4.0 - t.get_height()))
	draw_set_transform(Vector2.ZERO)
