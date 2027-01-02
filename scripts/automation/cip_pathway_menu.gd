# cip_pathway_menu.gd — a cleaning pathway's menu: what it's doing, its bypass, and the
# meters, which slide anywhere along either pipe (drag them, or use the slider).
#   CipPathwayMenu.open(gear_entry)
class_name CipPathwayMenu
extends HotWaterTankMenu

var _add: Dictionary = {}            # meter type → its button
var _picks: HBoxContainer
var _picked := 0                     # which fitted meter the controls below move
var _tools: VBoxContainer
var _name: Label
var _pipes: Dictionary = {}          # pipe → its button
var _off: Button
var _along: HSlider
var _count: HBoxContainer            # a flow meter's two readings
var _flow: Label
var _use: Label
var _hoses: Dictionary = {}          # line → its button
var _dragging := false
var _heat: Label                     # the warm-up: what the return has to reach
var _heat_to: HSlider
var _heat_on: Button

static func open(entry: Array) -> void:
	_show(CipPathwayMenu.new(), entry)

func _build_body(v: Control) -> void:
	var lines := HBoxContainer.new()
	lines.add_theme_constant_override("separation", 8)
	v.add_child(lines)
	for line: String in CipLines.LINES:
		_hoses[line] = _button(lines, "", func() -> void:
			_close()
			CipHoseDrag.carry(_s["pathway"], line))
	var parts := HBoxContainer.new()
	parts.add_theme_constant_override("separation", 8)
	v.add_child(parts)
	for part: String in CipPathway.PARTS:
		_rows[part] = _button(parts, "", _on_part.bind(part))
	_pump_row(v, "Pump", _on_pump)
	_heat_row(v)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	v.add_child(grid)
	for type: String in CipPathway.METERS:
		_add[type] = _button(grid, "", _fit.bind(type))
	v.add_child(HSeparator.new())
	_picks = HBoxContainer.new()
	_picks.add_theme_constant_override("separation", 6)
	var row := ScrollContainer.new()         # as many meters as they like, on one line
	row.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.follow_focus = true
	_picks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_picks)
	v.add_child(row)
	_tools = VBoxContainer.new()
	_tools.add_theme_constant_override("separation", 7)
	v.add_child(_tools)
	_name = _label(_tools, "", 16, NLStyle.GOLD)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	_tools.add_child(h)
	for pipe: String in CipPathway.PIPES:
		_pipes[pipe] = _button(h, "On the %s" % CipPathway.PIPES[pipe], func() -> void: _meter()["pipe"] = pipe)
	_off = _button(h, "Take off", _take_off)
	_along = HSlider.new()
	_along.max_value = 1.0
	_along.step = 0.01
	_along.value_changed.connect(func(x: float) -> void:
		_meter()["at"] = x
		_refresh())
	_tools.add_child(_along)
	_count = HBoxContainer.new()
	_tools.add_child(_count)
	_flow = _label(_count, "", 16, NLStyle.CHALK)
	_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(_count, "Reset the count", func() -> void: _meter()["seen"] = 0.0).size_flags_horizontal = Control.SIZE_SHRINK_END
	_use = _label(_tools, "", 15, NLStyle.CHALK_SOFT)
	v.add_child(HSeparator.new())
	_rule = _label(v, "", 14, NLStyle.CHALK_SOFT)
	_hint = _label(v, "", 14, NLStyle.PEACH)
	_tip.offset_top = -110
	_list_meters()

