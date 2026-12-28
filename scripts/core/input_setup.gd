# input_setup.gd  (autoload: InputSetup)
# ─────────────────────────────────────────────────────────────────────────────
# Applies keyboard + Xbox-controller bindings ONCE at startup so input works in
# every scene — on foot (brewery, outside, cave) and in the 3D driving scene —
# without editing the verbose project.godot InputMap by hand.
#
#   ON FOOT:  left stick / WASD move (already bound in project.godot)
#   DRIVING:  left stick / A,D steer · RT (or W) gas · LT (or S) brake · A handbrake (drift)
#   AIR:      stick L/R (A,D) spins the car (360s)
#   CAVE:     A dig · X support · Y place pipe · RB next pipe part · D-pad map/
#             exit path/rotate/valve · hold RB Echo Fork · B switch view · right stick turns the
#             cube map, RT/LT zoom it in/out · LB crack air keg · L3 place one
#   GLOBAL:   Start / Esc pause · A confirm · B back · D-pad/stick menu nav
# ─────────────────────────────────────────────────────────────────────────────
extends Node

func _ready() -> void:
	# dedicated driving throttle actions (kept separate from on-foot move_up/down
	# so the triggers don't walk the player around when out of the car)
	_ensure("gas")
	_key("gas", KEY_W); _key("gas", KEY_UP); _axis("gas", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_ensure("brake")
	_key("brake", KEY_S); _key("brake", KEY_DOWN); _axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)

	# handbrake (exists in project.godot as Space + a joypad button) — make sure
	# the drift button is the A face button (was B)
	_ensure("handbrake")
	_key("handbrake", KEY_SPACE); _button("handbrake", JOY_BUTTON_A)

	# sprint on foot: Shift (already) + Left Bumper
	_ensure("run")
	_button("run", JOY_BUTTON_LEFT_SHOULDER)

	# right stick = free-look camera while driving (look sides / behind)
	_ensure("look_left");  _axis("look_left",  JOY_AXIS_RIGHT_X, -1.0)
	_ensure("look_right"); _axis("look_right", JOY_AXIS_RIGHT_X,  1.0)
	_ensure("look_up");    _axis("look_up",    JOY_AXIS_RIGHT_Y, -1.0)
	_ensure("look_down");  _axis("look_down",  JOY_AXIS_RIGHT_Y,  1.0)

	# delivery invoice book while driving: flip pages (Q/E, bumpers), hold to read
	# it full-size (Tab, Y), and the GPS phone (G, Back/View)
	_ensure("invoice_prev");  _key("invoice_prev", KEY_Q);    _button("invoice_prev", JOY_BUTTON_LEFT_SHOULDER)
	_ensure("invoice_next");  _key("invoice_next", KEY_E);    _button("invoice_next", JOY_BUTTON_RIGHT_SHOULDER)
	_ensure("invoice_raise"); _key("invoice_raise", KEY_TAB); _button("invoice_raise", JOY_BUTTON_Y)
	_ensure("gps_phone");     _key("gps_phone", KEY_G);       _button("gps_phone", JOY_BUTTON_BACK)
	_ensure("repack_pallet"); _key("repack_pallet", KEY_P);  _button("repack_pallet", JOY_BUTTON_X)
	# the camera (photos for social posts): K on keyboard; pause menu → Camera on a pad
	_ensure("photo_camera"); _key("photo_camera", KEY_K)

	# on-foot hold/secondary action: hose a mess, water crops, pull a keg off
	# the tap (Q, X). Forklift: B dismounts, Y toggles turtle mode (in code).
	_ensure("alt_action"); _key("alt_action", KEY_Q); _button("alt_action", JOY_BUTTON_X)
	# taproom closed: open the tap line cleaning menu at a tap (C; pad Y uses pad_y_target)
	_ensure("clean_line"); _key("clean_line", KEY_C)
	# forest: what can you do with the ground under you (walk-worn tracks)
	_ensure("track_menu"); _key("track_menu", KEY_T); _button("track_menu", JOY_BUTTON_RIGHT_STICK)
	# forest: your hand-drawn map (M; D-pad up like the cave map) — opens anywhere in the forest
	_ensure("forest_map"); _key("forest_map", KEY_M); _button("forest_map", JOY_BUTTON_DPAD_UP)

	# cave tools (keys live in project.godot). Air kegs sit on the triggers —
	# CaveDigController edge-detects those itself since trigger axes repeat.
	_button("place_support",       JOY_BUTTON_X)
	_button("place_pipe",          JOY_BUTTON_Y)
	_button("switch_view",         JOY_BUTTON_B)            # cave: tap = down a floor, hold = up (Q / Z on keys)
	_ensure("cave_up"); _key("cave_up", KEY_Z)
	# the Echo Fork: X strikes it, C opens its dial (on a pad: hold RB for the dial)
	_ensure("echo_ping"); _key("echo_ping", KEY_X)
	_ensure("echo_tune"); _key("echo_tune", KEY_C)
	# air kegs moved off the triggers (those zoom the cube map now): LB cracks
	# one (no sprint in the cave), L3 places one
	_button("use_air_keg",         JOY_BUTTON_LEFT_SHOULDER)
	_button("place_air_keg",       JOY_BUTTON_LEFT_STICK)
	_button("toggle_cave_map",     JOY_BUTTON_DPAD_UP)
	_button("show_path_to_exit",   JOY_BUTTON_DPAD_DOWN)
	_button("rotate_pipe_part",    JOY_BUTTON_DPAD_LEFT)
	_button("toggle_pipe_valve",   JOY_BUTTON_DPAD_RIGHT)
	_button("toggle_pipe_builder", JOY_BUTTON_BACK)
	_ensure("pipe_part_next"); _button("pipe_part_next", JOY_BUTTON_RIGHT_SHOULDER)

	# pause on Esc + Start
	_ensure("pause")
	_button("pause", JOY_BUTTON_START)

	# menu navigation on the pad
	_button("ui_accept", JOY_BUTTON_A)
	_button("ui_cancel", JOY_BUTTON_B)
	_button("ui_up",    JOY_BUTTON_DPAD_UP);    _axis("ui_up",    JOY_AXIS_LEFT_Y, -1.0)
	_button("ui_down",  JOY_BUTTON_DPAD_DOWN);  _axis("ui_down",  JOY_AXIS_LEFT_Y,  1.0)
	_button("ui_left",  JOY_BUTTON_DPAD_LEFT);  _axis("ui_left",  JOY_AXIS_LEFT_X, -1.0)
	_button("ui_right", JOY_BUTTON_DPAD_RIGHT); _axis("ui_right", JOY_AXIS_LEFT_X,  1.0)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)

func _key(action: String, keycode: int) -> void:
	if _has_key(action, keycode):
		return
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)

func _button(action: String, index: int) -> void:
	if _has_button(action, index):
		return
	var ev := InputEventJoypadButton.new()
	ev.button_index = index
	InputMap.action_add_event(action, ev)

func _axis(action: String, axis: int, value: float) -> void:
	if _has_axis(action, axis, value):
		return
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)

func _has_key(action: String, keycode: int) -> bool:
	if not InputMap.has_action(action):
		return false
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and (e.physical_keycode == keycode or e.keycode == keycode):
			return true
	return false

func _has_button(action: String, index: int) -> bool:
	if not InputMap.has_action(action):
		return false
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and e.button_index == index:
			return true
	return false

func _has_axis(action: String, axis: int, value: float) -> bool:
	if not InputMap.has_action(action):
		return false
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion and e.axis == axis and signf(e.axis_value) == signf(value):
			return true
	return false
