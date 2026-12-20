# cellar_loops.gd — Autoload "CellarLoops" (PDF #18 Cellar Loops).
#
# Players name a loop, combine tanks onto it, and run 1 active operation per
# loop at a time. Upgradeable slots:
#   Dual-Outlet          — two concurrent operations on the same loop
#   Automated Valves     — valves on the loop open/close with the operation
#   CIP Return           — CIP can return through the loop without a second hose
#   Dedicated Yeast Loop — yeast harvest / pitch is allowed on this loop
extends Node

signal changed

const MAX_OPS_DEFAULT := 1
const MAX_OPS_DUAL := 2

const UPGRADE_DUAL := "dual_outlet"
const UPGRADE_VALVES := "automated_valves"
const UPGRADE_CIP := "cip_return"
const UPGRADE_YEAST := "dedicated_yeast_loop"

const UPGRADE_LABELS := {
	UPGRADE_DUAL: "Dual-Outlet",
	UPGRADE_VALVES: "Automated Valves",
	UPGRADE_CIP: "CIP Return",
	UPGRADE_YEAST: "Dedicated Yeast Loop",
}

const UPGRADE_COST := {
	UPGRADE_DUAL: {"pipe": 4, "valve": 2, "copper": 2},
	UPGRADE_VALVES: {"cave_valve": 4, "copper": 2, "cave_battery": 1},
	UPGRADE_CIP: {"pipe": 3, "spray_ball": 1, "gasket": 2},
	UPGRADE_YEAST: {"pipe": 3, "gasket": 2, "copper": 1},
}

## loop_id -> {id, name, tanks: Array[String], pipes: Array[String],
##             upgrades: Array[String], active_ops: Array[String]}
var loops: Dictionary = {}
var selected_loop_id: String = ""
var _seq: int = 0


func reset() -> void:
	loops.clear()
	selected_loop_id = ""
	_seq = 0
	changed.emit()


func create_loop(loop_name: String) -> String:
	_seq += 1
	var loop_id := "loop_%d" % _seq
	var cleaned := loop_name.strip_edges()
	if cleaned == "":
		cleaned = "Cellar Loop %d" % _seq
	loops[loop_id] = {
		"id": loop_id,
		"name": cleaned,
		"tanks": [],
		"pipes": [],
		"upgrades": [],
		"active_ops": [],
	}
	selected_loop_id = loop_id
	changed.emit()
	return loop_id


func rename_loop(loop_id: String, loop_name: String) -> bool:
	if not loops.has(loop_id):
		return false
	var cleaned := loop_name.strip_edges()
	if cleaned == "":
		return false
	loops[loop_id]["name"] = cleaned
	changed.emit()
	return true


func select_loop(loop_id: String) -> void:
	selected_loop_id = loop_id if loops.has(loop_id) else ""
	changed.emit()


func loop_ids() -> Array:
	return loops.keys()


func get_loop(loop_id: String) -> Dictionary:
	return loops.get(loop_id, {})


func selected_loop() -> Dictionary:
	return get_loop(selected_loop_id)


## Combine tanks onto a named loop. A tank lives on at most one loop.
func combine_tanks(loop_id: String, tank_ids: Array) -> bool:
	if not loops.has(loop_id):
		return false
	var loop: Dictionary = loops[loop_id]
	var tanks: Array = loop["tanks"]
	for raw in tank_ids:
		var tank_id := String(raw)
		if tank_id == "":
			continue
		_detach_tank(tank_id)
		if tank_id not in tanks:
			tanks.append(tank_id)
	loop["tanks"] = tanks
	changed.emit()
	return true


func assign_pipe(loop_id: String, cell_key: String) -> bool:
	if not loops.has(loop_id) or cell_key == "":
		return false
	var pipes: Array = loops[loop_id]["pipes"]
	if cell_key not in pipes:
		pipes.append(cell_key)
		loops[loop_id]["pipes"] = pipes
		changed.emit()
	return true


func tank_loop_id(tank_id: String) -> String:
	for loop_id in loops.keys():
		if tank_id in (loops[loop_id]["tanks"] as Array):
			return String(loop_id)
	return ""


func _detach_tank(tank_id: String) -> void:
	for loop_id in loops.keys():
		var tanks: Array = loops[loop_id]["tanks"]
		if tank_id in tanks:
			tanks.erase(tank_id)
			loops[loop_id]["tanks"] = tanks


