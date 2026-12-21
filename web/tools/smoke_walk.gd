extends SceneTree
## Headless smoke: load the teaser, walk rooms, and confirm doors do not bounce.


func _initialize() -> void:
	var packed := load("res://scenes/brewery.tscn")
	if packed == null:
		push_error("missing brewery scene")
		quit(1)
		return
	var brewery: Node = packed.instantiate()
	root.add_child(brewery)
	await process_frame
	await process_frame
	var player: CharacterBody2D = brewery.get("_player")
	if player == null:
		push_error("player missing")
		quit(1)
		return
	brewery.set("_intro_open", false)
	brewery.call("_sync_input_lock")
	player.global_position = Vector2(480, 390)
	# Corner-slide past the mash tun: walk into the tun's lower-right jamb.
	player.global_position = Vector2(348, 292)
	player.call("set_touch_dir", Vector2(0, -1))
	var start := player.global_position
	for _i in 40:
		await physics_frame
	player.call("set_touch_dir", Vector2.ZERO)
	if player.global_position.distance_to(start) < 4.0:
		push_error("player snagged on mash tun corner")
		quit(1)
		return
	var hops := [
		["hall_cellar", "cellar"],
		["cellar_tap", "taproom"],
		["tap_garden", "garden"],
		["garden_tap", "taproom"],
		["tap_hall", "hall"],
		["hall_tap", "taproom"],
		["tap_cellar", "cellar"],
		["cellar_hall", "hall"],
	]
	for hop in hops:
		var door_id := str(hop[0])
		var door: Dictionary = brewery.DOORS[door_id]
		if str(brewery.get("_room")) != str(door["room"]):
			push_error("expected room %s before %s, got %s" % [door["room"], door_id, brewery.get("_room")])
			quit(1)
			return
		player.global_position = door["pos"] + Vector2(door["face"]) * -36.0
		brewery.set("_must_leave_door", "")
		brewery.set("_door_grace", 0.0)
		brewery.set("_near", door_id)
		brewery.call("_try_walk_door")
		var waited := 0
		while bool(brewery.get("_transitioning")) and waited < 180:
			await process_frame
			waited += 1
		if str(brewery.get("_room")) != str(hop[1]):
			push_error("door %s did not reach %s (now %s)" % [door_id, hop[1], brewery.get("_room")])
			quit(1)
			return
		if bool(brewery.get("_transitioning")):
			push_error("transition stuck after %s" % door_id)
			quit(1)
			return
		var back := str(door["back"])
		var door_pos: Vector2 = brewery.DOORS[back]["pos"]
		if player.global_position.distance_to(door_pos) < 80.0:
			push_error("return spawn too close to %s" % back)
			quit(1)
			return
		# Holding into the return mat must not bounce back during leave-door grace.
		brewery.set("_near", back)
		brewery.call("_try_walk_door")
		await process_frame
		if str(brewery.get("_room")) != str(hop[1]):
			push_error("bounced back through %s" % back)
			quit(1)
			return
	print("smoke_walk ok room=", brewery.get("_room"), " pos=", player.global_position)
	quit(0)
