# _header_save_roundtrip_check.gd — an auto-laid header (HeaderRouter) survives
# SAVE → LOAD: same links, same tank plugs, parts in the same spots (the load's
# re-seat must not shove anything), long pipes keep their exact length, capped
# ends stay capped, valves keep open/shut, free flags kept. KO-test slot (read only); saves
# only to the hidden test slot (BOT_SLOT), deleted after.
#   Godot --headless --path . -s res://tools/_header_save_roundtrip_check.gd
extends SceneTree

var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _initialize() -> void:
	_run.call_deferred()

## key@pos of the header's parts (fixed at build; parts are re-made on load).
var _header_keys: Dictionary = {}

func _key(p) -> String:
	return "%s@%s" % [p.part_key, p.global_position.round()]

## Fingerprint of every header part: key@pos → [links], span, caps, valve state.
func _snap() -> Dictionary:
	var hs = get_nodes_in_group("hose_system")[0]
	var out := {}
	for p in get_nodes_in_group("connectable_parts"):
		if not _header_keys.has(_key(p)):
			continue
		var ls: Array = []
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			ls.append("%s@%s" % [c.part_key, c.global_position.round()] if c else "-")
		var tank := 0
		for pinfo in hs.get_ports_for_owner(p):
			if pinfo.is_occupied and hs.ports.has(pinfo.connected_to) and not hs.ports[pinfo.connected_to].owner_node.has_method("connect_port"):
				tank += 1
		out["%s@%s" % [p.part_key, p.global_position.round()]] = {
			"links": ls, "tank": tank, "span": snappedf(float(p.get("span_px") if p.get("span_px") != null else 0.0), 0.01),
			"orient": p.get("orientation"), "caps": p.get_meta("capped_ports", []),
			"open": p.is_open, "free": p.free_part}
	return out

func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	ss.load_game()                         # KO-test brewery as a base (read only)
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	paused = false
	# Connect takes parts out of the inventory now (11-26) — stock the shelf.
	var _inv = root.get_node("PartsInventory")
	for _k in ["t_fitting", "butterfly_valve", "elbow_90", "cross_fitting"]:
		_inv.add(_k, 20)
	_inv.add("pipe_9ft", 60)
	var R = load("res://scripts/brewing/header_router.gd")
	var valves: Array = []
	for e in R.pickable_equipment(self):
		var v = R.default_valve(e)
		if v != null and not R.valve_in_use(v) and (e.is_in_group("fermentor_tanks") or e.is_in_group("bright_tanks")):
			valves.append(v)
	var plan: Dictionary = R.plan(valves.slice(0, 4))
	_ok(plan.get("ok", false), "plan: %s" % plan.get("msg", ""))
	var built: Array = R.build(plan, current_scene)
	await _frames(5)
	for p in built:
		_header_keys[_key(p)] = true
	var before := _snap()
	_ok(before.size() == plan["items"].size(), "header built (%d parts)" % before.size())

	ss.active_slot = ss.BOT_SLOT
	ss.save_game()
	await _frames(3)
	ss.load_game()
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	var after := _snap()
	_ok(after.size() == before.size(), "same header parts after load (%d → %d)" % [before.size(), after.size()])
	var same := 0
	for k in before:
		if after.has(k) and str(after[k]) == str(before[k]):
			same += 1
		else:
			print("     differs: %s\n       before %s\n       after  %s" % [k, before[k], after.get(k, "MISSING")])
	_ok(same == before.size(), "every part in the same spot with the same links/plugs/length/caps (%d/%d)" % [same, before.size()])
	ss.delete_save(ss.BOT_SLOT)
	print("header_save_roundtrip_check: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
