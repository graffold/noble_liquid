# hop_extract_priority.gd — Autoload "HopExtractPriority".
#
# The extraction tank's standing orders — same shape as MaltingPriority and
# HopPelletizingPriority: a priority-ordered list of "keep at least this
# many oz of X extract on hand" targets, written once and left alone. See
# HopExtractAutomation._try_auto_extract(): each day it walks this list top
# to bottom and runs the first entry that's short, spending that SAME
# variety's pellets — home-grown first, then bought — and topping off the
# tank's CO₂ from the shared supply as needed.
extends Node

signal targets_changed

# Ordered list of { "hop_var": String, "min_oz": float }. List ORDER is
# priority — index 0 is checked (and topped up) first.
var _targets: Array = []

func targets() -> Array:
	return _targets.duplicate(true)

func has_target(hop_var: String) -> bool:
	for t in _targets:
		if String(t.get("hop_var", "")) == hop_var:
			return true
	return false

func min_oz_of(hop_var: String) -> float:
	for t in _targets:
		if String(t.get("hop_var", "")) == hop_var:
			return float(t.get("min_oz", 0.0))
	return 0.0

## Add a new target at the bottom of the priority list (lowest priority so
## far), or update the min oz of one that's already on the list.
func set_target(hop_var: String, min_oz: float) -> void:
	if hop_var == "":
		return
	for t in _targets:
		if String(t.get("hop_var", "")) == hop_var:
			t["min_oz"] = maxf(0.0, min_oz)
			targets_changed.emit()
			return
	_targets.append({"hop_var": hop_var, "min_oz": maxf(0.0, min_oz)})
	targets_changed.emit()

func remove_target(hop_var: String) -> void:
	for i in range(_targets.size()):
		if String(_targets[i].get("hop_var", "")) == hop_var:
			_targets.remove_at(i)
			targets_changed.emit()
			return

## Bumps a target one slot higher in priority (earlier in the list — checked
## and topped up sooner).
func move_up(hop_var: String) -> void:
	for i in range(1, _targets.size()):
		if String(_targets[i].get("hop_var", "")) == hop_var:
			var tmp = _targets[i - 1]
			_targets[i - 1] = _targets[i]
			_targets[i] = tmp
			targets_changed.emit()
			return

func move_down(hop_var: String) -> void:
	for i in range(_targets.size() - 1):
		if String(_targets[i].get("hop_var", "")) == hop_var:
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
			"hop_var": String(d.get("hop_var", "")),
			"min_oz": float(d.get("min_oz", 0.0)),
		})
	targets_changed.emit()
