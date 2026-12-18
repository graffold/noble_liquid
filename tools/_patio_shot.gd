# tools/_patio_shot.gd — checks + screenshots for the outdoor taproom patio (PatioArea /
# PatioState). Loads the "Taproom test" save (slot index 4) READ-ONLY, then prints CHECK
# lines and saves:
#   patio_closed.png     normal view, player out on the patio
#   patio_overview.png   normal view zoomed out: room + door + patio + fences + lawn
#   patio_open.png       turned (open) view, guests at the picnic tables
#   patio_open_door.png  turned view at the patio door from inside
# Windowed:  godot --path . res://tools/_patio_shot.tscn -- <out_dir>
extends Node

const SLOT := 4
var _out := "user://"
var _fails := 0

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := _out.path_join(name)
	img.save_png(p)
	print("saved ", p)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1          # never write the test save
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := tree.current_scene
	var tv = get_node("/root/TaproomView")
	var pm = get_node("/root/PlayerMover")
	var ps = get_node("/root/PatioState")
	var player := pm.player as Node2D
	var room := main.get_node("World/Taproom") as Node2D

	print("weather: ", ps.weather_line())
	var area := room.get_node_or_null("PatioArea")
	_check("patio area built", area != null)
	var ptabs := get_tree().get_nodes_in_group("patio_tables")
	_check("two starter picnic tables", ptabs.size() == 2, "%d" % ptabs.size())
	var patio_taps := 0
	for t in get_tree().get_nodes_in_group("tap_handles"):
		var lp: Vector2 = room.to_local((t as Node2D).global_position)
		if lp.y < ps.WALL_Y:
			patio_taps += 1
	_check("starter taps on the container", patio_taps >= 2, "%d" % patio_taps)
	var ct_ok := true
	for t in get_tree().get_nodes_in_group("tap_handles"):
		if room.to_local((t as Node2D).global_position).y < ps.WALL_Y and t.get("bb_container") != true:
			ct_ok = false
	_check("patio taps draw as container wall taps", ct_ok)
	# ── walk-in container bays (user 12-07 #2) ──
	var kb = area.get_node_or_null("KegBays") if area else null
	_check("keg bay manager", kb != null)
	var bay_taps := {}
	var all_mapped := true
	for t in get_tree().get_nodes_in_group("tap_handles"):
		if t.get("bb_container") == true:
			var b: int = ps.bay_for_tap((t as Node2D).position)
			if b < 0:
				all_mapped = false
			else:
				bay_taps[b] = t
	_check("every container tap has a bay", all_mapped and bay_taps.size() >= 2, str(bay_taps.keys()))
	# (12-08) ONE reefer container, 1 x 4 bays you can walk in with a pallet
	_check("single container: 4 bays in one row", ps.BAYS == 4 and ps.bay_rect(0).position.y == ps.bay_rect(3).position.y, str(ps.bay_rect(0)))
	var pr := Rect2(ps.bay_rect(0).get_center() - Vector2(32, 45), Vector2(64, 90))
	_check("a 64x90 pallet fits a bay", ps.bay_rect(0).encloses(pr) and (ps.INTERIOR as Rect2).encloses(ps.bay_rect(3)), str(ps.bay_rect(0)))
	_check("walking aisle behind the bays", ps.AISLE.y - ps.AISLE.x >= 40.0)
	_check("reefer fan + readout on the container", area.find_child("ReeferFx", true, false) != null)
	_check("save layout is the single container", ps.layout_v == ps.LAYOUT_V, str(ps.layout_v))
	# a pallet of 2+ kegs for the pallet test; every other full keg is free for the singles
	var pal: Node2D = null
	for p in get_tree().get_nodes_in_group("pallets"):
		var nk := 0
		for it in p.cargo_nodes:
			if is_instance_valid(it) and it is BeerKeg and it.pints_in_keg > 1.0:
				nk += 1
		if nk >= 2:
			pal = p
			break
	var by_beer := {}
	var n_kegs := 0
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		n_kegs += 1
		if not bool(k.is_on_tap) and k.pints_in_keg > 1.0 and (pal == null or not (k in pal.cargo_nodes)):
			if k.home_pallet != null and is_instance_valid(k.home_pallet):
				(k.home_pallet.cargo_nodes as Array).erase(k)
				k.home_pallet = null
				k.set_meta("on_pallet", false)
			var bn: String = PatioKegBays._beer(k)
			if not by_beer.has(bn):
				by_beer[bn] = []
			by_beer[bn].append(k)
	var beer_a := ""
	var beer_b := ""
	for bn in by_beer:
		if beer_a == "" and by_beer[bn].size() >= 2:
			beer_a = bn
	for bn in by_beer:
		if bn != beer_a and beer_b == "":
			beer_b = bn
	print("bay test beers: A=%s B=%s (%s) kegs=%d pallet=%s" % [beer_a, beer_b, str(by_beer.keys()), n_kegs, pal])
	var bays_sorted: Array = bay_taps.keys()
	bays_sorted.sort()
	if beer_a != "" and beer_b != "" and bays_sorted.size() >= 2:
		var bk: int = bays_sorted[0]
		var slot = bay_taps[bk].tap_slot
		var r: Rect2 = ps.bay_rect(bk)
		var a1: Node2D = by_beer[beer_a][0]
		var a2: Node2D = by_beer[beer_a][1]
		var b1: Node2D = by_beer[beer_b][0]
		a1.global_position = room.to_global(r.get_center() + Vector2(-28, -18))
		a2.global_position = room.to_global(r.get_center() + Vector2(0, 18))
		b1.global_position = room.to_global(r.get_center() + Vector2(28, -18))
		a1.pints_in_keg = 10.0        # a part-drawn keg goes first
		ps.bay_beer[bk] = ""
		var a1_at: Vector2 = a1.global_position
		kb.tick()
		_check("bay taps a keg in place", slot.connected_keg == a1 and a1.global_position.distance_to(a1_at) < 0.5 \
				and not bool(a1.is_on_tap),
				"%s" % [slot.connected_keg])
		_check("tap pours the bay keg", slot.has_beer() and slot.get_beer_name() == beer_a)
		a1.pints_in_keg = 0.0
		kb.tick()
		_check("kicked → next keg of the SAME beer", slot.connected_keg == a2, "%s" % [slot.connected_keg])
		a2.pints_in_keg = 0.0
		kb.tick()
		_check("same beer gone → next beer in the bay", slot.connected_keg == b1, "%s" % [slot.connected_keg])
		b1.global_position = room.to_global(Vector2(2100, -560))
		kb.tick()
		_check("keg taken out of the bay → tap lets go", slot.connected_keg == null or slot.connected_keg != b1)
		a1.pints_in_keg = a1.get_capacity_pints() if a1.has_method("get_capacity_pints") else 41.0
		a2.pints_in_keg = a1.pints_in_keg
		b1.global_position = room.to_global(r.get_center() + Vector2(28, -18))
		kb.tick()
		# a pallet of kegs set on the TO PATIO pad → the bay picker → into a bay
		if pal != null:
			var bk2: int = bays_sorted[1]
			var slot2 = bay_taps[bk2].tap_slot
			await _to_pad(pal, room, ps, kb)
			var pk: Node = main.find_child("PatioBayPicker", true, false)
			_check("pallet on the pad opens the bay picker", pk != null)
			if pk:
				pk.select(bk2)
				await _frames(4)
				await _shot("patio_picker.png")
				_check("picker sends the pallet", pk.confirm() == true)
				await _frames(2)
			kb.tick()
			_check("pallet landed in the picked bay", ps.bay_at(room.to_local(pal.global_position)) == bk2, str(room.to_local(pal.global_position)))
			var fed = slot2.connected_keg
			_check("pallet in a bay feeds its tap", fed != null and fed in pal.cargo_nodes and fed.home_pallet == pal, "%s" % [fed])
			# a BACKUP pallet of the same beer: parks in a spare bay, rolls in when T runs dry
			var beer_p: String = kb.pallet_beer(pal)
			var p2: Node2D = null
			for p in get_tree().get_nodes_in_group("pallets"):
				if p != pal and (p.cargo_nodes as Array).is_empty() and int(p.cargo_qty) == 0 \
						and not ps.in_container(room.to_local(p.global_position)) and p.stacked_on == null and p.stacked_above == null:
					p2 = p
					break
			var spare_kegs: Array = []
			for k in get_tree().get_nodes_in_group("beer_kegs"):
				if spare_kegs.size() < 2 and k != a1 and k != a2 and k != b1 and not bool(k.is_on_tap) and k.home_pallet == null \
						and k.pints_in_keg > 1.0 and not ps.in_container(room.to_local(k.global_position)):
					spare_kegs.append(k)
			if p2 != null and spare_kegs.size() == 2:
				for i in 2:
					var kg = spare_kegs[i]
					kg.batch_data = (kg.batch_data as Dictionary).duplicate()
					kg.batch_data["recipe_name"] = beer_p        # test only: same beer as the tapped pallet
					kg.home_pallet = p2
					kg.pallet_offset = Vector2(0, -20 + 40 * i)
					kg.set_meta("on_pallet", true)
					p2.cargo_nodes.append(kg)
					kg.global_position = p2.global_position + kg.pallet_offset
				await _to_pad(p2, room, ps, kb)
				pk = main.find_child("PatioBayPicker", true, false)
				if pk:
					pk.select(bk2)
					await _frames(4)
					await _shot("patio_picker_backup.png")
					var ch: Dictionary = kb.bay_choice(bk2, p2)
					_check("same beer's bay offers a BACKUP", bool(ch.get("ok")) and int(ch.get("backup_for")) == bk2, str(ch))
					pk.confirm()
					await _frames(2)
				kb.tick()
				var spot: int = ps.bay_at(room.to_local(p2.global_position))
				_check("backup parked in a spare bay", spot >= 0 and spot != bk2 and int(ps.bay_backup[spot]) == bk2, "bay %d" % spot)
				_check("backup does not pour on its own", slot2.connected_keg in pal.cargo_nodes)
				player.global_position = room.to_global(Vector2(2000, -733))
				await _frames(30)
				await _shot("patio_backup_waiting.png")
				for it in pal.cargo_nodes:
					if is_instance_valid(it) and it is BeerKeg and kb._beer(it) == beer_p:
						it.pints_in_keg = 0.0
				kb.tick()
				await get_tree().physics_frame
				await get_tree().physics_frame
				_check("tap ran dry → backup rolled into the tap bay", ps.bay_at(room.to_local(p2.global_position)) == bk2 \
						and ps.bay_at(room.to_local(pal.global_position)) == spot and int(ps.bay_backup[spot]) == -1,
						"p2 bay %d, old pallet bay %d, link %d" % [ps.bay_at(room.to_local(p2.global_position)), ps.bay_at(room.to_local(pal.global_position)), int(ps.bay_backup[spot])])
				kb.tick()
				_check("backup now pours on that tap", slot2.connected_keg in p2.cargo_nodes and slot2.has_beer(), "%s" % [slot2.connected_keg])
				await _frames(10)
				await _shot("patio_backup_rolled.png")
			else:
				print("CHECK SKIP no spare pallet/kegs for the backup test (%s, %d)" % [p2, spare_kegs.size()])
		else:
			print("CHECK SKIP no keg pallet in the save")
		# solid container hides what's inside; walking in shows it
		player.global_position = room.to_global(Vector2(2050, -300))
		await _frames(40)
		kb.tick()
		_check("contents hidden from outside", a2.visible == false, "shell %.2f" % area._shell_a)
		player.global_position = room.to_global(Vector2(1900, -733))
		await _frames(40)
		kb.tick()
		_check("walk in → container see-through", area._shell_a < 0.5 and a2.visible == true, "shell %.2f" % area._shell_a)
		await _shot("patio_container_closed.png")
	else:
		_check("save has two beers of loose kegs for the bay test", false, str(by_beer.keys()))
	_check("seven patio bar stools", ps.bar_seat_xs().size() == 7, str(ps.bar_seat_xs()))
	var cooler: Node = null
	for z in get_tree().get_nodes_in_group("cooler_zones"):
		if z.name == "PatioKegCooler":
			cooler = z
	_check("container keg cooler zone", cooler != null)
	_check("patio glass storage", room.get_node_or_null("PatioGlassStorage") != null)
	_check("patio glass shelves turned 90°", room.get_node_or_null("PatioGlassStorage") != null and room.get_node("PatioGlassStorage").facing == "east")
	_check("patio glass sink", room.get_node_or_null("PatioGlassSink") != null)

	# a guest walking in to a patio seat goes through the patio door
	var cust_scene: PackedScene = load("res://scenes/taproom/customer_base.tscn")
	var c := cust_scene.instantiate() as Node2D
	main.add_child(c)
	c.setup(0, 0)
	c.process_mode = Node.PROCESS_MODE_DISABLED
	var seat := room.to_global(ps.TABLE_SLOTS[0] + ps.SEAT_OFFSETS[0])
	var route: Array = c._plan_route(room.to_global(Vector2(1300, 560)), seat)
	var door_in := room.to_global(ps.DOOR_IN)
	var door_out := room.to_global(ps.DOOR_OUT)
	var via := false
	for i in route.size() - 1:
		if (route[i] as Vector2).distance_to(door_in) < 2.0 and (route[i + 1] as Vector2).distance_to(door_out) < 2.0:
			via = true
	_check("patio guest routes through the door", via, str(route))
	c.queue_free()

	player.global_position = room.to_global(ps.PATIO_DROP.get_center() + Vector2(0, 90))
	pm.camera.reset_smoothing()
	await _frames(20)
	await _shot("patio_drop_pad.png")
	# ── closed view, out on the patio ──
	player.global_position = room.to_global(Vector2(2050, -250))
	pm.camera.reset_smoothing()
	await _frames(20)
	await _shot("patio_closed.png")
	var z0: Vector2 = pm.camera.zoom
	pm.camera.zoom = z0 * 0.45
	player.global_position = room.to_global(Vector2(2050, -420))
	pm.camera.reset_smoothing()
	await _frames(20)
	await _shot("patio_overview.png")
	pm.camera.zoom = z0

	gm.enter_taproom()
	await get_tree().create_timer(TaproomView.SWING_SEC * 1.5 + TaproomView.LIGHTS_UP_SEC + 0.6).timeout
	_check("turned after open", tv.turned)

	# frozen guests at both starter tables
	for ti in 2:
		for si in 4:
			var g := cust_scene.instantiate() as Node2D
			main.add_child(g)
			g.setup(1 + randi() % 3, 0)
			g.global_position = room.to_global(ps.TABLE_SLOTS[ti] + ps.SEAT_OFFSETS[si])
			g.process_mode = Node.PROCESS_MODE_DISABLED
			g.rotation = tv.angle
	# guests on the container bar stools (z like a real seated guest) + their glass spot
	var bar_guest: Node2D = null
	for x in [1757.0, 1817.0, 1937.0, 2057.0]:
		var g := cust_scene.instantiate() as Node2D
		main.add_child(g)
		g.setup(1 + randi() % 3, 0)
		g.global_position = room.to_global(Vector2(x, ps.BAR_SEAT_Y))
		g.process_mode = Node.PROCESS_MODE_DISABLED
		g.rotation = tv.angle
		g.set("is_bar_seat", true)
		g.set("_seat_pos", g.global_position)
		bar_guest = g
	var gs_l: Vector2 = room.to_local(bar_guest._glass_spot())
	_check("patio bar glass sits on the bar top", absf(gs_l.y - ps.BAR_TOP_Y) < 1.0, str(gs_l))
	var probe := Node2D.new()
	main.add_child(probe)
	probe.global_position = room.to_global(Vector2(2057, ps.BAR_SEAT_Y - 80.0))
	_check("serve a patio stool from the lane", bar_guest.player_in_serve_reach(probe) == true)
	probe.queue_free()
	# two pints poured outside wait on the patio mat, one inside on the indoor mat
	var om = get_node("/root/OrderManager")
	for pt in [true, true, false]:
		om.stage_pint({"beer_name": "Test", "style": "ipa", "label_color": "#c04020", "srm": 6.0, "glass_id": "shaker_pint", "patio": pt})
	var prail := main.find_child("PatioPintRail", true, false)
	_check("patio pint rail exists", prail != null)
	player.global_position = room.to_global(Vector2(1990, -560))
	await _frames(30)
	await _shot("patio_open.png")
	player.global_position = room.to_global(Vector2(2000, -733))
	await _frames(40)
	await _shot("patio_container_open.png")
	player.global_position = room.to_global(Vector2(2380, -620))
	await _frames(40)
	await _shot("patio_container_door.png")
	player.global_position = room.to_global(ps.DOOR_IN + Vector2(-60, 60))
	await _frames(30)
	await _shot("patio_open_door.png")
	# fully kitted: every table, umbrellas on half, all heaters, deck + iron fence
	for i in 6:
		ps.tables[i] = true
		ps.umbrellas[i] = i % 2 == 0
	for i in 4:
		ps.heaters[i] = true
	ps.floor_kind = "deck"
	ps.fence = "iron"
	ps.changed.emit()
	await _frames(10)
	_check("six patio tables registered", get_tree().get_nodes_in_group("patio_tables").size() == 6)
	var z1: Vector2 = pm.camera.zoom
	pm.camera.zoom = z1 * 0.6
	player.global_position = room.to_global(Vector2(2050, -330))
	pm.camera.reset_smoothing()
	await _frames(20)
	await _shot("patio_full.png")
	# (12-08) an old double-wide save: a pallet in its BACK lane moves into a new bay once
	if kb:
		var mp: Node2D = null
		for p in get_tree().get_nodes_in_group("pallets"):
			if p is Node2D and p.get("stacked_on") == null and ps.in_container(room.to_local((p as Node2D).global_position)):
				mp = p
				break
		if mp:
			mp.global_position = room.to_global(Vector2(2000, -820))     # old back lane
			for i in 3:
				await get_tree().physics_frame
			ps.layout_v = 2
			kb.tick()
			for i in 3:
				await get_tree().physics_frame
			var lp := room.to_local(mp.global_position)
			_check("old double-wide pallet moved into a bay", ps.layout_v == ps.LAYOUT_V and ps.bay_at(lp) >= 0, str(lp))
		else:
			print("CHECK SKIP no pallet in the container for the layout move test")
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()

## Jack-free stand-in for "set the pallet down on the TO PATIO pad".
func _to_pad(p: Node2D, room: Node2D, ps: Node, kb: Node) -> void:
	var c: Vector2 = room.to_global(ps.PATIO_DROP.get_center())
	var d: Vector2 = c - p.global_position
	p.global_position = c
	for it in p.cargo_nodes:
		if is_instance_valid(it):
			it.global_position += d
	for i in 40:
		kb.tick()
		if is_instance_valid(kb._picker):
			break
		await _frames(1)
	await _frames(2)
