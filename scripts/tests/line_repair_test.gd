# line_repair_test.gd — a new game starts with both lines broken, and OG's parts mend them (LineRepair).
#   Godot --headless --path . -s res://scripts/tests/line_repair_test.gd
extends SceneTree

var fail := 0
var LR

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[REPAIR] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _floor(new_game: bool) -> void:
	if current_scene != null:
		current_scene.free()
	var gm := root.get_node("GameManager")
	gm.is_new_game = new_game
	gm.lines_start_broken = new_game
	gm.skip_setup_overlays = true
	var scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for i in 30:
		await physics_frame
	paused = false

func _line(n: String):
	return current_scene.find_child(n, true, false)

func _run() -> void:
	await process_frame
	LR = load("res://scripts/brewing/line_repair.gd")
	var fm := root.get_node("FixtureMover")
	fm.supplies = {"set_out": true}                   # the gear list is this test's own: no supply rack in it
	await _floor(false)
	_check(not _line("Bottler").is_broken() and not _line("CanLine").is_broken(), "an older game's lines work")
	fm.packaging_lines = {}
	root.get_node("SaveSystem").active_slot = -1
	await _floor(true)
	_check(_line("Bottler").is_broken() and _line("CanLine").is_broken(), "both are broken when a new game starts")
	_check(LR.crate(self) == {"belt": 2, "seals": 1, "spring": 1, "roller": 1, "nozzle": 1, "hose": 1, "rolls": 1}, "the parts for both are in the crate: %s" % LR.crate(self))
	for id: String in LR.PARTS:
		_check(ResourceLoader.exists("res://assets/brewery/line_repair/%s.png" % id), "a picture of the %s" % id)
	# nobody brings it up until there's beer on its way to a bright tank
	for i in 30:
		await process_frame
	var guide = _line("Bottler")._guide
	guide.refresh()
	_check(not LR.beer_due(self) and not guide._card.visible, "no hurry while there's no beer")
	var tank = get_nodes_in_group("fermentor_tanks")[0]
	tank.state = tank.FermentorState.CONDITIONING
	tank.is_lager = false
	tank.conditioning_days = 0
	_check(not LR.beer_due(self), "three days to go: not yet")
	tank.conditioning_days = 1
	guide.refresh()
	_check(guide._card.visible and "bottling" in guide._list.text and "canning" in guide._list.text, "two days to go: a card says to fix both")
	_line("CanLine")._guide.refresh()
	_check(not _line("CanLine")._guide._card.visible, "only one card")
	tank.state = tank.FermentorState.EMPTY
	var bbt = get_nodes_in_group("bright_tanks")[0]
	bbt.state = bbt.BrightTankState.CONDITIONING
	_check(LR.beer_due(self), "and while it's in a bright tank")
	_line("Bottler")._open_menu()
	current_scene.get_node("LineRepairMenu")._close()
	await process_frame
	guide.refresh()
	_check(not guide._card.visible and _line("Bottler").is_broken(), "once they've opened one up, the card is done")
	bbt.state = bbt.BrightTankState.EMPTY
	_check(root.get_node("LessonRunner")._cond("lines_broken"), "Ron knows too")
	_check("broken" in _line("Bottler")._run.start(), "it can't be started")
	var tm := root.get_node("TimeManager")
	for n: String in ["Bottler", "CanLine"]:
		var pl = _line(n)
		pl._open_menu()
		var menu = current_scene.get_node("LineRepairMenu")
		menu.fit("hose")
		_check("Pick a machine" in menu._say.text, "%s: a part needs a machine" % n)
		var steps := 0
		while pl.is_broken() and steps < 10:
			steps += 1
			var stop: Dictionary = LR.stops_at(pl.line_type_export, pl.broken)
			menu.switch_on()
			menu._process(5.0)
			if stop.is_empty():
				break
			_check(menu._say.text == stop["stops"] and menu.at == stop["at"] and stop["look"] in menu._look.text, "%s: %s" % [stop["at"], menu._say.text])
			var was: int = pl.broken["left"].size()
			menu.fit("rolls" if stop["id"] != "rolls" else "belt" if LR.crate(self).has("belt") else "nozzle")
			_check(pl.broken["left"].size() == was, "...a wrong part isn't used up")
			if steps == 2:                                    # leave it half done, save, and come back
				menu._close()
				await process_frame
				var saved: Dictionary = JSON.parse_string(JSON.stringify(fm.get_save_data()))
				fm.load_save_data(saved)
				await _floor(false)
				pl = _line(n)
				_check(pl.broken["left"].size() == was and pl.get_node_or_null("OutOfOrder") != null, "still half mended after loading: %s" % [pl.broken])
				pl._open_menu()
				menu = current_scene.get_node("LineRepairMenu")
				menu.look_at_machine(stop["at"])
			var t: float = tm.minute_of_day
			menu.fit(stop["id"])
			_check(not stop["id"] in pl.broken["left"] and fposmod(tm.minute_of_day - t, 1440.0) > 15.0, "...the %s fits, and takes a while" % stop["id"])
		_check(not pl.is_broken() and steps == 5, "%s: runs after four parts" % n)
		_check(not root.get_node("MenuStack").is_open(), "the screen closed itself")
		await process_frame
		_check(pl.get_node_or_null("OutOfOrder") == null and not "broken" in pl._run.start(), "the sign and crate are gone")
		for c in current_scene.find_children("PackagingAlert*", "CanvasLayer", true, false):
			c.free()
	_check(not fm.packaging_lines["main.tscn:Bottler"].has("broken") and LR.crate(self).is_empty(), "and it stays mended")
	var bot = _line("Bottler")
	bot.set_broken(LR.fresh(bot.line_type_export))
	bot.apply_upgrade(1)
	_check(not bot.is_broken(), "a bigger new line replaces the broken one")
	print("[REPAIR] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
