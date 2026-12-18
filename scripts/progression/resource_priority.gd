# resource_priority.gd — Autoload "ResourcePriority".
#
# Lets the player tell an auto-gathering employee which specific wood species
# or ore/mineral to favor — e.g. "get me more Cork than Oak" or "prioritize
# Iron Ore." Used by ForestState's off-screen chopping and CaveState's
# off-screen mining (see their _pick_weighted_species() / _pick_weighted_ore()).
#
# A priority LEVEL (0-3) multiplies that resource's normal rarity weight
# before the weighted pick, so a "High" or "Top" item shows up noticeably
# more often WITHOUT making the others impossible to get — this nudges the
# odds, it doesn't lock a worker onto one single resource.
extends Node

signal priorities_changed

enum Level { NORMAL, PREFERRED, HIGH, TOP }

const WEIGHT_MULT := {
	Level.NORMAL:    1.0,
	Level.PREFERRED: 2.5,
	Level.HIGH:      5.0,
	Level.TOP:       9.0,
}
const LEVEL_LABEL := {
	Level.NORMAL:    "Normal",
	Level.PREFERRED: "Preferred",
	Level.HIGH:      "High",
	Level.TOP:       "Top Priority",
}

var _levels: Dictionary = {}   # inventory_var -> Level int (NORMAL entries aren't stored)


## The priority level (0-3) set for a resource. NORMAL if never touched.
func level_of(inventory_var: String) -> int:
	return int(_levels.get(inventory_var, Level.NORMAL))


## Set (or clear, at NORMAL) a resource's priority level.
func set_level(inventory_var: String, level: int) -> void:
	if inventory_var == "":
		return
	if level == Level.NORMAL:
		_levels.erase(inventory_var)
	else:
		_levels[inventory_var] = clampi(level, Level.NORMAL, Level.TOP)
	priorities_changed.emit()


## Step a resource's priority up one level, wrapping back to NORMAL past TOP —
## handy for a single "cycle priority" button per resource row.
func cycle_level(inventory_var: String) -> void:
	var next: int = level_of(inventory_var) + 1
	if next > Level.TOP:
		next = Level.NORMAL
	set_level(inventory_var, next)


## The multiplier to apply to a resource's natural weight before a weighted
## random pick. 1.0 (no change) for anything left at NORMAL.
func weight_mult(inventory_var: String) -> float:
	return float(WEIGHT_MULT.get(level_of(inventory_var), 1.0))


func get_save_data() -> Dictionary:
	return {"levels": _levels}

func load_save_data(data: Dictionary) -> void:
	_levels = data.get("levels", {})
