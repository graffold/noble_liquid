# tools/_trail_styles_shot.gd — every trail surface side by side (TrailArt), to
# check the boroughs' trails read differently.
#   godot --path . res://tools/_trail_styles_shot.tscn -- <out.png>
extends Node2D

const ROWS := [
	["paved", "Crystal Oasis — lakeshore promenade"],
	["dirt", "Maple Meadows — farm trail"],
	["singletrack", "National Trail"],
	["mtb", "The Heights — bike singletrack"],
	["rail", "Clonewood — old rail trail"],
	["rocky", "Vista Point — ridge trail"],
	["gravel", "A path you built"],
]

func _ready() -> void:
	var out := "user://trail_styles.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var bg := ColorRect.new()
	bg.color = Color(0.11, 0.2, 0.09)
	bg.size = Vector2(1280, 720)
	add_child(bg)
	for i in ROWS.size():
		var y := 60.0 + i * 98.0
		var pts: Array = []
		for k in 9:
			pts.append(Vector2(330.0 + k * 115.0, y + sin(k * 1.3 + i) * 16.0))
		var a := TrailArt.new()
		a.points = pts
		a.style = ROWS[i][0]
		a.seed_i = i * 7
		add_child(a)
		var l := Label.new()
		l.text = ROWS[i][1]
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_color_override("font_color", Color(0.92, 0.9, 0.78))
		l.position = Vector2(20, y - 12)
		add_child(l)
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()
