# cave_art_test.gd — the cave's pictures: every kind of ground and every mineral has
# its art, the ground picture agrees with the squares you collide with, and the hill
# outside leaves the way from the bridge to the cave's mouth open.
# Run:  godot --headless --path . -s res://scripts/tests/cave_art_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CAVEART] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	await process_frame
	var art = load("res://scripts/cave/cave_art.gd")
	var cs = root.get_node("/root/CaveState")
	var lr = root.get_node("/root/LessonRunner")
	lr.completed["theo_mythical_still"] = true
	lr.completed["theo_still_howto"] = true
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})

	_check(art.TILES.size() == art.K_WATER + 1, "one ground tile per kind")
	var missing := []
	for n in art.TILES:
		if not ResourceLoader.exists(art.GROUND_DIR + n + ".png"):
			missing.append(n)
	for n in art.LIFT.keys() + ["beam", "rail", "mouth_frame", "pool", "spring_pool", "stones_0", "stones_1", "stones_2"]:
		if not ResourceLoader.exists(art.PROP_DIR + n + ".png"):
			missing.append(n)
	_check(missing.is_empty(), "every ground tile and prop is there (missing: %s)" % str(missing))

	change_scene_to_file("res://scenes/cave.tscn")
	for i in 20:
		await process_frame
	var cave = current_scene
	var no_ore := []
	for v in cave.ORE_SPOT_COLORS:
		if art.ore_tex(v) == null:
			no_ore.append(v)
	_check(no_ore.is_empty(), "every mineral has a picture (missing: %s)" % str(no_ore))
	# rock in the picture = rock you bump into, over the whole floor
	var wrong := 0
	var squares := 0
	var r: Rect2i = cs.floor_rect(cs.ENTRY_ROW)
	for col in range(r.position.x, r.end.x):
		for depth in range(r.position.y, r.end.y):
			var uv: Vector2i = cave._uv_of(Vector3i(col, cs.ENTRY_ROW, depth))
			var td = cave._layer.get_cell_tile_data(uv)
			var blocks: bool = td != null and td.get_collision_polygons_count(0) > 0
			var kind: int = cave._ground.kind_at(uv)
			squares += 1
			if blocks != (kind < art.K_FLOOR or kind == art.K_WATER):
				wrong += 1
	_check(squares > 1000 and wrong == 0, "the ground picture matches the walls (%d squares, %d wrong)" % [squares, wrong])
	# digging a square opens it in the picture too
	var rock := Vector3i(-1, -1, -1)
	for col in range(r.position.x + 5, r.end.x - 1):
		if rock.x < 0 and int(cs.get_cell(col, cs.ENTRY_ROW, r.position.y + 5).get("state", 1)) == 0:
			rock = Vector3i(col, cs.ENTRY_ROW, r.position.y + 5)
	cs.force_hollow(rock)
	cs.cell_changed.emit(rock.x, rock.y, rock.z)
	await process_frame
	_check(cave._ground.kind_at(cave._uv_of(rock)) >= art.K_FLOOR, "a dug square shows as floor")

	# outside: walk from the bridge into the mouth
	change_scene_to_file("res://scenes/outside.tscn")
	for i in 20:
		await process_frame
	var space: PhysicsDirectSpaceState2D = root.world_2d.direct_space_state
	var player = current_scene.find_child("Player", true, false)
	var body := RectangleShape2D.new()
	body.size = Vector2(28, 28)
	var stuck := []
	for x in range(4060, 4180, 10):
		var q := PhysicsShapeQueryParameters2D.new()
		q.shape = body
		q.transform = Transform2D(0.0, Vector2(x, 725))
		q.collision_mask = player.collision_mask   # the forklift has a gate of its own here
		q.exclude = [player.get_rid()]
		for hit in space.intersect_shape(q):
			stuck.append("%d: %s" % [x, hit.collider.name])
	_check(stuck.is_empty(), "nothing blocks the bridge to the cave door (%s)" % str(stuck))
	var p := PhysicsPointQueryParameters2D.new()
	p.position = Vector2(4700, 300)
	_check(not space.intersect_point(p).is_empty(), "you can't walk up onto the hill")
	# the creek and the bridge: the flat ones are gone, and the upgrade shows
	var world = current_scene.get_node("World")
	var flat := []
	for n in world.get_node("Creek").OLD:
		if world.get_node(n).visible:
			flat.append(n)
	_check(flat.is_empty(), "the flat creek and bridge are hidden (%s)" % str(flat))
	_check(world.get_node("Creek/Water") != null and world.get_node("Creek/Banks") != null, "the creek has water and banks")
	var bridge = world.get_node("Creek/BridgeWood")
	_check(bridge.texture.resource_path.ends_with("bridge_wood.png"), "the old bridge is wood")
	var cf = root.get_node("/root/CaveFreight")
	cf.bridge_upgraded = true
	cf._refresh_bridge()
	_check(bridge.texture.resource_path.ends_with("bridge_steel.png"), "the upgraded bridge is steel")
	print("[CAVEART] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
