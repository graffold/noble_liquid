# tank_layouts_test.gd — user 12-28: "create a brewery layout with 30+ fv, with different
# sizes … so player can walk between and interact with the tanks on that row. Try different
# layouts that players might do". For each floor in _tank_layouts.gd:
#   1. every tank goes down through the real placing code,
#   2. the real player body is walked everywhere it can get to (physics, 8 px steps),
#   3. at every tank she can reach she looks at it and presses E: ITS menu must open.
# Run: godot --headless --path <project> --script res://scripts/tests/tank_layouts_test.gd [-- layout …]
extends SceneTree

const STEP := 8.0
var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_go()

func _go() -> void:
	await process_frame
	var L = load("res://scripts/tests/_tank_layouts.gd")
	var only := OS.get_cmdline_user_args()
	for which in L.NAMES:
		if only.is_empty() or which in only:
			await _one(L, which)
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _one(L, which: String) -> void:
	print("— %s —" % which)
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for i in 40:
		await process_frame
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	var brewery := scene.find_child("Brewery", true, false)
	L.clear_hall(brewery)
	await process_frame
	var built: Dictionary = L.build(which, brewery, root.get_node("VesselMoveManager"))
	var tanks: Array = built["tanks"]
	_check(built["refused"].is_empty(), "the game lets you put all %d tanks down %s" % [tanks.size(), built["refused"]])
	_check(tanks.size() >= 30, "30+ fermentors on one floor")
	var player: CharacterBody2D = scene.find_child("Player", true, false)
	player.set_physics_process(false)
	for i in 4:
		await physics_frame
	var spots := _walk_everywhere(player, Vector2(560, 1130))
	var shut_in := 0
	var wrong: Array = []
	var fronts := 0
	var floor_tanks := 0
	for t in tanks:
		if t.stack_below() != null:
			continue
		floor_tanks += 1
		var best = _spot_facing(t, spots)
		if best == null:
			shut_in += 1
			continue
		if best["front"]:
			fronts += 1
		var got := await _press_e(player, best["at"], best["dir"], t)
		if got != "":
			wrong.append(got)
	_check(wrong.is_empty(), "looking at a tank and pressing E opens that tank %s" % [wrong])
	if which == "messy":
		_check(shut_in <= 3, "dropped any old way, she still gets to nearly all of them (%d of %d shut in)" % [shut_in, floor_tanks])
	else:
		_check(shut_in == 0, "she can walk to every one of the %d on the floor (%d shut in)" % [floor_tanks, shut_in])
		_check(fronts == floor_tanks, "…and round to its front (%d of %d)" % [fronts, floor_tanks])
	current_scene = null
	scene.free()
	await process_frame

## Every spot the player's own body can get to from `start`.
func _walk_everywhere(player: CharacterBody2D, start: Vector2) -> Dictionary:
	var seen := {Vector2i.ZERO: start}
	var todo: Array = [Vector2i.ZERO]
	var steps := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		var at := start + Vector2(c) * STEP
		for d: Vector2i in steps:
			var n := c + d
			var to := start + Vector2(n) * STEP
			if seen.has(n) or to.x < 20 or to.x > 1100 or to.y < 260 or to.y > 1190:
				continue
			if player.test_move(Transform2D(0.0, at), Vector2(d) * STEP):
				continue
			seen[n] = to
			todo.append(n)
	return seen

## A reachable spot right beside the tank, in front of it if there is one.
func _spot_facing(t, spots: Dictionary):
	var r: Rect2 = t.footprint_rect_global()
	var best = null
	var best_d := INF
	for at: Vector2 in spots.values():
		var feet := at + Vector2(0, 19)
		var near := feet.clamp(r.position, r.end)
		var d := feet.distance_to(near)
		if d > 26.0 or d < 1.0:
			continue
		var front: bool = feet.y > r.end.y if t.facing == "south" else feet.y < r.position.y
		if front and (feet.x < r.position.x or feet.x > r.end.x):
			front = false
		var score := d + absf(feet.x - r.get_center().x) * 0.5 + (0.0 if front else 500.0)
		if score < best_d:
			best_d = score
			best = {"at": at, "dir": (near - feet).normalized(), "front": front}
	return best

## "" when E opened this tank's own menu (or, for a rack, the picker listing it).
func _press_e(player: Node2D, at: Vector2, dir: Vector2, t) -> String:
	player.global_position = at
	for i in 3:
		await physics_frame
	root.get_node("PlayerMover").last_facing = dir
	var ev := InputEventAction.new()
	ev.action = "interact"
	ev.pressed = true
	root.get_node("VesselInteractionManager")._input(ev)
	var want: String = t.get_display_name()
	var stacked: bool = t.stack_members().size() > 1
	var found := ""
	for c in root.find_children("*", "CanvasLayer", true, false):
		if not (String(c.name).begins_with("FermentorMenu") or String(c.name).begins_with("VesselPicker") \
				or String(c.name).contains("Stack")):
			continue
		for l in c.find_children("*", "", true, false):
			if (l is Label or l is Button) and String(l.text) != "":
				found += String(l.text) + "|"
		c.free()
	root.get_node("VesselInteractionManager")._picker_open = false
	root.get_node("MenuStack")._depth = 0
	paused = false
	for w in root.find_children("*", "Node2D", true, false):       # the "this tank" glow goes with its menu
		if w.get_script() != null and String(w.get_script().resource_path).ends_with("world_pick_highlight.gd"):
			w.free()
	if found.contains(want) or (stacked and found.contains("Bottom")):
		return ""
	return "%s at %s looking %s got '%s'" % [want, at, dir, found.left(60)]