func has_upgrade(loop_id: String, upgrade: String) -> bool:
	if not loops.has(loop_id):
		return false
	return upgrade in (loops[loop_id]["upgrades"] as Array)


func max_ops(loop_id: String) -> int:
	return MAX_OPS_DUAL if has_upgrade(loop_id, UPGRADE_DUAL) else MAX_OPS_DEFAULT


func install_upgrade(loop_id: String, upgrade: String, spend: bool = true) -> String:
	if not loops.has(loop_id):
		return "No such loop."
	if upgrade not in UPGRADE_LABELS:
		return "Unknown upgrade."
	if has_upgrade(loop_id, upgrade):
		return "Already installed."
	if spend:
		var why := _spend_upgrade(upgrade)
		if why != "":
			return why
	var upgrades: Array = loops[loop_id]["upgrades"]
	upgrades.append(upgrade)
	loops[loop_id]["upgrades"] = upgrades
	changed.emit()
	return ""


func _spend_upgrade(upgrade: String) -> String:
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return ""
	var cost: Dictionary = UPGRADE_COST.get(upgrade, {})
	for item in cost.keys():
		if int(inv.get_count(String(item))) < int(cost[item]):
			return "Need %d %s." % [int(cost[item]), String(item).replace("_", " ")]
	for item in cost.keys():
		inv.remove(String(item), int(cost[item]))
	return ""


## 1 active operation per loop at a time (2 with Dual-Outlet). Yeast ops need
## the Dedicated Yeast Loop upgrade.
func start_operation(loop_id: String, op: String) -> String:
	if not loops.has(loop_id):
		return "No such loop."
	if op == "":
		return "Pick an operation."
	if op == "yeast" and not has_upgrade(loop_id, UPGRADE_YEAST):
		return "Yeast work needs a Dedicated Yeast Loop."
	if op == "cip" and not has_upgrade(loop_id, UPGRADE_CIP):
		# CIP can still run as the loop's one operation; CIP Return just
		# keeps the return path plumbed. No extra gate.
		pass
	var active: Array = loops[loop_id]["active_ops"]
	if active.size() >= max_ops(loop_id):
		return "This loop already has %d active operation%s." % [
			active.size(), "" if active.size() == 1 else "s"]
	active.append(op)
	loops[loop_id]["active_ops"] = active
	if has_upgrade(loop_id, UPGRADE_VALVES):
		_set_loop_valves(loop_id, true)
	changed.emit()
	return ""


func finish_operation(loop_id: String, op: String) -> void:
	if not loops.has(loop_id):
		return
	var active: Array = loops[loop_id]["active_ops"]
	active.erase(op)
	loops[loop_id]["active_ops"] = active
	if active.is_empty() and has_upgrade(loop_id, UPGRADE_VALVES):
		_set_loop_valves(loop_id, false)
	changed.emit()


func _set_loop_valves(loop_id: String, open: bool) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or not cs.has_method("set_valve_open"):
		return
	for key in (loops[loop_id]["pipes"] as Array):
		var parts := String(key).split(",")
		if parts.size() != 3:
			continue
		cs.set_valve_open(int(parts[0]), int(parts[1]), int(parts[2]), open)


func highlight_tanks(loop_id: String) -> Array:
	if not loops.has(loop_id):
		return []
	return (loops[loop_id]["tanks"] as Array).duplicate()


func highlight_pipes(loop_id: String) -> Array:
	if not loops.has(loop_id):
		return []
	return (loops[loop_id]["pipes"] as Array).duplicate()


func known_tank_ids() -> Array:
	var ids: Array = []
	var tree := get_tree()
	if tree == null:
		return ids
	for group in ["fermentor_tanks", "bright_tanks"]:
		for node in tree.get_nodes_in_group(group):
			var tank_id := String(node.name)
			if node.get("tank_id") != null and String(node.tank_id) != "":
				tank_id = String(node.tank_id)
			if tank_id not in ids:
				ids.append(tank_id)
	return ids


func get_save_data() -> Dictionary:
	return {
		"loops": loops.duplicate(true),
		"selected_loop_id": selected_loop_id,
		"seq": _seq,
	}


func load_save_data(data: Dictionary) -> void:
	loops = (data.get("loops", {}) as Dictionary).duplicate(true)
	selected_loop_id = String(data.get("selected_loop_id", ""))
	_seq = int(data.get("seq", loops.size()))
	changed.emit()
