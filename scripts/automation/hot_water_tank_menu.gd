# hot_water_tank_menu.gd — set up a hot or cold water tank (ChemTankMenu adds the chemical): fit parts, place the sensors, try it.
#   HotWaterTankMenu.open(gear_entry)
# The tank keeps running while this is open (the rest of the game waits), so the player
# sees at once what a change does.
class_name HotWaterTankMenu
extends CanvasLayer

const MINUTES_PER_SEC := 1.5   # game minutes per real second while the menu is open
const GRAB := 34.0             # px round a sensor that picks it up

var zoom := 4.4
var _art_at := Vector2(208, 400)
var _entry: Array
var _s: Dictionary
var _art: HotWaterTankArt
var _view: Control
var _held := ""                # sensor being dragged
var _tip: Label
var _status: Label
var _rule: Label
var _hint: Label
var _msg: Label
var _supply: Button
var _drain: Button
var _rows: Dictionary = {}     # part → its button
var _pumps: Dictionary = {}    # kind of pump → its button
var _paths: Dictionary = {}    # pathway number → its button
var _sliders: Dictionary = {}  # "low" / "high" → {label, slider}

static func open(entry: Array) -> void:
	_show(HotWaterTankMenu.new(), entry)

static func _show(m: HotWaterTankMenu, entry: Array) -> void:
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	if entry.size() < 5 or scene == null or scene.get_node_or_null("HotWaterTankMenu") != null:
		m.free()
		return
	m.name = "HotWaterTankMenu"
	m._entry = entry
	m._s = entry[4]
	scene.add_child(m)

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuStack").push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -500; panel.offset_right = 500
	panel.offset_top = -330; panel.offset_bottom = 330
	add_child(panel)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	panel.add_child(cols)
	_build_view(cols)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 7)
	cols.add_child(v)
	_label(v, ChemTank.tank_name(_s).capitalize(), 24, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_status = _label(v, "", 15)
	v.add_child(HSeparator.new())
	_build_body(v)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fill)
	_msg = _label(v, "", 13, NLStyle.GOLD)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	_build_buttons(h)
	_refresh()
	get_node("/root/MenuStack").focus_first_control(v)

func _build_buttons(h: Control) -> void:
	_drain = _button(h, "", func() -> void: _s["draining"] = not _s["draining"])
	_supply = _button(h, "", func() -> void: LevelControl.set_open(_s, not _s["open"]))
	_button(h, "Close", _close)

## Which cleaning pathway the tank is piped to.
func _path_row(v: Control) -> void:
	var h := HFlowContainer.new()
	v.add_child(h)
	_label(h, "On pathway", 15).custom_minimum_size.x = 100
	var works := get_node("/root/TankAutomation")
	for n: int in ([1] if works.numbers().is_empty() else works.numbers()):
		_paths[n] = _button(h, "", func() -> void: _s["path"] = n)

## The parts, the sensor heights, the rule and the hint.
func _build_body(v: Control) -> void:
	for part: String in LevelControl.PARTS:
		_part_row(v, part)
	if not ChemTank.is_chem(_s):
		_path_row(v)
	v.add_child(HSeparator.new())
	for k: String in ["high", "low"]:
		_slider_row(v, k)
	_rule = _label(v, "", 15, NLStyle.CHALK_SOFT)
	_hint = _label(v, "", 15, NLStyle.PEACH)
	_hint.custom_minimum_size.y = 44

func _build_view(cols: Control) -> void:
	_view = Control.new()
	_view.custom_minimum_size = Vector2(430, 0)
	_view.clip_contents = true
	_view.gui_input.connect(_on_view_input)
	cols.add_child(_view)
	_art = HotWaterTankArt.new()
	_art.state = _s
	_art.with_tank = true
	_art.scale = Vector2.ONE * zoom
	_art.position = _art_at
	_view.add_child(_art)
	_tip = _label(_view, "Drag a sensor up or down the tank.", 14, NLStyle.CHALK_SOFT)
	_tip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_tip.offset_top = -26
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 34)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(func() -> void:
		action.call()
		_refresh())
	to.add_child(b)
	return b

func _part_row(v: Control, part: String) -> void:
	var h := HBoxContainer.new()
	v.add_child(h)
	_label(h, ChemTank.parts_for(_s)[part]["name"], 15).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := _button(h, "", _on_part.bind(part))
	b.custom_minimum_size.x = 250
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	_rows[part] = b

