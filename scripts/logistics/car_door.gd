# car_door.gd — the parking-lot delivery van: walk into it and pick WHERE to drive.
# Opens a small destination menu (controller/keyboard navigable) instead of jumping straight to one scene.
# Cancel closes it; the menu won't reopen until you step away from the van and walk back in.
extends Area2D

const DESTINATIONS := [
	["Test Track", "res://scenes/delivery_test_track_3d.tscn"],
	["Heights Campus  ·  Bluffside College", "res://scenes/heights_campus.tscn"],
	["🚚 New Heights  ·  daily deliveries (older layout)", "res://scenes/new_heights.tscn"],
	["🚚 The Heights 2.0  ·  daily deliveries", "res://scenes/heights2.tscn"],
]

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

var _layer : CanvasLayer = null
var _armed : bool = true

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

func _open_menu() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 60   # above outside-map HUDs (watershed buttons sit at 55)
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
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
	# Today's loaded delivery stops in The Heights → drive the route (stop markers at the curbs).
	var dests : Array = DESTINATIONS.duplicate()
	# Friends' DEMO build (export feature "demo"): only The New Heights 2.0 Remake is reachable.
	if OS.has_feature("demo"):
		dests = dests.filter(func(d): return str(d[1]).ends_with("heights2.tscn"))
	var focus_drive := false     # the pallet is packed → the drive is the next step
	var dr = get_node_or_null("/root/DeliveryRoutes")
	# THE HEIGHTS 2.0 daily route (user 12-13: "nothing comes up to load the car or the notebook"):
	# read today's tickets, load the pallet (beer leaves the cold room), plan the route, drive.
	if dr and dr.has_method("ensure_nh_today"):
		var nh_today: Array = dr.todays_book_stops(true)
		if not nh_today.is_empty():
			var open_n: int = nh_today.filter(func(s): return s["status"] in ["pending", "loaded"]).size()
			var on_p := 0
			for d in dr.van_pallets:
				on_p += (d.get("items", []) as Array).size()
			var head := Label.new()
			head.text = "The Heights 2.0 — %d stop%s today (%d to go)\nRead the tickets  →  load the pallet  →  drive" % [
				nh_today.size(), "" if nh_today.size() == 1 else "s", open_n]
			head.add_theme_font_size_override("font_size", 16)
			head.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
			head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(head)
			var tb2 := _button("① 📒 Read today's tickets  (%d)" % nh_today.size(), box)
			tb2.pressed.connect(_open_tickets.bind(true))
			first = tb2
			if open_n > 0:
				var lb2 := _button("② 📦 Load the pallet%s" % ("  (✔ %d packed)" % on_p if on_p > 0 else " + plan the route"), box)
				lb2.pressed.connect(_pick_car.bind(_open_packer.bind(true)))
				if on_p == 0:
					first = lb2          # the next thing to do
				dests = dests.filter(func(d): return not str(d[1]).ends_with("heights2.tscn"))
				focus_drive = on_p > 0
				dests.push_front(["③ 🚚 Drive the route  (%d stop%s)" % [open_n, "" if open_n == 1 else "s"], "res://scenes/heights2.tscn"])
	if dr and dr.has_method("loaded_stops") and not OS.has_feature("demo"):   # old Heights deliveries: not in the demo
		var n : int = dr.drivable_stops("the_heights").size()
		if n > 0:
			# before you drive: read the tickets and pack the pallet right here at the car
			var tb := _button("📒 Look at today's tickets  (%d)" % n, box)
			tb.pressed.connect(_open_tickets)
			first = tb
			var on_pallet := 0
			for d in dr.van_pallets:
				on_pallet += (d.get("items", []) as Array).size()
			var lb := _button("📦 Load the pallet%s" % ("  (%d pieces on it)" % on_pallet if on_pallet > 0 else ""), box)
			lb.pressed.connect(_pick_car.bind(_open_packer))
			dests.push_front(["🚚 Deliveries · The Heights  (%d stop%s)" % [n, "" if n == 1 else "s"],
				"res://scenes/heights_campus.tscn"])
	for d in dests:
		var b := _button(d[0], box)
		var path : String = d[1]
		if str(d[0]).begins_with("③") or str(d[0]).begins_with("🚚 Deliveries"):
			b.pressed.connect(_drive_deliveries.bind(path))
		else:
			b.pressed.connect(func(): _go(path))
		if first == null or (focus_drive and str(d[0]).begins_with("③")):
			first = b
	if not OS.has_feature("demo"):
		_button("🍺 Visit a brewery…", box).pressed.connect(_open_brewery_list)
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
	_layer = CanvasLayer.new()
	_layer.layer = 60
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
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

func _open_tickets(nh: bool = false) -> void:
	_hide_menu()
	var tv := TicketViewer.new()
	tv.nh = nh
	add_child(tv)
	tv.closed.connect(func():
		get_tree().paused = false
		_open_menu())

## Pick the car for today's deliveries, then carry on with `next`. Back = the menu again.
func _pick_car(next: Callable) -> void:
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
		next.call())
	cs.cancelled.connect(func(): _open_menu())
	cs.open(int(dr.van_vehicle), (dr.van_pallets as Array).size())

## Drive today's route. With a pallet packed you already chose its car; with none, choose now.
func _drive_deliveries(path: String) -> void:
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr == null or not (dr.van_pallets as Array).is_empty():
		_go(path)
	else:
		_pick_car(_go.bind(path))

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
		_open_route_planner(nh))
	ov.cancelled.connect(func(): _open_menu())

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
	ov.open(pallets, avail, car.display_name, dv.slots(), "LOAD THE PALLET — The Heights 2.0",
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
		_open_route_planner(true))
	ov.cancelled.connect(func(): _open_menu())

const _PIECE_NAME := { "can_case_full": "can cases of", "bottle_case_full": "bottle cases of",
	"keg_half_full": "× 1/2 bbl", "keg_sixth_full": "× 1/6 bbl" }

## Pallet strapped down → pick the drop-off order on the borough map; the
## tickets are renumbered to match. Free — no game time.
func _open_route_planner(nh: bool = false) -> void:
	var dr = get_node_or_null("/root/DeliveryRoutes")
	var stops: Array = dr.open_book_stops(nh) if dr and dr.has_method("open_book_stops") else []
	if stops.size() < 2:
		_open_menu()
		return
	var ro := RouteOrderOverlay.new()
	add_child(ro)
	ro.open(stops, nh)
	ro.finished.connect(func(order: Array):
		dr.set_route_order(order, nh)
		_open_menu())
	ro.skipped.connect(func(): _open_menu())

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
