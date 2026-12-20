extends Node2D
## Gold station cue: glow plus a bobbing marker. Dialog carries the words.

const GOLD := Color("F2CF7E")
const GLOW := Color("F2CF7E")

var caption := ""
var active := false
var nearby := false
var _font: Font
var _bob := 0.0
var _pulse := 0.0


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
	if active or nearby:
		_bob += delta * 4.2
		_pulse += delta * 3.4
		queue_redraw()


func _draw() -> void:
	if not active and not nearby:
		return
	var glow := 18.0 + sin(_pulse) * 3.0
	draw_circle(Vector2.ZERO, glow + 10.0, Color(GLOW, 0.10 if active else 0.06))
	draw_arc(Vector2.ZERO, glow, 0.0, TAU, 28, Color(GOLD, 0.85 if active else 0.45), 3.0, true)
	if active:
		var tip_y := -34.0 - sin(_bob) * 6.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(-11, tip_y),
			Vector2(11, tip_y),
			Vector2(0, tip_y + 16.0),
		]), GOLD)
		if _font:
			var mark := "!"
			var fs := 28
			var ts := _font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			draw_string(_font, Vector2(-ts.x * 0.5, tip_y - 8.0), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, GOLD)
	elif nearby:
		var tip_y := -28.0 - sin(_bob) * 4.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(-8, tip_y),
			Vector2(8, tip_y),
			Vector2(0, tip_y + 12.0),
		]), GOLD)
