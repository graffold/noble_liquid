# tools/_nh_delivery_flow_check.gd — NEW game → the Heights 2.0 flow at the car door:
# menu → today's orders → plan the route on the Heights 2.0 map → load the car
# (beer leaves the cold room) → drop-offs off a real pallet pay money.
# Windowed:  godot --path . res://tools/_nh_delivery_flow_check.tscn -- <out_dir>
extends Node

var _fails := 0
var _out := "user://"

func _ok(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _shot(name: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("   saved ", name)

func _stock() -> Dictionary:
	var out := { "kegs": 0, "cans": 0, "bottles": 0 }
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if int(k.state) == 2:
			out["kegs"] += 1
	for p in get_tree().get_nodes_in_group("pallets"):
		if p.has_meta("packaged_beer_data"):
			var d: Dictionary = p.get_meta("packaged_beer_data")
			out["cans" if str(d.get("package_type")) == "can" else "bottles"] += int(p.cargo_qty)
	return out

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	get_node("/root/GameManager").is_new_game = true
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
	var dr = get_node("/root/DeliveryRoutes")
	var em = get_node("/root/EconomyManager")
	var today: Array = dr.todays_book_stops(true)
	print("today (%s): " % DeliveryRoutes.DAY_NAMES[dr._today()], today.map(func(s): return "%s [%s %s]" % [s["name"], s["pkg"], s["status"]]))
	_ok(today.size() >= 1, "today's Heights 2.0 tickets exist before loading (%d)" % today.size())

	# 1) the car-door menu
	var door = load("res://scripts/logistics/car_door.gd").new()
	tree.current_scene.add_child(door)
	door._open_menu()
	await tree.process_frame
	var texts: Array = []
	for b in door._layer.find_children("*", "Button", true, false):
		texts.append((b as Button).text)
	print("menu: ", texts)
	_ok(texts.any(func(t): return t.contains("Start today's deliveries")), "menu: start today's deliveries")
	_ok(not texts.any(func(t): return t.contains("Drive the route")), "menu: no Drive until the car is loaded")
	await _shot("nh_car_menu.png")

	# 2) the tickets
	door._open_tickets(true, true)
	await tree.process_frame
	var tv: TicketViewer = door.find_children("*", "TicketViewer", false, false)[0] if not door.find_children("*", "TicketViewer", false, false).is_empty() else null
	_ok(tv != null and tv._book.pages.size() == today.size() if tv and tv._book.get("pages") != null else tv != null, "ticket book opens with today's stops")
	await _shot("nh_tickets.png")
	if tv:
		tv.queue_free()

	# 3) the route planner on the Heights 2.0 map
	door._plan_route(true)
	await tree.process_frame
	var ro = door.find_children("*", "RouteOrderOverlay", false, false)
	_ok(today.size() < 2 or not ro.is_empty(), "the route planner opened")
	if not ro.is_empty():
		var r = ro[0]
		_ok(r._nh and not r._md.get("roads", []).is_empty(), "it draws the Heights 2.0 roads (%d segments)" % r._md.get("roads", []).size())
		await _shot("nh_route_map.png")
		var rev: Array = []
		for i in range(r._stops.size() - 1, -1, -1):
			r._toggle(i)
		r._finish()
		await tree.process_frame
		var order: Array = dr.plan_stops(true).map(func(s): return s["name"])
		print("route order: ", order)
		_ok(order[0] == today.back()["name"] if today.size() > 1 else true, "the tickets follow the picked order")
	for c in door.find_children("*", "CarSelectScreen", false, false):
		await _shot("nh_car.png")
		c._close()

	# 4) Load the pallet (12-14 flow): the packer offers the cold room; nothing leaves
	#    stock until the pallet is strapped down, then exactly what was packed does
	var before := _stock()
	door._open_packer(true)
	await tree.process_frame
	_ok(_stock() == before, "opening the packer takes nothing yet")
	var ov = door.find_children("*", "PalletPackOverlay", false, false)
	await _shot("nh_packer.png")
	var view: PalletStackView = ov[0]._view
	if view.tutorial_open():
		view.close_tutorial()
	var need_cases := 0
	for t in view.order_tickets:
		for cv in t["need"]:
			if str(cv).ends_with("case_full"):
				need_cases += int(t["need"][cv])
			for n in int(t["need"][cv]):
				view._cur_brand = str(t["beer"])
				view._cur_cargo = cv
				view._cur_orient = "up"
				var placed := false
				for yy in range(9, 40, 4):
					for xx in range(9, 48, 4):
						if placed:
							break
						var it = view._place(Vector2(xx, yy))
						if it == null:
							break
						if view.stack.is_item_valid(it):
							placed = true
						else:
							view._remove(it)
	var ps: PalletStack = view.stack
	print("packed ", ps.items.size(), " pieces")
	view._confirm_truck()
	await tree.process_frame
	var after := _stock()
	print("stock before ", before, "  after ", after)
	_ok(after["cans"] + after["bottles"] == before["cans"] + before["bottles"] - need_cases, "cases left the cold room (%d)" % need_cases)
	_ok(after["kegs"] < before["kegs"] or today.all(func(s): return float(s["bbl"]) < 0.01), "kegs left the cold room (%d → %d)" % [before["kegs"], after["kegs"]])
	_ok(dr.todays_book_stops(true).all(func(s): return s["status"] == "loaded"), "every stop is loaded")
	_ok(dr.van_pallets.size() == 1, "the pallet rides on DeliveryRoutes.van_pallets")

	await _shot("nh_car_menu_loaded.png")
	if door._layer:
		door._close()

	# 5) drive: drop each stop off the pallet (a stand-in for heights2's van)
	var fake_scene := GDScript.new()
	fake_scene.source_code = "extends Node\nvar _van = null\nvar data = {}\nfunc _ground_y(_x, _z): return 0.0\n"
	fake_scene.reload()
	var fake_van := GDScript.new()
	fake_van.source_code = "extends Node\nvar vehicle = null\n"
	fake_van.reload()
	var nh_scene: Node = fake_scene.new()
	var van: Node = fake_van.new()
	van.vehicle = DeliveryVehicle.new(load("res://scripts/data/delivery_vehicle_database.gd").at(0).display_name)
	nh_scene._van = van
	nh_scene.add_child(van)
	tree.current_scene.add_child(nh_scene)
	var drv = load("res://scripts/logistics/nh_route_driver.gd").new()
	drv.nh = nh_scene
	nh_scene.add_child(drv)
	await tree.process_frame
	_ok(drv._pallet_mode(), "the drive picks up the packed pallet")
	var money0: float = float(em.money)
	for s in dr.open_book_stops(true):
		drv._drop(str(s["name"]))
		print("   ", s["name"], ": ", s["status"], "  $", s.get("paid", 0))
	var paid: float = float(em.money) - money0
	_ok(paid > 0.0, "drop-offs paid $%.0f" % paid)
	_ok(dr.todays_book_stops(true).all(func(s): return s["status"] == "delivered"), "every stop delivered")
	var on_left := 0
	for p in drv.pallets:
		on_left += p.items.size()
	_ok(on_left == ps.items.size() - ps.items.size() or on_left == 0, "the pallet is empty after the route (%d left)" % on_left)
	print("=== nh delivery flow check: %d fail(s)" % _fails)
	get_tree().quit()
