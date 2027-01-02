# yard_test.gd — headless: the loading dock and the delivery car stay at the loading door as the
# brewery grows south, and never run into the garage. The garage shows the cars you own.
# Run: godot --headless --path <project> --script scripts/tests/yard_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _ground(n: Node2D) -> Rect2:
	var v := n.get_node("V") as ColorRect
	return Rect2(n.global_position + v.position, v.size)

func _run() -> void:
	await process_frame
	var grid := root.get_node("SiteGrid")
	var dr := root.get_node("DeliveryRoutes")
	dr.owned_cars = ["Velvet Bubble", "Sky-Wagon", "Co-op", "Grand Outlaw", "Vector Aero", "SLIV"]
	var sc: Node = load("res://scenes/outside.tscn").instantiate()
	root.add_child(sc)
	current_scene = sc
	for i in 10:
		await process_frame
	var dock := sc.get_node("World/LoadingDock") as Node2D
	var van := sc.get_node("World/DeliveryVan") as Node2D
	var garage := sc.get_node("World/Garage") as Node2D
	_check(van.get_node("Car").get_child_count() > 0, "the delivery car is parked at the dock")
	_check(van.global_position.y > dock.global_position.y, "backed up to it")
	_check("inside" in garage._more.text, "the garage says there are more cars than fit out front: '%s'" % garage._more.text)
	var was := dock.global_position
	var gap := van.global_position - was
	for row in 4:                        # grow south in front of the loading door
		_check(not _ground(dock).intersects(_ground(garage)), "dock and garage apart after %d squares south" % row)
		for x in [5, 6]:
			grid.claim_square("brewery", Vector2i(x, 4 + row), "blank", "wood")
		for i in 3:
			await process_frame
	_check(dock.global_position.y > was.y + 300.0, "the dock moved out with the wall (%d -> %d)" % [was.y, dock.global_position.y])
	_check((van.global_position - dock.global_position).is_equal_approx(gap), "and the car with it")
	print("YARD TEST: %s" % ("ALL PASSED" if _fails == 0 else "%d FAILED" % _fails))
	quit(0 if _fails == 0 else 1)
