# tools/_taproom_turned_art_shot.gd — step 4 of the turned taproom: Blender art for
# the view that isn't the art's home view.
#   closed: side-on bar (bar_<style>_side), small Blender taps (small_*.png)
#   open (turned): floor planks turned, pallets show their WEST face (pallet_side),
#                  cargo upright, walk-in = solid ceiling (no sideways insides)
# Loads the "Taproom test" save (slot index 4) READ-ONLY (active_slot = -1).
# Windowed:  godot --path . res://tools/_taproom_turned_art_shot.tscn -- <out_dir>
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

func _bar_tex(main: Node) -> String:
	var b := main.get_node_or_null("World/Taproom/TaproomBarArt/BarSprite") as Sprite2D
	return b.texture.resource_path.get_file() if b and b.texture else "?"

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
	var tv = get_node("/root/TaproomView")
	var pm = get_node("/root/PlayerMover")
	var player := pm.player as Node2D
	var style0: String = str(gm.bar_style)

	# ── closed ──
	_check("closed: bar uses the side render", _bar_tex(main).ends_with("_side.png"), _bar_tex(main))
	var t1 := main.get_node("World/Taproom/TapHandle1")
	_check("closed: small taps drawn from Blender art", t1.call("_bb_small") and t1.call("small_meta").size() > 0 \
			and t1.call("_small_layer", "small_bay") != null)
	var fl := tree.get_first_node_in_group("taproom_wood_floor") as Polygon2D
	_check("closed: floor texture not turned", fl != null and absf(fl.texture_rotation) < 0.001)
	player.global_position = Vector2(1830, 300)
	pm.camera.reset_smoothing()
	await _frames(20)
	await _shot("closed_taps.png")
	player.global_position = Vector2(1830, 560)
	await _frames(20)
	await _shot("closed_bar_end.png")
	# every bar style, closed (crop later)
	player.global_position = Vector2(1830, 300)
	for st in ["rustic", "industrial", "pub", "modern", "deco", "barrel"]:
		gm.bar_style = st
		if gm.has_signal("bar_style_changed"):
			gm.bar_style_changed.emit(st)
		await _frames(6)
		_check("closed %s side bar" % st, _bar_tex(main) == "bar_%s_side.png" % st, _bar_tex(main))
		await _shot("closed_style_%s.png" % st)
	gm.bar_style = style0
	gm.bar_style_changed.emit(style0)
	await _frames(4)

	# ── open (turned) ──
	player.global_position = Vector2(1650, 330)
	gm.enter_taproom()
	await _wait(TaproomView.SWING_SEC + 0.2)
	var tl = main.get_node("World/TaproomLights")
	var t0 := Time.get_ticks_msec()
	while tl.intro_playing() and Time.get_ticks_msec() - t0 < 6000:
		await _frames(1)
	_check("open: bar uses the front render", not _bar_tex(main).ends_with("_side.png"), _bar_tex(main))
	_check("open: floor texture turned", absf(fl.texture_rotation - PI * 0.5) < 0.001)
	var pals := tree.get_nodes_in_group("pallets")
	var turned_pals := 0
	for p in pals:
		if p.get("_art_turned") == true:
			turned_pals += 1
	_check("open: pallets switched to their west face", pals.size() > 0 and turned_pals == pals.size(), "%d / %d" % [turned_pals, pals.size()])
	player.global_position = Vector2(1830, 160)
	await _frames(30)
	await _shot("open_taps.png")
	player.global_position = Vector2(1200, 420)
	await _frames(40)
	await _shot("open_walkin.png")
	player.global_position = Vector2(1600, 760)
	await _frames(40)
	await _shot("open_logistics.png")
	# workshops (World/Brewery, outside the room) show their on-screen render, upright
	for nm in ["WoodworkingBench", "MetalShop", "GlassStation"]:
		var ws := main.find_child(nm, true, false) as Node2D
		var art := ws.get_node_or_null("WorkshopArt") as Sprite2D if ws else null
		var f: String = str(ws.get("facing")) if ws else "?"
		var want: String = {"south": "east", "east": "north", "north": "west", "west": "south"}.get(f, "?")
		var got: String = art.texture.resource_path.get_file() if art and art.texture else "?"
		_check("open: %s shows its on-screen facing" % nm, got.contains("_" + want), "%s facing %s -> %s" % [nm, f, got])
		_check("open: %s upright" % nm, art != null and absf(wrapf(art.global_rotation - tv.angle, -PI, PI)) < 0.01)
	player.global_position = Vector2(1450, 1000)
	await _frames(40)
	await _shot("open_workshops.png")
	player.global_position = Vector2(1750, 1000)
	await _frames(40)
	await _shot("open_workshops2.png")

	gm.leave_taproom()
	await _wait(TaproomView.DIM_IN_SEC + TaproomView.SWING_SEC + TaproomView.LIGHTS_UP_SEC + 0.4)
	var back := 0
	for p in pals:
		if p.get("_art_turned") == false:
			back += 1
	_check("closed again: pallets back to the front face", back == pals.size())
	_check("closed again: side bar + floor back", _bar_tex(main).ends_with("_side.png") and absf(fl.texture_rotation) < 0.001)
	player.global_position = Vector2(1600, 760)
	await _frames(30)
	await _shot("closed_logistics.png")
	var wb := main.find_child("MetalShop", true, false)
	var wa := wb.get_node("WorkshopArt") as Sprite2D
	_check("closed again: workshop on its own facing", wa.texture.resource_path.get_file().begins_with("metal_" + str(wb.get("facing"))), wa.texture.resource_path)
	player.global_position = Vector2(1578, 1000)
	await _frames(30)
	await _shot("closed_workshops.png")
	print("CHECKS DONE fails=%d" % _fails)
	tree.quit()
