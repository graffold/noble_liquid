extends Node2D
## Compact walkable brewery + taproom teaser for noble.graffold.com.

const WORLD := Vector2(960, 1560)
const BOARD := Color("2F5F78")
const BOARD_DARK := Color("24506A")
const WOOD := Color("8B5A3C")
const CHALK := Color("FBF5F0")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const INK := Color("22303A")
const EPOXY := Color("5E7A72")
const MASH_HOLD := 3.4
const BOIL_WAIT := 2.2
const FERMENT_WAIT := 3.6
const POUR_SECONDS := 2.4
const REACH := 118.0

const PlayerScript := preload("res://scripts/player.gd")
const TouchScript := preload("res://scripts/touch_pad.gd")
const TeaserScript := preload("res://scripts/teaser_card.gd")
const GlassScript := preload("res://scripts/glass.gd")

enum Step { GRAIN, MASH, BOIL, FERMENT, POUR, DONE }

var _title_font: Font
var _hand_font: Font
var _player: CharacterBody2D
var _camera: Camera2D
var _world: Node2D
var _hud: CanvasLayer
var _touch: Control
var _teaser: PanelContainer
var _status: Label
var _prompt: Label
var _objective: Label
var _mash_panel: PanelContainer
var _heat_label: Label
var _pour_panel: Control
var _glass: Control
var _cool: Button
var _heat_btn: Button

var _step := Step.GRAIN
var _grain := 0.0
var _heat := 0.56
var _mash_held := 0.0
var _boil_t := 0.0
var _hopped := false
var _ferment_t := 0.0
var _fermenting := false
var _fill := 0.0
var _pouring := false
var _near := ""
var _stations: Dictionary = {}
var _publish_t := 0.0
var _mash_open := false


func _ready() -> void:
	_title_font = _load_font("res://fonts/FrederickaTheGreat-Regular.ttf")
	_hand_font = _load_font("res://fonts/GochiHand-Regular.ttf")
	_build_world()
	_build_player()
	_build_hud()
	_refresh_copy()
	_publish_state()


func _load_font(path: String) -> Font:
	if ResourceLoader.exists(path):
		var imported := load(path) as Font
		if imported:
			return imported
	var font := FontFile.new()
	if font.load_dynamic_font(path) == OK:
		return font
	return ThemeDB.fallback_font


func _build_world() -> void:
	_world = Node2D.new()
	_world.y_sort_enabled = true
	add_child(_world)

	_tile_floor("res://assets/floors/epoxy.png", Rect2(0, 0, WORLD.x, 860), EPOXY)
	_tile_floor("res://assets/floors/wood.png", Rect2(0, 860, WORLD.x, 700), Color("6B4428"))
	_wall_strip(0)
	_wall_strip(820)

	_add_sprite("res://assets/stations/desk.png", Vector2(150, 150), 1.0)
	_add_station("mash", "res://assets/stations/brewhouse.png", Vector2(300, 250), Vector2(250, 90), "Mash / Boil")
	_add_sprite("res://assets/stations/sack.png", Vector2(600, 214), 1.35)
	_add_sprite("res://assets/stations/sack.png", Vector2(652, 232), 1.2)
	_add_station("grain", "res://assets/stations/scale.png", Vector2(730, 268), Vector2(80, 54), "Grain Scale", 1.7)
	_add_station("board", "res://assets/stations/chalkboard.png", Vector2(820, 168), Vector2(150, 44), "Chalkboard", 1.15)
	_add_station("ferment", "res://assets/stations/fermentor.png", Vector2(220, 560), Vector2(70, 46), "Fermentor")
	_add_sprite("res://assets/stations/unitank.png", Vector2(360, 575), 1.0)
	_add_station("bright", "res://assets/stations/bright_tank.png", Vector2(500, 575), Vector2(70, 46), "Bright Tank")
	_add_sprite("res://assets/stations/bay.png", Vector2(250, 980), 1.0)
	_add_sprite("res://assets/stations/backbar.png", Vector2(520, 980), 1.05)
	_add_sprite("res://assets/stations/faucet.png", Vector2(500, 1010), 1.1)
	_add_sprite("res://assets/stations/tap_handle.png", Vector2(500, 978), 1.0)
	_add_sprite("res://assets/stations/faucet.png", Vector2(560, 1010), 1.1)
	_add_sprite("res://assets/stations/tap_handle.png", Vector2(560, 978), 1.0)
	_add_station("tap", "res://assets/stations/bar.png", Vector2(500, 1120), Vector2(300, 36), "Taps")
	_add_sprite("res://assets/stations/stool.png", Vector2(360, 1205), 1.0)
	_add_sprite("res://assets/stations/stool.png", Vector2(450, 1205), 1.0)
	_add_sprite("res://assets/stations/stool.png", Vector2(540, 1205), 1.0)
	_add_sprite("res://assets/stations/stool.png", Vector2(630, 1205), 1.0)
	_add_station("door", "res://assets/stations/door.png", Vector2(480, 1460), Vector2(70, 28), "Exit")

	_add_label("BREWERY FLOOR", Vector2(36, 96), GOLD)
	_add_label("TAPROOM", Vector2(36, 900), GOLD)
	_block(Rect2(0, 0, WORLD.x, 36))
	_block(Rect2(0, 0, 28, WORLD.y))
	_block(Rect2(WORLD.x - 28, 0, 28, WORLD.y))
	_block(Rect2(0, WORLD.y - 28, WORLD.x, 28))
	_block(Rect2(0, 848, 390, 28))
	_block(Rect2(570, 848, 390, 28))


