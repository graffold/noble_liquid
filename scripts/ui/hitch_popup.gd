# hitch_popup.gd — one-time offer to turn Smooth motion on after sustained hitching.
# MenuStack + Not now keep pad play working. GraphicsSettings remembers the choice.
extends CanvasLayer

const NLS = preload("res://scripts/ui/nl_style.gd")

var _pushed := false
var _close_btn: Button
var _enable_btn: Button


func _ready() -> void:
	layer = 130
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	MenuStack.push()
	_pushed = true
	_enable_btn.call_deferred("grab_focus")


func _exit_tree() -> void:
	if _pushed:
		MenuStack.pop()
		_pushed = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		_dismiss()
		get_viewport().set_input_as_handled()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.04, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(520, 0)
	add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "The picture looks jumpy"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(title, NLS.header_font(), 28)
	box.add_child(title)

	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(body, NLS.note_font(), 18, NLS.CHALK_SOFT)
	var gs = get_node_or_null("/root/GraphicsSettings")
	if gs != null and bool(gs.smooth_motion):
		body.text = "Noble Liquid is hitching. Smooth motion is already on. You can leave it on, or turn it off in Settings if you want sharper pixel edges."
		_enable_btn = _button("Keep Smooth motion on", box)
	else:
		body.text = "Walking and driving can hitch when the camera snaps to whole pixels. Turn on Smooth motion to ease that."
		_enable_btn = _button("Turn on Smooth motion", box)
	box.add_child(body)
	box.move_child(body, 1)

	_enable_btn.pressed.connect(_enable)
	_close_btn = _button("Not now", box)
	_close_btn.pressed.connect(_dismiss)


func _button(text: String, parent: Control) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 42)
	b.add_theme_font_size_override("font_size", 18)
	parent.add_child(b)
	return b


func _enable() -> void:
	var gs = get_node_or_null("/root/GraphicsSettings")
	if gs != null and gs.has_method("accept_smooth_from_popup"):
		gs.accept_smooth_from_popup()
	else:
		queue_free()


func _dismiss() -> void:
	var gs = get_node_or_null("/root/GraphicsSettings")
	if gs != null and gs.has_method("dismiss_popup"):
		gs.dismiss_popup()
	else:
		queue_free()
