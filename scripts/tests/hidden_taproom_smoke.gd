# hidden_taproom_smoke.gd — the secret taproom clearings (HiddenTaproomSpots): big
# enough for a crowd, with logs + stumps to sit on.
# Checks: each has logs and stumps with real art, inside the clearing; the clearing +
# its ring keep off the trails and the water; no forest tree or wild plant grows on the
# seats; the player can walk in from outside to the middle; walking in finds it.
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
		_check(node.discovered, "%s: walking in finds it" % id)
	forest.queue_free()
	await process_frame
	print("[TAPSPOT] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(mini(fail, 1))
