# tools/_water_check_shot.gd — the wrong-water popup before a brew.
#   godot --path . res://tools/_water_check_shot.tscn -- <out.png>
extends Node2D

func _ready() -> void:
	var out := "user://water_check.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var bg := ColorRect.new()
	bg.color = Color(0.2, 0.2, 0.22)
	bg.size = Vector2(1280, 720)
	add_child(bg)
	get_tree().current_scene = self
	var ws = get_node("/root/WaterState")
	ws.reset()
	ws.connect_source("gypsum")
	ws.connect_source("round")
	ws.select_inlet("gypsum")
	ws.fill("hlt")
	WaterCheckPopup.check_then(self, "New England IPA", 5.0, func(): pass)
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()
