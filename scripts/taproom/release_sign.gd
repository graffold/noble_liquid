# release_sign.gd — the "LINE ENDS HERE" sign. While it's up nobody new joins, so it
# simply stands behind whoever is last and follows them up the line.
extends Node2D
class_name ReleaseSign

const SPEED := 160.0
var day: ReleaseDay = null

func _ready() -> void:
	z_index = 2
	_box(Rect2(-14, 22, 28, 5), Color(0.20, 0.20, 0.23))
	_box(Rect2(-2, -12, 4, 36), Color(0.52, 0.53, 0.56))
	var board := Rect2(-33, -46, 66, 36)
	_box(board, Color(0.66, 0.14, 0.16))
	_box(board.grow(-2.0), Color(1.0, 0.98, 0.90))
	var l := Label.new()
	l.text = "LINE ENDS\nHERE"
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_constant_override("line_spacing", -4)
	l.add_theme_color_override("font_color", Color(0.45, 0.08, 0.10))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(l)
	l.size = l.get_minimum_size()
	l.position = board.get_center() - l.size * 0.5

func _box(r: Rect2, c: Color) -> void:
	var p := Polygon2D.new()
	p.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	p.color = c
	add_child(p)

func spot() -> Vector2:
	return day.table.queue.point_at(ReleaseLine.spot(day.line.size()))

func _process(delta: float) -> void:
	if day == null or not is_instance_valid(day) or not is_instance_valid(day.table):
		return
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		rotation = float(tv.angle)
	global_position = global_position.move_toward(spot(), SPEED * delta)
