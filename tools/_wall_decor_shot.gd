# tools/_wall_decor_shot.gd — back-wall decor (user 12-03): label posters (4 frames),
# logo signs, chalkboard tap list, picture lights; the Decorate screen; save round trip.
# Loads the "Taproom test" save (slot index 4) READ-ONLY (active_slot = -1). The save
# round trip writes only the hidden bot slot (9) and restores / deletes it after.
# Windowed:  godot --path . res://tools/_wall_decor_shot.tscn -- <out_dir>
extends Node

const SLOT := 4
var _out := "user://"
var _fails := 0

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _check(label: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("CHECK %s %s %s" % ["PASS" if ok else "FAIL", label, info])

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1          # never write the test save
	var gm = get_node("/root/GameManager")
	gm.is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(90)
	var main := tree.current_scene
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as CharacterBody2D
	var beers: Array = TaproomWallDecor.label_recipes()
	print("label recipes: ", beers)
	_check("recipes with labels found", beers.size() >= 4, str(beers.size()))
	# a classic row (black frames + lights), a logo sign, a chalkboard above the taps,
	# and a hodgepodge of tin / gold / oak posters + the enamel sign further along
	# awards (in memory only — the save is read-only): beer 0 = Gold + Silver + a fest
	# win, beer 1 = two fest wins, beer 2 = Bronze
	var bs = get_node("/root/BeerStats")
	bs.note_award(beers[0], "Riverfront Cup", 93.0, "Gold")
	bs.note_award(beers[0], "Heights Cup", 88.0, "Silver")
	bs.note_award(beers[0], "Hop Harvest Fest", 90.0, "Won")
	bs.note_award(beers[1], "Summer Fest", 85.0, "Won")
	bs.note_award(beers[1], "Oktoberfest", 86.0, "Won")
	bs.note_award(beers[2], "Valley Cup", 80.0, "Bronze")
	bs.note_award(beers[3], "Valley Cup", 60.0, "")
	var aw0 := TaproomWallDecor.poster_awards(beers[0])
	_check("awards: medals best-first + fest wins", aw0["seals"] == ["Gold", "Silver"] and int(aw0["wins"]) == 1, str(aw0))
	_check("awards: entered-only gives nothing", (TaproomWallDecor.poster_awards(beers[3])["seals"] as Array).is_empty())
	var deco: Array = []
	var fin := ["black", "black", "black", "black"]
	var sizes := [1.0, 1.25, 0.8, 1.0]
	var xs := [1640.0, 1690.0, 1742.0, 1782.0]
	for i in 4:
		deco.append({"kind": "poster", "beer": beers[i % beers.size()], "finish": fin[i], "x": xs[i], "h": 70.0, "size": sizes[i], "lamp": true})
	deco.append({"kind": "sign", "finish": "gold", "x": 1858.0, "h": 72.0, "size": 1.0, "lamp": false})
	deco.append({"kind": "chalkboard", "x": 1500.0, "h": 96.0, "size": 1.3, "lamp": false})
	var hodge := [["tin", 1960.0, 64.0, 0.75], ["gold", 1992.0, 88.0, 1.0], ["wood", 2030.0, 58.0, 1.3], ["tin", 2066.0, 96.0, 1.0], ["tin", 2098.0, 62.0, 0.75]]
	for j in hodge.size():
		var hh: Array = hodge[j]
		deco.append({"kind": "poster", "beer": beers[(j + 1) % beers.size()], "finish": hh[0], "x": hh[1], "h": hh[2], "size": hh[3], "lamp": false})
	deco.append({"kind": "sign", "finish": "enamel", "x": 2150.0, "h": 80.0, "size": 0.75, "lamp": true})
	gm.taproom_wall_decor = deco
	gm.wall_decor_changed.emit()
	var ed0 := WallDecorEditor.new()       # only for its rules (not added to the tree)
	ed0._blocked = WallDecorEditor.blocked_rects(main)
	var bad := []
	for i in deco.size():
		if not ed0._valid(deco[i]):
			bad.append(i)
	ed0.free()
	_check("all test pieces sit in legal spots", bad.is_empty(), str(bad))
	var decor := main.get_node_or_null("World/Taproom/TaproomBackWall/Decor") as CanvasItem
	_check("decor node exists", decor != null)
	_check("closed: decor hidden", decor != null and not decor.visible)

	player.global_position = Vector2(1650, 330)
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.3)
	var tl = main.get_node("World/TaproomLights")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	_check("open: decor shown", decor.visible)
	_check("decor lights in the taproom pools", TaproomWallDecor.light_spots(main.get_node("World/Taproom")).size() == deco.size())
	await _wait(2.5)     # label / logo bakes
	for p in [Vector2(1900, 150), Vector2(1900, 420), Vector2(1900, 700)]:
		player.global_position = p
		pm.camera.reset_smoothing()
		await _frames(25)
		await _shot("decor_open_%d.png" % int(p.y))
	var cam := get_viewport().get_camera_2d()
	var z0: Vector2 = cam.zoom
	cam.zoom = z0 * 1.8
	for p in [Vector2(1900, 330), Vector2(1900, 650)]:
		player.global_position = p
		pm.camera.reset_smoothing()
		await _frames(25)
		await _shot("decor_zoom_%d.png" % int(p.y))
	cam.zoom = z0

	# ── Decorate screen ──
	var eco = get_node("/root/EconomyManager")
	eco.money = maxf(float(eco.money), 1000.0)
	var ed := WallDecorEditor.open(main)
	await _frames(30)
	await _shot("editor.png")
	ed._select(0)
	var it: Dictionary = gm.taproom_wall_decor[0]
	var x_before := float(it["x"])
	for i in 60:
		ed._try_move(it, -4.0, 0.0)       # walk it left toward the taps
	_check("editor: a piece can't slide over the taps", ed._valid(it), "x %.0f → %.0f" % [x_before, float(it["x"])])
	var n0: int = gm.taproom_wall_decor.size()
	var m0 := float(eco.money)
	# a new poster follows the cursor until it's hung — over the taps it can't be
	ed._focus_x = 1500.0
	ed._add("poster", beers[0])
	await _frames(5)
	_check("place: a new piece starts placing, not paid yet", ed._placing and gm.taproom_wall_decor.size() == n0 + 1 and is_equal_approx(m0, float(eco.money)))
	var np: Dictionary = gm.taproom_wall_decor[-1]
	var tap1 := main.get_node("World/Taproom/TapHandle2") as Node2D
	ed._free_move(np, tap1.position.x - float(np["x"]), 30.0 - float(np["h"]))
	ed._changed()
	await _frames(20)
	await _shot("editor_place_blocked.png")
	ed._confirm_place()
	_check("place: can't hang it over a tap", ed._placing and ed._why_not(np) != "", ed._why_not(np))
	for i in 6:
		ed._resize(1, true)
	_check("place: size is free (6 steps up)", absf(float(np["size"]) - 1.3) < 0.001, "size %.2f" % float(np["size"]))
	ed._free_move(np, 1720.0 - float(np["x"]), 74.0 - float(np["h"]))
	ed._changed()
	if not ed._valid(np):
		ed._place_free(np, 1720.0)
	ed._confirm_place()
	await _frames(20)
	await _shot("editor_placed.png")
	_check("place: hung where chosen + charged", not ed._placing and absf(m0 - float(eco.money) - TaproomWallDecor.COST["poster"]) < 0.01,
			"x %.0f h %.0f money %.0f → %.0f" % [float(np["x"]), float(np["h"]), m0, float(eco.money)])
	_check("place: new piece is legal", ed._valid(np))
	# cancel a placement: nothing added, nothing paid
	var m1 := float(eco.money)
	ed._add("chalkboard", "")
	ed._cancel_place()
	_check("place: cancel adds + charges nothing", gm.taproom_wall_decor.size() == n0 + 1 and is_equal_approx(m1, float(eco.money)))
	ed._select(gm.taproom_wall_decor.size() - 1)
	ed._open_edit_menu()
	await _frames(10)
	await _shot("editor_menu.png")
	ed._close_popup()
	ed._remove_selected()
	_check("editor: take down removes it", gm.taproom_wall_decor.size() == n0)
	ed._close()
	await _frames(5)

	# ── save round trip (hidden bot slot only) ──
	var bot_path: String = ss._slot_path(ss.BOT_SLOT)
	var had := FileAccess.file_exists(bot_path)
	var keep := FileAccess.get_file_as_string(bot_path) if had else ""
	ss.active_slot = ss.BOT_SLOT
	ss.save_game()
	ss.active_slot = -1
	var data = JSON.parse_string(FileAccess.get_file_as_string(bot_path))
	var saved: Array = data.get("taproom_wall_decor", []) if data is Dictionary else []
	_check("saved with the game", saved.size() == gm.taproom_wall_decor.size() and str(saved[0].get("beer", "")) == str(gm.taproom_wall_decor[0]["beer"]), "%d pieces" % saved.size())
	if had:
		var f := FileAccess.open(bot_path, FileAccess.WRITE)
		f.store_string(keep)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bot_path))

	gm.leave_taproom()
	await _wait(TaproomView.DIM_IN_SEC + TaproomView.SWING_SEC + TaproomView.LIGHTS_UP_SEC + 0.4)
	_check("closed again: decor hidden", not decor.visible)
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()
