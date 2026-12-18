# Builds the "Test: driving" save (slot 2 on the title screen = index 1): Hoppy Moon brewery with a moon
# logo, a pale ale + a red ale in the Beer Line Up, cases and kegs of both in the brewery, Heights shop
# accounts, and a Tuesday-morning delivery manifest already loaded on the truck — walk out to the car,
# read the tickets, load the pallet, drive.
#   Godot_v4.6.2-stable_win64_console.exe --headless --path . -s res://tools/make_driving_save.gd
# (A -s script compiles before the autoloads exist, so the real work is in _driving_save_runner.gd.)
extends SceneTree

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	await process_frame
	var runner: Node = load("res://tools/_driving_save_runner.gd").new()
	runner.name = "DrivingSaveRunner"
	root.add_child(runner)
