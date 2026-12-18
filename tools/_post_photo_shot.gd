# tools/_post_photo_shot.gd — screenshots of the social-post Photo Studio.
# Run WINDOWED (needs a real renderer):
#   godot --path . --script tools/_post_photo_shot.gd -- <out_dir>
# Saves grid.png (every place × a few times of day, with the Pale Never Fails can)
# and studio.png (the Photo Studio open on a riverside golden-hour shot), and
# prints each shot's score + critique.
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	root.size = Vector2i(1500, 900)
	var ssb: GDScript = load("res://scripts/brewing/starter_brands.gd")
	ssb.call("ensure_recipes", self)
	var sm: Node = root.get_node_or_null("SocialMediaState")

	var info: Dictionary = PostPhoto.beer_info("Pale Never Fails")
	info["packaged"] = true
	print("beer info: ", info.get("name"), " style=", info.get("style"), " srm=", info.get("srm"),
		" glass=", info.get("glass_id"), " kind=", info.get("package_kind"), " livery=", not (info.get("livery", {}) as Dictionary).is_empty())

	# ── grid ──
	var bg := ColorRect.new()
	bg.color = Color(0.12, 0.12, 0.14)
	bg.size = Vector2(1500, 900)
	root.add_child(bg)
	var specs: Array = [["plain", "night"], ["bar", "dusk"], ["mountain", "dawn"], ["river", "golden"],
		["sunset", "golden"], ["mountain", "noon"], ["river", "morning"], ["sunset", "night"]]
	var views: Array = []
	for i in specs.size():
		var s: Array = specs[i]
		var p: Dictionary = PostPhoto.new_photo(info, str(s[0]), 12)
		p["time"] = str(s[1])
		var v := PostPhotoView.new()
		v.set_render_px(480)
		v.size = Vector2(340, 340)
		v.position = Vector2(20 + (i % 4) * 365, 20 + (i / 4) * 430)
		root.add_child(v)
		v.set_photo(p)
		views.append(v)
		var sc: Dictionary = sm.call("photo_score", p) if sm else PostPhoto.score(p)
		var l := Label.new()
		l.position = v.position + Vector2(0, 345)
		l.size = Vector2(340, 60)
		l.add_theme_font_size_override("font_size", 12)
		var bad: Array = []
		for n in sc["notes"]:
			bad.append(("+ " if n["good"] else "- ") + str(n["text"]))
		l.text = "%s @ %s  →  %d%%\n%s" % [s[0], s[1], int(float(sc["score"]) * 100.0), "  ".join(bad.slice(0, 2))]
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		root.add_child(l)
		print("%s @ %s -> %.2f  %s" % [s[0], s[1], float(sc["score"]), str(bad)])
	for _i in 12:
		await process_frame
	for v in views:
		(v as PostPhotoView).refresh()
	for _i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join("grid.png"))
	for v in views:
		(v as Node).queue_free()
	for c in root.get_children():
		if c is Label or c is ColorRect:
			c.queue_free()
	await process_frame

	# ── studio ──
	var photo: Dictionary = PostPhoto.new_photo(info, "river", 18)
	var ed: CanvasLayer = load("res://scripts/ui/post_photo_editor.gd").new()
	ed.call("setup", photo, sm, "The Heights")
	root.add_child(ed)
	for _i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join("studio.png"))

	# drag the glass 120 px left on the photo, like a player would
	var view: PostPhotoView = _find_view(ed)
	var gk: String = PostPhoto.item_key(PostPhoto.items(view.photo).size() - 1)   # the pint (last in the lineup)
	var gx0: float = float(PostPhoto.element(view.photo, gk)["x"])
	var r: Rect2 = PostPhoto.subject_rect(view.photo, gk)
	var at := Vector2(r.get_center().x * view.size.x, r.get_center().y * view.size.y)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	view._gui_input(press)
	var mv := InputEventMouseMotion.new()
	mv.position = at + Vector2(-120, 0)
	view._gui_input(mv)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = mv.position
	view._gui_input(rel)
	print("DRAG glass x %.3f -> %.3f  (selected=%s)" % [gx0, float(PostPhoto.element(view.photo, gk)["x"]), view.selected])
	ed.call("_on_done")
	await process_frame

	# ── the real Marketing screen ──
	var scr: CanvasLayer = load("res://scripts/ui/social_media_screen.gd").new()
	root.add_child(scr)
	await process_frame
	scr.call("_select_post", "glamour")
	for _i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join("marketing.png"))
	var pb: Control = scr.get("photo_box")
	print("MARKETING photo_box visible=", pb.visible, " subject=", scr.get("_subject"), " quality=", scr.call("_quality", "beer"))
	var n0: int = (sm.get("post_history") as Array).size()
	scr.call("_on_post")
	var hist: Array = sm.get("post_history")
	var last: Dictionary = hist[hist.size() - 1] if hist.size() > n0 else {}
	print("POSTED history+%d photo_saved=%s time=%s" % [hist.size() - n0, not (last.get("photo", {}) as Dictionary).is_empty(),
		str((last.get("photo", {}) as Dictionary).get("time", "-"))])
	for _i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir.path_join("marketing_after.png"))
	print("saved to ", out_dir)
	quit()

func _find_view(n: Node) -> PostPhotoView:
	if n is PostPhotoView:
		return n
	for c in n.get_children():
		var v: PostPhotoView = _find_view(c)
		if v != null:
			return v
	return null
