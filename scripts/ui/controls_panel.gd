class_name ControlsPanel
extends PanelContainer
## The "Controls" card on every pause menu: what each button does WHERE YOU ARE
## (the forest shows the map and path buttons, the cave shows digging, and so on).
##
## To change what a place shows, edit its list in places() / road_rows() below. A row is
##   ["What it does", "keyboard text", "controller text"]
## {action} in the text becomes the real key / button bound to that action (see
## input_setup.gd), so a rebound key can't leave this card out of date. Leave the
## controller text off when it's the same action; use "" to hide a row on that device.

const WIDTH := 400.0

var _rows: VBoxContainer = null
var _title: Label = null
var _showing_pad: bool = false


# ── What each place shows ────────────────────────────────────────────────────

const MOVE := ["Walk", "{move_up} {move_left} {move_down} {move_right}", "Left stick"]
const RUN := ["Run", "Hold {run}"]
const PHOTO := ["Take a photo", "{photo_camera}", ""]   # on a pad: the Camera button beside this card
const PART_MENU := ["Open a hose, valve or part's menu", "Right-click", "Y"]
const BUILD := ["Build Mode", "Button on screen", "Back"]

## scene file name → [title, rows]. Walking, running and photos are added to all of them.
static func places() -> Dictionary:
	return {
		"forest": ["The Forest", [
			["Open your map", "{forest_map}"],
			["Make a path, clear brambles, cross water", "{track_menu}"],
			["Pick plants, use what's next to you", "{interact}"],
			["Chop a tree (let go to swing)", "Hold {interact}"],
			["Pick fruit green (keeps longer)", "{alt_action}"],
			["Zoom out and back in", "Mouse wheel", "D-pad ▼"],
		]],
		"cave": ["The Cave", [
			["Dig ahead (hold to keep going), or use the lift", "{interact}"],
			["Strike the Echo Fork", "{echo_ping}", ""],
			["Tune the Echo Fork", "{echo_tune}", "Hold {pipe_part_next}"],
			["Go down a floor", "{switch_view}", "Tap {switch_view}"],
			["Go up a floor", "{cave_up}", "Hold {switch_view}"],
			["Put up a support beam", "{place_support}"],
			["Show or hide the cave map", "{toggle_cave_map}"],
			["Turn the map", "Drag it", "Right stick"],
			["Zoom the map", "Mouse wheel", "LT / RT"],
			["Show the way out", "{show_path_to_exit}"],
			["Cellar menu: barrels, chimney, doors", "{track_menu}"],
			["Breathe from an air keg", "{use_air_keg}"],
			["Set down an air keg", "{place_air_keg}"],
			["Place a pipe", "{place_pipe}"],
			["Choose the pipe part", "{pipe_mode_straight} to {pipe_mode_elbow}", "{pipe_part_next}"],
			["Turn the pipe part", "{rotate_pipe_part}"],
			["Change the pipe you're standing on", "{toggle_pipe_valve}"],
			["Open the pipe builder", "{toggle_pipe_builder}"],
		]],
		"main": ["The Brewery", [
			["Use tanks, desks, doors, taps", "{interact}"],
			PART_MENU,
			["Hose down a mess", "Hold {alt_action}"],
			["Pull a keg off its tap", "{alt_action}"],
			["Clean the tap lines", "{clean_line}", "Y"],
			BUILD,
		]],
		"taproom_open": ["The Taproom", [
			["Pour at a tap, use what's next to you", "{interact}"],
			["Serve a waiting guest", "Click them", "{interact}"],
			["Ask a drinking guest how it is", "Click them", "Y"],
			["Look through the order tickets", "Point at one", "D-pad ▲ ▼"],
			["Pull a keg off its tap", "{alt_action}"],
			["Hose down a mess", "Hold {alt_action}"],
		]],
		"outside": ["Outside", [
			["Use doors, the car, farm plots", "{interact}"],
			["Water the crops around you", "Hold {alt_action}"],
		]],
		"sour_warehouse": ["The Sour Warehouse", [
			["Use barrels, tanks, doors", "{interact}"],
			PART_MENU,
			BUILD,
		]],
		"tank_farm_cellar": ["The Tank Cellar", [
			["Use tanks and doors", "{interact}"],
			PART_MENU,
		]],
		"malt_house": ["The Malt House", [["Use machines and doors", "{interact}"]]],
		"pelletizer": ["The Hop House", [["Use machines and doors", "{interact}"]]],
		"qa_lab": ["The QA Lab", [["Use the lab benches and doors", "{interact}"]]],
		"hop_nursery": ["The Hop Nursery", [["Use benches, beds and doors", "{interact}"]]],
		"pantry": ["The Pantry", [["Use shelves and doors", "{interact}"]]],
		"npc_brewery": ["Visiting", [["Talk, use what's next to you", "{interact}"]]],
	}


