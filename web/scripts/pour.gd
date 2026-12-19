extends Control
## A short brew on the chalkboard, then the GitHub card.

const BOARD := Color("2F5F78")
const BOARD_DARK := Color("24506A")
const WOOD := Color("8B5A3C")
const CHALK := Color("FBF5F0")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const INK := Color("22303A")
const REPO := "https://github.com/graffold/noble_liquid"
const INSTALL := "curl -fsSL https://raw.githubusercontent.com/graffold/noble_liquid/main/install.sh | bash"
const POUR_SECONDS := 2.6
const MASH_HOLD := 5.0
const BOIL_SECONDS := 6.0

const SkyScript := preload("res://scripts/sky.gd")
const GlassScript := preload("res://scripts/glass.gd")
const StationScript := preload("res://scripts/station.gd")

enum Phase { TITLE, WEIGH, MASH, BOIL, REST, POUR, DONE }

var _title_font: Font
var _hand_font: Font
var _phase := Phase.TITLE
var _fill := 0.0
var _pouring := false
var _grain := 0.0
var _heat := 0.56
var _mash_held := 0.0
var _boil_t := 0.0
var _hopped := false

var _title: Label
var _sub: Label
var _by: Label
var _status: Label
var _glass: Control
var _station: Control
var _brew: Button
var _hint: Button
var _cool: Button
var _heat_btn: Button
var _card: PanelContainer
var _github: Button
var _steam: Button
var _copy: Button


func _ready() -> void:
	_title_font = _load_font("res://fonts/FrederickaTheGreat-Regular.ttf")
	_hand_font = _load_font("res://fonts/GochiHand-Regular.ttf")
	_build()
	resized.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	_show_phase(Phase.TITLE)
	_layout()


