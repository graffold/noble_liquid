# tank_name_tag_test.gd — user 12-28: "only show name labels when you walk up". Tank names
# are hidden across the brewery; at a tank its name shows, readable, on that tank only (a
# rack shows all of its own).
# Run: godot --headless --path <project> --script res://scripts/tests/tank_name_tag_test.gd
extends "res://scripts/tests/tank_layouts_test.gd"

func _go() -> void:
	await process_frame
	root.get_node("SaveSystem").active_slot = -1
	change_scene_to_file("res://scenes/main.tscn")
	for i in 40:
		await process_frame
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	load("res://scripts/core/cozy_brewery.gd").build(self)
	var player: CharacterBody2D = current_scene.find_child("Player", true, false)
	player.set_physics_process(false)
	for i in 4:
		await physics_frame
	var spots := _walk_everywhere(player, Vector2(520, 600))
	await _stand(player, Vector2(560, 870), Vector2.DOWN)
	_check(_shown().is_empty(), "nobody near: no names %s" % [_shown()])
	var wrong: Array = []
	for t in get_nodes_in_group("fermentor_tanks"):
		if t.stack_below() != null:
			continue
		var best = _spot_facing(t, spots)
		await _stand(player, best["at"], best["dir"])
		var want: Array = t.stack_members().map(func(m): return m.custom_name)
		want.sort()
		if _shown() != want:
			wrong.append([want, _shown()])
		for m in t.stack_members():
			var r: Rect2 = m.get_node("Label").get_global_rect()
			if r.end.y > player.global_position.y - 28.0 or r.end.y < player.global_position.y - 120.0:
				wrong.append("%s's tag is not just over her head" % m.custom_name)
	for t in get_nodes_in_group("bright_tanks"):
		var r: Rect2 = t.footprint_rect_global()
		await _stand(player, Vector2(r.get_center().x, r.end.y - 8.0), Vector2.UP)
		if _shown() != [t.custom_name]:
			wrong.append([t.custom_name, _shown()])
	_check(wrong.is_empty(), "at each tank: its name, and only its name %s" % [wrong])
	await _stand(player, Vector2(560, 870), Vector2.DOWN)
	_check(_shown().is_empty(), "walk away and it's gone")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _stand(player: Node2D, at: Vector2, facing: Vector2) -> void:
	player.global_position = at
	root.get_node("PlayerMover").last_facing = facing
	for i in 3:
		await physics_frame
	for i in 600:                        # until the tags have finished fading
		await process_frame
		if _labels().all(func(l): return l.modulate.a == 0.0 or l.modulate.a == 1.0) and i > 3:
			break

func _labels() -> Array:
	return (get_nodes_in_group("fermentor_tanks") + get_nodes_in_group("bright_tanks")).map(func(t): return t.get_node("Label"))

func _shown() -> Array:
	var out := _labels().filter(func(l): return l.is_visible_in_tree()).map(func(l): return l.get_parent().custom_name)
	out.sort()
	return out
