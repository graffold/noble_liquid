extends SceneTree
# Probe (12-11): can the player walk up to the taproom's OPEN/CLOSED bar sign?
# Prints the sign's world spot, tap 1's spot, and how close the player gets.
func _initialize() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	for i in 40:
		await process_frame
	var sc := current_scene
	var sign := sc.get_node_or_null("World/Taproom/BarSign") as Node2D
	var t1 := sc.get_node_or_null("World/Taproom/TapHandle1") as Node2D
	var pl := get_first_node_in_group("player") as CharacterBody2D
	print("sign world ", sign.global_position, " local ", sign.position)
	print("tap1 world ", t1.global_position, " local ", t1.position)
	# bodies near the sign
	var space := pl.get_world_2d().direct_space_state
	for r in [40.0, 70.0, 100.0]:
		var q := PhysicsShapeQueryParameters2D.new()
		var cs := CircleShape2D.new()
		cs.radius = r
		q.shape = cs
		q.transform = Transform2D(0.0, sign.global_position)
		q.collision_mask = pl.collision_mask
		var hits := space.intersect_shape(q, 32)
		var names: Array = []
		for h in hits:
			var c: Node = h["collider"]
			names.append(str(sc.get_path_to(c)))
		print("r=", r, " bodies: ", names)
	# Start the player well into the room (west of the sign) and walk toward it.
	for start_off in [Vector2(-160, 0), Vector2(-160, 40), Vector2(-160, -20), Vector2(-120, 60)]:
		pl.global_position = sign.global_position + start_off
		await physics_frame
		for k in 120:
			var d: Vector2 = sign.global_position - pl.global_position
			if d.length() < 4.0:
				break
			pl.velocity = d.normalized() * 160.0
			pl.move_and_slide()
			await physics_frame
		var col := pl.get_last_slide_collision()
		print("from ", start_off, " → stop ", pl.global_position, " dist ", pl.global_position.distance_to(sign.global_position),
			" blocked by ", (str(sc.get_path_to(col.get_collider())) if col else "-"))
	for k in 4:
		await physics_frame
	print("sign overlaps player: ", (sign as Area2D).get_overlapping_bodies().has(pl), " bodies=", (sign as Area2D).get_overlapping_bodies(), " pl.layer=", pl.collision_layer, " sign.mask=", (sign as Area2D).collision_mask, " monitoring=", (sign as Area2D).monitoring, " plpos=", pl.global_position, " near=", sign.get("_player_nearby"))
	var qa := PhysicsPointQueryParameters2D.new()
	qa.position = pl.global_position + Vector2(10, 0)
	qa.collide_with_areas = true
	qa.collide_with_bodies = false
	qa.collision_mask = 0xFFFFFFFF
	var ah: Array = []
	for h in space.intersect_point(qa, 16):
		ah.append(str(sc.get_path_to(h["collider"])))
	print("areas at player: ", ah)
	var sc_col := sign.get_node("Col") as CollisionShape2D
	print("sign col xf ", sc_col.global_transform, " shape ", sc_col.shape.get_rect(), " disabled ", sc_col.disabled, " sign vis ", sign.visible, " proc ", sign.process_mode)
	for c in pl.get_children():
		if c is CollisionShape2D: print("pl shape ", c.shape, " ", c.position, " ", c.shape.get_rect() if c.shape else "")
	quit()
