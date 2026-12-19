extends Node2D
## Dark pill label that stays readable on the speckled brewery floor.

const BOARD_DARK := Color("1B3342")
const GOLD := Color("F2CF7E")
const CHALK := Color("FBF5F0")

var caption := ""
var active := false
var nearby := false
var _font: Font
var _bob := 0.0


func setup(text: String, font: Font) -> void:
	caption = text
	_font = font
	z_index = 12
	queue_redraw()


func set_state(is_active: bool, is_nearby: bool) -> void:
	if active == is_active and nearby == is_nearby:
		return
	active = is_active
	nearby = is_nearby
	queue_redraw()


func _process(delta: float) -> void:
	if active:
		_bob += delta * 4.2
		queue_redraw()


func _draw() -> void:
	if caption == "" or _font == null:
		return
	var fs := 20
	var text_size := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var pad := Vector2(12, 6)
	var box := Rect2(-text_size.x * 0.5 - pad.x, -text_size.y - pad.y - 2.0, text_size.x + pad.x * 2.0, text_size.y + pad.y * 2.0)
	var fill := Color(BOARD_DARK, 0.88)
	var border := Color(CHALK, 0.28)
	if nearby:
		border = GOLD
		fill = Color("24506A", 0.94)
	if active:
		border = GOLD
		fill = Color("1B3342", 0.94)
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2 if active or nearby else 1)
	style.set_corner_radius_all(12)
	draw_style_box(style, box)
	draw_string(_font, Vector2(-text_size.x * 0.5, -8.0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, GOLD if active else CHALK)
	if active:
		var tip_y := box.position.y - 16.0 - sin(_bob) * 5.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(-8, tip_y),
			Vector2(8, tip_y),
			Vector2(0, tip_y + 12.0),
		]), GOLD)
