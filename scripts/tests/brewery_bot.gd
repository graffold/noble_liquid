# brewery_bot.gd — launcher for the Brewery Bot (the bot itself is brewery_bot_runner.gd).
#
# A -s script is compiled before the autoloads exist, so it can't name game
# classes (BrightTank, CanningRun…) without breaking their compile. This just
# waits a frame and drops the runner node into the tree, where it compiles
# normally.
#
# Run (headless, fast):
#   Godot_v4.6.2-stable_win64_console.exe --headless --path . -s res://scripts/tests/brewery_bot.gd
# Run (windowed, so you can watch it play):
#   Godot_v4.6.2-stable_win64.exe --path . -s res://scripts/tests/brewery_bot.gd
# Options (after a bare --):
#   --program=brewery           (default) grain-to-glass pipeline + farm/malting/pelletizing
#   --program=sour              cave dig + pipe → sour wort → coolship → 90-day foeder → barrel → bottles
#   --program=workers           hired staff brew / farm / malt / kiln / mine off the weekly plan
#   --program=barrels           one sour batch split into barrels stored in different spots, aged + compared
#   --barrel-days=N             (barrels) how long to age them (default 60)
#   --cave-seed=N               (sour) replay a specific cave layout; seed is printed in the report
#   --stages=brew,ferment,...   only run some of the brewery pipeline
#   --taproom-days=N            extra taproom-only days after the beer is on tap (default 3)
#   --slot=N                    save slot the bot plays in, 0-4 (default 4 = slot 5 in the menu)
#   --test-flagship             make the bot's beer a flagship as soon as it's on tap (watch habit build)
#   --dry-hop                   after yeast harvest, dry hop through the REAL fermentor popup from a weighed lot
#   --accounts                  pitch venues (friendly pubs + a market) once on tap; Sunday orders ship from real stock
extends SceneTree


func _init() -> void:
	_launch.call_deferred()


func _launch() -> void:
	await process_frame
	var runner: Node = load("res://scripts/tests/brewery_bot_runner.gd").new()
	runner.name = "BreweryBot"
	root.add_child(runner)
