extends SceneTree
# "Which one?" between tanks / kegs (user 12-08): the player must always see WHICH
# tank or keg a menu is for.
#   1. two kegs too close to call → the picker opens (kegs used to auto-open #1)
#      and the highlighted keg glows;
#   2. picking one from the picker → it keeps glowing while its menu is up, and
#      the glow goes when that menu closes;
#   3. touching one tank with another right beside it → its menu opens straight
#      away AND that tank glows while the menu is up.
# Run: Godot --headless --path . --script res://scripts/tests/which_one_glow_test.gd
var fails := 0

func _frames(n: int) -> void:
	for i in n: await process_frame

func _ok(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		fails += 1

## An interaction node whose "menu" is just a MenuStack push (closed by pop()).
func _fake_interaction(owner: Node2D, ms) -> Node:
	var s := GDScript.new()
	s.source_code = "extends Node\nvar ms\nvar opened := 0\nfunc interact_from_manager() -> void:\n\topened += 1\n\tms.push()\n"
	s.reload()
	var n: Node = s.new()
	n.set("ms", ms)
	owner.add_child(n)
	return n

func _glows() -> Array:
	var out: Array = []
	for c in root.get_children():
		var sc = c.get_script()
		if sc != null and sc.resource_path.ends_with("world_pick_highlight.gd") and not c.is_queued_for_deletion():
			out.append(c)
	return out

func _press_interact() -> void:
	var e := InputEventAction.new()
	e.action = "interact"
	e.pressed = true
	Input.parse_input_event(e)
	await _frames(2)
	var u := InputEventAction.new()
	u.action = "interact"
	u.pressed = false
	Input.parse_input_event(u)
	await _frames(4)

func _init() -> void:
	await process_frame
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	var scene := current_scene
	for l in root.find_children("*", "CanvasLayer", true, false):
		if l.get_script() != null and "naming" in l.get_script().resource_path:
			l.queue_free()
	var vim = root.get_node("/root/VesselInteractionManager")
	var ms = root.get_node("/root/MenuStack")
	var player: Node2D = scene.find_child("Player", true, false)
	await _frames(3)
	print("      start: menu depth=%d paused=%s" % [ms._depth, paused])
	# the cleared naming prompt leaves its MenuStack push behind — not part of this test
	ms._depth = 0
	paused = false
	vim._nearby.clear()

	# ── 1. two kegs too close to call ──
	var ks := GDScript.new()
	ks.source_code = "extends Node2D\nfunc is_beer_keg() -> bool:\n\treturn true\n"
	ks.reload()
	var spot: Vector2 = player.global_position + Vector2(0, 60)
	var kegs: Array = []
	for i in 2:
		var k: Node2D = ks.new()
		k.global_position = spot + Vector2(-8 + 16 * i, 0)
		scene.add_child(k)
		kegs.append(k)
		vim.register(_fake_interaction(k, ms), k, "Keg #%d" % (i + 1))
	await _frames(3)
	await _press_interact()
	var picker = root.get_node_or_null("VesselPicker")
	_ok(picker != null, "two kegs side by side → the picker opens")
	_ok(_glows().size() == 1, "picker glow is up")
	if picker:
		var btns: Array = []
		for b in picker.find_children("*", "Button", true, false):
			if (b as Button).text.begins_with("Keg"):
				btns.append(b)
		_ok(btns.size() == 2, "both kegs listed")
		(btns[1] as Button).pressed.emit()
		await _frames(4)
		var g := _glows()
		_ok(ms._depth == 1, "Keg #2's menu opened (depth %d)" % ms._depth)
		_ok(g.size() == 1 and g[0].targets[0] == kegs[1], "Keg #2 glows while its menu is up")
		ms.pop()
		await _frames(4)
		_ok(_glows().is_empty(), "glow gone when the keg menu closes")
	for k in kegs:
		k.queue_free()
	vim._nearby.clear()
	await _frames(3)

	# ── 3. touching one tank with another beside it ──
	# Two stand-in tanks (a "Visual" body like real vessels) in open floor.
	var base: Vector2 = player.global_position + Vector2(0, 160)
	var mk := func(pos: Vector2) -> Node2D:
		var t := Node2D.new()
		t.global_position = pos
		var v := ColorRect.new()
		v.name = "Visual"
		v.position = Vector2(-20, -30)
		v.size = Vector2(40, 60)
		v.color = Color(0.6, 0.6, 0.65)
		t.add_child(v)
		scene.add_child(t)
		return t
	var a: Node2D = mk.call(base)
	var b: Node2D = mk.call(base + Vector2(70, 0))   # 30 px gap between them
	await _frames(2)
	var fa = _fake_interaction(a, ms)
	var fb = _fake_interaction(b, ms)
	# stand against A's right edge (B is a step further on)
	var ra: Rect2 = vim._owner_solid_rect(a)
	player.global_position = Vector2(ra.end.x + 4.0, ra.get_center().y)
	vim._nearby.clear()
	vim.register(fa, a, "FV A")
	vim.register(fb, b, "FV B")
	await _frames(3)
	await _press_interact()
	_ok(int(fa.opened) == 1 and int(fb.opened) == 0, "touching FV A opens FV A straight away")
	_ok(root.get_node_or_null("VesselPicker") == null, "no picker needed when touching one")
	var g2 := _glows()
	_ok(g2.size() == 1 and g2[0].targets[0] == a, "FV A glows while its menu is up")
	ms.pop()
	await _frames(6)
	_ok(_glows().is_empty(), "glow gone when FV A's menu closes")

	print("DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
