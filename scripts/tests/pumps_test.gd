# pumps_test.gd — centrifugal, lobe and diaphragm pumps (scripts/automation/cip_pump.gd), each on a
# pathway and on a dosing jug.
# Run: godot --headless --path . --script res://scripts/tests/pumps_test.gd [-- <screenshot dir>]
extends SceneTree

var _fails := 0
var L
var P
var CT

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
	var inv := root.get_node("CraftingInventory")
	var works := root.get_node("TankAutomation")
	P = load("res://scripts/automation/cip_pump.gd")
	CT = load("res://scripts/automation/chem_tank.gd")
	_dosing()
	root.get_node("SaveSystem").active_slot = -1
	fm.gear = []
	fm.cip_loops = []
	fm.cip_valves = {}
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	em.money = 50000.0
	root.get_node("CipSupplies").active_cips.clear()

	for kind in P.KINDS:
		_check(load("res://scripts/data/crafting_recipe_database.gd").find_recipe("metal", P.KINDS[kind]["item"]) != null, "the metal shop makes the %s pump" % kind)

	# -- on a pathway
	var one = Gear.put(self, "cip_pathway_auto", _free_spot(Gear), false)
	var s: Dictionary = one.entry[4]
	one.get_node("Interact").interact_from_manager()
	await _frames(2)
	var menu = current_scene.get_node("HotWaterTankMenu")
	await _shot("path_centrifugal", 6)
	var had: float = em.money
	menu._pumps["lobe"].pressed.emit()
	_check(s["pump"] == "lobe" and em.money == had - P.KINDS["lobe"]["buy"] and inv.get_count("centrifugal_pump") == 0, "a lobe pump is bought and fitted, and the pathway's own one stays by it")
	await _shot("path_lobe", 6)
	inv.add("dosing_pump")
	had = em.money
	menu._pumps["diaphragm"].pressed.emit()
	_check(s["pump"] == "diaphragm" and em.money == had and inv.get_count("lobe_pump") == 1 and inv.get_count("dosing_pump") == 0, "one off the shelf goes on for nothing, and the lobe pump goes back")
	await _frames(3)
	var r: Rect2 = menu.find_children("*", "PanelContainer", true, false)[0].get_global_rect()
	_check(r.position.y >= 0.0 and r.end.y <= 720.0 and r.end.x <= 1280.0, "the menu fits the screen (%s)" % r)
	await _shot("path_diaphragm", 6)
	menu._pumps["centrifugal"].pressed.emit()
	_check(s["pump"] == "centrifugal" and em.money == had and inv.get_count("dosing_pump") == 1, "and its own one goes back on for nothing")
	menu._close()
	await _frames(2)

	# -- a clean with each
	var fv = L.vessels()[0]
	var a: String = L.end_of(fv)
	s["hose_on"] = {"out": a, "back": a}
	for cart in get_nodes_in_group("cip_pump"):
		cart.global_position = Vector2(9000, 9000)
	var took := {}
	for kind in P.KINDS:
		s["pump"] = kind
		var p = await _open(fv)
		p._pick_water_source()
		took[kind] = {"gal": p._fill_target, "min": p._min_water}
		_to_caustic(p)
		took[kind]["minutes"] = p._required_minutes
		if kind == "diaphragm":
			await _shot("weak_wash", 6)
		_button_in(p, "Start Caustic").pressed.emit()
		await _frames(3)
		took[kind]["gpm"] = works.flow_rate(1, "out")
		fv.cip_inputs.merge({"caustic_run_minutes": 999, "did_caustic": true, "did_rinse": true, "did_sani": true, "beer_stone": 0.0}, true)
		took[kind]["band"] = load("res://scripts/brewing/cip_session.gd").from_inputs(fv.cip_inputs).compute()["band"]
		fv.cip_phase = "idle"
		fv.cip_inputs = {}
		fv._sync_cip_registry()
	print(took)
	_check(took["centrifugal"]["band"] == "proper" and took["lobe"]["band"] == "proper" and took["diaphragm"]["band"] == "poor", "a small tank is cleaned by either big pump, and not by a diaphragm pump")
	_check(took["lobe"]["gal"] < took["centrifugal"]["gal"] and took["lobe"]["gpm"] == took["centrifugal"]["gpm"], "the lobe pump does it with less water")
	_check(took["diaphragm"]["gpm"] == 5.0 and took["diaphragm"]["minutes"] > took["centrifugal"]["minutes"], "a diaphragm pump is slow")
	_check(P.share({"pump": "lobe"}, 90.0) < P.WEAK and P.share({}, 90.0) == 1.0, "a huge tank is too much for a lobe pump, not for the cart")

	# -- on a dosing jug
	s["pump"] = "centrifugal"
	var tank = Gear.put(self, "caustic_tank", _free_spot(Gear), false)
	var t: Dictionary = tank.entry[4]
	inv.add("centrifugal_pump")
	var lobes: int = inv.get_count("lobe_pump")
	tank.get_node("Interact").interact_from_manager()
	await _frames(2)
	menu = current_scene.get_node("HotWaterTankMenu")
	menu._pumps["centrifugal"].pressed.emit()
	_check(t["doser"] and t["doser_pump"] == "centrifugal" and t["rate"] >= 320.0 and inv.get_count("centrifugal_pump") == 0, "a centrifugal pump goes on the jug too")
	await _shot("dose_centrifugal", 6)
	menu._pumps["lobe"].pressed.emit()
	_check(t["doser_pump"] == "lobe" and inv.get_count("centrifugal_pump") == 1 and inv.get_count("lobe_pump") == lobes - 1, "swapping puts the old one on the shelf")
	menu._dials["rate"]["slider"].value = 90.0
	await _shot("dose_lobe", 6)
	menu._close()
	await _frames(2)
	tank.get_node("Interact").interact_from_manager()
	await _frames(2)
	menu = current_scene.get_node("HotWaterTankMenu")
	_check(t["rate"] == 90.0 and menu._dials["rate"]["slider"].value == 90.0, "its rate is still there when the menu opens again")
	menu._pumps["lobe"].pressed.emit()
	_check(not t["doser"] and inv.get_count("lobe_pump") == lobes, "pressing the one that's on takes it off")
	menu._pumps["diaphragm"].pressed.emit()
	await _shot("dose_diaphragm", 6)
	menu._close()
	await _frames(2)
	s["pump"] = "lobe"
	one.take_away()
	tank.take_away()
	_check(inv.get_count("lobe_pump") == lobes + 1 and inv.get_count("dosing_pump") == 1, "picked up, the pumps go back on the shelf")
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)

