# tools/_tapline_shot.gd — screenshot of the tap line dirt meters (taproom closed) + the Tap Lines menu.
# Read-only (never saves). Windowed: godot --path . res://tools/_tapline_shot.tscn -- <meters.png> <menu.png>
# Puts 4 branded kegs on taps 1-4 and fakes packaged stock so the shelf rules show:
#   tap 1 Crystal Pils  = cans AND bottles in stock -> bottle + can
#   tap 2 Sunny Weiss   = only cans in stock        -> can only
#   tap 3 Haze Daze     = nothing packaged          -> its label's own container (pulled handle)
#   tap 4 Midnight Oats = nothing packaged, keg almost kicked (red gauge)
# Read-only (never saves). Windowed:
#   godot --path . res://tools/_backbar_shot.tscn -- <out.png>
extends Node

const SLOT := 4
const BEERS := ["Crystal Pils", "Sunny Weiss", "Haze Daze", "Midnight Oats"]
const STOCK_SRC := "extends Node2D\nvar cargo_qty: int = 20\n"

func _ready() -> void:
	var out := "user://backbar_shot.png"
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
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	# fake packaged stock (case pallets) for the shelf rules
	var gs := GDScript.new()
	gs.source_code = STOCK_SRC
	gs.reload()
	for pair in [["Crystal Pils", "can"], ["Crystal Pils", "bottle"], ["Sunny Weiss", "can"]]:
		var p: Node2D = gs.new()
		p.add_to_group("pallets")
		p.set_meta("packaged_beer_data", {"recipe_name": pair[0], "package_type": pair[1]})
		main.add_child(p)
	# a player-ADDED 5th tap (runtime spawn) must get the same 3D look
	var t1 := main.find_child("TapHandle1", true, false) as Node2D
	var tap_script: GDScript = load("res://scripts/taproom/tap_handle_taproom.gd")
	var t5: Node2D = tap_script.spawn_back_bar_tap(t1.get_parent(), t1.position - Vector2(50, 0), "TapHandle5")
	print("tap5 back_bar=", t5.get("back_bar"), " art=", t5._bb_art_ok())
	# kegs onto taps 1-4
	for i in range(4):
		var tap := main.find_child("TapHandle%d" % (i + 1), true, false)
		var slot = tap.get_node("TapSlot")
		if slot.connected_keg != null:
			var old = slot.eject_keg_to_floor()
			if old != null:
				old.global_position = Vector2(2400, 900)   # out of the shot
		for k in tree.get_nodes_in_group("beer_kegs"):
			var bd = k.batch_data
			if bd is Dictionary and str(bd.get("recipe_name", "")) == BEERS[i] and not bool(k.is_on_tap):
				print("tap %d <- %s : %s" % [i + 1, BEERS[i], str(slot.snap_loose_keg(k))])
				break
	for n in ["TapHandle1", "TapHandle2", "TapHandle3", "TapHandle4"]:
		var t := main.find_child(n, true, false)
		if t.tap_slot.connected_keg != null:
			t._bb_refresh_shelf(t.tap_slot.connected_keg)
	var t3 := main.find_child("TapHandle3", true, false)
	t3._is_pouring = true
	var t4 := main.find_child("TapHandle4", true, false)
	var k4 = t4.get_node("TapSlot").connected_keg
	if k4 != null:
		k4.pints_in_keg = 9
	var player := main.find_child("Player", true, false)
	if player:
		player.global_position = Vector2(1700, 150)
	for c in main.find_children("*", "Camera2D", true, false):
		(c as Camera2D).enabled = false
	var cam := Camera2D.new()
	cam.global_position = Vector2(1528, 66)
	cam.zoom = Vector2(5.0, 5.0)
	main.add_child(cam)
	cam.make_current()
	# Tap line states: 1 clean · 2 ten days · 3 overdue + sour carryover · 4 + 5 soaking
	var tls = get_node("/root/TapLineState")
	tls.reset()
	var today: int = tls.today()
	for n in ["TapHandle1", "TapHandle2", "TapHandle3", "TapHandle4", "TapHandle5"]:
		tls._line(n)
	tls._lines["TapHandle2"]["clean_day"] = today - 10
	tls._lines["TapHandle3"]["clean_day"] = today - 17
	tls._lines["TapHandle3"]["carry_kind"] = "sour"
	tls._lines["TapHandle3"]["carry_oz"] = 500.0
	get_node("/root/EconomyManager").add_money(100.0)
	print("clean 4,5: ", tls.start_cleaning(["TapHandle4", "TapHandle5"]))
	t3._is_pouring = false
	for i in range(240):
		await tree.process_frame
		if i % 30 == 0:
			for n in ["TapHandle1", "TapHandle2", "TapHandle3", "TapHandle4", "TapHandle5"]:
				main.find_child(n, true, false).queue_redraw()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	TapLineMenu.open(main.find_child("TapHandle2", true, false))
	for i in range(20):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	var out2 := out.replace(".png", "_menu.png")
	get_viewport().get_texture().get_image().save_png(out2)
	print("saved ", out2)
	var menu = main.get_node_or_null("TapLineMenu")
	if menu:
		menu._show_rules = true
		menu._msg.text = ""
		var tlsx = get_node("/root/TapLineState")
		tlsx.set_clean_day(6, false)
		tlsx.set_carry_rule("flavored", "never")
		menu._refresh()
	for i in range(20):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	var out3 := out.replace(".png", "_rules.png")
	get_viewport().get_texture().get_image().save_png(out3)
	print("saved ", out3)
	tree.quit()
