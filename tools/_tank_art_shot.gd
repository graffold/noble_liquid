# Bright tank + brewhouse art review shots (needs a window):
#   Godot --path . -s res://tools/_tank_art_shot.gd -- <out_dir>
# 1 bbt_row.png      the bright tanks 5 / 15 / 50 / 100 / 250, two painted
# 2 bbt_see.png      see-through: four 50 BBL BBTs at 1/4, 1/2, 3/4, full (stacked batches)
# 3 bh_start.png     the starter brewhouse in the brewery
# 4 bh_sizes.png     15 + 50 BBL brewhouses, the 50 painted
# 5 bh_see.png       player behind the 15's mash tun holding mash (see-through)
extends SceneTree

var out_dir := ""
var _scene: Node = null
var _f := 0
var _cam: Camera2D
var _pl: Node2D
var VF
var VS

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	out_dir = a[0] if a.size() > 0 else OS.get_user_data_dir()
	root.size = Vector2i(1600, 900)

func _shot(n: String) -> void:
	root.get_texture().get_image().save_png(out_dir.path_join(n))
	print("[shot] ", n)

func _art_rect(t: Node) -> Rect2:
	var a = t.get_node_or_null("TankArt")
	if a == null or a.texture == null:
		return Rect2(t.global_position, Vector2.ONE)
	return Rect2(a.global_position + a.offset * a.scale, a.texture.get_size() * a.scale)

func _frame_on(nodes: Array, pad: float = 60.0) -> void:
	var r := _art_rect(nodes[0])
	for t in nodes:
		r = r.merge(_art_rect(t))
	r = r.grow(pad)
	_cam.global_position = r.get_center()
	var z := minf(1600.0 / r.size.x, 900.0 / r.size.y)
	_cam.zoom = Vector2(z, z)

func _vessels(site: Node) -> Array:
	return site.get_children().filter(func(n): return n.get_node_or_null("TankArt") != null)

func _process(_dt: float) -> bool:
	_f += 1
	if _cam and not _cam.is_current():
		_cam.make_current()
	if _f == 1:
		VF = load("res://scripts/brewing/vessel_factory.gd")
		VS = load("res://scripts/brewing/vessel_silhouette.gd")
		_scene = load("res://scenes/main.tscn").instantiate()
		root.add_child(_scene)
		current_scene = _scene
		return false
	if _f >= 30 and _f < 60:
		for c in root.find_children("*", "CanvasLayer", true, false):
			if c.get_script() != null \
					and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
				c.queue_free()
		var ms = root.get_node_or_null("MenuStack")
		if ms: ms._depth = 0
		paused = false
	if _f == 40:
		_pl = _scene.find_child("Player", true, false)
		_cam = Camera2D.new()
		_scene.add_child(_cam)
		_cam.make_current()
		var br = _scene.find_child("Brewery", true, false)
		var x := 1500.0
		var ts := []
		var id := 90
		for sz in [5, 15, 50, 100, 250]:
			var d = VF.bright_tank_dims(sz)
			var t = VF.create_bright_tank(id, float(sz), Vector2(x, 900), d)
			br.add_child(t)
			ts.append(t)
			x += VS.footprint_size_px(d.footprint_tiles) + 50.0
			id += 1
		set_meta("bbts", ts)
		if _pl: _pl.global_position = Vector2(1300, 1000)
	if _f == 55:
		var ts: Array = get_meta("bbts")
		ts[2].set_paint({"body": {"c": [0.11, 0.18, 0.42], "f": 2}, "trim": {"c": [0.86, 0.68, 0.26], "f": 3}, "fit": {"c": [1, 1, 1], "f": 5}})
		ts[3].set_paint({"body": {"c": [0.16, 0.40, 0.23], "f": 7}, "trim": {"c": [0.93, 0.88, 0.75], "f": 7}, "fit": {"c": [0.80, 0.46, 0.26], "f": 6}})
		_frame_on(ts)
		for t in ts:
			var v = t.get_node_or_null("FrontValve")
			print("[tank] %s art=%s valve=%s" % [t.name, t.uses_art(), v.position if v else "none"])
	if _f == 75:
		_shot("bbt_row.png")
		var br = _scene.find_child("Brewery", true, false)
		var x := 1500.0
		var ts := []
		for i in 4:
			var d = VF.bright_tank_dims(50)
			var t = VF.create_bright_tank(110 + i, 50.0, Vector2(x, 1900), d)
			br.add_child(t)
			t.state = 2
			t.pints_total = 50.0 * 248.0
			t.pints_remaining = t.pints_total * float(i + 1) / 4.0
			t.batch_data = {"actual_srm": [3.0, 8.0, 16.0, 40.0][i], "recipe_name": "Test"}
			t._rig.see_force = 1.0
			ts.append(t)
			x += VS.footprint_size_px(d.footprint_tiles) + 50.0
		set_meta("see_bbts", ts)
	if _f == 85:
		_frame_on(get_meta("see_bbts"), 30.0)
		if _pl: _pl.global_position = Vector2(1200, 2200)
	if _f == 100:
		_shot("bbt_see.png")
		var sites = get_nodes_in_group("brewhouse_site")
		if sites.size() > 0:
			print("[tank] starter brewhouse %d BBL, vessels with art %d" % [sites[0].size_bbl, _vessels(sites[0]).size()])
			_frame_on(_vessels(sites[0]) if _vessels(sites[0]).size() > 0 else [sites[0]], 120.0)
	if _f == 115:
		_shot("bh_start.png")
		var br = _scene.find_child("Brewery", true, false)
		var made := []
		var x := 1700.0
		for sz in [15, 50]:
			var s := Node2D.new()
			s.set_script(load("res://scripts/brewing/brewhouse_site.gd"))
			s.name = "TestSite%d" % sz
			s.set("size_bbl", sz)
			s.position = Vector2(x, 2900)
			br.add_child(s)
			made.append(s)
			x += 700.0
		set_meta("sites", made)
	if _f == 130:
		var made: Array = get_meta("sites")
		made[1].set_paint({"body": {"c": [0.70, 0.13, 0.11], "f": 2}, "trim": {"c": [0.08, 0.08, 0.09], "f": 1}, "fit": {"c": [0.80, 0.46, 0.26], "f": 5}})
		var all := []
		for s in made:
			all.append_array(_vessels(s))
			print("[tank] site %d: %d rendered vessels" % [s.size_bbl, _vessels(s).size()])
		if all.size() > 0:
			_frame_on(all, 80.0)
	if _f == 145:
		_shot("bh_sizes.png")
		var made: Array = get_meta("sites")
		var vs := _vessels(made[0])
		for v in vs:
			if v.vessel_key == "mash_tun":
				v.contents_type = 2       # MASH
				var r := _art_rect(v)
				if _pl: _pl.global_position = Vector2(r.get_center().x, r.position.y + r.size.y * 0.42)
				_frame_on(vs, 60.0)
	if _f == 170:
		var made: Array = get_meta("sites")
		for v in _vessels(made[0]):
			if v.vessel_key == "mash_tun":
				print("[tank] mash tun see %.2f" % v._rig.see)
		_shot("bh_see.png")
		return true
	return false
