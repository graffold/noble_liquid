# tools/_max_taps_mock.gd — mock-up (never saved): fill the back wall with taps, leave
# the open-sign spot, move glass storage + glass sink off the back wall.
#   godot --path . res://tools/_max_taps_mock.tscn -- <out_dir>
extends Node

const SLOT := 4

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1
	get_node("/root/GameManager").is_new_game = false
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	get_tree().change_scene_to_file("res://scenes/main.tscn")
	for i in 90:
		await get_tree().process_frame
	var main := get_tree().current_scene
	if main.has_method("_apply_mode_lighting"):
		main._apply_mode_lighting(true)
	var tr := main.get_node("World/Taproom")
	for n in ["TapBox2SlotBG", "TapBox2SlotLbl"]:
		var p := tr.get_node_or_null(n) as CanvasItem
		if p: p.visible = false
	# 11 bays: x 1475 … 1975 (the 4 starting taps shift 3 px onto this grid)
	var xs := []
	for i in 11:
		xs.append(1475.0 + i * 50.0)
	for i in 4:
		(tr.get_node("TapHandle%d" % (i + 1)) as Node2D).position.x = xs[i]
	var script: GDScript = load("res://scripts/taproom/tap_handle_taproom.gd")
	for i in range(4, 11):
		script.spawn_back_bar_tap(tr, Vector2(xs[i], 70.0), "TapHandle%d" % (i + 1))
	# glass sink a little lower on the east wall; glass storage sideways on the east
	# wall past the bar's end (front facing west)
	var dw := tr.get_node("Dishwasher") as Node2D
	dw.global_position = Vector2(1978, 167)
	var gs := tr.get_node("GlassStorage") as Node2D
	gs.global_position = Vector2(1985, 330)
	gs.set_facing("west")
	for i in 8:
		await get_tree().process_frame
	var cam := Camera2D.new()
	main.add_child(cam)
	cam.global_position = Vector2(1675, 190)
	cam.zoom = Vector2(1.9, 1.9)
	cam.make_current()
	for i in 8:
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png(out + "max_taps.png")
	print("[mock] taps=", get_tree().get_nodes_in_group("tap_handles").size())
	get_tree().quit()
