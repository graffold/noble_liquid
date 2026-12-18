# tools/_starter_stock_check.gd — NEW game → the two house beers in the cold room + today's
# Heights 2.0 route. Windowed:  godot --path . res://tools/_starter_stock_check.tscn -- <out.png>
extends Node

var _fails := 0

func _ok(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _ready() -> void:
	var out := "user://starter_stock.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var gm = get_node("/root/GameManager")
	gm.is_new_game = true
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(150):
		await tree.process_frame
	for c in tree.current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			get_node("/root/MenuStack").pop()
	var sg = get_node("/root/SiteGrid")
	var cold := Rect2(float(sg.cold_rect[0]), float(sg.cold_rect[1]), float(sg.cold_rect[2]), float(sg.cold_rect[3]))
	var by_beer := {}
	var full_in_empty_area := 0
	for k in tree.get_nodes_in_group("beer_kegs"):
		if int(k.state) != 2:
			continue
		var b: String = str(k.batch_data.get("recipe_name", ""))
		by_beer[b] = int(by_beer.get(b, 0)) + 1
		if not cold.grow(10).has_point(k.global_position):
			full_in_empty_area += 1
	print("full kegs by beer: ", by_beer)
	_ok(int(by_beer.get("Pale Never Fails", 0)) == 20, "20 Pale Never Fails kegs (10 halves + 10 sixtels)")
	_ok(int(by_beer.get("Saison Tonight", 0)) == 16, "16 Saison Tonight kegs (6 halves + 10 sixtels)")
	_ok(full_in_empty_area == 0, "no full kegs outside the cold room (%d)" % full_in_empty_area)
	var cases := {}
	for p in tree.get_nodes_in_group("pallets"):
		if p.has_meta("packaged_beer_data"):
			var d: Dictionary = p.get_meta("packaged_beer_data")
			cases[str(d.get("recipe_name")) + "/" + str(d.get("package_type"))] = int(p.cargo_qty)
	print("cases: ", cases)
	_ok(int(cases.get("Pale Never Fails/can", 0)) == 50, "50 can cases of Pale Never Fails")
	_ok(int(cases.get("Saison Tonight/bottle", 0)) == 25, "25 bottle cases of Saison Tonight")
	var rl = get_node("/root/RecipeLibrary")
	_ok(rl.get_names().has("Pale Never Fails") and rl.get_names().has("Saison Tonight"), "both recipes exist")
	var sku = get_node("/root/SkuLineup")
	_ok(sku.is_sku("Pale Never Fails") and sku.is_sku("Saison Tonight"), "both in the Beer Line Up")
	var va = get_node("/root/VenueAccounts")
	print("stock_by_beer: ", va.stock_by_beer())
	var dr = get_node("/root/DeliveryRoutes")
	var today: Array = dr.todays_stops().filter(func(s): return DeliveryRoutes.is_nh(s))
	print("today (%s): " % DeliveryRoutes.DAY_NAMES[dr._today()], today.map(func(s): return s["name"]))
	if dr._today() != 6:
		_ok(today.size() == dr.nh_names_on(dr._today()).size() and today.size() > 0, "today's Heights 2.0 stops posted (%d)" % today.size())
		print(dr.load_truck())
		print("truck: ", dr.truck_summary())
		_ok(dr.open_stops_today().filter(func(s): return DeliveryRoutes.is_nh(s) and s["status"] == "loaded").size() == today.size(), "all of today's stops loaded")
	# screenshot: player in the cold box (roof fades), camera on it
	var pl = tree.get_first_node_in_group("player")
	if pl:
		pl.global_position = cold.position + Vector2(cold.size.x * 0.5, cold.size.y - 30)
	var cam: Camera2D = get_viewport().get_camera_2d()
	if cam:
		cam.global_position = cold.get_center()
		cam.zoom = Vector2(1.6, 1.6)
	for i in range(30):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	print("=== starter stock check: %d fail(s)" % _fails)
	get_tree().quit(_fails)
