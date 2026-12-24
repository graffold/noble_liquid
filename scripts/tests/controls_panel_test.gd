extends SceneTree
# The pause menu shows the controls for where you are (scripts/ui/controls_panel.gd):
# every place has a card, every {action} in it is really bound, the forest shows its
# path and map keys, and picking up a controller swaps the keys for its buttons.
#   godot --headless --path . --script res://scripts/tests/controls_panel_test.gd
# The forest and one driving map are the real scenes; the other places use an empty
# stand-in with the same file name, so the test stays quick.
#   -- real=cave,main,heights_campus   load these real scenes instead (nothing else)
#   -- shots=<folder>                  (needs a window) a picture of each real pause menu
var fails := 0
var shots := ""
var real: PackedStringArray = []
var guide
var pad

func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1

func _frames(n: int) -> void:
	for i in n: await process_frame

func _press(b: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = down
		Input.parse_input_event(e)
		await _frames(3)

func _key(k: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down
		Input.parse_input_event(e)
		await _frames(3)

## What the card says: {"Open your map": "M", …}
func _read(card: Node) -> Dictionary:
	var out := {}
	for line in card._rows.get_children():
		out[line.get_child(0).text] = line.get_child(1).text
	return out

func _shot(file: String) -> void:
	if shots == "": return
	await _frames(20)
	root.get_texture().get_image().save_png(shots.path_join(file + ".png"))

func _fits(what: String, card: Control) -> void:
	var r: Rect2 = card.get_global_rect()
	_ok("%s: the card fits the screen %s" % [what, r], Rect2(0, 0, 1280, 720).encloses(r))

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shots="): shots = a.substr(6)
		elif a.begins_with("real="): real = a.substr(5).split(",")
	await process_frame
	guide = load("res://scripts/ui/controls_panel.gd")
	pad = root.get_node("/root/PadUI")
	var hud = root.get_node("/root/EndDayHud")
	var gm = root.get_node("/root/GameManager")

	print("=== every row names a real button")
	var lists: Dictionary = guide.places()
	for id in lists:
		if id != "taproom_open":
			_ok("%s is a scene" % id, ResourceLoader.exists("res://scenes/%s.tscn" % id))
	var all: Array = guide.forklift_rows() + guide.jack_rows() + [guide.MOVE, guide.RUN, guide.PHOTO]
	for id in lists: all += lists[id][1]
	var road := Node3D.new()
	var route := Node.new(); route.name = "DeliveryRoute"; road.add_child(route)
	all += guide.road_rows(road)
	road.free()
	for row in all:
		for on_pad in [false, true]:
			var text: String = row[2] if on_pad and row.size() > 2 else row[1]
			if text != "" and guide.row_keys(row, on_pad) == "":
				_ok("'%s' (%s) is bound: %s" % [row[0], "pad" if on_pad else "keyboard", text], false)

	if real.is_empty():
		await _forest(hud, gm)
		print("=== other places")
		for id in lists:
			if id != "taproom_open" and id != "forest":
				var stand_in := Node2D.new()
				stand_in.scene_file_path = "res://scenes/%s.tscn" % id
				await _swap_scene(stand_in)
				await _on_foot(id, lists, hud, gm)
		await _driving("heights2")
	for id in real:
		change_scene_to_file("res://scenes/%s.tscn" % id)
		await _frames(12)
		if current_scene is Node3D:
			await _driving(id)
		else:
			await _on_foot(id, lists, hud, gm)

	print("=== %d problem(s)" % fails)
	quit(1 if fails else 0)

func _swap_scene(scene: Node) -> void:
	if current_scene != null:
		current_scene.free()
	root.add_child(scene)
	current_scene = scene
	await _frames(2)

func _forest(hud, gm) -> void:
	print("=== the forest")
	change_scene_to_file("res://scenes/forest.tscn")
	await _frames(30)
	gm.current_state = gm.GameState.PLAYING
	await _key(KEY_ESCAPE)
	_ok("Esc opens the pause menu", hud._pause_layer != null)
	if hud._pause_layer == null:
		return
	var card = hud._pause_layer.find_child("ControlsPanel", true, false)
	var said := _read(card)
	print(said)
	_ok("map on M", said.get("Open your map") == "M")
	_ok("paths on T", said.get("Make a path, clear brambles, cross water") == "T")
	_fits("forest", card)
	await _shot("forest_keyboard")
	pad.using_pad = true
	await _frames(3)
	said = _read(card)
	print(said)
	_ok("on a pad: map on D-pad up", said.get("Open your map") == "D-pad ▲")
	_ok("on a pad: paths on the right stick", said.get("Make a path, clear brambles, cross water") == "Click right stick")
	_ok("no keyboard-only rows on a pad", not said.has("Take a photo"))
	await _shot("forest_pad")
	await _press(JOY_BUTTON_START)
	_ok("Start closes it", hud._pause_layer == null and not paused)
	pad.using_pad = false

func _on_foot(id: String, lists: Dictionary, hud, gm) -> void:
	for key in ([id, "taproom_open"] if id == "main" else [id]):
		gm.current_state = gm.GameState.TAPROOM if key == "taproom_open" else gm.GameState.PLAYING
		hud._open_pause_menu()
		await _frames(3)
		var card = hud._pause_layer.find_child("ControlsPanel", true, false)
		var want: String = lists[key][0]
		_ok("%s says '%s'" % [key, want], card._title.text == "Controls: " + want)
		_fits(want, card)
		await _shot(key)
		hud._close_pause_menu()
		await _frames(2)

func _driving(id: String) -> void:
	print("=== driving: ", id)
	if current_scene == null or current_scene.scene_file_path != "res://scenes/%s.tscn" % id:
		change_scene_to_file("res://scenes/%s.tscn" % id)
	await _frames(3)
	if current_scene.has_method("_on_pack_cancelled"):
		current_scene._on_pack_cancelled()   # the test track packs a pallet first: drive empty
	for i in 300:   # some maps take a few frames to build their pause menu
		await process_frame
		if current_scene is Node3D and current_scene.get("_resume_btn") != null and current_scene.is_node_ready():
			break
	await _frames(3)
	current_scene._toggle_pause()
	await _frames(3)
	var card = current_scene._pause_layer.find_child("ControlsPanel", true, false)
	var said := _read(card)
	_ok("driving controls", card._title.text == "Controls: Driving" and said.get("Gas") == "W" and said.get("Handbrake, to drift") == "Space")
	_ok("invoices only where there is an invoice book", said.has("GPS phone") == (current_scene.get_node_or_null("DeliveryRoute") != null))
	_fits(id, card)
	var menu: Control = current_scene._resume_btn.get_parent()
	_ok("clear of the buttons", not card.get_global_rect().intersects(menu.get_global_rect()))
	await _shot(id)
	current_scene._open_gauge_style(menu)
	await _frames(2)
	_ok("out of the way of the gauge editor", not card.visible)
	current_scene._toggle_pause()
