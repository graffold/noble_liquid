# tap_line_menu.gd — the "Tap Lines" cleaning menu, opened at a tap while the
# taproom is CLOSED ([C] on keyboard, Y on a pad).
#
# Shows every line's dirt meter (days since cleaned, old flavour carrying over,
# cleaning status) and lets you hook the 4-port cleaning keg to:
#   • just this line, or
#   • this line + the 3 next to it (4 lines, one cleaning keg).
# When the soak finishes, the same menu offers the water rinse.
# State + rules live in TapLineState (scripts/taproom/tap_line_state.gd).
class_name TapLineMenu
extends CanvasLayer

const KIND_TEXT := {"plain": "old beer", "flavored": "flavored beer", "sour": "SOUR"}

## The TapLineState autoload (looked up at runtime so static helpers can use it).
static func _tls():
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("/root/TapLineState")

var _tap: Node = null
var _rows: VBoxContainer = null
var _actions: VBoxContainer = null
var _msg: Label = null

static func open(tap: Node) -> void:
	if tap == null or not tap.is_inside_tree():
		return
	var scene := tap.get_tree().current_scene
	if scene == null or scene.get_node_or_null("TapLineMenu") != null:
		return
	var m := TapLineMenu.new()
	m.name = "TapLineMenu"
	m._tap = tap
	scene.add_child(m)

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_build()
	_refresh()

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.8)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			_close())
	add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5
	panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -340; panel.offset_top = -260
	panel.offset_right = 340; panel.offset_bottom = 260
	add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var title := Label.new()
	title.text = "Tap Lines"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	v.add_child(title)

	var sub := Label.new()
	sub.text = "Clean every line at least every %d days. Switching to a different kind of beer without cleaning leaves the old flavor in the line." % TapLines.CLEAN_INTERVAL_DAYS
	sub.add_theme_font_size_override("font_size", 12)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", Color(0.65, 0.62, 0.55))
	v.add_child(sub)
	v.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 200)
	v.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 6)
	scroll.add_child(_rows)

	v.add_child(HSeparator.new())
	_actions = VBoxContainer.new()
	_actions.add_theme_constant_override("separation", 6)
	v.add_child(_actions)

	_msg = Label.new()
	_msg.add_theme_font_size_override("font_size", 12)
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_color_override("font_color", Color(1.0, 0.7, 0.45))
	v.add_child(_msg)

	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.pressed.connect(_close)
	var cr := HBoxContainer.new()
	cr.alignment = BoxContainer.ALIGNMENT_CENTER
	cr.add_child(close)
	v.add_child(cr)

## All back-bar taps beside this one, in tap-number order.
static func taps_in_row(tap: Node) -> Array:
	var out: Array = []
	if tap == null or tap.get_parent() == null:
		return out
	for t in tap.get_parent().get_children():
		if t.is_in_group("tap_handles"):
			out.append(t)
	out.sort_custom(func(a, b): return _num(a) < _num(b))
	return out

static func _num(t: Node) -> int:
	return int(t.call("_bb_tap_number")) if t.has_method("_bb_tap_number") else 0

## This tap + the next 3 (shifted back near the end of the row) — the 4 lines
## one cleaning keg's 4 ports reach.
static func four_from(tap: Node) -> Array:
	var row := taps_in_row(tap)
	var i := row.find(tap)
	if i < 0:
		return [tap]
	var start := clampi(i, 0, maxi(row.size() - TapLines.PORTS_PER_KEG, 0))
	return row.slice(start, mini(start + TapLines.PORTS_PER_KEG, row.size()))

static func _names(taps: Array) -> Array:
	var out: Array = []
	for t in taps:
		out.append(String(t.name))
	return out

static func line_status_text(tap_name: String) -> String:
	var st: String = _tls().stage(tap_name)
	if st == "soaking":
		return "Soaking in cleaner — %d min left" % _tls().soak_minutes_left(tap_name)
	if st == "rinse":
		return "Soak done — rinse with water"
	var d: int = _tls().days_since_clean(tap_name)
	var s := "Cleaned today" if d == 0 else ("Cleaned %d day%s ago" % [d, "" if d == 1 else "s"])
	if _tls().is_overdue(tap_name):
		s += "  ·  OVERDUE"
	var k: String = _tls().carry_kind(tap_name)
	if k != "":
		s += "  ·  still tastes of %s" % KIND_TEXT.get(k, k)
	if _tls().cleaner_pints_left(tap_name) > 0:
		s += "  ·  never rinsed!"
	return s

