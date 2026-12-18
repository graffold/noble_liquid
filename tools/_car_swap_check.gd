# Swapping cars mid-delivery keeps the pallet load and the tickets (needs a window, uses the "Test: driving" save):
#   Godot --path . -s res://tools/_car_swap_check.gd -- out=<dir>
# Packs the pallet in code, drives into the Heights, delivers one stop, then swaps through several cars
# ([1-9] in the zone) checking the load, the tickets and the handling each time. Doesn't write the save.
extends SceneTree

var OUT := "user://"
var _f := 0
var _step := 0
var _wait := 0
var _fails := 0
var _items0 := 0
var _cars := [1, 3, 10, 0, 4]     # Gale Force, Grand Outlaw, GRC-GETTR (2 pallets), Velvet Bubble, ends in All Purpose
var _ci := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok:
		_fails += 1

func _pieces(rd) -> int:
	var n := 0
	for p in rd.pallets:
		n += p.unit_count()
	return n

func _process(_dt: float) -> bool:
	_f += 1
	if _wait > 0:
		_wait -= 1
		return false
	var dr = root.get_node("DeliveryRoutes")
	match _step:
		0:
			var ss = root.get_node("SaveSystem")
			ss.active_slot = 1
			_check(ss.load_game(), "Test: driving save loaded")
			# pack it the way a player would (11 pieces), straight into the van's load
			var st := PalletStack.new()
			for pos in [Vector2(10, 10), Vector2(10, 30)]:
				st.add_dropped("keg_half_full", pos, "up", false, "Moonbeam Pale Ale")
			for k in 3:
				st.add_dropped("can_case_full", Vector2(10, 10), "up", false, "Moonbeam Pale Ale")
			for pos in [Vector2(34, 8), Vector2(34, 20)]:
				st.add_dropped("keg_sixth_full", pos, "up", false, "Blood Moon Red Ale")
			for pos in [Vector2(10, 30), Vector2(10, 30), Vector2(38, 34), Vector2(38, 34)]:
				st.add_dropped("bottle_case_full", pos, "up", false, "Blood Moon Red Ale")
			_check(st.all_valid(), "packed a valid pallet")
			dr.van_pallets = [st.to_dict()]
			dr.van_loose = {}
			change_scene_to_file("res://scenes/heights_campus.tscn")
			_step = 1
			_wait = 150
		1:
			var rd = current_scene.get_node_or_null("DeliveryRoute")
			_check(rd != null and _pieces(rd) == 11, "drive starts with the 11-piece pallet")
			# deliver Main St Market (3 can cases of pale) by parking on its pad
			var c: Vector3 = rd._curbs["Main St Market"]
			current_scene._spawn_van(c, 0.0)
			_step = 2
			_wait = 20
		2:
			var rd = current_scene.get_node("DeliveryRoute")
			if rd._choice != null:
				rd._close_choice()
			var mk: Array = dr.todays_book_stops().filter(func(s): return s["name"] == "Main St Market")
			_check(not mk.is_empty() and mk[0]["status"] == "delivered", "Main St Market delivered")
			_items0 = _pieces(rd)
			_check(_items0 == 8, "3 can cases came off → 8 pieces left (%d)" % _items0)
			_step = 3
			_wait = 5
		3:
			# swap to the next car, the way [1-9] does it (same spot, same heading)
			var scn = current_scene
			var rd = scn.get_node("DeliveryRoute")
			var car: int = _cars[_ci]
			scn._vehicle_index = car
			var here: Vector3 = scn._van.position + Vector3(25, 0, 0)    # off the pad so it doesn't deliver again
			scn._spawn_van(here, scn._van.rotation.y)
			_step = 4
			_wait = 12
		4:
			var scn = current_scene
			var rd = scn.get_node("DeliveryRoute")
			var van = scn._van
			var name: String = van.vehicle.spec().display_name
			var on_car := 0
			for p in van.vehicle.pallets:
				on_car += p.unit_count()
			_check(_pieces(rd) == _items0 and on_car == _items0,
				"%s: load kept (%d pieces on the pallet, %d on the car)" % [name, _pieces(rd), on_car])
			_check(rd._book.pages.size() == 6 and rd._book.pages.filter(func(p): return p["delivered"]).size() == 1,
				"%s: tickets kept (6 pages, 1 delivered)" % name)
			_check(float(van.get("_h").get("load_ratio", 0.0)) > 0.0, "%s: handling has the load (load ratio %.2f)" % [name, float(van.get("_h").get("load_ratio", 0.0))])
			_check(rd._overlay == null, "%s: no packing screen popped up" % name)
			root.get_texture().get_image().save_png(OUT + "swap_%d.png" % _ci)
			_ci += 1
			if _ci < _cars.size():
				_step = 3
				_wait = 2
			else:
				var tm = root.get_node("TimeManager")
				_check(int(tm.hour) == 8, "the clock reads the saved 8 AM (hour %d)" % int(tm.hour))
				_check(int(dr.van_vehicle) == 4, "the car you swapped to is remembered (%d)" % int(dr.van_vehicle))
				rd.restart_run()
				_step = 5
				_wait = 150
		5:
			var scn = current_scene
			var rd = scn.get_node_or_null("DeliveryRoute")
			_check(rd != null and _pieces(rd) == 11, "restart: the full 11-piece load is back (%d)" % (_pieces(rd) if rd else -1))
			_check(rd != null and rd._book.pages.size() == 6 and rd._book.pages.filter(func(p): return p["delivered"]).is_empty(), "restart: all 6 tickets open again")
			_check(scn._van.vehicle.spec().display_name == "All Purpose", "restart: you're still in the All Purpose")
			_check(rd != null and rd._overlay == null, "restart: no packing screen")
			root.get_texture().get_image().save_png(OUT + "swap_restart.png")
			print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
			return true
	return false
