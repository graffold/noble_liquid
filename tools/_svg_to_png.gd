# tools/_svg_to_png.gd — rasterize an SVG to PNG (for Blender decals).
#   godot --headless --path . --script tools/_svg_to_png.gd -- <in.svg> <out.png> [px]
extends SceneTree

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var img := Image.new()
	var src := FileAccess.get_file_as_string(a[0])
	var px: float = float(a[2]) if a.size() > 2 else 1024.0
	img.load_svg_from_string(src, 1.0)
	var s: float = px / float(maxi(img.get_width(), img.get_height()))
	img.load_svg_from_string(src, s)
	img.save_png(a[1])
	print("saved ", a[1], " ", img.get_size())
	quit()