func _refresh() -> void:
	for c in _rows.get_children():
		c.queue_free()
	for c in _actions.get_children():
		c.queue_free()
	if _show_rules:
		_refresh_rules()
		return
	for t in taps_in_row(_tap):
		_rows.add_child(_row(t))
	var me := String(_tap.name)
	var num := _num(_tap)
	var st: String = _tls().stage(me)
	if st == "soaking":
		_add_btn("Soaking — %d min left" % _tls().soak_minutes_left(me), Callable(), true)
	elif st == "rinse":
		_add_btn("Rinse with water (finish cleaning)", func(): _do(_tls().rinse(me)))
	else:
		var why1: String = _tls().can_clean([me])
		_add_btn("Clean Tap %d  (1 line · 1 fill of cleaner)" % num,
				func(): _do(_tls().start_cleaning([me])), why1 != "")
		var four := four_from(_tap)
		var why4 := ""
		if four.size() > 1:
			why4 = _tls().can_clean(_names(four))
			_add_btn("Clean Taps %d–%d  (%d lines at once · 1 fill of cleaner)" % [_num(four[0]), _num(four[four.size() - 1]),
					four.size()], func(): _do(_tls().start_cleaning(_names(four))), why4 != "")
		# say why a button is greyed out (unless an action just reported something)
		if _msg.text == "":
			_msg.text = why1 if why1 != "" else why4
	var fills: int = _tls().cleaner_fills()
	var info := Label.new()
	info.text = "Cleaning kegs free: %d of %d  ·  %d ports each  ·  soak %d min  ·  line cleaner: %s" % [
			_tls().free_cleaning_kegs(), _tls().cleaning_kegs, TapLines.PORTS_PER_KEG, int(TapLines.SOAK_MINUTES),
			("%d fill%s" % [fills, "" if fills == 1 else "s"]) if fills >= 0 else "—"]
	info.add_theme_font_size_override("font_size", 11)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
	_actions.add_child(info)
	# Overnight staff: who's on it, and what they did last night.
	var crew: PackedStringArray = []
	for e in _tls().line_cleaning_staff():
		crew.append(str(e.employee_name))
	var staff_lbl := Label.new()
	if crew.is_empty():
		staff_lbl.text = "No bartender on shift can clean lines. Hire one who can (they cost more) and put them on front of house."
	else:
		staff_lbl.text = "Cleaning overnight: %s — %s" % [", ".join(crew), rules_summary()]
	var rep: String = _tls().night_report()
	if rep != "":
		staff_lbl.text += "\nLast night: " + rep
	staff_lbl.add_theme_font_size_override("font_size", 11)
	staff_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	staff_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	staff_lbl.add_theme_color_override("font_color", Color(0.6, 0.8, 0.65))
	_actions.add_child(staff_lbl)
	_add_btn("Staff cleaning rules…", func():
		_show_rules = true
		_msg.text = ""
		_refresh())
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_actions)

# ── Staff cleaning rules page ────────────────────────────────────────────────

var _show_rules: bool = false
const DAY_SHORT := ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
const MODE_TEXT := {"always": "Always clean", "priority": "Priority", "never": "No cleaning"}
const CARRY_ROWS := [["sour", "After a sour"], ["flavored", "After a fruited / flavored beer"],
		["family", "After a different style family"]]

## One-line description of the rules, e.g. "every night, 2 lines each, due within 2 days".
static func rules_summary() -> String:
	var t = _tls()
	var days: Array = t.rule("days")
	var on: PackedStringArray = []
	for i in days.size():
		if bool(days[i]):
			on.append(DAY_SHORT[i])
	var when := "every night" if on.size() == 7 else ("no nights" if on.is_empty() else "after " + ", ".join(on))
	return "%s, %d line%s each, due within %d day%s." % [when, int(t.rule("lines_each")),
			"" if int(t.rule("lines_each")) == 1 else "s", int(t.rule("due_within")),
			"" if int(t.rule("due_within")) == 1 else "s"]

