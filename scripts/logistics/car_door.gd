# car_door.gd — the parking-lot delivery van: walk into it to do today's deliveries, or drive somewhere else.
#
# Deliveries are one path, each screen leading to the next (Back = one step back):
#   1 orders (TicketViewer) → 2 route (RouteOrderOverlay) → 3 car (CarSelectScreen)
#   → 4 load (PalletPackOverlay) → 5 drive (this menu's big button, once the car is loaded)
# Opens a small destination menu (controller/keyboard navigable) instead of jumping straight to one scene.
# Cancel closes it; the menu won't reopen until you step away from the van and walk back in.
extends Area2D

const NH_SCENE := "res://scenes/heights2.tscn"             # The Heights 2.0: a daily delivery route
const MAPLE_SCENE := "res://scenes/maple_meadows.tscn"     # Maple Meadows: another one, on dirt roads
const HEIGHTS_SCENE := "res://scenes/heights_campus.tscn"  # the older Heights deliveries
const DESTINATIONS := [
	["Test Track", "res://scenes/delivery_test_track_3d.tscn"],
	["Dirt Driving Lesson  ·  Maple Meadows", "res://scenes/dirt_lesson.tscn"],
	["Heights Campus  ·  Bluffside College", HEIGHTS_SCENE],
	["🚚 New Heights  ·  daily deliveries (older layout)", "res://scenes/new_heights.tscn"],
	["🚚 The Heights 2.0  ·  daily deliveries", NH_SCENE],
	["🚚 Maple Meadows  ·  daily deliveries", MAPLE_SCENE],
]
## Always on the car's first menu, any day, with or without orders (user 12-28): name, scene, daily route.
const BOROUGHS := [["Maple Meadows", MAPLE_SCENE, "mm"], ["The Heights", NH_SCENE, "nh"]]

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

var _layer : CanvasLayer = null
var _armed : bool = true
var _planned := false           # the route was picked on this trip down the path: show it again on the way back

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS          # so the menu still hears Cancel while the game is paused
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _is_player(body: Node) -> bool:
	if not (body is CharacterBody2D):
		return false
	var pm = get_node_or_null("/root/PlayerMover")
	return pm == null or pm.get("player") == null or body == pm.player

func _on_body_entered(body: Node2D) -> void:
	if _armed and _is_player(body) and _layer == null:
		_armed = false
		_open_menu()

func _on_body_exited(body: Node2D) -> void:
	if _is_player(body) and _layer == null:
		_armed = true

## An empty menu layer. It counts as an open menu (paused, pad drives it) until it's freed.
func _new_layer() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 60   # above outside-map HUDs (watershed buttons sit at 55)
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
		_layer.tree_exited.connect(ms.pop)
	add_child(_layer)

