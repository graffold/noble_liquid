# own_line_panel.gd — tuning a line the player laid out: belt speeds, railings, better machines.
#   OwnLinePanel.open(line)
# Sits at the side and the line keeps running beside it (the rest of the game waits), so the
# player sees at once what a change does and where the bottles pile up.
class_name OwnLinePanel
extends CanvasLayer

const WIDE := 372.0
const BELT_NAMES := ["Pallet to filler", "Filler to labeler", "Labeler to packing"]
const STATES := ["working", "waiting", "backed up"]

var line: PackagingLine
var _at := 0                       # the belt being tuned
var _busy_lbls: Dictionary = {}    # machine → its line of text
var _lamps: Dictionary = {}
var _ups: Dictionary = {}
var _tabs: Array[Button] = []
var _wide: Array[Button] = []
var _speed: HSlider
var _rail: HSlider
var _speed_lbl: Label
var _rail_lbl: Label
var _belt_lbl: Label
var _main: Control
var _ways: Control                 # the list of ways down, in place of the rest
var _way_btn: Button
var _way_rows: Dictionary = {}     # way down → its button
var _rate: Label
var _hint: Label
var _run_btn: Button
var _msg: Label
var _ways_msg: Label
var _cam: Camera2D
var _cam_was: Camera2D

static func open(pl: PackagingLine) -> OwnLinePanel:
	var scene := pl.get_tree().current_scene
	if not pl.is_own() or scene == null or scene.get_node_or_null("OwnLinePanel") != null:
		return null
	var p := OwnLinePanel.new()
	p.name = "OwnLinePanel"
	p.line = pl
	scene.add_child(p)
	return p

func _sim() -> LineSim:
	return line.own_art().sim

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuStack").push()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -WIDE - 12.0
	panel.offset_right = -12.0
	panel.offset_top = 12
	panel.offset_bottom = -12
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	panel.add_child(v)
	_main = v
	_label(v, "Your %s line" % ("bottling" if _sim().is_bottle else "canning"), 22, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_rate = _label(v, "", 14)
	for m: String in LineSim.MACHINES:
		_machine_row(v, m)
	v.add_child(HSeparator.new())
	_belt_rows(v)
	v.add_child(HSeparator.new())
	_hint = _label(v, "", 14, NLStyle.PEACH)
	_hint.custom_minimum_size.y = 78
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fill)
	_msg = _label(v, "", 13, NLStyle.GOLD)
	var h := _row(v)
	_run_btn = _button(h, "", _start_stop)
	_button(h, "Change layout", _change)
	h = _row(v)
	_button(h, "Take it apart", _take_apart)
	_button(h, "Close", _close)
	_ways_down(panel)
	_refresh()
	_look_at_line()
	get_node("/root/MenuStack").focus_first_control(v)

## Look at the whole line, in the room beside the panel.
func _look_at_line() -> void:
	var all := line.reserved_rect()
	for f: Array in OwnLineArt.floor_of(line.own, OwnLineArt.CASE_PADS):
		all = all.merge(f[1])
	all = all.grow_individual(20, 80, 20, 20)            # the machines stand up from the floor
	var room := get_viewport().get_visible_rect().size - Vector2(WIDE + 24.0, 0)
	_cam_was = get_viewport().get_camera_2d()
	_cam = Camera2D.new()
	var z := clampf(minf(room.x / all.size.x, room.y / all.size.y), 0.5, 1.5)
	_cam.zoom = Vector2(z, z)
	line.add_child(_cam)
	_cam.position = all.get_center() + Vector2((WIDE + 24.0) * 0.5 / z, 0)
	_cam.make_current()

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _row(to: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	to.add_child(h)
	return h

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 30)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(func() -> void:
		_msg.text = ""
		action.call()
		if not is_queued_for_deletion():
			_refresh())
	to.add_child(b)
	return b