func _rule_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.custom_minimum_size = Vector2(230, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _num_option(from: int, to: int, current: int, fmt: String, on_pick: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for n in range(from, to + 1):
		ob.add_item(fmt % n, n)
	ob.select(clampi(current - from, 0, to - from))
	ob.item_selected.connect(func(i: int): on_pick.call(ob.get_item_id(i)))
	return ob

## On = green and bright, off = dim, so the chosen nights read at a glance.
func _style_day(b: Button, on: bool) -> void:
	b.self_modulate = Color(0.55, 1.0, 0.6) if on else Color(0.55, 0.55, 0.55)
	b.add_theme_color_override("font_color", Color(0.75, 1.0, 0.75) if on else Color(0.55, 0.55, 0.55))
	b.add_theme_color_override("font_pressed_color", Color(0.75, 1.0, 0.75))
	b.add_theme_color_override("font_hover_pressed_color", Color(0.85, 1.0, 0.85))

func _refresh_rules() -> void:
	var t = _tls()
	var intro := Label.new()
	intro.text = "Bartenders who can clean lines follow these rules overnight, while the taproom is closed. Each cleaning keg fill covers up to 4 lines."
	intro.add_theme_font_size_override("font_size", 11)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_color_override("font_color", Color(0.65, 0.62, 0.55))
	_rows.add_child(intro)

	# Which nights
	var days_row := HBoxContainer.new()
	days_row.add_child(_rule_label("Clean after these shifts"))
	var days: Array = t.rule("days")
	for i in 7:
		var b := Button.new()
		b.text = DAY_SHORT[i]
		b.toggle_mode = true
		b.button_pressed = bool(days[i])
		b.custom_minimum_size = Vector2(40, 28)
		var wd: int = i
		_style_day(b, bool(days[i]))
		b.toggled.connect(func(on: bool):
			_tls().set_clean_day(wd, on)
			_style_day(b, on))
		days_row.add_child(b)
	_rows.add_child(days_row)

	# Lines per bartender
	var lines_row := HBoxContainer.new()
	lines_row.add_child(_rule_label("Lines each bartender cleans a night"))
	lines_row.add_child(_num_option(1, 4, int(t.rule("lines_each")), "%d",
			func(n: int): _tls().set_rule("lines_each", n)))
	_rows.add_child(lines_row)

	# Due window
	var due_row := HBoxContainer.new()
	due_row.add_child(_rule_label("Clean a line when it's due within"))
	due_row.add_child(_num_option(0, 7, int(t.rule("due_within")), "%d days",
			func(n: int): _tls().set_rule("due_within", n)))
	_rows.add_child(due_row)

	_rows.add_child(HSeparator.new())
	# After a sour / flavored / different family
	for cr in CARRY_ROWS:
		var key: String = cr[0]
		var r: Dictionary = t.rule(key)
		var row := HBoxContainer.new()
		row.add_child(_rule_label(cr[1]))
		var mode_ob := OptionButton.new()
		for m in TapLines.RULE_MODES:
			mode_ob.add_item(MODE_TEXT[m])
		mode_ob.select(maxi(TapLines.RULE_MODES.find(str(r.get("mode", "priority"))), 0))
		row.add_child(mode_ob)
		var over_ob := _num_option(1, 14, int(r.get("over", 3)), "over taps %d+ days from due",
				func(n: int): _tls().set_carry_rule(key, "", n))
		over_ob.disabled = str(r.get("mode", "")) != "priority"
		row.add_child(over_ob)
		mode_ob.item_selected.connect(func(i: int):
			var m: String = TapLines.RULE_MODES[i]
			_tls().set_carry_rule(key, m)
			over_ob.disabled = m != "priority")
		_rows.add_child(row)

	var help := Label.new()
	help.text = "Always clean: cleaned that night, even past the line limit.  Priority: cleaned before any tap that many days or more from being due.  No cleaning: that flavor alone never gets a line cleaned."
	help.add_theme_font_size_override("font_size", 11)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
	_rows.add_child(help)

	_add_btn("‹ Back to the lines", func():
		_show_rules = false
		_refresh())
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_rows)

func _row(t: Node) -> Control:
	var tap_name := String(t.name)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var lbl := Label.new()
	var beer := ""
	var slot = t.get("tap_slot")
	if slot != null and slot.get("connected_keg") != null and slot.has_method("get_beer_name"):
		beer = slot.get_beer_name()
	lbl.text = "Tap %d%s" % [_num(t), ("  " + beer) if beer != "" else "  (empty)"]
	lbl.custom_minimum_size = Vector2(170, 0)
	lbl.clip_text = true
	lbl.add_theme_font_size_override("font_size", 13)
	if t == _tap:
		lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	h.add_child(lbl)
	var meter := TapLineMeter.new()
	meter.tap_name = tap_name
	meter.custom_minimum_size = Vector2(90, 14)
	meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(meter)
	var st := Label.new()
	st.text = line_status_text(tap_name)
	st.add_theme_font_size_override("font_size", 11)
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st.add_theme_color_override("font_color", Color(0.78, 0.76, 0.7))
	h.add_child(st)
	return h

func _add_btn(text: String, cb: Callable, disabled: bool = false) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 34)
	b.disabled = disabled
	if cb.is_valid():
		b.pressed.connect(cb)
	_actions.add_child(b)

