# medium_setup_screen.gd — one compact chalkboard screen for Medium setup.
# Name, starter brewer, starter logo, and a save slot, then Day 1.
extends Control

const NLS = preload("res://scripts/ui/nl_style.gd")
const NewGameSetupScript = preload("res://scripts/core/new_game_setup.gd")

signal cancelled

var _name_edit: LineEdit
var _slot_label: Label
var _open_btn: Button
var _back_btn: Button
var _brewer_index: int = 0
var _logo_index: int = 0
var _slot: int = 0
var _brewer_buttons: Array[Button] = []
var _logo_buttons: Array[Button] = []
var _return_focus: Control = null
var _confirm: Control = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # offsets too: we are already in the tree
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


func open() -> void:
	_return_focus = get_viewport().gui_get_focus_owner()
	_name_edit.text = NewGameSetupScript.default_brewery_name()
	_brewer_index = 0
	_logo_index = 0
	var open_slot := NewGameSetupScript.first_open_slot()
	_slot = open_slot if open_slot >= 0 else 0
	_refresh_slot_label()
	_refresh_selection()
	visible = true
	_name_edit.call_deferred("grab_focus")


func close() -> void:
	visible = false
	if _confirm:
		_confirm.visible = false
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	_return_focus = null
	cancelled.emit()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.08, 0.10, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 48
	panel.offset_top = 28
	panel.offset_right = -48
	panel.offset_bottom = -28
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	var title := Label.new()
	title.text = "Quick Essentials"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(title, NLS.header_font(), 36)
	root.add_child(title)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	root.add_child(name_row)
	var name_lbl := Label.new()
	name_lbl.text = "Brewery name"
	name_lbl.custom_minimum_size = Vector2(140, 0)
	NLS.chalk_label(name_lbl, NLS.hand_font(), 22)
	name_row.add_child(name_lbl)
	_name_edit = LineEdit.new()
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size = Vector2(0, 40)
	_name_edit.placeholder_text = NewGameSetupScript.default_brewery_name()
	name_row.add_child(_name_edit)
	var roll := Button.new()
	roll.text = "Roll"
	roll.custom_minimum_size = Vector2(90, 40)
	roll.pressed.connect(func(): _name_edit.text = NewGameSetupScript.random_brewery_name())
	name_row.add_child(roll)

	var brewer_lbl := Label.new()
	brewer_lbl.text = "Starter brewer"
	NLS.chalk_label(brewer_lbl, NLS.hand_font(), 22)
	root.add_child(brewer_lbl)
	var brewer_row := HBoxContainer.new()
	brewer_row.add_theme_constant_override("separation", 8)
	root.add_child(brewer_row)
	for i in NewGameSetupScript.STARTER_BREWER_PRESETS.size():
		var preset: Dictionary = NewGameSetupScript.STARTER_BREWER_PRESETS[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(108, 132)
		b.toggle_mode = true
		var box := VBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(box)
		var pic := TextureRect.new()
		pic.custom_minimum_size = Vector2(72, 88)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pic.texture = CharacterBuilder.preview_texture(NewGameSetupScript.look_from_preset(preset), "front")
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(pic)
		var cap := Label.new()
		cap.text = str(preset["label"])
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(cap)
		b.pressed.connect(_pick_brewer.bind(i))
		brewer_row.add_child(b)
		_brewer_buttons.append(b)
	var surprise := Button.new()
	surprise.text = "Surprise me"
	surprise.custom_minimum_size = Vector2(120, 44)
	surprise.pressed.connect(_surprise)
	brewer_row.add_child(surprise)

	var logo_lbl := Label.new()
	logo_lbl.text = "Starter logo"
	NLS.chalk_label(logo_lbl, NLS.hand_font(), 22)
	root.add_child(logo_lbl)
	var logo_row := HBoxContainer.new()
	logo_row.add_theme_constant_override("separation", 8)
	root.add_child(logo_row)
	for i in NewGameSetupScript.STARTER_LOGO_PRESETS.size():
		var preset: Dictionary = NewGameSetupScript.STARTER_LOGO_PRESETS[i]
		var b := Button.new()
		b.text = str(preset["label"])
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(120, 44)
		b.pressed.connect(_pick_logo.bind(i))
		logo_row.add_child(b)
		_logo_buttons.append(b)

	var slot_row := HBoxContainer.new()
	slot_row.add_theme_constant_override("separation", 8)
	root.add_child(slot_row)
	_slot_label = Label.new()
	_slot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	NLS.chalk_label(_slot_label, NLS.note_font(), 22, NLS.CHALK_SOFT)
	slot_row.add_child(_slot_label)
	var prev := Button.new()
	prev.text = "◀"
	prev.pressed.connect(func(): _nudge_slot(-1))
	slot_row.add_child(prev)
	var nxt := Button.new()
	nxt.text = "▶"
	nxt.pressed.connect(func(): _nudge_slot(1))
	slot_row.add_child(nxt)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	root.add_child(actions)
	_back_btn = Button.new()
	_back_btn.text = "Back"
	_back_btn.custom_minimum_size = Vector2(140, 48)
	_back_btn.pressed.connect(close)
	actions.add_child(_back_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	_open_btn = Button.new()
	_open_btn.text = "Open the brewery →"
	_open_btn.custom_minimum_size = Vector2(240, 48)
	_open_btn.pressed.connect(_on_open)
	actions.add_child(_open_btn)

	_confirm = _build_confirm()
	add_child(_confirm)


func _build_confirm() -> Control:
	var wrap := Control.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	wrap.add_child(panel)
	var vbox := VBoxContainer.new()
	panel.add_child(vbox)
	var lbl := Label.new()
	lbl.name = "ConfirmLabel"
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(lbl)
	var row := HBoxContainer.new()
	vbox.add_child(row)
	var yes := Button.new()
	yes.text = "Overwrite"
	yes.pressed.connect(_confirm_overwrite)
	row.add_child(yes)
	var no := Button.new()
	no.text = "Keep save"
	no.pressed.connect(func(): wrap.visible = false; _open_btn.grab_focus())
	row.add_child(no)
	return wrap


func _pick_brewer(index: int) -> void:
	_brewer_index = index
	_refresh_selection()


func _pick_logo(index: int) -> void:
	_logo_index = index
	_refresh_selection()


func _surprise() -> void:
	_brewer_index = randi() % NewGameSetupScript.STARTER_BREWER_PRESETS.size()
	_logo_index = randi() % NewGameSetupScript.STARTER_LOGO_PRESETS.size()
	_name_edit.text = NewGameSetupScript.random_brewery_name()
	_refresh_selection()


func _nudge_slot(delta: int) -> void:
	_slot = posmod(_slot + delta, SaveSystem.MAX_SLOTS)
	_refresh_slot_label()


func _refresh_slot_label() -> void:
	var info = SaveSystem.get_slot_info(_slot)
	if info == null:
		_slot_label.text = "Save slot %d  —  Empty" % (_slot + 1)
	else:
		_slot_label.text = "Save slot %d  —  %s (will ask before overwrite)" % [_slot + 1, str(info["brewery_name"])]


func _refresh_selection() -> void:
	for i in _brewer_buttons.size():
		_brewer_buttons[i].button_pressed = i == _brewer_index
	for i in _logo_buttons.size():
		_logo_buttons[i].button_pressed = i == _logo_index


func _on_open() -> void:
	if SaveSystem.slot_exists(_slot):
		var info = SaveSystem.get_slot_info(_slot)
		var lbl := _confirm.find_child("ConfirmLabel", true, false) as Label
		if lbl:
			lbl.text = "Slot %d has a save for %s.\nOverwrite and start a new game?" % [
				_slot + 1, str(info["brewery_name"]) if info else "???"]
		_confirm.visible = true
		return
	_launch()


func _confirm_overwrite() -> void:
	_confirm.visible = false
	SaveSystem.delete_save(_slot)
	_launch()


func _launch() -> void:
	var name := _name_edit.text.strip_edges()
	if name == "":
		name = NewGameSetupScript.default_brewery_name()
	NewGameSetupScript.apply_identity(
		name,
		NewGameSetupScript.logo_preset(_logo_index),
		NewGameSetupScript.brewer_preset(_brewer_index),
	)
	NewGameSetupScript.launch_new_game(get_tree(), _slot, NewGameSetupScript.TIER_MEDIUM)


func _input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel"):
		return
	if _confirm and _confirm.visible:
		_confirm.visible = false
	else:
		close()
	get_viewport().set_input_as_handled()
