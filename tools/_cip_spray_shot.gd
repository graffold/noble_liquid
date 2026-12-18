# CIP spray-ball review shots on the RENDERED FVs (needs a window):
#   Godot --path . -s res://tools/_cip_spray_shot.gd -- <out_dir>
# cip_spray_upright.png  5/15/30/50/100/250 BBL upright FVs, static/rotary/gammajet, caustic running
# cip_spray_styles.png   stubby + horizontal FVs, sani running
# cip_spray_bbt.png      bright tanks CIPing
extends SceneTree

var out_dir := ""
var _scene: Node = null
var _f := 0
var _cam: Camera2D
var VF
var VS
var _row: Array = []

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	out_dir = a[0] if a.size() > 0 else OS.get_user_data_dir()
	root.size = Vector2i(1800, 1000)

func _shot(n: String) -> void:
	root.get_texture().get_image().save_png(out_dir.path_join(n))
	print("[shot] ", n)

func _art_rect(t: Node) -> Rect2:
	var a = t.get_node_or_null("TankArt")
	if a == null or a.texture == null:
		var v = t.get_node_or_null("Visual")
		if v:
			return Rect2(v.global_position + Vector2(0, -20), v.size + Vector2(0, 60))
		return Rect2(t.global_position, Vector2.ONE)
	return Rect2(a.global_position + a.offset * a.scale, a.texture.get_size() * a.scale)

func _frame_on(tanks: Array, pad: float = 40.0) -> void:
	var r := _art_rect(tanks[0])
	for t in tanks:
		r = r.merge(_art_rect(t))
	r = r.grow(pad)
	_cam.global_position = r.get_center()
	var z := minf(1800.0 / r.size.x, 1000.0 / r.size.y)
	_cam.zoom = Vector2(z, z)

func _spawn_fvs(specs: Array, y: float, id0: int) -> Array:
	var br = _scene.find_child("Brewery", true, false)
	var x := 3000.0
	var out: Array = []
	var id := id0
	for s in specs:   # [bbl, form/orientation, tier, phase]
		var d = VF.horizontal_dims(s[0]) if s[1] == "horizontal" else VF.fermentor_dims(s[0], s[1])
		var t = VF.create_fermentor(id, float(s[0]), Vector2(x, y), d)
		br.add_child(t)
		t.cip_sprayball = s[2]
		t.cip_phase = s[3]
		t.cip_start_gm = t._now_gm()
		t.cip_end_gm = t.cip_start_gm + 6000.0
		x += VS.footprint_size_px(d.footprint_tiles) + 70.0
		id += 1
		out.append(t)
	return out

func _spawn_bbts(specs: Array, y: float, id0: int) -> Array:
	var br = _scene.find_child("Brewery", true, false)
	var x := 3000.0
	var out: Array = []
	var id := id0
	for s in specs:   # [bbl, tier, phase]
		var d = VF.bright_tank_dims(s[0])
		var t = VF.create_bright_tank(id, float(s[0]), Vector2(x, y), d)
		br.add_child(t)
		t.cip_sprayball = s[1]
		t.cip_phase = s[2]
		t.cip_start_gm = t._now_gm()
		t.cip_end_gm = t.cip_start_gm + 6000.0
		x += VS.footprint_size_px(d.footprint_tiles) + 70.0
		id += 1
		out.append(t)
	return out

var _imgs: Dictionary = {}
var _checked := 0
var _outside := 0

## Every jet hit / trail point / drip must land on an opaque pixel of the tank's own render.
func _check_inside() -> void:
	for fx in root.find_children("CipFx", "", true, false):
		var t = fx.tank
		var art = t.get_node_or_null("TankArt")
		if art == null:
			continue
		var key: String = t.art_key() if t.has_method("art_key") else TankArtRig.bbt_key(t.capacity_bbl)
		var dir: String = "fermentors" if t.has_method("art_key") else "tanks"
		if not _imgs.has(key):
			_imgs[key] = (load("res://assets/%s/%s_idle.png" % [dir, key]) as Texture2D).get_image()
		var img: Image = _imgs[key]
		var pts: Array = []
		for j in fx._jets():
			pts.append(j["b"])
		for k in fx._trails.keys():
			for e in fx._trails[k]:
				pts.append(e["p"])
		for d in fx._drops:
			pts.append(fx._drop_pos(d))
		for p3 in pts:
			var g: Vector2 = fx.to_global(fx._p(p3))
			var px: Vector2 = art.to_local(g) / 1.0 - art.offset
			var ix := int(px.x)
			var iy := int(px.y)
			_checked += 1
			if ix < 0 or iy < 0 or ix >= img.get_width() or iy >= img.get_height() or img.get_pixel(ix, iy).a < 0.5:
				_outside += 1
				if _outside <= 8:
					print("[out] %s tier=%s p=%s px=%s" % [key, t.cip_sprayball, p3, px])

func _process(_dt: float) -> bool:
	_f += 1
	if _f > 60 and _f % 3 == 0:
		_check_inside()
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
		var pl = _scene.find_child("Player", true, false)
		if pl: pl.global_position = Vector2(700, 650)
		_cam = Camera2D.new()
		_scene.add_child(_cam)
		_cam.make_current()
		_row = _spawn_fvs([[5, "normal", "static", "caustic_running"], [15, "normal", "rotary", "caustic_running"],
			[30, "normal", "gammajet", "caustic_running"], [50, "normal", "static", "sani_running"],
			[100, "normal", "rotary", "sani_running"], [250, "normal", "gammajet", "caustic_running"]], 2400.0, 300)
		_frame_on(_row)
	if _f == 130:
		_shot("cip_spray_upright.png")
	if _f == 137:
		_shot("cip_spray_upright_b.png")
		_row = _spawn_fvs([[15, "stubby", "static", "sani_running"], [100, "stubby", "gammajet", "caustic_running"],
			[30, "horizontal", "rotary", "caustic_running"], [120, "horizontal", "gammajet", "sani_running"]], 3600.0, 320)
		_frame_on(_row)
	if _f == 200:
		_shot("cip_spray_styles.png")
		# zoom on the 250
		var big = _scene.find_child("FV305", true, false)
		for t in get_root().find_children("*", "", true, false):
			if t.get("tank_id") == 305:
				big = t
		if big:
			_frame_on([big], 10.0)
	if _f == 240:
		_shot("cip_spray_250.png")
		_row = _spawn_bbts([[5, "static", "caustic_running"], [15, "rotary", "caustic_running"], [30, "gammajet", "sani_running"],
			[50, "static", "sani_running"], [100, "rotary", "caustic_running"], [250, "gammajet", "caustic_running"]], 5200.0, 400)
		_frame_on(_row)
		return false
	if _f == 330:
		_shot("cip_spray_bbt.png")
		print("[inside] checked %d points, %d outside the tank render" % [_checked, _outside])
		quit(0)
	return false
