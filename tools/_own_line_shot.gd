# Pictures of a line the player lays out themselves, in the starting brewery (needs a window):
#   Godot --path . --fixed-fps 60 -s res://tools/_own_line_shot.gd -- out=<dir>/ [can]
# Writes own_line_laying.png (half laid), own_line_floor.png and own_line_menu_<part>.png
# (setting it up, with that part picked). `table` shows the packing table the player builds instead, `inside` the filler in 3D. `supplies` shows what runs out, and the forklift. `rich` fits better parts first. `up` bends the line into a
# U with the filler and labeler running up and down the screen.
# render_loop_enabled is off between pictures to save time: it needs --fixed-fps, and has to go if
# the brewery gets GPU particles.
extends SceneTree

var SHOTS := ["crew", "filler", "labeler", "belt0", "ways", "belt1", "packer", "floor"]

var OUT := "user://"
var kind := "Bottler"
var rich := false
var up := false
var _f := 0
var _pl
var _b

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): OUT = a.substr(4)
		elif a == "rich": rich = true
		elif a == "up": up = true
		elif a == "inside": SHOTS = ["filler", "inside fill", "inside purge", "inside cap", "inside all", "inside down", "inside foam", "inside star", "inside motors", "inside shared"]
		elif a == "ring": SHOTS = ["filler", "ring all", "ring star", "ring cap", "ring down", "ring big", "back", "floor"]
		elif a == "supplies": SHOTS = ["crew", "labeler", "filler", "floor", "driving"]
		elif a == "motors": SHOTS = ["filler", "inside fill", "inside waiting"]
		elif a == "table": SHOTS = ["packer", "table", "table running", "floor"]
		elif a == "can": kind = "CanLine"
	root.size = Vector2i(1280, 720)
	RenderingServer.render_loop_enabled = false

func _click(at: Vector2, up := OwnLineArt.BELT * 0.5) -> void:
	_b.point_to(_b.line.global_position + at - Vector2(0, up))
	print("  ", at, " ", _b.stage(), " ", _b.why if not _b.click() else "ok")

