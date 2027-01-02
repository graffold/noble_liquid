# car_select_test.gd — headless: pick a delivery car, then pack with that car around the pallet.
# The car door's "Load the pallet" opens the picker first; the pick is remembered; Back changes
# nothing; the packer parks the picked car (see-through) so the load sits where the drive draws it.
# Run: godot --headless --path <project> --script scripts/tests/car_select_test.gd
extends SceneTree

var _fails := 0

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

func _child(parent: Node, file: String) -> Node:
	for c in parent.get_children():
		if not c.is_queued_for_deletion() and c.get_script() and str(c.get_script().resource_path).ends_with(file):
			return c
	return null

func _run() -> void:
	await process_frame
	var vdb = load("res://scripts/data/delivery_vehicle_database.gd")
	var display = load("res://scripts/logistics/car_display.gd")
	var dr = root.get_node("DeliveryRoutes")
	var ms = root.get_node("MenuStack")
	dr.van_vehicle = 0
	dr.owned_cars = vdb.all_types().map(func(v): return v.display_name)
	dr.van_pallets = []
	dr.van_loose = { "Haze Craze": { "keg_half_full": 14 } }
	var door = load("res://scripts/logistics/car_door.gd").new()
	root.add_child(door)

	print("— the picker —")
	door._pick_and_load(true)
	await process_frame
	var cs = _child(door, "car_select_screen.gd")
	_check(cs != null and cs.index == 0, "the picker opens on the car you used last")
	_check(vdb.all_types().all(func(v): return v.blurb != ""), "every car has a description")
	var yaw: float = cs._table.rotation.y
	await process_frame
	await process_frame
	_check(cs._table.rotation.y > yaw, "the car turns")
	await _press("ui_right")
	_check(cs.index == 1, "right = next car (%d)" % cs.index)
	await _press("ui_left")
	await _press("ui_left")
	_check(cs.index == vdb.all_types().size() - 1, "left from the first car wraps to the last (%d)" % cs.index)
	await _press("ui_cancel")
	_check(dr.van_vehicle == 0 and _child(door, "car_select_screen.gd") == null, "B keeps the old car and goes one step back")
	_check(ms._depth == 1 and paused, "the picker closed, the step before it is open and the game stays paused")
	_clear(door)

	print("— pick, then pack —")
	door._pick_and_load(true)
	await process_frame
	cs = _child(door, "car_select_screen.gd")
	_check(cs._take.text == "Next: load this car", "the button says loading comes next")
	cs._show_car(2)                               # the Sky-Wagon: two pallets
	await _press("ui_accept")
	_check(dr.van_vehicle == 2, "A takes the car on show")
	var ov = _child(door, "pallet_pack_overlay.gd")
	_check(ov != null and ov._view.vehicle_name == "Sky-Wagon", "the packer opens for that car")
	_check(paused and ms._depth == 1, "the game stays paused into the packer")
	var view = ov._view
	view.close_tutorial()

	print("— the car around the pallet —")
	var car = view._car
	_check(car != null, "the car is parked in the packer")
	var solid := 0
	for m in car.find_children("*", "MeshInstance3D", true, false):
		if not m.visible:
			continue                     # its lights are off in here
		for s in (m.mesh.get_surface_count() if m.mesh else 0):
			if m.get_active_material(s).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
				solid += 1
	_check(solid == 0, "every part of it is see-through (%d solid)" % solid)
	view._cur_brand = "Haze Craze"
	view._cur_cargo = "keg_half_full"
	var keg = view._place(Vector2(10, 10))
	await process_frame
	_check(_same_spot(view, car, keg, 0), "first pallet: kegs sit where the drive draws them")
	view._confirm_new()
	_check(view._pallets.is_empty() and view._note.contains("Fill pallet 1 first"), "no second pallet while kegs still fit on the first")
	_check(view._hint_node != null, "the open spot glows")
	_fill(view)
	_check(view._hint_node == null, "the glow goes once the pallet changes")
	print("       full at %d kegs, %d left" % [view.stack.items.size(), view._avail("Haze Craze", "keg_half_full")])
	_check(view.stack.all_valid() and view.stack.items.size() >= 5, "filled with pieces that really fit")
	view._confirm_new()
	_check(view._pallets.size() == 1, "a full pallet lets you start the second")
	keg = view._place(Vector2(12, 28))
	await process_frame
	_check(car._cargo_holders.size() == 1, "the finished pallet rides on the car while you pack the second")
	_check(_same_spot(view, car, keg, 1), "second pallet: kegs sit where the drive draws them")
	ov._on_cancel()
	await process_frame
	cs = _child(door, "car_select_screen.gd")
	_check(cs != null and cs.index == 2 and paused, "Back from loading = the picker again, on the same car")
	_clear(door)
	await process_frame

	print("— orders decide what still has to fit —")
	var pv = load("res://scripts/ui/pallet_stack_view.gd").new()
	pv.only_available_brands = true
	pv.available = { "Haze Craze": { "keg_half_full": 14, "can_case_full": 20 } }
	pv.order_tickets = [{ "no": 1, "name": "Pub", "beer": "Haze Craze", "need": { "keg_half_full": 12 } }]
	root.add_child(pv)
	_fill(pv)
	_check(pv._still_to_load() == [["Haze Craze", "keg_half_full"]], "only kegs are still owed")
	_check(pv.stack.find_spot("can_case_full") != null, "cans would still fit on top…")
	pv._confirm_new()
	_check(pv._pallets.size() == 1, "…but nobody ordered cans, so the second pallet opens")
	pv.queue_free()

	print("— a smaller car —")
	var one := PalletStack.new()
	one.add_dropped("keg_half_full", Vector2(12, 12), "up", false, "Haze Craze")
	dr.van_pallets = [one.to_dict(), one.to_dict()]
	dr.van_loose = {}
	dr.set_van_vehicle(0)
	_check(dr.van_pallets.size() == 1, "a one-pallet car keeps one pallet")
	_check(int(dr.van_loose.get("Haze Craze", {}).get("keg_half_full", 0)) == 1, "the other pallet's keg is loose, not lost")

	print("— paint —")
	door.queue_free()                             # its menu is still up and would take the button presses
	await process_frame
	dr.car_paint = {}
	cs = load("res://scripts/ui/car_select_screen.gd").new()
	root.add_child(cs)
	cs.open(0)
	for i in vdb.all_types().size():
		cs._show_car(i)
		var v = vdb.at(i)
		_check(v.paint_slots.size() >= 2 and v.paint_slots.all(func(s): return cs._cars[i]._paint_parts.has(s[0])),
			"%s: every paint slot is on the model (%s)" % [v.display_name, ", ".join(v.paint_slots.map(func(s): return s[1]))])
	cs._show_car(0)                               # the Velvet Bubble: two-tone, chrome wheels
	var bubble = cs._cars[0]
	var chrome = _paint_of(bubble, "wheel")
	cs._paint_btn.grab_focus()
	await _press("ui_accept")
	_check(cs._paint_card != null and not cs._card.visible, "Paint opens the colours")
	await _press("ui_right")
	_check(cs.index == 0, "left / right no longer flips cars")
	var sw = root.gui_get_focus_owner()
	await _press("ui_accept")
	_check(sw.is_open(), "A on a part opens the colour dialog")
	sw._dialog.changed.emit(Color("#ff8800"))
	_check(_paint_of(bubble, "body").albedo_color.is_equal_approx(Color("#ff8800")), "the car changes while you choose")
	await _press("ui_cancel")
	_check(dr.car_paint.is_empty() and cs._paint_card != null, "B in the dialog puts the old colour back")
	cs._paint("body", Color("#ff8800"))
	cs._paint("body2", Color("#224466"))
	cs._paint("wheel", Color("#33cc55"))
	_check(_paint_of(bubble, "body2").albedo_color.is_equal_approx(Color("#224466")), "a two-tone car takes both colours")
	_check(_paint_of(bubble, "wheel").metallic < 0.9, "painted chrome shows its colour")
	for i in 3:
		await _press("ui_down")                   # past roof, wheels and wheel centres…
	await _press("ui_down")                       # …to the body finish
	var fb = root.gui_get_focus_owner()
	_check(fb.has_meta("key") and fb.get_meta("key") == "finish", "down reaches the finish")
	await _press("ui_right")
	_check(_paint_of(bubble, "body").roughness > 0.9 and _paint_of(bubble, "body2").roughness > 0.9, "right: matte, on both body colours")
	_check(_paint_of(bubble, "body").albedo_color.is_equal_approx(Color("#ff8800")), "the colour stays")
	_check(_paint_of(bubble, "wheel").roughness < 0.9, "the wheels have their own finish")
	await _press("ui_left")
	await _press("ui_left")
	_check(root.gui_get_focus_owner() == fb and fb.get_meta("id") == "toon", "left goes back round")
	await _press("ui_accept")
	_check(not dr.car_paint["Velvet Bubble"].has("finish"), "A steps on to the factory finish")
	cs._remember("finish", "chrome")
	await _press("ui_cancel")
	_check(cs._paint_card == null and cs._card.visible, "B goes back to the stats")
	var save: Dictionary = JSON.parse_string(JSON.stringify(dr.get_save_data()))
	dr.car_paint = {}
	dr.load_save_data(save)
	var again = display.make(root, "Velvet Bubble")
	_check(_paint_of(again, "wheel").albedo_color.is_equal_approx(Color("#33cc55")), "after save and load the car still wears its paint")
	_check(_paint_of(again, "body").next_pass != null, "…and its finish (chrome shines)")
	var other = display.make(root, "Sky-Wagon")
	_check(_paint_of(other, "body") == other._paint_parts["body"][0]["factory"], "other cars keep theirs")
	for slot in ["body", "body2", "wheel"]:
		cs._paint(slot, bubble.factory_color(slot))
	cs._remember("finish", "")
	_check(dr.car_paint.is_empty() and _paint_of(bubble, "wheel") == chrome, "factory look brings the chrome back")

	print("— lights —")
	for i in vdb.all_types().size():
		cs._show_car(i)
		var li = cs._cars[i]._lights
		_check(li._lamps.size() > 0 and li._halos.size() >= 1 and li._halos.size() <= 10 and not li._ground.visible,
			"%s: has headlights to colour (%d halos), and no glow from the factory" % [vdb.at(i).display_name, li._halos.size()])
		var sides: Vector2 = li._ground_mat.get_shader_parameter("lamps")
		var both: bool = sides.x < -0.2 and sides.y > 0.2
		var one_lamp: bool = vdb.at(i).display_name == "Tsunami Turbo"      # its turbo sits in the other one's place
		_check(both != one_lamp and li._halos.all(func(h): return h.position.z < 0.0),
			"…on %s, all at the front" % ("one side" if one_lamp else "both sides"))
	cs._show_car(0)
	var lights = bubble._lights
	var lamp: Dictionary = lights._lamps[0]
	cs._lights_btn.grab_focus()
	await _press("ui_accept")
	_check(cs._paint_card != null and not cs._card.visible, "Lights opens the light colours")
	await _press("ui_right")
	await _press("ui_right")
	await _press("ui_accept")
	_check(dr.car_paint["Velvet Bubble"] == { "headlight": "#ff2020" }, "right, right, A: red headlights")
	_check(lamp["mesh"].get_surface_override_material(lamp["surface"]) != lamp["factory"] and lights._halos[0].visible, "the lamps change")
	cs._remember("underglow", "#9a30ff")
	_check(lights._ground.visible and lights._ground_mat.get_shader_parameter("glow").a == 1.0, "purple underglow lights the road")
	lights.follow_ground(0.8, Basis.IDENTITY)
	_check(is_equal_approx(lights._ground_mat.get_shader_parameter("strength"), 0.5) and is_equal_approx(lights.position.y, -0.8),
		"halfway up a jump the glow stays on the road and dims")
	lights.follow_ground(INF, Basis.IDENTITY)
	_check(lights._ground_mat.get_shader_parameter("strength") == 0.0, "nothing underneath: no glow")
	lights.follow_ground(0.0, Basis.IDENTITY)
	var lit = display.make(root, "Velvet Bubble")
	_check(lit._lights._ground.visible and lit._lights._halos[0].visible, "the car you drive wears the same lights")
	display.make_see_through(lit, 0.3)
	_check(not lit._lights._ground.visible and not lit._lights._halos[0].visible, "a see-through car (pallet packer) has no glow")
	lit.queue_free()
	cs._remember("headlight", "")
	cs._remember("underglow", "")
	_check(dr.car_paint.is_empty() and not lights._ground.visible
		and lamp["mesh"].get_surface_override_material(lamp["surface"]) == lamp["factory"], "none: back to the factory lamps")
	var mix = cs._paint_card.find_children("*", "ColorSwatchButton", true, false)[1]
	mix.grab_focus()
	await _press("ui_accept")
	mix._dialog.changed.emit(Color("#123456"))
	_check(dr.car_paint["Velvet Bubble"]["underglow"] == "#123456", "Mix changes the car while you choose")
	await _press("ui_cancel")
	_check(dr.car_paint.is_empty() and cs._paint_card != null, "B in the mixer: still no underglow")
	await _press("ui_cancel")
	_check(cs._paint_card == null and root.gui_get_focus_owner() == cs._lights_btn, "B goes back to the stats, on Lights")

	print("— windows —")
	for i in cs._cars:
		var glass = cs._cars[i]._windows
		_check(not glass._panes.is_empty() and glass._panes.all(func(p): return p["factory"].transparency == BaseMaterial3D.TRANSPARENCY_ALPHA),
			"%s: has see-through glass to tint (%d panes)" % [vdb.at(i).display_name, glass._panes.size()])
	var pane: Dictionary = bubble._windows._panes[0]
	var worn := func(): return pane["mesh"].get_surface_override_material(pane["surface"])
	cs._windows_btn.grab_focus()
	await _press("ui_accept")
	_check(cs._paint_card != null and root.gui_get_focus_owner().text == "Stock", "Windows opens the tint card")
	var see: Array = []
	for id in ["", "light", "medium", "dark", "limo"]:
		cs._remember("window_shade", id)
		see.append(worn.call().albedo_color.a)
	_check(see[0] < see[1] and see[1] < see[2] and see[2] < see[3] and see[3] < see[4], "each shade is darker than the last (%s)" % str(see))
	cs._remember("window_shade", "")
	_check(dr.car_paint.is_empty() and worn.call() == pane["factory"], "stock is the factory glass")
	var chips: Array = cs._paint_card.find_children("*", "Button", true, false)
	chips.filter(func(b): return b.tooltip_text == "Blue")[0].pressed.emit()
	_check(dr.car_paint["Velvet Bubble"] == { "window_tint": "#2050ff", "window_shade": "medium" }, "a colour on stock glass gets a medium shade")
	_check(worn.call().albedo_color.b > worn.call().albedo_color.r * 2.0, "…and the glass turns blue")
	chips.filter(func(b): return b.text == "Mirror")[0].pressed.emit()
	_check(worn.call().next_pass is ShaderMaterial, "mirror glass reflects")
	bubble.apply_paint({ "window_shine": "mirror", "headlight": "#ff2020" })
	_check(worn.call().next_pass.next_pass == bubble._lights._own_mat, "…and still picks up the headlights")
	var tinted = display.make(root, "Velvet Bubble")
	_check(tinted._windows._panes[0]["mesh"].get_surface_override_material(tinted._windows._panes[0]["surface"]).next_pass is ShaderMaterial,
		"the car you drive wears the same windows")
	tinted.queue_free()
	for key in ["window_tint", "window_shade", "window_shine"]:
		cs._remember(key, "")
	var mixer = cs._paint_card.find_children("*", "ColorSwatchButton", true, false)[0]
	mixer.grab_focus()
	await _press("ui_accept")
	mixer._dialog.changed.emit(Color("#123456"))
	_check(dr.car_paint["Velvet Bubble"]["window_shade"] == "medium", "mixing a colour tints the glass while you choose")
	await _press("ui_cancel")
	_check(dr.car_paint.is_empty() and worn.call() == pane["factory"], "cancel the mix: stock glass again")
	await _press("ui_cancel")
	_check(cs._paint_card == null and root.gui_get_focus_owner() == cs._windows_btn, "B goes back to the stats, on Windows")

	print("— upgrades —")
	var em: Node = root.get_node("EconomyManager")
	var stock: Dictionary = cs._fleet[0].duplicate()
	var bar_before: float = cs._bars["speed"]["bar"].value
	dr.car_upgrades = {}
	em.money = 1800.0
	cs._upgrades_btn.grab_focus()
	await _press("ui_accept")
	_check(cs._paint_card != null and root.gui_get_focus_owner().text == "Buy Street for $500", "Upgrades opens on the first motor level")
	await _press("ui_accept")
	await _press("ui_accept")
	_check(dr.upgrade_level("Velvet Bubble", "motor") == 1 and em.money == 1300.0, "a double press buys one level: $500, once")
	cs._bought_at = -1000
	await _press("ui_accept")
	_check(dr.upgrade_level("Velvet Bubble", "motor") == 2 and em.money == 100.0, "the next one costs $1,200")
	var buy = root.gui_get_focus_owner()
	_check(buy.disabled and buy.text.contains("$2,400 short"), "not enough left: it says how much you're short")
	cs._bought_at = -1000
	await _press("ui_accept")
	_check(dr.upgrade_level("Velvet Bubble", "motor") == 2 and em.money == 100.0, "…and doesn't sell it")
	_check(cs._fleet[0]["speed"] > stock["speed"] and cs._fleet[0]["quick"] < stock["quick"] and cs._bars["speed"]["bar"].value > bar_before,
		"faster, quicker, and the bars show it")
	em.money = 100000.0
	for i in 3:
		_check(dr.buy_upgrade("Velvet Bubble", "handling"), "handling level %d" % (i + 1))
	_check(not dr.buy_upgrade("Velvet Bubble", "handling") and em.money == 95800.0, "three levels ($4,200), then no more")
	await _press("ui_cancel")
	var up: Dictionary = JSON.parse_string(JSON.stringify(dr.get_save_data()))
	dr.car_upgrades = {}
	dr.load_save_data(up)
	var tuned = display.make(root, "Velvet Bubble")
	var plain = display.make(root, "Sky-Wagon")
	_check(tuned.vehicle.power_level == 2 and tuned.vehicle.steer_level == 3 and tuned.vehicle.brake_level == 3,
		"after save and load the car you drive has its upgrades")
	_check(plain.vehicle.power_level == 0 and plain.vehicle.steer_level == 0, "other cars stay stock")
	for v in vdb.all_types():
		var a: Dictionary = cs.stats_for(v)
		var b: Dictionary = cs.stats_for(v, cs.FULL_UPGRADES)
		_check(b["speed"] > a["speed"] and b["quick"] < a["quick"] and b["grip"] > a["grip"] and b["stop_ft"] < a["stop_ft"] and b["steady"] > a["steady"],
			"%s: every upgrade does something (%.0f → %.0f mph, %.1f → %.1f s)" % [v.display_name, a["speed"], b["speed"], a["quick"], b["quick"]])
	dr.car_upgrades = {}

	print("— reflections —")
	var street := Node3D.new()                    # one shiny window and one brick wall
	root.add_child(street)
	var walls := {}
	for nm in ["hb_glass", "hb_brick"]:
		var wall := MeshInstance3D.new()
		wall.mesh = BoxMesh.new()
		var wm := StandardMaterial3D.new()
		wm.resource_name = nm
		wall.material_override = wm
		street.add_child(wall)
		walls[nm] = wm
	dr.car_paint = { "Velvet Bubble": { "headlight": "#ff40b0" } }
	var first := DeliveryVan3D.new()
	first.vehicle = DeliveryVehicle.new("Velvet Bubble")
	street.add_child(first)
	var glow = first._lights._town_mat
	_check(walls["hb_glass"].next_pass == glow and walls["hb_brick"].next_pass == null, "windows reflect the headlights, brick doesn't")
	_check(glow.get_shader_parameter("tint").is_equal_approx(Color("#ff40b0")) and glow.get_shader_parameter("lit") == Vector2(1, 1), "in the colour you picked, from both lamps")
	_check(first._lights._shining.any(func(s): return s[1] == first._lights._own_mat), "the car's own chrome does too")
	var shown = display.make(street, "SLIV")
	shown.apply_paint({ "headlight": "#28f040" })
	_check(glow.get_shader_parameter("tint").is_equal_approx(Color("#ff40b0")), "a car in a menu doesn't light up the street")
	var second := DeliveryVan3D.new()             # swapping cars: the new one arrives before the old one is gone
	second.vehicle = DeliveryVehicle.new("Velvet Bubble")
	street.add_child(second)
	first.free()
	_check(walls["hb_glass"].next_pass == glow, "swap cars: the windows follow the new one")
	second.apply_paint({ "headlight": "#2050ff", "finish": "chrome" })
	second.apply_paint({})
	_check(walls["hb_glass"].next_pass == null and second._lights._shining.is_empty(), "stock headlights: no reflections")
	second.apply_paint({ "headlight": "#2050ff" })
	street.remove_child(second)
	_check(walls["hb_glass"].next_pass == null, "drive away and the windows are clean again")
	second.free()
	street.queue_free()
	dr.car_paint = {}
	tuned.queue_free()
	plain.queue_free()
	cs._close()
	again.queue_free()
	other.queue_free()

	print("— any car name —")
	_check(display.make(root, "Test Car") == null, "no such car: the packer just shows the pallet")
	paused = false
	print("=== car select: %d fail(s)" % _fails)
	quit(1 if _fails > 0 else 0)

