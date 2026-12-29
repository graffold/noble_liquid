# tank_automation.gd — Autoload "TankAutomation".
#
# Keeps every self-filling tank running on the game clock, whichever room the player is in.
# The tanks live in FixtureMover.gear (their state is the fifth thing in the entry), so
# there is nothing to save here.
extends Node

## A longer jump than this (sleeping) counts as this many game minutes: plenty for any
## tank to settle.
const MAX_CATCH_UP := 180.0

var _last_min := -1.0

func _process(_delta: float) -> void:
	var tm := get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	var now: float = tm.total_day_count() * 1440.0 + tm.minute_of_day
	var passed := now - _last_min
	var first := _last_min < 0.0
	_last_min = now
	if first or passed <= 0.0:                # just started, or another save was loaded
		return
	for g: Array in get_node("/root/FixtureMover").gear:
		if g.size() > 4:
			run(g, minf(passed, MAX_CATCH_UP))

## Runs one tank (its gear entry) for `minutes`, and leaves a puddle if it overflows.
func run(g: Array, minutes: float) -> void:
	if LevelControl.step(g[4], minutes):
		_puddle(Vector2(float(g[1]), float(g[2])), "cold" if g[4].get("cold", false) else "hot")

## The hot (or cold) water tank with the most water to give ({} = none has any).
func water_tank(cold: bool) -> Dictionary:
	var best := {}
	var most := 0.0
	for g: Array in get_node("/root/FixtureMover").gear:
		if g.size() > 4 and g[4].get("cold", false) == cold and LevelControl.usable(g[4]) > most:
			best = g[4]
			most = LevelControl.usable(best)
	return best

func _puddle(at: Vector2, kind: String) -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.get_node_or_null("World/Brewery") == null:
		return
	get_node("/root/MessManager").spawn(at + Vector2(0, 40), 0, 0.1, 1.2, "Water", false)
	get_node("/root/GameManager").show_toast("The %s water tank is overflowing!" % kind, 3.0)
