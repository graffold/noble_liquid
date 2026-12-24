# Every tank finish side by side, next to the can it should match (needs a window):
#   Godot --path . -s res://tools/_tank_finish_sheet.gd -- <out_dir>
# finish_<key>.png    one tank × every finish (factory first), can under each
# finish_sizes.png    the brushed / holographic / chrome look at every tank size
extends SceneTree

const KEYS := ["fermentors/fv_15", "fermentors/fv_250", "fermentors/fvh_60", "tanks/bbt_50", "tanks/bh_50_mash_tun"]
const COLS := [Color(0.70, 0.13, 0.11), Color(0.10, 0.50, 0.52)]
const BG := Color(0.36, 0.34, 0.33)

var out_dir := ""

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	out_dir = a[0] if a.size() > 0 else OS.get_user_data_dir()
	_run()

func _tank(key: String, c: Color, f: int) -> Sprite2D:
	var tp = load("res://scripts/brewing/tank_paint.gd")
	var s := Sprite2D.new()
	s.centered = false
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.texture = load("res://assets/%s_idle.png" % key)
	var m: ShaderMaterial = tp.make_material()
	for layer in ["lit", "metal", "mask", "liquid"]:
		m.set_shader_parameter("tex_" + layer, load("res://assets/%s_%s.png" % [key, layer]))
	m.set_shader_parameter("has_passes", true)
	var z := {"c": [c.r, c.g, c.b], "f": f}
	tp.apply(m, {"body": z, "trim": z, "fit": z})
	var mp := "res://assets/fermentors/fermentor_meta.json" if key.begins_with("ferm") else "res://assets/tanks/tank_meta.json"
	tp.apply_meta(m, JSON.parse_string(FileAccess.get_file_as_string(mp))[key.get_file()])
	s.material = m
	return s

func _save(host: Node2D, size: Vector2, path: String) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(size)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var bg := ColorRect.new()
	bg.color = BG
	bg.size = size
	vp.add_child(bg)
	vp.add_child(host)
	root.add_child(vp)
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(out_dir.path_join(path))
	print("[shot] ", path)
	vp.queue_free()

func _run() -> void:
	await process_frame
	var art = load("res://scripts/ui/livery/livery_container_art.gd")
	var names: Array = load("res://scripts/brewing/tank_paint.gd").finish_names()
	for key in KEYS:
		var host := Node2D.new()
		var sz: Vector2 = load("res://assets/%s_idle.png" % key).get_size()
		var w := maxf(sz.x, 150.0) + 8.0
		var canh := 260.0
		for f in names.size():
			var c: Color = COLS[KEYS.find(key) % COLS.size()]
			var s := _tank(key, c, f)
			s.position = Vector2(f * w + 4, 26)
			host.add_child(s)
			var l := Label.new()
			l.text = names[f]
			l.position = Vector2(f * w + 4, 0)
			host.add_child(l)
			if f > 0:
				for g in [art.body(0, f - 1, 0), art.glare(0, f - 1)]:
					if g == null:
						continue
					var t := Sprite2D.new()
					t.centered = false
					t.texture = g
					t.scale = Vector2.ONE * canh / g.get_height()
					t.position = Vector2(f * w + 4, sz.y + 34)
					if g == art.body(0, f - 1, 0):
						t.modulate = c
					else:
						var am := CanvasItemMaterial.new()
						am.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
						t.material = am
					host.add_child(t)
		await _save(host, Vector2(w * names.size(), sz.y + 40 + canh), "finish_%s.png" % key.get_file())
	var row := Node2D.new()
	var y := 0.0
	var wmax := 0.0
	for f in [5, 8, 9]:
		var x := 0.0
		var hmax := 0.0
		for key in ["fermentors/fv_5", "fermentors/fv_30", "fermentors/fv_100", "fermentors/fv_250", "fermentors/fvs_100", "fermentors/fvh_120", "tanks/bh_50_whirlpool"]:
			var s := _tank(key, COLS[1], f)
			s.position = Vector2(x, y)
			row.add_child(s)
			x += s.texture.get_width() + 10.0
			hmax = maxf(hmax, s.texture.get_height())
		y += hmax + 10.0
		wmax = maxf(wmax, x)
	await _save(row, Vector2(wmax, y), "finish_sizes.png")
	quit()
