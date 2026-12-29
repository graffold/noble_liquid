# still_shop.gd — every still side by side (StillTypes): what it's good and bad at, a spider chart against
# the one on the fire, and the buttons to buy it or set it up. Opened from the still's menu.
class_name StillShop
extends CanvasLayer

const INK := Color(0.85, 0.82, 0.75)
const DIM := Color(0.7, 0.68, 0.6)
const GOLD := Color(0.9, 0.75, 0.45)
const GOOD := Color(0.6, 0.9, 0.6)
const BAD := Color(1.0, 0.65, 0.5)
const NOW := Color(0.6, 0.9, 1.0)

var on_close: Callable = Callable()
var _list: VBoxContainer
var _detail: VBoxContainer
var _thump: VBoxContainer
var _msg: Label
var _pick: String = ""

var state: Node = null                    # whose stills (DistilleryState), or the hidden one's

func _ms():
	return state if state else get_node_or_null("/root/MoonshineState")

func _ready() -> void:
	layer = 91
	process_mode = Node.PROCESS_MODE_ALWAYS
	var stack = get_node_or_null("/root/MenuStack")
	if stack:
		stack.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -560; panel.offset_right = 560; panel.offset_top = -330; panel.offset_bottom = 330
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl("Stills", 20, GOLD))
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(290, 0)
	h.add_child(left)
	_list = VBoxContainer.new()
	left.add_child(_list)
	_thump = VBoxContainer.new()
	left.add_child(_thump)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 6)
	h.add_child(_detail)
	_msg = _lbl("", 12, BAD)
	v.add_child(_msg)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(_close)
	v.add_child(close)
	if _pick == "":
		_pick = _ms().still_id
	_refresh()

func _refresh() -> void:
	var ms = _ms()
	for box in [_list, _thump]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	var group := ButtonGroup.new()
	for id in ms.still_choices():
		var s := StillTypes.get_still(id)
		var b := Button.new()
		var tag := "on the fire" if id == ms.still_id else ("yours" if id in ms.stills_owned else "$%d" % int(s.price))
		b.text = "%s\n%s" % [s.name, tag]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = id == _pick
		b.add_theme_font_size_override("font_size", 13)
		b.custom_minimum_size = Vector2(290, 46)
		b.pressed.connect(func():
			_pick = id
			_msg.text = ""
			_show())
		_list.add_child(b)
		if id == _pick:
			b.grab_focus.call_deferred()
	_thump.add_child(HSeparator.new())
	_thump.add_child(_lbl("Thumper: a second barrel in the line. %d%% more spirit and easier cuts, but %d%% less flavor and %d minutes longer." % [
			roundi((StillTypes.THUMPER_YIELD - 1.0) * 100.0), roundi((1.0 - StillTypes.THUMPER_FLAVOR) * 100.0), int(StillTypes.THUMPER_MINUTES)], 12, INK))
	var t := Button.new()
	t.text = ("Take the thumper out" if ms.thumper_on else "Put the thumper in") if ms.thumper_owned else "Buy a thumper  ($%d)" % int(StillTypes.THUMPER_PRICE)
	t.custom_minimum_size = Vector2(0, 34)
	t.disabled = not bool(ms.still().takes_thumper)
	t.pressed.connect(func(): _done(ms.toggle_thumper(), "The thumper's in the line." if ms.thumper_on else "The thumper's out."))
	_thump.add_child(t)
	if t.disabled:
		_thump.add_child(_lbl("The column does its job already.", 11, DIM))
	_show()

func _show() -> void:
	for c in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	var ms = _ms()
	var s := StillTypes.get_still(_pick)
	_detail.add_child(_lbl(str(s.name), 17, GOLD))
	_detail.add_child(_lbl(str(s.about), 13, INK))
	_detail.add_child(_lbl("Best for: %s" % s.best, 13, NOW))
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.add_child(mid)
	var pic := TextureRect.new()
	pic.texture = load("res://assets/forest/stills/%s.png" % StillTypes.picture(_pick, ms.has_thumper() and bool(s.takes_thumper), true))
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.custom_minimum_size = Vector2(330, 250)
	pic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(pic)
	var chart := NoteSpiderChart.new()
	chart.custom_minimum_size = Vector2(390, 250)
	chart.label_size = 12
	chart.label_pad = 40.0
	var mine := StillTypes.spokes(s)
	chart.score_values = mine
	var layers: Array = [{"values": mine, "color": GOLD, "fill": true, "width": 2.0}]
	if _pick != ms.still_id:
		layers.append({"values": StillTypes.spokes(ms.still()), "color": NOW, "dashed": true})
	chart.set_chart(StillTypes.SPOKES.filter(func(k): return k != "low_smoke" or not ms.is_legal()), layers, 1.0)
	mid.add_child(chart)
	_detail.add_child(_lbl("Gold is this still%s. Further out is better." % (", the dashed line is the one on the fire" if _pick != ms.still_id else ""), 11, DIM))
	var two := HBoxContainer.new()
	two.add_theme_constant_override("separation", 14)
	_detail.add_child(two)
	two.add_child(_points("Good", StillTypes.pros(s, ms.is_legal()), GOOD))
	two.add_child(_points("Not so good", StillTypes.cons(s, ms.is_legal()), BAD))
	var why: String = ms.still_block_reason(_pick)
	var b := Button.new()
	b.text = "Set it on the fire  (1 h)" if _pick in ms.stills_owned else "Buy it and set it on the fire  ($%d · 1 h)" % int(s.price)
	b.custom_minimum_size = Vector2(0, 34)
	b.disabled = why != ""
	b.pressed.connect(func(): _done(ms.set_still(_pick), "The %s is on the fire." % str(s.name)))
	_detail.add_child(b)
	_detail.add_child(_lbl(why, 11, DIM))

func _points(head: String, lines: Array, col: Color) -> Label:
	var l := _lbl("%s\n%s" % [head, "\n".join(lines.map(func(x): return "• " + x))], 12, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_FILL
	return l

func _done(err: String, ok: String) -> void:
	_msg.text = err if err != "" else ok
	_msg.add_theme_color_override("font_color", BAD if err != "" else GOOD)
	_refresh()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	var stack = get_node_or_null("/root/MenuStack")
	if stack:
		stack.pop()
	queue_free()
	if on_close.is_valid():
		on_close.call()