func _load_font(path: String) -> Font:
	if ResourceLoader.exists(path):
		var imported := load(path) as Font
		if imported:
			return imported
	var font := FontFile.new()
	if font.load_dynamic_font(path) == OK:
		return font
	return ThemeDB.fallback_font


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = BOARD
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var sky := Control.new()
	sky.set_script(SkyScript)
	add_child(sky)

	_title = _label("Noble Liquid", _title_font, CHALK)
	_sub = _label("a cozy brewing sandbox", _hand_font, PEACH)
	_by = _label("by Tipsy Waffles Games", _hand_font, Color(CHALK, 0.7))
	_status = _label("", _hand_font, CHALK)
	add_child(_title)
	add_child(_sub)
	add_child(_by)
	add_child(_status)

	_glass = Control.new()
	_glass.set_script(GlassScript)
	_glass.mouse_filter = Control.MOUSE_FILTER_STOP
	_glass.gui_input.connect(_on_glass_input)
	add_child(_glass)

	_station = Control.new()
	_station.set_script(StationScript)
	add_child(_station)

	_brew = _button("Brew a pint", GOLD)
	_brew.pressed.connect(_start_brew)
	add_child(_brew)

	_hint = _button("Pour a pint", PEACH)
	_hint.pressed.connect(_on_hint)
	add_child(_hint)

	_cool = _button("Cool", PEACH)
	_cool.pressed.connect(func() -> void: _heat = clampf(_heat - 0.08, 0.0, 1.0))
	add_child(_cool)

	_heat_btn = _button("Heat", GOLD)
	_heat_btn.pressed.connect(func() -> void: _heat = clampf(_heat + 0.08, 0.0, 1.0))
	add_child(_heat_btn)

	_card = PanelContainer.new()
	_card.visible = false
	_card.clip_contents = true
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel := StyleBoxFlat.new()
	panel.bg_color = BOARD_DARK
	panel.border_color = WOOD
	panel.set_border_width_all(8)
	panel.set_corner_radius_all(18)
	panel.set_content_margin_all(16)
	_card.add_theme_stylebox_override("panel", panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card.add_child(box)
	var headline := _label("One pint down.", _title_font, CHALK)
	headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(headline)
	var body := _label("The full brewery is on GitHub. Steam is coming soon.", _hand_font, CHALK)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	body.custom_minimum_size = Vector2(240, 48)
	box.add_child(body)
	_github = _button("GitHub", GOLD)
	_github.icon = _mark_github()
	_github.add_theme_constant_override("icon_max_width", 28)
	_github.custom_minimum_size = Vector2(0, 48)
	_github.pressed.connect(func() -> void: OS.shell_open(REPO))
	box.add_child(_github)
	_steam = _button("Steam coming soon", PEACH)
	_steam.icon = _mark_steam()
	_steam.add_theme_constant_override("icon_max_width", 28)
	_steam.custom_minimum_size = Vector2(0, 44)
	_steam.pressed.connect(_steam_soon)
	box.add_child(_steam)
	_copy = _button("Copy the install command", PEACH)
	_copy.custom_minimum_size = Vector2(0, 44)
	_copy.pressed.connect(_copy_install)
	box.add_child(_copy)
	add_child(_card)


func _button(text: String, fill: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	_paint_button(button, fill, INK)
	return button


func _label(text: String, font: Font, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _paint_button(button: Button, fill: Color, ink: Color) -> void:
	button.add_theme_font_override("font", _hand_font)
	button.add_theme_font_size_override("font_size", 26)
	button.add_theme_color_override("font_color", ink)
	button.add_theme_color_override("font_hover_color", ink)
	button.add_theme_color_override("font_pressed_color", ink)
	button.add_theme_color_override("font_disabled_color", ink)
	var normal := StyleBoxFlat.new()
	normal.bg_color = fill
	normal.set_corner_radius_all(16)
	normal.set_content_margin_all(12)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = fill.lightened(0.08)
	var down := normal.duplicate() as StyleBoxFlat
	down.bg_color = fill.darkened(0.08)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", down)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_stylebox_override("disabled", normal)


func _layout() -> void:
	var s := size
	if s.x < 8.0:
		s = get_viewport_rect().size
	var pad := clampf(s.x * 0.06, 16.0, 36.0)
	var title_px := clampi(int(minf(s.x, s.y) * 0.11), 40, 84)
	_title.add_theme_font_size_override("font_size", title_px)
	_sub.add_theme_font_size_override("font_size", clampi(int(title_px * 0.42), 20, 32))
	_by.add_theme_font_size_override("font_size", clampi(int(title_px * 0.28), 16, 22))
	_status.add_theme_font_size_override("font_size", clampi(int(title_px * 0.36), 18, 26))
	var headline := _card.get_child(0).get_child(0) as Label
	if headline:
		headline.add_theme_font_size_override("font_size", clampi(int(title_px * 0.55), 28, 44))
	var body := _card.get_child(0).get_child(1) as Label
	if body:
		body.add_theme_font_size_override("font_size", clampi(int(title_px * 0.36), 18, 26))

	_title.position = Vector2(pad, pad + 10.0)
	_title.size = Vector2(s.x - pad * 2.0, float(title_px) + 6.0)
	_sub.position = Vector2(pad, _title.position.y + _title.size.y)
	_sub.size = Vector2(s.x - pad * 2.0, 36.0)
	_status.position = Vector2(pad, _sub.position.y + _sub.size.y)
	_status.size = Vector2(s.x - pad * 2.0, 32.0)

	var card_w := clampf(s.x - pad * 2.0, 260.0, 480.0)
	var card_h := clampf(s.y * 0.52, 280.0, 380.0)
	_card.position = Vector2((s.x - card_w) * 0.5, s.y - card_h - pad)
	_card.size = Vector2(card_w, card_h)

	var top := _status.position.y + _status.size.y + 4.0
	_by.position = Vector2(pad, s.y - pad - 22.0)
	_by.size = Vector2(s.x - pad * 2.0, 22.0)
	var floor := _by.position.y - 8.0
	if _card.visible:
		floor = _card.position.y - 12.0
	var button_h := 52.0
	var stack := button_h
	if _phase == Phase.TITLE or _phase == Phase.MASH:
		stack = button_h * 2.0 + 8.0
	var room := floor - top - stack - 12.0
	var gw := clampf(minf(s.x * 0.58, room / 1.62), 120.0, 280.0)
	var gh := gw * 1.62
	if gh > room:
		gh = maxf(room, 100.0)
		gw = gh / 1.62
	_glass.position = Vector2((s.x - gw) * 0.5, top + maxf(0.0, (room - gh) * 0.15))
	_glass.size = Vector2(gw, gh)
	_station.position = Vector2(pad, top)
	_station.size = Vector2(s.x - pad * 2.0, maxf(room, 100.0))

	var button_w := clampf(s.x - pad * 2.0, 180.0, 320.0)
	var button_y := floor - button_h
	_brew.position = Vector2((s.x - button_w) * 0.5, button_y - button_h - 8.0)
	_brew.size = Vector2(button_w, button_h)
	_hint.position = Vector2((s.x - button_w) * 0.5, button_y)
	_hint.size = Vector2(button_w, button_h)
	var half := (button_w - 10.0) * 0.5
	_cool.position = Vector2((s.x - button_w) * 0.5, button_y - button_h - 8.0)
	_cool.size = Vector2(half, button_h)
	_heat_btn.position = Vector2(_cool.position.x + half + 10.0, _cool.position.y)
	_heat_btn.size = Vector2(half, button_h)


func _process(delta: float) -> void:
	if _phase == Phase.MASH:
		_heat = clampf(_heat - delta * 0.028, 0.0, 1.0)
		_station.set("heat", _heat)
		if _heat >= 0.46 and _heat <= 0.70:
			_mash_held += delta
			_status.text = "Hold the mash  %d%%" % int(clampf(_mash_held / MASH_HOLD, 0.0, 1.0) * 100.0)
			if _mash_held >= MASH_HOLD:
				_show_phase(Phase.BOIL)
		else:
			_status.text = "Keep the mash in the blue band"
	elif _phase == Phase.BOIL:
		_boil_t += delta
		_station.set("boiling", true)
		if _hopped:
			_status.text = "Hops are in. The boil finishes."
			if _boil_t >= BOIL_SECONDS:
				_show_phase(Phase.REST)
		elif _boil_t >= 2.0:
			_status.text = "Add the hops"
			_hint.disabled = false
			_hint.text = "Add hops"
		else:
			_status.text = "The kettle comes to a boil"
	elif _pouring and _fill < 1.0:
		_fill = minf(1.0, _fill + delta / POUR_SECONDS)
		_glass.set("fill", _fill)
		if _fill >= 1.0:
			_pouring = false
			_show_phase(Phase.DONE)


func _unhandled_input(event: InputEvent) -> void:
	if _phase == Phase.DONE:
		return
	if event.is_action_pressed("ui_accept"):
		_on_hint()
		get_viewport().set_input_as_handled()


func _on_glass_input(event: InputEvent) -> void:
	if _phase != Phase.POUR and _phase != Phase.TITLE:
		return
	if event is InputEventScreenTouch and event.pressed:
		_start_pour()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_start_pour()


func _on_hint() -> void:
	match _phase:
		Phase.TITLE:
			_start_pour()
		Phase.WEIGH:
			if _grain >= 0.62:
				_show_phase(Phase.MASH)
			else:
				_add_grain()
		Phase.BOIL:
			_add_hops()
		Phase.REST:
			_show_phase(Phase.POUR)
		Phase.POUR:
			_start_pour()


func _start_brew() -> void:
	_grain = 0.0
	_heat = 0.56
	_mash_held = 0.0
	_boil_t = 0.0
	_hopped = false
	_fill = 0.0
	_glass.set("fill", 0.0)
	_show_phase(Phase.WEIGH)


func _add_grain() -> void:
	_grain = minf(1.0, _grain + 0.08)
	_station.set("amount", _grain)
	if _grain >= 0.62:
		_status.text = "The scale is in the band"
		_hint.text = "Mash in"
	else:
		_status.text = "Add grain until the needle reaches the band"


func _add_hops() -> void:
	if _phase != Phase.BOIL or _boil_t < 2.0 or _hopped:
		return
	_hopped = true
	_station.set("hopped", true)
	_hint.disabled = true
	_hint.text = "Boiling"


func _start_pour() -> void:
	if _pouring or _fill >= 1.0:
		return
	if _phase == Phase.TITLE:
		_show_phase(Phase.POUR)
	if _phase != Phase.POUR:
		return
	_pouring = true
	_hint.disabled = true
	_hint.text = "Pouring"


func _show_phase(phase: Phase) -> void:
	_phase = phase
	_card.visible = phase == Phase.DONE
	_glass.visible = phase == Phase.TITLE or phase == Phase.POUR or phase == Phase.DONE
	_station.visible = phase == Phase.WEIGH or phase == Phase.MASH or phase == Phase.BOIL
	_brew.visible = phase == Phase.TITLE
	_hint.visible = phase != Phase.DONE and phase != Phase.MASH
	_cool.visible = phase == Phase.MASH
	_heat_btn.visible = phase == Phase.MASH
	_by.visible = phase != Phase.DONE
	_hint.disabled = false
	match phase:
		Phase.TITLE:
			_sub.text = "a cozy brewing sandbox"
			_status.text = ""
			_hint.text = "Pour a pint"
			_brew.grab_focus()
		Phase.WEIGH:
			_sub.text = "weigh the grain"
			_status.text = "Add grain until the needle reaches the band"
			_hint.text = "Add grain"
			_station.set("kind", "scale")
			_station.set("amount", _grain)
			_hint.grab_focus()
		Phase.MASH:
			_sub.text = "mash"
			_status.text = "Keep the mash in the blue band"
			_station.set("kind", "mash")
			_station.set("heat", _heat)
			_heat_btn.grab_focus()
		Phase.BOIL:
			_sub.text = "boil"
			_status.text = "The kettle comes to a boil"
			_hint.text = "Add hops"
			_hint.disabled = true
			_station.set("kind", "kettle")
			_station.set("boiling", false)
			_station.set("hopped", false)
		Phase.REST:
			_sub.text = "cellar"
			_status.text = "The beer rested overnight."
			_hint.text = "Pour the pint"
			_hint.grab_focus()
		Phase.POUR:
			_sub.text = "taproom"
			_status.text = "Pour the pint"
			_hint.text = "Pour a pint"
			_hint.grab_focus()
		Phase.DONE:
			_sub.text = "a cozy brewing sandbox"
			_status.text = ""
			_github.grab_focus()
	_layout()


func _mark_github() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_fill_circle(img, Vector2(32, 36), 20, INK)
	_fill_circle(img, Vector2(20, 18), 8, INK)
	_fill_circle(img, Vector2(44, 18), 8, INK)
	_fill_circle(img, Vector2(24, 34), 4, GOLD)
	_fill_circle(img, Vector2(40, 34), 4, GOLD)
	return ImageTexture.create_from_image(img)


func _mark_steam() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_fill_circle(img, Vector2(30, 34), 22, INK)
	_fill_circle(img, Vector2(30, 34), 9, PEACH)
	_fill_circle(img, Vector2(46, 18), 8, INK)
	_fill_circle(img, Vector2(46, 18), 3, PEACH)
	return ImageTexture.create_from_image(img)


func _fill_circle(img: Image, center: Vector2, radius: float, color: Color) -> void:
	var r2 := radius * radius
	for y in img.get_height():
		for x in img.get_width():
			var dx := float(x) - center.x
			var dy := float(y) - center.y
			if dx * dx + dy * dy <= r2:
				img.set_pixel(x, y, color)


func _steam_soon() -> void:
	_steam.text = "Steam is coming soon"


func _copy_install() -> void:
	DisplayServer.clipboard_set(INSTALL)
	_copy.text = "Copied"
