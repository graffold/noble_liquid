# Builds the "KO-test" save (the LAST slot — Slot 6 on the title screen = index 5).
# Loading it drops you in the brewery with a Pale Ale already through the boil,
# wort in the boil kettle / whirlpool, ready to whirlpool and knock out. (Brews in
# progress aren't stored in saves, so the brew is staged fresh every time the slot
# is loaded — see SaveSystem.KO_TEST_LABEL / TestSetup.stage_ko_test.)
#   Godot_v4.6.2-stable_win64_console.exe --headless --path . -s res://tools/make_ko_test_save.gd
# (A -s script compiles before the autoloads exist, so the real work is in _ko_test_save_runner.gd.)
extends SceneTree

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	await process_frame
	var runner: Node = load("res://tools/_ko_test_save_runner.gd").new()
	runner.name = "KoTestSaveRunner"
	root.add_child(runner)
