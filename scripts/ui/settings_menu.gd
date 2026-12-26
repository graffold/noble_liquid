# settings_menu.gd — Auto-update and version, opened from the title screen or pause.
# Built in code so both hosts share one overlay. MenuStack + Close keep pad play working.
extends CanvasLayer

const NLS = preload("res://scripts/ui/nl_style.gd")

signal closed

var _status: Label
var _version: Label
var _auto: CheckButton
var _smooth: CheckButton
var _smooth_note: Label
var _check_btn: Button
var _graphics: Node
var _update_btn: Button
var _link_btn: Button
var _close_btn: Button
var _note: Label
var _brew_note: Label
var _updater: Node
var _pushed: bool = false


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_updater = get_node_or_null("/root/GameUpdater")
	_graphics = get_node_or_null("/root/GraphicsSettings")
	_build()
	_refresh()
	if _updater != null and _updater.has_signal("status_changed"):
		_updater.status_changed.connect(_refresh)
	MenuStack.push()
	_pushed = true
	_close_btn.call_deferred("grab_focus")


func _exit_tree() -> void:
	if _pushed:
		MenuStack.pop()
		_pushed = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		_close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.04, 0.78)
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
	title.text = "Settings"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(title, NLS.header_font(), 36)
	box.add_child(title)

	_version = Label.new()
	_version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(_version, NLS.ui_font(), 18, NLS.CHALK_SOFT)
	box.add_child(_version)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	NLS.chalk_label(_status, NLS.note_font(), 22, NLS.GOLD)
	box.add_child(_status)

	_auto = CheckButton.new()
	_auto.text = "Auto-update"
	_auto.custom_minimum_size = Vector2(0, 40)
	_auto.toggled.connect(_on_auto_toggled)
	box.add_child(_auto)

	_smooth = CheckButton.new()
	_smooth.text = "Smooth motion"
	_smooth.custom_minimum_size = Vector2(0, 40)
	_smooth.toggled.connect(_on_smooth_toggled)
	box.add_child(_smooth)

	_smooth_note = Label.new()
	_smooth_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_smooth_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(_smooth_note, NLS.note_font(), 16, NLS.CHALK_SOFT)
	_smooth_note.text = "Eases camera hitching while walking and driving. Turn off for sharper pixel edges."
	box.add_child(_smooth_note)

	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(_note, NLS.note_font(), 18, NLS.CHALK_SOFT)
	box.add_child(_note)

	_brew_note = Label.new()
	_brew_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_brew_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(_brew_note, NLS.note_font(), 16, NLS.CHALK_SOFT)
	_brew_note.text = "Mac Homebrew: brew update && brew upgrade --cask noble-liquid"
	_brew_note.visible = OS.get_name() == "macOS"
	box.add_child(_brew_note)

	_check_btn = _button("Check for updates", box)
	_check_btn.pressed.connect(_on_check)

	_update_btn = _button("Update now", box)
	_update_btn.pressed.connect(_on_update)

	_link_btn = _button("Open GitHub release", box)
	_link_btn.pressed.connect(_on_open_release)

	_close_btn = _button("Close", box)
	_close_btn.pressed.connect(_close)


func _button(text: String, parent: Control) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 42)
	b.add_theme_font_size_override("font_size", 18)
	parent.add_child(b)
	return b


func _on_auto_toggled(on: bool) -> void:
	if _updater != null and _updater.has_method("set_auto_update"):
		_updater.set_auto_update(on)
	_refresh()


func _on_smooth_toggled(on: bool) -> void:
	if _graphics != null and _graphics.has_method("set_smooth_motion"):
		_graphics.set_smooth_motion(on)
	_refresh()


func _on_check() -> void:
	if _updater != null and _updater.has_method("check_for_updates"):
		_updater.check_for_updates(true)


func _on_update() -> void:
	if _updater != null and _updater.has_method("install_available_update"):
		_updater.install_available_update()


func _on_open_release() -> void:
	var url := "https://github.com/graffold/noble_liquid/releases/latest"
	if _updater != null and str(_updater.get("release_html_url")) != "":
		url = str(_updater.release_html_url)
	OS.shell_open(url)


func _close() -> void:
	closed.emit()
	queue_free()


func _refresh() -> void:
	var installed := GameVersion.installed()
	_version.text = "Installed version: %s" % installed
	if _smooth != null:
		var smooth_on := true
		if _graphics != null:
			smooth_on = bool(_graphics.smooth_motion)
		_smooth.set_pressed_no_signal(smooth_on)
		_smooth.disabled = _graphics == null
	if _updater == null:
		_status.text = "Updater unavailable"
		_auto.disabled = true
		_check_btn.disabled = true
		_update_btn.visible = false
		_link_btn.visible = false
		_note.text = ""
		return
	_auto.set_pressed_no_signal(bool(_updater.auto_update))
	_status.text = str(_updater.status_text)
	var state := str(_updater.call("state_name")) if _updater.has_method("state_name") else "idle"
	_update_btn.visible = state == "update_available" or state == "ready"
	_update_btn.disabled = state == "downloading" or state == "restarting"
	_check_btn.disabled = state == "checking" or state == "downloading" or state == "restarting"
	var can_self: bool = bool(_updater.call("can_self_update")) if _updater.has_method("can_self_update") else false
	_link_btn.visible = (not can_self) or state == "error" or state == "update_available"
	if not can_self:
		_note.text = str(_updater.self_update_block_reason)
	elif bool(_updater.auto_update):
		_note.text = "When a new GitHub release is out, Noble Liquid downloads it and restarts."
	else:
		_note.text = "Turn on Auto-update to install new GitHub releases on launch."
