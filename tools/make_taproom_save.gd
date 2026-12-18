# Builds the "Taproom test" save (Slot 5 on the title screen = index 4): Liquid Bliss with a hop-and-
# stars logo, five beers that each want a different glass (Pils, Hefeweizen, NEIPA, Oatmeal Stout,
# Saison) — each its own label + brand colour — 3 full half-barrels of each on 5 pallets in the
# cooler, every glass unlocked + blown + stocked (standard and your own coloured, logo-embossed
# ones), and the glass station loaded with glass batch, every colorant and both molds.
#   Godot_v4.6.2-stable_win64_console.exe --headless --path . -s res://tools/make_taproom_save.gd
# (A -s script compiles before the autoloads exist, so the real work is in _taproom_save_runner.gd.)
extends SceneTree

func _initialize() -> void:
	_go.call_deferred()

func _go() -> void:
	await process_frame
	var runner: Node = load("res://tools/_taproom_save_runner.gd").new()
	runner.name = "TaproomSaveRunner"
	root.add_child(runner)