func _machine_row(v: Control, m: String) -> void:
	var h := _row(v)
	var lamp := ColorRect.new()
	lamp.custom_minimum_size = Vector2(8, 34)
	h.add_child(lamp)
	_lamps[m] = lamp
	_busy_lbls[m] = _label(h, "", 12)
	var b := _button(h, "", _upgrade.bind(m))
	b.custom_minimum_size.x = 128
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	_ups[m] = b

func _belt_rows(v: Control) -> void:
	var h := _row(v)
	for i in 3:
		_tabs.append(_button(h, ["1st belt", "2nd belt", "3rd belt"][i], func() -> void: _at = i))
	_belt_lbl = _label(v, "", 13, NLStyle.CHALK_SOFT)
	h = _row(v)
	_speed_lbl = _label(h, "", 13)
	_speed = _slider(h, LineSim.SPEED_MIN, LineSim.SPEED_MAX, 5.0, "speed")
	h = _row(v)
	_rail_lbl = _label(h, "", 13)
	_rail = _slider(h, LineSim.RAIL_MIN, LineSim.RAIL_MAX, 1.0, "rail")
	h = _row(v)
	for n in range(1, LineSim.WIDE + 1):
		_wide.append(_button(h, "%d wide" % n, _set_across.bind(n)))
	h = _row(v)
	_button(h, "Lay this belt again", _again)
	_way_btn = _button(h, "Ways down", _show_ways.bind(true))

func _slider(to: Control, from: float, upto: float, step: float, key: String) -> HSlider:
	var s := HSlider.new()
	s.min_value = from
	s.max_value = upto
	s.step = step
	s.custom_minimum_size = Vector2(170, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(x: float) -> void:
		_sim().belt(_at)[key] = x
		_settled())
	to.add_child(s)
	return s

## Something changed, so what went wrong before doesn't count any more.
func _settled() -> void:
	_sim().live["falls"] = 0
	_sim().live["jams"] = 0
	_sim().live["ran"] = 0.0
	line.own_art().relay()
	_refresh()

func _set_across(n: int) -> void:
	_sim().belt(_at)["across"] = n
	_settled()

func _pay(change: Callable, undo: Callable) -> void:
	change.call()
	if OwnLineBuilder.settle(line.own, get_node("/root/EconomyManager")):
		_settled()
	else:
		undo.call()
		_msg.text = "You can't afford that yet."

