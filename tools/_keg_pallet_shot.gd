# Brewery keg storage close-up: pallet kegs + a few loose floor kegs drawn with the
# baked delivery-van toon keg art (needs a window):
#   Godot --path . -s res://tools/_keg_pallet_shot.gd -- out=<dir>
# Also prints whether every pallet keg's art stays inside its pallet deck.
extends SceneTree

var OUT := "user://"
var _scene = null
var _f := 0
var _cam: Camera2D = null
var _storage: Node2D = null

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _shot(n: String) -> void:
	root.get_texture().get_image().save_png(OUT + n + ".png")
	print("[shot] ", n)

## A deliberately BUSY player label: a big hop badge plus fine print, specks, a
## gradient and a tagline — what the keg simplifier has to cope with.
const BUSY_NAME := "Midnight Garden Hazy"
func _busy_design() -> Dictionary:
	var LD = load("res://scripts/ui/livery/livery_design.gd")
	var els: Array = []
	var disc: Dictionary = LD.new_shape("circle")
	disc["size"] = 0.95; disc["size_x"] = 0.95; disc["size_y"] = 0.95
	disc["color"] = "1d2a4aff"; disc["gradient"] = true; disc["color2"] = "6a3fa0ff"
	els.append(disc)
	var hop: Dictionary = LD.new_shape("hop")
	hop["size"] = 0.55; hop["size_x"] = 0.55; hop["size_y"] = 0.55; hop["color"] = "9be36aff"
	els.append(hop)
	for i in 10:                                    # little stars around the rim
		var st: Dictionary = LD.new_shape("star")
		var a: float = TAU * i / 10.0
		st["u"] = 0.5 + cos(a) * 0.36; st["v"] = 0.5 + sin(a) * 0.36
		st["size"] = 0.06; st["size_x"] = 0.06; st["size_y"] = 0.06; st["color"] = "ffe38aff"
		els.append(st)
	var t1: Dictionary = LD.new_text("MIDNIGHT GARDEN", 34.0)
	t1["v"] = 0.12; t1["color"] = "ffffffff"
	els.append(t1)
	var t2: Dictionary = LD.new_text("hazy ipa · 6.8% abv · est. 2026", 18.0)
	t2["v"] = 0.88; t2["color"] = "ffe38aff"
	els.append(t2)
	return {"elements": els}

func _loose_keg(sz: int, pos: Vector2, full_col: String, recipe: String = "Shot") -> void:
	var k = load("res://scripts/brewing/beer_keg.gd").new()
	k.keg_id = 900 + _f
	k.keg_size = sz
	k.name = "ShotKeg_%d_%d" % [sz, int(pos.x)]
	_scene.add_child(k)
	k.global_position = pos
	if full_col != "":
		k.state = 2
		k.batch_data = {"recipe_name": recipe, "label_color": full_col}
		k.pints_in_keg = k.get_capacity_pints()
		k._update_visual()

func _check_fit() -> void:
	var bad := 0
	var n := 0
	for p in root.find_children("*", "AnimatableBody2D", true, false):
		var pal = p
		if not pal.has_method("_pw"):
			continue
		var half: Vector2 = Vector2(pal._pw(), pal._pd()) * 0.5
		var deck := Rect2(-half, half * 2.0)
		for k in pal.cargo_nodes:
			if not is_instance_valid(k) or not k.is_in_group("beer_kegs"):
				continue
			n += 1
			var keg = k
			var local: Vector2 = keg.global_position - pal.global_position
			# footprint (the keg's base circle) must sit on the deck
			var d: float = keg.get_meta("top_diam", 10.0)
			var r := Rect2(local - Vector2(d, d) * 0.5, Vector2(d, d)).grow(-0.01)
			# and the upright art must not stick out past the deck's sides
			var art := keg.get_node("Visual/KegArt") as TextureRect
			var side_ok := true
			if art != null:
				var ax: float = art.global_position.x - pal.global_position.x
				side_ok = ax >= deck.position.x - 1.0 and ax + art.size.x <= deck.end.x + 1.0
			if not deck.encloses(r) or not side_ok:
				bad += 1
				print("[kegfit] OVERHANG ", keg.name, " on ", pal.name, " foot=", r, " deck=", deck, " side_ok=", side_ok)
	var art_n := 0
	for k in get_nodes_in_group("beer_kegs"):
		if k._art_active:
			art_n += 1
	print("[kegfit] pallet kegs=%d overhang=%d  kegs with art=%d / %d" % [
		n, bad, art_n, get_nodes_in_group("beer_kegs").size()])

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
			_storage = _scene.find_child("KegsStorage", true, false) as Node2D
			if _storage == null:
				print("[kegshot] KegsStorage NOT FOUND"); return true
			var base: Vector2 = _storage.global_position
			var rl = root.get_node_or_null("RecipeLibrary")
			if rl: rl.add_recipe({"name": BUSY_NAME, "label_color": "3b6fd9", "livery": _busy_design()})
			_compare()
			# loose kegs on the floor just north of the pallets: empty + full, both sizes
			_loose_keg(1, base + Vector2(-70, -85), "")
			_loose_keg(1, base + Vector2(-35, -85), "d9822b", BUSY_NAME)
			_loose_keg(0, base + Vector2(0, -85), "")
			_loose_keg(0, base + Vector2(25, -85), "3b6fd9", BUSY_NAME)
			_loose_keg(1, base + Vector2(60, -85), "f2d16b")
			# a partly-used sixtel pallet: take 3 kegs off the front-right corner
			var six = _scene.find_child("SixtelPallet", true, false)
			if six != null:
				for i in 3:
					var kk = six.cargo_nodes.pop_back()
					six.unload_cargo(1)
					kk.queue_free()
			var pl = _scene.find_child("Player", true, false)
			if pl: pl.global_position = base + Vector2(150, -90)
			_cam = Camera2D.new(); _cam.zoom = Vector2(3.4, 3.4)
			_scene.add_child(_cam)
			_cam.global_position = base + Vector2(0, -35)
			_cam.make_current()
		85:
			_cam.make_current()
		90:
			_check_fit()
			_cam.make_current()   # something re-takes the camera after a recipe is added
			_shot("keg_pallets_brewery")
			_cam.zoom = Vector2(6.0, 6.0)
			_cam.global_position = _storage.global_position + Vector2(0, -20)
		100:
			_cam.make_current()
			_shot("keg_pallets_brewery_close")
			return true
	return false

## Before / after of the busy label, pinned top-left for the screenshot.
func _compare() -> void:
	var LLL = load("res://scripts/ui/livery/livery_logo_library.gd")
	var KL = load("res://scripts/brewing/keg_logo.gd")
	var d: Dictionary = _busy_design()
	var raw = await LLL.rasterize(d)
	var simp = await LLL.rasterize(KL.simplify(d))
	var after = KL.finish_image(simp.get_image()) if simp != null else null
	var layer := CanvasLayer.new()
	layer.layer = 120
	root.add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.1, 0.12, 0.92)
	bg.position = Vector2(8, 8); bg.size = Vector2(372, 210)
	layer.add_child(bg)
	var i := 0
	for pair in [[raw, "player's label"], [after, "keg sticker"]]:
		var tr := TextureRect.new()
		tr.texture = pair[0]
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.position = Vector2(20 + i * 180, 16); tr.size = Vector2(160, 160)
		layer.add_child(tr)
		var lb := Label.new()
		lb.text = pair[1]
		lb.position = Vector2(20 + i * 180, 182)
		layer.add_child(lb)
		i += 1
