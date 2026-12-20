# cave_taproom_decor_view.gd — draws placed cave-stone / copper taproom pieces.
# hammered_copper_bar_top, slate inlay, marble flight rail, mosaic, quartz accents.
extends Node2D
class_name CaveTaproomDecorView

const BAR_TOP_Y := -18.0


static func ensure(host: Node) -> CaveTaproomDecorView:
	var existing := host.get_node_or_null("CaveTaproomDecorView") as CaveTaproomDecorView
	if existing:
		existing.queue_redraw()
		return existing
	var view := CaveTaproomDecorView.new()
	view.name = "CaveTaproomDecorView"
	host.add_child(view)
	return view


func _ready() -> void:
	z_index = 2
	var gm := get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("cave_decor_changed") and not gm.cave_decor_changed.is_connected(queue_redraw):
		gm.cave_decor_changed.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	var placed: Array = CaveTaproomDecor.placed_ids()
	var taproom := get_parent()
	var counter := taproom.get_node_or_null("BarCounter") as Node2D if taproom else null
	var origin := counter.position if counter else Vector2(1600, 240)
	for item_id in placed:
		var spec: Dictionary = CaveTaproomDecor.item(String(item_id))
		if spec.is_empty():
			continue
		match String(spec.get("slot", "")):
			"bar_top":
				_draw_bar_top(origin, spec)
			"mosaic":
				_draw_mosaic(origin, spec)
			"accent":
				_draw_accents(origin, spec)


func _draw_bar_top(origin: Vector2, spec: Dictionary) -> void:
	var colors: Array = spec.get("colors", [])
	var base: Color = colors[0] if colors.size() > 0 else Color(0.7, 0.45, 0.25)
	var trim: Color = colors[1] if colors.size() > 1 else Color(0.85, 0.65, 0.3)
	var rect := Rect2(origin + Vector2(-210, BAR_TOP_Y - 10), Vector2(420, 22))
	draw_rect(rect, base)
	draw_rect(rect, trim, false, 2.0)
	# Riveted brass / copper channel strip
	var y := rect.position.y + 6.0
	draw_line(Vector2(rect.position.x + 8, y), Vector2(rect.end.x - 8, y), trim, 2.0)
	var x := rect.position.x + 16.0
	while x < rect.end.x - 12.0:
		draw_circle(Vector2(x, rect.position.y + 16.0), 1.6, trim)
		x += 18.0
	if String(spec.get("id", "")) == "veined_cave_marble_flight_rail":
		draw_rect(Rect2(origin + Vector2(-180, BAR_TOP_Y + 14), Vector2(360, 6)), Color(0.72, 0.44, 0.22))
	if String(spec.get("id", "")) == "slate_copper_inlay_bar_top":
		draw_line(Vector2(rect.position.x + 20, rect.position.y + 11), Vector2(rect.end.x - 20, rect.position.y + 11), Color(0.82, 0.52, 0.26), 1.5)


func _draw_mosaic(origin: Vector2, spec: Dictionary) -> void:
	var colors: Array = spec.get("colors", [])
	var start := origin + Vector2(-260, 70)
	for row in 3:
		for col in 8:
			var c: Color = colors[(row + col) % maxi(colors.size(), 1)] if colors.size() > 0 else Color(0.4, 0.4, 0.4)
			var p := start + Vector2(col * 18.0, row * 16.0)
			var pts := PackedVector2Array([
				p + Vector2(8, 0), p + Vector2(16, 8), p + Vector2(8, 16), p + Vector2(0, 8),
			])
			draw_colored_polygon(pts, c)


func _draw_accents(origin: Vector2, spec: Dictionary) -> void:
	var quartz: Color = Color(0.90, 0.95, 0.98)
	var copper: Color = Color(0.76, 0.46, 0.24)
	# Backlit quartz sconce
	var sconce := origin + Vector2(-240, -70)
	draw_circle(sconce, 10.0, Color(quartz.r, quartz.g, quartz.b, 0.35))
	draw_circle(sconce, 6.0, quartz)
	draw_rect(Rect2(sconce + Vector2(-3, 6), Vector2(6, 10)), copper)
	# Hammered copper draft tower
	var tower := origin + Vector2(200, -36)
	draw_rect(Rect2(tower, Vector2(16, 42)), copper)
	draw_rect(Rect2(tower + Vector2(-4, -8), Vector2(24, 10)), Color(0.86, 0.62, 0.28))
	draw_circle(tower + Vector2(8, 48), 5.0, copper)
