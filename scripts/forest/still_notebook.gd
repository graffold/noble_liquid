# still_notebook.gd — the still's recipe notes (MoonshineState.recipe_notes), opened from the still.
# Every recipe that's been run or tested: where its hearts start and end, the best it's done, and a
# spider chart of what it tastes of beside what a perfect cut would.
class_name StillNotebook
extends CanvasLayer

const INK := Color(0.85, 0.82, 0.75)
const DIM := Color(0.7, 0.68, 0.6)
const GOLD := Color(0.9, 0.75, 0.45)
const PERFECT := Color(0.6, 0.9, 1.0)

var state: Node = null                    # whose notes (DistilleryState), or the hidden still's
var on_use: Callable = Callable()        # called with the note, to put its recipe in the pot
var on_close: Callable = Callable()
var _detail: VBoxContainer
var _group := ButtonGroup.new()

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
	panel.offset_left = -430; panel.offset_right = 430; panel.offset_top = -290; panel.offset_bottom = 290
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	v.add_child(_lbl("Recipe Notes", 20, GOLD))
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(330, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	h.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 6)
	h.add_child(_detail)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(_close)
	v.add_child(close)

	var ms = state if state else get_node_or_null("/root/MoonshineState")
	var notes: Array = ms.recipe_notes.values()
	notes.sort_custom(func(a, b): return int(a.day) > int(b.day))
	for n in notes:
		list.add_child(_recipe_button(n))
	if notes.is_empty():
		list.add_child(_lbl("Nothing written down yet.", 13, DIM))
		_detail.add_child(_lbl("Run a recipe, or a small test of it, and it goes in here.", 13, DIM))
		close.grab_focus.call_deferred()
	else:
		(list.get_child(0) as Button).button_pressed = true
		_show(notes[0])
		list.get_child(0).grab_focus.call_deferred()

func _recipe_button(n: Dictionary) -> Button:
	var b := Button.new()
	b.text = "%s, best %d★\n%s" % [Moonshine.style_name(str(n.style)), int(n.star), Moonshine.recipe_line(n.bill)]
	b.toggle_mode = true
	b.button_group = _group
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 13)
	b.custom_minimum_size = Vector2(310, 48)
	b.pressed.connect(_show.bind(n))
	return b

func _show(n: Dictionary) -> void:
	for c in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	var hs := float(n.hearts_start)
	_detail.add_child(_lbl(Moonshine.style_name(str(n.style)), 17, GOLD))
	_detail.add_child(_lbl("%s · %.0f gal of water" % [Moonshine.recipe_line(n.bill), float(n.water_gal)], 13, INK))
	_detail.add_child(_lbl("Hearts start about %d%% into the run and end about %d%% with a good mash. Noted from %d %s." % [
			roundi(hs * 100.0), roundi((hs + Moonshine.hearts_width(Moonshine.TEST_MASH)) * 100.0), int(n.runs), "run" if int(n.runs) == 1 else "runs"], 13, INK))
	var best := SpiritFlavor.of(str(n.style), int(n.star))
	var perfect := SpiritFlavor.of(str(n.style), 5)
	var axes: Array = SourBlendTank.blend_axes([best, perfect], 8)
	var chart := NoteSpiderChart.new()
	chart.custom_minimum_size = Vector2(400, 270)
	chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chart.label_size = 12
	chart.label_pad = 50.0
	chart.score_values = best
	chart.set_chart(axes, [{"values": best, "color": GOLD, "fill": true, "width": 2.0},
			{"values": perfect, "color": PERFECT, "dashed": true}], NoteSpiderChart.fit_scale([best, perfect]))
	_detail.add_child(chart)
	_detail.add_child(_lbl("As clean as it gets. Nothing left to fix in the cut." if int(n.star) >= 5
			else "Gold is your best so far. The dashed line is a 5★ cut: no roughness.", 12, DIM))
	if on_use.is_valid():
		var use := Button.new()
		use.text = "Put this recipe in the pot"
		use.custom_minimum_size = Vector2(0, 34)
		use.pressed.connect(func():
			on_use.call(n)
			_close())
		_detail.add_child(use)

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
