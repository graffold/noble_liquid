# supply_rack_test.gd — boxes of crowns, lids and labels (SupplyRack): bought by the box and there at
# once, red when low, auto-order, and the player's own line fetching from the rack.
#   Godot --headless --path . -s res://scripts/tests/supply_rack_test.gd
extends SceneTree

const LAYOUT := {"placed": true, "paid": 0, "levels": {"labeler": 1}, "unload": [-260.0, -120.0, false], "labeler": [250.0, 0.0, false], "packer": [372.0, 0.0, false],
	"belts": [{"pts": [[-260.0, -120.0], [-160.0, -120.0], [-160.0, 0.0], [-37.5, 0.0]]}, {"pts": [[37.5, 0.0], [225.0, 0.0]]}, {"pts": [[275.0, 0.0], [347.0, 0.0]]}]}
var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[RACK] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _layout() -> Dictionary:
	var out: Dictionary = LAYOUT.duplicate(true)
	for b: Dictionary in out["belts"]:
		b.merge({"across": 1, "speed": 70.0, "rail": 20.0, "table": -1, "drop": "ramp", "eye": false})
	return out

func _run() -> void:
	await process_frame
	var R = load("res://scripts/brewing/supply_rack.gd")
	var fm := root.get_node("FixtureMover")
	var em := root.get_node("EconomyManager")
	root.get_node("GameManager").skip_setup_overlays = true
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for i in 30:
		await physics_frame
	paused = false
	# the first rack
	var racks := get_nodes_in_group("supply_racks")
	_check(racks.size() == 1 and R.racks() == 1 and R.room() == 0, "one small rack to begin with, two boxes of each on it")
	_check(racks.size() == 1 and racks[0]._mine().size() == 6, "and they're seen standing there")
	# buying
	em.money = 1000.0
	_check("full" in R.order("lids") and em.money == 1000.0, "a full rack takes no more")
	_check(not R.is_low("crowns") and R.take("crowns") and R.is_low("crowns"), "one box left is low")
	_check(R.order("crowns") == "" and R.boxes("crowns") == 2 and em.money == 1000.0 - 215.0, "a box is paid for and there at once")
	R.take("labels")
	em.money = 10.0
	_check("afford" in R.order("labels") and R.boxes("labels") == 1, "not without the money")
	em.money = 1000.0
	# auto-order
	R.toggle_auto("labels")
	_check(R.boxes("labels") == 2 and em.money == 760.0, "auto-order tops up a low one when it's switched on")
	R.take("labels")
	_check(R.boxes("labels") == 2 and em.money == 520.0, "...and again whenever it gets low")
	R.toggle_auto("labels")
	R.take("labels")
	_check(R.boxes("labels") == 1 and em.money == 520.0, "...and not when it's off")
	# a line
	var line = main.find_child("Bottler", true, false)
	line.keep_own(_layout())
	var sim = line._run.sim
	var st: Dictionary = sim.live["stock"]
	_check(R.boxes("crowns") == 1 and R.boxes("labels") == 0 and int(st["caps"]) == 3000 and int(st["box"]) == 7000 and int(st["rolls"]) == 3, "a new line starts with a box of each from the rack")
	var S = load("res://scripts/brewing/line_stock.gd")
	st["rolls"] = 0
	sim.live["roll"] = 0
	sim._who_t = 0.0
	sim.step(0.5)
	_check(S.to_fetch(sim, 2) == "" and "Order a box" in S.hint(sim), "nothing on the rack: %s" % S.hint(sim))
	_check(R.order("labels") == "" and S.to_fetch(sim, 2) == "labels", "a box arrives, and someone goes for it")
	S.brought(sim, "labels")
	_check(int(st["rolls"]) == 4 and R.boxes("labels") == 0, "four more rolls, one box fewer")
	# taken apart and laid again: nothing lost, nothing for free
	st["caps"] = 500
	st["box"] = 100
	line.keep_own({})
	line.keep_own(_layout())
	var again: Dictionary = line._run.sim.live["stock"]
	_check(int(again["caps"]) == 500 and int(again["box"]) == 100 and R.boxes("crowns") == 1, "a line that's laid again has what the last one had left")
	var was: int = line._run.sim.live["roll"]
	line._run.sim.set_level("labeler", 2)
	line._run.sim.set_level("labeler", 1)
	_check(line._run.sim.live["roll"] == was and int(again["rolls"]) == 4, "swapping labelers doesn't make new labels")
	# the walk there
	var runner = load("res://scripts/logistics/pallet_runner.gd").send(line, "caps", 1, line.global_position + Vector2(0, 60))
	_check(runner != null and runner._rack() == racks[0], "they walk to the rack")
	if runner != null:
		runner.queue_free()
	# the screen
	var menu = load("res://scripts/brewing/supply_rack_menu.gd").open(self)
	_check("None" in menu._cards["labels"]["count"].text and root.get_node("MenuStack").is_open(), "the screen: %s" % menu._cards["labels"]["count"].text)
	menu._cards["labels"]["order"].pressed.emit()
	_check("1 box " in menu._cards["labels"]["count"].text, "...and its button orders one")
	menu._close()
	_check(not root.get_node("MenuStack").is_open(), "closed")
	# saved, and older saves
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	fm.load_save_data({})
	_check(R.boxes("crowns") == 2 and not R.stock()["set_out"], "an older save gets its first rack too")
	fm.load_save_data(saved)
	_check(R.boxes("crowns") == 1 and R.racks() == 1 and R.stock()["set_out"], "remembered when saved")
	print("[RACK] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
