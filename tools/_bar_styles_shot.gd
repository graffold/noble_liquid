# tools/_bar_styles_shot.gd — one screenshot per taproom bar style (TaproomBarArt).
# Loads the "Taproom test" save (slot index 4), parks the player behind the bar at the
# taps, then cycles GameManager.bar_style and saves <out_dir>/bar_<style>.png.
# Read-only (never saves). Windowed:
#   godot --path . res://tools/_bar_styles_shot.tscn -- <out_dir>
extends Node

const SLOT := 4

func _ready() -> void:
	var out_dir := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	var player := main.find_child("Player", true, false) as Node2D
	if player:
		player.global_position = Vector2(1560, 187)
	for c in main.find_children("*", "Camera2D", true, false):
		(c as Camera2D).enabled = false
	var cam := Camera2D.new()
	cam.global_position = Vector2(1620, 330)
	cam.zoom = Vector2(1.6, 1.6)
	main.add_child(cam)
	cam.make_current()
	# three frozen customers on stools 2, 4 and 7 (stools stay visible on the rest)
	var cust_scene: PackedScene = load("res://scenes/taproom/customer_base.tscn")
	var spots: Array = [Vector2(1452, 285), Vector2(1572, 285), Vector2(1752, 285),
			Vector2(1616, 340), Vector2(1684, 340), Vector2(1650, 306)]   # + 3 at Table 2
	for p in spots:
		var c := cust_scene.instantiate() as Node2D
		main.add_child(c)
		c.global_position = p
		c.process_mode = Node.PROCESS_MODE_DISABLED
	# taproom lights ON for the shot (the save is in brewing mode = taproom dimmed)
	if main.has_method("_apply_mode_lighting"):
		main._apply_mode_lighting(true)
	var art = main.find_child("TaproomBarArt", true, false)
	print("bar art node: ", art != null)
	for style in ["rustic", "industrial", "pub", "modern", "deco", "barrel"]:
		gm.bar_style = style
		for i in range(20):
			await tree.process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var p: String = out_dir.path_join("bar_%s.png" % style)
		img.save_png(p)
		print("saved ", p)
	tree.quit()
