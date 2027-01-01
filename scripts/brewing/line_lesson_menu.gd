# line_lesson_menu.gd — "What next?": small steps to a better line, and what each part is good and
# bad at (all in LineLesson). Opens over OwnLineMenu, and every choice has a button that goes back
# there to the place where it's set. Nothing is bought here.
#   LineLessonMenu.open(line, menu)
class_name LineLessonMenu
extends CanvasLayer

var line: PackagingLine
var showing := ""                  # a goal's id or one of PARTS
var _under: OwnLineMenu
var _buttons := {}                 # what it shows → [button, its name]
var _title: Label
var _why: Label
var _first: Label
var _go: Button
var _now: Label
var _cards: VBoxContainer
var _scroll: ScrollContainer
var _tips: Button
var _t := 0.0

static func open(pl: PackagingLine, under: OwnLineMenu) -> LineLessonMenu:
	var scene := pl.get_tree().current_scene
	if not pl.is_own() or scene == null or scene.get_node_or_null("LineLessonMenu") != null:
		return null
	var m := LineLessonMenu.new()
	m.name = "LineLessonMenu"
	m.line = pl
	m._under = under
	scene.add_child(m)
	return m

func _ready() -> void:
	layer = 93
	process_mode = Node.PROCESS_MODE_ALWAYS
	_under.visible = false
	get_node("/root/MenuStack").push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -590; panel.offset_right = 590
	panel.offset_top = -345; panel.offset_bottom = 345
	add_child(panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	panel.add_child(h)
	_build_list(h)
	_build_page(h)
	var next := LineLesson.next_goal(line.own)
	show_page(next if next != "" else "quicker")
	(_buttons[showing][0] as Button).grab_focus.call_deferred()

func _build_list(h: Control) -> void:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 300
	v.add_theme_constant_override("separation", 4)
	h.add_child(v)
	_label(v, "A better line, step by step", 18, NLStyle.GOLD)
	for g: Dictionary in LineLesson.GOALS:
		_page_button(v, g["id"], g["name"])
	_label(v, "Good and bad sides", 18, NLStyle.GOLD)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	v.add_child(grid)
	for p: String in LineLesson.PARTS:
		_page_button(grid, p, LineLesson.PARTS[p]["name"])
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	_tips = _button(v, "", func() -> void: LineLesson.set_tips(get_tree(), not LineLesson.tips_on(get_tree())))
	_tips.tooltip_text = "The steps shown on the brewery floor and while you lay a line"
	_button(v, "Close", _close)

func _build_page(h: Control) -> void:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	h.add_child(v)
	_title = _label(v, "", 22, NLStyle.GOLD)
	_why = _label(v, "", 15)
	_now = _label(v, "", 14, NLStyle.PEACH)
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 12)
	v.add_child(r)
	_first = _label(r, "", 15, NLStyle.MINT)
	_go = _button(r, "Show me where", func() -> void: _leave_to(LineLesson.goal(showing)["go"]))
	_go.size_flags_horizontal = Control.SIZE_SHRINK_END
	_go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_go.custom_minimum_size.x = 150
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	v.add_child(_scroll)
	_cards = VBoxContainer.new()
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("separation", 10)
	_scroll.add_child(_cards)

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 32)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(func() -> void:
		action.call()
		if not is_queued_for_deletion():
			_refresh())
	to.add_child(b)
	return b

func _page_button(to: Control, page: String, text: String) -> void:
	_buttons[page] = [_button(to, text, show_page.bind(page)), text]

## A goal, or everything there is to know about one kind of part.
func show_page(page: String) -> void:
	showing = page
	for c in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()
	_scroll.scroll_vertical = 0
	var g := LineLesson.goal(page)
	_now.visible = not g.is_empty()
	_first.get_parent().visible = not g.is_empty()
	if g.is_empty():
		var t: Dictionary = LineLesson.PARTS[page]
		_title.text = t["name"]
		_why.text = t["about"]
		for i in t["list"].size():
			_card(page, i)
	else:
		_title.text = g["name"]
		_why.text = g["why"]
		_first.text = "Try this first: " + g["first"]
		_label(_cards, "Ways to do it, with their good and bad sides:", 14, NLStyle.CHALK_SOFT)
		for w: Array in g["ways"]:
			_card(w[0], w[1])
	_refresh()

func _card(topic: String, i: int) -> void:
	var p := LineLesson.part(topic, i)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	_cards.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	h.add_child(v)
	var mine := LineLesson.fitted(line.own_art().sim, topic, i)
	_label(v, "%s   %s" % [p["name"], "(you have this)" if mine else p["price"]], 16, NLStyle.GOLD if mine else NLStyle.CHALK)
	_label(v, "+  " + p["good"], 13, NLStyle.MINT)
	_label(v, "–  " + p["bad"], 13, NLStyle.PEACH)
	var b := _button(h, "Show me", _leave_to.bind(p["go"]))
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.custom_minimum_size.x = 100

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0 and is_instance_valid(line) and line.is_own():
		_t = 0.25
		_refresh()

func _refresh() -> void:
	for page: String in _buttons:
		var b: Button = _buttons[page][0]
		b.modulate.a = 1.0 if page == showing else 0.7
		if not LineLesson.goal(page).is_empty():
			b.text = "%s  %s" % ["✓" if LineLesson.is_done(line.own, page) else "○", _buttons[page][1]]
	_tips.text = "Tips for a first line: %s" % ("on" if LineLesson.tips_on(get_tree()) else "off")
	if not LineLesson.goal(showing).is_empty():
		_now.text = ("Done. " if LineLesson.is_done(line.own, showing) else "") + "Right now: " + LineLesson.now(line.own_art().sim, showing)

func _leave_to(where: String) -> void:
	_close()
	_under.go_to(where)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	set_process(false)
	get_node("/root/MenuStack").pop()
	_under.visible = true
	(_under._tabs[_under.picked] as Button).grab_focus()
	queue_free()
