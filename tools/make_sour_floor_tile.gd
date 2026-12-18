# make_sour_floor_tile.gd — turns the Blender concrete render (art work/sour warehouse
# 3d/build_sour_equipment.py → assets/sour_equipment/floor_tile.png) into a SEAMLESS,
# darker sealed-concrete tile with saw-cut joints on its edges (tiles meet in one joint).
# Run:  Godot --headless --path . -s res://tools/make_sour_floor_tile.gd
extends SceneTree

const PATH := "res://assets/sour_equipment/floor_tile.png"
const DARKEN := 0.74
const TINT := Color(0.97, 0.96, 1.0)     # a hair cool: it's a damp room

func _init() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(PATH))
	if src == null:
		push_error("no tile"); quit(1); return
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width(); var h := src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var mx := 1.0 - absf(2.0 * float(x) / float(w - 1) - 1.0)
			var my := 1.0 - absf(2.0 * float(y) / float(h - 1) - 1.0)
			var a := clampf(minf(mx, my) * 3.0, 0.0, 1.0)
			var c0 := src.get_pixel(x, y)
			var c1 := src.get_pixel((x + w / 2) % w, (y + h / 2) % h)
			var c := c1.lerp(c0, a)
			c = Color(c.r * DARKEN * TINT.r, c.g * DARKEN * TINT.g, c.b * DARKEN * TINT.b, 1.0)
			out.set_pixel(x, y, c)
	# saw-cut joints: 2 px dark on every edge (+1 px soft shoulder)
	var j := Color(0.2, 0.2, 0.21)
	for i in w:
		for d in 1:
			out.set_pixel(i, d, j); out.set_pixel(i, h - 1 - d, j)
			out.set_pixel(d, i, j); out.set_pixel(w - 1 - d, i, j)
		for p in [Vector2i(i, 1), Vector2i(i, h - 2), Vector2i(1, i), Vector2i(w - 2, i)]:
			out.set_pixelv(p, out.get_pixelv(p).darkened(0.12))
	out.save_png(ProjectSettings.globalize_path(PATH))
	print("[floor] seamless tile written")
	quit()
