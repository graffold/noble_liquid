# skill_tree_progress.gd — Autoload singleton. Add as "SkillTreeProgress".
#
# Tracks which skill-tree node ids (from SkillTreeDatabase, res://data/
# skill_tree_data.json) are unlocked. Unlocking is free and instant, gated by
# prerequisites — and, for some trees, by real practice too (see
# SkillTreeDatabase.xp_gate_met / LearningSystem). try_unlock() is the one
# choke point to add a skill-point or currency cost to later, if wanted
# (e.g. `if not EconomyManager.spend(cost): return false` right before the
# node is marked unlocked below).
#
# TWO separate unlock stores:
#   `unlocked`          — the player's own 26 trees. One flat dict, as always.
#   `employee_unlocked` — the 12 "JobX" employee trees, PER EMPLOYEE
#                          (Dictionary[employee_id] -> Dictionary[node_id, true]).
#                          Each employee's Job-tree progress is their own —
#                          two employees never share an unlock just because
#                          one of them earned it.
# Every method below takes an optional `subject_id`: "" (the default) means
# "the player, using the flat dict", and an employee id means "that
# employee's own Job-tree progress". Player-tree call sites don't need to
# change at all — they just never pass subject_id.
extends Node

signal node_unlocked(id: String, subject_id: String)
signal tree_reset(tree_key: String, subject_id: String)

var unlocked: Dictionary = {}              # node id -> true                    (player)
var employee_unlocked: Dictionary = {}     # employee_id -> {node_id -> true}   (JobX trees)


## The dict a given subject's unlocks actually live in. Employees get their
## own sub-dictionary, created on first use.
func _store_for(subject_id: String) -> Dictionary:
	if subject_id == "":
		return unlocked
	if not employee_unlocked.has(subject_id):
		employee_unlocked[subject_id] = {}
	return employee_unlocked[subject_id]


func is_unlocked(id: String, subject_id: String = "") -> bool:
	return _store_for(subject_id).has(id)


func can_unlock(id: String, subject_id: String = "") -> bool:
	if is_unlocked(id, subject_id):
		return false
	var store: Dictionary = _store_for(subject_id)
	if not SkillTreeDatabase.can_unlock(id, store):
		return false
	var owner_id: String = subject_id if subject_id != "" else LearningSystem.PLAYER
	return SkillTreeDatabase.xp_gate_met(id, owner_id)


## Attempts to unlock a node for `subject_id` ("" = the player). Returns true
## and emits node_unlocked on success; false (no state change) if it's
## already unlocked or its prereqs/XP gate aren't met.
func try_unlock(id: String, subject_id: String = "") -> bool:
	if not can_unlock(id, subject_id):
		return false
	var store: Dictionary = _store_for(subject_id)
	store[id] = true
	if subject_id != "":
		employee_unlocked[subject_id] = store
	node_unlocked.emit(id, subject_id)
	return true


## Debug/testing helper — clears every unlocked node belonging to one tree
## for `subject_id`, leaving every other tree (and every other subject)
## untouched.
func reset_tree(tree_key: String, subject_id: String = "") -> void:
	var store: Dictionary = _store_for(subject_id)
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		store.erase(n["id"])
	if subject_id != "":
		employee_unlocked[subject_id] = store
	tree_reset.emit(tree_key, subject_id)


## Count of unlocked nodes within one tree, for `subject_id` (handy for a
## "12/34 unlocked" readout).
func unlocked_count(tree_key: String, subject_id: String = "") -> int:
	var store: Dictionary = _store_for(subject_id)
	var c := 0
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		if store.has(n["id"]):
			c += 1
	return c


# ─── Save / Load (SaveSystem calls these — see save_system.gd's _autoloads) ──
func get_save_data() -> Dictionary:
	var emp_out: Dictionary = {}
	for eid in employee_unlocked:
		emp_out[eid] = (employee_unlocked[eid] as Dictionary).keys()
	return {"unlocked": unlocked.keys(), "employee_unlocked": emp_out}


func load_save_data(data: Dictionary) -> void:
	unlocked.clear()
	for id in data.get("unlocked", []):
		unlocked[String(id)] = true
	employee_unlocked.clear()
	var emp_in: Dictionary = data.get("employee_unlocked", {})
	for eid in emp_in:
		var d: Dictionary = {}
		for id in (emp_in[eid] as Array):
			d[String(id)] = true
		employee_unlocked[String(eid)] = d
