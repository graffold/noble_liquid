# _room_shot.gd — dev tool: opens a room at midday and saves a screenshot.
# Needs a real renderer (not --headless), e.g. with a software Vulkan:
#   godot --path . --resolution 1280x720 --script res://scripts/tests/_room_shot.gd -- res://scenes/qa_lab.tscn out.png
# CAM=x,y,zoom picks the view (default: the whole 1400x900 room).
extends SceneTree

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var tm = root.get_node_or_null("TimeManager")
	if tm and "hour" in tm:
		tm.set("hour", 12)
	change_scene_to_file(args[0])
	await _frames(30)
	var cam := Camera2D.new()
	current_scene.add_child(cam)
	cam.position = Vector2(800, 560)
	cam.zoom = Vector2(0.64, 0.64)
	if OS.get_environment("CAM") != "":
		var c := OS.get_environment("CAM").split(",")
		cam.position = Vector2(float(c[0]), float(c[1]))
		cam.zoom = Vector2(float(c[2]), float(c[2]))
	cam.make_current()
	await _frames(5)
	for n in root.find_children("*", "CanvasModulate", true, false):
		(n as CanvasModulate).color = Color.WHITE
		n.set_process(false)
	await _frames(15)
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(args[1])
	print("saved ", args[1], " ", img.get_size())
	quit()