## Close whatever step the car door is on (delivery_path_test walks between them).
func _clear(door: Node) -> void:
	for c in door.get_children():
		c.queue_free()
	door._layer = null

## The material a painted part wears right now.
func _paint_of(car, slot: String) -> Material:
	var part: Dictionary = car._paint_parts[slot][0]
	return part["mesh"].get_surface_override_material(part["surface"])

## Keep adding whatever still fits, where it fits, until nothing does.
func _fill(view) -> void:
	var it = view._next_that_fits()
	while it != null:
		view.stack.items.append(it)
		view._dec_avail(it.brand_id, it.cargo_var)
		it = view._next_that_fits()
	view._render()

## A keg on the packer's deck vs. the same keg drawn on the car by render_cargo (the drive).
func _same_spot(view, car, item, slot: int) -> bool:
	var ps := PalletStack.new()
	ps.items.append(item)
	car.render_cargo(ps, {}, slot)
	var pivot: Node3D = car._cargo_holders.back().get_child(0)
	var there: Vector3 = pivot.global_position
	car._cargo_holders.pop_back().free()
	var here := Vector3(item.pos.x * 0.0254 - view._wm * 0.5, item.z * 0.0254, item.pos.y * 0.0254 - view._dm * 0.5)
	return here.distance_to(there) < 0.03
