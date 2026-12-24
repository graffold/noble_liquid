# brew_add_popup.gd — "how much?" picker for things that go into a brew: lactic acid and
# lactose in the boil kettle, fruit in the fermenter. Same shape as HoneyAddPopup, but the
# caller says what the choices are, how to word an amount, and takes the stock itself.
class_name BrewAddPopup
extends CanvasLayer

var title_text := ""
var blurb := ""
var choices: Array = []        # [{label, max (steps you can pick), start}]; ◀ ▶ shows if there's more than one
var amount_fn: Callable        # func(choice: int, steps: int) -> String   "15 lb"
var preview_fn: Callable       # func(choice: int, steps: int) -> String   what it does to the beer
var on_add: Callable           # func(choice: int, steps: int) -> void
var less_text := "−"
var more_text := "+"
var _choice := 0
var _steps := 0
var _choice_lbl: Label
var _amt_lbl: Label
var _preview: Label
var _minus: Button
var _plus: Button
var _add: Button

static func open(host: Node, title: String, blurb_text: String, choice_list: Array, amount: Callable, preview: Callable, add: Callable,
		less := "−", more := "+") -> BrewAddPopup:
	var p := BrewAddPopup.new()
	p.name = "BrewAddPopup"
	p.title_text = title
	p.blurb = blurb_text
	p.choices = choice_list
	p.amount_fn = amount
	p.preview_fn = preview
	p.on_add = add
	p.less_text = less
	p.more_text = more
	host.get_tree().current_scene.add_child(p)
	return p

func _ready() -> void:
	layer = 93
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 320)
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	_label(vbox, title_text, 18, Color(1, 1, 1))
	_label(vbox, blurb, 12, Color(0.8, 0.78, 0.7))
	if choices.size() > 1:
		var pick := _row(vbox)
		_button(pick, "◀", func(): _set_choice(_choice - 1))
		_choice_lbl = _label(pick, "", 14, Color(1, 1, 1))
		_choice_lbl.custom_minimum_size = Vector2(280, 0)
		_button(pick, "▶", func(): _set_choice(_choice + 1))
	var row := _row(vbox)
	_minus = _button(row, less_text, func(): _set_steps(_steps - 1))
	_amt_lbl = _label(row, "", 16, Color(1, 1, 1))
	_amt_lbl.custom_minimum_size = Vector2(160, 0)
	_plus = _button(row, more_text, func(): _set_steps(_steps + 1))
	_preview = _label(vbox, "", 13, Color(0.95, 0.78, 0.35))
	_preview.custom_minimum_size = Vector2(0, 76)
	_add = _button(vbox, "Add", _do_add)
	_button(vbox, "Cancel", close)
	_set_choice(0)

func _label(parent: Node, text: String, font_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_px)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l

func _button(parent: Node, text: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(44, 34)
	b.pressed.connect(pressed)
	parent.add_child(b)
	return b

func _row(parent: Node) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	return h

func _set_choice(i: int) -> void:
	_choice = wrapi(i, 0, choices.size())
	if _choice_lbl:
		_choice_lbl.text = str(choices[_choice].label)
	_set_steps(int(choices[_choice].start))

func _set_steps(n: int) -> void:
	var most := int(choices[_choice].max)
	_steps = clampi(n, 0, most)
	_amt_lbl.text = str(amount_fn.call(_choice, _steps))
	_preview.text = str(preview_fn.call(_choice, _steps))
	_minus.disabled = _steps <= 0
	_plus.disabled = _steps >= most
	_add.disabled = _steps <= 0

func _do_add() -> void:
	if _steps > 0:
		on_add.call(_choice, _steps)
	close()

func close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()
