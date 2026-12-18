# In-game CIP preview (needs a window): the real brewery, a starter FV running a
# CIP with the real wheeled pump cart hooked up (hose ropes + flow) and the brewer
# beside it. Records short loops per spray head and writes ONE self-contained
# HTML flipbook (frames embedded as JPG) + a still per clip.
#   Godot --path . -s res://tools/_cip_ingame_shot.gd -- <out_dir>
extends SceneTree

const FRAMES := 24
const STEP := 3                 # game frames between captured frames (~20 fps loop at 60)
const SETTLE := 70              # frames to let hoses settle / trails build before recording

var out_dir := ""
var _scene: Node = null
var _f := 0
var _cam: Camera2D
var _pl: Node2D
var _cart: Node2D
var VF
var VS
var _clips: Array = []          # {tank_key, tier, phase, label, big}
var _ci := -1
var _clip_f := 0
var _tank: Node2D = null
var _big: Node2D = null
var _rec: Array = []            # base64 jpg strings for the current clip
var _html_clips: Array = []
var _bbt_mode := false

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	out_dir = a[0] if a.size() > 0 else OS.get_user_data_dir()
	root.size = Vector2i(1600, 900)
	_clips = [
		{ "tier": "static",   "phase": "caustic_running", "label": "Static spray ball — caustic", "big": false },
		{ "tier": "rotary",   "phase": "caustic_running", "label": "Rotary spray ball — caustic", "big": false },
		{ "tier": "gammajet", "phase": "caustic_running", "label": "Gamma Jet — caustic", "big": false },
		{ "tier": "rotary",   "phase": "sani_running",    "label": "Rotary spray ball — sanitizer", "big": false },
		{ "tier": "rotary",   "phase": "caustic_done",    "label": "Rinse wait (hooked up, pump quiet)", "big": false },
		{ "tier": "gammajet", "phase": "caustic_running", "label": "250 BBL — Gamma Jet (scale)", "big": true },
		{ "tier": "static",   "phase": "sani_running",    "label": "250 BBL — static ball, sanitizer", "big": true },
	]
	if "bbt" in a:            # bright tanks: the brewery's own BBT + big ones for scale
		_bbt_mode = true
		_clips = [
			{ "tier": "static",   "phase": "caustic_running", "label": "BBT — static spray ball, caustic", "big": false },
			{ "tier": "rotary",   "phase": "caustic_running", "label": "BBT — rotary spray ball, caustic", "big": false },
			{ "tier": "gammajet", "phase": "sani_running",    "label": "BBT — Gamma Jet, sanitizer", "big": false },
			{ "tier": "rotary",   "phase": "caustic_done",    "label": "BBT — rinse wait (hooked up, pump quiet)", "big": false },
			{ "tier": "gammajet", "phase": "caustic_running", "label": "250 BBL BBT — Gamma Jet (scale)", "big": true },
			{ "tier": "rotary",   "phase": "sani_running",    "label": "250 BBL BBT — rotary, sanitizer", "big": true },
		]

func _cs():
	return root.get_node_or_null("CipSupplies")

func _set_cip(t: Node2D, tier: String, phase: String) -> void:
	var cs = _cs()
	cs.active_cips.clear()
	for o in [_tank, _big]:
		if o and o != t:
			o.cip_phase = "idle"
	t.cip_sprayball = tier
	t.cip_phase = phase
	t.cip_start_gm = cs.now_gm()
	t.cip_end_gm = t.cip_start_gm + 6000.0
	cs.set_cip_status(t.cip_reg_id(), t.get_display_name(), phase, t.cip_start_gm, t.cip_end_gm)

## Pump to the tank's LEFT (the rendered FVs' CIP arm + port are on the left side).
func _park_cart(t: Node2D) -> void:
	var fw: float = VS.footprint_size_px(t.footprint_tiles)
	var feet: Vector2 = t.to_global(Vector2(0, t._feet_local_y))
	_cart.global_position = feet + Vector2(-fw * 0.5 - 55.0, 18.0)
	if _pl:
		_pl.global_position = _cart.global_position + Vector2(-34.0, 10.0)

