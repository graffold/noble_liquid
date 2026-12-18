# flaking_priority.gd — Autoload "FlakingPriority".
#
# The flaker's standing orders — same shape as MaltingPriority, one station
# over: a priority-ordered list of "keep at least this many lbs of X flaked
# adjunct on hand" targets, written once and left alone. See
# FlakingAutomation._try_auto_flake(): each day it walks this list top to
# bottom and flakes the first entry that's short, using whatever raw wheat,
# oats or corn is actually on hand — often grain harvested that SAME morning
# by the same farm-focused employee.
extends Node

signal targets_changed

# Ordered list of { "flake_var": String, "min_lbs": float }. List ORDER is
# priority — index 0 is checked (and topped up) first.
var _targets: Array = []

func targets() -> Array:
	return _targets.duplicate(true)

func has_target(flake_var: String) -> bool:
	for t in _targets:
		if String(t.get("flake_var", "")) == flake_var:
			return true
	return false

func min_lbs_of(flake_var: String) -> float:
	for t in _targets:
		if String(t.get("flake_var", "")) == flake_var:
			return float(t.get("min_lbs", 0.0))
	return 0.0

## Add a new target at the bottom of the priority list (lowest priority so
## far), or update the min lbs of one that's already on the list.
func set_target(flake_var: String, min_lbs: float) -> void:
	if flake_var == "":
		return
	for t in _targets:
		if String(t.get("flake_var", "")) == flake_var:
			t["min_lbs"] = maxf(0.0, min_lbs)
			targets_changed.emit()
			return
	_targets.append({"flake_var": flake_var, "min_lbs": maxf(0.0, min_lbs)})
	targets_changed.emit()

func remove_target(flake_var: String) -> void:
	for i in range(_targets.size()):
		if String(_targets[i].get("flake_var", "")) == flake_var:
			_targets.remove_at(i)
			targets_changed.emit()
			return

## Bumps a target one slot higher in priority (earlier in the list — checked
## and topped up sooner).
func move_up(flake_var: String) -> void:
	for i in range(1, _targets.size()):
		if String(_targets[i].get("flake_var", "")) == flake_var:
			var tmp = _targets[i - 1]
			_targets[i - 1] = _targets[i]
			_targets[i] = tmp
			targets_changed.emit()
			return

func move_down(flake_var: String) -> void:
	for i in range(_targets.size() - 1):
		if String(_targets[i].get("flake_var", "")) == flake_var:
			var tmp = _targets[i + 1]
			_targets[i + 1] = _targets[i]
			_targets[i] = tmp
			targets_changed.emit()
			return

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {"targets": _targets.duplicate(true)}

func load_save_data(data: Dictionary) -> void:
	var raw: Array = data.get("targets", [])
	_targets.clear()
	for t in raw:
		var d: Dictionary = t
		_targets.append({
			"flake_var": String(d.get("flake_var", "")),
			"min_lbs": float(d.get("min_lbs", 0.0)),
		})
	targets_changed.emit()
