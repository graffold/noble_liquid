# echo_fork_menu.gd — the Echo Fork's dial (C, or hold RB): pick what to listen
# for and it rings straight away. Wild yeast is always there; a metal joins the
# dial once you've dug a piece of it.
class_name EchoForkMenu
extends CanvasLayer

var ctrl: Node = null   # cave_dig_controller (does the striking)

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ex = get_node("/root/CaveState").explore
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(pad)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pad.add_child(v)
	v.add_child(_label(String(ex.FORKS[ex.fork()]["name"]), 20, Color(0.9, 0.75, 0.45)))
	v.add_child(_label("Pick what to listen for. Striking the fork takes 5 minutes. To tune it to a metal, dig up a piece of that metal first.",
			13, Color(0.85, 0.82, 0.75)))
	var first := _choice(ex, ex.YEAST, "Wild yeast", true)
	v.add_child(first)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	for ore in ex.METALS:
		var b := _choice(ex, ore, String(ex.METALS[ore]), ex.knows_metal(ore))
		grid.add_child(b)
		if ore == ex.tuning:
			first = b
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(_close)
	v.add_child(close)
	first.grab_focus.call_deferred()

func _choice(ex, to: String, text: String, known: bool) -> Button:
	var b := Button.new()
	b.text = text if known else text + " (dig some first)"
	b.disabled = not known
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if to == ex.tuning:
		b.text += "  ✓"
	b.pressed.connect(func():
		ex.tune(to)
		_close()
		ctrl.strike_echo_fork())
	return b

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("echo_tune"):
		get_viewport().set_input_as_handled()
		_close()
