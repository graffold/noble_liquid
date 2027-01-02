# LANDSCAPING: outside ground becomes farmland or more building, plus a tank farm once
# the brewhouse is big enough, and nothing else. New building squares stay blank and
# flash until their walls + floor are picked.
#   godot --headless --path . --script res://scripts/tests/landscaping_test.gd
# With a display, add `-- <out_dir>` to also save screenshots.
extends SceneTree

const VIEW := Vector2i(1280, 720)
const A := Vector2i(6, 4)          # touching the brewery's south side
const B := Vector2i(7, 4)
const E := Vector2i(9, 4)
const FAR := Vector2i(6, 9)        # touching nothing
const OPEN_SPOT := Vector2(700, 300)

var _fails := 0
var _shots := ""
var _cam: Camera2D

func _check(ok: bool, msg: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + msg)
	if not ok:
		_fails += 1

func _init() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	if _shots == "":
		return
	await _frames(15)
	root.get_texture().get_image().save_png(_shots.path_join(name + ".png"))

func _enter(scene: String) -> void:
	change_scene_to_file(scene)
	await _frames(40)
	for c in current_scene.find_children("*", "Camera2D", true, false):
		c.enabled = false   # the test aims its own camera
		c.set_process(false)
		c.set_physics_process(false)
	_cam = Camera2D.new()
	current_scene.add_child(_cam)
	_cam.make_current()

func _mouse(ev: InputEventMouse) -> void:
	ev.position = OPEN_SPOT
	ev.global_position = OPEN_SPOT
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

## A real mouse click on this spot in the world.
func _click(world: Vector2) -> void:
	_cam.global_position = world - (OPEN_SPOT - Vector2(VIEW) * 0.5) / _cam.zoom
	_cam.make_current()
	_cam.force_update_scroll()
	if DisplayServer.get_name() != "headless":
		root.warp_mouse(OPEN_SPOT)   # with a window, Godot asks where the real pointer is
	_mouse(InputEventMouseMotion.new())
	await _frames(2)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		_mouse(e)
	await _frames(2)

func _menu() -> Node:
	for n in current_scene.get_children():
		if n.get_script() and n.get_script().resource_path.ends_with("room_finish_menu.gd") and not n.is_queued_for_deletion():
			return n
	return null

func _button(from: Node, text: String) -> Button:
	if from == null:
		return Button.new()   # already reported as a FAIL; don't hang
	for b in from.find_children("*", "Button", true, false):
		if b.text.begins_with(text):
			return b
	return null

func _pick(from: Node, text: String) -> void:
	var b := _button(from, text)
	b.button_pressed = true
	b.pressed.emit()

func _tools(ed) -> Array:
	return ed._tool_buttons.keys().filter(func(k): return ed._tool_buttons[k].visible)

