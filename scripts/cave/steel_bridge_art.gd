# steel_bridge_art.gd — the bridge after its Manganese Steel upgrade: grey deck
# plates and riveted girders over the old planks (outside map).
extends Node2D

var rect: Rect2 = Rect2()

func _ready() -> void:
	z_index = 1

func _draw() -> void:
	if rect.size == Vector2.ZERO:
		return
	draw_rect(rect, Color(0.42, 0.44, 0.47))                                    # steel deck
	var step := 20.0
	var x := rect.position.x + step
	while x < rect.end.x:
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(0.33, 0.35, 0.38), 2.0)   # plate seams
		x += step
	for y in [rect.position.y, rect.end.y - 8.0]:                               # side girders
		draw_rect(Rect2(rect.position.x - 6, y, rect.size.x + 12, 8), Color(0.55, 0.32, 0.38))
		var rx := rect.position.x
		while rx < rect.end.x:
			draw_circle(Vector2(rx, y + 4), 1.6, Color(0.8, 0.75, 0.72))       # rivets
			rx += 10.0
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x + 4, rect.end.y + 14), "STEEL BRIDGE — forklifts OK",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.85, 0.85, 0.9))
