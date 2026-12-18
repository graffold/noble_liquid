# tools/_moonshine_shot.gd — screenshots of the hidden still: the clearing, the
# Still menu (mash bill), the mash minigame and the cuts minigame. Uses the
# "Taproom test" save, read-only (never saves).
#   godot --path . res://tools/_moonshine_shot.tscn -- <out.png>
extends Node

const SLOT := 4

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)

func _ready() -> void:
	var out := "user://moonshine_shot.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	var ms = get_node("/root/MoonshineState")
	ms.reset()
	ms.suspicion = 34.0
	ms.suspicion_log = [{"day": 1, "amount": 8.0, "why": "smoke from the still"}, {"day": 1, "amount": 5.0, "why": "a tree cut near the still"}]
	ms.jars = {"4": 6, "2": 9}
	var ing = get_node("/root/IngredientInventory")
	ing.add_raw_grain("corn", 200.0)
	ing.add_raw_grain("barley", 50.0)
	ing.add_raw_grain("sugar_beet", 75.0)
	get_node("/root/CraftingInventory").add("potatoes", 15)
	tree.change_scene_to_file("res://scenes/forest.tscn")
	for i in range(60):
		await tree.process_frame
	var forest := tree.current_scene
	var player := forest.find_child("Player", true, false) as Node2D
	if player:
		player.global_position = Moonshine.STILL_POS + Vector2(-60, 110)
	for i in range(30):
		await tree.process_frame
	await _shot(out)
	var still = forest.find_child("MoonshineStill", true, false)
	get_node("/root/CraftingInventory").add("apples", 60)
	get_node("/root/CraftingInventory").add("cherries", 40)
	ms.jars = {"bourbon|4": 6, "kirsch|5": 3, "moonshine|2": 9}
	still._bill = {"corn": 100.0, "rye": 25.0, "barley": 25.0}
	still.interact_from_manager()
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_menu.png"))
	still._close()
	ms.add_off_books("corn", 75.0)
	ms.add_off_books("rye", 25.0)
	still._recipe = "all_grain"
	still._bill = {"corn": 75.0, "rye": 25.0}
	still.interact_from_manager()
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_allgrain.png"))
	still._close()
	ms.patches = {"0": {"crop": "apple", "ready_day": ms.today(), "harvests": 1}, "3": {"crop": "potato", "ready_day": ms.today() + 3, "harvests": 0}}
	ms.changed.emit()
	player.global_position = Moonshine.PATCH_POSITIONS[0] + Vector2(-40, 70)
	for i in range(20):
		await tree.process_frame
	await _shot(out.replace(".png", "_patch.png"))
	var hp = forest.find_child("HiddenPatch1", true, false)
	hp.interact_from_manager()
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_patchmenu.png"))
	hp._close()
	ms.wash = {"sugar_lbs": 80.0, "day_started": ms.today() - 1, "bill": {"cherry": 40.0, "apple": 20.0}, "mash_score": 0.9}
	still._mode = "natural"
	still.interact_from_manager()
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_ready.png"))
	still._close()
	var tmx = get_node("/root/TimeManager")
	while not (tmx.day_of_week() in Moonshine.BUYER_DAYS):
		tmx.spend_minutes(1440.0)
	var buyer = forest.find_child("MoonshineBuyer", true, false)
	buyer._sync()
	buyer.interact_from_manager()
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_buyer.png"))
	buyer._close()
	var mm = MashMinigame.open(func(_s): pass)
	for i in range(80):
		mm.step(0.05, 1.0)
	for i in range(10):
		await tree.process_frame
	await _shot(out.replace(".png", "_mash.png"))
	mm._finish(-1.0)
	await tree.process_frame
	var cg = CutsMinigame.open(30.0, 0.8, func(_r): pass)
	await tree.process_frame
	cg.set_process(false)
	while cg.pos < cg.hearts_start:
		cg.advance(0.05)
	cg.press()
	for i in 20:
		cg.advance(0.05)
	cg._view.queue_redraw()
	for i in range(6):
		await tree.process_frame
	await _shot(out.replace(".png", "_cuts.png"))
	tree.quit()
