# tools/_barrel_racks_shot.gd — the Blender barrels (toon, like the brewery kegs)
# on racks: every size mix, a musty rack, the cave scale, and the brewery's
# top-down steel-rack view.  godot --path . res://tools/_barrel_racks_shot.tscn -- <out.png>
extends Node2D

const RACKS := [
	[[53], [false], "one 53-gal"],
	[[15, 15], [false, false], "two 15-gal"],
	[[5, 5, 5, 5], [false, false, false, false], "four 5-gal"],
	[[15, 5, 5], [false, false, true], "15 + two 5s (one musty)"],
]

func _ready() -> void:
	var out := "user://barrel_racks.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	# its own canvas layer: the day/night tint (layer 0) leaves it alone
	var layer := CanvasLayer.new()
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.24, 0.22, 0.2)
	bg.size = Vector2(1280, 720)
	layer.add_child(bg)
	var drawer := Node2D.new()
	drawer.draw.connect(_paint.bind(drawer))
	layer.add_child(drawer)
	for i in RACKS.size():
		var l := Label.new()
		l.text = RACKS[i][2]
		l.position = Vector2(60 + i * 300, 420)
		l.add_theme_font_size_override("font_size", 16)
		layer.add_child(l)
	var l2 := Label.new()
	l2.text = "cave scale (one cell)                                                  brewery steel rack (top view)"
	l2.position = Vector2(60, 680)
	layer.add_child(l2)
	for i in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()

func _paint(ci: CanvasItem) -> void:
	for i in RACKS.size():
		BarrelArt.draw_rack(ci, Vector2(160 + i * 300, 400), RACKS[i][0], 170.0, RACKS[i][1])
	for i in RACKS.size():
		ci.draw_rect(Rect2(60 + i * 90, 520, 64, 128), Color(0.18, 0.17, 0.16))
		BarrelArt.draw_rack(ci, Vector2(92 + i * 90, 646), RACKS[i][0], 67.0, RACKS[i][1])
	var c := Vector2(900, 590)
	ci.draw_rect(Rect2(c - Vector2(60, 40), Vector2(120, 80)), Color(0.58, 0.6, 0.63))
	for bx in [-30.0, 30.0]:
		BarrelArt.draw_top(ci, c + Vector2(bx, 0), 53, 62.0)
