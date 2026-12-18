# Auto forklift (AGV) in the REAL brewery: upgrades the Can Line to the 50 BBL auto
# cell, gives it one AGV + two full case pallets on the outfeed, and snapshots the
# robot routing through the brewery and the cold-room door. Needs a window:
#   Godot --path . -s res://tools/_agv_shot.gd -- out=<dir>/
# Writes agv_1.png .. agv_4.png and prints where the pallets ended up.
extends SceneTree

var OUT := "user://"
var _scene = null
var _f := 0
var _cam: Camera2D = null
var _line = null
var _p1 = null
var _p2 = null
var _shots := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)


func _case_pallet(at: Vector2):
	var p = load("res://scripts/logistics/pallet.gd").new()
	_scene.add_child(p)
	p.global_position = at
	p.load_cargo("can_cases_full", 100)
	p.set_meta("packaged_beer_data", {"recipe_name": "Hoppy Moon", "package_type": "can", "label_color": "#3388dd"})
	return p


func _shot(tag: String) -> void:
	for c in root.find_children("*", "CanvasLayer", true, false):
		c.visible = false
	root.get_texture().get_image().save_png(OUT + "agv_%s.png" % tag)
	print("[shot] agv_", tag)


func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		root.get_node("/root/FixtureMover").agvs = []
		_scene = load("res://scenes/main.tscn").instantiate()
		root.add_child(_scene)
		current_scene = _scene
		return false
	if _f >= 30:
		# A fresh game opens the "Name Your Brewery" prompt, which pauses the tree.
		for c in root.find_children("*", "CanvasLayer", true, false):
			if c.get_script() != null \
					and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
				c.queue_free()
		var ms = root.get_node_or_null("MenuStack")
		if ms: ms._depth = 0
		paused = false
	if _f == 40:
		var em = root.get_node_or_null("EconomyManager")
		if em and "money" in em:
			em.money = 500000.0
		_line = _scene.find_child("CanLine", true, false)
		_line.global_position = Vector2(700, 760)   # leaves an aisle to the storage row
		_line.apply_upgrade(2)
		_cam = Camera2D.new()
		_cam.zoom = Vector2(0.72, 0.72)
		_scene.add_child(_cam)
		_cam.global_position = Vector2(920, 520)
		_cam.make_current()
	if _f == 60:
		var outs: Array = _line._lanes.filter(func(l): return l.is_output)
		_p1 = _case_pallet(_line.global_position + outs[0].offset)
		_p2 = _case_pallet(_line.global_position + outs[1].offset)
		var fm = root.get_node("/root/FixtureMover")
		fm.agvs = [[960.0, 640.0]]
		load("res://scripts/logistics/auto_forklift.gd").ensure_fleet(self)
	if _f == 75:
		_shot("1_start")
	if _cam != null and is_instance_valid(_cam) and not _cam.is_current():
		_cam.make_current()
	if _f > 75 and _f % 150 == 0 and _shots < 14:
		_shots += 1
		_shot("%d_route" % (_shots + 1))
	if _f == 2300:
		var sg = root.get_node("/root/SiteGrid")
		var cold: Rect2 = sg.cold_box_rect()
		print("[agv] cold room ", cold)
		print("[agv] pallet1 at ", _p1.global_position, " in cooler=", cold.has_point(_p1.global_position))
		print("[agv] pallet2 at ", _p2.global_position, " in cooler=", cold.has_point(_p2.global_position),
			" stacked=", _p2.stacked_on == _p1 or _p1.stacked_on == _p2)
		var ins: Array = _line._lanes.filter(func(l): return not l.is_output)
		print("[agv] infeed staged=", ins[0].pallet != null, " empties pads=", _line._seated(false).size())
		for a in get_nodes_in_group("auto_forklifts"):
			print("[agv] ", a.name, ": ", a.status_text, " at ", a.global_position, " state=", a.state, " path=", a._path.size(), " carried=", a.carried, " job_pallet=", a.job.get("pallet"), " valid=", a._job_still_valid() if not a.job.is_empty() else "-", " timer=", a._timer, " paused=", paused, " ets=", Engine.time_scale, " pm=", a.process_mode, " can_process=", a.can_process())
		_shot("5_done")
		return true
	return false
