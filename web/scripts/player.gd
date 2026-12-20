extends CharacterBody2D
## Walk the brewery floor. Keyboard, virtual stick, and tap-to-walk share one mover.

const SPEED := 220.0
const ARRIVE := 10.0

var facing := Vector2.DOWN
var touch_dir := Vector2.ZERO
var walk_target: Variant = null
var input_locked := false

var _sprite: Sprite2D
var _idle := {}
var _walk := {}
var _anim_t := 0.0
var _step := 0


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	collision_layer = 1
	collision_mask = 1
	_idle = {
		"front": load("res://assets/player/idle_front.png"),
		"side": load("res://assets/player/idle_side.png"),
		"back": load("res://assets/player/idle_back.png"),
	}
	_walk = {
		"front": _frames("front"),
		"side": _frames("side"),
		"back": _frames("back"),
	}
	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.centered = true
	_sprite.offset = Vector2(0, -28)
	_sprite.scale = Vector2(1.55, 1.55)
	add_child(_sprite)
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(22, 16)
	col.shape = shape
	col.position = Vector2(0, 4)
	add_child(col)
	_apply_pose(false)


func _frames(facing_name: String) -> Array:
	var frames: Array = []
	for i in 4:
		frames.append(load("res://assets/player/walk_%s_%d.png" % [facing_name, i]))
	return frames


func _physics_process(delta: float) -> void:
	var dir := Vector2.ZERO
	if not input_locked:
		dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if touch_dir.length() > 0.18:
			dir = touch_dir
			walk_target = null
		elif walk_target is Vector2:
			var to_target: Vector2 = walk_target - global_position
			if to_target.length() <= ARRIVE:
				walk_target = null
			else:
				dir = to_target.normalized()
	if dir.length() > 1.0:
		dir = dir.normalized()
	velocity = dir * SPEED
	move_and_slide()
	var moving := dir.length() > 0.12
	if moving:
		facing = dir
		_anim_t += delta
		if _anim_t >= 0.12:
			_anim_t = 0.0
			_step = (_step + 1) % 4
	_apply_pose(moving)


func set_touch_dir(dir: Vector2) -> void:
	touch_dir = dir
	if dir.length() > 0.18:
		walk_target = null


func walk_to(point: Vector2) -> void:
	if input_locked:
		return
	walk_target = point


func _apply_pose(moving: bool) -> void:
	var key := "front"
	var flip := false
	if absf(facing.x) > absf(facing.y):
		key = "side"
		flip = facing.x < 0.0
	elif facing.y < 0.0:
		key = "back"
	_sprite.flip_h = flip
	if moving:
		_sprite.texture = _walk[key][_step]
	else:
		_sprite.texture = _idle[key]
