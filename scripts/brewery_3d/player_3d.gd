# player_3d.gd
# HD-2D player for the 3D brewery: a CharacterBody3D (capsule) that walks/runs
# relative to the orbit camera, climbs stairs/ramps, and shows the SAME pixel
# brewer frames as the 2D game as a Y-billboard sprite. The 8-way animation is
# picked from the facing RELATIVE TO THE CAMERA, so turning the camera turns the
# sprite (same "<state>_<dir>" contract + west-mirroring as player_animator.gd).
#
# 3D BODY TEST: if the realistic MPFB brewer GLBs exist, the player is a rigged 3D
# model instead (Idle/Walk clips, faces its movement). Keys 1-5 swap body type.
extends CharacterBody3D

@export var walk_speed: float = 1.6     # m/s — matched to the walk clip's stride
@export var run_speed: float = 3.4
@export var accel: float = 14.0
@export var gravity: float = 18.0

## Body types (keys 1-5). Exported from Blender scene "Brewer3D" (MPFB2 humans).
const BODIES := [
	"res://assets/characters3d/brewer_skinny.glb",
	"res://assets/characters3d/brewer_femaleslim.glb",
	"res://assets/characters3d/brewer_muscular.glb",
	"res://assets/characters3d/brewer_femalefull.glb",
	"res://assets/characters3d/brewer_heavy.glb",
]
const BODY_NAMES := ["Skinny", "Slim (F)", "Muscular", "Full (F)", "Heavy-set"]
## The Walk clip covers ~1.35 m per loop at speed 1 (two ~0.67 m steps).
const WALK_CLIP_MPS := 1.35

## Set by the scene: the orbit camera rig (exposes `yaw`).
var camera_rig: Node3D = null

var _sprite: AnimatedSprite3D = null
var _facing: Vector3 = Vector3(0, 0, 1)
var _last_anim: String = ""
var _last_flip: bool = false
var _model: Node3D = null
var _anim: AnimationPlayer = null
var _body_index := 2
var _body_label: Label3D = null

func _ready() -> void:
	add_to_group("player")
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.35
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.26
	cap.height = 1.75
	cs.shape = cap
	cs.position = Vector3(0, 0.875, 0)
	add_child(cs)
	_build_sprite()
	_load_body(_body_index)

# ── 3D body (MPFB brewer GLB) ────────────────────────────────────────────────
func _load_body(i: int) -> void:
	if not ResourceLoader.exists(BODIES[i]):
		return
	var ps := load(BODIES[i]) as PackedScene
	if ps == null:
		return
	if _model:
		_model.queue_free()
	_model = ps.instantiate() as Node3D
	_model.name = "Body3D"
	add_child(_model)
	# The brewer GLBs were exported with the 5 BBL FV in the file — drop it from the body.
	for fv in _model.find_children("FV_*", "", true, false):
		fv.queue_free()
	if GouacheLook.enabled:
		GouacheLook.apply(_model)
	_body_index = i
	_sprite.visible = false
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	_anim = players[0] as AnimationPlayer if not players.is_empty() else null
	if _anim:
		for a in _anim.get_animation_list():
			_anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
		_anim.play(_clip("Idle"))
	_last_anim = ""
	if _body_label == null:
		_body_label = Label3D.new()
		_body_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_body_label.position = Vector3(0, 2.15, 0)
		_body_label.pixel_size = 0.003
		_body_label.font_size = 40
		_body_label.outline_size = 8
		add_child(_body_label)
	_body_label.text = "%d · %s" % [i + 1, BODY_NAMES[i]]

## Clip names from the GLB may carry a suffix — match by prefix.
func _clip(base: String) -> String:
	if _anim == null:
		return ""
	for a in _anim.get_animation_list():
		if String(a).begins_with(base):
			return a
	return ""

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k <= KEY_5:
			_load_body(k - KEY_1)