func _tile_floor(path: String, rect: Rect2, fallback: Color) -> void:
	var bg := ColorRect.new()
	bg.color = fallback
	bg.position = rect.position
	bg.size = rect.size
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.z_index = -20
	add_child(bg)
	var tex := load(path) as Texture2D
	if tex == null:
		return
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.centered = false
	sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	sprite.region_enabled = true
	sprite.region_rect = Rect2(Vector2.ZERO, rect.size)
	sprite.position = rect.position
	sprite.z_index = -19
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)


func _wall_strip(y: float) -> void:
	var tex := load("res://assets/walls/pub.png") as Texture2D
	if tex == null:
		return
	var x := 0.0
	while x < WORLD.x:
		var sprite := Sprite2D.new()
		sprite.texture = tex
		sprite.centered = false
		sprite.position = Vector2(x, y)
		sprite.scale = Vector2(0.55, 0.28)
		sprite.z_index = -10
		add_child(sprite)
		x += tex.get_width() * 0.55


func _add_sprite(path: String, pos: Vector2, scale: float) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load(path)
	sprite.position = pos
	sprite.scale = Vector2(scale, scale)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_world.add_child(sprite)
	return sprite


func _add_station(id: String, path: String, pos: Vector2, body: Vector2, caption: String, scale: float = 1.0) -> void:
	var sprite := _add_sprite(path, pos, scale)
	_stations[id] = pos + Vector2(0, body.y + 42.0)
	_add_label(caption, pos + Vector2(-78, 36 * scale), CHALK)
	sprite.z_index = 0


