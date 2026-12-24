# scene_reload_signals_test.gd — leaving the brewery and coming back must not leave the
# old room's art listening to the autoloads. A lambda connected in a STATIC function has
# no owner, so Godot never disconnects it: opening the taproom after a load crashed in
# the freed glass sink (12-24).
# Run:  Godot --headless --path . -s res://scripts/tests/scene_reload_signals_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[RELOAD] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	await process_frame
	root.get_node("/root/SaveSystem").active_slot = -1
	var tv = root.get_node("/root/TaproomView")
	var sg = root.get_node("/root/SiteGrid")
	var views: int = tv.view_swapped.get_connections().size()
	var grids: int = sg.changed.get_connections().size()
	for visit in 2:
		change_scene_to_file("res://scenes/main.tscn")
		await _frames(20)
		paused = false
		_check(current_scene.get_node_or_null("World/Taproom/Dishwasher/GlassSinkArt") != null, "visit %d: the glass sink is there" % (visit + 1))
		_check(tv.view_swapped.get_connections().size() > views, "visit %d: the room follows the view" % (visit + 1))
		if visit == 1:      # back in the brewery: turn the view, change the building
			var art := current_scene.get_node("World/Taproom/Dishwasher/GlassSinkArt") as Sprite2D
			var before := art.texture
			tv._swap(true)
			_check(art.texture != before, "the sink turns with the view")
			tv._swap(false)
			sg.changed.emit()
			await _frames(2)
			_check(not get_nodes_in_group("taproom_wood_floor").is_empty(), "the wood floor is still laid")
		var old := current_scene
		current_scene = null
		old.queue_free()
		await _frames(3)
		_check(tv.view_swapped.get_connections().size() == views, "visit %d: nothing left on TaproomView (%d, was %d)" % [visit + 1, tv.view_swapped.get_connections().size(), views])
		_check(sg.changed.get_connections().size() == grids, "visit %d: nothing left on SiteGrid (%d, was %d)" % [visit + 1, sg.changed.get_connections().size(), grids])
	print("[RELOAD] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail else 0)
