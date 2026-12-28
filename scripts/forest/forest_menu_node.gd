# forest_menu_node.gd — base for walk-up forest spots with a small menu
# (trailheads, off-grid trail spots, springs). Subclasses set `prompt`,
# `zone_size`, and override _title() / _subtitle() / _fill(body) / _draw().
class_name ForestMenuNode
extends Area2D

var prompt: String = "Look"
var zone_size: Vector2 = Vector2(90, 80)
var _menu: CanvasLayer = null
var _body: VBoxContainer = null
var _msg: Label = null

func _ts():
	return get_node_or_null("/root/TrailState")

func _ready() -> void:
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = zone_size
	col.shape = sh
	add_child(col)
	body_entered.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, self, prompt))
	body_exited.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self))
	var ts = _ts()
	if ts:
		ts.changed.connect(queue_redraw)

func _title() -> String:
	return prompt

func _subtitle() -> String:
	return ""

## Subclasses add their rows to `body`.
func _fill(_body_box: VBoxContainer) -> void:
	pass

func interact_from_manager() -> void:
	open_menu()

func open_menu() -> void:
	if _menu != null and is_instance_valid(_menu):
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_menu = CanvasLayer.new()
	_menu.layer = 90
	_menu.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	_menu.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -260; panel.offset_right = 260; panel.offset_top = -230; panel.offset_bottom = 230
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH   # a tall page stays centred
	_menu.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl(_title(), 20, Color(0.9, 0.75, 0.45)))
	var sub := _subtitle()
	if sub != "":
		v.add_child(_lbl(sub, 11, Color(0.65, 0.62, 0.55)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	v.add_child(_body)
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.pressed.connect(_close)
	var cr := HBoxContainer.new()
	cr.alignment = BoxContainer.ALIGNMENT_CENTER
	cr.add_child(close)
	v.add_child(cr)
	get_tree().current_scene.add_child(_menu)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_refresh()

func _close() -> void:
	if _menu == null or not is_instance_valid(_menu):
		return
	_menu.queue_free()
	_menu = null
	process_mode = Node.PROCESS_MODE_INHERIT
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _unhandled_input(event: InputEvent) -> void:
	if _menu != null and is_instance_valid(_menu) and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _refresh() -> void:
	if _body == null or not is_instance_valid(_body):
		return
	for c in _body.get_children():
		c.queue_free()
	_fill(_body)
	var m2 = get_node_or_null("/root/MenuStack")
	if m2 and m2.has_method("focus_first_control"):
		m2.focus_first_control(_body)

func _do(err: String, ok_text: String) -> void:
	if _msg:
		_msg.text = err if err != "" else ok_text
	_refresh()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 32)
	b.disabled = disabled
	b.pressed.connect(cb)
	return b

