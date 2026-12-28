# CLICK-THROUGH BOT (2026-12-24: "if something is behind the menu it clicks on that not the menu")
#   godot --headless --path . --script res://scripts/tests/click_through_test.gd
# Finds everything in the brewery that opens a menu when clicked, slides each one behind Build Mode's
# palette and behind every on-screen button, and presses the mouse there. Nothing in the world may react.
# Then the same for the Build Mode / Landscaping brushes: a press on a button must not paint the ground.
# Each thing is first clicked in the open, so the bot knows the click really works on it.
extends SceneTree

const VIEW := Vector2i(1280, 720)
const OPEN_SPOT := Vector2(900, 330)      # screen point with no UI over it

var _fails := 0
var _ms
var _cam: Camera2D
var _added: Array = []

func _check(ok: bool, msg: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + msg)
	if not ok:
		_fails += 1

func _init() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find(node: Node, prop: String) -> Node:
	if prop in node:
		return node
	for c in node.get_children():
		var f := _find(c, prop)
		if f != null:
			return f
	return null

func _all(node: Node, out: Array) -> Array:
	out.append(node)
	for c in node.get_children():
		_all(c, out)
	return out

func _mouse(ev: InputEventMouse, at: Vector2) -> void:
	ev.position = at
	ev.global_position = at
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _button(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	_mouse(e, at)

## Move the mouse there and press it. The release happens off to the side, so the
## UI button under the press never fires: only things that react to a press count.
func _press(at: Vector2) -> void:
	_mouse(InputEventMouseMotion.new(), at)
	await _frames(1)
	_button(at, true)

func _release() -> void:
	_mouse(InputEventMouseMotion.new(), Vector2(2, 2))
	_button(Vector2(2, 2), false)

func _look(world: Vector2, screen: Vector2) -> void:
	_cam.global_position = world - (screen - Vector2(VIEW) * 0.5)
	_cam.make_current()
	_cam.reset_smoothing()
	_cam.force_update_scroll()

## Did that press open something? Puts the game back either way.
func _opened() -> bool:
	var hit: bool = _ms.is_open()
	if hit:
		for n in _added:
			if is_instance_valid(n) and n is CanvasLayer and not n.is_queued_for_deletion():
				n.queue_free()
	_release()
	await _frames(1)
	_ms._depth = 0
	paused = false
	_added.clear()
	return hit

## Screen points on UI: the middle of every visible button, plus the bare parts of `panel`.
func _ui_points(panel: Control) -> Array:
	var out: Array = []
	var screen := Rect2(Vector2.ZERO, VIEW)
	for n in _all(root, []):
		# (a dropdown opens on the press itself, which would look like a reaction)
		if n is BaseButton and not n is OptionButton and n.is_visible_in_tree() and n.get_canvas_layer_node() != null:
			var c: Vector2 = n.get_global_rect().get_center()
			if screen.has_point(c):
				out.append([c, "button '%s'" % (n.text if "text" in n else n.name)])
	if panel != null:
		var r := panel.get_global_rect()
		out.append([r.position + Vector2(r.size.x * 0.5, 4), "the menu's top edge"])
		out.append([r.position + Vector2(5, r.size.y * 0.5), "the menu's side edge"])
	return out

func _enter(scene: String) -> void:
	change_scene_to_file(scene)
	await _frames(40)
	_cam = Camera2D.new()
	current_scene.add_child(_cam)
	_added.clear()

func _run() -> void:
	root.size = VIEW
	await _frames(5)
	_ms = root.get_node("MenuStack")
	root.get_node("GameManager").is_new_game = false
	root.get_node("SaveSystem").active_slot = -1
	root.get_node("EconomyManager").money = 50000.0
	root.get_node("CraftingInventory").add("epoxy_panel", 40)
	node_added.connect(func(n: Node): _added.append(n))

	# -- 1. Tanks, kegs, machines behind Build Mode and the HUD
	await _enter("res://scenes/main.tscn")
	var things: Array = []
	var kinds := {}                      # one of each kind is enough (script + node name)
	for n in _all(current_scene, []):
		if not n is Node2D or not n.is_visible_in_tree():
			continue
		if n.has_method("_input") or n is Area2D:
			var kind := "%s %s" % [n.get_script().resource_path if n.get_script() else "", str(n.name).rstrip("0123456789")]
			if kinds.has(kind):
				continue
			for off in [Vector2.ZERO, Vector2(0, -30)]:
				_look(n.global_position + off, OPEN_SPOT)
				await _press(OPEN_SPOT)
				await _frames(1)
				if await _opened():
					kinds[kind] = true
					things.append([n.global_position + off, current_scene.get_path_to(n)])
					break
	_check(things.size() >= 8, "%d things in the brewery open a menu when clicked in the open" % things.size())
	var bi = _find(current_scene, "_epoxy_color_btn")
	bi._toggle_edit()
	bi._select_tool("recolor")
	await _frames(3)
	var points := _ui_points(bi._palette)
	_check(points.size() >= 10, "%d places to press on the UI" % points.size())
	var bad := {}
	for p in points:
		for t in things:
			_look(t[0], p[0])
			await _press(p[0])
			await _frames(1)
			if await _opened():
				bad[p[1]] = bad.get(p[1], []) + [str(t[1])]
	for where in bad:
		print("  HIT  pressing %s also clicked: %s" % [where, ", ".join(bad[where])])
	_check(bad.is_empty(), "nothing behind the UI reacts (%d places x %d things)" % [points.size(), things.size()])

	# The button itself still works with a tank right behind it (a whole click this time).
	var drain: Vector2 = bi._tool_btns["drain"].get_global_rect().get_center()
	_look(things[0][0], drain)
	await _press(drain)
	_button(drain, false)
	await _frames(1)
	_check(bi._tool == "drain" and not _ms.is_open(), "clicking Add Drain over %s picks the drain tool" % things[0][1])

	# -- 2. The floor brush, with bare floor behind the UI
	var sg = root.get_node("SiteGrid")
	var bare: Vector2 = sg.ifloor_cell_rect("brewery", Vector2i(14, 8)).get_center()
	bi._select_tool("epoxy")
	var before := JSON.stringify(sg.get_save_data())
	var painted: Array = []
	for p in points:
		_look(bare, p[0])
		await _press(p[0])
		await _frames(1)
		await _opened()
		if JSON.stringify(sg.get_save_data()) != before:
			painted.append(p[1])
			before = JSON.stringify(sg.get_save_data())
			sg._seed_interior_floor()
			before = JSON.stringify(sg.get_save_data())
	_check(painted.is_empty(), "Lay Floor doesn't paint through the UI %s" % [painted])
	_look(bare, OPEN_SPOT)
	await _press(OPEN_SPOT)
	await _frames(1)
	await _opened()
	_check(sg.ifloor_is_epoxy("brewery", Vector2i(14, 8)), "...and still paints in the open")

	# -- 3. Outside: Add to Building, with a free plot behind the UI
	await _enter("res://scenes/outside.tscn")
	var ed = current_scene.get_node("World/WatershedEditor")
	ed._toggle_edit()
	ed._select_tool("build")
	await _frames(3)
	var plot := Vector2i(6, 4)
	var plot_at: Vector2 = sg.out_cell_rect(plot).get_center()
	var built: Array = []
	for p in _ui_points(ed._palette):
		_look(plot_at, p[0])
		await _press(p[0])
		await _frames(1)
		await _opened()
		if sg.is_claimed_square("brewery", plot):
			built.append(p[1])
			sg.room_squares = {}
	_check(built.is_empty(), "Add to Building doesn't build through the UI %s" % [built])
	_look(plot_at, OPEN_SPOT)
	await _press(OPEN_SPOT)
	await _frames(1)
	await _opened()
	_check(sg.is_claimed_square("brewery", plot), "...and still builds in the open")

	print("RESULT: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(_fails)
