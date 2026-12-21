extends CharacterBody2D
## Walk the brewery floor. Keyboard, D-pad, stick, and tap-to-walk share one mover.

const SPEED := 252.0
const ACCEL := 2480.0
const FRICTION := 2860.0
const ARRIVE := 8.0
const STEP_TIME := 0.09
const NUDGE_STEP := 3.0
const NUDGE_MAX := 18.0

signal stepped
signal turned

var facing := Vector2.DOWN
var touch_dir := Vector2.ZERO
var walk_target: Variant = null
var input_locked := false
var openings: Array = []

var _sprite: Sprite2D
var _idle := {}
var _walk := {}
var _anim_t := 0.0
var _step := 0
var _breath := 0.0
var _react := 0.0
var _face_key := "down"
var _base_scale := Vector2(2.0, 2.0)
var _snap_four := true


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	collision_layer = 1
	collision_mask = 1
	max_slides = 8
	_idle = {
		"down": _idle_frames("down"),
		"up": _idle_frames("up"),
		"left": _idle_frames("left"),
		"right": _idle_frames("right"),
	}
	_walk = {
		"down": _frames("down"),
		"up": _frames("up"),
		"left": _frames("left"),
		"right": _frames("right"),
	}
	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.centered = true
	_sprite.offset = Vector2(0, -16)
	_sprite.scale = _base_scale
	add_child(_sprite)
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 12)
	col.shape = shape
	col.position = Vector2(0, 5)
	add_child(col)
	_apply_pose(false)


func _idle_frames(facing_name: String) -> Array:
	return [
		load("res://assets/sprites/player/idle_%s_0.png" % facing_name),
		load("res://assets/sprites/player/idle_%s_1.png" % facing_name),
	]


func _frames(facing_name: String) -> Array:
	var frames: Array = []
	for i in 4:
		frames.append(load("res://assets/sprites/player/walk_%s_%d.png" % [facing_name, i]))
	return frames


func _physics_process(delta: float) -> void:
	var dir := Vector2.ZERO
	var from_pointer := false
	if not input_locked:
		dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if touch_dir.length() > 0.18:
			dir = touch_dir
			walk_target = null
		elif walk_target is Vector2:
			from_pointer = true
			var to_target: Vector2 = walk_target - global_position
			if to_target.length() <= ARRIVE:
				walk_target = null
			else:
				dir = to_target.normalized()
	if dir.length() > 1.0:
		dir = dir.normalized()
	if _snap_four and not from_pointer and dir.length() > 0.08:
		dir = _four_way(dir)
	var wish := dir * SPEED
	if dir.length() > 0.08:
		velocity = velocity.move_toward(wish, ACCEL * delta)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
	var before := global_position
	move_and_slide()
	_corner_slide(dir, before)
	_nudge_into_openings(dir)
	var moving := velocity.length() > 16.0 or global_position.distance_to(before) > 0.4
	if moving:
		var prev_face := facing
		var face_src := dir if dir.length() > 0.08 else velocity
		facing = _four_way(face_src) if face_src.length() > 0.08 else facing
		if facing.dot(prev_face) < 0.35:
			turned.emit()
		_anim_t += delta
		if _anim_t >= STEP_TIME:
			_anim_t = 0.0
			_step = (_step + 1) % 4
			if _step % 2 == 0:
				stepped.emit()
	_breath += delta * (8.0 if moving else 2.4)
	_react = maxf(0.0, _react - delta * 4.6)
	_apply_pose(moving)


func _four_way(dir: Vector2) -> Vector2:
	if absf(dir.x) > absf(dir.y):
		return Vector2(signf(dir.x), 0.0)
	if absf(dir.y) > 0.0:
		return Vector2(0.0, signf(dir.y))
	return Vector2.ZERO


