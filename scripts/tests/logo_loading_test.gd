extends SceneTree
# Naming the brewery → a loading screen that chalks the name on a sign → the logo editor.
#   godot --headless --path . --script res://scripts/tests/logo_loading_test.gd
#   add  -- shots=<folder>  (needs a window) for pictures along the way
var fails := 0
var shots := ""

func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(file: String) -> void:
	if shots != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(shots.path_join(file + ".png"))

func _editors() -> int:
	var n := 0
	for c in current_scene.get_children():
		if c.get_script() and String(c.get_script().resource_path).ends_with("livery_editor.gd"): n += 1
	return n

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shots="): shots = a.substr(6)
	await process_frame
	var Loading = load("res://scripts/ui/nl_logo_loading.gd")
	var ms = root.get_node("/root/MenuStack")
	var scene := Node2D.new(); root.add_child(scene); current_scene = scene
	var prompt := CanvasLayer.new()
	prompt.set_script(load("res://scripts/ui/brewery_naming_prompt.gd"))
	scene.add_child(prompt)
	await _frames(3)
	if DisplayServer.get_name() == "headless":
		# headless skips the screen by itself: the button must go straight to the editor
		var next: Button = null
		for b in prompt.find_children("*", "Button", true, false):
			if b.text.begins_with("Next"): next = b
		next.pressed.emit()
		await _frames(3)
		_ok("Next opens the logo editor", _editors() == 1)
		for c in scene.get_children():
			if c != prompt: c.free()
		ms.pop()
	# the screen itself, with a long name
	prompt._hide_prompt_ui()
	var l = Loading.new()
	l.brewery_name = "The Crooked Copper Kettle Brewing Company"
	l.on_ready = prompt._open_logo_editor
	prompt.add_child(l)
	await _frames(2)
	_ok("the game stays paused", paused and ms.is_open())
	_ok("your name is on the sign, and fits", l._sign._name.text == l.brewery_name \
			and l._sign._name.get_theme_font("font").get_string_size(l.brewery_name, 0, -1, l._sign._name.get_theme_font_size("font_size")).x <= l._sign._name.size.x)
	_ok("the editor waits for the sign", _editors() == 0)
	var t0 := Time.get_ticks_msec()
	var half := false
	while is_instance_valid(l) and Time.get_ticks_msec() - t0 < 30000:
		if not half and l._level > 0.35:
			half = true
			await _shot("logo_loading_half")
		if l._level >= 0.9 and _editors() == 0:
			await _shot("logo_loading_ready")
		await process_frame
	_ok("it goes away by itself (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0), not is_instance_valid(l))
	_ok("exactly one logo editor is open", _editors() == 1)
	await _frames(5)
	await _shot("logo_editor_after")
	print("=== %d problem(s)" % fails)
	quit(1 if fails else 0)