func _open_menu() -> void:
	_planned = false
	_new_layer()
	get_tree().paused = true
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-220, -140)
	panel.custom_minimum_size = Vector2(440, 0)
	_layer.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var title := Label.new()
	title.text = "Where do you want to drive?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	box.add_child(title)
	var first : Button = null
	# FEST DAY (user 12-15): too drunk to drive — the van stays put until tomorrow.
	var fdy = get_node_or_null("/root/FestDay")
	if fdy and fdy.has_method("is_drunk") and fdy.is_drunk():
		var dl := Label.new()
		dl.text = "You've had too much at the fest to drive.\nThe van stays here until tomorrow."
		dl.add_theme_font_size_override("font_size", 17)
		dl.add_theme_color_override("font_color", Color(1.0, 0.6, 0.5))
		dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(dl)
		var cb := _button("OK", box)
		cb.pressed.connect(_close)
		cb.grab_focus.call_deferred()
		return
	# Today's FEST at an NPC host → drive over for the tour, actions and awards.
	if fdy and fdy.has_method("todays_fest"):   # FEST is in the friends' demo too (user 12-15)
		var tf: Dictionary = fdy.todays_fest()
		if not tf.is_empty():
			var fb := _button("🏆 FEST DAY · %s at %s" % [tf["fest"], tf["host"]], box)
			fb.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
			fb.pressed.connect(_visit_fest)
			first = fb
	# Today's deliveries: one button that walks you down the path, or drives once the car is loaded.
	var dests : Array = _destinations()
	var places := _add_boroughs(box)
	if places != null:
		dests = dests.filter(func(d): return not BOROUGHS.any(func(b): return b[1] == d[1]))
	var on_path := false
	var next : Button = null
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr:
		for map in DeliveryRoutes.DAILY_MAPS.keys() + [""]:      # each borough's daily route; the older Heights (not in the demo)
			var nh: bool = map != ""
			if map != DeliveryRoutes.NH_MAP and OS.has_feature("demo"):
				continue
			if nh:
				dr.daily_map = map
				dr.ensure_nh_today()
			var open_n: int = dr.plan_stops(nh).size()
			if open_n == 0:
				if nh and not dr.todays_book_stops(true).is_empty():
					_note(box, "%s: today's deliveries are all done. Nice work!" % DeliveryRoutes.DAILY_MAPS[map]["name"])
				continue
			var path: String = DeliveryRoutes.DAILY_MAPS[map]["scene"] if nh else HEIGHTS_SCENE
			var where: String = DeliveryRoutes.DAILY_MAPS[map]["name"] if nh else "The Heights"
			var loaded: bool = _is_loaded(dr, nh)
			var stops_text: String = "%d stop%s to go" % [open_n, "" if open_n == 1 else "s"]
			var b: Button = null
			if loaded:
				_note(box, "%s — %s\nYour car is loaded and ready." % [where, stops_text])
				b = _button("🚚 Drive the route", box)
				b.pressed.connect(_go.bind(path))
				var change := _button("Change the route, car or load", box)
				change.pressed.connect(_take_in_hand.bind(map))
				change.pressed.connect(_open_tickets.bind(nh, true))
			elif _beer_to_load(dr, nh):
				_note(box, "%s — %s\nOrders  →  Route  →  Car  →  Load  →  Drive" % [where, stops_text])
				b = _button("📒 Start today's deliveries", box)
				b.pressed.connect(_take_in_hand.bind(map))
				b.pressed.connect(_open_tickets.bind(nh, true))
			else:
				_note(box, "%s — %s\nNo packaged beer to load yet: fill some kegs or cases first." % [where, stops_text])
				b = _button("📒 Look at today's orders", box)
				b.pressed.connect(_take_in_hand.bind(map))
				b.pressed.connect(_open_tickets.bind(nh))
			if loaded or _beer_to_load(dr, nh):
				dests = dests.filter(func(d): return d[1] != path)     # the big button goes there
			on_path = true
			if next == null:
				next = b
	if on_path:
		if places == null:
			title.text = "Today's deliveries"
		if first == null:
			first = next
		if not dests.is_empty():
			_button("Somewhere else…", box).pressed.connect(_open_elsewhere.bind(dests))
	else:
		var there := _add_destinations(dests, box)
		if first == null:
			first = places if places != null else there
	_button("Cancel", box).pressed.connect(_close)
	var hint := Label.new()
	hint.text = "A / Enter to choose   ·   B / Esc to cancel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.modulate = Color(0.8, 0.8, 0.8)
	box.add_child(hint)
	# centre the whole menu on screen (more route buttons used to push Cancel off the bottom)
	var vp := get_viewport().get_visible_rect().size
	var ms := panel.get_combined_minimum_size()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = ((vp - ms) * 0.5).max(Vector2(0, 8))
	first.grab_focus()

## The daily route the next screens (orders, route, load) are about. "" = the older Heights.
func _take_in_hand(map: String) -> void:
	if map != "":
		get_node("/root/DeliveryRoutes").daily_map = map

## Every place you can drive to. The friends' DEMO build (export feature "demo") only has The Heights 2.0.
func _destinations() -> Array:
	return DESTINATIONS.filter(func(d): return d[1] == NH_SCENE or not OS.has_feature("demo"))

## Maple Meadows or The Heights, side by side: each opens its own menu. Returns the first button.
## The friends' demo only has The Heights, so there's nothing to choose (null).
func _add_boroughs(box: Control) -> Button:
	if OS.has_feature("demo"):
		return null
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var first : Button = null
	for d in BOROUGHS:
		var b := _button(d[0], row)
		b.custom_minimum_size = Vector2(206, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_open_borough.bind(d))
		if first == null:
			first = b
	box.add_child(row)
	return first

func _add_destinations(dests: Array, box: Control) -> Button:
	var first : Button = null
	for d in dests:
		var b := _button(d[0], box)
		b.pressed.connect(_go.bind(d[1]))
		if first == null:
			first = b
	if not OS.has_feature("demo"):
		_button("🍺 Visit a brewery…", box).pressed.connect(_open_brewery_list)
	return first

