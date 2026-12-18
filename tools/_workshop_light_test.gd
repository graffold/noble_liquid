# tools/_workshop_light_test.gd — workshops against the south wall: use-zone side,
# work-light boost when the player stands at one, everything dark when the taproom
# opens. Taproom test save, read-only:
#   godot --path . res://tools/_workshop_light_test.tscn -- <out_dir>
extends Node

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(out: String, nm: String) -> void:
	var cam := Camera2D.new()
	get_tree().current_scene.add_child(cam)
	cam.global_position = Vector2(1580, 1060)
	cam.zoom = Vector2(1.5, 1.5)
	cam.make_current()
	await _frames(8)
	cam.make_current()
	await _frames(2)
	get_tree().root.get_texture().get_image().save_png(out + nm + ".png")
	cam.queue_free()

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 4
	ss.load_game()
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	get_tree().change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := get_tree().current_scene
	main._apply_mode_lighting(false)
	var pl := main.find_child("Player", true, false) as Node2D
	for n in ["WoodworkingBench", "MetalShop", "GlassStation"]:
		var r := main.find_child(n, true, false) as Node2D
		var ia := r.get_node("Interaction") as Node2D
		var fp: Vector2 = r.footprint()
		print("[wl] ", n, " pos=", r.global_position, " floor front edge≈", r.global_position.y + fp.y * 0.5,
			" use-zone y=", ia.global_position.y, " (room side=", ia.global_position.y < r.global_position.y, ")")
	pl.global_position = Vector2(1000, 600)
	await _frames(40)
	await _shot(out, "wl_idle")
	var glass := main.find_child("GlassStation", true, false) as Node2D
	pl.global_position = glass.get_node("Interaction").global_position
	var keep := pl.global_position
	await _frames(60)
	var art = glass.get_node("WorkshopArt")
	print("[wl] at glass shop: boost=", snappedf(art._boost, 0.01))
	await _shot(out, "wl_using_glass")
	ss.active_slot = 9            # enter_taproom autosaves — keep slot 4 untouched
	gm.enter_taproom()
	await _frames(5)
	pl.global_position = Vector2(1580, 700)   # stand clear so the shot shows the dark shops
	await _frames(30)
	var on := 0
	for s in main.find_children("WorkshopLight", "", true, false) + main.find_children("WorkshopWorkLight", "", true, false):
		if (s as CanvasItem).visible:
			on += 1
	var shades := 0
	for s in main.find_children("WorkshopShade", "", true, false):
		if (s as CanvasItem).visible:
			shades += 1
	print("[wl] taproom open: workshop lights still visible=", on, "  light pools=", main.get_node("World/TaproomLights").pool_count())
	await _shot(out, "wl_taproom_open")
	var cam := Camera2D.new()
	main.add_child(cam)
	cam.global_position = Vector2(1580, 560)
	cam.zoom = Vector2(0.62, 0.62)
	cam.make_current()
	await _frames(10)
	cam.make_current()
	await _frames(2)
	get_tree().root.get_texture().get_image().save_png(out + "wl_taproom_whole.png")
	# a table out on its own in the middle of the floor (user: what does its light look like?)
	var t5 := main.get_node("World/Taproom/Table5") as Node2D
	t5.global_position = Vector2(1400, 860)
	await get_tree().create_timer(1.5).timeout
	cam.make_current()
	await _frames(4)
	get_tree().root.get_texture().get_image().save_png(out + "wl_lonely_table.png")
	get_tree().quit()