## The heat a wash is held at, or just the heater's switch.
func _heat_row(v: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	_heat = _label(h, "", 15)
	_heat.custom_minimum_size.x = 250
	_heat_to = HSlider.new()
	_heat_to.min_value = CipHeat.WASH_MIN
	_heat_to.max_value = CipHeat.WASH_MAX
	_heat_to.step = 5.0
	_heat_to.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heat_to.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_heat_to.value_changed.connect(func(x: float) -> void:
		_s["wash_to"] = x
		_refresh())
	h.add_child(_heat_to)
	_heat_on = _button(h, "", func() -> void: _s["heat_on"] = not _s["heat_on"])

func _refresh_heat() -> void:
	var watched := CipHeat.is_watched(_s)
	_heat.get_parent().visible = watched or _s["heater"]
	_heat_to.visible = watched
	_heat_on.visible = not watched
	_heat.text = "Warm up first, to %.0f°F" % _s["wash_to"] if watched else "Heater, for the next wash"
	_heat_to.set_value_no_signal(_s["wash_to"])
	_heat_on.text = "On" if _s["heat_on"] else "Off"

func _build_buttons(h: Control) -> void:
	_button(h, "Pipes and valves…", func() -> void:
		_close()
		CipConnectMenu.open(_entry))
	_button(h, "Close", _close)

## Swaps the pump. The pathway's own one stays by it; any other goes back on the shelf.
func _on_pump(kind: String) -> void:
	_msg.text = ""
	if get_node("/root/TankAutomation").clean_on(_s["pathway"]) != "":
		_msg.text = "The pump is busy with a clean."
		return
	if kind != _s["pump"]:
		if kind != CipPump.OWN and not _obtain(CipPump.KINDS[kind]):
			return
		if _s["pump"] != CipPump.OWN:
			get_node("/root/CraftingInventory").add(CipPump.KINDS[_s["pump"]]["item"])
		_s["pump"] = kind

func _meters() -> Array:
	return _s["meters"]

func _meter() -> Dictionary:
	return _meters()[_picked]

func _fit(type: String) -> void:
	var m: Dictionary = CipPathway.METERS[type]
	_msg.text = ""
	if not _obtain(m):
		return
	_meters().append(CipPathway.new_meter(type, "back", _gap()))
	_picked = _meters().size() - 1
	_list_meters()

## Somewhere on the return that's clear of the other meters there.
func _gap() -> float:
	for at: float in [0.05, 0.33, 0.58, 1.0]:
		if _meters().all(func(m: Dictionary) -> bool: return m["pipe"] != "back" or absf(float(m["at"]) - at) > 0.2):
			return at
	return 0.2

func _take_off() -> void:
	_msg.text = ""
	_unpack()
	get_node("/root/CraftingInventory").add(CipPathway.METERS[_meter()["type"]]["item"])
	_meters().remove_at(_picked)
	_picked = maxi(_picked - 1, 0)
	_list_meters()
	get_node("/root/MenuStack").focus_first_control(self)

## One button per fitted meter, to pick which one the controls move.
func _list_meters() -> void:
	for c in _picks.get_children():
		_picks.remove_child(c)
		c.queue_free()
	for i in _meters().size():
		_button(_picks, str(_meters()[i]["type"]).capitalize(), func() -> void: _picked = i).add_theme_font_size_override("font_size", 12)

func _on_view_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_dragging = false
		var best := GRAB * 1.4
		if e.pressed:
			for i in _meters().size():
				var d: float = (_art.position + HotWaterTankArt.meter_spot(_meters()[i]) * zoom).distance_to(e.position)
				if d < best:
					best = d
					_picked = i
					_dragging = true
			_refresh()
	elif e is InputEventMouseMotion and _dragging:
		_meter().merge(HotWaterTankArt.pipe_at((e.position - _art.position) / zoom), true)
		_refresh()

func _process(_delta: float) -> void:
	_refresh()

func _refresh() -> void:
	var works := get_node("/root/TankAutomation")
	var n: int = _s["pathway"]
	var job: String = works.job_on(n)
	_status.text = "Free" if job == "" else job.left(1).to_upper() + job.substr(1)
	_refresh_parts()
	for part: String in _rows:
		_rows[part].text = "%s\n%s" % [CipPathway.PARTS[part]["name"], _rows[part].text]
	_refresh_pumps(_s["pump"], CipPump.OWN)
	_refresh_heat()
	var inv := get_node("/root/CraftingInventory")
	for type: String in _add:
		var m: Dictionary = CipPathway.METERS[type]
		var have: int = inv.get_count(m["item"])
		_add[type].text = "+ %s\n%s" % [type.capitalize(), "%d on hand" % have if have > 0 else "$%d" % m["buy"]]
	for line: String in _hoses:
		var end := CipLines.hose_on(n, line)
		_hoses[line].text = "%s hose: %s" % [CipLines.LINES[line].capitalize(), "carry to a tank" if end == "" else "on %s, move it" % CipLines.name_of(end)]
		_hoses[line].disabled = CipLines.hoses_stuck(n) != ""
	_tools.visible = not _meters().is_empty()
	if _tools.visible:
		_refresh_meter()
	var on: Array[String] = []
	for s: Dictionary in works.tanks_on(n):
		on.append(ChemTank.tank_name(s))
	var to: Array = CipLines.line_reach(n, "out").map(CipLines.name_of)
	_rule.text = "It can clean: %s.  On the skid: %s." % [", ".join(to) if not to.is_empty() else "nothing yet (a tank needs a supply)", ", ".join(on) if not on.is_empty() else "no tanks yet"]
	_hint.text = CipLines.hint(n)
	if _hint.text == "":
		_hint.text = CipPathway.hint(_s)
	_hint.visible = _hint.text != ""
	_msg.visible = _msg.text != ""
	_tip.text = CipPump.on_path(_s["pump"]) + ("\n\nDrag a meter anywhere along the two pipes." if _tools.visible else "")

func _refresh_meter() -> void:
	var m := _meter()
	_name.text = CipPathway.METERS[m["type"]]["name"]
	for i in _picks.get_child_count():
		_picks.get_child(i).modulate.a = 1.0 if i == _picked else 0.55
	for pipe: String in _pipes:
		_pipes[pipe].modulate.a = 1.0 if m["pipe"] == pipe else 0.55
	_along.set_value_no_signal(m["at"])
	_use.text = CipPathway.use_of(m)
	_count.visible = m["type"] == "flow"
	if _count.visible:
		var gpm := 0.0
		for what in CipPathway.sees(m):
			gpm += get_node("/root/TankAutomation").flow_rate(_s["pathway"], what)
		_flow.text = "%.0f gal/min now  ·  %.0f gal so far" % [gpm, float(m.get("seen", 0.0))]
