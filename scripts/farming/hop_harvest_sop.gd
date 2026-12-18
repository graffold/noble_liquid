# hop_harvest_sop.gd — Autoload "HopHarvestSOP".
#
# Per-hop-variety harvest timing, written by the PLAYER. Real hop cones don't
# taste the same the day they're ready as they do a few days later — the
# aromatics keep developing, then the cone dries out and fades if you wait
# too long. This SOP says, for a given variety, how many days past "ready"
# (HARVESTABLE) to let it hang before picking.
#
# An auto-farm employee (see FarmState._try_auto_farm()) reads this to decide
# WHEN to harvest a hop cell, and FarmState._compute_hop_grow_quality() scores
# how close the actual pick landed to it. No SOP written for a variety yet →
# DEFAULT_TARGET_DAY, the sensible middle-of-the-road timing a new employee
# uses without being told otherwise.
extends Node

const DEFAULT_TARGET_DAY: int = 2   # "let it hang a couple days past ready"
const MAX_TARGET_DAY: int = 6       # an SOP can't ask to wait longer than this

var _targets: Dictionary = {}   # hop_variety (HopDatabase display name) -> target day (int)

## The day (0 = pick the moment it's ready) this variety's SOP calls for.
## Falls back to DEFAULT_TARGET_DAY when the player hasn't written one yet.
func target_day(hop_variety: String) -> int:
	return int(_targets.get(hop_variety, DEFAULT_TARGET_DAY))

## True once the player has written an SOP for this variety — lets a menu
## show "(default)" next to varieties nobody's given instructions for.
func has_sop(hop_variety: String) -> bool:
	return _targets.has(hop_variety)

## Write (or overwrite) the SOP for a variety. 0 = harvest the moment it's ready.
func set_target_day(hop_variety: String, day: int) -> void:
	if hop_variety == "":
		return
	_targets[hop_variety] = clampi(day, 0, MAX_TARGET_DAY)

## Revert a variety to the default timing.
func clear_sop(hop_variety: String) -> void:
	_targets.erase(hop_variety)

func get_save_data() -> Dictionary:
	return {"targets": _targets}

func load_save_data(data: Dictionary) -> void:
	_targets = data.get("targets", {})
