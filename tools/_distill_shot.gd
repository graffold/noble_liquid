# tools/_distill_shot.gd — the still's numbers (user 11-30): the mash screen with
# water + the notebook, the foggy cuts mid-run and after (the reveal), and a
# pantry rack with barrels of three sizes. Never saves.
#   godot --path . res://tools/_distill_shot.tscn -- <out.png>
extends Node

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://distill.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var tree := get_tree()
	var lr = get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	var cs = get_node("/root/CaveState")
	cs.load_save_data({"seed": 424242})
	cs.discover_spring()
	var ms = get_node("/root/MoonshineState")
	var ci = get_node("/root/CraftingInventory")
	ms.reset()
	ms.still_found = true
	ms.still_fixed = true
	ms.valley_opened = true
	ms.cave_water_piped = true
	ms.hand_pump_fixed = true
	ms.still_water = 2
	ms.runs_done = 2
	ms.add_off_books("corn", 120.0)
	ms.add_off_books("malt", 20.0)
	ci.add("apples", 40)
	ci.add(Moonshine.JAR_ITEM, 12)
	ci.add(Moonshine.JUG_ITEM, 4)
	ci.add("charred_wood", 6)
	ms.jars = {"bourbon|4": 14, "bourbon|3": 10, "applejack|3": 8}
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/forest.tscn")
	for i in 50:
		await tree.process_frame
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	if player:
		player.global_position = Moonshine.STILL_POS + Vector2(-60, 110)
	var still = forest.find_child("MoonshineStill", true, false)
	still._recipe = "mixed"
	still._bill = {"corn": 50.0, "apple": 20.0}
	still.interact_from_manager()
	for i in 10:
		await tree.process_frame
	await _shot(out.replace(".png", "_mash.png"))
	still._close()
	ms.start_mash({"corn": 50.0}, 0.85, "all_grain", 25.0)
	ms.wash["day_started"] = ms.today() - 3
	var cg = CutsMinigame.open(ms.potential_jars(), 0.85, func(_r): pass, ms.wash_spirit_gal(), 2)
	await tree.process_frame
	cg.set_process(false)
	while cg.pos < cg.hearts_start + 0.06:
		cg.advance(0.05)
	cg.press()
	while cg.pos < cg.hearts_end - 0.02:
		cg.advance(0.05)
	cg._next_note()
	cg._update_info()
	cg._view.queue_redraw()
	for i in 4:
		await tree.process_frame
	await _shot(out.replace(".png", "_cuts.png"))
	cg.set_process(true)
	cg.press()
	cg.set_process(false)
	for i in 4:
		await tree.process_frame
	await _shot(out.replace(".png", "_reveal.png"))
	cg._close_view()
	# barrels on a pantry rack
	var cc = get_node("/root/CaveCellarState")
	var pan = get_node("/root/PantryState")
	pan.reset()
	pan.visited = true
	var rc: Vector3i = pan.rack_cell(pan.rack_tiles()[0])
	var today: int = ms.today()
	cc.racks[CaveAging.key(rc)] = [
		{"style": "bourbon", "star": 4, "jars": 20, "size_gal": 5, "start_day": today - 90, "proof": 120.0, "last_wiped": today, "samples": 0},
		{"style": "applejack", "star": 3, "jars": 40, "size_gal": 15, "start_day": today - 40, "proof": 120.0, "last_wiped": today, "samples": 0},
	]
	ci.add("cask_5", 1)
	ci.add("wooden_barrel", 1)
	tree.change_scene_to_file("res://scenes/pantry.tscn")
	for i in 30:
		await tree.process_frame
	for s in tree.current_scene.find_children("*", "Area2D", true, false):
		if str(s.get("kind")) == "rack":
			s.interact_from_manager()
			break
	for i in 10:
		await tree.process_frame
	await _shot(out.replace(".png", "_rack.png"))
	tree.quit()
