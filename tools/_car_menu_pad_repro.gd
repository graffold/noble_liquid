# Repro: pad A on the car menu's "Start today's deliveries" button, in the real parking lot.
#   Godot --headless --path . -s res://tools/_car_menu_pad_repro.gd
extends SceneTree
var _door = null
func _initialize() -> void:
	_go.call_deferred()
func _btn(label: String) -> Button:
	for n in _door.find_children("*", "Button", true, false):
		if (n as Button).text.contains(label):
			return n
	return null
func _press_a(down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = JOY_BUTTON_A
	e.pressed = down
	e.pressure = 1.0 if down else 0.0
	Input.parse_input_event(e)
func _go() -> void:
	await process_frame
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear(); dr.truck.clear()
	dr.post_test_manifest()
	var pm = root.get_node("PlayerMover")
	var sc: Node = load("res://scenes/outside.tscn").instantiate()
	root.add_child(sc)
	current_scene = sc
	for i in 40: await process_frame
	print("scene=", current_scene.name," transitioning=", pm.is_transitioning, " cooldown=", pm._door_cooldown)
	for n in current_scene.find_children("*", "Area2D", true, false):
		if n.get_script() == load("res://scripts/logistics/car_door.gd"):
			_door = n
	if _door == null:
		print("no car door"); quit(); return
	print("door=", _door,"  menu already open=", _door._layer != null)
	if _door._layer == null:
		_door._open_menu()
	await process_frame
	var b := _btn("Start today")
	b.pressed.connect(func(): print("PRESSED signal  transitioning=", pm.is_transitioning, " cooldown=", pm._door_cooldown))
	b.grab_focus()
	await process_frame
	print("focus: ", root.gui_get_focus_owner().get("text") if root.gui_get_focus_owner() else null)
	_press_a(true)
	for i in 3: await process_frame
	print("after A down: layer=", _door._layer if is_instance_valid(_door) else "-", " focus=", root.gui_get_focus_owner().get("text") if root.gui_get_focus_owner() else null)
	_press_a(false)
	for i in 30: await process_frame
	print("after A up: scene=", current_scene.name if current_scene else null, " paused=", paused)
	quit()