## Not delivering: the test track, other maps, other breweries.
func _open_elsewhere(dests: Array) -> void:
	var box := _sub_menu("Where do you want to drive?")
	_finish_sub_menu(box, _add_destinations(dests, box))

## An empty menu one step in from the first one.
func _sub_menu(heading: String) -> VBoxContainer:
	_hide_menu()
	_new_layer()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(dim)
	var panel := PanelContainer.new()
	_layer.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var title := Label.new()
	title.text = heading
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	box.add_child(title)
	return box

func _finish_sub_menu(box: Control, first: Button) -> void:
	_button("← Back", box).pressed.connect(func(): _hide_menu(); _open_menu())
	var panel : Control = box.get_parent()
	panel.position = ((get_viewport().get_visible_rect().size - panel.get_combined_minimum_size()) * 0.5).max(Vector2(0, 8))
	first.grab_focus()

## One borough (user 12-29: "i hit maple meadows but dont pick the car or get deliveries"):
## its deliveries first, or just pick a car and drive.
func _open_borough(place: Array) -> void:
	var map: String = place[2]
	var box := _sub_menu(place[0])
	var first : Button = null
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr:
		dr.daily_map = map
		dr.ensure_nh_today()
		var open_n: int = dr.plan_stops(true).size()
		var stops_text: String = "%d stop%s to go today" % [open_n, "" if open_n == 1 else "s"]
		if open_n > 0 and _is_loaded(dr, true):
			_note(box, stops_text + "\nYour car is loaded and ready.")
			first = _button("🚚 Drive the route", box)
			first.pressed.connect(_go.bind(place[1]))
			_button("Change the route, car or load", box).pressed.connect(_open_tickets.bind(true, true))
		elif open_n > 0 and _beer_to_load(dr, true):
			_note(box, stops_text + "\nOrders  →  Route  →  Car  →  Load  →  Drive")
			first = _button("📒 Start today's deliveries", box)
			first.pressed.connect(_open_tickets.bind(true, true))
		elif open_n > 0:
			_note(box, stops_text + "\nNo packaged beer to load yet: fill some kegs or cases first.")
			first = _button("📒 Look at today's orders", box)
			first.pressed.connect(_open_tickets.bind(true))
		elif dr.can_ask_for_orders(map):
			_note(box, "Nobody here has a delivery booked for today.")
			first = _button("📞 Ask around for orders", box)
			first.pressed.connect(func():
				dr.ask_for_orders(map)
				_open_borough(place))
		else:
			_note(box, "Today's deliveries are all done. Nice work!")
	var free := _button("🚗 Just drive: pick a car", box)
	free.pressed.connect(_pick_and_go.bind(place))
	_finish_sub_menu(box, first if first != null else free)

## No deliveries, just a drive: pick the car, then go.
func _pick_and_go(place: Array) -> void:
	_hide_menu()
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr == null:
		_go(place[1])
		return
	var cs := CarSelectScreen.new()
	add_child(cs)
	cs.picked.connect(func(i: int):
		dr.set_van_vehicle(i)
		_go(place[1]))
	cs.cancelled.connect(func():
		get_tree().paused = true         # closing the picker un-pauses
		_open_borough(place))
	cs.open(int(dr.van_vehicle), (dr.van_pallets as Array).size(), "Drive this car")

func _note(box: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)

func _button(text: String, box: Control) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(420, 42)
	b.add_theme_font_size_override("font_size", 20)
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	box.add_child(b)
	return b

