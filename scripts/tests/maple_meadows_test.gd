# maple_meadows_test.gd: headless. Maple Meadows as a driving map: every street of the plan is there and clear, a bot
# drives a whole day's deliveries on the dirt, takes every jump, and the daily route keeps the two boroughs apart.
# Run: godot --headless --path <project> --script res://scripts/tests/maple_meadows_test.gd
extends SceneTree

const FAST := 4                     # run the clock this much faster, with the physics step unchanged
var _fails := 0
var _map = null
var _roads : AStar2D = null

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

## The car's first menu always lets you pick either borough.
func _press_on(door, words: String) -> bool:
	await process_frame
	var b : Array = door.find_children("*", "Button", true, false).filter(func(x): return x.text.contains(words) and not x.is_queued_for_deletion())
	if b.size() == 1:
		b[0].pressed.emit()
		await process_frame
	return b.size() == 1

func _child(door, file: String) -> Node:
	for c in door.get_children():
		if not c.is_queued_for_deletion() and c.get_script() and str(c.get_script().resource_path).ends_with(file):
			return c
	return null

## Either borough, any day: pick a car, then drive.
func _both_places(door, when: String) -> void:
	var dr = root.get_node("DeliveryRoutes")
	for place in [["Maple Meadows", "res://scenes/maple_meadows.tscn"], ["The Heights", "res://scenes/heights2.tscn"]]:
		door._hide_menu()
		await process_frame
		door._open_menu()
		door.went = ""
		for b in door.find_children("*", "Button", true, false):
			if b.text == place[0]:
				b.pressed.emit()
				break
		await _press_on(door, "Just drive")
		var cs = _child(door, "car_select_screen.gd")
		_check(cs != null and door.went == "", "%s, %s asks which car first" % [when, place[0]])
		if cs:
			cs._show_car(1)
			cs._take.pressed.emit()
			await process_frame
		_check(door.went == place[1] and dr.van_vehicle == 1 and not paused, "and then drives there in it")

## The whole way down for a borough: orders, route, car, load, drive. Leaves the car packed with one piece.
func _down_the_path(door) -> void:
	var dr = root.get_node("DeliveryRoutes")
	door._open_menu()
	door._open_borough(door.BOROUGHS[0])
	_check(await _press_on(door, "Ask around for orders"), "with nothing booked, you can ask around")
	var open : Array = dr.plan_stops(true)
	_check(open.size() >= 2 and open.all(func(s): return dr.map_of(s["name"]) == "mm"), "which gets you %d farm stops" % open.size())
	_check(dr.ask_for_orders("mm") == 0, "once a day")
	_check(await _press_on(door, "Start today's deliveries"), "then the deliveries start")
	var tv = _child(door, "ticket_viewer.gd")
	_check(tv != null, "with the orders")
	if tv == null:
		return
	tv.next.emit()
	tv.queue_free()
	await process_frame
	var ro = _child(door, "route_order_overlay.gd")
	_check(ro != null, "then the route")
	if ro == null:
		return
	ro.finished.emit(open)
	ro.queue_free()
	await process_frame
	var cs = _child(door, "car_select_screen.gd")
	_check(cs != null, "then the car")
	if cs == null:
		return
	cs._take.pressed.emit()
	await process_frame
	var ov = _child(door, "pallet_pack_overlay.gd")
	_check(ov != null, "then loading it")
	if ov:
		ov.queue_free()
	await process_frame

func _script(src: String) -> GDScript:
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	return s

func _drive(gas: float, steer: float) -> void:
	for a in ["gas", "brake", "move_left", "move_right"]:
		Input.action_release(a)
	if gas > 0.0:
		Input.action_press("gas", gas)
	elif gas < 0.0:
		Input.action_press("brake", -gas)
	if steer < 0.0:
		Input.action_press("move_left", -steer)
	elif steer > 0.0:
		Input.action_press("move_right", steer)

func _ticks(n: int) -> void:
	for i in n:
		await physics_frame