func _run() -> void:
	root.size = VIEW
	await _frames(5)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_shots = args[0]
	var sg = root.get_node("SiteGrid")
	var em = root.get_node("EconomyManager")
	var ms = root.get_node("MenuStack")
	var ss = root.get_node("SaveSystem")
	var fs = root.get_node("FarmState")
	root.get_node("GameManager").is_new_game = false
	ss.active_slot = -1
	em.money = 100000.0
	sg.room_squares = {}
	sg.tank_farms = []

	# -- the menu, with a starter brewhouse (leave the brewery the way the game does)
	await _enter("res://scenes/main.tscn")
	ss.snapshot_scene_data()
	await _enter("res://scenes/outside.tscn")
	var ed = current_scene.get_node("World/WatershedEditor")
	ed._toggle_edit()
	await _frames(3)
	_check(_tools(ed) == ["farmland", "build"], "a small brewery gets only %s" % [_tools(ed)])
	_check(current_scene.find_children("TFPlacerUI", "", true, false).is_empty(), "no separate tank farm button on the HUD")

	# -- farmland
	var tiles: int = fs.cell_count()
	ed._select_tool("farmland")
	await _click(fs.ORIGIN + Vector2(10.5, 5.5) * fs.CELL_PX)
	_check(fs.cell_count() == tiles + 1, "Farmland makes a farm tile")
	await _click(current_scene.get_node("World/Garage").global_position - Vector2(0, 100))
	_check(fs.cell_count() == tiles + 1, "...but not under the garage")
	await _click(sg.out_cell_rect(Vector2i(10, 0)).get_center())
	_check(fs.cell_count() == tiles + 1, "...or on the brewery")

	# -- add to the building
	ed._select_tool("build")
	var cash: float = em.money
	await _click(sg.out_cell_rect(FAR).get_center())
	_check(not sg.is_claimed_square("brewery", FAR) and em.money == cash, "can't build away from the brewery")
	await _click(sg.out_cell_rect(A).get_center())
	await _click(sg.out_cell_rect(B).get_center())
	_check(sg.is_claimed_square("brewery", A) and sg.is_claimed_square("brewery", B), "squares touching it are added")
	_check(sg.is_wall_blank("brewery", A) and sg.is_floor_blank("brewery", A), "a new square starts blank")
	_check(not sg.is_epoxy_at("brewery", sg.interior_cell_rect("brewery", A).get_center()), "...so no tanks on it yet")
	var alphas := []
	for i in 40:
		await create_timer(0.07).timeout
		alphas.append(ed._flash.modulate.a)
	_check(ed._flash.visible and alphas.min() < 0.15 and alphas.max() > 0.85, "blank squares flash slowly (%.2f..%.2f)" % [alphas.min(), alphas.max()])
	ed._flash.set_process(false)
	ed._flash.modulate.a = 1.0
	_cam.zoom = Vector2(0.6, 0.6)
	_cam.global_position = Vector2(900, 300)
	await _shot("1_blank_flash_on")
	ed._flash.modulate.a = 0.0
	await _shot("2_blank_flash_off")
	ed._flash.set_process(true)
	_cam.zoom = Vector2.ONE

	# -- done with the footprint: pick floor + walls in one pop-up, all outside
	await _click(sg.out_cell_rect(A).get_center())
	_check(_menu() == null, "clicking a square twice doesn't interrupt the layout")
	var pal_b: Rect2 = ed._palette.get_global_rect()
	_check(ed._footprint_btn.is_visible_in_tree() and Rect2(Vector2.ZERO, VIEW).encloses(pal_b), "Done with Footprint shows, and fits %s" % pal_b)
	ed._footprint_btn.pressed.emit()
	await _frames(2)
	var menu := _menu()
	_check(menu != null and ms.is_open(), "it pops up the floor + wall choices")
	await _shot("3_picker")
	_button(menu, "Back").pressed.emit()
	await _frames(2)
	_check(_menu() == null and ed._editing and sg.is_square_blank("brewery", A), "Back returns to the layout")
	ed._footprint_btn.pressed.emit()
	await _frames(2)
	menu = _menu()
	cash = em.money
	_pick(menu, "Stone")
	_check(_button(menu, "Build It").disabled, "walls alone aren't enough")
	_pick(menu, "Hex Tile")
	_check(_button(menu, "✓ Stone") != null and _button(menu, "✓ Hex Tile") != null, "the picked ones get a tick")
	await _shot("3b_picked")
	em.money = 100.0
	_button(menu, "Build It").pressed.emit()
	await _frames(2)
	_check(_menu() != null and sg.is_square_blank("brewery", A) and em.money == 100.0, "nothing built without the money for it")
	em.money = cash
	_button(menu, "Build It").pressed.emit()
	await _frames(3)
	for c in [A, B]:
		_check(sg.square_wall("brewery", c) == "stone" and sg.square_floor_style("brewery", c) == "hex", "stone walls + hex tile go on %s" % c)
	_check(is_equal_approx(cash - em.money, 360.0), "...for $%d" % int(cash - em.money))
	_check(not ed._flash.visible and not ed._footprint_btn.visible, "nothing flashes any more")
	_check(_menu() == null and not ms.is_open() and not ed._editing, "and you're back in the yard")
	_cam.zoom = Vector2(0.6, 0.6)
	_cam.global_position = Vector2(900, 300)
	await _shot("4_filled")
	_cam.zoom = Vector2.ONE

	# -- inside: a blank square flashes there too, and Build Mode fills it
	sg.claim_square("brewery", E, "blank", "blank")
	await _enter("res://scenes/main.tscn")
	var bi = null
	for n in current_scene.find_children("*", "Node2D", true, false):
		if "_epoxy_color_btn" in n:
			bi = n
	bi._toggle_edit()
	var inside: Vector2 = sg.interior_cell_rect("brewery", E).get_center()
	_cam.global_position = inside
	await _shot("5_inside_blank")
	bi._apply_at(inside)
	await _frames(2)
	menu = _menu()
	_check(menu != null and ms.is_open(), "Build Mode opens the picker on a blank square")
	_check(_button(menu, "This square").disabled, "nothing to buy until something is picked")
	for pick in ["Wood", "Concrete"]:
		_pick(menu, pick)
	await _shot("5b_inside_picker")
	_button(menu, "This square").pressed.emit()
	await _frames(3)
	_check(not ms.is_open() and not paused, "the picker closes itself")
	_check(sg.blank_squares("brewery").is_empty(), "nothing is blank any more")

	# -- reinforcing a roof for big tanks (it used to be on the Landscaping menu)
	bi._select_tool("roof")
	bi._apply_at(Vector2(500, 500))
	_check(sg.is_tank_roof_at("brewery", Vector2(500, 500)) and not sg.is_tank_roof_at("brewery", Vector2(900, 500)), "Build Mode reinforces the roof over one square")
	bi._toggle_edit()

	# -- a 100 BBL brewhouse puts the tank farm on the menu
	for s in get_nodes_in_group("brewhouse_site"):
		s.size_bbl = 100
	ss.snapshot_scene_data()
	await _enter("res://scenes/outside.tscn")
	ed = current_scene.get_node("World/WatershedEditor")
	var placer = current_scene.get_node("World/TankFarmPlacer")
	ed._toggle_edit()
	await _frames(3)
	_check(_tools(ed) == ["farmland", "build", "tankfarm"], "a 100 BBL brewhouse adds the tank farm")
	var pal: Rect2 = ed._palette.get_global_rect()
	_check(Rect2(Vector2.ZERO, VIEW).encloses(pal) and not pal.intersects(ed._topo_btn.get_global_rect()), "the full menu fits the screen %s" % pal)
	ed._select_tool("tankfarm")
	cash = em.money
	for bad in [["away from the brewery", Vector2(1500, 1000)], ["on the brewery", Vector2(1300, -200)], ["north, door against the wall", Vector2(1300, -1050)], ["over the front door", Vector2(1290, 650)]]:
		await _click(bad[1])
		_check(sg.tank_farms.is_empty() and em.money == cash, "tank farm refused %s: %s" % [bad[0], placer.plan_at(bad[1]).why])
	var east := Vector2(2600, -450)
	print("east plan: %s / %s" % [placer.plan_at(east), ed._tank_farm_problem(placer.plan_at(east))])
	await _click(east)
	_check(sg.tank_farms.size() == 1 and is_equal_approx(cash - em.money, placer.cost()), "tank farm built beside the brewery for $%d" % int(cash - em.money))
	_check(not ed._tool_buttons["tankfarm"].visible, "...and it's off the menu again")
	_check(not sg.can_claim_square("brewery", Vector2i(23, -5)), "no building squares on top of it")
	_cam.zoom = Vector2(0.4, 0.4)
	_cam.global_position = Vector2(2200, 0)
	ed._select_tool("build")
	await _shot("6_tank_farm")

	# -- the sour warehouse still grows, a wing at a time (the tank farm took the west side)
	_cam.zoom = Vector2.ONE
	await _click(ed._wing_rect("sour:east").get_center())
	_check(sg.bay_claimed("sour:east"), "one click builds the sour warehouse's east wing")

	# -- save + load, through JSON like a real save
	sg.claim_square("brewery", Vector2i(3, 4), "blank", "blank")
	var data = JSON.parse_string(JSON.stringify(sg.get_save_data()))
	var farm: Dictionary = sg.tank_farms[0].duplicate()
	sg.room_squares = {}
	sg.tank_farms = []
	sg.load_save_data(data)
	_check(sg.is_square_blank("brewery", Vector2i(3, 4)) and sg.square_wall("brewery", A) == "stone", "blank and finished squares survive a save")
	_check(sg.tank_farms.size() == 1 and sg.tank_farms[0] == farm, "the tank farm survives a save")

	print("RESULT: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(_fails)
