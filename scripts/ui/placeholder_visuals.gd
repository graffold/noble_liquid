# placeholder_visuals.gd — Draws colored rectangle placeholder for any game object
# Attach to any Node2D that needs a visual indicator
extends Node2D
class_name PlaceholderVisual

@export var label_text: String = ""
@export var box_size: Vector2 = Vector2(48, 48)
@export var fill_color: Color = Color(0.5, 0.5, 0.5, 0.6)
@export var border_color: Color = Color(1, 1, 1, 0.8)
@export var border_width: float = 2.0
@export var show_label: bool = true

func _draw() -> void:
	var rect = Rect2(-box_size / 2, box_size)
	# Fill
	draw_rect(rect, fill_color, true)
	# Border
	draw_rect(rect, border_color, false, border_width)
	# Label
	if show_label and label_text != "":
		var font = ThemeDB.fallback_font
		var font_size = 10
		var text_size = font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		var text_pos = Vector2(-text_size.x / 2, box_size.y / 2 + 14)
		draw_string(font, text_pos, label_text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Color.WHITE)
