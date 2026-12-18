# valve_label.gd
# Where a hose-picker diagram draws a valve's name (fermentor, BBT, DE filter).
# Measures the text so labels never sit on the valve triangles or the tank:
#   "center" — centred under the valve
#   "left"   — under the valve, running outward to the left (left-side arms)
#   "right"  — under the valve, running outward to the right (right-side arms)
#   "beside" — to the right of the valve, on its centre line
class_name ValveLabel
extends RefCounted

const FONT_SIZE := 10

static func place(pos: Vector2, text: String, half_w: float, side: String) -> Vector2:
	var w := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	var below_y := pos.y + 20.0
	match side:
		# side arms: the text ends / starts at the valve centre, so it stays off the tank wall
		"left":
			return Vector2(pos.x - w, below_y)
		"right":
			return Vector2(pos.x, below_y)
		"beside":
			return Vector2(pos.x + half_w + 6.0, pos.y + 4.0)
	return Vector2(pos.x - w / 2.0, below_y)