func _add_label(text: String, pos: Vector2, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.add_theme_font_override("font", _hand_font)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", color)
	label.z_index = 8
	add_child(label)


func _block(rect: Rect2) -> void:
	var body := StaticBody2D.new()
	body.position = rect.position + rect.size * 0.5
	body.collision_layer = 1
	body.collision_mask = 0
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _build_player() -> void:
	_player = CharacterBody2D.new()
	_player.set_script(PlayerScript)
	_player.position = Vector2(560, 780)
	_world.add_child(_player)
	_camera = Camera2D.new()
	_camera.enabled = true
	_camera.position_smoothing_enabled = true
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = int(WORLD.x)
	_camera.limit_bottom = int(WORLD.y)
	_camera.offset = Vector2(0, -90)
	_player.add_child(_camera)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	var top := ColorRect.new()
	top.color = Color(BOARD_DARK, 0.88)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 118
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(top)

	var title := _hud_label("Noble Liquid", _title_font, 36, CHALK)
	title.position = Vector2(18, 8)
	title.size = Vector2(680, 42)
	_hud.add_child(title)

	_objective = _hud_label("", _hand_font, 22, PEACH)
	_objective.position = Vector2(18, 50)
	_objective.size = Vector2(680, 28)
	_hud.add_child(_objective)

	_status = _hud_label("", _hand_font, 20, CHALK)
	_status.position = Vector2(18, 80)
	_status.size = Vector2(680, 28)
	_hud.add_child(_status)

	_prompt = _hud_label("", _hand_font, 24, GOLD)
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.offset_left = -280
	_prompt.offset_right = 280
	_prompt.offset_top = -168
	_prompt.offset_bottom = -128
	_hud.add_child(_prompt)

	_mash_panel = PanelContainer.new()
	_mash_panel.visible = false
	_mash_panel.set_anchors_preset(Control.PRESET_CENTER)
	_mash_panel.offset_left = -180
	_mash_panel.offset_right = 180
	_mash_panel.offset_top = -90
	_mash_panel.offset_bottom = 110
	var mash_style := StyleBoxFlat.new()
	mash_style.bg_color = BOARD_DARK
	mash_style.border_color = WOOD
	mash_style.set_border_width_all(6)
	mash_style.set_corner_radius_all(16)
	mash_style.set_content_margin_all(12)
	_mash_panel.add_theme_stylebox_override("panel", mash_style)
	var mash_box := VBoxContainer.new()
	mash_box.add_theme_constant_override("separation", 8)
	_mash_panel.add_child(mash_box)
	_heat_label = _hud_label("Hold the mash in the band", _hand_font, 22, CHALK)
	mash_box.add_child(_heat_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	mash_box.add_child(row)
	_cool = _hud_button("Cool", PEACH)
	_cool.pressed.connect(func() -> void: _heat = clampf(_heat - 0.08, 0.0, 1.0))
	row.add_child(_cool)
	_heat_btn = _hud_button("Heat", GOLD)
	_heat_btn.pressed.connect(func() -> void: _heat = clampf(_heat + 0.08, 0.0, 1.0))
	row.add_child(_heat_btn)
	_hud.add_child(_mash_panel)

	_pour_panel = Control.new()
	_pour_panel.visible = false
	_pour_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pour_panel.offset_left = -90
	_pour_panel.offset_right = 90
	_pour_panel.offset_top = -150
	_pour_panel.offset_bottom = 150
	_pour_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glass = Control.new()
	_glass.set_script(GlassScript)
	_glass.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pour_panel.add_child(_glass)
	_hud.add_child(_pour_panel)

	_teaser = PanelContainer.new()
	_teaser.set_script(TeaserScript)
	_teaser.set_anchors_preset(Control.PRESET_CENTER)
	_teaser.offset_left = -230
	_teaser.offset_right = 230
	_teaser.offset_top = -280
	_teaser.offset_bottom = 300
	_hud.add_child(_teaser)
	_teaser.call("setup", _title_font, _hand_font)
	_teaser.connect("dismissed", _on_teaser_dismissed)

	_touch = Control.new()
	_touch.set_script(TouchScript)
	_hud.add_child(_touch)
	_touch.connect("stick_changed", _on_stick)
	_touch.connect("interact_pressed", _try_interact)
	_touch.connect("tapped_world", _on_tap_world)


func _hud_label(text: String, font: Font, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _hud_button(text: String, fill: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0, 44)
	button.add_theme_font_override("font", _hand_font)
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", INK)
	var normal := StyleBoxFlat.new()
	normal.bg_color = fill
	normal.set_corner_radius_all(12)
	normal.set_content_margin_all(8)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", normal)
	button.add_theme_stylebox_override("pressed", normal)
	return button


func _process(delta: float) -> void:
	_near = _nearest_station()
	_tick_mash(delta)
	_tick_boil(delta)
	_tick_ferment(delta)
	_tick_pour(delta)
	_refresh_prompt()
	_publish_t += delta
	if _publish_t >= 0.08:
		_publish_t = 0.0
		_publish_state()
	_poll_web_commands()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		_try_interact()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _teaser.visible or _mash_open:
			return
		_player.call("walk_to", get_global_mouse_position())


func _on_stick(dir: Vector2) -> void:
	_player.call("set_touch_dir", dir)


func _on_tap_world(screen_pos: Vector2) -> void:
	if _teaser.visible or _mash_open:
		return
	var canvas := get_viewport().get_canvas_transform()
	_player.call("walk_to", canvas.affine_inverse() * screen_pos)


func _nearest_station() -> String:
	var best := ""
	var best_d := REACH
	for id in _stations.keys():
		var d: float = _player.global_position.distance_to(_stations[id])
		if d < best_d:
			best_d = d
			best = str(id)
	return best


func _try_interact() -> void:
	if _teaser.visible:
		return
	if _mash_open:
		_heat = clampf(_heat + 0.08, 0.0, 1.0)
		return
	if _near == "":
		_status.text = "Walk up to a station, then press E."
		return
	match _near:
		"grain":
			_use_grain()
		"mash":
			_use_brewhouse()
		"ferment", "bright":
			_use_ferment()
		"tap":
			_use_tap()
		"board", "door":
			_open_teaser()
		_:
			pass
	_refresh_copy()


func _use_grain() -> void:
	if _step != Step.GRAIN:
		_status.text = "The grain is already weighed."
		return
	_grain = minf(1.0, _grain + 0.18)
	if _grain >= 0.62:
		_step = Step.MASH
		_status.text = "Scale is in the band. Walk to the mash tun."
	else:
		_status.text = "Add grain until the needle reaches the band."


func _use_brewhouse() -> void:
	if _step == Step.MASH:
		_mash_open = true
		_mash_panel.visible = true
		_player.set("input_locked", true)
		_status.text = "Keep the mash in the blue band."
		return
	if _step == Step.BOIL:
		if _boil_t < BOIL_WAIT:
			_status.text = "The kettle is coming to a boil."
		elif not _hopped:
			_hopped = true
			_status.text = "Hops are in. The boil finishes."
		return
	if _step == Step.GRAIN:
		_status.text = "Weigh the grain first."
		return
	_status.text = "The brewhouse is quiet. The pint is waiting at the taps."


func _use_ferment() -> void:
	if _step != Step.FERMENT:
		if _step == Step.POUR or _step == Step.DONE:
			_status.text = "The batch is already bright. Pour it at the taps."
		else:
			_status.text = "Finish the boil before the cellar."
		return
	_fermenting = true
	_status.text = "The beer rested overnight."


func _use_tap() -> void:
	if _step != Step.POUR and _step != Step.DONE:
		_status.text = "Brew the batch before you pour."
		return
	if _step == Step.DONE:
		_fill = 0.0
		_glass.set("fill", 0.0)
	_step = Step.POUR
	_pouring = true
	_pour_panel.visible = true
	_status.text = "Pouring a pint."


func _tick_mash(delta: float) -> void:
	if not _mash_open:
		return
	_heat = clampf(_heat - delta * 0.012, 0.0, 1.0)
	if _heat >= 0.42 and _heat <= 0.78:
		_mash_held += delta
		_heat_label.text = "Hold the mash  %d%%" % int(clampf(_mash_held / MASH_HOLD, 0.0, 1.0) * 100.0)
		if _mash_held >= MASH_HOLD:
			_mash_open = false
			_mash_panel.visible = false
			_player.set("input_locked", false)
			_step = Step.BOIL
			_boil_t = 0.0
			_status.text = "Mash is done. Stay for the boil."
	else:
		_heat_label.text = "Keep the mash in the band  heat %d%%" % int(_heat * 100.0)


func _tick_boil(delta: float) -> void:
	if _step != Step.BOIL:
		return
	_boil_t += delta
	if _hopped and _boil_t >= BOIL_WAIT + 2.4:
		_step = Step.FERMENT
		_status.text = "Knock out to the fermentor."
	elif not _hopped and _boil_t >= BOIL_WAIT:
		_status.text = "Add the hops."


func _tick_ferment(delta: float) -> void:
	if not _fermenting:
		return
	_ferment_t += delta
	if _ferment_t >= FERMENT_WAIT:
		_fermenting = false
		_step = Step.POUR
		_status.text = "The bright tank is ready. Walk to the taps."


func _tick_pour(delta: float) -> void:
	if not _pouring:
		return
	_fill = minf(1.0, _fill + delta / POUR_SECONDS)
	_glass.set("fill", _fill)
	if _fill >= 1.0:
		_pouring = false
		_pour_panel.visible = false
		_step = Step.DONE
		_status.text = "One pint down."
		_open_teaser()


func _open_teaser() -> void:
	_teaser.call("open_card")
	_player.set("input_locked", true)
	_publish_state()


func _on_teaser_dismissed() -> void:
	_player.set("input_locked", false)
	_status.text = "Walk the floor, or pour another pint."
	_publish_state()


func _refresh_copy() -> void:
	match _step:
		Step.GRAIN:
			_objective.text = "Walk to the grain scale and weigh the malt."
		Step.MASH:
			_objective.text = "Mash in at the brewhouse."
		Step.BOIL:
			_objective.text = "Boil, then add hops at the brewhouse."
		Step.FERMENT:
			_objective.text = "Walk the beer to the fermentor."
		Step.POUR:
			_objective.text = "Pour a pint at the taproom taps."
		Step.DONE:
			_objective.text = "The full brewery is on Mac, Windows, and Linux."


func _refresh_prompt() -> void:
	if _teaser.visible:
		_prompt.text = ""
		return
	if _mash_open:
		_prompt.text = "Heat and cool to hold the mash"
		return
	if _near == "":
		_prompt.text = "WASD or stick to walk"
		return
	var verb := "Use"
	match _near:
		"grain":
			verb = "Weigh grain"
		"mash":
			verb = "Work the brewhouse"
		"ferment", "bright":
			verb = "Check the cellar"
		"tap":
			verb = "Pour a pint"
		"board":
			verb = "Read the chalkboard"
		"door":
			verb = "Open the door"
	_prompt.text = "%s  ·  E / tap" % verb


func _publish_state() -> void:
	if not OS.has_feature("web"):
		return
	var payload := {
		"ready": true,
		"x": _player.global_position.x,
		"y": _player.global_position.y,
		"step": _step_name(),
		"near": _near,
		"teaser": _teaser.visible,
		"pint": _fill,
		"grain": _grain,
		"mash": _mash_held,
		"heat": _heat,
		"mash_open": _mash_open,
		"hopped": _hopped,
	}
	JavaScriptBridge.eval("window.NobleLiquid = %s;" % JSON.stringify(payload), true)


func _poll_web_commands() -> void:
	if not OS.has_feature("web"):
		return
	var raw: Variant = JavaScriptBridge.eval("window.NobleLiquidCmd ? JSON.stringify(window.NobleLiquidCmd) : ''", true)
	if typeof(raw) != TYPE_STRING or str(raw) == "":
		return
	JavaScriptBridge.eval("window.NobleLiquidCmd = null;", true)
	var data: Variant = JSON.parse_string(str(raw))
	if typeof(data) != TYPE_DICTIONARY:
		return
	var cmd: Dictionary = data
	if cmd.has("walk"):
		var walk: Variant = cmd["walk"]
		if typeof(walk) == TYPE_DICTIONARY:
			_player.call("walk_to", Vector2(float(walk.get("x", 0.0)), float(walk.get("y", 0.0))))
	if cmd.has("interact") and bool(cmd["interact"]):
		_try_interact()
	if cmd.has("heat") and bool(cmd["heat"]):
		_heat = clampf(_heat + 0.08, 0.0, 1.0)
	if cmd.has("cool") and bool(cmd["cool"]):
		_heat = clampf(_heat - 0.08, 0.0, 1.0)
	if cmd.has("dismiss") and bool(cmd["dismiss"]):
		_teaser.call("_dismiss")


func _step_name() -> String:
	match _step:
		Step.GRAIN:
			return "grain"
		Step.MASH:
			return "mash"
		Step.BOIL:
			return "boil"
		Step.FERMENT:
			return "ferment"
		Step.POUR:
			return "pour"
		_:
			return "done"
