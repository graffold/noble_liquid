# Windowed visual check: loads the brewery as a new game, starts Ron's Day 1
# lesson, and saves screenshots of the dialogue, a choice, the objective
# tracker and a bark to user://lesson_shots/. NOT headless (needs rendering).
# Run: Godot --path . -s res://scripts/tests/lesson_screenshots.gd
extends SceneTree

var shots := 0

func _init() -> void:
	_run.call_deferred()

func _shot(tag: String) -> void:
	await process_frame
	await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://lesson_shots")
	var path := "user://lesson_shots/%02d_%s.png" % [shots, tag]
	img.save_png(path)
	print("[SHOT] ", ProjectSettings.globalize_path(path))
	shots += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var gm = root.get_node("/root/GameManager")
	gm.is_new_game = true
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free(); root.get_node("/root/MenuStack").pop()
	await _frames(30)
	await _shot("brewery_ron_arrives")
	var lr = root.get_node("/root/LessonRunner")
	var pd = root.get_node("/root/PortraitDialogue")
	var ron = null
	for n in get_nodes_in_group("npc"):
		if NpcAppearances.canonical(String(n.npc_name)) == "Taproom Ron":
			ron = n
	if ron == null:
		print("[SHOT] Ron never spawned"); quit(1); return
	ron.interact(get_first_node_in_group("player"))
	await _frames(10)
	await _shot("ron_first_line")
	# advance until the first choice, screenshot it, pick, then run to the first task
	var took_choice := false
	for i in 400:
		await process_frame
		if pd.is_open():
			if pd._choices_active():
				if not took_choice:
					await _shot("ron_choice")
					took_choice = true
				pd._pick(0)
			else:
				pd._advance()
		elif not lr._tasks.is_empty():
			break
	await _frames(20)
	await _shot("objective_tracker_and_bark")
	lr.bark("Taproom Ron", "Take your time. I'll be over here judging his glassware.", 6.0)
	await _shot("bark")
	quit(0)
