# livery_shape_thumb.gd
# Tiny filled preview of a livery vinyl, used by the Label Maker palette.
class_name LiveryShapeThumb
extends Control

var shape_id: String = "circle"
var fill: Color = Color(0.86, 0.80, 0.62)
var locked: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(36, 36)

func setup(id: String, is_locked: bool = false) -> void:
	shape_id = id
	locked = is_locked
	queue_redraw()

func _draw() -> void:
	var polys: Array = LiveryShapeLibrary.polygons(shape_id)
	var col := fill if not locked else Color(fill.r, fill.g, fill.b, 0.35)
	var pad := 4.0
	var sx := maxf(size.x - pad * 2.0, 1.0)
	var sy := maxf(size.y - pad * 2.0, 1.0)
	var origin := Vector2(size.x * 0.5, size.y * 0.5)
	for poly in polys:
		if not (poly is PackedVector2Array):
			continue
		var src: PackedVector2Array = poly
		if src.size() < 3:
			continue
		var world := PackedVector2Array()
		for p in src:
			world.append(origin + Vector2(p.x * sx, p.y * sy))
		var idx := Geometry2D.triangulate_polygon(world)
		if idx.is_empty():
			draw_colored_polygon(world, col)
			continue
		for t in range(0, idx.size(), 3):
			var tri := PackedVector2Array([world[idx[t]], world[idx[t + 1]], world[idx[t + 2]]])
			if absf((tri[1] - tri[0]).cross(tri[2] - tri[0])) < 0.05:
				continue
			draw_colored_polygon(tri, col)
	if locked:
		# Padlock badge in the corner so locked awards read at a glance.
		var c := Vector2(size.x - 9.0, 9.0)
		draw_rect(Rect2(c.x - 5.0, c.y - 1.0, 10.0, 8.0), Color(0.12, 0.10, 0.08, 0.92))
		draw_arc(c + Vector2(0.0, -2.0), 3.4, PI, TAU, 10, Color(0.92, 0.86, 0.62), 1.6)
