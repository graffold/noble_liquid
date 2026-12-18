# tools/_nh_floor_packer_check.gd — user 12-14: at the PARKING-LOT car (outside.tscn, where the
# cold room's kegs/cases aren't live nodes) the Heights 2.0 packer must offer the cold room's beer,
# list today's tickets (🔁 swap a ticket's beer), run the how-to guide (with the uneven-keg demo),
# and only pull the packed pieces out of stock when the pallet is strapped down — and the brewery
# must show that stock gone when you walk back in.
# Windowed:  godot --path . --resolution 1280x720 res://tools/_nh_floor_packer_check.tscn -- <out_dir>
extends Node

var _fails := 0
var _out := "user://"

func _ok(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _shot(name: String) -> void:
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("   saved ", name)

func _total(fp: Dictionary) -> Dictionary:
	var t := {}
	for beer in fp:
		for cv in fp[beer]:
			t["%s|%s" % [beer, cv]] = int(fp[beer][cv])
	return t

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	var tree := get_tree()
	get_node("/root/GameManager").is_new_game = true
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(160):
		await tree.process_frame
	for c in tree.current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			get_node("/root/MenuStack").pop()
	var va = get_node("/root/VenueAccounts")
	var dr = get_node("/root/DeliveryRoutes")
	var in_brewery: Dictionary = va.floor_pieces()
	print("cold room (brewery): ", in_brewery)
	_ok(in_brewery.size() >= 2, "the brewery has the two starter beers")

	# ── walk outside (the snapshot is what PlayerMover takes before every scene change)
	get_node("/root/SaveSystem").snapshot_scene_data()
	tree.change_scene_to_file("res://scenes/outside.tscn")
	for i in range(120):
		await tree.process_frame
	_ok(tree.current_scene.scene_file_path.ends_with("outside.tscn"), "now outside")
	_ok(tree.get_nodes_in_group("beer_kegs").is_empty(), "no live kegs outside (the old bug's cause)")
	var outside: Dictionary = va.floor_pieces()
	print("cold room (from outside): ", outside)
	_ok(_total(outside) == _total(in_brewery), "outside reads the same cold room")

	var today: Array = dr.todays_book_stops(true)
	print("today: ", today.map(func(s): return "%s [%s %s, %d cases %.2f bbl]" % [s["name"], s["pkg"], s["beer"], s["cases"], s["bbl"]]))
	_ok(today.size() >= 1, "today's Heights 2.0 stops exist (%d)" % today.size())

	var door = load("res://scripts/logistics/car_door.gd").new()
	tree.current_scene.add_child(door)
	door._open_menu()
	await tree.process_frame
	var texts: Array = door._layer.find_children("*", "Button", true, false).map(func(b): return (b as Button).text)
	print("menu: ", texts)
	_ok(texts.any(func(t): return t.begins_with("②")), "menu: numbered '② Load the pallet' step")
	await _shot("floor_car_menu.png")

	# ── the packer
	door._open_packer(true)
	await tree.process_frame
	await tree.process_frame
	var ovs: Array = door.find_children("*", "PalletPackOverlay", false, false)
	_ok(ovs.size() == 1, "packer opened")
	var ov = ovs[0]
	var view: PalletStackView = ov._view
	_ok(view._brand_list.size() >= 2, "beer picker shows the cold room's beers (%d)" % view._brand_list.size())
	_ok(view._brand_btns.size() >= 2, "beer buttons built")
	_ok(view.order_tickets.size() == today.size(), "order list has every ticket (%d)" % view.order_tickets.size())
	_ok(view._ticket_rows.size() == today.size() and view._ticket_rows[0]["btn"] != null, "each ticket row has a 🔁 Beer button")
	_ok(_total(va.floor_pieces()) == _total(in_brewery), "opening the packer takes nothing out of stock")
	for i in 4:
		await tree.process_frame
	_ok(view.tutorial_open(), "the how-to guide opens on its own the first time")
	await _shot("floor_tut_1_orders.png")
	view._tut_go(1)
	await _shot("floor_tut_2_beer.png")
	view._tut_go(2)
	await _shot("floor_tut_3_package.png")
	view._tut_go(3)
	await tree.process_frame
	_ok(view._warn.visible, "uneven demo: the ⚠ UNEVENLY PACKED warning shows")
	print("   warn: ", view._warn.text.replace("\n", " / "))
	await _shot("floor_tut_4_uneven.png")
	view._tut_go(4)
	await tree.process_frame
	_ok(not view._warn.visible, "balanced demo: warning gone")
	await _shot("floor_tut_5_balanced.png")
	view._tut_go(5)
	await _shot("floor_tut_6_order.png")
	view._tut_go(6)
	await _shot("floor_tut_7_strap.png")
	view._tut_go(7)
	await tree.process_frame
	_ok(not view.tutorial_open(), "the guide closes after the last step")
	_ok(view.stack.items.is_empty(), "the demo kegs are gone from the real pallet")
	_ok(dr.pack_tutorial_seen, "guide marked as seen")

	# ── 🔁 swap the first ticket's beer, then swap it back if needed
	var t0: Dictionary = view.order_tickets[0]
	var old_beer: String = str(t0["beer"])
	view._swap_ticket_beer(0)
	var new_beer: String = str(view.order_tickets[0]["beer"])
	print("   swap: %s → %s  (%s)" % [old_beer, new_beer, view._note])
	var stop0: Dictionary = t0["stop"]
	if new_beer != old_beer:
		_ok(str(stop0["beer"]) == new_beer, "the stop's beer changed too")
		_ok(stop0["invoice_lines"].all(func(l): return str(l["desc"]).contains(new_beer)), "its invoice lines name the new beer")
	else:
		_ok(view._note.begins_with("No other beer"), "no other beer in that package — says so")

	# ── pack every ticket by hand (beer + package from the list), the way a player would
	var packed := {}
	for t in view.order_tickets:
		for cv in t["need"]:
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
				if placed:
					var k := "%s|%s" % [t["beer"], cv]
					packed[k] = int(packed.get(k, 0)) + 1
	view._render()
	print("   packed: ", packed)
	_ok(view.stack.all_valid() and not packed.is_empty(), "packed a valid pallet (%d pieces)" % view.stack.items.size())
	await _shot("floor_packed.png")
	print("   orders: ", view._orders_lbl.text)
	view._confirm_truck()
	for i in 3:
		await tree.process_frame
	_ok(dr.van_pallets.size() == 1, "the pallet rides on the van")
	_ok(dr.todays_book_stops(true).all(func(s): return s["status"] in ["loaded", "delivered"]), "every ticket is loaded")
	var after: Dictionary = _total(va.floor_pieces())
	var expect := _total(in_brewery)
	for k in packed:
		expect[k] = int(expect.get(k, 0)) - int(packed[k])
	for k in expect.keys():
		if int(expect[k]) == 0:
			expect.erase(k)
	print("   cold room after strap-down: ", after)
	_ok(after == expect, "exactly the packed pieces left the cold room")
	var ro: Array = door.find_children("*", "RouteOrderOverlay", false, false)
	if not ro.is_empty():
		ro[0].skipped.emit()
		ro[0].queue_free()
	if door._layer:
		door._close()

	# ── back into the brewery: the live cold room matches
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(220):
		await tree.process_frame
	var back: Dictionary = _total(va.floor_pieces())
	print("   cold room back in the brewery: ", back)
	_ok(back == expect, "the brewery's real kegs / cases show the load gone")

	print("\n=== %s — %d fail(s) ===" % ["PASS" if _fails == 0 else "FAIL", _fails])
	tree.quit(1 if _fails > 0 else 0)
