# tools/_serving_station_shot.gd — loads the "Taproom test" save, opens taproom service, stages a mix
# of poured pints on the bar (different glasses / beers / heads, incl. a blown one) and saves a
# close-up of the bar pint rail. Read-only (never saves). Scene, windowed:
#   godot --path . res://tools/_bar_pints_shot.tscn -- <out.png>
extends Node

# [beer, style, glass_id, srm, foam_pct, label colour]
const PINTS := [
	["Crystal Pils", "Pilsner (German)", "pilsner_glass", 3.0, 0.12, "e9c84a"],
	["Sunny Weiss", "Hefeweizen", "weizen_glass", 4.0, 0.20, "f39c2e"],
	["Haze Daze", "New England IPA", "ipa_glass", 5.0, 0.10, "7cc242"],
	["Haze Daze", "New England IPA", "blown:teku", 5.0, 0.12, "7cc242"],
	["Midnight Oats", "Oatmeal Stout", "stout_glass", 38.0, 0.10, "2b1d16"],
	["Midnight Oats", "Oatmeal Stout", "snifter", 38.0, 0.08, "2b1d16"],
	["Farmhand Saison", "Saison", "tulip_glass", 5.0, 0.14, "c0532d"],
	["Crystal Pils", "Pilsner (German)", "stein", 3.0, 0.09, "e9c84a"],
	["Sunny Weiss", "Hefeweizen", "shaker_pint", 4.0, 0.35, "f39c2e"],
	["Farmhand Saison", "Saison", "blown:tulip_glass", 5.0, 0.11, "c0532d"],
]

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
	var slots_arg: int = int(args[1]) if args.size() > 1 else 1
	gm.serving_slots = slots_arg
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	ss.active_slot = 9           # enter_taproom() saves — keep the Taproom test slot untouched
	gm.enter_taproom()
	for i in range(30):
		await tree.process_frame
	var om = get_node("/root/OrderManager")
	# pour each one for real through the minigame look (a snapshot like a served pint)
	print("[st] slots=", gm.serving_slots, " capacity=", gm.bar_pint_capacity)
	var seats := 0
	for m in tree.current_scene.find_children("*", "Marker2D", true, false):
		if absf((m as Node2D).global_position.y - 285.0) < 1.0:
			seats += 1
	print("[st] bar seat markers=", seats)
	for pi in gm.bar_pint_capacity:
		var p = PINTS[pi % PINTS.size()]
		var gv: String = str(p[2])
		var mg = PourMinigame.new()
		add_child(mg)
		await tree.process_frame
		var opt: Dictionary = {"var": gv, "name": gv, "count": 5}
		if gv.begins_with("blown:"):
			var gbs = get_node("/root/GlassblowingSkill")
			var base := gv.trim_prefix("blown:")
			opt["blown"] = true
			opt["design"] = gbs.blown_design_for(base)
			opt["etch"] = gbs.get_etch(base)
			opt["colorant"] = gbs.get_colorant(base)
		mg.start(str(p[0]), Color(p[5]), 9999.0, 5, [opt], 2.5)
		mg.set_beer_look(float(p[3]), 0.85 if str(p[1]).contains("IPA") or str(p[1]) == "Hefeweizen" else 0.05)
		await tree.process_frame
		await tree.process_frame
		var cap: float = mg._cap_oz
		mg._foam_oz = cap * float(p[4])
		mg._liquid_oz = cap * 0.92 - mg._foam_oz
		mg._sync_draw()
		om.stage_pint({"beer_name": p[0], "style": p[1], "glass_id": gv, "srm": p[3],
			"foam_pct": p[4], "label_color": p[5], "oz": cap * 0.92, "pour_tag": "perfect",
			"look": mg._look_snapshot()})
		mg.queue_free()
		await tree.process_frame
	for i in range(20):
		await tree.process_frame
	print("[st] staged=", om.staged_pints().size(), " full=", om.bar_is_full())
	var cam := Camera2D.new()
	tree.current_scene.add_child(cam)
	cam.global_position = Vector2(1770, 225)
	cam.zoom = Vector2(4.0, 4.0)
	cam.make_current()
	for st in TaproomBarArt.STYLES:
		gm.bar_style = st
		for i in range(8):
			await tree.process_frame
		cam.make_current()
		for i in range(2):
			await tree.process_frame
		tree.root.get_texture().get_image().save_png(out + "station_%d_%s.png" % [gm.serving_slots, st])
	cam.zoom = Vector2(1.8, 1.8)
	cam.global_position = Vector2(1640, 250)
	gm.bar_style = "rustic"
	for i in range(8):
		await tree.process_frame
	tree.root.get_texture().get_image().save_png(out + "station_%d_wide.png" % gm.serving_slots)
	tree.quit()
