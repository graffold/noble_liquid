# tools/_cave_mouth_shot.gd — the cave mouth, the creek and the bridge (wooden,
# steel) on the outside map, close and from further off. Never saves.
#   godot --fixed-fps 60 --path . res://tools/_cave_mouth_shot.tscn -- <out_dir>
extends Node

## Fair weather, then snow.
func _sky(snow: bool) -> void:
	var wm = get_node("/root/WeatherManager")
	wm.condition = wm.Condition.SNOW if snow else wm.Condition.CLEAR
	wm.weather_changed.emit(wm.condition)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := "user://" if args.size() < 1 else args[0]
	get_node("/root/TimeManager").hour = 12
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	RenderingServer.render_loop_enabled = false   # nothing drawn while it settles (needs --fixed-fps)
	tree.change_scene_to_file("res://scenes/outside.tscn")
	for i in 40:
		await tree.process_frame
	var sc := tree.current_scene
	var player := sc.find_child("Player", true, false) as Node2D
	if player:
		player.global_position = Vector2(4130, 760)
	for cam in sc.find_children("*", "Camera2D", true, false):
		(cam as Camera2D).enabled = false
	var c := Camera2D.new()
	sc.add_child(c)
	c.make_current()
	for shot in [["mouth_close", Vector2(4270, 710), 1.5], ["mouth_far", Vector2(4150, 650), 0.75], ["hill", Vector2(4500, 250), 0.42], ["hill_snow", Vector2(4500, 250), 0.42],
			["creek", Vector2(4060, 700), 1.6], ["creek_snow", Vector2(4060, 700), 1.6], ["creek_steel", Vector2(4060, 700), 1.6],
			["creek_top", Vector2(4100, 200), 1.2], ["creek_street", Vector2(4060, 1420), 1.2]]:
		_sky(str(shot[0]).ends_with("_snow"))
		sc.get_node("World/Creek").set_steel(shot[0] == "creek_steel")
		c.position = shot[1]
		c.zoom = Vector2(shot[2], shot[2])
		RenderingServer.render_loop_enabled = true
		for i in 5:
			await tree.process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join(shot[0] + ".png"))
		RenderingServer.render_loop_enabled = false
	print("saved shots to ", out)
	tree.quit()