## Every way of getting them down from the pallet, with what it's good and bad at.
func _ways_down(panel: Control) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	v.visible = false
	panel.add_child(v)
	_ways = v
	_label(v, "Ways down from the pallet", 20, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_label(v, "The pallet's top layer is higher than the filler. Try any of them: you get the old one's price back.", 12, NLStyle.CHALK_SOFT)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	scroll.add_child(list)
	for key: String in LineSim.DROPS:
		_way_rows[key] = _button(list, "", _set_drop.bind(key))
		_label(list, LineSim.DROPS[key]["about"], 12)
	_ways_msg = _label(v, "", 13, NLStyle.GOLD)
	_button(v, "Back", _show_ways.bind(false))

func _show_ways(on: bool) -> void:
	_ways.visible = on
	_main.visible = not on
	get_node("/root/MenuStack").focus_first_control(_ways if on else _main)

func _set_drop(key: String) -> void:
	var was := _sim().drop_key()
	if key == was:
		return
	_pay(_sim().set_drop.bind(key), _sim().set_drop.bind(was))
	_ways_msg.text = _msg.text if _msg.text != "" else "%s fitted." % LineSim.DROPS[key]["name"]

func _upgrade(m: String) -> void:
	var n := _sim().level(m)
	_pay(_sim().set_level.bind(m, n + 1), _sim().set_level.bind(m, n))

func _start_stop() -> void:
	if line._run.is_running:
		line._run.stop("Player stopped.")
	else:
		line._try_start()

func _change() -> void:
	_edit(-1)

func _again() -> void:
	_edit(_at)

func _edit(belt: int) -> void:
	if line._run.is_running:
		_msg.text = "Stop the line first."
		return
	_close()
	OwnLineBuilder.start(line, belt)

func _take_apart() -> void:
	if line._run.is_running:
		_msg.text = "Stop the line first."
	elif _sim().has_beer():
		_msg.text = "There's still beer on the line. Let it run itself empty first."
	else:
		_close()
		line.take_apart()

func _process(_d: float) -> void:
	if is_instance_valid(line) and line.is_own():
		_refresh()
		if get_viewport().get_camera_2d() != _cam:       # other systems make the player's current again
			_cam.make_current()

func _refresh() -> void:
	var s := _sim()
	var on: bool = line._run.is_running
	line.own_art().glow = _at
	_rate.text = "%.0f %s a minute lately" % [s.per_minute(s.live["rate"]), s.thing()] if on else "Stopped"
	var slow := s.slowest()
	for m: String in LineSim.MACHINES:
		var now: int = int(s.live.get("now_" + m, LineSim.WAITING))
		_lamps[m].color = OwnLineArt.LAMP[now] if on else Color(0.45, 0.47, 0.5)
		var top := s.per_minute(s.top_speed(m))
		_busy_lbls[m].text = "%s: up to %.0f a min\n%s" % [LineSim.NAMES[m], top,
			"%s, %d%% busy" % [STATES[now], roundi(s.share(m, LineSim.BUSY) * 100.0)] if on else str(LineSim.LEVELS[m][s.level(m)][0])]
		_busy_lbls[m].add_theme_color_override("font_color", NLStyle.GOLD if m == slow and not s.drop_is_slowest() else NLStyle.CHALK)
		var next := s.level(m) + 1
		var more: bool = next < LineSim.LEVELS[m].size()
		_ups[m].text = "%s\n$%d" % [LineSim.LEVELS[m][next][0], LineSim.LEVELS[m][next][1]] if more else "Best there is"
		_ups[m].disabled = not more
		_ups[m].add_theme_font_size_override("font_size", 11)
	_refresh_belt(s)
	_hint.text = s.hint() if on else "Start the line and watch where %s pile up. That's just before the bottleneck." % s.thing()
	_run_btn.text = "Stop the line" if on else "Start the line"

func _refresh_belt(s: LineSim) -> void:
	var b := s.belt(_at)
	for i in 3:
		_tabs[i].modulate.a = 1.0 if i == _at else 0.55
	for n in LineSim.WIDE:
		_wide[n].modulate.a = 1.0 if n + 1 == s.across(_at) else 0.55
	_belt_lbl.text = "%s: %d of %d %s" % [BELT_NAMES[_at], s.on_belt(_at).size() + s.on_table(_at), s.capacity(_at), s.thing()]
	if _at == 0:
		_belt_lbl.text += "\n%s, %s" % [s.drop()["name"], "up to %.0f a min" % s.per_minute(s.drop_pace()) if s.has_drop() else "%d° steep" % roundi(s.slope())]
	_belt_lbl.add_theme_color_override("font_color", NLStyle.GOLD if _at == 0 and s.drop_is_slowest() else NLStyle.CHALK_SOFT)
	for key: String in _way_rows:
		var mine := key == s.drop_key()
		_way_rows[key].text = "%s  %s" % [LineSim.DROPS[key]["name"], "(fitted)" if mine else ("$%d" % LineSim.DROPS[key]["price"] if LineSim.DROPS[key]["price"] > 0 else "free")]
		_way_rows[key].modulate.a = 1.0 if mine else 0.8
	_speed_lbl.text = "Speed %d" % int(b["speed"])
	_rail_lbl.text = "Railings %d°" % int(b["rail"])
	_speed.set_value_no_signal(float(b["speed"]))
	_rail.set_value_no_signal(float(b["rail"]))
	_rail.editable = s.across(_at) > 1
	_rail_lbl.modulate.a = 1.0 if _rail.editable else 0.45
	_way_btn.disabled = _at != 0

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _ways.visible:
			_show_ways(false)
		else:
			_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	set_process(false)
	_cam.queue_free()
	if is_instance_valid(_cam_was):
		_cam_was.make_current()
	line.own_art().glow = -1
	line.own_art().queue_redraw()
	line._store_tier_state()
	get_node("/root/MenuStack").pop()
	queue_free()
