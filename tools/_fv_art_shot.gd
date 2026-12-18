# Fermentor art review shots (needs a window):
#   Godot --path . -s res://tools/_fv_art_shot.gd -- <out_dir>
# 1 fv_row.png      the four starter FVs, FV1 fermenting (blow-off bubbling)
# 2 fv_sizes.png    a temporary lineup: 15 / 50 / 100 / 250 upright + 50 stubby
# 4 fv_styles.png   stubby 15 / 100 + horizontal 30 stacked two high + 120 horizontal
# 3 fv_behind.png   the player standing behind FV2 (walk-behind window)
# 5 fv_paint.png    four painted tanks (TankPaint zones + can finishes)
# 6 fv_see.png      player behind a 50 BBL with beer: tank fades, beer shows in SRM
# 7 fv_fill.png     see-through at 1/4, 1/2, 3/4 and full (KO'd in several turns)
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

## Global rect of a tank's drawn art (TankArt sprite), or an empty rect.
func _art_rect(t: Node) -> Rect2:
	var a = t.get_node_or_null("TankArt")
	if a == null or a.texture == null:
		return Rect2(t.global_position, Vector2.ZERO)
	return Rect2(a.global_position + a.offset * a.scale, a.texture.get_size() * a.scale)

func _frame_on(tanks: Array, pad: float = 60.0) -> void:
	var r := _art_rect(tanks[0])
	for t in tanks:
		r = r.merge(_art_rect(t))
	r = r.grow(pad)
	_cam.global_position = r.get_center()
	var z := minf(1600.0 / r.size.x, 900.0 / r.size.y)
	_cam.zoom = Vector2(z, z)

