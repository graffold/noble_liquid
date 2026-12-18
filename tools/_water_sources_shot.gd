# tools/_water_sources_shot.gd — all five water sources side by side (big, then
# at their real in-game size), to check they read differently.
#   godot --path . res://tools/_water_sources_shot.tscn -- <out.png>
extends Node2D

const ORDER := ["city", "soft", "gypsum", "limestone", "round"]

func _ready() -> void:
	var out := "user://water_sources.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var bg := ColorRect.new()
	bg.color = Color(0.11, 0.2, 0.09)
	bg.size = Vector2(1280, 720)
	add_child(bg)
	for i in ORDER.size():
		var w: String = ORDER[i]
		var x := 128.0 + i * 256.0
		var big := WaterSourceArt.new()
		big.water = w
		big.position = Vector2(x, 250)
		big.scale = Vector2(2.0, 2.0)
		add_child(big)
		var small := WaterSourceArt.new()
		small.water = w
		small.position = Vector2(x, 560)
		add_child(small)
		var name_l := Label.new()
		name_l.text = Waters.water_name(w)
		name_l.add_theme_font_size_override("font_size", 22)
		name_l.add_theme_color_override("font_color", (Waters.TYPES[w].color as Color).lightened(0.3))
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.size = Vector2(250, 30)
		name_l.position = Vector2(x - 125, 370)
		add_child(name_l)
		var src := Label.new()
		src.text = "%s\n%s" % [Waters.water_source(w), str(Waters.TYPES[w].blurb)]
		src.add_theme_font_size_override("font_size", 12)
		src.add_theme_color_override("font_color", Color(0.8, 0.8, 0.7))
		src.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		src.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		src.size = Vector2(240, 80)
		src.position = Vector2(x - 120, 402)
		add_child(src)
	var hint := Label.new()
	hint.text = "in-game size ↓"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.6, 0.65, 0.5))
	hint.position = Vector2(14, 500)
	add_child(hint)
	for i in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()