func _slider_row(v: Control, k: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var l := _label(h, "", 15)
	l.custom_minimum_size.x = 220
	var sl := HSlider.new()
	sl.min_value = LevelControl.AT_MIN
	sl.max_value = LevelControl.AT_MAX
	sl.step = 0.01
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.value_changed.connect(func(x: float) -> void: _set_level(k, x))
	h.add_child(sl)
	_sliders[k] = {"label": l, "slider": sl}

## The level a slider sets: a contact sensor's height, or the radar's start / stop.
func _level_key(k: String) -> String:
	if _s["radar"]:
		return "start_at" if k == "low" else "stop_at"
	return k + "_at"

func _set_level(k: String, x: float) -> void:
	_s[_level_key(k)] = clampf(x, LevelControl.AT_MIN, LevelControl.AT_MAX)
	LevelControl.forget_mistakes(_s)
	_refresh()

func _on_part(part: String) -> void:
	var inv := get_node("/root/CraftingInventory")
	var p: Dictionary = ChemTank.parts_for(_s)[part]
	_msg.text = ""
	if _s[part]:
		_unpack()
		_s[part] = false
		inv.add(p["item"])
	elif _obtain(p):
		_s[part] = true
	LevelControl.forget_mistakes(_s)

## One of `p` off the shelf, or bought. False = can't afford it.
func _obtain(p: Dictionary) -> bool:
	var em := get_node("/root/EconomyManager")
	if get_node("/root/CraftingInventory").remove(p["item"]):
		return true
	if em.can_afford(float(p["buy"])):
		em.spend_money(float(p["buy"]))
		return true
	_msg.text = "You can't afford that yet. You can make one at the metal shop."
	return false

## One button per kind of pump. `own` = the kind that's there for nothing.
func _pump_row(v: Control, text: String, pick: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	_label(h, text, 15).custom_minimum_size.x = 100
	for kind: String in CipPump.KINDS:
		_pumps[kind] = _button(h, "", pick.bind(kind))

func _refresh_pumps(fitted: String, own := "") -> void:
	for kind: String in _pumps:
		var p: Dictionary = CipPump.KINDS[kind]
		var have: int = get_node("/root/CraftingInventory").get_count(p["item"])
		_pumps[kind].text = p["name"] if kind == fitted or kind == own else "%s  %s" % [p["name"], "(%d)" % have if have > 0 else "$%d" % p["buy"]]
		_pumps[kind].modulate.a = 1.0 if kind == fitted else 0.55

## The first part to come off a ready-made one.
func _unpack() -> void:
	if _s["factory"]:
		CellarGear.unpack(get_tree(), _entry)
		_msg.text = "It's a plain one with parts on it now, and it's priced as that if you sell it."

func _on_view_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_held = ""
		if e.pressed and not _s["radar"]:
			var best := GRAB
			for k: String in ["low", "high"]:
				var d: float = (_art.position + HotWaterTankArt.sensor_spot(_s[k + "_at"]) * zoom).distance_to(e.position)
				if _s[k] and d < best:
					best = d
					_held = k
	elif e is InputEventMouseMotion and _held != "":
		_set_level(_held, HotWaterTankArt.height_at((e.position.y - _art.position.y) / zoom))

func _process(delta: float) -> void:
	var works := get_node("/root/TankAutomation")
	works.share_out(_s)
	works.run(_entry, delta * MINUTES_PER_SEC)
	_refresh()

func _refresh() -> void:
	var doing := "Filling" if _s["open"] else "Supply closed"
	_status.text = "%d of %d gallons  ·  %s%s" % [roundi(_s["gal"]), int(LevelControl.CAPACITY), doing, "  ·  Water running out" if _s["draining"] else ""]
	_refresh_parts()
	_refresh_levels()

func _refresh_parts() -> void:
	for n: int in _paths:
		var built: bool = not get_node("/root/TankAutomation").pathway(n).is_empty()
		_paths[n].text = str(n) if built else "%d (not built)" % n
		_paths[n].modulate.a = 1.0 if _s["path"] == n else 0.55
	var inv := get_node("/root/CraftingInventory")
	var parts := ChemTank.parts_for(_s)
	for part: String in _rows:
		var b: Button = _rows[part]
		var p: Dictionary = parts[part]
		var have: int = inv.get_count(p["item"])
		if _s[part]:
			b.text = "Take off"
		else:
			b.text = "Fit  (%d on hand)" % have if have > 0 else "Buy and fit  $%d" % p["buy"]

func _refresh_levels() -> void:
	for k: String in _sliders:
		var at: float = _s[_level_key(k)]
		var on: bool = _s["radar"] or _s[k]
		var what := ("Start filling at" if k == "low" else "Stop filling at") if _s["radar"] else ("Low sensor height" if k == "low" else "High sensor height")
		_sliders[k]["label"].text = "%s: %d%%" % [what, roundi(at * 100.0)]
		_sliders[k]["label"].modulate.a = 1.0 if on else 0.45
		_sliders[k]["slider"].editable = on
		_sliders[k]["slider"].set_value_no_signal(at)
	_tip.visible = not _s["radar"] and (_s["low"] or _s["high"])
	_rule.text = LevelControl.rule_text(_s)
	var hint := LevelControl.hint(_s)
	_hint.text = hint if hint != "" else "It's looking after itself. Run some water out and watch it refill."
	_hint.add_theme_color_override("font_color", NLStyle.PEACH if hint != "" else NLStyle.MINT)
	_drain.text = "Stop the water" if _s["draining"] else "Run water out"
	_supply.text = "Close supply" if _s["open"] else "Open supply"
	_supply.disabled = LevelControl.is_auto(_s) and not _s["spilling"]
	_supply.tooltip_text = "The control box is in charge of the valve." if _supply.disabled else ""

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	get_node("/root/MenuStack").pop()
	queue_free()