func _frame_on(t: Node2D) -> void:
	var a = t.get_node_or_null("TankArt")
	var r := Rect2(a.global_position + a.offset * a.scale, a.texture.get_size() * a.scale)
	r = r.merge(Rect2(_cart.global_position - Vector2(60, 60), Vector2(120, 90)))
	r = r.grow(30.0)
	_cam.global_position = r.get_center()
	var z := minf(1600.0 / r.size.x, 900.0 / r.size.y)
	_cam.zoom = Vector2(z, z)

func _start_clip(i: int) -> void:
	var c: Dictionary = _clips[i]
	var t: Node2D = _big if c.big else _tank
	_set_cip(t, c.tier, c.phase)
	_park_cart(t)
	_frame_on(t)
	_rec = []
	_clip_f = 0

func _grab() -> String:
	var img := root.get_texture().get_image()
	img.resize(1120, 630, Image.INTERPOLATE_LANCZOS)
	return Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.82))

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
	if _f == 45:
		_pl = _scene.find_child("Player", true, false)
		_cart = _scene.find_child("CipPump", true, false)
		var grp := "bright_tanks" if _bbt_mode else "fermentor_tanks"
		for t in get_nodes_in_group(grp):
			if t.get("tank_id") == (1 if _bbt_mode else 2):
				_tank = t
		if _tank == null:
			_tank = get_nodes_in_group(grp)[0]
		var br = _scene.find_child("Brewery", true, false)
		if _bbt_mode:
			_big = VF.create_bright_tank(250, 250.0, Vector2(3400, 1400), VF.bright_tank_dims(250))
		else:
			_big = VF.create_fermentor(250, 250.0, Vector2(3400, 1400), VF.fermentor_dims(250, "normal"))
		br.add_child(_big)
		print("[cip] tank %s cart=%s" % [_tank.name, _cart])
		_cam = Camera2D.new()
		_scene.add_child(_cam)
		_cam.make_current()
		_ci = 0
		_start_clip(0)
		return false
	if _ci < 0 or _ci >= _clips.size():
		return false
	_clip_f += 1
	if _clip_f > SETTLE and (_clip_f - SETTLE) % STEP == 0:
		_rec.append(_grab())
		if _rec.size() == 1:
			root.get_texture().get_image().save_png(out_dir.path_join(("cip_ingame_bbt_%d.png" if _bbt_mode else "cip_ingame_%d.png") % _ci))
		if _rec.size() >= FRAMES:
			_html_clips.append({ "label": _clips[_ci].label, "frames": _rec })
			print("[cip] clip %d done: %s" % [_ci, _clips[_ci].label])
			_ci += 1
			if _ci >= _clips.size():
				_write_html()
				quit(0)
			else:
				_start_clip(_ci)
	return false

func _write_html() -> void:
	var parts := PackedStringArray()
	parts.append("<!DOCTYPE html><html><head><meta charset='utf-8'><title>CIP in game — preview</title><style>body{background:#1b1c1f;color:#e8e6e1;font:15px system-ui,sans-serif;margin:24px}h1{font-size:20px;margin:0 0 4px}p{color:#a9a7a2;margin:0 0 18px}.clip{display:inline-block;margin:0 18px 26px 0;vertical-align:top}.clip img{width:560px;border-radius:6px;display:block}.clip div{margin-top:6px}</style></head><body><h1>CIP in the brewery — pump, hoses and spray heads</h1><p>Captured live from the game (real brewery, real pump cart, hose physics). Each clip loops.</p>")
	var data := PackedStringArray()
	for i in range(_html_clips.size()):
		var c: Dictionary = _html_clips[i]
		parts.append("<div class='clip'><img id='c%d'><div>%s</div></div>" % [i, c.label])
		var fr := PackedStringArray()
		for b in c.frames:
			fr.append("\"" + b + "\"")
		data.append("[" + ",".join(fr) + "]")
	parts.append("<script>const C=[" + ",".join(data) + "];let k=0;setInterval(()=>{for(let i=0;i<C.length;i++){document.getElementById('c'+i).src='data:image/jpeg;base64,'+C[i][k%C[i].length];}k++;},60);</script></body></html>")
	var f := FileAccess.open(out_dir.path_join("cip_ingame_bbt.html" if _bbt_mode else "cip_ingame_preview.html"), FileAccess.WRITE)
	f.store_string("".join(parts))
	f.close()
	print("[cip] wrote cip_ingame_preview.html")