func _do(err: String) -> void:
	_msg.text = err
	if _tap and _tap.has_method("queue_redraw"):
		for t in taps_in_row(_tap):
			t.queue_redraw()
	_refresh()

func _unhandled_input(event: InputEvent) -> void:
	if _show_rules and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_show_rules = false
		_refresh()
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("clean_line"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()


## The little dirt meter (also drawn under each tap's cooler while closed).
class TapLineMeter extends Control:
	var tap_name: String = ""
	func _draw() -> void:
		TapLineMenu.draw_meter(self, Rect2(Vector2.ZERO, size), tap_name)

## Colour for a line's dirt (green → yellow → red).
static func dirt_color(d: float) -> Color:
	if d >= 1.0:
		return Color(0.90, 0.25, 0.20)
	if d >= 0.6:
		return Color(0.95, 0.75, 0.20)
	return Color(0.35, 0.80, 0.40)

## Draw a dirt meter into `ci` at `r`. Cleaning in progress shows blue.
static func draw_meter(ci: CanvasItem, r: Rect2, tap_name: String) -> void:
	ci.draw_rect(r, Color(0.08, 0.08, 0.09, 0.9))
	var inner := r.grow(-1.0)
	var st: String = _tls().stage(tap_name)
	if st == "soaking":
		var left: float = float(_tls().soak_minutes_left(tap_name)) / TapLines.SOAK_MINUTES
		ci.draw_rect(inner, Color(0.35, 0.65, 0.95, 0.30))   # cleaner in the line
		ci.draw_rect(Rect2(inner.position, Vector2(inner.size.x * (1.0 - left), inner.size.y)), Color(0.35, 0.65, 0.95))
	elif st == "rinse":
		ci.draw_rect(inner, Color(0.45, 0.85, 1.0))
	else:
		var d: float = _tls().dirt(tap_name)
		# a thin green sliver even when spotless, so a clean line still reads as a meter
		ci.draw_rect(Rect2(inner.position, Vector2(inner.size.x * clampf(maxf(d, 0.08), 0.0, 1.0), inner.size.y)), dirt_color(d))
		var k: String = _tls().carry_kind(tap_name)
		if k != "":   # old flavour stuck in the line: a stripe along the bottom
			var kc := Color(0.75, 0.35, 0.85) if k == "sour" else (Color(0.95, 0.55, 0.15) if k == "flavored" else Color(0.7, 0.6, 0.45))
			ci.draw_rect(Rect2(inner.position.x, inner.end.y - maxf(inner.size.y * 0.35, 1.0), inner.size.x, maxf(inner.size.y * 0.35, 1.0)), kc)
	ci.draw_rect(r, Color(0.85, 0.80, 0.70, 0.8), false, 1.0)
