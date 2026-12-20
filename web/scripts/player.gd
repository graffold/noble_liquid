extends CharacterBody2D
## Side-view brewer. Keyboard, virtual stick, and tap-to-walk share one mover.
## Floors lock Y unless the brewer is climbing a ladder.

const SPEED := 228.0
const DASH_SPEED := 392.0
const CLIMB := 210.0
const ACCEL := 1680.0
const FRICTION := 2100.0
const ARRIVE := 10.0
const STEP_TIME := 0.11
const DASH_TIME := 0.16
const WALL_PAD := 56.0

signal stepped
signal turned

var facing := Vector2.RIGHT
var touch_dir := Vector2.ZERO
var walk_target: Variant = null
var input_locked := false
var on_ladder := false
var floor_y := 430.0
var climb_min := 200.0
var climb_max := 680.0
var ladder_x := 70.0
var holding_pint := false

var _sprite: Sprite2D
var _pint: Sprite2D
var _idle := {}
var _walk := {}
var _anim_t := 0.0
var _step := 0
var _breath := 0.0
var _react := 0.0
var _stun := 0.0
var _dash := 0.0
var _base_scale := Vector2(2.0, 2.0)


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	collision_layer = 1
	collision_mask = 1
	max_slides = 6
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
	_pint = Sprite2D.new()
	_pint.texture = load("res://assets/sprites/props/pint.png")
	_pint.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_pint.centered = true
	_pint.scale = Vector2(1.7, 1.7)
	_pint.position = Vector2(14, -22)
	_pint.visible = false
	_pint.z_index = 2
	add_child(_pint)
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16, 18)
	col.shape = shape
	col.position = Vector2(0, 2)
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


func read_dir() -> Vector2:
	if input_locked or _stun > 0.0:
		return Vector2.ZERO
	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if touch_dir.length() > 0.18:
		return touch_dir
	if walk_target is Vector2:
		var to_target: Vector2 = walk_target - global_position
		if to_target.length() <= ARRIVE:
			walk_target = null
			return Vector2.ZERO
		return to_target.normalized()
	return dir


func _physics_process(delta: float) -> void:
	_stun = maxf(0.0, _stun - delta)
	_dash = maxf(0.0, _dash - delta)
	var dir := read_dir()
	if dir.length() > 1.0:
		dir = dir.normalized()
	if on_ladder:
		var wish := Vector2(0.0, dir.y * CLIMB)
		if absf(dir.y) > 0.08:
			velocity = velocity.move_toward(wish, ACCEL * delta)
		else:
			velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
		velocity.x = 0.0
	else:
		var pace := DASH_SPEED if _dash > 0.0 else SPEED
		var wish := Vector2(dir.x * pace, 0.0)
		if _dash > 0.0 and absf(dir.x) <= 0.08:
			wish.x = (1.0 if facing.x >= 0.0 else -1.0) * pace
		if absf(wish.x) > 0.08:
			velocity = velocity.move_toward(wish, ACCEL * delta * (1.6 if _dash > 0.0 else 1.0))
		else:
			velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
		velocity.y = 0.0
	var before := global_position
	move_and_slide()
	_corner_slide(dir, before)
	if on_ladder:
		global_position.x = ladder_x
		global_position.y = clampf(global_position.y, climb_min, climb_max)
	else:
		global_position.y = floor_y
		global_position.x = clampf(global_position.x, WALL_PAD, 1280.0 - WALL_PAD)
	var moving := velocity.length() > 18.0
	if moving:
		var prev_face := facing
		if on_ladder and absf(velocity.y) > 8.0:
			facing = Vector2.UP if velocity.y < 0.0 else Vector2.DOWN
		elif absf(velocity.x) > 8.0:
			facing = Vector2.RIGHT if velocity.x >= 0.0 else Vector2.LEFT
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
	_pint.visible = holding_pint
	if holding_pint:
		_pint.position = Vector2(14.0 if facing.x >= 0.0 else -14.0, -22.0 - sin(_breath) * 1.2)
		_pint.modulate = Color(1.15, 1.05, 0.72)
	_apply_pose(moving)


func _corner_slide(dir: Vector2, before: Vector2) -> void:
	if on_ladder:
		return
	if dir.length() < 0.08:
		return
	if get_slide_collision_count() == 0:
		return
	if global_position.distance_to(before) > 1.2:
		return
	var saved := global_position
	var axis := Vector2(dir.x, 0.0)
	if axis.length() < 0.08:
		return
	velocity = axis.normalized() * maxf(velocity.length(), SPEED * 0.55)
	move_and_slide()
	if global_position.distance_to(saved) < 0.35:
		global_position = saved


func grab_ladder(x: float) -> void:
	on_ladder = true
	ladder_x = x
	global_position.x = x
	velocity.x = 0.0
	walk_target = null
	_dash = 0.0


func leave_ladder(land_y: float, land_x: float = INF) -> void:
	on_ladder = false
	floor_y = land_y
	global_position.y = land_y
	if land_x != INF:
		global_position.x = land_x
	global_position.x = clampf(global_position.x, WALL_PAD, 1280.0 - WALL_PAD)
	velocity = Vector2.ZERO
	walk_target = null


func set_touch_dir(dir: Vector2) -> void:
	touch_dir = dir
	if dir.length() > 0.18:
		walk_target = null


func walk_to(point: Vector2) -> void:
	if input_locked or _stun > 0.0:
		return
	walk_target = point


func react() -> void:
	_react = 1.0


func stun(seconds: float = 0.85) -> void:
	_stun = seconds
	_dash = 0.0
	halt()
	_react = 1.0


func dash() -> void:
	if input_locked or _stun > 0.0 or on_ladder:
		return
	_dash = DASH_TIME
	_react = 1.0
	walk_target = null


func face(dir: Vector2) -> void:
	if dir.length() > 0.01:
		facing = dir.normalized()
		_apply_pose(false)


func halt() -> void:
	velocity = Vector2.ZERO
	walk_target = null
	touch_dir = Vector2.ZERO


func _apply_pose(moving: bool) -> void:
	var key := "right"
	if absf(facing.x) > absf(facing.y):
		key = "right" if facing.x > 0.0 else "left"
	elif facing.y < 0.0:
		key = "up"
	else:
		key = "down"
	if moving:
		_sprite.texture = _walk[key][_step]
	else:
		var idle_i := 1 if int(_breath) % 2 == 0 else 0
		_sprite.texture = _idle[key][idle_i]
	var bob := sin(_breath) * (1.6 if moving else 0.8)
	var pop := 1.0 + _react * 0.12
	_sprite.position = Vector2(0, -bob)
	_sprite.scale = _base_scale * pop
	_sprite.modulate = Color(1.0, 0.72, 0.72) if _stun > 0.0 else Color.WHITE
