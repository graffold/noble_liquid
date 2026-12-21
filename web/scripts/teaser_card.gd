extends PanelContainer
## Full-game download card. Dismiss to keep walking the floor.

const BOARD_DARK := Color("24506A")
const WOOD := Color("8B5A3C")
const CHALK := Color("FBF5F0")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const INK := Color("22303A")

const REPO := "https://github.com/graffold/noble_liquid"
const RELEASES := "https://github.com/graffold/noble_liquid/releases/latest"
const INSTALL := "curl -fsSL https://raw.githubusercontent.com/graffold/noble_liquid/main/install.sh | bash"
const BREW_TAP := "brew tap graffold/noble-liquid https://github.com/graffold/noble_liquid"
const BREW_INSTALL := "brew install --cask noble-liquid"

signal dismissed

var _hand: Font
var _title: Font
var _copy_install: Button
var _copy_brew: Button
var _steam: Button


func setup(title_font: Font, hand_font: Font) -> void:
	_title = title_font
	_hand = hand_font
	visible = false
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	var panel := StyleBoxFlat.new()
	panel.bg_color = BOARD_DARK
	panel.border_color = GOLD
	panel.set_border_width_all(8)
	panel.set_corner_radius_all(18)
	panel.set_content_margin_all(20)
	add_theme_stylebox_override("panel", panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(box)

	var headline := _label("Get the Full Game", _title, CHALK, 36)
	headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(headline)
	var body := _label("Mac, Windows, and Linux builds are on GitHub. Steam is coming soon.", _hand, CHALK, 24)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(body)

	var releases := _button("Mac / Windows / Linux downloads", GOLD)
	releases.pressed.connect(func() -> void: OS.shell_open(RELEASES))
	box.add_child(releases)

	var github := _button("GitHub repo", GOLD)
	github.pressed.connect(func() -> void: OS.shell_open(REPO))
	box.add_child(github)

	_copy_install = _button("Copy the install command", PEACH)
	_copy_install.pressed.connect(_copy_install_cmd)
	box.add_child(_copy_install)

	_copy_brew = _button("Copy the Homebrew cask", PEACH)
	_copy_brew.pressed.connect(_copy_brew_cmd)
	box.add_child(_copy_brew)

	_steam = _button("Steam coming soon", PEACH)
	_steam.pressed.connect(func() -> void: _steam.text = "Steam is coming soon")
	box.add_child(_steam)

	var keep := _button("Keep exploring", GOLD)
	keep.pressed.connect(_dismiss)
	box.add_child(keep)


func open_card() -> void:
	visible = true
	_copy_install.text = "Copy the install command"
	_copy_brew.text = "Copy the Homebrew cask"


func _dismiss() -> void:
	visible = false
	dismissed.emit()


func _copy_install_cmd() -> void:
	DisplayServer.clipboard_set(INSTALL)
	_copy_install.text = "Copied install.sh command"


func _copy_brew_cmd() -> void:
	DisplayServer.clipboard_set("%s\n%s" % [BREW_TAP, BREW_INSTALL])
	_copy_brew.text = "Copied Homebrew commands"


func _button(text: String, fill: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 56)
	button.add_theme_font_override("font", _hand)
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_pressed_color", INK)
	var normal := StyleBoxFlat.new()
	normal.bg_color = fill
	normal.set_corner_radius_all(14)
	normal.set_content_margin_all(12)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = fill.lightened(0.08)
	var down := normal.duplicate() as StyleBoxFlat
	down.bg_color = fill.darkened(0.08)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", down)
	button.add_theme_stylebox_override("focus", hover)
	return button


func _label(text: String, font: Font, color: Color, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
