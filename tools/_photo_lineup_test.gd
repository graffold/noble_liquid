# tools/_photo_lineup_test.gd — the Photo Studio's lineup: many pints / cans /
# bottles of different beers, the player's own blown glass, an old photo
# converting, and a lineup staged into a camera photo. Everything in memory
# (KO-test save read only).  godot --path . res://tools/_photo_lineup_test.tscn -- <out_dir>
extends Node

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _save(out: String, nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(nm + ".png"))

func _score(ed: Node, nm: String) -> void:
	var p: Dictionary = ed.get("_photo")
	var sc: Dictionary = PostPhoto.score(p, 0.1)
	var notes: Array = []
	for n in sc["notes"]:
		notes.append(("+ " if bool(n["good"]) else "- ") + str(n["text"]))
	print("[lineup] %s items=%d score=%.2f %s" % [nm, PostPhoto.items(p).size(), float(sc["score"]), str(notes)])

func _ready() -> void:
	var out := OS.get_user_data_dir()
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1500, 900)
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 5
	ss.load_game()
	ss.active_slot = -1
	load("res://scripts/brewing/starter_brands.gd").call("ensure_recipes", get_tree())
	# a third labelled beer (in memory only)
	var rl = get_node("/root/RecipeLibrary")
	var liv: Dictionary = load("res://scripts/brewing/starter_brands.gd").call("pale_livery")
	liv = liv.duplicate(true)
	liv["base_color"] = "#5b2a86"
	rl.get("recipes").append({ "name": "Haze Test IPA", "style": "New England IPA", "srm": 4.0, "livery": liv })
	# a hand-blown glass (in memory only): pot-belly nonic in cobalt feather
	var sk = get_node("/root/GlassblowingSkill")
	var keep_design: Dictionary = (sk.get("blown_design") as Dictionary).duplicate(true)
	var keep_col: Dictionary = (sk.get("colorant_settings") as Dictionary).duplicate(true)
	(sk.get("blown_design") as Dictionary)["tulip_glass"] = { "widths": [0.50, 0.42, 0.66, 0.40, 0.30], "heights": [0.2, 0.2, 0.3, 0.2, 0.1], "volume_oz": 14.0, "has_foot": true }
	(sk.get("colorant_settings") as Dictionary)["tulip_glass"] = { "metal": "cobalt_ore", "pattern": "feather" }
	print("[lineup] my glasses: ", PostPhoto.my_glasses(), " logo=", not (get_node("/root/GameManager").get("brewery_logo") as Dictionary).is_empty())

	# 1) an OLD saved photo converts
	var old: Dictionary = { "backdrop": "river", "time": "golden", "beer": PostPhoto.beer_info("Pale Never Fails"),
		"glass_id": "nonic_pint", "glass": { "show": true, "x": 0.6, "y": 0.8, "scale": 0.4 },
		"package": { "show": true, "x": 0.35, "y": 0.79, "scale": 0.35 }, "caption": { "text": "Hi" } }
	var its: Array = PostPhoto.items(old)
	print("[lineup] old photo → %d items: %s / %s, glass=%s, old keys gone=%s" % [its.size(), str(its[0]["kind"]), str(its[1]["kind"]),
		str(its[1].get("glass_id")), str(not old.has("glass") and not old.has("package"))])

	# 2) the studio: every can & bottle + pints of two beers, one in the player's glass
	var sm = get_node("/root/SocialMediaState")
	var info: Dictionary = PostPhoto.beer_info("Pale Never Fails")
	info["packaged"] = true
	var p: Dictionary = PostPhoto.new_photo(info, "bar", 20)
	var ed: CanvasLayer = load("res://scripts/ui/post_photo_editor.gd").new()
	ed.call("setup", p, sm, "The Heights")
	get_tree().root.add_child(ed)
	await _frames(10)
	ed.call("_add_whole_lineup")
	ed.call("_add_item", "glass")
	var n: int = PostPhoto.items(ed.get("_photo")).size()
	ed.call("_set_item_beer", n - 1, "Saison Tonight")
	ed.call("_add_item", "glass")
	ed.call("_set_item_beer", n, "Haze Test IPA")
	ed.call("_set_item_glass", n, "blown:tulip_glass")
	ed.call("_arrange_row")
	ed.call("_after_lineup_change", PostPhoto.item_key(n))
	await _frames(40)
	for it in PostPhoto.items(ed.get("_photo")):
		print("[lineup]   ", PostPhoto.item_name(it), "  x=%.2f s=%.2f" % [float(it["x"]), float(it["scale"])])
	_score(ed, "bar lineup")
	await RenderingServer.frame_post_draw
	var vw: Control = ed.get("_view")
	var gr: Rect2 = vw.get_global_rect()
	var ir: Rect2 = PostPhoto.subject_rect(ed.get("_photo"), PostPhoto.item_key(n)).grow(0.10)
	var crop: Image = get_tree().root.get_texture().get_image().get_region(Rect2i(Rect2(gr.position + ir.position * gr.size, ir.size * gr.size)))
	crop.resize(crop.get_width() * 3, crop.get_height() * 3, Image.INTERPOLATE_LANCZOS)
	crop.save_png(out.path_join("blown_glass_zoom.png"))
	await _save(out, "studio_lineup")

	# 3) remove + duplicate
	ed.call("_remove_item", 0)
	ed.call("_duplicate_item", 0)
	await _frames(5)
	print("[lineup] after remove+duplicate: ", PostPhoto.items(ed.get("_photo")).size())
	ed.queue_free()
	await _frames(3)

	# 4) a camera photo with the lineup in it
	var shot: Dictionary = { "id": -1, "path": "res://assets/social/backdrops/mountain_golden.png", "label": "Test shot",
		"tags": ["forest"], "subject_score": 0.6, "luma": 0.45, "notes": [] }
	var sp: Dictionary = PostPhoto.new_shot_photo(shot, "Out & about.")
	var ed2: CanvasLayer = load("res://scripts/ui/post_photo_editor.gd").new()
	ed2.call("setup", sp, sm, "The Heights")
	get_tree().root.add_child(ed2)
	await _frames(10)
	ed2.call("_add_whole_lineup")
	ed2.call("_add_item", "glass")
	ed2.call("_arrange_row")
	ed2.call("_after_lineup_change", "i0")
	await _frames(40)
	_score(ed2, "shot lineup")
	await _save(out, "shot_lineup")
	ed2.queue_free()

	sk.set("blown_design", keep_design)
	sk.set("colorant_settings", keep_col)
	print("[lineup] done → ", out)
	get_tree().quit()
