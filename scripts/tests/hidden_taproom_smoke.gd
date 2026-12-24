# hidden_taproom_smoke.gd — the secret taproom clearings (HiddenTaproomSpots): big
# enough for a crowd, with logs + stumps to sit on.
# Checks: each has logs and stumps with real art, inside the clearing; the clearing +
# its ring keep off the trails and the water; no forest tree or wild plant grows on the
# seats; the player can walk in from outside to the middle (fridge set up or not);
# walking in finds it once, with the "perfect spot" menu. Then the whole loop: the OG's
# fridge, a trash can, cans + bottles, guests drinking while you're away, the counts,
# the rounds, carrying the empties home, and all of it surviving a save.
# Run:  Godot --headless --path . -s res://scripts/tests/hidden_taproom_smoke.gd
extends SceneTree

const STEP := 12.0

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[TAPSPOT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

## Flood out from the middle in steps the player's body fits through, until it's clear
## of the ring. True if there's a way.
func _way_in(player: CharacterBody2D, c: Vector2, out_r: float) -> bool:
	var seen := {Vector2i.ZERO: true}
	var todo: Array = [Vector2i.ZERO]
	while not todo.is_empty():
		var k: Vector2i = todo.pop_front()
		var at := c + Vector2(k) * STEP
		if at.distance_to(c) > out_r:
			return true
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = k + d
			if not seen.has(n) and not player.test_move(Transform2D(0.0, at), Vector2(d) * STEP):
				seen[n] = true
				todo.append(n)
	return false

func _run() -> void:
	for i in 3:
		await process_frame
	paused = false
	var S = load("res://scripts/forest/hidden_taproom_spots.gd")
	var ts = root.get_node("/root/TrailState")
	ts.reset()
	var forest: Node = load("res://scenes/forest.tscn").instantiate()
	root.add_child(forest)
	current_scene = forest
	for i in 5:
		await physics_frame
	var world := forest.get_node("World")
	var player := world.get_node("Player") as CharacterBody2D
	for id in S.SPOTS:
		var m: Dictionary = S.SPOTS[id]
		var c: Vector2 = m.pos
		var node = world.get_node_or_null("HiddenTaproom_%s" % id)
		_check(node != null, "%s: in the forest" % id)
		if node == null:
			continue
		var logs := 0
		var stumps := 0
		var good := true
		for s in m.seats:
			var key := str(s[0])
			logs += int(key.begins_with("log_"))
			stumps += int(key.begins_with("stump_"))
			var dir := "ground" if key.begins_with("log_") else "trees"
			good = good and ResourceLoader.exists("res://assets/forest/%s/%s.png" % [dir, key]) and (s[1] as Vector2).length() < float(m.clear_r)
		_check(logs >= 2 and stumps >= 1, "%s: %d logs + %d stumps to sit on" % [id, logs, stumps])
		_check(good, "%s: every seat has art and sits inside the clearing" % id)
		var gap := INF
		for t in Trails.TRAILS:
			gap = minf(gap, Trails.dist_to_polyline(c, Trails.TRAILS[t].path))
		_check(gap > float(m.conceal_r) + 40.0, "%s: the ring stays off the trail (%d px)" % [id, int(gap)])
		_check(not ForestGround.water_near(c, float(m.conceal_r)), "%s: not in the water" % id)
		var over := ""
		var life := world.get_node("ForestLife")
		for n in world.get_children() + life.get_children():
			if (n is TreeNode or n is RubberTreeNode or n is ForageNode or n is ForestPlantPatch) and not n.is_queued_for_deletion() \
					and (n as Node2D).position.distance_to(c) < float(m.clear_r):
				over = str(n.name)
		_check(over == "", "%s: nothing grows on the seats %s" % [id, over])
		_check(_way_in(player, c, float(m.conceal_r)), "%s: you can walk in to the middle" % id)
		_check(not node.discovered, "%s: hidden until you find it" % id)
		player.global_position = c
		for i in 4:
			await physics_frame
		_check(node.discovered and ts.is_found(id), "%s: walking in finds it" % id)
		_check(is_instance_valid(node.stop._menu) and node.stop._title() == "A perfect spot for a beer", "%s: ...and tells you what it could be" % id)
		node.stop._close()
		for i in 2:
			await process_frame
		paused = false
		ts.stops[id] = ts._new_stop(id)
		ts.stops[id]["trash_cans"] = 1
		ts.changed.emit()
		player.global_position = c + Vector2(0, 900)
		for i in 3:
			await physics_frame
		_check(_way_in(player, c, float(m.conceal_r)), "%s: still a way in with the fridge there" % id)
		ts.stops.erase(id)
		ts.changed.emit()
	var willow = world.get_node("HiddenTaproom_farm_willow").stop
	ts.connected["farm"] = true
	root.get_node("/root/EconomyManager").money = 5000.0
	player.global_position = willow.global_position
	await physics_frame
	willow.open_menu()
	willow._set_up(ts)
	willow._close()
	paused = false
	for i in 3:
		await physics_frame
	_check(ts.stops.has("farm_willow") and not player.test_move(player.global_transform, Vector2(0, 12)), "set up from the menu: the fridge doesn't trap you")
	_check(root.get_node("/root/ForestMapState").taproom_markers().size() == S.SPOTS.size(), "found ones are on your map")
	forest.queue_free()
	current_scene = null
	await process_frame
	_loop(ts)
	ts.reset()
	print("[TAPSPOT] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(mini(fail, 1))

## Set one up and leave: everything below happens with no forest loaded.
func _loop(ts) -> void:
	var id := "farm_willow"
	var econ = root.get_node("/root/EconomyManager")
	root.get_node("/root/WeatherManager").condition = 1
	econ.money = 5000.0
	ts.reset()
	ts.mark_found(id)
	_check(not ts.mark_found(id), "you only find it once")
	_check(ts.setup_offgrid(id).find("path") >= 0, "needs a path to the trail first")
	ts.connected["farm"] = true
	var m0: float = econ.money
	_check(ts.setup_offgrid(id) == "" and is_equal_approx(econ.money, m0 - Trails.OG_FRIDGE_PRICE), "the OG's fridge costs the parts, no logs needed")
	_check(is_equal_approx(ts.fridge_price("nat_pine_screen"), Trails.FRIDGE_PRICE), "he was only building one")
	_check(ts.add_trash_can(id) == "", "trash can set out")
	_check(ts.pack("Hazy", 1, 80.0, "bottle") == "" and ts.pack("Hazy", 1, 80.0) != "", "a case of bottles fills your arms")
	var r: Dictionary = ts.do_rounds("farm_creek")
	ts.stops["farm_creek"] = ts._new_stop("farm_creek")
	r = ts.do_rounds("farm_creek")
	_check(int(r.stocked) == 0 and ts.carried_cans() == 24, "no bottles in a bare trail fridge")
	ts.stops.erase("farm_creek")
	ts.do_rounds(id)
	ts.pack("Hazy", 2, 80.0)
	ts.do_rounds(id)
	_check(ts.fridge_cans(id) == 72 and ts.stop(id).fridge.size() == 2, "cans + bottles stocked (72)")
	var drank := 0
	for i in 3:
		ts._on_day_changed()
		drank += int(ts.stop(id).last_served)
	var s: Dictionary = ts.stop(id)
	_check(drank > 0 and ts.fridge_cans(id) == 72 - drank, "3 days away: %d people drank, %d beers left" % [drank, ts.fridge_cans(id)])
	_check(int(s.since.days) == 3 and int(s.since.drank) == drank and s.log.size() == 3 and int(s.served_total) == drank, "the counts add up")
	# a real save: through JSON, into a fresh game
	var saved: Dictionary = JSON.parse_string(JSON.stringify(ts.get_save_data()))
	ts.reset()
	_check(not ts.is_found(id) and ts.fridge_cans(id) == 0, "a new game hasn't found it")
	ts.load_save_data(saved)
	_check(ts.is_found(id) and ts.og_fridge_used and ts.fridge_cans(id) == 72 - drank and int(ts.stop(id).since.drank) == drank, "found, fridge and counts survive a save")
	var empties: int = int(ts.stop(id).trash) + int(ts.stop(id).litter)
	r = ts.do_rounds(id)
	_check(empties > 0 and ts.bagged == empties and int(ts.stop(id).trash) == 0 and float(r.cash) > 0.0, "rounds: $%d from the jar, %d empties bagged" % [int(r.cash), empties])
	_check(int(ts.stop(id).since.drank) == 0, "the since-last-visit count starts over")
	ts.bagged = Trails.TRASH_CARRY - 5
	ts.stops[id]["trash"] = 12
	r = ts.do_rounds(id)
	_check(ts.bagged == Trails.TRASH_CARRY and int(r.left) == 7 and int(ts.stop(id).trash) == 7, "full bags: the rest stays in the trash can")
	var m1: float = econ.money
	_check(ts.recycle_empties() > 0.0 and ts.bagged == 0 and econ.money > m1, "the brewery recycles them")
	ts.stops[id]["fridge"] = {}
	ts._on_day_changed()
	_check(int(ts.stop(id).since.missed) > 0, "an empty fridge lets people down")
	# an older save: a stop with none of the new counts
	ts.stops["farm_creek"] = {"spot": "farm_creek", "fridge": {"Old": {"cans": 40.0, "q": 70.0}}, "cash": 0.0, "trash_cans": 0, "trash": 0,
			"litter": 0, "ranger_known": false, "warm": false, "served_total": 5, "last_served": 0, "last_missed": 0}
	ts.simulate_spot_day("farm_creek", RandomNumberGenerator.new())
	_check(int(ts.stop("farm_creek").served_total) > 5, "old saves' fridges keep working")
