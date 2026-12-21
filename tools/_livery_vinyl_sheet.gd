# tools/_livery_vinyl_sheet.gd — every Label Maker vinyl the game draws, filled
# (left) and in outline mode (right), saved as one review sheet. Run WINDOWED:
#   godot --path . --script tools/_livery_vinyl_sheet.gd -- <out.png> [category]
extends SceneTree

const CELL := 92

class Cell extends Control:
	var id := ""
	func _draw() -> void:
		var half := Vector2(size.x * 0.5, size.y)
		for side in 2:
			var origin := Vector2(half.x * (side + 0.5), size.y * 0.5 - 6.0)
			var s := half.x - 14.0
			var polys: Array = LiveryShapeLibrary.draw_polygons(id, side == 1)
			for p: PackedVector2Array in polys:
				var w := PackedVector2Array()
				for v in p:
					w.append(origin + v * s)
				if side == 0:
					draw_colored_polygon(w, Color(0.93, 0.86, 0.66))
				else:
					w.append(w[0])
					draw_polyline(w, Color(0.93, 0.86, 0.66), 1.4, true)
		draw_string(ThemeDB.fallback_font, Vector2(4, size.y - 4), id, HORIZONTAL_ALIGNMENT_LEFT, size.x - 8, 11,
			Color(0.75, 0.75, 0.78))

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[0] if a.size() > 0 else "user://vinyl_sheet.png"
	var ids: Array = []
	if a.size() > 1:
		ids = LiveryShapeLibrary.CATEGORIES.get(a[1], [])
	else:
		ids = LiveryShapeExtra.IDS
	var cols := 6
	var rows := int(ceil(ids.size() / float(cols)))
	root.size = Vector2i(cols * CELL * 2, rows * CELL)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.12, 0.14)
	bg.size = Vector2(root.size)
	root.add_child(bg)
	for i in ids.size():
		var c := Cell.new()
		c.id = ids[i]
		c.position = Vector2((i % cols) * CELL * 2, (i / cols) * CELL)
		c.size = Vector2(CELL * 2 - 4, CELL - 4)
		root.add_child(c)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("[sheet] ", out)
	quit()
