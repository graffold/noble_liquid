extends Node2D
## Brad — a taproom "regular". He sits at his stool nursing a pint, then every so
## often gets up, wanders the floor, and comes back to sit down again.
## Sprites are the rendered voxel-Brad poses in res://art/characters/poses/,
## shot at a ~25° top-down angle to match the game camera. Walk has proper
## front / back / side facing.

@export var seat_pos: Vector2 = Vector2(170, 245)      # ground spot at his stool
@export var sprite_scale: float = 0.11                 # ~ player size (~60px tall)
@export var sit_seconds: float = 9.0
@export var walk_seconds: float = 8.0
@export var walk_speed: float = 45.0
@export var wander_min: Vector2 = Vector2(130, 300)
@export var wander_max: Vector2 = Vector2(760, 500)
@export var sit_offset: Vector2 = Vector2(0, -30)       # nudge so feet sit right
@export var walk_offset: Vector2 = Vector2(0, -30)

const WALK_FRONT := "res://art/characters/poses/brad_walk_front.png"
const WALK_BACK := "res://art/characters/poses/brad_walk_back.png"
const WALK_SIDE := "res://art/characters/poses/brad_walk_side.png"
const SIT_TEX := "res://art/characters/poses/brad_sit_drink.png"
const STAND_TEX := "res://art/characters/poses/brad_stand_drink.png"
const WALK_FRAMES := 8
const FRAME_W := 300
const FRAME_H := 520

var _spr: AnimatedSprite2D
var _state: String = "sit"
var _timer: float = 0.0
var _target: Vector2 = Vector2.ZERO


func _ready() -> void:
	_spr = AnimatedSprite2D.new()
	add_child(_spr)
	_spr.scale = Vector2(sprite_scale, sprite_scale)
	_spr.sprite_frames = _build_frames()
	position = seat_pos
	_enter_sit()


func _add_walk_anim(sf: SpriteFrames, anim: String, sheet_path: String) -> void:
	sf.add_animation(anim)
	sf.set_animation_loop(anim, true)
	sf.set_animation_speed(anim, 11.0)
	var sheet: Texture2D = load(sheet_path)
	if sheet != null:
		for i in range(WALK_FRAMES):
			var at := AtlasTexture.new()
			at.atlas = sheet
			at.region = Rect2(i * FRAME_W, 0, FRAME_W, FRAME_H)
			sf.add_frame(anim, at)


func _add_pose_anim(sf: SpriteFrames, anim: String, tex_path: String) -> void:
	sf.add_animation(anim)
	sf.set_animation_loop(anim, true)
	var t: Texture2D = load(tex_path)
	if t != null:
		sf.add_frame(anim, t)


func _build_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()
	sf.remove_animation("default")
	_add_walk_anim(sf, "walk_down", WALK_FRONT)
	_add_walk_anim(sf, "walk_up", WALK_BACK)
	_add_walk_anim(sf, "walk_side", WALK_SIDE)
	_add_pose_anim(sf, "sit", SIT_TEX)
	_add_pose_anim(sf, "stand", STAND_TEX)
	return sf


func _enter_sit() -> void:
	_state = "sit"
	_timer = sit_seconds
	position = seat_pos
	_spr.offset = sit_offset
	_spr.flip_h = false
	_spr.play("sit")


func _enter_stand_up() -> void:
	_state = "standup"
	_timer = 1.1
	_spr.offset = walk_offset
	_spr.flip_h = false
	_spr.play("stand")


func _enter_walk() -> void:
	_state = "walk"
	_timer = walk_seconds
	_pick_target()


func _pick_target() -> void:
	_target = Vector2(randf_range(wander_min.x, wander_max.x),
		randf_range(wander_min.y, wander_max.y))


func _enter_return() -> void:
	_state = "return"
	_target = seat_pos


func _enter_sit_down() -> void:
	_state = "sitdown"
	_timer = 0.9
	_spr.offset = walk_offset
	_spr.flip_h = false
	_spr.play("stand")


func _process(delta: float) -> void:
	match _state:
		"sit":
			_timer -= delta
			if _timer <= 0.0:
				_enter_stand_up()
		"standup":
			_timer -= delta
			if _timer <= 0.0:
				_enter_walk()
		"walk":
			_timer -= delta
			_move_toward(_target, delta)
			if position.distance_to(_target) < 8.0:
				_pick_target()
			if _timer <= 0.0:
				_enter_return()
		"return":
			_move_toward(_target, delta)
			if position.distance_to(_target) < 6.0:
				_enter_sit_down()
		"sitdown":
			_timer -= delta
			if _timer <= 0.0:
				_enter_sit()


func _move_toward(t: Vector2, delta: float) -> void:
	var dir: Vector2 = t - position
	if dir.length() <= 1.0:
		return
	dir = dir.normalized()
	position += dir * walk_speed * delta
	_spr.offset = walk_offset
	# pick facing from the dominant axis (side view flips for left)
	var anim := "walk_down"
	if absf(dir.x) > absf(dir.y):
		anim = "walk_side"
		_spr.flip_h = dir.x < 0.0
	else:
		anim = "walk_down" if dir.y > 0.0 else "walk_up"
		_spr.flip_h = false
	if _spr.animation != anim:
		_spr.play(anim)