## Every street joined up, for finding a way from one place to another.
func _join_roads() -> void:
	_roads = AStar2D.new()
	var all := []
	for w in _map.ways:
		var ids := []
		for p in w["line"]:
			ids.append(_roads.get_available_point_id())
			_roads.add_point(ids.back(), p)
			if ids.size() > 1:
				_roads.connect_points(ids[-1], ids[-2])
		all.append(ids)
	for i in all.size():
		for k in range(i + 1, all.size()):
			for a in all[i]:
				for b in all[k]:
					if _roads.get_point_position(a).distance_to(_roads.get_point_position(b)) < 5.0:
						_roads.connect_points(a, b)
			for pair in [[all[i], all[k]], [all[k], all[i]]]:            # and where one ends at another
				for a in [pair[0][0], pair[0][-1]]:
					for b in pair[1]:
						if _roads.get_point_position(a).distance_to(_roads.get_point_position(b)) < 11.0:
							_roads.connect_points(a, b)

func _way_to(to: Vector2) -> PackedVector2Array:
	var from := Vector2(_map._van.position.x, _map._van.position.z)
	var way := _roads.get_point_path(_roads.get_closest_point(from), _roads.get_closest_point(to))
	way.append(to)
	return way

## Drive along `way` and stop at its end. Returns [got there, seconds, share of the time on grass].
func _follow(way: PackedVector2Array, stop: bool = true, top: float = 19.0) -> Array:
	var at := 0
	var t := 0
	var off := 0
	var stuck := 0
	while t < 60 * 200:
		t += 1
		var van = _map._van
		var here := Vector2(van.position.x, van.position.z)
		while at < way.size() - 1 and here.distance_to(way[at]) < 7.0 + Vector2(van.velocity.x, van.velocity.z).length() * 0.45:
			at += 1
		var left := here.distance_to(way[way.size() - 1])
		var speed : float = Vector2(van.velocity.x, van.velocity.z).length()
		if at >= way.size() - 1 and left < (6.0 if stop else 9.0):
			if not stop or speed < 1.5:
				_drive(0.0, 0.0)
				return [true, t / 60.0, float(off) / t]
			_drive(-0.6 if speed > 3.0 else 0.0, 0.0)
			van.velocity *= 0.97                      # it only has to stop, not to park well
			await physics_frame
			continue
		var fwd : Vector3 = -van.global_transform.basis.z
		var turn : float = Vector2(fwd.x, fwd.z).angle_to(way[at] - here)
		var want : float = minf(top - (top - 6.0) * minf(absf(turn) * 1.3, 1.0), maxf(5.0, left * 0.45) if stop else 99.0)
		_drive(1.0 if speed < want else (-0.4 if speed > want + 3.0 else 0.0), clampf(turn * 2.2, -1.0, 1.0))
		off += int(van.on_grass)
		stuck = stuck + 1 if speed < 0.7 else 0
		if stuck > 240:
			print("  stuck at ", here, " going for ", way[at])
			return [false, t / 60.0, float(off) / t]
		await physics_frame
	return [false, t / 60.0, float(off) / t]