## Same frames as the 2D player: the created look if there is one, else the baked art.
## 2D scale: the player box is 56 px = 6 ft, art drawn at ×3 (baked) or ×2 (created).
func _build_sprite() -> void:
	_sprite = AnimatedSprite3D.new()
	_sprite.name = "BrewerSprite"
	_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_sprite.shaded = true
	_sprite.double_sided = true
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var metres_per_screen_px := 1.83 / 56.0
	var frames: SpriteFrames = null
	var art_scale := 3.0
	var offset := Vector2(0, -2)
	var pl := get_node_or_null("/root/PlayerLook")
	if pl and pl.get("customized") and pl.get("appearance") != null:
		frames = BrewerLookFrames.build(pl.get("appearance"))
		if frames != null and not frames.get_animation_names().is_empty():
			art_scale = 2.0
			offset = CharacterBuilder.SPRITE_OFFSET
		else:
			frames = null
	if frames == null:
		frames = load("res://art/player/player_frames.tres") as SpriteFrames
	_sprite.sprite_frames = frames
	_sprite.pixel_size = metres_per_screen_px * art_scale
	_sprite.offset = offset
	_sprite.position = Vector3(0, 0.9, 0)     # sprite centre ≈ body centre (as in 2D)
	add_child(_sprite)
	_play("idle_s", false)

func _physics_process(delta: float) -> void:
	var inp := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var yaw: float = float(camera_rig.get("yaw")) if camera_rig else 0.0
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))       # camera's forward on the floor
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var dir := right * inp.x - fwd * inp.y
	if dir.length() > 1.0:
		dir = dir.normalized()
	var running := Input.is_action_pressed("run")
	var spd := run_speed if running else walk_speed
	var target := dir * spd
	var t := 1.0 - exp(-accel * delta)
	velocity.x = lerpf(velocity.x, target.x, t)
	velocity.z = lerpf(velocity.z, target.z, t)
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	if dir.length() > 0.1:
		_facing = dir.normalized()
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	var moving := flat_speed > 0.3
	if _model:
		# glTF from Blender faces +Z; turn smoothly toward the movement direction.
		var target_yaw := atan2(_facing.x, _facing.z)
		_model.rotation.y = lerp_angle(_model.rotation.y, target_yaw, 1.0 - exp(-12.0 * delta))
		if _anim:
			var clip := _clip("Walk") if moving else _clip("Idle")
			if clip != "" and _anim.current_animation != clip:
				_anim.play(clip, 0.2)
			_anim.speed_scale = flat_speed / WALK_CLIP_MPS if moving else 1.0
		return
	var state := "idle"
	if moving:
		state = "run" if running else "walk"
	# Facing relative to the camera → 2D screen convention (+x right, +y toward viewer).
	var rel := Vector2(_facing.dot(right), -_facing.dot(fwd))
	var d := _dir_bucket(rel)
	_play_best(state, d[0], d[1])

func _play_best(state: String, base_dir: String, flip: bool) -> void:
	var frames := _sprite.sprite_frames
	if frames == null:
		return
	for cand in ["%s_%s" % [state, base_dir], "%s_s" % state, "idle_%s" % base_dir, "idle_s"]:
		if frames.has_animation(cand):
			_play(cand, flip)
			return

func _play(anim: String, flip: bool) -> void:
	if anim == _last_anim and flip == _last_flip:
		return
	_last_anim = anim
	_last_flip = flip
	_sprite.flip_h = flip
	if _sprite.sprite_frames and _sprite.sprite_frames.has_animation(anim):
		_sprite.play(anim)

## 8-way bucket, same mapping as PlayerAnimator.facing_to_dir (west = mirrored east).
static func _dir_bucket(v: Vector2) -> Array:
	if v == Vector2.ZERO:
		v = Vector2.DOWN
	var deg := fposmod(rad_to_deg(atan2(v.y, v.x)), 360.0)
	match int(round(deg / 45.0)) % 8:
		0: return ["e", false]
		1: return ["se", false]
		2: return ["s", false]
		3: return ["se", true]
		4: return ["e", true]
		5: return ["ne", true]
		6: return ["n", false]
		7: return ["ne", false]
	return ["s", false]
