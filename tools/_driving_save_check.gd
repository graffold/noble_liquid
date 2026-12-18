# Loads the "Test: driving" save (slot index 1) and walks the delivery flow with stills (needs a window):
#   Godot --path . -s res://tools/_driving_save_check.gd -- out=<dir>
# brewery (Beer Line Up page) → parking-lot car menu → tickets → load the pallet (orders countdown) → drive.
extends SceneTree

var OUT := "user://"
var _f := 0
var _step := 0
var _wait := 0
var _door = null
var _fails := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _shot(name: String) -> void:
	root.get_texture().get_image().save_png(OUT + name + ".png")
	print("[shot] ", name)

func _check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok:
		_fails += 1

func _find_script(node: Node, suffix: String) -> Node:
	if node.get_script() and String(node.get_script().resource_path).ends_with(suffix):
		return node
	for c in node.get_children():
		var r := _find_script(c, suffix)
		if r:
			return r
	return null

func _process(_dt: float) -> bool:
	_f += 1
	if _wait > 0:
		_wait -= 1
		return false
	var ss = root.get_node("SaveSystem")
	var dr = root.get_node("DeliveryRoutes")
	match _step:
		0:
			ss.active_slot = 1
			_check(ss.load_game(), "the Test: driving save loads")
			root.get_node("GameManager").is_new_game = false
			var gm = root.get_node("GameManager")
			_check(gm.brewery_name == "Hoppy Moon", "brewery is Hoppy Moon")
			_check((gm.brewery_logo.get("elements", []) as Array).any(func(e): return str(e.get("shape", "")) == "moon"), "logo has a moon")
			_check(ss.save_label == "Test: driving", "save label 'Test: driving'")
			var sku = root.get_node("SkuLineup")
			_check(sku.is_sku("Moonbeam Pale Ale") and sku.is_sku("Blood Moon Red Ale"), "both beers in the Beer Line Up")
			_check(dr.todays_book_stops().size() == 6, "6 tickets for today (%d)" % dr.todays_book_stops().size())
			change_scene_to_file("res://scenes/main.tscn")
			_step = 1
			_wait = 120
		1:
			var va = root.get_node("VenueAccounts")
			var stock: Dictionary = va.stock_by_beer()
			print("  brewery stock: ", stock)
			_check(int(stock.get("Moonbeam Pale Ale", {}).get("cases", 0)) > 0 and float(stock.get("Moonbeam Pale Ale", {}).get("kegs_bbl", 0.0)) > 0.0, "pale ale: cases + kegs in the brewery")
			_check(int(stock.get("Blood Moon Red Ale", {}).get("cases", 0)) > 0 and float(stock.get("Blood Moon Red Ale", {}).get("kegs_bbl", 0.0)) > 0.0, "red ale: cases + kegs in the brewery")
			var menu = load("res://scenes/computer_menu.tscn").instantiate()
			current_scene.add_child(menu)
			set_meta("menu", menu)
			_step = 2
			_wait = 4
		2:
			var menu = get_meta("menu")
			menu.tabs.current_tab = menu.tabs.get_node(menu.LINEUP_TAB).get_index()
			_step = 3
			_wait = 30        # label art rasterizes async
		3:
			_shot("drv_1_lineup")
			get_meta("menu")._on_close_pressed()      # closes it the way the Close button does (pops the pause)
			change_scene_to_file("res://scenes/outside.tscn")
			_step = 4
			_wait = 60
		4:
			_door = _find_script(current_scene, "car_door.gd")
			_check(_door != null, "found the parking-lot car")
			_door._open_menu()
			_step = 5
			_wait = 6
		5:
			_shot("drv_2_car_menu")
			_door._open_tickets()
			_step = 6
			_wait = 20
		6:
			_shot("drv_3_tickets")
			var tv = _find_script(_door, "ticket_viewer.gd")
			tv._book.flip(2)
			_step = 7
			_wait = 20
		7:
			_shot("drv_4_tickets_page3")
			var tv = _find_script(_door, "ticket_viewer.gd")
			tv.closed.emit()
			tv.queue_free()
			_step = 8
			_wait = 6
		8:
			_door._open_packer()
			_step = 9
			_wait = 20
		9:
			_shot("drv_5_packer_empty")
			var ov = _find_script(_door, "pallet_pack_overlay.gd")
			var view = ov._view
			var st = view.stack
			# the pale ale goes on: 2 half kegs on the deck, 3 can cases on them
			for pos in [Vector2(10, 10), Vector2(10, 30)]:
				st.add_dropped("keg_half_full", pos, "up", false, "Moonbeam Pale Ale")
				view.available["Moonbeam Pale Ale"]["keg_half_full"] -= 1
			for k in 3:
				st.add_dropped("can_case_full", Vector2(10, 10), "up", false, "Moonbeam Pale Ale")
				view.available["Moonbeam Pale Ale"]["can_case_full"] -= 1
			view._render()
			_step = 10
			_wait = 10
		10:
			_shot("drv_6_packer_half")
			var ov = _find_script(_door, "pallet_pack_overlay.gd")
			var view = ov._view
			var st = view.stack
			for pos in [Vector2(34, 8), Vector2(34, 20)]:
				st.add_dropped("keg_sixth_full", pos, "up", false, "Blood Moon Red Ale")
				view.available["Blood Moon Red Ale"]["keg_sixth_full"] -= 1
			for pos in [Vector2(10, 30), Vector2(10, 30), Vector2(38, 34), Vector2(38, 34)]:   # 2 on the keg, 2 on the deck
				st.add_dropped("bottle_case_full", pos, "up", false, "Blood Moon Red Ale")
				view.available["Blood Moon Red Ale"]["bottle_case_full"] -= 1
			view._render()
			_check(st.all_valid(), "the packed pallet is valid")
			_step = 11
			_wait = 10
		11:
			_shot("drv_7_packer_full")
			var ov = _find_script(_door, "pallet_pack_overlay.gd")
			ov._view._confirm_truck()
			_step = 12
			_wait = 10
		12:
			_check(dr.van_pallets.size() == 1 and (dr.van_pallets[0].get("items", []) as Array).size() == 11, "the car's pallet is remembered (11 pieces)")
			_shot("drv_8_car_menu_packed")
			_door._close()
			change_scene_to_file("res://scenes/heights_campus.tscn")
			_step = 13
			_wait = 150
		13:
			var rd = current_scene.get_node_or_null("DeliveryRoute")
			_check(rd != null and rd.pallets.size() == 1 and rd.pallets[0].unit_count() == 11, "the drive starts with the packed pallet (no packer)")
			_check(rd != null and rd._overlay == null, "no packing screen popped up on arrival")
			_shot("drv_9_drive")
			print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
			return true
	return false