func _process(_dt: float) -> bool:
	_f += 1
	if _cam and not _cam.is_current():
		_cam.make_current()          # the player's own camera keeps taking over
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
		if _pl: _pl.global_position = Vector2(700, 650)
		var fv1 = _scene.find_child("FV1", true, false)
		if fv1: fv1.state = 1
		_cam = Camera2D.new()
		_cam.zoom = Vector2(2.6, 2.6)
		_scene.add_child(_cam)
		_cam.global_position = Vector2(345, 360)
		_cam.make_current()
		var fv = _scene.find_child("FV2", true, false)
		if fv:
			print("[fv] FV2 key=%s k=%.2f ports=%s visual=%s" % [fv.art_key(), fv._art_k(), fv.art_cip_ports(), Rect2(fv.get_node("Visual").position, fv.get_node("Visual").size)])
	if _f == 70:
		_shot("fv_row.png")
		var br = _scene.find_child("Brewery", true, false)
		var x := 1500.0
		var id := 90
		for spec in [[15, "normal"], [50, "normal"], [100, "normal"], [250, "normal"], [50, "stubby"]]:
			var d = VF.fermentor_dims(spec[0], spec[1])
			var t = VF.create_fermentor(id, float(spec[0]), Vector2(x, 900), d)
			br.add_child(t)
			x += VS.footprint_size_px(d.footprint_tiles) + 40.0
			id += 1
		_cam.global_position = Vector2(1500 + 330, 830)
		_cam.zoom = Vector2(1.2, 1.2)
		if _pl: _pl.global_position = Vector2(1460, 960)
	if _f == 90:
		_shot("fv_sizes.png")
		var fv2 = _scene.find_child("FV2", true, false)
		if _pl and fv2:
			_pl.global_position = fv2.global_position + Vector2(6, -30)
			_cam.global_position = fv2.global_position + Vector2(0, -20)
			_cam.zoom = Vector2(3.2, 3.2)
	if _f == 110:
		_shot("fv_behind.png")
		var br = _scene.find_child("Brewery", true, false)
		var x := 1500.0
		var y := 1500.0
		var id := 120
		for spec in [[15, "stubby"], [100, "stubby"]]:
			var d = VF.fermentor_dims(spec[0], spec[1])
			var t = VF.create_fermentor(id, float(spec[0]), Vector2(x, y), d)
			br.add_child(t)
			if spec[0] == 15:
				t.state = 1
			x += VS.footprint_size_px(d.footprint_tiles) + 50.0
			id += 1
		var hd = VF.horizontal_dims(30)
		var lo = VF.create_fermentor(id, 30.0, Vector2(x + 90, y), hd)
		br.add_child(lo)
		var hi = VF.create_fermentor(id + 1, 30.0, Vector2(x + 90, y), hd)
		br.add_child(hi)
		hi.set_stack_below(lo)
		lo.restack_from_base()
		hi.state = 1
		var h2 = VF.create_fermentor(id + 2, 120.0, Vector2(x + 400, y + 10), VF.horizontal_dims(120))
		br.add_child(h2)
		print("[fv] stack pitch %.1f  lo=%s hi=%s  keys %s %s" % [hi.stack_pitch_px(), lo.global_position, hi.global_position, lo.art_key(), h2.art_key()])
		_cam.global_position = Vector2(x + 120, y - 60)
		_cam.zoom = Vector2(1.25, 1.25)
		if _pl: _pl.global_position = Vector2(1400, y + 60)
	if _f == 130:
		_shot("fv_styles.png")
		var br = _scene.find_child("Brewery", true, false)
		var x := 1500.0
		var y := 2300.0
		var id := 140
		var looks := [
			[[50, "normal"], {"body": {"c": [0.70, 0.13, 0.11], "f": 2}, "trim": {"c": [0.93, 0.88, 0.75], "f": 7}, "fit": {"c": [0.80, 0.46, 0.26], "f": 5}}],
			[[50, "stubby"], {"body": {"c": [0.08, 0.08, 0.09], "f": 1}, "trim": {"c": [0.86, 0.68, 0.26], "f": 3}, "fit": {"c": [1, 1, 1], "f": 5}}],
			[[30, "normal"], {"body": {"c": [0.11, 0.18, 0.42], "f": 4}, "trim": {"c": [1, 1, 1], "f": 0}, "fit": {"c": [0.86, 0.68, 0.26], "f": 6}}],
			[[30, "normal"], {"body": {"c": [0.55, 0.82, 0.68], "f": 9}, "trim": {"c": [0.42, 0.22, 0.55], "f": 8}, "fit": {"c": [0.26, 0.27, 0.29], "f": 10}}],
		]
		for lk in looks:
			var d = VF.fermentor_dims(lk[0][0], lk[0][1])
			var t = VF.create_fermentor(id, float(lk[0][0]), Vector2(x, y), d)
			br.add_child(t)
			t.set_paint(lk[1])
			x += VS.footprint_size_px(d.footprint_tiles) + 60.0
			id += 1
		var hz = VF.create_fermentor(id, 60.0, Vector2(x + 140, y), VF.horizontal_dims(60))
		br.add_child(hz)
		hz.set_paint({"body": {"c": [0.10, 0.50, 0.52], "f": 7}, "trim": {"c": [0.08, 0.08, 0.09], "f": 2}, "fit": {"c": [1, 1, 1], "f": 0}})
		set_meta("paint_tanks", br.get_children().filter(func(n): return n.get("tank_id") != null and int(n.tank_id) >= 140 and int(n.tank_id) <= 144))
		if _pl: _pl.global_position = Vector2(1400, y + 80)
	if _f == 140:
		_frame_on(get_meta("paint_tanks"))
	if _f == 150:
		_shot("fv_paint.png")
		var br = _scene.find_child("Brewery", true, false)
		var d = VF.fermentor_dims(50, "normal")
		var t = VF.create_fermentor(160, 50.0, Vector2(1500, 3200), d)
		br.add_child(t)
		t.state = 1
		t.current_bbl = 50.0
		t.actual_srm = 6.0
		t.set_paint({"body": {"c": [0.70, 0.13, 0.11], "f": 2}, "trim": {"c": [0.93, 0.88, 0.75], "f": 7}, "fit": {"c": [0.80, 0.46, 0.26], "f": 5}})
		var d2 = VF.fermentor_dims(50, "stubby")
		var t2 = VF.create_fermentor(161, 50.0, Vector2(1800, 3200), d2)
		br.add_child(t2)
		t2.state = 5
		t2.current_bbl = 25.0
		t2.actual_srm = 35.0
		set_meta("see_tanks", [t, t2])
	if _f == 158:
		var ts: Array = get_meta("see_tanks")
		_frame_on(ts, 30.0)
		var r := _art_rect(ts[0])
		if _pl: _pl.global_position = Vector2(r.get_center().x - 10, r.position.y + r.size.y * 0.45)
	if _f == 175:
		var ts: Array = get_meta("see_tanks")
		print("[fv] see %s fill_h %s  (stubby %s)" % [ts[0]._see, ts[0]._paint_mat.get_shader_parameter("fill_h"), ts[1]._see])
		_shot("fv_see.png")
		var r2 := _art_rect(ts[1])
		if _pl: _pl.global_position = Vector2(r2.get_center().x, r2.position.y + r2.size.y * 0.5)
	if _f == 200:
		var ts: Array = get_meta("see_tanks")
		print("[fv] stubby see %s fill_h %s" % [ts[1]._see, ts[1]._paint_mat.get_shader_parameter("fill_h")])
		_shot("fv_see2.png")
		var br = _scene.find_child("Brewery", true, false)
		var fills := []
		var x := 1500.0
		for i in 4:
			var d = VF.fermentor_dims(30, "normal")
			var t = VF.create_fermentor(170 + i, 30.0, Vector2(x, 3600), d)
			br.add_child(t)
			t.state = 5
			t.current_bbl = 30.0 * float(i + 1) / 4.0
			t.actual_srm = [4.0, 9.0, 18.0, 38.0][i]
			t.see_force = 1.0
			fills.append(t)
			x += VS.footprint_size_px(d.footprint_tiles) + 50.0
		set_meta("fill_tanks", fills)
	if _f == 210:
		_frame_on(get_meta("fill_tanks"), 40.0)
		if _pl: _pl.global_position = Vector2(900, 3800)
	if _f == 230:
		for t in get_meta("fill_tanks"):
			print("[fv] fill %.0f%% -> fill_h %s  valve %s" % [100.0 * t.beer_fill_fraction(), t._paint_mat.get_shader_parameter("fill_h"), t.get_node("FrontValve").position if t.get_node_or_null("FrontValve") else "none"])
		_shot("fv_fill.png")
		return true
	return false