static func forklift_rows() -> Array:
	return [
		["Drive", "{move_up} {move_left} {move_down} {move_right}", "Left stick"],
		["Lift or lower the forks", "{interact}"],
		["Slow, careful driving on / off", "T", "Y"],
		["Get off", "Q", "B"],
	]


static func jack_rows() -> Array:
	return [
		["Push, pull and steer", "{move_up} {move_left} {move_down} {move_right}", "Left stick"],
		["Lift or lower the pallet", "{interact}"],
		["Let go of the jack", "Q", "B"],
	]


## Driving. Some maps have extra buttons, so ask the map what it has.
static func road_rows(scene: Node) -> Array:
	var file: String = scene.scene_file_path.get_file().get_basename()
	var rows: Array = [
		["Gas", "{gas}"],
		["Brake / reverse", "{brake}"],
		["Steer (spins the car in the air)", "{move_left} {move_right}", "Left stick"],
		["Handbrake, to drift", "{handbrake}"],
		["Look around", "", "Right stick"],
		["Camera closer / higher", "= / -", "D-pad ▲ ▼"],
	]
	var route: Node = scene.get_node_or_null("DeliveryRoute")   # the invoice book + phone run
	if route != null:
		rows.append(["Flip through the invoices", "{invoice_prev} / {invoice_next}"])
		rows.append(["Read the invoice up close", "Hold {invoice_raise}"])
		rows.append(["GPS phone", "{gps_phone}"])
		if route.has_method("_pallet_mode") and route.call("_pallet_mode"):
			rows.append(["Re-pack the pallet (when stopped)", "{repack_pallet}"])
	rows.append(["Put the car back", "R", "Y" if scene.has_method("_pad_y_pressed") else ""])
	rows.append(["Swap vehicle", "1 to 9", ""])
	if file in ["dirt_lesson", "maple_meadows"]:
		rows.append(["Slide into a corner", "Let off the gas and steer"])
	if file == "delivery_test_track_3d":
		rows.append(["Change the load", "L", ""])
		rows.append(["Change the upgrade", "U", ""])
		rows.append(["Next handling test", "H", ""])
		rows.append(["Drag strip and back", "T", ""])
	rows.append(PHOTO)
	return rows


## [title, rows] for wherever the player is right now.
static func here(tree: SceneTree) -> Array:
	var scene: Node = tree.current_scene
	if scene != null and scene is Node3D:
		return ["Driving", road_rows(scene)]
	var mover: Node = tree.root.get_node_or_null("PlayerMover")
	var mode: int = int(mover.get("mode")) if mover else 0
	if mode == 1:
		return ["Pallet Jack", jack_rows()]
	if mode == 2:
		return ["Forklift", forklift_rows()]
	var file: String = scene.scene_file_path.get_file().get_basename() if scene != null else ""
	var gm: Node = tree.root.get_node_or_null("GameManager")
	if file == "main" and gm != null and int(gm.get("current_state")) == GameManager.GameState.TAPROOM:
		file = "taproom_open"
	var place: Array = places().get(file, ["On Foot", [["Use what's next to you", "{interact}"]]])
	var run: Array = RUN if file != "cave" else [RUN[0], RUN[1], ""]   # LB is the air keg down there
	return [place[0], [MOVE, run] + place[1] + [PHOTO]]


