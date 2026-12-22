# fest_guest.gd — one person in the festival crowd. They queue at a tent, order,
# carry the beer off, drink it, talk about it, and go again. FestGrounds decides
# where they go; this walks them there and draws them, their glass and their words.
class_name FestGuest
extends Node2D

signal arrived(guest: FestGuest)

const SPEED := 64.0
var info: Dictionary = {}
var look: CharacterAppearance
var state := "idle"            # walk / line / drink / watch / idle
var goal := ""                 # what the walk is for: line / drink / watch
var booth := ""                # tent they're queueing at ("You" = yours)
var cup_from := ""             # whose beer is in their hand ("" = none)
var cup_style := ""
var cup_color := Color.GOLD
var fill := 0.0
var timer := 0.0
var talk_in := 3.0
var spot := -1                 # standing spot they hold
var tried: Dictionary = {}     # brewery → score they gave it
var _path: Array = []
var _vis: AnimatedSprite2D
var _bubble: PanelContainer
var _text: Label
var _tag: Label
var _bubble_t := 0.0
var _step := randf() * TAU

func setup(p_info: Dictionary, p_look: CharacterAppearance, frames: SpriteFrames) -> void:
	info = p_info
	look = p_look
	_vis = AnimatedSprite2D.new()
	_vis.sprite_frames = frames
	_vis.offset = CharacterBuilder.SPRITE_OFFSET
	_vis.scale = Vector2(2, 2)
	_vis.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_vis)
	_vis.play("idle_down")
	var cup := Node2D.new()            # drawn over the sprite
	cup.name = "Cup"
	cup.draw.connect(_draw_cup.bind(cup))
	add_child(cup)
	_tag = Label.new()
	_tag.text = "🍺 yours"
	_tag.add_theme_font_size_override("font_size", 12)
	_tag.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_tag.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.0, 0.95))
	_tag.add_theme_constant_override("outline_size", 5)
	_tag.position = Vector2(-28, -62)
	_tag.z_index = 30
	_tag.visible = false
	add_child(_tag)

func walk(points: Array, why: String) -> void:
	_path = points.duplicate()
	goal = why
	state = "walk"

func is_talking() -> bool:
	return _bubble_t > 0.0

func say(text: String, secs := 2.6) -> void:
	if _bubble == null:
		_bubble = PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1.0, 0.98, 0.92, 0.96)
		sb.set_corner_radius_all(9)
		sb.set_content_margin_all(6)
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
		_bubble.add_theme_stylebox_override("panel", sb)
		_text = Label.new()
		_text.add_theme_font_size_override("font_size", 13)
		_text.add_theme_color_override("font_color", Color(0.17, 0.11, 0.07))
		_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_bubble.add_child(_text)
		_bubble.z_index = 45
		_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_bubble)
	_text.text = text
	_bubble.visible = true
	_bubble.reset_size()
	var s := _bubble.get_combined_minimum_size()
	_bubble.size = s
	_bubble.position = Vector2(-s.x * 0.5, -58.0 - s.y - (12.0 if _tag.visible else 0.0))
	_bubble_t = secs

func take_beer(from: String, style: String, color: Color) -> void:
	cup_from = from
	cup_style = style
	cup_color = color
	fill = 1.0
	_tag.visible = from == "You"
	get_node("Cup").queue_redraw()

func put_down() -> void:
	cup_from = ""
	fill = 0.0
	_tag.visible = false
	get_node("Cup").queue_redraw()

func face(dir: Vector2) -> void:
	var a := "side" if absf(dir.x) > absf(dir.y) else ("down" if dir.y >= 0.0 else "up")
	_vis.flip_h = a == "side" and dir.x < 0.0
	_play("idle_" + a)

func _play(anim: String) -> void:
	if _vis.animation != anim and _vis.sprite_frames.has_animation(anim):
		_vis.play(anim)

func _process(delta: float) -> void:
	if _bubble_t > 0.0:
		_bubble_t -= delta
		if _bubble_t <= 0.0:
			_bubble.visible = false
	if state != "walk":
		if state == "watch":                      # dancing along
			_step += delta * 7.0
			_vis.position.y = -absf(sin(_step)) * 4.0
		else:
			_vis.position.y = 0.0
		return
	if _path.is_empty():
		state = goal
		_vis.position.y = 0.0
		arrived.emit(self)
		return
	var to: Vector2 = _path[0] - position
	var move := SPEED * delta
	if to.length() <= move:
		position = _path.pop_front()
		return
	position += to.normalized() * move
	var side := absf(to.x) > absf(to.y)
	_vis.flip_h = side and to.x < 0.0
	_play("walk_side" if side else ("walk_down" if to.y >= 0.0 else "walk_up"))
	_step += delta * 15.0
	_vis.position.y = -absf(sin(_step)) * 2.5

func sip(amount: float) -> void:
	fill = maxf(0.0, fill - amount)
	get_node("Cup").queue_redraw()

func _draw_cup(c: Node2D) -> void:
	if cup_from == "":
		return
	var o := Vector2(9, 6)
	c.draw_rect(Rect2(o, Vector2(9, 13)), Color(0.93, 0.96, 1.0, 0.75))
	var h := 10.0 * fill
	c.draw_rect(Rect2(o + Vector2(1, 12.0 - h), Vector2(7, h)), cup_color)
	if fill > 0.05:
		c.draw_rect(Rect2(o + Vector2(0, 10.0 - h), Vector2(9, 3)), Color(1.0, 0.98, 0.9))
	c.draw_rect(Rect2(o, Vector2(9, 13)), Color(1.0, 0.8, 0.3) if cup_from == "You" else Color(0.25, 0.2, 0.18), false, 1.5 if cup_from == "You" else 1.0)
