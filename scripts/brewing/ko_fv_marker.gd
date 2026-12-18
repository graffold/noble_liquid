# ko_fv_marker.gd — floats over a fermentor during an in-world knockout.
#   filling   green ▼ "FILLING" + fill bar (this is the tank the open path feeds)
#   split     red ▼ "SPLIT — LOSING BEER" (more than one FV open at once)
#   hooked    grey "KO hose" (connected, but its valve is shut right now)
# Added as a child of the FermentorTank by KoPathwayOverlay; freed when KO ends.
extends Node2D
class_name KoFvMarker

var mode: String = "hooked"
var progress: float = 0.0
## Wort temperature arriving at this tank (shown as a tag while FILLING).
var temp_f: float = -1.0
var target_f: float = 68.0
var _t: float = 0.0


func _ready() -> void:
	z_index = 50
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var bob: float = sin(_t * 4.0) * 2.0
	var col: Color
	var txt: String
	match mode:
		"filling":
			col = Color(0.39, 0.85, 0.35)
			txt = "FILLING"
		"split":
			col = Color(0.95, 0.30, 0.28)
			txt = "SPLIT!"           # short: FVs sit close together (HUD explains the loss)
		_:
			col = Color(0.65, 0.65, 0.62, 0.8)
			txt = "shut"
	var y: float = -58.0 + bob
	if mode != "hooked":
		draw_colored_polygon(PackedVector2Array([Vector2(-7, y - 10), Vector2(7, y - 10), Vector2(0, y)]), col)
	var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	draw_rect(Rect2(-w * 0.5 - 4, y - 26, w + 8, 14), Color(0.05, 0.05, 0.05, 0.75))
	draw_string(font, Vector2(-w * 0.5, y - 15), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
	if mode != "hooked" and temp_f > 0.0:
		# Temperature tag: orange + steam hot / green ✓ / blue cold — never red
		KoFx.temp_tag(self, Vector2(w * 0.5 + 34.0, y - 2.0), temp_f, target_f)
	if mode == "filling":
		var bar := Rect2(-22, y - 40, 44, 7)
		draw_rect(bar, Color(0.1, 0.1, 0.1, 0.8))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(progress, 0.0, 1.0), bar.size.y)),
			Color(0.77, 0.48, 0.17))
		draw_rect(bar, Color(0.9, 0.9, 0.85), false, 1.0)
