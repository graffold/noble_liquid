extends Node2D
## Pixel speech-bubble cue: bobbing ! when it is the next station, [A]/[E] when nearby.

var caption := ""
var active := false
var nearby := false
var _font: Font
var _bob := 0.0
var _bang: Texture2D
var _prompt: Texture2D


func setup(text: String, font: Font) -> void:
	caption = text
	_font = font
	z_index = 18
	_bang = load("res://assets/sprites/props/badge_bang.png")
	_prompt = load("res://assets/sprites/props/badge_a.png")
	if _prompt == null:
		_prompt = load("res://assets/sprites/props/badge_e.png")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()


func set_state(is_active: bool, is_nearby: bool) -> void:
	if active == is_active and nearby == is_nearby:
		return
	active = is_active
	nearby = is_nearby
	queue_redraw()


func _process(delta: float) -> void:
	if active or nearby:
		_bob += delta * 4.2
		queue_redraw()


func _draw() -> void:
	if not active and not nearby:
		return
	var tip_y := -28.0 - sin(_bob) * 4.0
	if nearby and _prompt:
		draw_texture_rect(_prompt, Rect2(-28, tip_y - 28, 56, 32), false)
		return
	if active and _bang:
		draw_texture_rect(_bang, Rect2(-16, tip_y - 32, 32, 40), false)
