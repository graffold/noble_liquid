# hop_nursery_open_test.gd — walking into the hop nursery must not crash.
# 12-21: nursery_bench.gd failed to parse (`var dummy := ns.get_cultivar_by_id`,
# untyped `ns`), so the nursery scene crashed on entry. This loads the scene,
# opens the Breeding Bench, banks some pollen and opens the New Cross view
# (the code path that had the bad line), then does a cross.
# Run:  Godot --headless --path . -s res://scripts/tests/hop_nursery_open_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[NURSERY] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find_bench(n: Node) -> Node:
	var s = n.get_script()
	if s != null and String(s.resource_path).ends_with("nursery_bench.gd"):
		return n
	for c in n.get_children():
		var f := _find_bench(c)
		if f != null:
			return f
	return null

func _run() -> void:
	await _frames(2)
	var bench_script = load("res://scripts/farming/nursery_bench.gd")
	_check(bench_script != null and bench_script.can_instantiate(), "nursery_bench.gd compiles")

	var packed: PackedScene = load("res://scenes/hop_nursery.tscn")
	_check(packed != null, "hop_nursery.tscn loads")
	if packed == null:
		quit(1)
		return
	change_scene_to_packed(packed)
	await _frames(6)
	_check(current_scene != null and current_scene.name != "", "hop nursery scene is running")

	var bench := _find_bench(current_scene)
	_check(bench != null, "Breeding Bench is in the scene")
	if bench == null:
		quit(1)
		return

	var ns = root.get_node("/root/NurseryState")
	var males: Array = ns.male_stock()
	_check(males.size() > 0, "there are XY fathers to bank pollen from")
	if males.size() > 0:
		ns.bank_pollen(males[0].id)
	_check(ns.pollen_bank.size() > 0, "pollen banked")

	bench.interact_from_manager()
	await _frames(3)
	_check(bench._panel_is_open(), "bench panel opens")

	bench._mode = "cross"
	bench._rebuild()
	await _frames(3)
	_check(bench._panel_is_open() and bench._body.get_child_count() > 0, "New Cross view builds (pollen-bank fathers listed)")

	var mothers: Array = ns.available_mothers()
	var fathers: Array = ns.available_fathers()
	if mothers.size() > 0 and fathers.size() > 0 and ns.can_cross():
		var slot: int = ns.cross(mothers[0].id, fathers[0].id)
		_check(slot >= 0, "a cross plants a seedling (slot %d)" % slot)
	bench._mode = "slots"
	bench._rebuild()
	await _frames(3)
	_check(bench._panel_is_open(), "slots view rebuilds after a cross")

	bench._close()
	await _frames(2)
	_check(not bench._panel_is_open(), "bench panel closes")

	print("[NURSERY] %s (%d failed)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
