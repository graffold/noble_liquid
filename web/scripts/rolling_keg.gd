extends Node2D
## Loose oak keg. B kicks it down the hallway so it can bowl a rival over.

signal smashed
signal hit_body(target: Node2D)

const ROLL_SPEED := 460.0
const FRICTION := 38.0
const HIT_RADIUS := 34.0

var floor_id := "taproom"
var floor_y := 430.0
var left_x := 88.0
var right_x := 1192.0
var rolling := false
var vel := 0.0
var _sprite: Sprite2D
var _spin := 0.0
var _hit: Dictionary = {}


func setup(floor: String, y: float, x: float) -> void:
	floor_id = floor
	floor_y = y
	position = Vector2(x, y)
	z_index = 5
	_sprite = Sprite2D.new()
	_sprite.texture = load("res://assets/sprites/props/barrel_h.png")
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2(1.7, 1.7)
	_sprite.centered = true
	_sprite.offset = Vector2(0, -10)
	add_child(_sprite)


func kick(dir: float) -> void:
	if rolling:
		return
	rolling = true
	vel = (1.0 if dir >= 0.0 else -1.0) * ROLL_SPEED
	_hit.clear()


func reset_to(x: float) -> void:
	rolling = false
	vel = 0.0
	_spin = 0.0
	_hit.clear()
	position = Vector2(x, floor_y)
	rotation = 0.0
	if _sprite:
		_sprite.rotation = 0.0


func _process(delta: float) -> void:
	position.y = floor_y
	if not rolling:
		if _sprite:
			_sprite.rotation = 0.0
		return
	position.x += vel * delta
	_spin += vel * delta * 0.045
	if _sprite:
		_sprite.rotation = _spin
	vel = move_toward(vel, 0.0, FRICTION * delta)
	if position.x <= left_x or position.x >= right_x or absf(vel) < 42.0:
		position.x = clampf(position.x, left_x, right_x)
		rolling = false
		vel = 0.0
		smashed.emit()


func try_hit(target: Node2D) -> bool:
	if not rolling or target == null or not is_instance_valid(target):
		return false
	var id := target.get_instance_id()
	if _hit.has(id):
		return false
	if absf(target.position.y - floor_y) > 36.0:
		return false
	if absf(target.position.x - position.x) > HIT_RADIUS:
		return false
	_hit[id] = true
	hit_body.emit(target)
	return true
