# delivery_path_test.gd — headless: the parking-lot car walks you down ONE path with a pad:
# orders → route → car → load → drive, and Back goes one step back each time.
# Run: godot --headless --path <project> --script scripts/tests/delivery_path_test.gd
extends SceneTree

var _fails := 0
var _door = null

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _press(action: String) -> void:
	for down in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await process_frame

## The step on screen: the open child of the car door with this script.
func _on(file: String) -> Node:
	for c in _door.get_children():
		if not c.is_queued_for_deletion() and c.get_script() and str(c.get_script().resource_path).ends_with(file):
			return c
	return null

func _menu() -> Array:
	return _door._layer.find_children("*", "Button", true, false).map(func(b): return b.text) if _door._layer else []

func _run() -> void:
	await process_frame
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	dr.truck.clear()
	dr.van_pallets = []
	dr.van_loose = {}
	dr.van_vehicle = 0
	dr.owned_cars = load("res://scripts/data/delivery_vehicle_database.gd").all_types().map(func(v): return v.display_name)
	dr.post_test_manifest()
	dr.nh_enabled = false                        # only the older Heights run, so there's one path to walk
	dr.stops = dr.stops.filter(func(s): return not dr.is_nh(s))
	var gd := GDScript.new()                      # a car door that notes where it would drive
	gd.source_code = "extends \"res://scripts/logistics/car_door.gd\"\nvar went := \"\"\nfunc _go(path: String) -> void:\n\twent = path\n"
	gd.reload()
	_door = gd.new()
	root.add_child(_door)
	_check(dr.plan_stops().size() >= 2, "several stops to plan (%d)" % dr.plan_stops().size())

	print("— the menu —")
	_door._open_menu()
	await process_frame
	print("       ", _menu())
	_check(_menu().filter(func(t): return t.contains("Start today's deliveries")).size() >= 1, "one button starts the deliveries")
	_check(not _menu().any(func(t): return t.contains("Drive") or t.contains("Test Track") or t.contains("Load")),
		"no Drive before the car is loaded, no repeats, other places tucked away")
	_door._hide_menu()

	print("— down the path —")
	_door._open_tickets(false, true)
	await process_frame
	_check(_on("ticket_viewer.gd") != null and paused, "1: the orders")
	await _press("ui_accept")
	var ro = _on("route_order_overlay.gd")
	_check(ro != null and _on("ticket_viewer.gd") == null, "2: A goes on to the route")
	for i in range(ro._stops.size() - 1, -1, -1):          # back to front
		ro._toggle(i)
	var want: Array = ro._order.map(func(i): return ro._stops[i]["name"])
	ro._done_btn.grab_focus()
	await _press("ui_accept")
	_check(dr.plan_stops().map(func(s): return s["name"]) == want, "the tickets follow the route before anything is loaded")
	var cs = _on("car_select_screen.gd")
	_check(cs != null, "3: then the car")
	await _press("ui_right")
	await _press("ui_accept")
	var ov = _on("pallet_pack_overlay.gd")
	_check(ov != null and dr.van_vehicle == 1, "4: then loading that car")
	_check(ov._view.order_tickets.map(func(t): return t["name"]) == want, "the loading list is in route order")

	print("— and back —")
	ov._view.close_tutorial()
	ov._on_cancel()
	await process_frame
	_check(_on("car_select_screen.gd") != null and paused, "Back from loading: the car")
	await _press("ui_cancel")
	ro = _on("route_order_overlay.gd")
	_check(ro != null and paused and ro._order.size() == ro._stops.size() and ro._stops.map(func(s): return s["name"]) == want,
		"Back from the car: the route, still numbered your way")
	ro._back()
	await process_frame
	_check(_on("ticket_viewer.gd") != null and paused, "Back from the route: the orders")
	await _press("ui_cancel")
	_check(_door._layer != null and _on("ticket_viewer.gd") == null, "Back from the orders: the menu")
	_door._hide_menu()
	await process_frame
	await process_frame
	_check(root.get_node("MenuStack")._depth == 0, "every screen closed behind itself (%d open)" % root.get_node("MenuStack")._depth)

	print("— load and drive —")
	_door._pick_and_load()
	await process_frame
	await _press("ui_accept")
	ov = _on("pallet_pack_overlay.gd")
	if ov._view.tutorial_open():
		ov._view.close_tutorial()
	var k: Array = ov._view._still_to_load()[0]
	ov._view._cur_brand = k[0]
	ov._view._cur_cargo = k[1]
	ov._view._place(Vector2(24, 20))
	ov._view._confirm_truck()
	await process_frame
	print("       ", _menu())
	_check(_menu().any(func(t): return t.contains("Drive the route")), "5: loaded, so the menu says Drive")
	_check(paused and root.get_node("MenuStack")._depth == 1, "the game waits behind the menu")
	_check(not _menu().any(func(t): return t.contains("Start today")), "and no longer Start")
	for b in _door._layer.find_children("*", "Button", true, false):
		if b.text.contains("Drive the route"):
			b.grab_focus()
	await _press("ui_accept")
	_check(_door.went.ends_with("heights_campus.tscn") or _door.went.ends_with("heights2.tscn"), "A drives off (%s)" % _door.went.get_file())

	print("— somewhere else —")
	_door._open_elsewhere(_door._destinations())
	await process_frame
	_check(_menu().any(func(t): return t.contains("Test Track")) and _menu().any(func(t): return t.contains("Visit a brewery")),
		"the other places are still there")
	_door._close()
	await process_frame
	await process_frame
	_check(not paused and root.get_node("MenuStack")._depth == 0, "Cancel: back to playing")
	print("=== delivery path: %d fail(s)" % _fails)
	quit(1 if _fails > 0 else 0)
