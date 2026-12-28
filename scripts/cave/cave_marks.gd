# cave_marks.gd — marks on the rock you can read (user 12-28): cracks in rock
# you've started on, and the pale bloom that grows toward a wild yeast cavern's
# way in (CaveState.explore.bloom_on). Drawn under the fog, so you only see them
# where you've been.
extends Node2D

const ART := "res://assets/cave_explore/"

var ctrl: Node = null       # cave_dig_controller
var _bloom: Dictionary = {}    # Vector3i -> 1..3
var _cracks: Dictionary = {}   # Vector3i -> 1..3
var _bloom_art: Array = []
var _crack_art: Array = []

func _ready() -> void:
	name = "RockMarks"
	z_index = 1   # over the rock, under rails, ladders and pipes
	for i in range(1, 4):
		_bloom_art.append(load(ART + "yeast_bloom_%d.png" % i))
		_crack_art.append(load(ART + "rock_crack_%d.png" % i))

func show_floor(row: int) -> void:
	var cs = get_node("/root/CaveState")
	_bloom = cs.explore.bloom_on(row)
	_cracks.clear()
	for c in cs._modified:
		if c.y == row:
			_read_crack(cs, c)
	queue_redraw()

func refresh_bloom(row: int) -> void:
	_bloom = get_node("/root/CaveState").explore.bloom_on(row)
	queue_redraw()

func cell_changed(c: Vector3i) -> void:
	_read_crack(get_node("/root/CaveState"), c)
	queue_redraw()

## How far through the rock you are, as 1..3.
func _read_crack(cs, c: Vector3i) -> void:
	_cracks.erase(c)
	var cell: Dictionary = cs.get_cell(c.x, c.y, c.z)
	if int(cell.get("state", 0)) == cs.CellState.HOLLOW:
		return
	var whole: int = int(cs.cell_at(c.x, c.y, c.z).get("hits_required", 0))
	var left: int = int(cell.get("hits_required", 0))
	if whole > 1 and left < whole:
		_cracks[c] = clampi(ceili(3.0 * float(whole - left) / float(whole - 1)), 1, 3)

func _draw() -> void:
	var size := Vector2(ctrl.CELL_W, ctrl.CELL_H)
	for c in _bloom:
		_stamp(_bloom_art[int(_bloom[c]) - 1], c, size)
	for c in _cracks:
		_stamp(_crack_art[int(_cracks[c]) - 1], c, size)

func _stamp(tex: Texture2D, c: Vector3i, size: Vector2) -> void:
	# turned a different way on each square, so the same picture doesn't repeat
	draw_set_transform(ctrl.uv_to_world_center(ctrl._uv_of(c)), float(absi(hash(c)) % 4) * PI / 2.0)
	draw_texture_rect(tex, Rect2(-size / 2.0, size), false)
	draw_set_transform(Vector2.ZERO)
