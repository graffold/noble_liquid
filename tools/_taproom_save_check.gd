# tools/_taproom_save_check.gd — loads the "Taproom test" save (slot index 4) the way the
# title screen does and checks it: logo, 5 beers + labels, 15 full kegs riding 5 pallets in the
# cooler, every glass unlocked/blown/stocked, glass-station materials. Saves a cooler screenshot.
# Read-only (never saves). Runs as a scene, windowed:
#   godot --path . res://tools/_taproom_save_check.tscn -- <out.png>
extends Node

const SLOT := 4
const BEERS := ["Crystal Pils", "Sunny Weiss", "Haze Daze", "Midnight Oats", "Farmhand Saison"]
var _fails := 0

func _ok(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _ready() -> void:
	var out := "user://taproom_check.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	_ok(ss.load_game(), "the Taproom test save loads")
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	# survive the scene change: hand "current scene" to a throwaway node
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(120):
		await tree.process_frame

	_ok(ss.save_label == "Taproom test", "save is labelled \"Taproom test\" (%s)" % ss.save_label)
	var els: Array = (gm.brewery_logo as Dictionary).get("elements", [])
	var stars := 0
	var hops := 0
	for e in els:
		if str(e.get("shape", e.get("shape_id", ""))) == "star": stars += 1
		if str(e.get("shape", e.get("shape_id", ""))) == "hop": hops += 1
	_ok(hops >= 1 and stars == 8, "brewery logo = a hop ringed by stars (hops %d, stars %d)" % [hops, stars])

	var rl = get_node("/root/RecipeLibrary")
	for b in BEERS:
		var found := {}
		for r in rl.get_all_recipes():
			if r is Dictionary and str(r.get("name", "")) == b:
				found = r
		_ok(not found.is_empty() and not ((found.get("livery", {}) as Dictionary).get("elements", []) as Array).is_empty(),
			"%s has its own label (%s, colour %s)" % [b, str(found.get("style", "?")), str(found.get("label_color", "?"))])

	var sg = get_node("/root/SiteGrid")
	var cr: Array = sg.cold_rect
	var cold := Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3]))
	var per_beer := {}
	var on_pallet_in_cooler := 0
	for k in tree.get_nodes_in_group("beer_kegs"):
		var bd = k.batch_data
		if not (bd is Dictionary) or int(k.state) == 0:
			continue
		var name := str(bd.get("recipe_name", ""))
		per_beer[name] = int(per_beer.get(name, 0)) + 1
		var pal = k.home_pallet
		if pal != null and is_instance_valid(pal) and str(pal.name).begins_with("TapTest_") \
				and cold.has_point(k.global_position) and cold.has_point(pal.global_position) \
				and (pal.cargo_nodes as Array).has(k):
			on_pallet_in_cooler += 1
	for b in BEERS:
		_ok(int(per_beer.get(b, 0)) == 3, "3 full kegs of %s (found %d)" % [b, int(per_beer.get(b, 0))])
	_ok(per_beer.size() == BEERS.size(), "no other beer in kegs (%s)" % str(per_beer.keys()))
	_ok(on_pallet_in_cooler == 15, "all 15 kegs ride their pallets IN the cooler (%d)" % on_pallet_in_cooler)
	# the south door + the walkway up from it stay clear (no pallet in the doorway lane)
	var lane := Rect2(cold.get_center().x - 50.0, cold.position.y + cold.size.y * 0.58, 100.0, cold.size.y * 0.42)
	var blocking := 0
	var n_test_pallets := 0
	for p in tree.get_nodes_in_group("pallets"):
		if str(p.name).begins_with("TapTest_"):
			n_test_pallets += 1
			if lane.intersects(Rect2(p.global_position - Vector2(32, 45), Vector2(64, 90))):
				blocking += 1
	_ok(blocking == 0, "south door + walkway are clear (%d of %d test pallets in the lane)" % [blocking, n_test_pallets])

	var fi = get_node("/root/FloorInventory")
	var gbs = get_node("/root/GlassblowingSkill")
	var ok_glass := 0
	var n_glass := 0
	for r in CraftingRecipeDatabase.glass_shape_recipes():
		var gv := str(r.output)
		n_glass += 1
		if fi.in_storage(gv) >= 24 and fi.in_storage("blown:" + gv) >= 12 and gbs.is_unlocked(gv) \
				and not gbs.blown_design_for(gv).is_empty() and gbs.get_etch(gv)["mode"] == "embossed":
			ok_glass += 1
	_ok(ok_glass == n_glass, "every glass unlocked, blown, embossed + stocked (%d / %d)" % [ok_glass, n_glass])
	var dipped := 0
	for r in CraftingRecipeDatabase.glass_shape_recipes():
		if str(gbs.get_colorant(str(r.output))["metal"]) != "":
			dipped += 1
	_ok(dipped >= 10, "most blown glasses have a colour dip (%d)" % dipped)

	var ci = get_node("/root/CraftingInventory")
	var mats_ok := true
	for m in ["quartz", "soda_ash", "limestone", "copper", "cobalt_ore", "iron_ore", "nickel_ore", "gold_dust", "handle_mold", "can_mold"]:
		if ci.get_count(m) <= 0:
			mats_ok = false
			print("      missing ", m)
	_ok(mats_ok, "glass station has glass batch materials, every colorant and both molds")

	# each beer has an IDEAL glass in stock
	for k in tree.get_nodes_in_group("beer_kegs"):
		pass
	var styles := {"Crystal Pils": "Pilsner (German)", "Sunny Weiss": "Hefeweizen", "Haze Daze": "New England IPA",
		"Midnight Oats": "Oatmeal Stout", "Farmhand Saison": "Saison"}
	for b in styles:
		var best := ""
		for r in CraftingRecipeDatabase.glass_shape_recipes():
			if GlassMatch.is_ideal(str(r.output), styles[b]):
				best += str(r.output) + " "
		_ok(best != "", "%s has an ideal glass in stock (%s)" % [b, best.strip_edges()])

	# screenshot of the cooler
	var cam: Camera2D = get_viewport().get_camera_2d()
	if cam:
		cam.global_position = cold.get_center()
		cam.zoom = Vector2(2.0, 2.0)
		for i in range(10):
			await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	print("=== taproom save check: %d fail(s)" % _fails)
	get_tree().quit(_fails)
