# tools/_livery_finish_probe.gd — renders the two starter labels + one can per vinyl finish,
# and checks a two-colour logo recolours one colour at a time. Windowed:
#   godot --path . res://tools/_livery_finish_probe.tscn -- <out.png>
extends Node

func _ready() -> void:
	var out := "user://livery_finish.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var fails := 0
	# logo recolour: red disc + red star + white text → change slot 1 only
	var disc := LiveryDesign.new_shape("circle")
	disc["color"] = "ff0000ff"
	var star := LiveryDesign.new_shape("star")
	star["color"] = "ff0000ff"
	var txt := LiveryDesign.new_text("LB", 20.0)
	txt["color"] = "ffffffff"
	var logo_dsn := { "elements": [disc, star, txt] }
	var el := LiveryDesign.new_logo("Brewery Logo", logo_dsn)
	var slots: Array = LiveryDesign.color_slots(el["design"])
	if slots.size() != 2: print("FAIL slots ", slots.size()); fails += 1
	LiveryDesign.set_slot_color(slots[0], "00ff00ff")
	var cols: Array = LiveryDesign.design_colors(el["design"])
	print("after recolour: ", cols)
	if not (cols.has("00ff00ff") and cols.has("ffffffff") and not cols.has("ff0000ff")): print("FAIL recolour"); fails += 1
	if str(logo_dsn["elements"][0]["color"]) != "ff0000ff": print("FAIL the saved logo itself changed"); fails += 1
	# images
	var imgs: Array = []
	for d in [StarterBrands.pale_livery(), StarterBrands.saison_livery()]:
		imgs.append(await LiveryLogoLibrary.rasterize_container(d, 360))
	for fin in LiveryDesign.VINYL_FINISHES:
		var sq := LiveryDesign.new_shape("square")
		sq.merge({ "u": 0.5, "v": 0.45, "size_x": 0.9, "size_y": 0.6, "color": "c8a032ff", "finish": fin }, true)
		var t := LiveryDesign.new_text(str(fin).to_upper(), 16.0)
		t.merge({ "u": 0.5, "v": 0.85, "color": "c8a032ff", "finish": fin }, true)
		imgs.append(await LiveryLogoLibrary.rasterize_container({ "container": 0, "finish": 1, "base_color": "203040ff",
			"lid_color": "ccccd1ff", "elements": [sq, t] }, 360))
	var w := 0
	var h := 0
	for im in imgs:
		if im != null:
			w += im.get_width() + 10
			h = maxi(h, im.get_height())
	var sheet := Image.create(w, h, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.85, 0.85, 0.85))
	var x := 0
	for im in imgs:
		if im == null:
			continue
		var img: Image = im.get_image()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(x, 0))
		x += img.get_width() + 10
	sheet.save_png(out)
	print("saved ", out, " fails=", fails)
	get_tree().quit(fails)