## Real hills, no road too steep, nothing floating or buried, and every car gets up the steepest climb from standing.
func _hills() -> void:
	print("- the hills -")
	var land = _map.land
	var low := INF
	var high := -INF
	var steep := []                                    # [how steep, where, which way is up, whose road]
	for w in _map.ways:
		var line : PackedVector2Array = w["line"]
		for i in line.size() - 1:
			var h : float = land.height(line[i])
			low = minf(low, h)
			high = maxf(high, h)
			var way := (line[i + 1] - line[i]).normalized()
			var up : float = land.lean(line[i]).dot(way)
			steep.append([absf(up), line[i], way * signf(up), w["name"]])
	steep.sort_custom(func(a, b): return a[0] > b[0])
	_check(high - low > 20.0, "the roads climb %d m from the lowest to the highest" % (high - low))
	_check(steep[0][0] < 0.22, "the steepest is %s, %d in 100" % [steep[0][3], steep[0][0] * 100])
	var off := []
	for b in land.buildings:
		if b.mesh in [land.parts["Peak"], land.parts["Hill"], land.parts["RangeA"], land.parts["RangeB"], land.parts["RangeC"]]:
			continue                                   # these are the scenery round the edge
		var box : AABB = b.mesh.get_aabb()
		for x in 3:
			for z in 3:
				var c : Vector3 = b.global_transform * Vector3(box.position.x + box.size.x * x / 2.0, 0, box.position.z + box.size.z * z / 2.0)
				if absf(land.height(Vector2(c.x, c.z)) - c.y) > 0.2:
					off.append("%s by %.1f m" % [c.round(), land.height(Vector2(c.x, c.z)) - c.y])
	_check(land.buildings.size() > 40 and off.is_empty(), "all %d buildings stand level on the ground %s" % [land.buildings.size(), str(off.slice(0, 5))])
	var wet := 0.0
	for w in _map._b["land"]["water"]:
		for p in BoroughMap.smooth(BoroughMap.points(w)):
			wet = maxf(wet, absf(land.height(p)))
	_check(wet < 0.1, "the creeks run level")
	var space = _map.get_world_3d().direct_space_state
	var wrong := 0
	for i in range(0, steep.size(), 7):                # what cars drive on is the ground everything was put down on
		var p : Vector2 = steep[i][1]
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, land.height(p) + 0.5, p.y), Vector3(p.x, land.height(p) - 0.5, p.y), 1, [_map._van.get_rid()])
		var hit : Dictionary = space.intersect_ray(q)
		if absf(p.x) < 796 and absf(p.y) < 496 and (hit.is_empty() or absf(hit["position"].y - land.height(p)) > 0.05):
			wrong += 1 if hit.is_empty() or not hit["collider"].name.begins_with("Mound") else 0
	_check(wrong == 0, "the roads are where the ground is (%d wrong)" % wrong)
	var ghosts := []                                   # scenery you'd drive straight through must be out of reach
	for b in land.buildings:
		if b.mesh != land.parts["CoveredBridge"] and b.mesh != land.parts["FootBridge"] and b.find_children("*", "StaticBody3D", true, false).is_empty():
			for v in b.mesh.get_faces():
				var p : Vector3 = b.global_transform * v
				if absf(p.x) < _map.SIZE.x and absf(p.z) < _map.SIZE.y:
					ghosts.append(b.position.round())
					break
	_check(ghosts.is_empty(), "no hill you can drive through is inside the map %s" % str(ghosts))
	var gaps := []
	for i in 400:                                      # and the way out is shut all the way round
		var a := Vector2.from_angle(i * TAU / 400.0)
		var k := minf(_map.SIZE.x / maxf(absf(a.x), 0.001), _map.SIZE.y / maxf(absf(a.y), 0.001))
		var from := a * (k - 14.0)
		var to := a * (k + 14.0)
		var y : float = land.height(a * k) + 1.0
		var q := PhysicsRayQueryParameters3D.create(Vector3(from.x, y, from.y), Vector3(to.x, y, to.y))
		q.hit_from_inside = true
		if space.intersect_ray(q).is_empty():
			gaps.append((a * k).round())
	_check(gaps.is_empty(), "the edge stops you all the way round %s" % str(gaps.slice(0, 5)))
	var was : int = _map._vehicle_index
	var slow := []
	var slowest := INF
	for i in _map.VDB.all_types().size():
		_map._vehicle_index = i
		var at : Vector2 = steep[0][1] - steep[0][2] * 6.0
		_map._spawn_van(Vector3(at.x, 0, at.y), atan2(-steep[0][2].x, -steep[0][2].y))
		await _ticks(40)
		var from : float = _map._van.position.y
		_drive(1.0, 0.0)
		await _ticks(240)
		var speed : float = Vector2(_map._van.velocity.x, _map._van.velocity.z).length()
		slowest = minf(slowest, speed)
		if _map._van.position.y < from + 1.5 or speed < 6.0:
			slow.append("%s %.1f m, %d m/s" % [_map.VDB.at(i).display_name, _map._van.position.y - from, speed])
	_drive(0.0, 0.0)
	_check(slow.is_empty(), "every car climbs it from a standstill, the slowest doing %d mph after 4 seconds %s" % [slowest * 2.24, str(slow)])
	_map._vehicle_index = was
	_map._spawn_van()
	await _ticks(20)

