extends Node2D
## Comedic night-service patroller. Walks a floor, turns at the ends.

var kind := "inspector"
var floor_y := 564.0
var left_x := 120.0
var right_x := 840.0
var speed := 78.0
var dir := 1.0
var stunned := 0.0
var bonked := false
var alerted := false
var dizzy := 0.0
var spotted := false

var _sprite: Sprite2D
var _bang: Sprite2D
var _t := 0.0


func setup(rival_kind: String, y: float, x0: float, x1: float, start_dir: float) -> void:
	kind = rival_kind
	floor_y = y
	left_x = x0
	right_x = x1
	dir = start_dir
	position = Vector2((x0 + x1) * 0.5, y)
	z_index = 6
	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2(2.0, 2.0)
	_sprite.centered = true
	_sprite.offset = Vector2(0, -14)
	add_child(_sprite)
	_bang = Sprite2D.new()
	_bang.texture = load("res://assets/sprites/props/badge_bang.png")
	_bang.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bang.centered = true
	_bang.scale = Vector2(1.6, 1.6)
	_bang.position = Vector2(0, -52)
	_bang.visible = false
	add_child(_bang)
	_refresh()


func bonk() -> void:
	stunned = 3.2
	dizzy = 2.4
	bonked = true
	alerted = false
	spotted = false
	_refresh()


func spot(player_pos: Vector2, same_floor: bool) -> void:
	if stunned > 0.0 or not same_floor:
		if stunned <= 0.0:
			alerted = false
		return
	var close := absf(player_pos.x - position.x) < 168.0 and absf(player_pos.y - floor_y) < 36.0
	if close and not spotted:
		alerted = true
		spotted = true
	elif not close:
		spotted = false
		alerted = false


func _process(delta: float) -> void:
	_t += delta
	if _bang:
		_bang.visible = alerted and stunned <= 0.0
		_bang.position.y = -52.0 - sin(_t * 8.0) * 3.0
	if stunned > 0.0:
		stunned -= delta
		position.y = floor_y + sin(_t * 18.0) * 2.0
		_refresh()
		return
	bonked = false
	var pace := speed * (0.42 if dizzy > 0.0 else 1.0)
	if dizzy > 0.0:
		dizzy -= delta
		position.x += dir * pace * delta + sin(_t * 14.0) * 18.0 * delta
	else:
		position.x += dir * pace * delta
	position.y = floor_y
	if position.x >= right_x:
		position.x = right_x
		dir = -1.0
	elif position.x <= left_x:
		position.x = left_x
		dir = 1.0
	_refresh()


func _refresh() -> void:
	if _sprite == null:
		return
	var frame := int(_t * 6.0) % 2
	var path := "res://assets/sprites/props/%s_%d.png" % [kind, frame]
	_sprite.texture = load(path)
	_sprite.flip_h = dir < 0.0
	if stunned > 0.0:
		_sprite.rotation = sin(_t * 22.0) * 0.35
		_sprite.modulate = Color(1.0, 0.85, 0.55)
	elif dizzy > 0.0:
		_sprite.rotation = sin(_t * 10.0) * 0.18
		_sprite.modulate = Color(1.0, 0.92, 0.7)
	else:
		_sprite.rotation = 0.0
		_sprite.modulate = Color.WHITE
