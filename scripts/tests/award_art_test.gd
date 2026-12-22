# award_art_test.gd — CUP trophies + FEST medals: every picture exists, only the beer
# that won can wear one, they hang on the taproom wall once each, ride along with a
# poster, survive a save, and a fest win goes to the beer that was entered.
# Run:       Godot --headless --path . -s res://scripts/tests/award_art_test.gd
# Pictures:  xvfb-run Godot --path . -s res://scripts/tests/award_art_test.gd -- <out_dir>
extends SceneTree

var fail := 0
var out := ""

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[AWARDS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1

func _shot(nm: String) -> void:
	if out == "":
		return
	for i in 25:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(nm))

func _run() -> void:
	for i in 3:
		await process_frame
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else ""
	var bs = root.get_node("/root/BeerStats")
	var gm = root.get_node("/root/GameManager")
	var lib = root.get_node("/root/RecipeLibrary")
	var ft = root.get_node("/root/FlagshipTracker")
	bs.beers = {}

	# ── the art ──
	var missing: Array = []
	for f in LiveryAwardStamps.FESTS:
		if AwardArt.texture(AwardArt.art_id(f, "Won")) == null: missing.append(f)
		if LiveryAwardStamps.outline_rings(LiveryAwardStamps.stamp_id(f, "medal")).is_empty(): missing.append(f + " silhouette")
	for c in LiveryAwardStamps.CUPS:
		for m in ["Gold", "Silver", "Bronze"]:
			if AwardArt.texture(AwardArt.art_id(c, m)) == null: missing.append(c + m)
		if LiveryAwardStamps.outline_rings(LiveryAwardStamps.stamp_id(c, "cup")).is_empty(): missing.append(c + " silhouette")
	_check(missing.is_empty(), "every prize has a picture and a silhouette %s" % str(missing))
	var bad: Array = []
	for id in LiveryAwardStamps.all_ids():
		if LiveryAwardStamps.has_silhouette(id):
			for p in LiveryAwardStamps.polygons(id):
				if Geometry2D.triangulate_polygon(p).is_empty(): bad.append(id)
	_check(bad.is_empty(), "every silhouette piece can be filled %s" % str(bad))
	_check(AwardArt.art_id("Irish FEST", "Gold") == "" and AwardArt.art_id("Brew Town USA", "") == "", "no prize without a win")

	# ── who won ──
	bs.note_award("Hop Boat", "Irish FEST", 90.0, "Won")
	bs.note_award("Hop Boat", "Irish FEST", -1.0, "Won")
	bs.note_award("Hop Boat", "Continental Beer Cup", 92.0, "Gold")
	bs.note_award("Hop Boat", "Midnight Malt Cup", 88.0, "Silver")
	bs.note_award("Hop Boat", "Kölsch FEST", 80.0, "Bronze")
	bs.note_award("Lazy Dog", "OktoFEST", 90.0, "Won")
	_check(AwardArt.won("Hop Boat").size() == 3, "a prize is listed once, medals without a fest win give none")
	_check(AwardArt.won("Lazy Dog").size() == 1 and AwardArt.won("Nobody").is_empty() and AwardArt.won().size() == 4, "each beer has its own prizes")
	var before: int = bs.awards("Entered Ale").size()
	ft.award_fest_flagship("Irish Red Ale", "Irish FEST", [], "Entered Ale")
	ft.record_fest_rewards("Entered Ale", "Irish Red Ale", "Irish FEST", 95.0, true, [])
	var wins: Array = bs.awards("Entered Ale").filter(func(a): return a["medal"] == "Won")
	_check(before == 0 and wins.size() == 1, "a fest win is recorded once, on the beer that was entered")
	bs.beers.erase("Entered Ale")

	# ── the label editor ──
	var d := LiveryDesign.new()
	d.base_color = Color("1f5c46")
	for el in [LiveryDesign.new_award("Continental", "continental_beer_cup_gold"), LiveryDesign.new_shape(LiveryAwardStamps.stamp_id("Irish FEST", "medal"))]:
		d.elements.append(el)
	d.elements[0]["v"] = 0.34
	d.elements[1]["v"] = 0.78
	var liv := d.to_dict()
	lib.add_recipe({"name": "Hop Boat", "style": "IPA", "livery": liv, "label_color": "1f5c46ff"})
	var ed = load("res://scripts/ui/livery/livery_editor.gd").new()
	ed.setup(1, liv, "Hop Boat")
	root.add_child(ed)
	await process_frame
	await _shot("label_editor.png")
	var n: int = ed.design.elements.size()
	ed._add_element(LiveryDesign.new_award("Irish FEST medal", "irish_fest"))
	await process_frame
	_check(ed.design.elements.size() == n + 1 and ed._sel_box.visible, "an award goes on the label and can be selected")
	_check(ed.canvas._logo_tex.has("award:irish_fest"), "its picture loads")
	var back := LiveryDesign.from_dict(JSON.parse_string(JSON.stringify(ed.design.to_dict())))
	_check(str(back.elements[-1].get("award", "")) == "irish_fest", "it survives a save")
	ed._close()
	if out != "":       # silhouettes on cans + bottles, at the size a label is made and shrunk
		var bg := ColorRect.new()
		bg.color = Color(0.16, 0.13, 0.11)
		bg.size = Vector2(1280, 720)
		root.add_child(bg)
		var ids: Array = LiveryAwardStamps.all_ids().filter(LiveryAwardStamps.has_silhouette)
		for i in ids.size():
			for small in [false, true]:
				var c := LiveryCanvas.new()
				var ds := LiveryDesign.new()
				ds.container = [LiveryDesign.ContainerType.CAN_12, LiveryDesign.ContainerType.BOTTLE][i % 2]
				ds.base_color = [Color("b5432e"), Color("1f3f77"), Color("2c5c3a")][i % 3]
				var el := LiveryDesign.new_shape(ids[i])
				el["size_x"] = 0.62
				el["size_y"] = 0.62
				el["color"] = "fff4d8ff"
				el["outline"] = i == 2
				ds.elements.append(el)
				c.set_design(ds)
				c.render_bare = false
				c.size = Vector2(60, 84) if small else Vector2(135, 250)
				c.position = Vector2(4 + (i % 9) * 141 + (40 if small else 0), (i / 9) * 355 + (262 if small else 4))
				bg.add_child(c)
		await _shot("silhouettes.png")
		bg.queue_free()

	# ── reopening a label from the computer ──
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var pc = load("res://scenes/computer_menu.tscn").instantiate()
	host.add_child(pc)
	await process_frame
	pc.recipe_list.select(0)
	pc._on_edit_recipe_label()
	await process_frame
	var led = host.get_child(-1)
	_check(led != pc and led.get("beer") == "Hop Boat" and led.design.elements.size() == 2, "Edit Label reopens the saved label")
	led.design.base_color = Color.RED
	led._on_save()
	await process_frame
	_check(str(lib.recipes[0]["livery"]["base_color"]).begins_with("ff0000") and pc.visible, "saving it changes the beer's label")
	host.queue_free()
	await process_frame

	# ── the taproom wall ──
	gm.taproom_wall_decor = []
	var we := WallDecorEditor.open(root)
	await process_frame
	var poster := TaproomWallDecor.new_item("poster")
	poster.merge({"beer": "Hop Boat", "finish": "wood", "size": 1.5, "x": 1700.0, "h": 72.0, "medals": false}, true)
	gm.taproom_wall_decor.append(poster)
	_check(TaproomWallDecor.awards_to_hang("Hop Boat").size() == 3, "three prizes to hang")
	we._select(0)
	we._open_edit_menu()
	we._open_award_menu(poster)
	await _shot("award_menu.png")
	var irish: Dictionary = {}
	for b in TaproomWallDecor.awards_to_hang("Hop Boat"):
		if b["event"] == "Irish FEST": irish = b
	we._close_popup()
	var on := TaproomWallDecor.award_item(irish)
	var r := TaproomWallDecor.body_rect(poster)
	we._start_place(on, Vector2(r.end.x - 9.0, TaproomBackWall.FLOOR_LINE - r.end.y + 14.0))
	we._confirm_place()
	_check(not we._placing and TaproomWallDecor.is_on(on, poster), "a medal hangs on its poster, free")
	_check(TaproomWallDecor.awards_to_hang("Hop Boat").size() == 2, "it can't be hung twice")
	var gap := float(on["x"]) - float(poster["x"])
	we._try_move(poster, 25.0, 0.0)
	_check(is_equal_approx(float(on["x"]) - float(poster["x"]), gap) and is_equal_approx(float(poster["x"]), 1725.0), "it moves with the poster")
	# ── sizing, with the real keys, like a poster ──
	we._select(gm.taproom_wall_decor.find(on))
	var tall := TaproomWallDecor.body_rect(on).size.y
	for n_dir in [[KEY_EQUAL, 1], [KEY_MINUS, -1]]:
		var was := float(on["size"])
		var kd := InputEventKey.new()
		kd.keycode = n_dir[0]
		kd.physical_keycode = n_dir[0]
		kd.pressed = true
		Input.parse_input_event(kd)
		for i in 25:
			await process_frame
		var ku := kd.duplicate()
		ku.pressed = false
		Input.parse_input_event(ku)
		await process_frame
		_check((float(on["size"]) - was) * n_dir[1] > 0.0, "the %s key sizes a medal (%.2f → %.2f)" % ["bigger" if n_dir[1] > 0 else "smaller", was, float(on["size"])])
	for i in 60:
		we._resize(1, true)
	_check(is_equal_approx(float(on["size"]), 3.0) and TaproomWallDecor.body_rect(on).size.y > tall * 2.5 and we._valid(on), "a medal grows up to 3×")
	for i in 60:
		we._resize(-1, true)
	_check(is_equal_approx(float(on["size"]), 0.5), "and shrinks to half")
	on["size"] = 1.0
	we._select(0)
	for i in 10:
		we._resize(-1, true)
	_check(TaproomWallDecor.is_on(on, poster), "a medal stays on its poster when the poster is resized")
	for i in 10:
		we._resize(1, true)
	var x := 1780.0
	for a in TaproomWallDecor.awards_to_hang():
		var it := TaproomWallDecor.award_item(a)
		we._start_place(it, Vector2(x, 70.0))
		we._confirm_place()
		x += 48.0
	_check(gm.taproom_wall_decor.size() == 5 and TaproomWallDecor.awards_to_hang().is_empty(), "the rest hang on their own")
	var saved = JSON.parse_string(JSON.stringify(gm.taproom_wall_decor))
	gm.taproom_wall_decor = saved
	_check(TaproomWallDecor.awards_to_hang().is_empty(), "after a load they're still up (not offered again)")
	we._focus_x = 1790.0
	we._select(4)
	await _shot("wall.png")
	we._remove_selected()
	_check(TaproomWallDecor.awards_to_hang().size() == 1, "taken down = back in the prize list")
	we._close()
	# ── the win screen ──
	bs.take_new_wins()
	bs.note_award("Hop Boat", "Irish FEST", 90.0, "Won")
	bs.note_award("Hop Boat", "Brew Town USA", 50.0, "")
	_check(bs.new_wins.is_empty(), "nothing to celebrate: an old win, or no medal")
	bs.note_award("Hop Boat", "Stars & Steins Cup", 95.0, "Gold")
	bs.note_award("Lazy Dog", "Stars & Steins Cup", 82.0, "Bronze")
	bs.note_award("Lazy Dog", "Pumpkin FEST", 90.0, "Won")
	var rep := DayReportScreen.new()
	root.add_child(rep)
	rep.show_report({"day": 3})
	var win := AwardWinScreen.celebrate(rep, "Stars & Steins Cup")
	_check(win != null and win.wins.map(func(w): return w["medal"]) == ["Bronze", "Won", "Gold"], "all new wins show, best last")
	win.advance()
	_check(win.idx == 0, "it can't be skipped the instant it opens")
	for step in 3:
		await create_timer(1.7).timeout
		await _shot("win_%d.png" % step)
		var key := InputEventKey.new()
		key.keycode = KEY_ENTER
		key.physical_keycode = KEY_ENTER
		key.pressed = true
		Input.parse_input_event(key)
		var key_up := key.duplicate()
		key_up.pressed = false
		Input.parse_input_event(key_up)
		await process_frame
		await process_frame
		await process_frame
	_check(not is_instance_valid(win) and is_instance_valid(rep), "Enter goes through them, then back to the report")
	_check(root.gui_get_focus_owner() != null and rep.is_ancestor_of(root.gui_get_focus_owner()), "the report's button has the focus again")
	_check(AwardWinScreen.celebrate(rep) == null, "each win is celebrated once")
	rep._dismiss()
	_check(not paused, "the game isn't left paused")
	print("[AWARDS] DONE fails=%d" % fail)
	quit(1 if fail else 0)
