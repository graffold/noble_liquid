# pick_swing.gd — the pickaxe swing (user 12-28: "the swinging motions").
# Digging used to happen the instant you pressed E, with only a white flash.
# Now the pick winds up, comes down, and the rock takes the hit when it LANDS.
#   • Hold E (pad A) to keep swinging, walking as the rock opens up.
#   • Or tap along: press again just as the pick lands for a CLEAN strike. Same
#     damage, but it takes 10 minutes of the day instead of 15.
# The controller still decides what a hit does (swing_landed()).
extends Node2D

enum { IDLE, WIND_UP, STRIKE, RECOVER }

const WIND_UP_SEC := 0.17
const STRIKE_SEC := 0.07
const RECOVER_SEC := 0.21      # also the window for a clean strike
const BACK := deg_to_rad(125.0)    # how far behind the target the pick is raised
const LAND := deg_to_rad(18.0)     # where the handle is when the point bites
const PICK_PX := 58.0
const ART := "res://assets/cave_explore/"
const CLEAN_COLOR := Color(1.0, 0.86, 0.42)

var ctrl: Node = null          # cave_dig_controller
var _phase: int = IDLE
var _t: float = 0.0
var _target: Vector3i
var _facing := Vector2.DOWN
var _angle: float = 0.0        # the handle's direction
var _from: float = 0.0
var _clean := false            # this swing was timed right
var _next := false             # another press is waiting
var _next_clean := false
var _early := false            # pressed before the pick landed: no clean strike this time
var _holding := false          # E is still down from a press that started a swing
var _pick := Sprite2D.new()
var _shake_t: float = 0.0
var _body: Node2D = null       # the brewer's sprite, which leans into it
var _body_home := Vector2.ZERO

func _ready() -> void:
	name = "PickSwing"
	z_index = 6
	_pick.centered = false
	_pick.offset = Vector2(-64, -128)   # the picture's grip end sits in the hand
	_pick.scale = Vector2.ONE * (PICK_PX / 128.0)
	add_child(_pick)
	hide()

func is_swinging() -> bool:
	return _phase != IDLE

## E was pressed.
func press() -> void:
	_holding = true
	match _phase:
		IDLE:
			_begin(false)
		WIND_UP, STRIKE:
			_early = true
			_next = true
		RECOVER:
			_next = true
			_next_clean = not _early

## Rock you can't break: stop, so holding E doesn't hammer on it.
func stop() -> void:
	_holding = false
	_next = false

func _begin(clean: bool) -> void:
	_next = false
	_next_clean = false
	var target: Vector3i = ctrl.swing_target()
	if target.x <= -99999:
		_rest()
		return
	_target = target
	_facing = Vector2(ctrl._facing_offset())
	_clean = clean
	_early = false
	_pick.texture = load(ART + _pick_art())
	if _phase == IDLE:
		_angle = _raised() + _side() * 0.7
	_from = _angle
	_phase = WIND_UP
	_t = 0.0
	show()

func _rest() -> void:
	_phase = IDLE
	hide()
	_lean(0.0)

func _pick_art() -> String:
	var inv = get_node_or_null("/root/CraftingInventory")
	for tier in ["steel", "iron"]:
		if inv and int(inv.get_count(tier + "_pickaxe")) > 0:
			return "pick_%s.png" % tier
	return "pick_old.png"

## Swung over the shoulder: clockwise, or the other way round facing west.
func _side() -> float:
	return -1.0 if _facing.x < 0.0 else 1.0

func _raised() -> float:
	return _facing.angle() - _side() * BACK

func _landed() -> float:
	return _facing.angle() - _side() * LAND

func _process(delta: float) -> void:
	_shake(delta)
	if not Input.is_action_pressed("interact"):
		_holding = false
	if _phase == IDLE:
		if _holding and ctrl.can_swing():
			_begin(false)   # held E and walked up to more rock
		return
	_t += delta
	match _phase:
		WIND_UP:
			var k := minf(1.0, _t / WIND_UP_SEC)
			_angle = lerpf(_from, _raised(), 1.0 - pow(1.0 - k, 3.0))
			_lean(-3.0 * k)
			if k >= 1.0:
				_phase = STRIKE
				_t = 0.0
		STRIKE:
			var k := minf(1.0, _t / STRIKE_SEC)
			_angle = lerpf(_raised(), _landed(), k * k)
			_lean(lerpf(-3.0, 6.0, k))
			if k >= 1.0:
				_phase = RECOVER
				_t = 0.0
				_hit()
		RECOVER:
			var k := minf(1.0, _t / RECOVER_SEC)
			_angle = _landed() - _side() * 0.32 * sin(k * PI * 0.5)   # bounces off the rock
			_lean(6.0 * (1.0 - k))
			if k >= 1.0:
				if _next or (_holding and ctrl.can_swing()):
					_begin(_next_clean)
				else:
					_rest()
	var player: Node2D = ctrl._player_node()
	if player:
		global_position = player.global_position + _facing * 8.0 + Vector2(0, -8)
	_pick.rotation = _angle + PI / 2.0
	_pick.flip_h = _side() < 0.0

func _hit() -> void:
	var result: Dictionary = ctrl.swing_landed(_target, _clean)
	if result.is_empty():
		return   # walked away mid-swing
	var broke: bool = bool(result.get("done", false))
	if not bool(result.get("ok", false)):
		stop()
		_chips(4, Color(1.0, 0.9, 0.6), 0.25)   # sparks: it rings off
		return
	_chips(16 if broke else 8, Color(0.62, 0.58, 0.54), 0.45)
	if _clean:
		_chips(7, CLEAN_COLOR, 0.4)
		_say_clean()
	_shake_t = 0.16 if broke else 0.09

## Bits flying back off the face of the rock.
func _chips(n: int, color: Color, life: float) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = n
	p.lifetime = life
	p.direction = -_facing
	p.spread = 62.0
	p.initial_velocity_min = 50.0
	p.initial_velocity_max = 150.0
	p.gravity = Vector2(0, 260)
	p.scale_amount_min = 1.5
	p.scale_amount_max = 4.5
	p.color = color
	p.z_index = 11
	p.position = ctrl.uv_to_world_center(ctrl._uv_of(_target)) - _facing * 30.0
	p.finished.connect(p.queue_free)
	get_parent().add_child(p)
	p.emitting = true

func _say_clean() -> void:
	var l := Label.new()
	l.text = "Clean!"
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", CLEAN_COLOR)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 4)
	l.z_index = 20
	l.position = ctrl.uv_to_world_center(ctrl._uv_of(_target)) + Vector2(-22, -58)
	get_parent().add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y - 22.0, 0.5)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_ease(Tween.EASE_IN)
	tw.tween_callback(l.queue_free)

## The brewer leans back, then into the blow.
func _lean(px: float) -> void:
	if _body == null or not is_instance_valid(_body):
		var player: Node2D = ctrl._player_node()
		_body = player.get_node_or_null("BrewerSprite") if player else null
		if _body == null:
			return
		_body_home = _body.position
	_body.position = _body_home + _facing * px

## A small knock of the camera when the rock takes the hit.
func _shake(delta: float) -> void:
	if _shake_t <= 0.0:
		return
	_shake_t = maxf(0.0, _shake_t - delta)
	var cam := get_viewport().get_camera_2d()
	if cam:
		cam.offset = _facing * sin(_shake_t * 70.0) * _shake_t * 22.0   # 0 when it runs out
