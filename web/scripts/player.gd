extends CharacterBody2D
## Walk the brewery floor. Keyboard, virtual stick, and tap-to-walk share one mover.

const SPEED := 236.0
const ACCEL := 1680.0
const FRICTION := 2100.0
const ARRIVE := 10.0
const STEP_TIME := 0.11

signal stepped
signal turned

var facing := Vector2.DOWN
var touch_dir := Vector2.ZERO
var walk_target: Variant = null
var input_locked := false

var _sprite: Sprite2D
var _idle := {}
var _walk := {}
var _anim_t := 0.0
var _step := 0
var _breath := 0.0
var _react := 0.0
var _face_key := "front"
var _base_scale := Vector2(1.55, 1.55)


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	collision_layer = 1
	collision_mask = 1
	max_slides = 6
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
	_sprite.scale = _base_scale
	add_child(_sprite)
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(18, 14)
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
	var wish := dir * SPEED
	if dir.length() > 0.08:
		velocity = velocity.move_toward(wish, ACCEL * delta)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
	var before := global_position
	move_and_slide()
	_corner_slide(dir, before)
	var moving := velocity.length() > 18.0
	if moving:
		var prev_face := facing
		facing = velocity.normalized() if velocity.length() > 8.0 else dir
		if facing.dot(prev_face) < 0.35:
			turned.emit()
		_anim_t += delta
		if _anim_t >= STEP_TIME:
			_anim_t = 0.0
			_step = (_step + 1) % 4
			if _step % 2 == 0:
				stepped.emit()
	_breath += delta * (7.2 if moving else 2.4)
	_react = maxf(0.0, _react - delta * 4.6)
	_apply_pose(moving)


func _corner_slide(dir: Vector2, before: Vector2) -> void:
	if dir.length() < 0.08:
		return
	if get_slide_collision_count() == 0:
		return
	if global_position.distance_to(before) > 1.2:
		return
	# Forgiving corner assist: if a diagonal snags, keep the stronger axis.
	var saved := global_position
	var axis := Vector2(dir.x, 0.0) if absf(dir.x) >= absf(dir.y) else Vector2(0.0, dir.y)
	velocity = axis.normalized() * maxf(velocity.length(), SPEED * 0.55)
	move_and_slide()
	if global_position.distance_to(saved) < 0.35:
		global_position = saved
		var other := Vector2(0.0, dir.y) if axis.x != 0.0 else Vector2(dir.x, 0.0)
		if other.length() > 0.08:
			velocity = other.normalized() * maxf(SPEED * 0.55, 40.0)
			move_and_slide()


func set_touch_dir(dir: Vector2) -> void:
	touch_dir = dir
	if dir.length() > 0.18:
		walk_target = null


func walk_to(point: Vector2) -> void:
	if input_locked:
		return
	walk_target = point


func react() -> void:
	_react = 1.0


func face(dir: Vector2) -> void:
	if dir.length() > 0.01:
		facing = dir.normalized()
		_apply_pose(false)


func halt() -> void:
	velocity = Vector2.ZERO
	walk_target = null
	touch_dir = Vector2.ZERO


func _apply_pose(moving: bool) -> void:
	var key := "front"
	var flip := false
	if absf(facing.x) > absf(facing.y):
		key = "side"
		flip = facing.x < 0.0
	elif facing.y < 0.0:
		key = "back"
	if key != _face_key:
		_face_key = key
	_sprite.flip_h = flip
	if moving:
		_sprite.texture = _walk[key][_step]
	else:
		_sprite.texture = _idle[key]
	var bob := sin(_breath) * (2.4 if moving else 1.3)
	var squash := 1.0 + sin(_breath * (2.0 if moving else 1.0)) * (0.045 if moving else 0.02)
	var pop := 1.0 + _react * 0.16
	_sprite.position = Vector2(0, -bob)
	_sprite.scale = Vector2(_base_scale.x * pop / squash, _base_scale.y * pop * squash)
