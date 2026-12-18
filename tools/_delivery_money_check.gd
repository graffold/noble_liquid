# Deliveries pay you and the beer leaves inventory (needs a window, uses the "Test: driving" save; doesn't write it):
#   Godot --path . -s res://tools/_delivery_money_check.gd -- out=<dir>
# Brewery: note money, real stock, the truck → drive: deliver Main St Market (3 can cases) + The Foundry (1 half keg)
# → check the bank, today's delivery money, the truck and the car's pallet went down → back in the brewery:
# Packaged Beer tab + the end-of-day report shows the shop deliveries in Net profit.
extends SceneTree

var OUT := "user://"
var _f := 0
var _step := 0
var _wait := 0
var _fails := 0
var _m0 := 0.0
var _truck0 := {}
var _stock0 := {}
var _paid := 0.0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok:
		_fails += 1

func _shot(n: String) -> void:
	root.get_texture().get_image().save_png(OUT + n + ".png")
	print("[shot] ", n)

func _find_script(node: Node, suffix: String) -> Node:
	if node.get_script() and String(node.get_script().resource_path).ends_with(suffix):
		return node
	for c in node.get_children():
		var r := _find_script(c, suffix)
		if r:
			return r
	return null

func _deliver_at(name: String) -> void:
	var rd = current_scene.get_node("DeliveryRoute")
	current_scene._spawn_van(rd._curbs[name], 0.0)

func _process(_dt: float) -> bool:
	_f += 1
	if _wait > 0:
		_wait -= 1
		return false
	var dr = root.get_node("DeliveryRoutes")
	var em = root.get_node("EconomyManager")
	var va = root.get_node("VenueAccounts")
	match _step:
		0:
			var ss = root.get_node("SaveSystem")
			ss.active_slot = 1
			ss.load_game()
			root.get_node("GameManager").is_new_game = false
			change_scene_to_file("res://scenes/main.tscn")
			_step = 1
			_wait = 120
		1:
			_m0 = float(em.money)
			_truck0 = dr.truck.duplicate(true)
			_stock0 = va.stock_detail()
			print("  start: money $%.0f · brewery %s · truck %s" % [_m0, str(_stock0), dr.truck_summary()])
			var menu = load("res://scenes/computer_menu.tscn").instantiate()
			current_scene.add_child(menu)
			set_meta("menu", menu)
			_step = 2
			_wait = 4
		2:
			var menu = get_meta("menu")
			for c in menu.tabs.get_children():
				if str(c.name).findn("Inventory") >= 0:
					menu.tabs.current_tab = c.get_index()
					var ip = _find_script(c, "inventory_panel.gd")
					if ip:
						ip.tabs.current_tab = ip.tabs.get_node("Packaged Beer").get_index()
						ip._refresh_packaged()
					break
			_step = 3
			_wait = 8
		3:
			_shot("money_1_inventory_before")
			get_meta("menu")._on_close_pressed()      # closes it the way the Close button does (pops the pause)
			# a packed pallet (as if loaded at the car)
			var st := PalletStack.new()
			for pos in [Vector2(10, 10), Vector2(10, 30)]:
				st.add_dropped("keg_half_full", pos, "up", false, "Moonbeam Pale Ale")
			for k in 3:
				st.add_dropped("can_case_full", Vector2(10, 10), "up", false, "Moonbeam Pale Ale")
			for pos in [Vector2(34, 8), Vector2(34, 20)]:
				st.add_dropped("keg_sixth_full", pos, "up", false, "Blood Moon Red Ale")
			for pos in [Vector2(10, 30), Vector2(10, 30), Vector2(38, 34), Vector2(38, 34)]:
				st.add_dropped("bottle_case_full", pos, "up", false, "Blood Moon Red Ale")
			dr.van_pallets = [st.to_dict()]
			dr.van_loose = {}
			change_scene_to_file("res://scenes/heights_campus.tscn")
			_step = 4
			_wait = 150
		4:
			_deliver_at("Main St Market")
			_step = 5
			_wait = 20
		5:
			var rd = current_scene.get_node("DeliveryRoute")
			print("  DEBUG flash=", rd._flash, " pallets=", rd.pallets.size(), " pieces=", (rd.pallets[0].unit_count() if not rd.pallets.is_empty() else -1), " van=", current_scene._van.position, " curb=", rd._curbs.get("Main St Market"), " speed=", Vector3(current_scene._van.velocity.x,0,current_scene._van.velocity.z).length(), " overlay=", rd._overlay, " paused=", paused, " markers=", rd._markers.keys())
			if rd._choice != null:
				rd._close_choice()
			_deliver_at("The Foundry")
			_step = 6
			_wait = 20
		6:
			var rd = current_scene.get_node("DeliveryRoute")
			if rd._choice != null:
				rd._close_choice()
			for s in dr.todays_stops():
				if s["status"] == "delivered":
					_paid += float(s.get("paid", 0.0))
			_check(_paid > 0.0, "two stops delivered and paid ($%.0f)" % _paid)
			_check(absf(float(em.money) - (_m0 + _paid)) < 0.01, "the bank went up by exactly that ($%.0f → $%.0f)" % [_m0, float(em.money)])
			_check(absf(float(em._daily_wholesale) - _paid) < 0.01, "today's delivery money is tracked for the report ($%.0f)" % float(em._daily_wholesale))
			var pale0: Dictionary = _truck0.get("Moonbeam Pale Ale", {})
			var pale1: Dictionary = dr.truck.get("Moonbeam Pale Ale", {})
			_check(int(pale1.get("cases", 0)) == int(pale0.get("cases", 0)) - 3, "3 can cases left the truck (%d → %d)" % [int(pale0.get("cases", 0)), int(pale1.get("cases", 0))])
			_check(absf(float(pale1.get("bbl", 0.0)) - (float(pale0.get("bbl", 0.0)) - 0.5)) < 0.01, "a half keg left the truck (%.1f → %.1f bbl)" % [float(pale0.get("bbl", 0.0)), float(pale1.get("bbl", 0.0))])
			var n := 0
			for p in rd.pallets:
				n += p.unit_count()
			_check(n == 7, "4 pieces came off the car's pallet (11 → %d)" % n)
			change_scene_to_file("res://scenes/main.tscn")
			_step = 7
			_wait = 120
		7:
			var s1: Dictionary = va.stock_detail()
			_check(str(s1) == str(_stock0), "brewery stock unchanged by the drive — that beer already left when the truck was loaded")
			var menu = load("res://scenes/computer_menu.tscn").instantiate()
			current_scene.add_child(menu)
			set_meta("menu", menu)
			_step = 8
			_wait = 4
		8:
			var menu = get_meta("menu")
			for c in menu.tabs.get_children():
				if str(c.name).findn("Inventory") >= 0:
					menu.tabs.current_tab = c.get_index()
					var ip = _find_script(c, "inventory_panel.gd")
					if ip:
						ip.tabs.current_tab = ip.tabs.get_node("Packaged Beer").get_index()
						ip._refresh_packaged()
					break
			_step = 9
			_wait = 8
		9:
			_shot("money_2_inventory_after")
			get_meta("menu")._on_close_pressed()      # closes it the way the Close button does (pops the pause)
			var hud = _find_script(root, "end_day_hud.gd")
			_check(hud != null, "found the end-of-day HUD")
			if hud:
				hud._show_day_report()
			_step = 10
			_wait = 30
		10:
			var scr = _find_script(root, "day_report_screen.gd")
			_check(scr != null, "the day report opened")
			_shot("money_3_day_report")
			print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
			return true
	return false
