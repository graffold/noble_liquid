# _ko_test_save_runner.gd — does the work for tools/make_ko_test_save.gd (see there).
extends Node

const SLOT: int = 5                       # the last slot: "Slot 6" on the title screen
const LABEL := "KO-test"                  # = SaveSystem.KO_TEST_LABEL → staged brew on load

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _node(p: String) -> Node:
	return get_node_or_null(p)

func _run() -> void:
	var tree := get_tree()
	var gm = _node("/root/GameManager")
	gm.is_new_game = true
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(60)
	# No naming prompt / logo editor for a test save
	for c in tree.current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			_node("/root/MenuStack").pop()
	await _frames(5)
	# Nobody walks in to teach — it's a knockout test
	var lr = _node("/root/LessonRunner")
	if lr and lr.has_method("is_running") and lr.is_running() and lr.has_method("_end_lesson"):
		lr._end_lesson()
	if lr:
		for id in LessonDatabase.ids():
			lr.completed[id] = true
			lr.completed_day[id] = 0

	gm.brewery_name = "Liquid Bliss"
	gm.player_name = "Brewer"
	_node("/root/EconomyManager").money = 50000.0

	var ss = _node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.save_label = LABEL
	ss.save_game()
	print("[ko-test save] saved \"%s\" to slot index %d (title screen: Slot %d)" % [LABEL, SLOT, SLOT + 1])
	await _frames(5)
	tree.quit()
