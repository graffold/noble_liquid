# cip_lines_test.gd — what joins a cleaning pathway to the tanks (scripts/automation/cip_lines.gd):
# hoses that get moved, hard pipe, tanks piped into a loop, the menu, and the clean that needs it.
# Run: godot --headless --path . --script res://scripts/tests/cip_lines_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var L

func _initialize() -> void:
	_go.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _go() -> void:
	await process_frame
	L = load("res://scripts/automation/cip_lines.gd")
	var Gear = load("res://scripts/brewing/cellar_gear.gd")
	var fm := root.get_node("FixtureMover")
	var em := root.get_node("EconomyManager")
	var cs := root.get_node("CipSupplies")
	var tm := root.get_node("TimeManager")
	root.get_node("SaveSystem").active_slot = -1
	fm.gear = []
	fm.cip_pipes = []
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	em.money = 20000.0
	var tanks: Array = L.vessels()
	_check(tanks.size() >= 3, "there are tanks to join up (%d)" % tanks.size())
	var a: String = L.end_of(tanks[0])
	var b: String = L.end_of(tanks[1])
	var c: String = L.end_of(tanks[2])
	_check(L.vessel(a) == tanks[0] and a != b, "each has its own end")

	var one = Gear.put(self, "cip_pathway", _free_spot(Gear), false)
	var s: Dictionary = one.entry[4]
	await _frames(3)
	_check(L.reach(1).is_empty() and L.hoses_stuck(1) != "", "a bare pathway reaches nothing and has no hoses")

	# -- hoses
	s["hoses"] = true
	var before: float = tm.minute_of_day
	L.move_hoses(1, a)
	_check(L.reach(1) == [a] and absf(tm.minute_of_day - before - L.HOSE_MINUTES) < 1.0, "hoses reach one tank, and moving them takes time")
	await _frames(3)
	_check(tanks[0].get_node_or_null("CipHoses1") != null, "and they can be seen on it")
	L.move_hoses(1, b)
	await _frames(3)
	_check(L.reach(1) == [b] and tanks[0].get_node_or_null("CipHoses1") == null and tanks[1].get_node_or_null("CipHoses1") != null, "moved, they've left the first one")
	await _shot("hoses", 90)

	# -- a loop: pipe the second tank to the third, and the hoses reach both
	var cost: float = L.price(b, c)
	var had: float = em.money
	_check(L.nearest(1, c) == b and L.lay(b, c) and em.money == had - cost and cost > 200.0, "hard pipe between two tanks costs $%d" % cost)
	_check(L.reach(1) == [b, c], "hoses on one tank of a loop reach the whole loop")
	L.move_hoses(1, a)
	_check(L.reach(1) == [a], "and leave it all behind when they move")
	# -- pipe from the skid
	_check(L.lay("p1", b) and L.reach(1) == [b, c, a], "pipe from the skid reaches the loop, with the hoses free for another tank")
	_check(not L.lay("p1", c), "a tank already on the run isn't piped twice")
	em.money = 1.0
	_check(not L.lay("p1", a), "no money, no pipe")
	em.money = 20000.0
	await _frames(4)
	await _shot("hard_pipe", 90)

	# -- one clean at a time on a run, whoever's it is
	var two = Gear.put(self, "cip_pathway_auto", _free_spot(Gear), false)
	two.entry[4]["hose"] = c
	cs.set_cip_status(cs.reg_id(tanks[1]), "FV B", "caustic_running", 0.0, 10.0, 1)
	_check(L.in_use(c, 2) == "FV B" and L.in_use(a, 2) == "" and L.in_use(c, 1) == "", "a clean has the whole loop, even against another pathway")
	_check("cleaning FV B" in L.hoses_stuck(1), "and its pathway's hoses stay put")
	L.move_hoses(1, c)
	_check(L.hose_on(1) == a, "so they don't move")
	cs.clear_cip_status(cs.reg_id(tanks[1]))

	# -- the menu
	one.get_node("Interact").interact_from_manager()
	await _frames(2)
	var menu = current_scene.get_node("HotWaterTankMenu")
	_check(tanks[2].get_display_name() in menu._rule.text, "the pathway's menu says what it can clean: %s" % menu._rule.text)
	await _shot("pathway_connected", 4)
	for x in menu.find_children("*", "Button", true, false):
		if x.text.begins_with("Connect"):
			x.pressed.emit()
			break
	await _frames(4)
	menu = current_scene.get_node("CipConnectMenu")
	_check(menu != null and menu._rows.size() == tanks.size(), "it opens the list of tanks")
	menu._rows[c].pressed.emit()
	_check(L.hose_on(1) == c, "a press moves the hoses")
	await _shot("connect_hoses", 6)
	menu._modes["skid"].pressed.emit()
	had = em.money
	menu._rows[a].pressed.emit()
	_check(L.run_of("p1").has(a) and em.money < had, "or lays pipe")
	menu._rows[a].pressed.emit()
	_check(not L.run_of("p1").has(a) and em.money == had, "and takes it up for the same price")
	await _shot("connect_pipes", 6)
	menu._modes["near"].pressed.emit()
	menu._rows[a].pressed.emit()
	_check(fm.cip_pipes.back()[0].begins_with("t") and L.reach(1).has(a), "or pipes on from the nearest tank")
	menu._close()
	await _frames(2)
	_check(root.get_node("MenuStack")._depth == 0, "closing it gives the game back")

	# -- saving, and a pathway that goes
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	_check(saved["cip_pipes"].size() == fm.cip_pipes.size() and saved["gear"][0][4]["hose"] == c, "pipes and hoses are in the save")
	var old := {"pathway": 1, "factory": false, "bypass": true, "meters": []}
	load("res://scripts/automation/cip_pathway.gd").bring_up_to_date(old)
	_check(old["hoses"], "a pathway from before hoses keeps working")

	# -- the clean
	fm.cip_pipes = []
	s["hose"] = b
	two.take_away()
	for cart in get_nodes_in_group("cip_pump"):
		cart.global_position = (tanks[0] as Node2D).global_position + Vector2(5000, 0)
	var fv = tanks[0]
	fv.is_clean = false
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(fv)
	p.set_process(false)
	_check(p._path == 1 and _button_in(p, "Move the hoses here") != null and _button_in(p, "Turn Water") == null, "a clean asks for the hoses first")
	await _shot("clean_needs_hoses", 6)
	_button_in(p, "Move the hoses here").pressed.emit()
	await _frames(2)
	_check(L.hose_on(1) == a and _button_in(p, "Turn Water") != null, "and goes on once they're there")
	p._close()
	L.lay("p1", b)
	had = em.money
	one.take_away()
	_check(fm.cip_pipes.is_empty() and em.money > had, "picking the pathway up takes its pipe up")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

func _button_in(p: Node, text: String) -> Button:
	for x: Button in p.find_children("*", "Button", true, false):
		if not x.is_queued_for_deletion() and x.text.begins_with(text):
			return x
	return null

func _free_spot(Gear) -> Vector2:
	for y in range(620, 1150, 20):
		for x in range(140, 900, 20):
			if Gear.blocked(self, "cip_pathway", Vector2(x, y), false) == "":
				return Vector2(x, y)
	return Vector2.INF

func _shot(n: String, frames: int) -> void:
	if OS.get_cmdline_user_args().is_empty():
		return
	await _frames(frames)
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(n + ".png"))
