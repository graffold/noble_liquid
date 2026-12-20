extends CanvasLayer
## Scrollable taproom comment log. Delivered-beer reactions land here so a
## multi-pint rush stays readable; click a row to cross it off.

const LogState := preload("res://scripts/taproom/comment_log_state.gd")

var state = LogState.new()
var _list: VBoxContainer
var _empty: Label
var _scroll: ScrollContainer

func _ready() -> void:
	layer = 51
	add_to_group("taproom_comment_log")
	_build()
	_rebuild()

func append_comment(who: String, text: String) -> int:
	var id: int = state.append_comment(who, text)
	_rebuild()
	return id

func cross_off(entry_id: int) -> bool:
	var ok: bool = state.cross_off(entry_id)
	if ok:
		_rebuild()
	return ok

func _build() -> void:
	var panel := PanelContainer.new()
	panel.offset_left = 12
	panel.offset_top = 360
	panel.custom_minimum_size = Vector2(250, 180)
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.custom_minimum_size = Vector2(240, 170)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "COMMENT LOG"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Click a line to cross it off."
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	vbox.add_child(hint)

	_scroll = ScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(236, 130)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	_scroll.add_child(_list)

	_empty = Label.new()
	_empty.text = "No comments yet."
	_empty.add_theme_font_size_override("font_size", 11)
	_empty.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_list.add_child(_empty)

func _rebuild() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		child.queue_free()
	if state.entries.is_empty():
		_empty = Label.new()
		_empty.text = "No comments yet."
		_empty.add_theme_font_size_override("font_size", 11)
		_empty.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		_list.add_child(_empty)
		return
	for e in state.entries:
		_list.add_child(_row(e))
	# Keep the newest reaction in view.
	await get_tree().process_frame
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)

func _row(e: Dictionary) -> Control:
	var crossed: bool = bool(e.get("crossed", false))
	var btn := Button.new()
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.custom_minimum_size = Vector2(228, 0)
	var who := str(e.get("who", "Guest"))
	var text := str(e.get("text", ""))
	var line := "%s — %s" % [who, text]
	if crossed:
		btn.text = "✓ " + line
		btn.modulate = Color(0.7, 0.7, 0.7, 0.7)
		btn.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55))
	else:
		btn.text = line
		btn.add_theme_color_override("font_color", Color(1.0, 0.93, 0.75))
	btn.add_theme_font_size_override("font_size", 11)
	var eid: int = int(e.get("id", 0))
	btn.pressed.connect(func():
		state.toggle_cross(eid)
		_rebuild())
	# Richer strikethrough via a child overlay label when crossed.
	if crossed:
		var strike := ColorRect.new()
		strike.color = Color(0.75, 0.75, 0.75, 0.85)
		strike.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strike.set_anchors_preset(Control.PRESET_CENTER)
		strike.offset_left = -100
		strike.offset_right = 100
		strike.offset_top = -1
		strike.offset_bottom = 1
		btn.add_child(strike)
	return btn
