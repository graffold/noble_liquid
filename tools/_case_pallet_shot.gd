# Finished-case pallets in the brewery drawn with the delivery van's cardboard cases
# (needs a window):   Godot --path . -s res://tools/_case_pallet_shot.gd -- out=<dir>
# Spawns a full can pallet, a part-packed bottle pallet and a full 750 ml pallet
# beside the keg storage, then checks every case footprint stays on its deck.
extends SceneTree

var OUT := "user://"
var _scene = null
var _f := 0
var _cam: Camera2D = null
var _pals: Array = []

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _shot(n: String) -> void:
	root.get_texture().get_image().save_png(OUT + n + ".png")
	print("[shot] ", n)

func _case_pallet(pos: Vector2, cargo: String, qty: int, beer: Dictionary) -> void:
	var p = load("res://scripts/logistics/pallet.gd").new()
	p.name = "ShotCases_" + cargo
	p.set_meta("packaged_beer_data", beer)
	_scene.add_child(p)
	p.global_position = pos
	p.load_cargo(cargo, qty)
	_pals.append(p)

func _check_fit() -> void:
	var CLV = load("res://scripts/brewing/case_load_view.gd")
	var bad := 0
	var n := 0
	for p in _pals:
		var deck := Rect2(-Vector2(p._pw(), p._pd()) * 0.5, Vector2(p._pw(), p._pd()))
		var s: Vector3 = CLV.CASE_SIZE[p.cargo_var]
		for sl in CLV.all_slots(p.cargo_var, p.cargo_qty):
			n += 1
			var sz: Vector3 = Vector3(s.z, s.y, s.x) if sl["portrait"] else s
			var ky: float = CLV.depth_k(p.cargo_var)
			var c := Vector2(sl["pos"].x * 64.0 / 48.0, sl["pos"].y * ky + CLV.y_shift_px(p.cargo_var, p._pd()))
			var r := Rect2(c - Vector2(sz.x * 64.0 / 48.0, sz.z * ky) * 0.5,
				Vector2(sz.x * 64.0 / 48.0, sz.z * ky)).grow(-0.01)
			if not deck.encloses(r):
				bad += 1
				print("[casefit] OVERHANG ", p.name, " ", r)
		print("[casefit] %s: %d cases, view=%s" % [p.name, p.cargo_qty, p.get_node_or_null("CaseLoadView") != null])
	print("[casefit] cases=%d overhang=%d" % [n, bad])

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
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
	match _f:
		40:
			var st = _scene.find_child("KegsStorage", true, false)
			if st == null:
				print("[caseshot] KegsStorage NOT FOUND"); return true
			var base: Vector2 = st.global_position + Vector2(0, -190)
			_case_pallet(base + Vector2(-90, 0), "can_cases_full", 100,
				{"recipe_name": "Collab Pale Ale", "label_color": "d9822b", "target_style": "pale_ale", "starter": true})
			_case_pallet(base, "bottle_cases_full", 23,
				{"recipe_name": "Collab Blonde Ale", "label_color": "f2d16b", "target_style": "blonde", "starter": true})
			_case_pallet(base + Vector2(90, 0), "bottle750_cases_full", 35,
				{"recipe_name": "Collab Porter", "label_color": "3b2316", "target_style": "porter", "starter": true})
			var pl = _scene.find_child("Player", true, false)
			if pl: pl.global_position = base + Vector2(170, 20)
			_cam = Camera2D.new(); _cam.zoom = Vector2(3.4, 3.4)
			_scene.add_child(_cam)
			_cam.global_position = base + Vector2(0, -20)
			_cam.make_current()
		85:
			_cam.make_current()
		100:
			_check_fit()
			_shot("case_pallets_brewery")
			_cam.zoom = Vector2(6.0, 6.0)
			_cam.global_position = _pals[0].global_position + Vector2(20, -25)
		110:
			_shot("case_pallets_brewery_close")
			return true
	return false