func _run() -> void:
	await process_frame
	root.get_node("DeliveryRoutes").owned_cars = load("res://scripts/data/delivery_vehicle_database.gd").all_types().map(func(v): return v.display_name)
	var dr = root.get_node("DeliveryRoutes")
	var tm = root.get_node("TimeManager")
	while tm.day_of_week() != 4:                      # Friday, a farm day
		tm.day += 1
	dr.stops.clear()
	dr.nh_last_built = -999
	dr.ensure_nh_today()
	Engine.time_scale = FAST
	Engine.physics_ticks_per_second *= FAST
	Engine.max_physics_steps_per_frame = 64

	print("- two boroughs, one day -")
	dr.daily_map = "nh"
	var city : Array = dr.todays_book_stops(true).map(func(s): return s["name"])
	dr.daily_map = "mm"
	var farm : Array = dr.todays_book_stops(true)
	var names : Array = farm.map(func(s): return s["name"])
	_check(city == ["Mama Rosa's"], "The Heights has its own stops (%s)" % ", ".join(city))
	_check(names == ["Feed Co-op", "The Harvest Stand", "Barn Again Brewing"], "and Maple Meadows has its own (%s)" % ", ".join(names))
	dr.mark_loaded(true)
	dr.daily_map = "nh"
	_check(dr.todays_book_stops(true).all(func(s): return s["status"] == "pending"), "loading for the farms doesn't load the city's stops")
	for s in farm:
		var t : Dictionary = dr._truck_entry(str(s["beer"]))
		t["cases"] += int(s["cases"])
		t["can_cases"] = int(t.get("can_cases", 0)) + int(s["cases"])
		t["bbl"] += float(s["bbl"])
	for nm in dr.NH_ACCOUNTS:
		_check(not dr.nh_stop_info(nm).is_empty() or dr.map_of(nm) == "nh", "%s is on its map" % nm) if dr.map_of(nm) == "mm" else null

	print("- at the car -")
	dr.van_pallets = [{"items": [{}]}]                 # something is strapped down, so the farm run is ready to go
	var door = _script("extends 'res://scripts/logistics/car_door.gd'\nvar went := ''\nfunc _go(path):\n\twent = path").new()
	root.add_child(door)
	door._open_menu()
	await process_frame
	var words := "\n".join(door.find_children("*", "Label", true, false).map(func(l): return l.text))
	var drives : Array = door.find_children("*", "Button", true, false).filter(func(b): return b.text == "🚚 Drive the route")
	_check(words.contains("The Heights 2.0 — 1 stop") and words.contains("Maple Meadows — 3 stops"), "the car offers both routes")
	_check(drives.size() == 1, "only the loaded one is ready to drive")
	if drives.size() == 1:
		drives[0].pressed.emit()
		_check(door.went == "res://scenes/maple_meadows.tscn", "and it drives to Maple Meadows")
	await _both_places(door, "with orders waiting")
	var today : Array = dr.stops
	dr.stops = []                                      # built for today already, so nothing comes back
	await _both_places(door, "with no orders")
	print("- a day with nothing booked -")
	dr.van_loose = {"Pale Never Fails": {"can_case_full": 2}}
	await _down_the_path(door)
	var rel : float = dr._nh_account("Feed Co-op")["relationship"]
	dr._nh_nightly(4, [])
	_check(is_equal_approx(dr._nh_account("Feed Co-op")["relationship"], rel), "and nobody minds if you never turn up")
	dr.van_loose = {}
	dr.van_vehicle = 0
	dr.nh_last_built = tm.total_day_count()
	door._hide_menu()
	dr.stops = today
	door._take_in_hand("mm")
	_check(dr.order_tickets(true).size() == 3, "its orders, route and load screens are about the farms")
	door._close()
	door.queue_free()
	dr.van_pallets = []
	await process_frame

	print("- the map -")
	_map = load("res://scenes/maple_meadows.tscn").instantiate()
	root.add_child(_map)
	current_scene = _map
	await _ticks(20)
	if _map.get("ways") == null:
		quit(1)
		return
	_check(dr.daily_map == "mm", "driving here puts this borough's route in hand")
	_join_roads()
	var blocked := []
	var space = _map.get_world_3d().direct_space_state
	for w in _map.ways:
		for p in w["line"]:
			if _map.surface_at(p) == "":
				blocked.append("%s has no road at %s" % [w["name"], p])
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = SphereShape3D.new()
			q.shape.radius = 1.5
			q.transform.origin = Vector3(p.x, _map.land.height(p) + 2.0, p.y)
			q.exclude = [_map._van.get_rid()]
			for hit in space.intersect_shape(q):
				if hit["collider"].is_in_group("wall") and absf(p.x) < 792 and absf(p.y) < 492:      # they end at the fence
					blocked.append("%s is blocked at %s" % [w["name"], p])
	_check(blocked.is_empty(), "every street and shortcut is there and clear %s" % str(blocked.slice(0, 6)))
	var yard : PackedVector2Array = _map._yard
	_check(_map.ways.all(func(w): return Array(w["line"]).all(func(p): return not Geometry2D.is_point_in_polygon(p, yard))),
		"no road runs between the brewery, the cave and the forest")
	var ground := {}
	for w in _map.ways:
		for p in w["line"]:
			ground[_map.surface_at(p)] = true
	_check(["dirt", "gravel", "mud", "water"].all(func(k): return ground.has(k)), "it has dirt, gravel, mud and water to drive on")

	await _hills()

	print("- the deliveries -")
	var money0 : float = root.get_node("EconomyManager").money
	var driver = _map.get_node("NhRouteDriver")
	var route := []
	for s in farm:
		var to : Vector3 = driver._curbs[s["name"]]
		var way := _way_to(Vector2(to.x, to.z))
		var got : Array = await _follow(way)
		await _ticks(10)
		route.append("%s %d s" % [s["name"], got[1]])
		_check(got[0] and s["status"] == "delivered", "%s: driven there in %d s, %d%% on grass, and %s" % [s["name"], got[1], got[2] * 100, s["status"]])
		_check(got[2] < 0.25, "the way to %s can be followed" % s["name"])
	_check(root.get_node("EconomyManager").money > money0, "the farms paid ($%.0f)" % (root.get_node("EconomyManager").money - money0))
	_check(dr.nh_total_delivered("mm") == 3 and dr.nh_total_delivered() == 0, "they count for Maple Meadows, not The Heights")
	var card = driver.get_node_or_null("DeliveriesDoneCard")
	_check(card != null, "the last one opens the Deliveries done card")
	if card:
		_check(card.summary(dr, true)["shops"].all(func(s): return dr.map_of(s["name"]) == "mm"), "which lists the farms close to buying")
		card.close()
		await process_frame
	paused = false

	print("- the jumps -")
	for j in _map._b["jumps"]:
		var a := Vector2(j["from"][0], j["from"][1])
		var b := Vector2(j["to"][0], j["to"][1])
		var road : PackedVector2Array = _map.ways.filter(func(w): return w["name"] == j["road"])[0]["line"]
		for pair in [[a, b], [b, a]]:
			var dir : Vector2 = (pair[1] - pair[0]).normalized()
			_map._spawn_van(Vector3(pair[0].x - dir.x * 14.0, 0, pair[0].y - dir.y * 14.0), atan2(-dir.x, -dir.y))
			await _ticks(12)
			var van = _map._van
			van.velocity = Vector3(dir.x, 0, dir.y) * 21.0
			var far := [0.0]
			var up := [Vector2.INF]
			van.jumped.connect(func(): up[0] = Vector2(van.position.x, van.position.z))
			van.landed.connect(func(_air): if far[0] == 0.0 and up[0] != Vector2.INF: far[0] = up[0].distance_to(Vector2(van.position.x, van.position.z)))
			for i in 200:
				var here := Vector2(van.position.x, van.position.z)
				var fwd : Vector3 = -van.global_transform.basis.z
				_drive(1.0, clampf(Vector2(fwd.x, fwd.z).angle_to(pair[1] + dir * 10.0 - here) * 2.0, -1.0, 1.0) if here.distance_to(pair[1]) > 8.0 else 0.0)
				await physics_frame
				if far[0] > 0.0:
					break
			_drive(0.0, 0.0)
			_check(far[0] > 14.0, "%s, leaving at %s: %d m through the air" % [j["name"], pair[0], far[0]])

	print("- back on the road -")
	_map._van.position = Vector3(-215, 1, 180)
	_map._reset_van()
	_check(_map.surface_at(Vector2(_map._van.position.x, _map._van.position.z)) != "", "R / Y puts the car on the nearest road")
	print("MAPLE MEADOWS: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)
