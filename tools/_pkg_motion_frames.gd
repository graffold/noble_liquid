# Frames of the starter bottling + canning lines RUNNING in the real brewery, for a
# motion preview (flipbook). Needs a window:
#   Godot --path . -s res://tools/_pkg_motion_frames.gd -- out=<dir>/ [n=20] [step=3]
# Writes motion_00.png ... (cropped to the packaging area).
extends SceneTree

var OUT := "user://"
var N := 20
var STEP := 3
var _scene = null
var _f := 0
var _k := 0
var _cam: Camera2D = null
## Optional: upgrade the Can Line to this tier first + add one AGV (big-tier clip).
var CAN_TIER := -1
var AT := Vector2(330, 950)
var ZOOM := 2.0
var CROP := Rect2i(0, 90, 99999, 330)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): OUT = a.substr(4)
		elif a.begins_with("n="): N = int(a.substr(2))
		elif a.begins_with("step="): STEP = int(a.substr(5))
		elif a.begins_with("can_tier="): CAN_TIER = int(a.substr(9))
		elif a.begins_with("zoom="): ZOOM = float(a.substr(5))
		elif a.begins_with("at="):
			var p := a.substr(3).split(",")
			AT = Vector2(float(p[0]), float(p[1]))
		elif a.begins_with("crop="):
			var c := a.substr(5).split(",")
			CROP = Rect2i(int(c[0]), int(c[1]), int(c[2]), int(c[3]))


func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		_scene = load("res://scenes/main.tscn").instantiate()
		root.add_child(_scene)
		current_scene = _scene
		return false
	if _f >= 30:
		for c in root.find_children("*", "CanvasLayer", true, false):
			if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
				c.queue_free()
		var ms = root.get_node_or_null("MenuStack")
		if ms: ms._depth = 0
		paused = false
	if _f == 40:
		# A sample beer livery (what the player makes in the livery editor): navy gloss
		# can with a GOLD lid; amber bottle with a navy label and a RED crown.
		var txt := LiveryDesign.new_text("HOPPY MOON", 34.0)
		var can_d := {"container": LiveryDesign.ContainerType.CAN_12, "finish": LiveryDesign.Finish.GLOSS,
			"base_color": "#1f3f8f", "lid_color": "#d8b23a", "crown_color": "#c0392b", "elements": [txt]}
		var bot_d := can_d.duplicate(true)
		bot_d["container"] = LiveryDesign.ContainerType.BOTTLE
		bot_d["glass"] = LiveryDesign.GlassColor.BROWN
		for nm in ["Bottler", "CanLine"]:
			var l = _scene.find_child(nm, true, false)
			if l and l.get("_art") != null:
				l.set_process(false)   # the idle line would switch its art back off every frame
				l._art.brand_color = Color(0.12, 0.25, 0.56)
				l._art.set_beer_design(can_d if nm == "CanLine" else bot_d)
		if CAN_TIER >= 0:
			var em = root.get_node_or_null("EconomyManager")
			if em and "money" in em:
				em.money = 500000.0
			var cl = _scene.find_child("CanLine", true, false)
			cl.global_position = Vector2(600, 720)
			cl.apply_upgrade(CAN_TIER)
			cl._art.set_beer_design(can_d)
			var outs: Array = cl._lanes.filter(func(l): return l.is_output)
			for i in mini(2, outs.size()):
				var p = load("res://scripts/logistics/pallet.gd").new()
				_scene.add_child(p)
				p.global_position = cl.global_position + outs[i].offset
				p.load_cargo("can_cases_full", 100)
				p.set_meta("packaged_beer_data", {"recipe_name": "Hoppy Moon", "package_type": "can", "label_color": "#1f3f8f"})
			root.get_node("/root/FixtureMover").agvs = [[1000.0, 640.0]]
			load("res://scripts/logistics/auto_forklift.gd").ensure_fleet(self)
		_cam = Camera2D.new()
		_cam.zoom = Vector2(ZOOM, ZOOM)
		_scene.add_child(_cam)
		_cam.global_position = AT
		_cam.make_current()
	if _f > 40:
		if _cam and not _cam.is_current():
			_cam.make_current()
		# keep both lines' art running (no beer source needed for the look)
		for nm in ["Bottler", "CanLine"]:
			var l = _scene.find_child(nm, true, false)
			if l and l.get("_art") != null:
				l._art.running = true
				l._art.demo_cases_per_s = 1.3
	if _f >= 70 and (_f - 70) % STEP == 0 and _k < N:
		for c in root.find_children("*", "CanvasLayer", true, false):
			c.visible = false
		var img := root.get_texture().get_image()
		var r := Rect2i(CROP.position.x, CROP.position.y, mini(CROP.size.x, img.get_width() - CROP.position.x), mini(CROP.size.y, img.get_height() - CROP.position.y))
		img.get_region(r).save_png(OUT + "motion_%02d.png" % _k)
		_k += 1
		if _k >= N:
			print("[motion] wrote ", N, " frames")
			return true
	return false