func _corner_slide(dir: Vector2, before: Vector2) -> void:
	if dir.length() < 0.08:
		return
	var moved := global_position.distance_to(before)
	var blocked := get_slide_collision_count() > 0
	if not blocked and moved > 1.4:
		return
	var saved := global_position
	# Keep the free axis when a corner or furniture edge catches the hitbox.
	var axis := Vector2(dir.x, 0.0) if absf(dir.x) >= absf(dir.y) else Vector2(0.0, dir.y)
	if axis.length() > 0.08:
		velocity = axis.normalized() * maxf(velocity.length(), SPEED * 0.72)
		move_and_slide()
	if global_position.distance_to(saved) < 0.45:
		global_position = saved
		var other := Vector2(0.0, dir.y) if absf(axis.x) > 0.0 else Vector2(dir.x, 0.0)
		if other.length() > 0.08:
			velocity = other.normalized() * maxf(SPEED * 0.72, 48.0)
			move_and_slide()
	if global_position.distance_to(before) > 0.8:
		return
	# Perpendicular nudge: slide the body into the clear path instead of dead-stopping.
	var travel := dir.normalized()
	var perp := Vector2(-travel.y, travel.x)
	for sign in [-1.0, 1.0]:
		var dist := NUDGE_STEP
		while dist <= NUDGE_MAX:
			var offset: Vector2 = perp * sign * dist
			if not test_move(global_transform, offset):
				global_position += offset
				velocity = travel * SPEED * 0.7
				move_and_slide()
				if global_position.distance_to(before) > 0.8:
					return
			dist += NUDGE_STEP
	global_position = saved if global_position.distance_to(before) < 0.35 else global_position


func _nudge_into_openings(dir: Vector2) -> void:
	if dir.length() < 0.08 or openings.is_empty():
		return
	var best: Vector2 = Vector2.ZERO
	var best_d := 92.0
	var found := false
	for item in openings:
		if typeof(item) != TYPE_VECTOR2:
			continue
		var point: Vector2 = item
		var d := global_position.distance_to(point)
		if d < best_d:
			best_d = d
			best = point
			found = true
	if not found:
		return
	var toward := best - global_position
	if toward.dot(dir) < 0.05:
		return
	# If we are walking at a doorway but clipping a jamb, ease onto the centerline.
	if absf(dir.x) >= absf(dir.y):
		var dy := best.y - global_position.y
		if absf(dy) > 1.5 and absf(dy) < 36.0:
			var shift := Vector2(0.0, signf(dy) * minf(absf(dy), 4.0))
			if not test_move(global_transform, shift):
				global_position += shift
	else:
		var dx := best.x - global_position.x
		if absf(dx) > 1.5 and absf(dx) < 36.0:
			var shift := Vector2(signf(dx) * minf(absf(dx), 4.0), 0.0)
			if not test_move(global_transform, shift):
				global_position += shift


func set_touch_dir(dir: Vector2) -> void:
	touch_dir = dir
	if dir.length() > 0.18:
		walk_target = null


func set_openings(points: Array) -> void:
	openings = points


func walk_to(point: Vector2) -> void:
	if input_locked:
		return
	walk_target = point


func react() -> void:
	_react = 1.0


func face(dir: Vector2) -> void:
	if dir.length() > 0.01:
		facing = _four_way(dir)
		_apply_pose(false)


func halt() -> void:
	velocity = Vector2.ZERO
	walk_target = null
	touch_dir = Vector2.ZERO


func _apply_pose(moving: bool) -> void:
	var key := "down"
	if absf(facing.x) > absf(facing.y):
		key = "right" if facing.x > 0.0 else "left"
	elif facing.y < 0.0:
		key = "up"
	_face_key = key
	_sprite.flip_h = false
	if moving:
		_sprite.texture = _walk[key][_step]
	else:
		var idle_i := 1 if int(_breath) % 2 == 0 else 0
		_sprite.texture = _idle[key][idle_i]
	var bob := sin(_breath) * (1.4 if moving else 0.7)
	var pop := 1.0 + _react * 0.12
	_sprite.position = Vector2(0, -bob)
	_sprite.scale = _base_scale * pop
