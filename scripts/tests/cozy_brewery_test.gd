# cozy_brewery_test.gd — naming a new brewery "Test Cozy" (CozyBrewery): the game allows
# every tank where it is, the player can walk to each one and open its menu, and it is all
# still there after a save and load.
# Run: godot --headless --fixed-fps 60 --path <project> --script res://scripts/tests/cozy_brewery_test.gd
extends "res://scripts/tests/tank_layouts_test.gd"

func _go() -> void:
	await process_frame
	var ss := root.get_node("SaveSystem")
	ss.active_slot = -1
	await _open_brewery()
	_check(load("res://scripts/core/test_setup.gd").maybe_apply(self, "Test Cozy"), "\"Test Cozy\" is a test brewery name")
	var fvs := get_nodes_in_group("fermentor_tanks")
	var bbts := get_nodes_in_group("bright_tanks")
	# what the game won't allow stays parked far off the floor
	var kit: Array = load("res://scripts/core/cozy_brewery.gd").MOVED.keys().map(func(n): return current_scene.get_node("World/Brewery/" + n))
	var refused := (fvs + bbts + kit).filter(func(n): return n.global_position.x < 0).map(func(n): return n.name)
	_check(refused.is_empty(), "the game lets everything stand where it is %s" % [refused])
	_check(fvs.size() == 30 and bbts.size() == 4, "30 fermentors and 4 bright tanks (%d, %d)" % [fvs.size(), bbts.size()])
	var backs := fvs.filter(func(t): return t.facing == "north").size()
	_check(backs == 14 and fvs.any(func(t): return t.stack_below() != null), "back rows face away (%d), one rack" % backs)

	var player: CharacterBody2D = current_scene.find_child("Player", true, false)
	player.set_physics_process(false)
	for i in 4:
		await physics_frame
	var gear := get_nodes_in_group("cellar_gear").size()
	_check(gear == load("res://scripts/core/cozy_brewery.gd").GEAR.size() + 1, "all the gear is set out, and the supply rack (%d)" % gear)
	var spots := _walk_everywhere(player, Vector2(520, 600))
	var bad: Array = []
	for t in fvs:
		if t.stack_below() != null:
			continue
		var best = _spot_facing(t, spots)
		if best == null or not best["front"]:
			bad.append("can't get to the front of " + t.custom_name)
			continue
		var got := await _press_e(player, best["at"], best["dir"], t)
		if got != "":
			bad.append(got)
	for t in bbts:
		var r: Rect2 = t.footprint_rect_global()
		if not spots.values().any(func(at): return Rect2(r.position.x, r.end.y, r.size.x, 30).has_point(at + Vector2(0, 19))):
			bad.append("can't get to the front of " + t.custom_name)
	_check(bad.is_empty(), "she walks to the front of every tank and E opens it %s" % [bad])

	var before := _floor_plan()
	ss.active_slot = ss.BOT_SLOT              # the bots' own slot, never a player's
	ss.save_game()
	change_scene_to_file("res://scenes/title_screen.tscn")
	await process_frame
	await process_frame
	_check(ss.load_game(), "loads")
	await _open_brewery()
	ss.load_scene_data()
	for i in 10:
		await process_frame
	var after := _floor_plan()
	var lost: Array = before.keys().filter(func(k): return str(before[k]) != str(after.get(k)))
	_check(get_nodes_in_group("cellar_gear").size() == gear, "and the gear")
	_check(lost.is_empty() and after.size() == before.size(), "same floor after save and load %s" % [lost.map(func(k): return [k, before[k], after.get(k)])])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ss._slot_path(ss.BOT_SLOT)))
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _open_brewery() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	for i in 40:
		await process_frame
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false

## Name → where it stands, its size, way round and body colour; plus the floor.
func _floor_plan() -> Dictionary:
	var out := {"floor": root.get_node("SiteGrid").ifloor_color_str("brewery", Vector2i(3, 5))}
	for t in get_nodes_in_group("fermentor_tanks") + get_nodes_in_group("bright_tanks"):
		out[t.custom_name] = [t.global_position.round(), int(t.capacity_bbl), t.get("facing"), t.paint["body"]["c"]]
	return out
