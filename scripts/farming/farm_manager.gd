# farm_manager.gd — DEPRECATED.
#
# Crop growth now lives in the FarmState autoload, which ticks on day-change in
# any scene. This node no longer simulates anything; it remains only so older
# scene references resolve. Do NOT re-add per-plot simulation here — that would
# create a second, diverging farm sim alongside FarmState.
extends Node
class_name FarmManager

func tick_day() -> void:
	pass   # intentionally a no-op; FarmState owns daily crop growth