# ── Button names ─────────────────────────────────────────────────────────────

const PAD_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back", JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_LEFT_STICK: "Click left stick", JOY_BUTTON_RIGHT_STICK: "Click right stick",
	JOY_BUTTON_DPAD_UP: "D-pad ▲", JOY_BUTTON_DPAD_DOWN: "D-pad ▼",
	JOY_BUTTON_DPAD_LEFT: "D-pad ◀", JOY_BUTTON_DPAD_RIGHT: "D-pad ▶",
}
const PAD_AXES := {JOY_AXIS_TRIGGER_LEFT: "LT", JOY_AXIS_TRIGGER_RIGHT: "RT"}

## The key (or controller button) bound to an action, "" if there is none.
static func button_name(action: String, pad: bool) -> String:
	if not InputMap.has_action(action):
		return ""
	for e in InputMap.action_get_events(action):
		if not pad and e is InputEventKey:
			return OS.get_keycode_string(e.physical_keycode if e.physical_keycode != 0 else e.keycode)
		if pad and e is InputEventJoypadButton and PAD_BUTTONS.has(e.button_index):
			return PAD_BUTTONS[e.button_index]
		if pad and e is InputEventJoypadMotion and PAD_AXES.has(e.axis):
			return PAD_AXES[e.axis]
	return ""


## A row's button text for this device ("" = don't show the row).
static func row_keys(row: Array, pad: bool) -> String:
	var text: String = row[2] if pad and row.size() > 2 else row[1]
	while text.contains("{"):
		var action: String = text.get_slice("{", 1).get_slice("}", 0)
		var named: String = button_name(action, pad)
		if named == "":
			return ""
		text = text.replace("{%s}" % action, named)
	return text


# ── The card ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	name = "ControlsPanel"
	custom_minimum_size = Vector2(WIDTH, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	add_child(col)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 20)
	_title.add_theme_color_override("font_color", NLStyle.GOLD)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	col.add_child(_rows)
	visibility_changed.connect(refresh)   # the driving menus are built once and shown again later
	refresh()


## Pick up a controller mid-pause and the card switches to its buttons.
func _process(_delta: float) -> void:
	if is_visible_in_tree() and PadUI.using_pad != _showing_pad:
		refresh()


func refresh() -> void:
	if not is_visible_in_tree():
		return
	_showing_pad = PadUI.using_pad
	var info: Array = here(get_tree())
	_title.text = "Controls: %s" % info[0]
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	for row in info[1]:
		var keys: String = row_keys(row, _showing_pad)
		if keys != "":
			_add_row(row[0], keys)


func _add_row(what: String, keys: String) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	_rows.add_child(line)
	var desc := Label.new()
	desc.text = what
	desc.add_theme_font_size_override("font_size", 14)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(desc)
	var cap := Label.new()   # looks like a keycap
	cap.text = keys
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", NLStyle.INK)
	cap.add_theme_stylebox_override("normal", NLStyle.box(NLStyle.OAT, NLStyle.WOOD, 1, 6, 8.0, 1.0))
	line.add_child(cap)


## For the driving pause menus: a card to the left of the centred button column. It
## hides with that column (the gauge editor takes the whole screen).
static func attach_left_of(menu: Control) -> void:
	var side := CenterContainer.new()   # keeps the card centred whatever its height
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	side.offset_right = WIDTH + 48.0
	menu.get_parent().add_child(side)
	var card := ControlsPanel.new()
	side.add_child(card)
	menu.visibility_changed.connect(func(): card.visible = menu.visible)
