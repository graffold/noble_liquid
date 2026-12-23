# color_swatch_button.gd  (class_name ColorSwatchButton)
# ─────────────────────────────────────────────────────────────────────────────
# Drop-in replacement for ColorPickerButton: a colour swatch that opens the
# centred ColorDialog (Apply / Cancel, controller-friendly) instead of Godot's
# click-away popup. Same surface the game used: `color`, `edit_alpha`,
# `color_changed(color)` — emitted live while the dialog previews, and with the
# original colour again if the player cancels.
# ─────────────────────────────────────────────────────────────────────────────
extends Button
class_name ColorSwatchButton

signal color_changed(color: Color)

var color: Color = Color.WHITE:
	set(c):
		color = c
		_tint()
var edit_alpha := false
var dialog_title := "Pick a Colour"
var dialog_beside := false      # open at the right edge, so what you're colouring stays in view
var _dialog: ColorDialog = null


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	pressed.connect(_open)
	_tint()


func is_open() -> bool:
	return _dialog != null and is_instance_valid(_dialog)


func _open() -> void:
	if is_open():
		return
	var initial := color
	_dialog = ColorDialog.open(get_tree().root, color, dialog_title, edit_alpha, dialog_beside)
	_dialog.changed.connect(func(c: Color):
		color = c
		color_changed.emit(c))
	_dialog.applied.connect(func(c: Color):
		_dialog = null
		color = c
		color_changed.emit(c)
		if is_inside_tree():
			grab_focus())
	_dialog.cancelled.connect(func():
		_dialog = null
		color = initial
		color_changed.emit(initial)
		if is_inside_tree():
			grab_focus())


func _tint() -> void:
	for s: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(3)
		# a bright ring shows which swatch the pad is on
		sb.set_border_width_all(3 if s == "focus" or s == "hover" else 1)
		sb.border_color = Color.WHITE if s == "focus" or s == "hover" else Color(0, 0, 0, 0.5)
		add_theme_stylebox_override(s, sb)
