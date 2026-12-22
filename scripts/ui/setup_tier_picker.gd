# setup_tier_picker.gd — chalkboard Fast / Medium / Detailed chooser on New Game.
extends Control

const NLS = preload("res://scripts/ui/nl_style.gd")
const NewGameSetupScript = preload("res://scripts/core/new_game_setup.gd")

signal tier_chosen(tier: String)
signal cancelled

var _fast_btn: Button
var _medium_btn: Button
var _detailed_btn: Button
var _back_btn: Button
var _return_focus: Control = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # offsets too: we are already in the tree
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


func open() -> void:
	_return_focus = get_viewport().gui_get_focus_owner()
	visible = true
	_fast_btn.call_deferred("grab_focus")


func close() -> void:
	visible = false
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	_return_focus = null
	cancelled.emit()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.08, 0.10, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(560, 0)
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "How do you want to start?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(title, NLS.header_font(), 36)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "You can rename the brewery, restyle the logo, and rebuild your brewer later."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	NLS.chalk_label(sub, NLS.note_font(), 22, NLS.CHALK_SOFT)
	vbox.add_child(sub)

	_fast_btn = _tier_button(NewGameSetupScript.TIERS[0])
	_medium_btn = _tier_button(NewGameSetupScript.TIERS[1])
	_detailed_btn = _tier_button(NewGameSetupScript.TIERS[2])
	vbox.add_child(_fast_btn)
	vbox.add_child(_medium_btn)
	vbox.add_child(_detailed_btn)

	_back_btn = Button.new()
	_back_btn.text = "Back"
	_back_btn.custom_minimum_size = Vector2(0, 44)
	_back_btn.pressed.connect(close)
	vbox.add_child(_back_btn)

	_wire_focus([_fast_btn, _medium_btn, _detailed_btn, _back_btn])


func _tier_button(tier: Dictionary) -> Button:
	var b := Button.new()
	b.text = "%s\n%s" % [str(tier["label"]), str(tier["blurb"])]
	b.custom_minimum_size = Vector2(0, 72)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.pressed.connect(func():
		visible = false
		tier_chosen.emit(str(tier["id"]))
	)
	return b


func _wire_focus(chain: Array) -> void:
	for i in chain.size():
		var c: Control = chain[i]
		var up: Control = chain[posmod(i - 1, chain.size())]
		var down: Control = chain[posmod(i + 1, chain.size())]
		c.focus_neighbor_top = c.get_path_to(up)
		c.focus_neighbor_bottom = c.get_path_to(down)
		c.focus_neighbor_left = c.get_path_to(c)
		c.focus_neighbor_right = c.get_path_to(c)
		c.focus_previous = c.get_path_to(up)
		c.focus_next = c.get_path_to(down)


func _input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel"):
		return
	close()
	get_viewport().set_input_as_handled()