func _shot(n: String) -> void:
	root.get_texture().get_image().save_png(OUT + n + ".png")
	print("[shot] ", n)
	RenderingServer.render_loop_enabled = false

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		var s = load("res://scenes/main.tscn").instantiate()
		root.add_child(s)
		current_scene = s
	if _f == 300:
		for c in root.find_children("*", "CanvasLayer", true, false):
			if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
				c.queue_free()
		root.get_node("MenuStack")._depth = 0
		paused = false
		_pl = current_scene.find_child(kind, true, false)
		_b = load("res://scripts/brewing/own_line_builder.gd").start(_pl)
	if _f == 304:
		var half: float = _b._half()
		var plan := {"unload": [-264.0, -96.0, false], "labeler": [265.0, 96.0, false], "packer": [385.0, 96.0, false],
			"belts": [LineSim.new_belt([[-264.0, -96.0], [-168.0, -96.0], [-168.0, 0.0], [-half, 0.0]]), LineSim.new_belt([[half, 0.0], [144.0, 0.0], [144.0, 96.0], [240.0, 96.0]])]}
		if up:
			plan = {"face": 1, "unload": [-264.0, -150.0, 0], "labeler": [168.0, 1.0, 3], "packer": [73.0, -246.0, 2],
				"belts": [LineSim.new_belt([[-264.0, -150.0], [0.0, -150.0], [0.0, -half]]), LineSim.new_belt([[0.0, half], [0.0, 122.0], [168.0, 122.0], [168.0, 26.0]]), LineSim.new_belt([[168.0, -24.0], [168.0, -246.0], [98.0, -246.0]])]}
		var rects := [OwnLineArt.box(Vector2.ZERO, half, 50)]
		for f: Array in OwnLineArt.floor_of(plan, 1): rects.append(f[1])
		_b._look_round()
		var best := Vector2.INF
		for y in range(-960, 960, 24):
			for x in range(-960, 960, 24):
				var off := Vector2(x, y)
				if rects.all(func(r: Rect2) -> bool: return _b._room(Rect2(r.position + off, r.size)) == ""):
					if off.length() < best.length(): best = off
		print("[own line] floor ", _b._bounds, "  room at ", best)
		if best == Vector2.INF: best = Vector2.ZERO
		if up:
			_b.point_to(_pl.global_position)
			_b.turn_it()
		_click(best, 0)
		if up:
			_click(Vector2(-264, -150), 0)
			_click(Vector2(-150, -150))
			_click(Vector2(0, 0))
			_click(Vector2(0, 122))
			_click(Vector2(168, 122))
		else:
			_click(Vector2(-264, -96), 0)
			_click(Vector2(-168, -96))
			_click(Vector2(-168, 0))
			_click(Vector2(0, 0))
			_click(Vector2(144, 0))
		_b.point_to(_pl.global_position + Vector2(144, 96 - 16))
		current_scene.find_child("Player", true, false).global_position = _pl.global_position + Vector2(60, 130)
	if _f == 355: RenderingServer.render_loop_enabled = true
	if _f == 360:
		_shot("own_line_laying")
		if up:
			_click(Vector2(168, 26))
			print("  labeler ", _b.put_machine())
			_click(Vector2(168, -246))
			_click(Vector2(98, -246))
		else:
			_click(Vector2(144, 96))
			_click(Vector2(240, 96))
			print("  labeler ", _b.put_machine())
			_click(Vector2(360, 96))
		print("  packer ", _b.put_machine(), " ", _b.why)
	if _f == 370:
		root.get_node("TimeManager").set("current_hour", 12)
		_pl.own_art().set_beer_design({"container": 0, "finish": 0, "glass": 0, "base_color": "#1f3f8f", "lid_color": "#d8b23a", "crown_color": "#c0392b", "elements": []})
		_pl._run.is_running = true
		_pl.own["live"]["beer"] = ""
		_pl._run.sim.take_beer = func() -> bool: return true
		_pl._run.sim.take_empty = func() -> bool: return true
		_pl._run.sim.give_case = func() -> bool: return true
		_pl._run.sim.belt(0)["rail"] = 12.0
		_pl._run.tick_second(96.0 * 40)
		if SHOTS.size() == 4:
			_pl.own["levels"] = {"unload": 1, "labeler": 1, "packer": 3}
			_pl._run.sim.cell.example()
			_pl._run.tick_second(96.0 * 30)
		if SHOTS[0] == "crew":
			_pl._run.sim.add_person()
			if "driving" in SHOTS:
				_pl.own["roller"] = true
				_pl._run.sim.toggle_driver(3)
			else:
				_pl._run.sim.toggle_lead(3)
			_pl._run.sim.toggle_help(1)
		if rich:
			_pl.own["levels"] = {"unload": 1, "labeler": 5, "packer": 2}
			_pl.own["heads"] = {"purge": 10, "fill": 8, "cap": 3}
			_pl._run.sim.belt(1)["eye"] = true
			_pl._run.sim.set_drop("spiral")
			_pl._run.sim.belt(1)["table"] = 1 if not up else -1
			_pl.own_art().relay()
			_pl._run.tick_second(96.0 * 30)
			current_scene.get_node("OwnLineMenu")._relay()
	if _f >= 400 and _f < 400 + SHOTS.size() * 20:
		var menu = current_scene.get_node("OwnLineMenu")
		var p: String = SHOTS[(_f - 400) / 20]
		if (_f - 400) % 20 == 0:
			if p == "ways": menu._show_ways(true)
			elif p.begins_with("table"):
				_pl._run.is_running = p != "table"
				menu._build_table()
				var t = current_scene.get_node("PackCellMenu")
				if p == "table": t.press(Vector2i(2, 4))
				else:
					t._pick_tool("carrier")
					t.cursor = Vector2i(5, 1)
					t._sees = true
			elif p.begins_with("inside"):
				_pl._run.is_running = false
				if p == "inside fill":
					_pl.own["align"] = HeadAlign.fresh(_pl._run.sim.is_bottle).merged({"pitch": HeadAlign.width(_pl._run.sim.is_bottle) + 1.25, "settle": 0.6}, true)
					load("res://scripts/brewing/filler_close_up.gd").open(_pl, menu)
				var c = current_scene.get_node("FillerCloseUp")
				if p == "inside cap":
					for n in 5: c._set_heads("cap", 1)
				if p == "inside all":
					_pl.own["align"].merge({"gate": 3, "eyes": 2, "guides": true}, true)
					c._changed()
				if p in ["inside foam", "inside star"]:
					c.down = false
					_pl.own["align"] = HeadAlign.fresh(_pl._run.sim.is_bottle).merged({"pitch": HeadAlign.width(_pl._run.sim.is_bottle), "side": 0.0, "settle": 0.6, "foam": 0.45, "gate": 4 if p == "inside star" else 2, "eyes": 1 if p == "inside star" else 0}, true)
					_pl._run.sim.set_heads("cap", 6)
					c._restart()
				if p in ["inside motors", "inside shared"]:
					c.down = false
					_pl.own["align"]["gate"] = 2
					_pl.own["align"]["drive"] = {"purge": 0, "fill": 0, "cap": 1, "kinds": [1, 2, 0]} if p == "inside shared" else {"purge": 0, "fill": 1, "cap": 2, "kinds": [0, 0, 1]}
					c._show_page("Motors")
				if p == "inside down":
					c.down = true
				if p == "inside waiting":
					c.down = false
					_pl.own["align"] = HeadAlign.fresh(true).merged({"side": 0.0, "pitch": HeadAlign.width(_pl._run.sim.is_bottle), "settle": 0.6, "gate": 2, "eyes": 1}, true)
					for n in 6: c._set_heads("purge", 1)
					for n in 4: c._set_heads("fill", -1)
					c._restart()
					c._controls["eyes"].grab_focus()
				c._look_at("fill" if p in ["inside down", "inside star", "inside waiting"] else "cap" if p in ["inside foam", "inside motors"] else "all" if p == "inside shared" else p.get_slice(" ", 1))
				for i in (400 if p != "inside waiting" else 4000):                      # on until the row's being worked on, missed heads and all
					c._process(0.03)
					var r: Dictionary = c.test.row(c.view if c.view != "all" else "fill")
					if p == "inside waiting":
						if float(c.test.live.get("wait_air", 0.0)) > 0.1 and int(c.test.row("fill")["in"]) == 4 and c.test.purged()[0] > 9.0: break
						continue
					if p == "inside foam":
						if i > 200 and int(r["work"]) + int(r["in"]) > 3 and float(c.test.row("fill")["since"]) > 0.5: break
					elif i > 200 and int(r["work"]) > 0 and float(r["t"]) < 0.5: break
			elif p.begins_with("ring"):
				if p == "ring all":
					_pl._run.is_running = false
					_pl.own["ring"] = RingFiller.fresh()
					_pl.own["live"] = LineSim.blank_live()
					_pl.show_own(_pl.own)
					menu.pick("filler")
					load("res://scripts/brewing/filler_close_up.gd").open(_pl, menu)
				var c = current_scene.get_node("FillerCloseUp")
				if p == "ring big":
					_pl.own["ring"].merge({"valves": 36, "caps": 8, "speed": 9.0, "reach": 170.0, "jet": true}, true)
					c._changed()
				c.down = p == "ring down"
				c._look_at("all" if p in ["ring down", "ring big"] else p.get_slice(" ", 1))
				for i in 400: c._process(0.03)
			elif p == "back":
				current_scene.get_node("FillerCloseUp")._close()
				_pl._run.sim = _pl.own_art().sim
				_pl.own_art().running = true
				_pl._run.is_running = true
				for i in 60: _pl.own_art().sim.step(1.0)
			elif p == "floor": menu.visible = false
			elif p == "driving":
				var full = load("res://scripts/logistics/pallet.gd").new()
				full.sync_to_physics = false
				_pl.get_parent().add_child(full)
				full.global_position = _pl.global_position + Vector2(40, 190)
				full.load_cargo("empty_bottles_bulk", 99999)
				var r = load("res://scripts/logistics/pallet_runner.gd").new()
				r.line = _pl
				r.trip = "empties"
				r.person = 3
				_pl.add_child(r)
				r.global_position = _pl.global_position + Vector2(-60, 190)
				r._heading = PI * 0.5
				r.carried = full
				r.set_physics_process(false)
				r._carry_pallet()
				r.queue_redraw()
			else: menu.pick(p)
		if (_f - 400) % 20 == 10: RenderingServer.render_loop_enabled = true
		if (_f - 400) % 20 == 15: _shot("own_line_floor" if p == "floor" else "own_line_menu_" + p.replace(" ", "_"))
		if (_f - 400) % 20 == 18 and p.begins_with("table"):
			current_scene.get_node("PackCellMenu")._close()
	return _f >= 400 + SHOTS.size() * 20
