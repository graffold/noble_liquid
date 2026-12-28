# case_pickup_smoke.gd — E at a pallet of cases: move one, or take it to the trail once a
# secret taproom is found; put it back; the cases and the note follow the player.
# Run: godot --headless --path . -s res://scripts/tests/case_pickup_smoke.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print("[CASES] %s %s" % ["ok  " if cond else "FAIL", msg])
	if not cond:
		_fails += 1
		push_error(msg)

func _initialize() -> void:
	_run.call_deferred()

func _pallet(at: Vector2, beer: String, n: int, pkg: String = "can") -> Node:
	var p = load("res://scripts/logistics/pallet.gd").new()
	current_scene.add_child(p)
	p.global_position = at
	if n > 0:
		p.set_meta("packaged_beer_data", {"recipe_name": beer, "package_type": pkg, "total_score": 82.0, "label_color": "#cc8844", "cases_count": n})
		p.load_cargo("%s_cases_full" % pkg, n)
	return p

func _player():
	var pl = load("res://scripts/player/player_controller.gd").new()
	current_scene.add_child(pl)
	return pl

func _menu(pl):
	for c in pl.get_children():
		if c.has_method("open_menu") and not c.is_queued_for_deletion():
			return c
	return null

## Press the menu button that starts with `t`; false if it isn't there or is greyed out.
func _press(m, t: String) -> bool:
	for b in m._body.get_children():
		if b is Button and not b.is_queued_for_deletion() and b.text.begins_with(t) and not b.disabled:
			b.pressed.emit()
			return true
	return false

func _run() -> void:
	await process_frame
	var ts = root.get_node("/root/TrailState")
	var ms = root.get_node("/root/MenuStack")
	var was: Dictionary = ts.get_save_data()
	ts.found = {}
	ts.carried = {}
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	var pale = _pallet(Vector2(500, 500), "Test Pale", 5)
	var stout = _pallet(Vector2(900, 500), "Test Stout", 3, "bottle")
	var empty = _pallet(Vector2(1300, 500), "", 0)
	var pl = _player()
	pl.global_position = Vector2(500, 570)
	for i in 3:
		await physics_frame

	# no secret taproom yet: no menu
	_check(pl.do_case_action() and _menu(pl) == null and not pl.carried_case.is_empty(), "nothing found yet: E just picks the case up")
	_check(pl._cases_view.cases().size() == 1, "...and it's in his arms")
	_check(pl.do_case_action() and pl.carried_case.is_empty() and pale.cargo_qty == 5, "...and back down")

	ts.found = {"farm_willow": true}
	pl.do_case_action()
	var m = _menu(pl)
	_check(m != null and ms.is_open() and pale.cargo_qty == 5, "taproom found: a menu, nothing taken yet")
	await process_frame
	var panel: Control = m._menu.get_child(1)
	_check(Rect2(0, 0, 1280, 720).encloses(panel.get_global_rect()), "the menu fits the screen (%d px tall)" % int(panel.size.y))
	_check(_press(m, "Move it") and not pl.carried_case.is_empty() and ts.carried_cans() == 0 and not ms.is_open(), "Move it: one case to move, menu shut")
	pl.do_case_action()
	_check(_menu(pl) == null and pale.cargo_qty == 5, "setting it down needs no menu")

	for i in 2:
		pl.do_case_action()
		_check(_press(_menu(pl), "Take it to the trail"), "Take it to the trail (%d)" % (i + 1))
	_check(ts.carried_cans() == 48 and pale.cargo_qty == 3, "2 cases = 48 beers, off the pallet")
	_check(is_equal_approx(float(ts.carried["Test Pale"].q), 82.0), "it keeps its quality")
	_check(pl._cases_view.cases().size() == 2 and pl._cases_view.note_text() == "For the trail: 2 cases of Test Pale (cans)", "2 in his arms, and the note says so")
	pl.do_case_action()
	m = _menu(pl)
	_check(not _press(m, "Take it") and not _press(m, "Move it"), "no third case")
	m._close()
	_check(ts.carried_cans() == 48 and not ms.is_open(), "Close does nothing")

	# another scene, and a save
	var saved: Dictionary = JSON.parse_string(JSON.stringify(ts.get_save_data()))
	ts.carried = {}
	ts.load_save_data(saved)
	var pl2 = _player()
	_check(pl2._cases_view.cases().size() == 2 and pl2._cases_view._note.visible, "still carrying them in the forest and after a save")
	pl2.free()

	# back
	pl.do_case_action()
	_check(_press(_menu(pl), "Put a case of Test Pale back") and pale.cargo_qty == 4 and ts.carried_cans() == 24, "put one back")
	pl.global_position = Vector2(900, 570)
	pl.do_case_action()
	m = _menu(pl)
	_check(not _press(m, "Put a case") and not _press(m, "Take it"), "not on another beer's pallet, and no room for bottles")
	m._close()
	pl.global_position = Vector2(1300, 570)
	pl.do_case_action()
	_check(_press(_menu(pl), "Put a case") and empty.cargo_qty == 1 and str(empty.get_meta("packaged_beer_data").recipe_name) == "Test Pale" and ts.carried.is_empty(), "an empty pallet takes it")
	_check(not pl._cases_view._note.visible and pl._cases_view.cases().is_empty(), "arms empty, note gone")
	pl.global_position = Vector2(900, 570)
	pl.do_case_action()
	_check(_press(_menu(pl), "Take it") and stout.cargo_qty == 2 and ts.carried_list()[0].pkg == "bottle", "a case of bottles")
	_check(ts.unpack_case("Test Stout (bottles)") and ts.carried.is_empty(), "bottles come back out")

	# the brewery computer's button does the same
	current_scene.add_child(load("res://scripts/brewing/beer_keg.gd").new())   # a keg = the brewery's stock is live
	await process_frame
	_check(ts.pack_from_pallets("Test Pale", 1) == "" and str(ts.carried_list()[0].bd.label_color) == "#cc8844", "packed on the computer: same case, same label")
	pl.global_position = Vector2(2000, 2000)
	_check(not pl.do_case_action(), "no pallet here: E does nothing")

	ts.load_save_data(was)
	print("[CASES] %s" % ("ALL PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(1 if _fails else 0)
