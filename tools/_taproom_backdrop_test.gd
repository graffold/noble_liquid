# tools/_taproom_backdrop_test.gd — user 12-17: your own taproom wall behind the stock taproom
# photos (scroll along it), the chalkboard tap list place, the Heights photo spots (found by
# driving) and the Heights marketing boost.
# Loads the Hoppy Moon save (slot index 3, lots of wall decor) READ-ONLY (active_slot = -1).
# Windowed:  godot --path . res://tools/_taproom_backdrop_test.tscn -- <out_dir>
extends Node

const SLOT := 3
var _out := "user://"
var _fails := 0

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

func _notes(p: Dictionary) -> String:
	var sc: Dictionary = PostPhoto.score(p, 0.0)
	var out: Array = []
	for n in sc["notes"]:
		out.append(("+ " if bool(n["good"]) else "- ") + str(n["text"]))
	return "score %.2f %s" % [float(sc["score"]), str(out)]

func _studio(p: Dictionary, name: String, sm) -> CanvasLayer:
	var ed: CanvasLayer = load("res://scripts/ui/post_photo_editor.gd").new()
	ed.call("setup", p, sm, "The Heights")
	get_tree().root.add_child(ed)
	# wait for the wall render (first time) + the view to redraw
	var t0 := Time.get_ticks_msec()
	while TaproomBackdrop.uses_wall(p) and TaproomBackdrop.soft_texture(str(p["backdrop"])) == null and Time.get_ticks_msec() - t0 < 15000:
		await _frames(2)
	(ed.get("_view") as Control).call("refresh")
	await _frames(12)
	await _shot(name)
	return ed

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1500, 900)
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1          # never write the test save
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	print("brewery: ", gm.get("brewery_name"), "  style ", gm.bar_style, "  decor ", (gm.taproom_wall_decor as Array).size())
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(120)
	var sm = get_node("/root/SocialMediaState")

	var taps := TaproomBackdrop.wall_taps()
	var lines := TaproomBackdrop.board_lines()
	print("wall taps ", taps.size(), "  board lines ", lines)
	_check("decor on the wall", (gm.taproom_wall_decor as Array).size() > 0)

	# the whole wall, as cached
	var tex := TaproomBackdrop.soft_texture("plain")
	var t0 := Time.get_ticks_msec()
	while tex == null and Time.get_ticks_msec() - t0 < 15000:
		await _frames(2)
		tex = TaproomBackdrop.soft_texture("plain")
	_check("wall rendered", tex != null)
	if TaproomBackdrop._img != null:
		var small: Image = TaproomBackdrop._img.duplicate()
		small.resize(small.get_width() / 2, small.get_height() / 2)
		small.save_png(_out.path_join("wall_full.png"))

	var beer: String = str(lines[0]["name"]) if not lines.is_empty() else "Pale Never Fails"
	var info: Dictionary = PostPhoto.beer_info(beer)

	# 1) the table: default spot, then slide along the wall
	var p: Dictionary = PostPhoto.new_photo(info, "plain", 18)
	var r0 := TaproomBackdrop.window(p)
	print("plain window ", r0, "  decor in view ", TaproomBackdrop.decor_in_view(p))
	print("[plain] ", _notes(p))
	var ed := await _studio(p, "tb_plain_a.png", sm)
	_check("wall scroller shown", (ed.get("_wall_box") as Control).visible)
	ed.call("_nudge_wall", 1.0)
	ed.call("_nudge_wall", 1.0)
	await _frames(10)
	await _shot("tb_plain_b.png")
	var r1 := TaproomBackdrop.window(ed.get("_photo"))
	_check("scroll moves the window", r1.position.x > r0.position.x + 10.0, "%.0f → %.0f" % [r0.position.x, r1.position.x])
	ed.queue_free()
	await _frames(3)

	# 2) the bar top, further along
	var pb: Dictionary = PostPhoto.new_photo(info, "bar", 21)
	print("[bar] ", _notes(pb))
	ed = await _studio(pb, "tb_bar.png", sm)
	ed.queue_free()
	await _frames(3)

	# 3) the chalkboard tap list
	var pc: Dictionary = PostPhoto.new_photo(info, "board", 19)
	print("[board] ", _notes(pc))
	ed = await _studio(pc, "tb_board.png", sm)
	# freezing for a post keeps the crop + the board
	var fz: Dictionary = (ed.get("_photo") as Dictionary).duplicate(true)
	TaproomBackdrop.freeze(fz)
	_check("frozen wall png", FileAccess.file_exists(str(fz.get("wall_png", ""))), str(fz.get("wall_png", "")))
	_check("frozen board", fz.get("board") is Array and (fz["board"] as Array).size() == lines.size())
	if FileAccess.file_exists(str(fz.get("wall_png", ""))):
		DirAccess.remove_absolute(str(fz["wall_png"]))
	ed.queue_free()
	await _frames(3)

	# 4) the Heights spots: locked until you drive past
	var keep: Array = (sm.found_spots as Array).duplicate()
	if not PostPhoto.HEIGHTS_SPOTS:
		_check("Heights spots parked: hidden", sm.spot_locked("railyard") and sm.check_spots(-520.0, -340.0).is_empty() and sm.spots_hint() == "")
		_check("Heights spots parked: no boost", not PostPhoto.in_heights({"backdrop": "railyard"}))
		print("DONE fails=%d" % _fails)
		get_tree().quit()
		return
	sm.found_spots = []
	_check("railyard locked at first", sm.spot_locked("railyard"))
	print("hint: ", sm.spots_hint())
	var found: Array = sm.check_spots(-520.0, -340.0)
	_check("driving past the depot finds the rail yard", found == ["railyard"], str(found))
	_check("found once only", sm.check_spots(-520.0, -340.0).is_empty())
	sm.check_spots(8.0, 300.0)
	var ph: Dictionary = PostPhoto.new_photo(info, "railyard", 18)
	print("[railyard] ", _notes(ph))
	_check("rail yard counts as the Heights", PostPhoto.in_heights(ph))
	var a: Dictionary = sm.project_post("new_brew", "the_heights", 0.7, -1.0, 1, false)
	var b: Dictionary = sm.project_post("new_brew", "the_heights", 0.7, -1.0, 1, true)
	if not a.is_empty():
		_check("Heights photo reaches further in the Heights", float(b["reach"]) > float(a["reach"]) * 1.2, "%.1f vs %.1f" % [b["reach"], a["reach"]])
	ed = await _studio(ph, "tb_railyard.png", sm)
	ed.queue_free()
	var pm: Dictionary = PostPhoto.new_photo(info, "mainst", 18)
	ed = await _studio(pm, "tb_mainst.png", sm)
	ed.queue_free()
	sm.found_spots = keep
	print("DONE fails=%d" % _fails)
	get_tree().quit()