## The same 60 gallons, dosed to 2% by each pump: by the water coming in, and by the meter.
func _dosing() -> void:
	var blind := {}
	var read := {}
	var slow := {}
	for kind in P.KINDS:
		blind[kind] = _dose(kind, false, 20.0)
		read[kind] = _dose(kind, true, 20.0)
		slow[kind] = _dose(kind, true, 5.0)
	print("by the gallon %s   by the meter %s   round slowly %s" % [blind, read, slow])
	_check(absf(blind["diaphragm"] - 2.0) < 0.01 and blind["centrifugal"] > 2.2, "by the gallon, a diaphragm pump is exact and a centrifugal one isn't")
	_check(read["diaphragm"] < 2.2 and read["centrifugal"] > read["diaphragm"] + 0.3, "by the meter, the centrifugal one goes far past the target")
	_check(blind["lobe"] >= 2.0 and blind["lobe"] < blind["centrifugal"] and read["lobe"] < read["centrifugal"] and read["lobe"] > read["diaphragm"], "a lobe pump is in between")
	_check(slow["diaphragm"] >= read["diaphragm"], "going round slowly mixes slowly, so it overshoots more")

func _dose(kind: String, metered: bool, gpm: float) -> float:
	var s: Dictionary = CT.new_state("caustic", false)
	s.merge({"box": true, "doser": true, "doser_pump": kind, "gal": 0.0, "loop_gpm": gpm, "rate": P.KINDS[kind]["lo"] * 2.0}, true)
	if metered:
		s.merge({"gal": 60.0, "loops": true, "meters": "back", "can_read": true}, true)
		CT.step(s, 180.0, {}, 9999.0)
	else:
		s["open"] = true
		s["valve"] = false
		while s["gal"] < 60.0:
			CT.step(s, 0.1, {}, 9999.0)
	return CT.pct_of(s["oz"], s["gal"])

func _open(fv):
	fv.is_clean = false
	var p = load("res://scripts/brewing/cip_popup.gd").new()
	root.add_child(p)
	p.open_for_tank(fv)
	p.set_process(false)
	await _frames(2)
	return p

func _to_caustic(p) -> void:
	p._water_gal = p._fill_target
	p._caustic_dosed = true
	p._caustic_oz_poured = 20.0
	p._stage = p.Stage.CAUSTIC
	p._show_stage()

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