func _unhandled_input(e: InputEvent) -> void:
	if _layer != null and (e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause")):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	get_tree().paused = false
	if _layer != null:
		_layer.queue_free()
		_layer = null
	# stay disarmed until the player steps out of the van's area

## The 19 rival breweries (NpcBreweryCatalog), grouped by borough, scrolling.
func _open_brewery_list() -> void:
	_hide_menu()
	_new_layer()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(dim)
	var panel := PanelContainer.new()
	_layer.add_child(panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	panel.add_child(outer)
	var title := Label.new()
	title.text = "Which brewery?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	outer.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	var fh = get_node_or_null("/root/FestHosts")
	var by_borough := {}
	for e in NpcBreweryCatalog.open_breweries():
		var bor := str(e.get("borough", "Elsewhere"))
		if not by_borough.has(bor):
			by_borough[bor] = []
		by_borough[bor].append(e)
	var first : Button = null
	for bor in by_borough:
		var h := Label.new()
		h.text = bor
		h.add_theme_font_size_override("font_size", 15)
		h.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
		box.add_child(h)
		for e in by_borough[bor]:
			var nm := str(e["name"])
			var hosting := ""
			if fh and fh.has_method("hosted_by"):
				var hs: Array = fh.hosted_by(nm)
				if not hs.is_empty():
					hosting = "  ·  hosts " + ", ".join(hs)
			var b := _button("%s  (%d BBL)%s" % [nm, int(e["bh"]), hosting], box)
			b.custom_minimum_size = Vector2(540, 36)
			b.add_theme_font_size_override("font_size", 16)
			b.pressed.connect(func(): _visit(nm))
			if first == null:
				first = b
	var back := _button("← Back", outer)
	back.pressed.connect(func(): _hide_menu(); _open_menu())
	var vp := get_viewport().get_visible_rect().size
	var ms := panel.get_combined_minimum_size()
	panel.position = ((vp - ms) * 0.5).max(Vector2(0, 8))
	if first:
		first.grab_focus()

func _visit(brewery: String) -> void:
	var fh = get_node_or_null("/root/FestHosts")
	if fh:
		fh.visiting = brewery
	_go("res://scenes/npc_brewery.tscn")

func _go(path: String) -> void:
	get_tree().paused = false
	if _layer != null:
		_layer.queue_free()
		_layer = null
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.has_method("go_to"):
		pm.go_to(path, Vector2.ZERO, true)
	else:
		get_tree().change_scene_to_file(path)

# ── at the car: tickets + packing the pallet before the drive ──────────────────

## Close the menu but keep the game paused (a sub-screen is about to open).
func _hide_menu() -> void:
	if _layer != null:
		_layer.queue_free()
		_layer = null

## Step 1: today's orders. `path` = on the way to a delivery, so Next goes on to the route.
func _open_tickets(nh: bool = false, path: bool = false) -> void:
	_hide_menu()
	get_tree().paused = true
	var tv := TicketViewer.new()
	tv.nh = nh
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if path and dr:
		tv.next_text = "Next: plan the route" if dr.plan_stops(nh).size() > 1 else "Next: pick your car"
	add_child(tv)
	tv.next.connect(_plan_route.bind(nh))
	tv.closed.connect(func():
		get_tree().paused = false
		_open_menu())

## Step 2: the drop-off order, on the borough map. The tickets are renumbered to match.
## Free — no game time. One stop = nothing to plan. `back` = you came back from picking the car.
func _plan_route(nh: bool = false, back: bool = false) -> void:
	var dr = get_node_or_null("/root/DeliveryRoutes")
	var stops: Array = dr.plan_stops(nh) if dr else []
	if stops.size() < 2:
		if back:
			_open_tickets(nh, true)
		else:
			_pick_and_load(nh)
		return
	var ro := RouteOrderOverlay.new()
	add_child(ro)
	ro.open(stops, nh, _planned)
	ro.finished.connect(func(order: Array):
		dr.set_route_order(order, nh)
		_planned = true
		_pick_and_load(nh))
	ro.skipped.connect(_open_tickets.bind(nh, true))

## Steps 3 and 4: pick the car, then load THAT car (it's parked around the pallet, so you
## see where the kegs go). Back from loading = pick again.
func _pick_and_load(nh: bool = false) -> void:
	_hide_menu()
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr == null:
		get_tree().paused = false
		return
	var cs := CarSelectScreen.new()
	add_child(cs)
	cs.picked.connect(func(i: int):
		get_tree().paused = true         # closing the picker un-pauses; the next screen is about to open
		dr.set_van_vehicle(i)
		_open_packer(nh))
	cs.cancelled.connect(_plan_route.bind(nh, true))
	cs.open(int(dr.van_vehicle), (dr.van_pallets as Array).size(), "Next: load this car")

static func _is_loaded(dr, nh: bool) -> bool:
	return _packed_pieces(dr) > 0 and dr.plan_stops(nh).any(func(s): return s["status"] == "loaded")

static func _packed_pieces(dr) -> int:
	var n := 0
	for d in dr.van_pallets:
		n += (d.get("items", []) as Array).size()
	return n

## Is there any beer you could put on the car?
func _beer_to_load(dr, nh: bool) -> bool:
	var stock: Array = [dr.van_loose, dr.pieces_for_today(nh)]
	var va = get_node_or_null("/root/VenueAccounts")
	if nh and va and va.has_method("floor_pieces"):
		stock.append(va.floor_pieces())
	return stock.any(func(s): return s.values().any(func(pieces): return pieces.values().any(func(n): return int(n) > 0)))

## Pack today's orders onto the car's pallet here; the load rides into the drive
## (DeliveryRoutes.van_pallets). Packs for the car you picked (DeliveryRoutes.van_vehicle).
func _open_packer(nh: bool = false) -> void:
	_hide_menu()
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr == null:
		get_tree().paused = false
		return
	var pallets: Array = []
	for d in dr.van_pallets:
		var ps := PalletStack.new()
		ps.from_dict(d)
		pallets.append(ps)
	if nh:
		_open_floor_packer(dr, pallets)
		return
	var avail: Dictionary = dr.pieces_for_today(nh) if pallets.is_empty() else (dr.van_loose as Dictionary).duplicate(true)
	var colors := {}
	var rl = get_node_or_null("/root/RecipeLibrary")
	if rl:
		for r in rl.get_all_recipes():
			var hex: String = str(r.get("label_color", ""))
			if Color.html_is_valid(hex):
				colors[str(r.get("name", ""))] = Color.html(hex)
	var car = VDB.at(clampi(int(dr.van_vehicle), 0, VDB.all_types().size() - 1))   # the car you deliver in
	var dv = DeliveryVehicle.new(car.display_name)
	var ov := PalletPackOverlay.new()
	add_child(ov)
	ov.open(pallets, avail, car.display_name, dv.slots(), "LOAD THE PALLET — today's deliveries",
		"Done — strap it down ✔", colors, dr.pieces_for_today(nh),
		{ "tickets": dr.order_tickets(nh), "tutorial": not dr.pack_tutorial_seen })
	ov.tutorial_done.connect(func(): dr.pack_tutorial_seen = true)
	ov.finished.connect(func(p: Array, left: Dictionary, _moved: int, _brands: Dictionary):
		dr.van_pallets = p.map(func(s): return s.to_dict())
		dr.van_loose = left
		_open_menu())
	ov.cancelled.connect(_pick_and_load.bind(nh))

## Recipe label colours by beer name (the packer's beer buttons + cargo).
func _brand_colors() -> Dictionary:
	var colors := {}
	var rl = get_node_or_null("/root/RecipeLibrary")
	if rl:
		for r in rl.get_all_recipes():
			var hex: String = str(r.get("label_color", ""))
			if Color.html_is_valid(hex):
				colors[str(r.get("name", ""))] = Color.html(hex)
	return colors

## The Heights 2.0 packer (user 12-14: "no way to change what beer I'm using — it should look at
## floor inventory", "no list of what beers are ordered today"). Every beer in the COLD ROOM is on
## offer (plus anything already riding loose in the cab); today's tickets are listed one by one,
## each with a 🔁 to fill it with another beer. Nothing leaves the cold room until the pallet is
## strapped down — then exactly the pieces you packed are pulled. Cancel = nothing changes.
func _open_floor_packer(dr, pallets: Array) -> void:
	var va = get_node_or_null("/root/VenueAccounts")
	var floor_stock: Dictionary = va.floor_pieces() if va and va.has_method("floor_pieces") else {}
	var cab: Dictionary = (dr.van_loose as Dictionary).duplicate(true)
	if pallets.is_empty() and cab.is_empty():
		cab = dr.pieces_for_today(true)          # an older save: the computer already put it on the truck
	var before: Dictionary = _count_on(pallets, cab)  # pieces already off the floor (pallets edit in place)
	var avail: Dictionary = cab.duplicate(true)
	for beer in floor_stock:
		if not avail.has(beer):
			avail[beer] = {}
		for cv in floor_stock[beer]:
			avail[beer][cv] = int(avail[beer].get(cv, 0)) + int(floor_stock[beer][cv])
	var have_all: Dictionary = _count_on(pallets, avail)   # everything you could send, per beer + package
	var tickets: Array = dr.order_tickets(true)
	var changer := func(i: int) -> String:
		var t: Dictionary = tickets[i]
		var beers: Array = have_all.keys()
		beers.sort()
		var cur: int = beers.find(str(t["beer"]))
		for step in range(1, beers.size() + 1):
			var nb: String = str(beers[(cur + step) % beers.size()])
			if nb == str(t["beer"]):
				continue
			var ok := true
			for cv in t["need"]:
				if int(have_all[nb].get(cv, 0)) <= 0:
					ok = false
			if ok:
				dr.set_stop_beer(t["stop"], nb)
				t["beer"] = nb
				return nb
		return ""
	var car = VDB.at(clampi(int(dr.van_vehicle), 0, VDB.all_types().size() - 1))   # the car you deliver in
	var dv = DeliveryVehicle.new(car.display_name)
	var ov := PalletPackOverlay.new()
	add_child(ov)
	ov.open(pallets, avail, car.display_name, dv.slots(), "LOAD THE PALLET — " + str(DeliveryRoutes.DAILY_MAPS[dr.daily_map]["name"]),
		"Done — strap it down ✔", _brand_colors(), {},
		{ "tickets": tickets, "beer_changer": changer, "tutorial": not dr.pack_tutorial_seen })
	ov.tutorial_done.connect(func(): dr.pack_tutorial_seen = true)
	ov.finished.connect(func(p: Array, _left: Dictionary, _moved: int, _brands: Dictionary):
		var now: Dictionary = _count_on(p, {})
		var pull := {}
		var loose := {}
		var keys := {}
		for src in [now, before]:
			for beer in src:
				for cv in src[beer]:
					keys["%s|%s" % [beer, cv]] = [beer, cv]
		for k in keys:
			var beer: String = keys[k][0]
			var cv: String = keys[k][1]
			var d: int = int(now.get(beer, {}).get(cv, 0)) - int(before.get(beer, {}).get(cv, 0))
			var into: Dictionary = pull if d > 0 else loose
			if d != 0:
				if not into.has(beer):
					into[beer] = {}
				into[beer][cv] = absi(d)
		var got: Dictionary = dr.pull_for_pallet(pull)   # the packed beer leaves the cold room
		dr.van_pallets = p.map(func(s): return s.to_dict())
		dr.van_loose = loose
		dr.mark_loaded(true)
		var parts: Array = []
		for beer in got:
			for cv in got[beer]:
				parts.append("%d %s %s" % [int(got[beer][cv]), _PIECE_NAME.get(cv, cv), beer])
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast") and not parts.is_empty():
			gm.show_toast("Out of the cold room and strapped down: " + ", ".join(parts), 6.0)
		_open_menu())
	ov.cancelled.connect(_pick_and_load.bind(true))

const _PIECE_NAME := { "can_case_full": "can cases of", "bottle_case_full": "bottle cases of",
	"keg_half_full": "× 1/2 bbl", "keg_sixth_full": "× 1/6 bbl" }

## Pieces already on the pallet(s) + loose in the cab, by beer + package.
static func _count_on(pallets: Array, loose: Dictionary) -> Dictionary:
	var have := {}
	for p in pallets:
		for it in p.items:
			if not have.has(it.brand_id):
				have[it.brand_id] = {}
			have[it.brand_id][it.cargo_var] = int(have[it.brand_id].get(it.cargo_var, 0)) + 1
	for beer in loose:
		for cv in loose[beer]:
			if not have.has(beer):
				have[beer] = {}
			have[beer][cv] = int(have[beer].get(cv, 0)) + int(loose[beer][cv])
	return have

## Whatever today's tickets need that isn't on the car yet rides in loose, ready to pack.
static func _top_up_loose(pallets: Array, loose: Dictionary, need: Dictionary) -> Dictionary:
	var have := _count_on(pallets, loose)
	var out := loose.duplicate(true)
	for beer in need:
		for cv in need[beer]:
			var short: int = int(need[beer][cv]) - int(have.get(beer, {}).get(cv, 0))
			if short > 0:
				if not out.has(beer):
					out[beer] = {}
				out[beer][cv] = int(out[beer].get(cv, 0)) + short
	return out

## FEST DAY: start the visit (tour → the fest → awards at 5 PM, or when you're done) at today's host.
func _visit_fest() -> void:
	var fdy = get_node_or_null("/root/FestDay")
	if fdy == null or not fdy.start_visit():
		return
	_visit(str(fdy.host))
