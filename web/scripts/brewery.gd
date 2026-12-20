extends Node2D
## Playable Noble Liquid vertical slice: 3-floor Crazy Castle cutaway,
## Day Prep → Night Service, warp doors, rivals, and 2–4s micro-games.

const BUILDING := Vector2(1280, 720)
const BOARD := Color("2F5F78")
const BOARD_DARK := Color("24506A")
const WOOD := Color("8B5A3C")
const CHALK := Color("FBF5F0")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const INK := Color("22303A")
const AMBER_GLOW := Color("E89430")
const REACH := 78.0
const DOOR_REACH := 52.0
const LADDER_GRAB := 32.0
const LADDER_LAND := 24.0
const FADE_TIME := 0.10
const NIGHT_SECONDS := 105.0
const POUR_SECONDS := 2.4
const PIZZA_SECONDS := 2.8
const SOUND_SECONDS := 2.6
const MASH_SECONDS := 2.6
const PAIRING_SECONDS := 20.0
const VIBE_RUSH_SECONDS := 12.0
const PAIRING_MULT := 1.5
const BEER_PAY := 16
const PIZZA_PAY := 5
const SOUND_PAY := 5
const MASH_PAY := 10

const PlayerScript := preload("res://scripts/player.gd")
const TouchScript := preload("res://scripts/touch_pad.gd")
const TeaserScript := preload("res://scripts/teaser_card.gd")
const BadgeScript := preload("res://scripts/station_badge.gd")
const FxScript := preload("res://scripts/brew_fx.gd")
const IrisScript := preload("res://scripts/iris.gd")
const RivalScript := preload("res://scripts/rival.gd")
const KegScript := preload("res://scripts/rolling_keg.gd")

enum Phase { DAY, NIGHT, SUMMARY }

const FLOORS := ["cellar", "taproom", "stage"]
const FLOOR_LABEL := {
	"cellar": "Cellar",
	"taproom": "Taproom",
	"stage": "Stage",
}
const FLOOR_Y := {
	"cellar": 680.0,
	"taproom": 430.0,
	"stage": 200.0,
}
const BREWS := ["Crisp Pilsner", "Smoked Stout", "Yuzu Sour", "Hazy IPA"]
const PIZZAS := ["Spicy Pepperoni", "Truffle Mushroom", "Garlic Knots"]
const BANDS := [
	{"name": "Surf Punk Trio", "bpm": 168.0, "brew": 0, "pizza": 0},
	{"name": "Doom Brass Band", "bpm": 92.0, "brew": 1, "pizza": 2},
	{"name": "Lo-Fi Synth Duo", "bpm": 78.0, "brew": 2, "pizza": 1},
]
const DOORS := {
	"brass_cellar": {"floor": "cellar", "to": "stage", "back": "brass_stage", "pos": Vector2(260, 680), "caption": "★1 Brass", "tint": "brass"},
	"brass_stage": {"floor": "stage", "to": "cellar", "back": "brass_cellar", "pos": Vector2(260, 200), "caption": "★1 Brass", "tint": "brass"},
	"crimson_tap": {"floor": "taproom", "to": "stage", "back": "crimson_booth", "pos": Vector2(980, 430), "caption": "♦2 Crimson", "tint": "crimson"},
	"crimson_booth": {"floor": "stage", "to": "taproom", "back": "crimson_tap", "pos": Vector2(980, 200), "caption": "♦2 Crimson", "tint": "crimson"},
}
const STAIRS := {
	"stair_left": {"x": 70.0, "floors": ["cellar", "taproom", "stage"]},
	"stair_right": {"x": 1210.0, "floors": ["cellar", "taproom", "stage"]},
}

var _title_font: Font
var _ui_font: Font
var _ui_bold: Font
var _player: CharacterBody2D
var _camera: Camera2D
var _world: Node2D
var _hud: CanvasLayer
var _touch: Control
var _teaser: PanelContainer
var _dialog_root: Control
var _dialog_name: Label
var _dialog_body: Label
var _dialog_action: Button
var _dialog_hint: Label
var _dialog_arrow: Label
var _dialog_toggle: Button
var _objective_pill: Label
var _room_pill: Label
var _full_game_btn: Button
var _banner: Label
var _prompt_label: Label
var _fade: Control
var _micro_panel: Control
var _micro_label: Label
var _summary_panel: Control
var _summary_label: Label
var _anim_sprites: Array = []
var _fx_t := 0.0
var _rivals: Array = []
var _crowd: Array = []
var _band: Array = []
var _traps: Dictionary = {}
var _trap_drop: Dictionary = {}
var _kegs: Array = []
var _hitstop := 0.0
var _shake := 0.0

var _phase := Phase.DAY
var _floor := "taproom"
var _near := ""
var _stations: Dictionary = {}
var _badges: Dictionary = {}
var _publish_t := 0.0
var _intro_open := true
var _dialog_open := true
var _dialog_collapsed := false
var _dialog_speaker := "BREWERY"
var _dialog_text := ""
var _dialog_action_label := ""
var _dialog_mode := "intro"
var _overlay_owns_ui := false
var _teaser_wanted := false
var _arrow_t := 0.0
var _stick_from_overlay := Vector2.ZERO
var _transitioning := false
var _fade_t := 0.0
var _fade_phase := 0
var _pending_door := ""
var _door_grace := 0.0
var _banner_t := 0.0
var _banner_text := ""
var _door_dialog_armed := false

var _brew := 0
var _pizza := 0
var _band_i := 0
var _picked_brew := false
var _picked_pizza := false
var _picked_band := false
var _night_t := 0.0
var _cash := 0
var _orders := 0
var _bonks := 0
var _combo := 0
var _vibe := 0.0
var _golden := 0.0
var _order_kind := ""
var _order_t := 0.0
var _spawn_t := 0.0
var _stun_grace := 0.0
var _keg_stock := 0
var _keg_stars := 0
var _pairing_t := 0.0
var _vibe_rush_t := 0.0
var _beer_orders := 0

var _micro := ""
var _micro_t := 0.0
var _micro_hold := false
var _pour_fill := 0.0
var _holding_e := false
var _prompt := ""
var _holding_pint := false
var _sliding_pint := false
var _pint_x := 0.0
var _pint_dir := 1.0
var _pint_sprite: Sprite2D
var _ladder_id := ""
var _door_flash := 0.0
var _mash_temp := 0.18
var _mash_stir := 0
var _mash_last := 0
var _hop_needle := 0.0
var _foam := 0.0
var _tilt := 0.0
var _peel := 0.5
var _hotspot := 0.5
var _pizza_in_zone := 0.0
var _sound_seq: Array = []
var _sound_i := 0
var _micro_banner := ""
var _demo_freeze := false


func _ready() -> void:
	_overlay_owns_ui = OS.has_feature("web")
	_title_font = _load_font("res://fonts/ZillaSlab-Bold.ttf")
	_ui_font = _load_ui_font(520.0)
	_ui_bold = _load_ui_font(680.0)
	_world = Node2D.new()
	_world.y_sort_enabled = true
	add_child(_world)
	_paint_building()
	_build_world()
	_build_player()
	_build_hud()
	_refresh_copy()
	_publish_state()
	_apply_shot_hook()


func _load_font(path: String) -> Font:
	if ResourceLoader.exists(path):
		var imported := load(path) as Font
		if imported:
			return imported
	var font := FontFile.new()
	if font.load_dynamic_font(path) == OK:
		return font
	return ThemeDB.fallback_font


func _load_ui_font(weight: float) -> Font:
	var base := _load_font("res://fonts/Outfit.ttf")
	var varied := FontVariation.new()
	varied.base_font = base
	varied.variation_opentype = {"wght": weight}
	return varied


func _paint_building() -> void:
	var sprite := Sprite2D.new()
	sprite.texture = load("res://assets/sprites/rooms/building.png")
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.z_index = -20
	add_child(sprite)


func _build_world() -> void:
	_stations.clear()
	_add_sprite("res://assets/sprites/props/mash_0.png", Vector2(420, 634), 1.6, "mash")
	_add_fx("steam", Vector2(420, 574), CHALK)
	_add_fx("glow", Vector2(420, 624), AMBER_GLOW)
	_add_sprite("res://assets/sprites/props/barrel.png", Vector2(560, 656), 1.6)
	_add_sprite("res://assets/sprites/props/barrel_h.png", Vector2(630, 664), 1.6)
	_add_sprite("res://assets/sprites/props/barrel.png", Vector2(700, 656), 1.6)
	_add_station("brew", Vector2(420, 680), "Mash Tun")
	_add_sprite("res://assets/sprites/props/tapwall.png", Vector2(480, 394), 1.5)
	_add_fx("glow", Vector2(480, 386), GOLD)
	_add_station("tap", Vector2(480, 430), "Tap Wall")
	_add_sprite("res://assets/sprites/props/oven_0.png", Vector2(780, 394), 1.5, "oven")
	_add_fx("glow", Vector2(780, 396), AMBER_GLOW)
	_add_station("oven", Vector2(780, 430), "Pizza Oven")
	_add_station("pizza", Vector2(640, 430), "Pizza Special")
	_add_sprite("res://assets/sprites/props/switch.png", Vector2(180, 402), 1.6)
	_add_station("doors", Vector2(180, 430), "Open Doors")
	_add_sprite("res://assets/sprites/props/flyer.png", Vector2(640, 168), 1.6)
	_add_station("band", Vector2(640, 200), "Tonight's Band")
	_add_sprite("res://assets/sprites/props/soundboard.png", Vector2(900, 168), 1.5)
	_add_station("sound", Vector2(900, 200), "Soundbooth")
	_add_trap("keg", "cellar", Vector2(620, 548), "trap_keg")
	_add_trap("flour", "taproom", Vector2(700, 318), "trap_flour")
	_add_trap("sandbag", "stage", Vector2(520, 88), "trap_sandbag")
	_spawn_loose_kegs()
	_add_lantern(Vector2(180, 548))
	_add_lantern(Vector2(1080, 548))
	_add_lantern(Vector2(180, 318))
	_add_lantern(Vector2(1100, 318))
	_add_lantern(Vector2(360, 88))
	_add_lantern(Vector2(920, 88))
	_add_stairs()
	_add_warp_doors()
	_block(Rect2(0, 0, 48, BUILDING.y))
	_block(Rect2(BUILDING.x - 48, 0, 48, BUILDING.y))
	_block(Rect2(0, 0, BUILDING.x, 40))
	_block(Rect2(0, BUILDING.y - 28, BUILDING.x, 28))
	_spawn_band()


func _add_stairs() -> void:
	for stair_id in STAIRS.keys():
		var x: float = STAIRS[stair_id]["x"]
		_add_sprite("res://assets/sprites/props/stairs.png", Vector2(x, 315), 1.4)
		_add_sprite("res://assets/sprites/props/stairs.png", Vector2(x, 555), 1.4)
		_stations[str(stair_id)] = Vector2(x, FLOOR_Y[_floor])


func _add_warp_doors() -> void:
	for door_id in DOORS.keys():
		var info: Dictionary = DOORS[door_id]
		var pos: Vector2 = info["pos"]
		var tex := "res://assets/sprites/props/door_brass.png" if str(info["tint"]) == "brass" else "res://assets/sprites/props/door_crimson.png"
		_add_sprite(tex, pos + Vector2(0, -36), 2.0)
		_add_fx("glow", pos + Vector2(0, -20), GOLD if str(info["tint"]) == "brass" else PEACH)
		_stations[str(door_id)] = pos
		var badge := Node2D.new()
		badge.set_script(BadgeScript)
		badge.position = pos + Vector2(0, -92)
		add_child(badge)
		badge.call("setup", str(info["caption"]), _ui_bold)
		_badges[str(door_id)] = badge


func _spawn_loose_kegs() -> void:
	_clear_loose_kegs()
	var spots := [
		{"floor": "cellar", "x": 760.0},
		{"floor": "taproom", "x": 860.0},
		{"floor": "stage", "x": 780.0},
	]
	for spot in spots:
		var keg := Node2D.new()
		keg.set_script(KegScript)
		add_child(keg)
		keg.call("setup", str(spot["floor"]), FLOOR_Y[str(spot["floor"])], float(spot["x"]))
		keg.connect("smashed", _on_keg_smashed.bind(keg))
		_kegs.append(keg)
		_stations["keg_" + str(spot["floor"])] = Vector2(float(spot["x"]), FLOOR_Y[str(spot["floor"])])


func _clear_loose_kegs() -> void:
	for keg in _kegs:
		if is_instance_valid(keg):
			keg.queue_free()
	_kegs.clear()


func _on_keg_smashed(keg: Node2D) -> void:
	_shake = 0.18
	_burst(keg.position, WOOD)
	_banner_text = "Keg smash!"
	_banner_t = 0.5


func _add_trap(id: String, floor_id: String, pos: Vector2, sprite_name: String) -> void:
	var sprite := _add_sprite("res://assets/sprites/props/%s.png" % sprite_name, pos, 1.6)
	_traps[id] = {"floor": floor_id, "pos": pos, "sprite": sprite, "armed": true, "drop": 0.0}
	_stations["trap_" + id] = Vector2(pos.x, FLOOR_Y[floor_id])


func _spawn_band() -> void:
	_band.clear()
	var spots := [Vector2(560, 188), Vector2(640, 188), Vector2(720, 188)]
	var kinds := ["guitar", "brassman", "keys"]
	for i in 3:
		var sprite := _add_sprite("res://assets/sprites/props/%s_0.png" % kinds[i], spots[i], 1.7, "band")
		_band.append(sprite)


func _add_sprite(path: String, pos: Vector2, scale: float, kind: String = "") -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load(path)
	sprite.position = pos
	sprite.scale = Vector2(scale, scale)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_world.add_child(sprite)
	if kind != "":
		_anim_sprites.append({"sprite": sprite, "kind": kind, "path": path})
	return sprite


func _add_lantern(pos: Vector2) -> void:
	_add_sprite("res://assets/sprites/props/lantern_0.png", pos, 1.5, "lantern")
	_add_fx("glow", pos + Vector2(0, 8), GOLD)


func _add_fx(kind: String, pos: Vector2, color: Color) -> void:
	var fx := Node2D.new()
	fx.set_script(FxScript)
	fx.position = pos
	add_child(fx)
	fx.call("setup", kind, color)


func _burst(pos: Vector2, color: Color) -> void:
	_spawn_fx("burst", pos, color)


func _stars(pos: Vector2) -> void:
	_spawn_fx("stars", pos, GOLD)


func _spawn_fx(kind: String, pos: Vector2, color: Color, caption: String = "") -> void:
	var fx := Node2D.new()
	fx.set_script(FxScript)
	fx.position = pos
	add_child(fx)
	fx.call("setup", kind, color, caption, _ui_bold)


func _perfect(pos: Vector2) -> void:
	_spawn_fx("perfect", pos + Vector2(0, -28), GOLD, "PERFECT!")


func _add_station(id: String, pos: Vector2, caption: String) -> void:
	_stations[id] = pos
	var badge := Node2D.new()
	badge.set_script(BadgeScript)
	badge.position = pos + Vector2(0, -78)
	add_child(badge)
	badge.call("setup", caption, _ui_bold)
	_badges[id] = badge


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
	_player.position = Vector2(640, FLOOR_Y["taproom"])
	_world.add_child(_player)
	_player.connect("stepped", _on_player_step)
	_camera = Camera2D.new()
	_camera.enabled = true
	_camera.position_smoothing_enabled = true
	_camera.position_smoothing_speed = 6.0
	_player.add_child(_camera)
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	_player.set("floor_y", FLOOR_Y[_floor])


func _on_player_step() -> void:
	if _player == null:
		return
	var puff := Node2D.new()
	puff.set_script(FxScript)
	puff.position = _player.global_position + Vector2(0, 10)
	add_child(puff)
	puff.call("setup", "puff", CHALK)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)
	_fade = Control.new()
	_fade.set_script(IrisScript)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_fade)

	_banner = _hud_label("", _title_font, 28, INK)
	_banner.position = Vector2(180, 86)
	_banner.size = Vector2(360, 48)
	_banner.visible = false
	_hud.add_child(_banner)

	_prompt_label = _hud_label("", _ui_bold, 20, GOLD)
	_prompt_label.position = Vector2(440, 86)
	_prompt_label.size = Vector2(400, 36)
	_prompt_label.visible = false
	_hud.add_child(_prompt_label)

	_objective_pill = _hud_label("", _ui_bold, 28, INK)
	_objective_pill.position = Vector2(16, 16)
	_objective_pill.size = Vector2(320, 52)
	_hud.add_child(_objective_pill)

	_room_pill = _hud_label("Taproom", _ui_bold, 22, INK)
	_room_pill.position = Vector2(348, 16)
	_room_pill.size = Vector2(160, 52)
	_hud.add_child(_room_pill)

	_full_game_btn = _hud_button("Full Game", GOLD)
	_full_game_btn.position = Vector2(500, 16)
	_full_game_btn.size = Vector2(200, 52)
	_full_game_btn.pressed.connect(_open_teaser)
	_hud.add_child(_full_game_btn)

	_dialog_root = Control.new()
	_dialog_root.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_dialog_root.offset_top = -280
	_dialog_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_hud.add_child(_dialog_root)

	var frame := Panel.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 16
	frame.offset_right = -16
	frame.offset_top = 28
	frame.offset_bottom = -16
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color("1B3342")
	frame_style.border_color = GOLD
	frame_style.set_border_width_all(6)
	frame_style.set_corner_radius_all(10)
	frame.add_theme_stylebox_override("panel", frame_style)
	_dialog_root.add_child(frame)

	_dialog_name = _hud_label("BREWERY", _title_font, 26, INK)
	_dialog_name.position = Vector2(28, 0)
	_dialog_name.size = Vector2(280, 44)
	var name_style := StyleBoxFlat.new()
	name_style.bg_color = GOLD
	name_style.set_corner_radius_all(8)
	name_style.set_content_margin_all(8)
	_dialog_name.add_theme_stylebox_override("normal", name_style)
	_dialog_root.add_child(_dialog_name)

	_dialog_toggle = _hud_button("Hide", GOLD)
	_dialog_toggle.position = Vector2(560, 0)
	_dialog_toggle.size = Vector2(88, 44)
	_dialog_toggle.pressed.connect(_toggle_dialog)
	_dialog_root.add_child(_dialog_toggle)

	_dialog_body = _hud_label("", _ui_font, 30, CHALK)
	_dialog_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_dialog_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_dialog_body.position = Vector2(36, 56)
	_dialog_body.size = Vector2(640, 120)
	_dialog_root.add_child(_dialog_body)

	_dialog_action = _hud_button("Let's open", GOLD)
	_dialog_action.position = Vector2(36, 184)
	_dialog_action.size = Vector2(280, 56)
	_dialog_action.pressed.connect(_try_interact)
	_dialog_root.add_child(_dialog_action)

	_dialog_hint = _hud_label("Tap or press E", _ui_bold, 20, GOLD)
	_dialog_hint.position = Vector2(330, 196)
	_dialog_hint.size = Vector2(240, 36)
	_dialog_root.add_child(_dialog_hint)

	_dialog_arrow = _hud_label("▼", _title_font, 28, GOLD)
	_dialog_arrow.position = Vector2(640, 196)
	_dialog_arrow.size = Vector2(40, 36)
	_dialog_root.add_child(_dialog_arrow)

	_micro_panel = Control.new()
	_micro_panel.visible = false
	_micro_panel.set_anchors_preset(Control.PRESET_CENTER)
	_micro_panel.offset_left = -180
	_micro_panel.offset_right = 180
	_micro_panel.offset_top = -70
	_micro_panel.offset_bottom = 70
	_hud.add_child(_micro_panel)
	_micro_label = _hud_label("", _ui_bold, 24, CHALK)
	_micro_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_micro_panel.add_child(_micro_label)

	_summary_panel = Control.new()
	_summary_panel.visible = false
	_summary_panel.set_anchors_preset(Control.PRESET_CENTER)
	_summary_panel.offset_left = -220
	_summary_panel.offset_right = 220
	_summary_panel.offset_top = -160
	_summary_panel.offset_bottom = 160
	_hud.add_child(_summary_panel)
	_summary_label = _hud_label("", _ui_bold, 24, CHALK)
	_summary_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_summary_panel.add_child(_summary_label)

	_teaser = PanelContainer.new()
	_teaser.set_script(TeaserScript)
	_teaser.set_anchors_preset(Control.PRESET_CENTER)
	_teaser.offset_left = -220
	_teaser.offset_right = 220
	_teaser.offset_top = -280
	_teaser.offset_bottom = 280
	_hud.add_child(_teaser)
	_teaser.call("setup", _title_font, _ui_font)
	_teaser.connect("dismissed", _on_teaser_dismissed)
	call_deferred("_fit_teaser")
	get_viewport().size_changed.connect(_fit_teaser)
	get_viewport().size_changed.connect(_fit_dialog)

	_touch = Control.new()
	_touch.set_script(TouchScript)
	_touch.set("overlay_owns_touch", _overlay_owns_ui)
	_hud.add_child(_touch)
	_touch.set("ui_font", _ui_bold)
	_touch.call("_refresh_visibility")
	_touch.connect("stick_changed", _on_stick)
	_touch.connect("interact_pressed", _try_interact)
	_touch.connect("tapped_world", _on_tap_world)

	if _overlay_owns_ui:
		_objective_pill.visible = false
		_room_pill.visible = false
		_full_game_btn.visible = false
		_dialog_root.visible = false
		_teaser.visible = false
		_banner.visible = false
		_prompt_label.visible = false
		_micro_panel.visible = false
		_summary_panel.visible = false
	_fit_dialog()
	_refresh_dialog()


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
	button.custom_minimum_size = Vector2(0, 56)
	button.add_theme_font_override("font", _ui_bold)
	button.add_theme_font_size_override("font_size", 24)
	button.add_theme_color_override("font_color", INK)
	var normal := StyleBoxFlat.new()
	normal.bg_color = fill
	normal.set_corner_radius_all(12)
	normal.set_content_margin_all(10)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", normal)
	button.add_theme_stylebox_override("pressed", normal)
	return button


func _physics_process(_delta: float) -> void:
	if _player:
		_tick_ladder()


func _process(delta: float) -> void:
	_door_grace = maxf(0.0, _door_grace - delta)
	_stun_grace = maxf(0.0, _stun_grace - delta)
	_hitstop = maxf(0.0, _hitstop - delta)
	_shake = maxf(0.0, _shake - delta)
	_pairing_t = maxf(0.0, _pairing_t - delta)
	_vibe_rush_t = maxf(0.0, _vibe_rush_t - delta)
	if _hitstop > 0.0:
		_publish_t += delta
		if _publish_t >= 0.08:
			_publish_t = 0.0
			_publish_state()
		_poll_web_commands()
		_fit_camera()
		return
	if _demo_freeze and (_move_dir().length() > 0.2 or Input.is_action_pressed("interact") or Input.is_action_pressed("secondary") or Input.is_action_pressed("action_1") or Input.is_action_pressed("action_2")):
		_demo_freeze = false
	_fx_t += delta
	_door_flash = maxf(0.0, _door_flash - delta)
	_tick_room_anim()
	_tick_transition(delta)
	_tick_ladder()
	_refresh_stair_stations()
	_refresh_keg_stations()
	_near = _nearest_station()
	_maybe_collapse_for_door()
	_try_up_door()
	_tick_traps(delta)
	_tick_kegs(delta)
	_tick_pint(delta)
	_tick_rivals()
	_tick_night(delta)
	_holding_e = Input.is_action_pressed("interact") or _micro_hold
	_tick_micro(delta)
	_refresh_prompt()
	_refresh_station_cues()
	_refresh_dialog()
	_arrow_t += delta * 5.0
	if _dialog_arrow and not _overlay_owns_ui:
		_dialog_arrow.position.y = 196.0 + sin(_arrow_t) * 4.0
	if _banner_t > 0.0:
		_banner_t -= delta
		if not _overlay_owns_ui:
			_banner.visible = _banner_t > 0.0
			_banner.text = _banner_text
	if _prompt_label and not _overlay_owns_ui:
		_prompt_label.visible = _prompt != ""
		_prompt_label.text = _prompt
	_publish_t += delta
	if _publish_t >= 0.08:
		_publish_t = 0.0
		_publish_state()
	_poll_web_commands()
	if _stick_from_overlay.length() > 0.18:
		_player.call("set_touch_dir", _stick_from_overlay)
	_fit_camera()
	_apply_shake()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		_try_interact()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("secondary"):
		_try_secondary()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("action_1"):
		_try_action_1()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("action_2"):
		_try_action_2()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ENTER:
		_try_interact()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _teaser.visible or _transitioning or _micro != "" or _phase == Phase.SUMMARY:
			return
		_player.call("walk_to", get_global_mouse_position())


func _on_stick(dir: Vector2) -> void:
	_player.call("set_touch_dir", dir)


func _on_tap_world(screen_pos: Vector2) -> void:
	if _teaser.visible or _intro_open or _transitioning or _micro != "":
		return
	_walk_screen(screen_pos)


func _walk_screen(screen_pos: Vector2) -> void:
	var canvas := get_viewport().get_canvas_transform()
	var world: Vector2 = canvas.affine_inverse() * screen_pos
	var tapped := _station_at(world)
	if tapped != "" and tapped == _near:
		_try_interact()
		return
	_player.call("walk_to", world)


func _station_at(world: Vector2) -> String:
	var best := ""
	var best_d := REACH
	for id in _stations.keys():
		if not _station_on_floor(str(id)):
			continue
		var d: float = world.distance_to(_stations[id])
		if d < best_d:
			best_d = d
			best = str(id)
	return best


func _nearest_station() -> String:
	var best := ""
	var best_d := REACH
	for id in _stations.keys():
		if not _station_on_floor(str(id)):
			continue
		var reach := DOOR_REACH if DOORS.has(str(id)) else REACH
		var d: float = _player.global_position.distance_to(_stations[id])
		if d < reach and d < best_d:
			best_d = d
			best = str(id)
	return best


func _station_on_floor(id: String) -> bool:
	if STAIRS.has(id):
		return true
	if DOORS.has(id):
		return str(DOORS[id]["floor"]) == _floor
	if id.begins_with("trap_"):
		var trap_id := id.substr(5)
		return _traps.has(trap_id) and str(_traps[trap_id]["floor"]) == _floor
	if id.begins_with("keg_"):
		return id == "keg_" + _floor
	var pos: Vector2 = _stations[id]
	return absf(pos.y - FLOOR_Y[_floor]) < 40.0


func _refresh_keg_stations() -> void:
	for keg in _kegs:
		if is_instance_valid(keg) and str(keg.get("floor_id")) == _floor:
			_stations["keg_" + _floor] = Vector2(keg.position.x, FLOOR_Y[_floor])


func _refresh_stair_stations() -> void:
	for stair_id in STAIRS.keys():
		_stations[stair_id] = Vector2(STAIRS[stair_id]["x"], FLOOR_Y[_floor])


func _move_dir() -> Vector2:
	if _player == null:
		return Vector2.ZERO
	if _stick_from_overlay.length() > 0.18:
		return _stick_from_overlay
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")


func _nearest_ladder() -> String:
	var x := _player.global_position.x
	var best := ""
	var best_d := LADDER_GRAB
	for stair_id in STAIRS.keys():
		var d: float = absf(x - float(STAIRS[stair_id]["x"]))
		if d <= best_d:
			best_d = d
			best = str(stair_id)
	return best


func _floor_from_y(y: float) -> String:
	if y < 315.0:
		return "stage"
	if y < 555.0:
		return "taproom"
	return "cellar"


func _landing_floor(y: float) -> String:
	var best := "taproom"
	var best_d := 9999.0
	for floor_id in FLOORS:
		var d: float = absf(y - float(FLOOR_Y[floor_id]))
		if d < best_d:
			best_d = d
			best = str(floor_id)
	if best_d <= LADDER_LAND:
		return best
	return ""


func _can_climb_from(floor_id: String, going_up: bool) -> bool:
	if going_up:
		return floor_id != "stage"
	return floor_id != "cellar"


func _tick_ladder() -> void:
	if _player == null:
		return
	_player.set("climb_min", FLOOR_Y["stage"])
	_player.set("climb_max", FLOOR_Y["cellar"])
	if _transitioning or _teaser_open() or _micro != "" or _phase == Phase.SUMMARY:
		if bool(_player.get("on_ladder")):
			_dismount_ladder(_floor, 0.0)
		else:
			_player.set("floor_y", FLOOR_Y[_floor])
			_player.global_position.y = FLOOR_Y[_floor]
		return
	var climbing := bool(_player.get("on_ladder"))
	var dir := _move_dir()
	if climbing:
		_player.global_position.x = float(_player.get("ladder_x"))
		_floor = _floor_from_y(_player.global_position.y)
		var land := _landing_floor(_player.global_position.y)
		var at_top: bool = _player.global_position.y <= float(FLOOR_Y["stage"]) + 1.0
		var at_bot: bool = _player.global_position.y >= float(FLOOR_Y["cellar"]) - 1.0
		if land != "":
			_floor = land
			if absf(dir.x) > 0.35:
				_dismount_ladder(land, dir.x)
				return
			if (at_top and dir.y <= 0.08) or (at_bot and dir.y >= -0.08):
				_dismount_ladder(land, 0.0)
				return
			if (land == "stage" and dir.y < -0.2) or (land == "cellar" and dir.y > 0.2):
				_dismount_ladder(land, 0.0)
				return
		return
	_player.set("floor_y", FLOOR_Y[_floor])
	_player.global_position.y = FLOOR_Y[_floor]
	var ladder := _nearest_ladder()
	if ladder == "":
		return
	var want_up := dir.y < -0.35
	var want_down := dir.y > 0.35
	if want_up and _can_climb_from(_floor, true):
		_grab_ladder(ladder)
	elif want_down and _can_climb_from(_floor, false):
		_grab_ladder(ladder)


func _grab_ladder(stair_id: String) -> void:
	_ladder_id = stair_id
	var x: float = float(STAIRS[stair_id]["x"])
	_player.call("grab_ladder", x)
	_player.set("floor_y", FLOOR_Y[_floor])


func _dismount_ladder(floor_id: String, dir_x: float) -> void:
	_floor = floor_id
	var land_x := INF
	if absf(dir_x) > 0.2:
		land_x = _player.global_position.x + (18.0 if dir_x > 0.0 else -18.0)
	_player.call("leave_ladder", FLOOR_Y[floor_id], land_x)
	_ladder_id = ""
	_refresh_copy()


func _sync_floor() -> void:
	_tick_ladder()


func _tick_room_anim() -> void:
	var frame := int(_fx_t * 6.0) % 4
	var beat := 0.5 + 0.5 * sin(_fx_t * _band_bpm() * TAU / 60.0)
	for item in _anim_sprites:
		var sprite: Sprite2D = item["sprite"]
		if not is_instance_valid(sprite):
			continue
		match str(item["kind"]):
			"mash":
				sprite.texture = load("res://assets/sprites/props/mash_%d.png" % frame)
			"lantern":
				sprite.texture = load("res://assets/sprites/props/lantern_%d.png" % frame)
			"oven":
				sprite.texture = load("res://assets/sprites/props/oven_%d.png" % frame)
			"band":
				if _phase == Phase.NIGHT:
					sprite.position.y = 188.0 - beat * 6.0
			_:
				pass
	for rival in _rivals:
		if is_instance_valid(rival) and _phase == Phase.NIGHT:
			_maybe_bump(rival)
	for body in _crowd:
		if is_instance_valid(body) and _phase == Phase.NIGHT:
			body.position.y = float(body.get_meta("base_y")) - beat * 5.0


func _band_bpm() -> float:
	return float(BANDS[_band_i]["bpm"])


func _fit_camera() -> void:
	if _camera == null:
		return
	var view := get_viewport_rect().size
	if view.x < 2.0 or view.y < 2.0:
		return
	var fit := minf(view.x / BUILDING.x, view.y / BUILDING.y)
	if _fit_building_view(view):
		_camera.zoom = Vector2(fit, fit)
		_camera.position_smoothing_enabled = false
	else:
		# Stretch expand keeps a wide internal viewport on phones, so follow
		# the brewer and scale until one floor fills the portrait canvas.
		var z := view.x / 520.0
		_camera.zoom = Vector2(z, z)
		_camera.position_smoothing_enabled = true
	_follow_camera()


func _fit_building_view(view: Vector2) -> bool:
	return view.x / maxf(view.y, 1.0) >= 1.2


func _follow_camera() -> void:
	if _camera == null:
		return
	var view := get_viewport_rect().size
	if _fit_building_view(view):
		_camera.limit_left = 0
		_camera.limit_top = 0
		_camera.limit_right = int(BUILDING.x)
		_camera.limit_bottom = int(BUILDING.y)
		# Keep the cutaway centered by parking the camera on the building middle.
		_camera.position = BUILDING * 0.5 - _player.global_position
	else:
		_camera.limit_left = 0
		_camera.limit_top = 0
		_camera.limit_right = int(BUILDING.x)
		_camera.limit_bottom = int(BUILDING.y)
		_camera.position = Vector2(0, -36)


func _apply_shake() -> void:
	if _camera == null:
		return
	if _shake > 0.0:
		_camera.offset = Vector2(randf_range(-5.0, 5.0), randf_range(-4.0, 4.0))
	else:
		_camera.offset = Vector2.ZERO


func _maybe_collapse_for_door() -> void:
	if _intro_open or _transitioning:
		return
	if DOORS.has(_near):
		if not _door_dialog_armed:
			_dialog_collapsed = true
			_door_dialog_armed = true
	else:
		_door_dialog_armed = false


func _try_up_door() -> void:
	if _transitioning or _door_grace > 0.0 or _teaser_open() or _intro_open or _micro != "":
		return
	if bool(_player.get("on_ladder")):
		return
	if not DOORS.has(_near):
		return
	var dir := _move_dir()
	if dir.y >= -0.45:
		return
	var door: Dictionary = DOORS[_near]
	if _player.global_position.distance_to(door["pos"]) <= DOOR_REACH:
		_door_flash = 0.18
		_begin_transition(_near)


func _try_interact() -> void:
	if _transitioning:
		return
	if _teaser.visible and not _overlay_owns_ui:
		return
	if _overlay_owns_ui and _teaser_open():
		return
	if _phase == Phase.SUMMARY:
		_play_again()
		return
	if _micro != "":
		_micro_action("a")
		return
	if _intro_open:
		_intro_open = false
		_refresh_dialog()
		_publish_state()
		return
	if _near == "":
		_dialog_mode = "hint"
		_refresh_dialog()
		return
	if DOORS.has(_near):
		_begin_transition(_near)
		return
	_player.call("react")
	match _near:
		"brew":
			_use_brew_station()
		"pizza":
			_cycle_pizza()
		"band":
			_cycle_band()
		"doors":
			_open_night()
		"tap":
			if _holding_pint:
				_banner_text = "Slide the pint with B"
				_banner_t = 0.8
			else:
				_start_micro("pour")
		"oven":
			_start_micro("pizza")
		"sound":
			_start_micro("sound")
		"trap_keg", "trap_flour", "trap_sandbag":
			_drop_trap(_near.substr(5))
		_:
			pass
	_refresh_copy()
	_refresh_dialog()
	_publish_state()


func _try_secondary() -> void:
	if _transitioning or _teaser_open() or _intro_open or _phase == Phase.SUMMARY:
		return
	if _micro != "":
		_micro_action("b")
		return
	if _holding_pint:
		_slide_pint()
		return
	var keg := _nearby_keg()
	if keg:
		_kick_keg(keg)
		return
	if _near.begins_with("trap_"):
		_drop_trap(_near.substr(5))
		_refresh_copy()
		_refresh_dialog()
		_publish_state()
		return
	_player.call("dash")
	_banner_text = "Juke!"
	_banner_t = 0.35


func _try_action_1() -> void:
	if _teaser_open() or _transitioning:
		return
	if _micro != "":
		_micro_action("1")
		return
	if _dialog_open and _dialog_mode != "micro":
		_toggle_dialog()
		return
	_check_batch()


func _try_action_2() -> void:
	if _teaser_open() or _transitioning or _phase == Phase.SUMMARY:
		return
	if _micro != "":
		_micro_action("2")
		return
	if _phase == Phase.DAY:
		_open_night()
		_refresh_copy()
		_refresh_dialog()
		_publish_state()
		return
	var keg := _nearby_keg()
	if keg:
		_kick_keg(keg)
		return
	_house_encore()


func _nearby_keg() -> Node2D:
	for keg in _kegs:
		if not is_instance_valid(keg):
			continue
		if str(keg.get("floor_id")) != _floor:
			continue
		if _player.global_position.distance_to(keg.position) <= 56.0:
			return keg
	return null


func _kick_keg(keg: Node2D) -> void:
	var dir := 1.0 if _player.global_position.x <= keg.position.x else -1.0
	if absf(_player.facing.x) > 0.2:
		dir = 1.0 if _player.facing.x >= 0.0 else -1.0
	keg.call("kick", dir)
	_player.call("react")
	_banner_text = "Keg kick!"
	_banner_t = 0.45
	_publish_state()


func _tick_kegs(_delta: float) -> void:
	for keg in _kegs:
		if not is_instance_valid(keg) or not bool(keg.get("rolling")):
			continue
		if str(keg.get("floor_id")) != _floor and absf(keg.position.y - FLOOR_Y[_floor]) > 20.0:
			pass
		for rival in _rivals:
			if keg.call("try_hit", rival):
				_bonk_rival(rival, "KEG!")


func _tick_rivals() -> void:
	if _phase != Phase.NIGHT:
		return
	for rival in _rivals:
		if not is_instance_valid(rival):
			continue
		var same := absf(rival.position.y - FLOOR_Y[_floor]) < 30.0
		rival.call("spot", _player.global_position, same)


func _bonk_rival(rival: Node2D, banner: String) -> void:
	if rival.get("stunned") > 0.0:
		return
	rival.call("bonk")
	_stars(rival.position + Vector2(0, -36))
	_bonks += 1
	_cash += 12
	_hitstop = 0.08
	_shake = 0.22
	_banner_text = banner
	_banner_t = 0.9


func _check_batch() -> void:
	var stars := "★".repeat(_keg_stars) if _keg_stars > 0 else "no stars yet"
	_banner_text = "%s · %s · Keg %d" % [BREWS[_brew], stars, _keg_stock]
	_banner_t = 1.6
	_dialog_mode = "hint"
	_dialog_text = "Active brew is %s with %d pints charged. Mash the copper tun to fill a fresh keg." % [BREWS[_brew], _keg_stock]
	_refresh_dialog()
	_publish_state()


func _house_encore() -> void:
	if _phase != Phase.NIGHT:
		return
	_vibe_rush_t = VIBE_RUSH_SECONDS
	_vibe = minf(1.0, _vibe + 0.22)
	_spawn_fx("notes", Vector2(640, 160), GOLD)
	_banner_text = "House Encore!"
	_banner_t = 1.2
	_order_kind = "beer"
	_order_t = 14.0
	_publish_state()


func _use_brew_station() -> void:
	if _phase == Phase.DAY:
		_cycle_brew()
	_start_micro("mash")


func _cycle_brew() -> void:
	if _phase != Phase.DAY:
		return
	_brew = (_brew + 1) % BREWS.size() if _picked_brew else _brew
	_picked_brew = true
	_burst(_stations["brew"], GOLD)


func _cycle_pizza() -> void:
	if _phase != Phase.DAY:
		return
	_pizza = (_pizza + 1) % PIZZAS.size() if _picked_pizza else _pizza
	_picked_pizza = true
	_burst(_stations["pizza"], PEACH)


func _cycle_band() -> void:
	if _phase != Phase.DAY:
		return
	_band_i = (_band_i + 1) % BANDS.size() if _picked_band else _band_i
	_picked_band = true
	_burst(_stations["band"], GOLD)


func _open_night() -> void:
	if _phase != Phase.DAY:
		return
	_picked_brew = true
	_picked_pizza = true
	_picked_band = true
	_phase = Phase.NIGHT
	_night_t = NIGHT_SECONDS
	_cash = 0
	_orders = 0
	_bonks = 0
	_combo = 0
	_vibe = 0.12
	_golden = 0.0
	_order_kind = ""
	_spawn_t = 1.2
	_pairing_t = 0.0
	_vibe_rush_t = 0.0
	_beer_orders = 0
	if _keg_stock <= 0:
		_keg_stock = 2
		_keg_stars = maxi(_keg_stars, 1)
	_spawn_night_cast()
	_banner_text = "Night Service · %s" % BREWS[_brew]
	_banner_t = 1.6
	_sync_input_lock()


func _spawn_night_cast() -> void:
	_clear_night_cast()
	var inspector := Node2D.new()
	inspector.set_script(RivalScript)
	add_child(inspector)
	inspector.call("setup", "inspector", FLOOR_Y["taproom"], 150.0, 1120.0, 1.0)
	_rivals.append(inspector)
	var rival := Node2D.new()
	rival.set_script(RivalScript)
	add_child(rival)
	rival.call("setup", "rival", FLOOR_Y["cellar"], 160.0, 1100.0, -1.0)
	_rivals.append(rival)
	for i in 8:
		var patron := Sprite2D.new()
		patron.texture = load("res://assets/sprites/props/patron_%d.png" % (i % 2))
		patron.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		patron.scale = Vector2(1.6, 1.6)
		var floor_id := "taproom" if i < 5 else "stage"
		var x := 220.0 + float(i) * 90.0
		patron.position = Vector2(x, FLOOR_Y[floor_id] - 8.0)
		patron.set_meta("base_y", patron.position.y)
		_world.add_child(patron)
		_crowd.append(patron)


func _clear_night_cast() -> void:
	for rival in _rivals:
		if is_instance_valid(rival):
			rival.queue_free()
	_rivals.clear()
	for body in _crowd:
		if is_instance_valid(body):
			body.queue_free()
	_crowd.clear()


func _tick_night(delta: float) -> void:
	if _phase != Phase.NIGHT:
		return
	_night_t -= delta
	_golden = maxf(0.0, _golden - delta)
	if _order_kind != "":
		_order_t -= delta
		if _order_t <= 0.0:
			_order_kind = ""
			_combo = 0
	_spawn_t -= delta
	if _order_kind == "" and _spawn_t <= 0.0:
		_spawn_order()
	if _night_t <= 0.0:
		_end_night()


func _spawn_order() -> void:
	var roll := int(_fx_t * 5.0) % 5
	if _vibe_rush_t > 0.0 or roll <= 2:
		_order_kind = "beer"
	elif roll == 3:
		_order_kind = "pizza"
	else:
		_order_kind = "sound"
	_order_t = 16.0
	_spawn_t = 2.6 if _order_kind == "beer" else 3.6
	_banner_text = _order_banner()
	_banner_t = 1.2


func _order_banner() -> String:
	match _order_kind:
		"beer":
			return "Pint up! %s" % BREWS[_brew]
		"pizza":
			return "Pair a pie!"
		"sound":
			return "Encore cue!"
		_:
			return ""


func _start_micro(kind: String) -> void:
	if kind != "mash" and _phase != Phase.NIGHT:
		_dialog_mode = "station"
		return
	if kind == "mash" and _phase == Phase.SUMMARY:
		return
	if kind == "pour" and _holding_pint:
		_banner_text = "Slide the pint with B"
		_banner_t = 0.8
		return
	_micro = kind
	_micro_t = 0.0
	_pour_fill = 0.0
	_mash_temp = 0.18
	_mash_stir = 0
	_mash_last = 0
	_hop_needle = 0.0
	_foam = 0.08
	_tilt = 0.0
	_peel = 0.5
	_hotspot = 0.5
	_pizza_in_zone = 0.0
	_sound_i = 0
	_sound_seq = _roll_sound_seq()
	_micro_banner = ""
	_sync_input_lock()


func _roll_sound_seq() -> Array:
	var keys := ["a", "b", "1", "2"]
	var seq: Array = []
	var last := ""
	for _i in 3:
		var pick: String = keys[randi() % keys.size()]
		if pick == last:
			pick = keys[(keys.find(pick) + 1) % keys.size()]
		seq.append(pick)
		last = pick
	return seq


func _tick_micro(delta: float) -> void:
	if _micro == "":
		return
	if _demo_freeze:
		if not _overlay_owns_ui and _micro_label:
			_micro_label.text = _micro_copy()
		return
	_micro_t += delta
	var dir := _move_dir()
	if _micro == "mash":
		_mash_temp = maxf(0.0, _mash_temp - delta * 0.16)
		if Input.is_action_just_pressed("move_left"):
			_stir_mash(-1)
		elif Input.is_action_just_pressed("move_right"):
			_stir_mash(1)
		elif dir.x < -0.55 and _mash_last != -1:
			_stir_mash(-1)
		elif dir.x > 0.55 and _mash_last != 1:
			_stir_mash(1)
		elif absf(dir.x) < 0.25:
			_mash_last = 0
		_hop_needle = 0.5 + 0.5 * sin(_micro_t * 4.2)
		if _micro_t >= 4.4:
			_finish_micro(_mash_temp >= 0.55)
	elif _micro == "pour":
		if _holding_e:
			_pour_fill = minf(1.0, _pour_fill + delta / POUR_SECONDS)
			_foam = minf(1.0, _foam + delta * (0.42 + absf(_tilt) * 0.2))
			_tilt = move_toward(_tilt, 0.0, delta * 0.7)
		if Input.is_action_just_pressed("move_left") or Input.is_action_just_pressed("move_right"):
			_settle_foam()
		if _pour_fill >= 0.995:
			_resolve_pour()
		elif _pour_fill > 0.08 and not _holding_e and not _micro_hold:
			_resolve_pour()
		elif _micro_t >= POUR_SECONDS + 2.4 and not _holding_e and not _micro_hold:
			_resolve_pour()
	elif _micro == "pizza":
		_hotspot = 0.5 + 0.32 * sin(_micro_t * 2.4)
		_peel = clampf(_peel + dir.x * delta * 0.85, 0.08, 0.92)
		if absf(_peel - _hotspot) <= 0.16:
			_pizza_in_zone += delta
		if _micro_t >= 4.2:
			_finish_micro(_pizza_in_zone >= 1.35)
	elif _micro == "sound":
		if _micro_t >= 4.6:
			_finish_micro(false)
	if not _overlay_owns_ui and _micro_label:
		_micro_label.text = _micro_copy()


func _stir_mash(side: int) -> void:
	if _mash_last == side:
		return
	_mash_last = side
	_mash_stir += 1
	_mash_temp = minf(1.0, _mash_temp + 0.11)
	_player.call("react")


func _settle_foam() -> void:
	_tilt = 1.0 if _move_dir().x >= 0.0 else -1.0
	_foam = maxf(0.0, _foam - 0.16)
	_player.call("react")


func _micro_action(button: String) -> void:
	if _micro == "pour":
		if button == "b" or button == "left" or button == "right":
			_settle_foam()
		return
	if _micro == "pizza":
		if button == "a":
			var sweet := _pizza_in_zone >= 1.35 and _micro_t >= 1.6
			_finish_micro(sweet)
		return
	if _micro == "sound":
		if _sound_i >= _sound_seq.size():
			return
		if button == str(_sound_seq[_sound_i]):
			_sound_i += 1
			_player.call("react")
			if _sound_i >= _sound_seq.size():
				_finish_micro(true)
		else:
			_finish_micro(false)
		return
	if _micro == "mash":
		if button == "a":
			if _mash_temp < 0.55:
				return
			var hop_hot := _hop_needle >= 0.42 and _hop_needle <= 0.62
			var sweet := _mash_temp >= 0.62 and hop_hot
			_finish_micro(sweet or _mash_temp >= 0.78)


func _resolve_pour() -> void:
	var fill_ok := _pour_fill >= 0.72 and _pour_fill <= 0.94
	var foam_ok := _foam <= 0.34
	_finish_micro(fill_ok and foam_ok)
	if fill_ok and foam_ok:
		_micro_banner = "PERFECT!"


func _finish_micro(success: bool) -> void:
	var kind := _micro
	_micro = ""
	_pour_fill = 0.0
	_micro_hold = false
	_sync_input_lock()
	if not success:
		_combo = 0
		_banner_text = "Missed it"
		_banner_t = 0.8
		return
	if kind == "mash":
		_charge_keg()
		return
	if kind == "pour":
		_holding_pint = true
		_player.set("holding_pint", true)
		_banner_text = "PERFECT!" if _foam <= 0.22 else "Pint up! Slide with B"
		_banner_t = 1.1
		_perfect(_player.global_position)
		_spawn_fx("foam", _player.global_position + Vector2(0, -18), CHALK)
		return
	if kind == "pizza":
		_pairing_t = PAIRING_SECONDS
		_cash += PIZZA_PAY
		_orders += 1
		_combo += 1
		_spawn_fx("steam_pop", _stations["oven"], Color("E89430"))
		_banner_text = "Pairing 1.5x!"
		_banner_t = 1.1
		if _order_kind == "pizza":
			_order_kind = ""
		return
	if kind == "sound":
		_vibe_rush_t = VIBE_RUSH_SECONDS
		_cash += SOUND_PAY
		_orders += 1
		_combo += 1
		_vibe = minf(1.0, _vibe + 0.2)
		_spawn_fx("notes", _stations["sound"], GOLD)
		_banner_text = "Vibe Rush!"
		_banner_t = 1.1
		if _order_kind == "sound":
			_order_kind = ""
		return
	var pay := BEER_PAY + _keg_stars * 4 + _combo * 2
	if _keg_stock > 0:
		_keg_stock -= 1
	else:
		pay = int(pay * 0.55)
	if _pairing_t > 0.0:
		pay = int(round(float(pay) * PAIRING_MULT))
	if _vibe_rush_t > 0.0:
		pay += 8
	var synergy := _synergy_hit(kind)
	if synergy:
		pay = int(pay * 1.25)
		_vibe = minf(1.0, _vibe + 0.18)
	else:
		_vibe = minf(1.0, _vibe + 0.08)
	if _vibe >= 1.0:
		_golden = 8.0
		_vibe = 0.35
		_banner_text = "Golden Hour!"
		_banner_t = 1.4
	if _golden > 0.0:
		pay *= 2
	_cash += pay
	_orders += 1
	_beer_orders += 1
	_combo += 1
	if _order_kind != "":
		_order_kind = ""
	_spawn_fx("foam", _player.global_position + Vector2(0, -18), CHALK)
	_perfect(_player.global_position)
	_burst(_player.global_position, GOLD)


func _charge_keg() -> void:
	var stars := 1
	if _mash_stir >= 8 and _mash_temp >= 0.78:
		stars = 3
	elif _mash_stir >= 5 and _mash_temp >= 0.62:
		stars = 2
	_keg_stars = stars
	_keg_stock = mini(6, _keg_stock + 3)
	_picked_brew = true
	_cash += MASH_PAY + stars * 2
	_spawn_fx("foam", _stations["brew"] + Vector2(0, -24), GOLD)
	_perfect(_stations["brew"])
	_banner_text = "%s  %s" % [BREWS[_brew], "★".repeat(stars)]
	_banner_t = 1.3


func _synergy_hit(kind: String) -> bool:
	var band: Dictionary = BANDS[_band_i]
	if kind == "pour":
		return _brew == int(band["brew"]) or _brew == 3
	if kind == "pizza":
		return _pizza == int(band["pizza"])
	return true


func _micro_copy() -> String:
	if _micro == "pour":
		return "HOLD A + TAP B   fill %d%%  foam %d%%" % [int(_pour_fill * 100.0), int(_foam * 100.0)]
	if _micro == "pizza":
		return "A/D keep the peel in the flame, then A flick"
	if _micro == "mash":
		return "A/D STIR  %d%%   then A in the hop gold" % int(_mash_temp * 100.0)
	if _micro == "sound":
		return "Encore: %s" % _sound_prompt()
	return ""


func _sound_prompt() -> String:
	var bits: PackedStringArray = []
	for i in _sound_seq.size():
		var token := str(_sound_seq[i]).to_upper()
		if i < _sound_i:
			bits.append("·")
		elif i == _sound_i:
			bits.append("[%s]" % token)
		else:
			bits.append(token)
	return " → ".join(bits)


func _slide_pint() -> void:
	if not _holding_pint or _sliding_pint:
		return
	_holding_pint = false
	_player.set("holding_pint", false)
	_sliding_pint = true
	_pint_dir = 1.0 if _player.facing.x >= 0.0 else -1.0
	_pint_x = _player.global_position.x + _pint_dir * 18.0
	if _pint_sprite == null or not is_instance_valid(_pint_sprite):
		_pint_sprite = Sprite2D.new()
		_pint_sprite.texture = load("res://assets/sprites/props/pint.png")
		_pint_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_pint_sprite.scale = Vector2(1.8, 1.8)
		_pint_sprite.z_index = 9
		add_child(_pint_sprite)
	_pint_sprite.visible = true
	_pint_sprite.position = Vector2(_pint_x, FLOOR_Y[_floor] - 18.0)
	_player.call("react")
	_banner_text = "Slide!"
	_banner_t = 0.4
	_publish_state()


func _tick_pint(delta: float) -> void:
	if not _sliding_pint:
		if _pint_sprite and is_instance_valid(_pint_sprite):
			_pint_sprite.visible = false
		return
	_pint_x += _pint_dir * 520.0 * delta
	if _pint_sprite and is_instance_valid(_pint_sprite):
		_pint_sprite.position = Vector2(_pint_x, FLOOR_Y["taproom"] - 18.0)
		_pint_sprite.rotation += _pint_dir * delta * 8.0
	var served := false
	for body in _crowd:
		if not is_instance_valid(body):
			continue
		if absf(body.position.y - FLOOR_Y["taproom"]) > 28.0:
			continue
		if absf(body.position.x - _pint_x) <= 28.0:
			served = true
			_burst(body.position + Vector2(0, -16), CHALK)
			break
	if served:
		_sliding_pint = false
		if _pint_sprite:
			_pint_sprite.visible = false
		_serve_pint()
		return
	if _pint_x < 80.0 or _pint_x > 1200.0:
		_sliding_pint = false
		if _pint_sprite:
			_pint_sprite.visible = false
		_combo = 0
		_banner_text = "Pint spilled"
		_banner_t = 0.8


func _serve_pint() -> void:
	var pay := BEER_PAY + _keg_stars * 4 + _combo * 2
	if _keg_stock > 0:
		_keg_stock -= 1
	else:
		pay = int(pay * 0.55)
	if _pairing_t > 0.0:
		pay = int(round(float(pay) * PAIRING_MULT))
	if _vibe_rush_t > 0.0:
		pay += 8
	if _synergy_hit("pour"):
		pay = int(pay * 1.25)
		_vibe = minf(1.0, _vibe + 0.18)
	else:
		_vibe = minf(1.0, _vibe + 0.08)
	if _vibe >= 1.0:
		_golden = 8.0
		_vibe = 0.35
		_banner_text = "Golden Hour!"
		_banner_t = 1.4
	if _golden > 0.0:
		pay *= 2
	_cash += pay
	_orders += 1
	_beer_orders += 1
	_combo += 1
	if _order_kind != "":
		_order_kind = ""
	_spawn_fx("foam", Vector2(_pint_x, FLOOR_Y["taproom"] - 18.0), CHALK)
	_perfect(Vector2(_pint_x, FLOOR_Y["taproom"]))
	_banner_text = "Cheers! +$%d" % pay
	_banner_t = 1.0
	_publish_state()


func _refresh_prompt() -> void:
	_prompt = ""
	if _teaser_open() or _transitioning or _phase == Phase.SUMMARY:
		return
	if _micro == "mash":
		_prompt = "A/D STIR"
		return
	if _micro == "pour":
		_prompt = "HOLD A + TAP B"
		return
	if _micro == "pizza":
		_prompt = "A/D PEEL"
		return
	if _micro == "sound":
		_prompt = _sound_prompt()
		return
	if bool(_player.get("on_ladder")):
		_prompt = "A/D DISMOUNT"
		return
	if _holding_pint:
		_prompt = "B SLIDE PINT"
		return
	if _nearest_ladder() != "":
		_prompt = "↑↓ LADDER"
		return
	if DOORS.has(_near):
		_prompt = "↑ DOOR"
		return
	if _nearby_keg():
		_prompt = "B KICK KEG"
		return
	if _near.begins_with("trap_"):
		_prompt = "B DROP TRAP"
		return
	if _near == "tap" and _phase == Phase.NIGHT:
		_prompt = "A POUR"
		return
	if _near == "brew":
		_prompt = "A MASH"
		return
	if _near == "oven" and _phase == Phase.NIGHT:
		_prompt = "A PEEL"
		return
	if _near == "sound" and _phase == Phase.NIGHT:
		_prompt = "A ENCORE"
		return
	if _near != "":
		_prompt = "A USE"


func _drop_trap(id: String) -> void:
	if _phase != Phase.NIGHT or not _traps.has(id):
		return
	var trap: Dictionary = _traps[id]
	if str(trap["floor"]) != _floor:
		return
	trap["drop"] = 0.45
	trap["armed"] = false
	_traps[id] = trap
	var hit := false
	for rival in _rivals:
		if not is_instance_valid(rival):
			continue
		if absf(rival.position.x - float(trap["pos"].x)) < 46.0 and absf(rival.position.y - FLOOR_Y[_floor]) < 30.0:
			_bonk_rival(rival, "BONK!")
			hit = true
	if hit:
		_banner_text = "BONK!"
		_banner_t = 0.9
	else:
		_banner_text = "Trap dropped"
		_banner_t = 0.6


func _tick_traps(delta: float) -> void:
	for id in _traps.keys():
		var trap: Dictionary = _traps[id]
		var sprite: Sprite2D = trap["sprite"]
		if float(trap["drop"]) > 0.0:
			trap["drop"] = float(trap["drop"]) - delta
			if is_instance_valid(sprite):
				sprite.position.y += 220.0 * delta
			if float(trap["drop"]) <= 0.0:
				trap["drop"] = 0.0
				trap["armed"] = true
				if is_instance_valid(sprite):
					sprite.position = trap["pos"]
		_traps[id] = trap


func _maybe_bump(rival: Node2D) -> void:
	if _stun_grace > 0.0 or _micro != "" or _transitioning:
		return
	if rival.get("stunned") > 0.0:
		return
	if _player.global_position.distance_to(rival.position) < 28.0:
		_player.call("stun", 0.85)
		_combo = 0
		_stun_grace = 1.1
		_banner_text = "Bumped!"
		_banner_t = 0.7


func _end_night() -> void:
	_phase = Phase.SUMMARY
	_micro = ""
	_holding_pint = false
	_sliding_pint = false
	_player.set("holding_pint", false)
	_order_kind = ""
	_clear_night_cast()
	_sync_input_lock()
	_refresh_copy()
	_refresh_dialog()


func _play_again() -> void:
	_phase = Phase.DAY
	_night_t = 0.0
	_micro = ""
	_order_kind = ""
	_dialog_collapsed = false
	_intro_open = false
	_floor = "taproom"
	_keg_stock = 0
	_keg_stars = 0
	_pairing_t = 0.0
	_vibe_rush_t = 0.0
	_beer_orders = 0
	_player.position = Vector2(640, FLOOR_Y["taproom"])
	_player.call("halt")
	_player.call("leave_ladder", FLOOR_Y["taproom"])
	_holding_pint = false
	_player.set("holding_pint", false)
	_sliding_pint = false
	_spawn_loose_kegs()
	_sync_input_lock()
	_refresh_copy()
	_refresh_dialog()
	_publish_state()


func _begin_transition(door_id: String) -> void:
	if _transitioning or not DOORS.has(door_id):
		return
	var door: Dictionary = DOORS[door_id]
	if str(door["floor"]) != _floor:
		return
	_pending_door = door_id
	_transitioning = true
	_fade_phase = 1
	_fade_t = 0.0
	_banner_text = "OPEN!"
	_banner_t = 0.28
	_shake = 0.12
	_player.call("halt")
	_sync_input_lock()
	_publish_state()


func _tick_transition(delta: float) -> void:
	if not _transitioning:
		_fade.set("amount", 0.0)
		return
	_fade_t += delta
	if _fade_phase == 1:
		_fade.set("amount", clampf(_fade_t / FADE_TIME, 0.0, 1.0))
		if _fade_t >= FADE_TIME:
			_finish_transition_swap()
			_fade_phase = 2
			_fade_t = 0.0
	elif _fade_phase == 2:
		_fade.set("amount", 1.0 - clampf(_fade_t / FADE_TIME, 0.0, 1.0))
		if _fade_t >= FADE_TIME:
			_transitioning = false
			_fade_phase = 0
			_pending_door = ""
			_fade.set("amount", 0.0)
			_door_grace = 0.42
			_sync_input_lock()


func _finish_transition_swap() -> void:
	var door: Dictionary = DOORS[_pending_door]
	var dest := str(door["to"])
	var back := str(door["back"])
	var arrival: Dictionary = DOORS[back]
	_floor = dest
	_player.position = arrival["pos"] + Vector2(36, 0)
	_player.call("halt")
	_player.call("face", Vector2.RIGHT)
	_stun_grace = 0.95
	_door_flash = 0.22
	_sync_floor()
	_banner_text = str(FLOOR_LABEL[dest])
	_banner_t = 1.2
	_near = back
	_refresh_copy()
	_publish_state()


func _teaser_open() -> bool:
	if _overlay_owns_ui:
		return _teaser_wanted
	return _teaser != null and _teaser.visible


func _fit_teaser() -> void:
	if _teaser == null or _overlay_owns_ui:
		return
	var view := get_viewport_rect().size
	var width := clampf(view.x - 36.0, 300.0, 520.0)
	_teaser.custom_minimum_size = Vector2(width, 0)
	var height := maxf(_teaser.get_combined_minimum_size().y, 1.0)
	_teaser.set_anchors_preset(Control.PRESET_CENTER)
	_teaser.offset_left = -width * 0.5
	_teaser.offset_right = width * 0.5
	_teaser.offset_top = -height * 0.5
	_teaser.offset_bottom = height * 0.5


func _fit_dialog() -> void:
	if _dialog_root == null or _overlay_owns_ui:
		return
	var view := get_viewport_rect().size
	_dialog_body.size = Vector2(maxf(view.x - 80.0, 240.0), 120)
	_dialog_arrow.position.x = view.x - 64.0
	_dialog_toggle.position.x = view.x - 120.0
	_full_game_btn.position.x = view.x - 216.0
	_objective_pill.size.x = minf(320.0, view.x - 400.0)
	_room_pill.position.x = 16.0 + _objective_pill.size.x + 12.0
	_banner.size.x = minf(360.0, view.x - 48.0)
	_banner.position.x = (view.x - _banner.size.x) * 0.5


func _sync_input_lock() -> void:
	_player.set("input_locked", _teaser_open() or _transitioning or _micro != "" or _phase == Phase.SUMMARY)


func _open_teaser() -> void:
	if _micro != "":
		return
	_intro_open = false
	_teaser_wanted = true
	_teaser.call("open_card")
	if _overlay_owns_ui:
		_teaser.visible = false
	else:
		call_deferred("_fit_teaser")
	_sync_input_lock()
	_publish_state()


func _on_teaser_dismissed() -> void:
	_teaser_wanted = false
	_sync_input_lock()
	_publish_state()


func _toggle_dialog() -> void:
	_dialog_collapsed = not _dialog_collapsed
	_refresh_dialog()
	_publish_state()


func _refresh_copy() -> void:
	if _objective_pill:
		_objective_pill.text = _objective_text()
	if _room_pill:
		_room_pill.text = str(FLOOR_LABEL.get(_floor, "Taproom"))


func _objective_text() -> String:
	if _phase == Phase.NIGHT:
		var secs := int(ceil(_night_t))
		return "Night · %d:%02d · $%d" % [secs / 60, secs % 60, _cash]
	if _phase == Phase.SUMMARY:
		return "Closed · $%d" % _cash
	return "Day Prep · Brew First"


func _brew_hud() -> String:
	var stars := "★".repeat(_keg_stars) if _keg_stars > 0 else "☆"
	return "%s %s · Keg %d" % [BREWS[_brew].split(" ")[-1], stars, _keg_stock]


func _target_station() -> String:
	if _phase == Phase.DAY:
		if not _picked_brew or _keg_stock <= 0:
			return "brew" if _floor == "cellar" else _route_toward("cellar")
		if not _picked_pizza:
			return "pizza" if _floor == "taproom" else _route_toward("taproom")
		if not _picked_band:
			return "band" if _floor == "stage" else _route_toward("stage")
		return "doors" if _floor == "taproom" else _route_toward("taproom")
	if _phase == Phase.NIGHT:
		if _keg_stock <= 0:
			return "brew" if _floor == "cellar" else _route_toward("cellar")
		if _order_kind == "beer" or _order_kind == "":
			return "tap" if _floor == "taproom" else _route_toward("taproom")
		if _order_kind == "pizza":
			return "oven" if _floor == "taproom" else _route_toward("taproom")
		if _order_kind == "sound":
			return "sound" if _floor == "stage" else _route_toward("stage")
	return ""


func _route_toward(dest: String) -> String:
	for door_id in DOORS.keys():
		var info: Dictionary = DOORS[door_id]
		if str(info["floor"]) == _floor and str(info["to"]) == dest:
			return str(door_id)
	return "stair_left"


func _refresh_station_cues() -> void:
	var target := _target_station()
	for id in _badges.keys():
		_badges[id].call("set_state", str(id) == target, str(id) == _near)
	if _touch:
		_touch.call("set_ready", _near != "" and not _teaser_open() and not _transitioning)


func _speaker_for(id: String) -> String:
	match id:
		"brew":
			return "BREWHOUSE"
		"pizza", "oven":
			return "PIZZA OVEN"
		"band":
			return "STAGE"
		"tap":
			return "TAPROOM"
		"sound":
			return "SOUND BOOTH"
		"doors":
			return "FRONT DOOR"
		_:
			if id.begins_with("keg_"):
				return "LOOSE KEG"
			if DOORS.has(id):
				return str(DOORS[id]["caption"]).to_upper()
			if STAIRS.has(id):
				return "STAIRS"
			if id.begins_with("trap_"):
				return "DROP TRAP"
			return "BREWERY"


func _refresh_dialog() -> void:
	if _teaser_open() and not _overlay_owns_ui:
		_dialog_open = false
		_dialog_root.visible = false
		return
	if _phase == Phase.SUMMARY:
		_dialog_open = true
		_dialog_mode = "summary"
		_dialog_speaker = "LAST CALL"
		_dialog_text = _summary_text()
		_dialog_action_label = "Next Night"
	elif _micro != "":
		_dialog_open = true
		_dialog_mode = "micro"
		_dialog_speaker = _speaker_for("brew" if _micro == "mash" else ("tap" if _micro == "pour" else ("oven" if _micro == "pizza" else "sound")))
		_dialog_text = _micro_copy()
		_dialog_action_label = "Hold A" if _micro == "pour" else ("Stir" if _micro == "mash" else "Play")
	elif _intro_open:
		_dialog_open = true
		_dialog_mode = "intro"
		_dialog_speaker = "BREWERY"
		_dialog_text = "Mash a flagship keg in the cellar, then open for night pours. Pizza and the band boost the beer."
		_dialog_action_label = "Let's open"
	elif _near != "":
		_dialog_open = true
		_dialog_mode = "station"
		_dialog_speaker = _speaker_for(_near)
		_fill_station_dialog(_near)
	elif _dialog_mode == "hint":
		_dialog_open = true
		_dialog_speaker = "BREWERY"
		_dialog_text = "WASD walk and climb. Up enters doors. A brews and pours. B slides pints and kicks kegs."
		_dialog_action_label = "Got it"
	else:
		_dialog_open = false
		_dialog_mode = "idle"
		_dialog_speaker = "BREWERY"
		_dialog_text = ""
		_dialog_action_label = ""

	if _overlay_owns_ui:
		return
	_dialog_root.visible = _dialog_open
	_dialog_name.text = _dialog_speaker
	_dialog_body.text = _dialog_text
	_dialog_action.text = _dialog_action_label if _dialog_action_label != "" else "Continue"
	_dialog_action.visible = (not _dialog_collapsed) and (_dialog_action_label != "" or _dialog_mode == "hint" or _dialog_mode == "intro")
	_dialog_body.visible = not _dialog_collapsed
	_dialog_hint.visible = not _dialog_collapsed
	_dialog_arrow.visible = not _dialog_collapsed
	_dialog_toggle.text = "Show" if _dialog_collapsed else "Hide"
	_dialog_toggle.visible = _dialog_open
	_micro_panel.visible = _micro != ""
	_summary_panel.visible = _phase == Phase.SUMMARY
	if _summary_label:
		_summary_label.text = _summary_text()


func _summary_text() -> String:
	var rating := "House favorite" if _beer_orders >= 6 and _keg_stars >= 2 else ("Solid night" if _beer_orders >= 3 else "Quiet room")
	return "Cash $%d  ·  Pints %d  ·  Orders %d  ·  Bonks %d  ·  %s" % [_cash, _beer_orders, _orders, _bonks, rating]


func _synergy_ready() -> bool:
	var band: Dictionary = BANDS[_band_i]
	return _brew == int(band["brew"]) and _pizza == int(band["pizza"])


func _fill_station_dialog(id: String) -> void:
	if DOORS.has(id):
		_dialog_text = "Press Up to duck through the warp door."
		_dialog_action_label = "Enter"
		return
	if STAIRS.has(id):
		_dialog_text = "Hold Up or Down near the ladder to snap on and climb. Left or Right steps off at a floor."
		_dialog_action_label = ""
		return
	if id.begins_with("trap_"):
		_dialog_text = "Wait until a rival walks underneath, then drop it with B."
		_dialog_action_label = "Drop"
		return
	if id.begins_with("keg_"):
		_dialog_text = "A loose oak keg. Press B to kick it down the hall."
		_dialog_action_label = ""
		return
	match id:
		"brew":
			_dialog_text = "Flagship is %s. A/D stir the copper mash, then A in the hop gold." % BREWS[_brew]
			_dialog_action_label = "Mash Batch"
		"pizza":
			_dialog_text = "Side special is %s. A hot pie pairs with pints for bigger beer tips." % PIZZAS[_pizza]
			_dialog_action_label = "Pick Pizza"
		"band":
			var band: Dictionary = BANDS[_band_i]
			_dialog_text = "%s is upstairs. An encore makes the room order more beer." % band["name"]
			_dialog_action_label = "Pick Band"
		"doors":
			if _phase == Phase.DAY:
				_dialog_text = "The room is set. Open the doors and start night service."
				_dialog_action_label = "Open Doors!"
			else:
				_dialog_text = "Night service is already rolling."
				_dialog_action_label = ""
		"tap":
			_dialog_text = "Tilt-pour %s. Hold A, tap B to settle foam, then B to slide the pint." % BREWS[_brew]
			_dialog_action_label = "Pour Pint" if _phase == Phase.NIGHT else ""
		"oven":
			_dialog_text = "A/D keep the peel in the flame, then A to flick a pairing pie."
			_dialog_action_label = "Pull Pie" if _phase == Phase.NIGHT else ""
		"sound":
			_dialog_text = "Hit the 3-note A/B/1/2 cue to tame feedback and start a vibe rush."
			_dialog_action_label = "Tame Amp" if _phase == Phase.NIGHT else ""
		_:
			_dialog_text = "The floor is humming."
			_dialog_action_label = ""


func _publish_state() -> void:
	if not OS.has_feature("web"):
		return
	var payload := {
		"ready": true,
		"x": _player.global_position.x,
		"y": _player.global_position.y,
		"phase": _phase_name(),
		"near": _near,
		"teaser": _teaser_open(),
		"objective": _objective_text(),
		"brew_hud": _brew_hud(),
		"keg_stock": _keg_stock,
		"keg_stars": _keg_stars,
		"pairing": _pairing_t > 0.0,
		"vibe_rush": _vibe_rush_t > 0.0,
		"dialog_open": _dialog_open and not _teaser_open(),
		"dialog_collapsed": _dialog_collapsed,
		"speaker": _dialog_speaker,
		"text": _dialog_text,
		"action": _dialog_action_label,
		"dialog_mode": _dialog_mode,
		"intro": _intro_open,
		"room": _floor,
		"room_name": str(FLOOR_LABEL.get(_floor, "Taproom")),
		"banner": _banner_text if _banner_t > 0.0 else "",
		"transitioning": _transitioning,
		"mash_open": false,
		"micro": _micro,
		"micro_t": _micro_t,
		"pour_fill": _pour_fill,
		"foam": _foam,
		"tilt": _tilt,
		"mash_temp": _mash_temp,
		"mash_stir": _mash_stir,
		"hop_needle": _hop_needle,
		"peel": _peel,
		"hotspot": _hotspot,
		"sound_seq": _sound_seq,
		"sound_i": _sound_i,
		"prompt": _prompt,
		"on_ladder": bool(_player.get("on_ladder")),
		"holding_pint": _holding_pint,
		"sliding_pint": _sliding_pint,
		"input_locked": bool(_player.get("input_locked")),
		"night_t": _night_t,
		"cash": _cash,
		"orders": _orders,
		"bonks": _bonks,
		"vibe": _vibe,
		"golden": _golden > 0.0,
		"order": _order_kind,
		"brew": BREWS[_brew],
		"pizza": PIZZAS[_pizza],
		"band": str(BANDS[_band_i]["name"]),
		"bpm": _band_bpm(),
		"summary": _summary_text() if _phase == Phase.SUMMARY else "",
	}
	JavaScriptBridge.eval("window.NobleLiquid = %s;" % JSON.stringify(payload), true)


func _poll_web_commands() -> void:
	if not OS.has_feature("web"):
		return
	for _i in 8:
		if not _poll_one_web_command():
			return


func _poll_one_web_command() -> bool:
	var raw: Variant = JavaScriptBridge.eval("(function(){ if (window.NobleLiquidCmds && window.NobleLiquidCmds.length) { return JSON.stringify(window.NobleLiquidCmds.shift()); } if (window.NobleLiquidCmd) { var c = window.NobleLiquidCmd; window.NobleLiquidCmd = null; return JSON.stringify(c); } return ''; })()", true)
	if typeof(raw) != TYPE_STRING or str(raw) == "":
		return false
	var data: Variant = JSON.parse_string(str(raw))
	if typeof(data) != TYPE_DICTIONARY:
		return true
	var cmd: Dictionary = data
	_demo_freeze = false
	if cmd.has("walk"):
		var walk: Variant = cmd["walk"]
		if typeof(walk) == TYPE_DICTIONARY:
			_player.call("walk_to", Vector2(float(walk.get("x", 0.0)), float(walk.get("y", 0.0))))
	if cmd.has("walk_screen"):
		var walk_screen: Variant = cmd["walk_screen"]
		if typeof(walk_screen) == TYPE_DICTIONARY:
			_walk_screen(Vector2(float(walk_screen.get("x", 0.0)), float(walk_screen.get("y", 0.0))))
	if cmd.has("stick"):
		var stick: Variant = cmd["stick"]
		if typeof(stick) == TYPE_DICTIONARY:
			_stick_from_overlay = Vector2(float(stick.get("x", 0.0)), float(stick.get("y", 0.0)))
			_player.call("set_touch_dir", _stick_from_overlay)
	if cmd.has("hold"):
		_micro_hold = bool(cmd["hold"])
	if cmd.has("interact") and bool(cmd["interact"]):
		_try_interact()
	if cmd.has("secondary") and bool(cmd["secondary"]):
		_try_secondary()
	if cmd.has("action1") and bool(cmd["action1"]):
		_try_action_1()
	if cmd.has("action2") and bool(cmd["action2"]):
		_try_action_2()
	if cmd.has("confirm") and bool(cmd["confirm"]):
		if _near != "":
			_try_interact()
		elif _dialog_collapsed:
			_dialog_collapsed = false
			_refresh_dialog()
		elif _dialog_mode == "hint":
			_dialog_mode = "idle"
			_refresh_dialog()
		else:
			_try_interact()
	if cmd.has("collapse") and bool(cmd["collapse"]):
		_dialog_collapsed = true
		_refresh_dialog()
	if cmd.has("expand") and bool(cmd["expand"]):
		_dialog_collapsed = false
		_refresh_dialog()
	if cmd.has("open_doors") and bool(cmd["open_doors"]):
		_open_night()
	if cmd.has("play_again") and bool(cmd["play_again"]):
		_play_again()
	if cmd.has("teaser") and bool(cmd["teaser"]):
		if _micro == "":
			_open_teaser()
	if cmd.has("dismiss") and bool(cmd["dismiss"]):
		_teaser_wanted = false
		_teaser.call("_dismiss")
		_sync_input_lock()
	if cmd.has("shot"):
		_apply_shot(str(cmd["shot"]))
	return true


func _apply_shot_hook() -> void:
	if not OS.has_feature("web"):
		return
	var raw: Variant = JavaScriptBridge.eval("(function(){ try { return new URLSearchParams(location.search).get('shot') || ''; } catch (e) { return ''; } })()", true)
	if typeof(raw) == TYPE_STRING and str(raw) != "":
		_apply_shot(str(raw))


func _apply_shot(shot: String) -> void:
	_intro_open = false
	_dialog_collapsed = true
	_demo_freeze = shot in ["pour", "mash", "pizza", "sound", "ladder", "slide"]
	if shot == "night" or shot == "pour" or shot == "keg" or shot == "slide" or shot == "pizza" or shot == "sound":
		_picked_brew = true
		_picked_pizza = true
		_picked_band = true
		_keg_stock = 4
		_keg_stars = 3
		if _phase != Phase.NIGHT:
			_open_night()
	if shot == "pour":
		_floor = "taproom"
		_player.position = Vector2(480, FLOOR_Y["taproom"])
		_start_micro("pour")
		_pour_fill = 0.82
		_foam = 0.46
		_tilt = 0.7
		_micro_t = 1.6
		_micro_hold = true
		_dialog_collapsed = true
	if shot == "slide":
		_floor = "taproom"
		_player.position = Vector2(500, FLOOR_Y["taproom"])
		_holding_pint = true
		_player.set("holding_pint", true)
		_order_kind = "beer"
		_banner_text = "B SLIDE PINT"
		_banner_t = 8.0
	if shot == "pizza":
		_floor = "taproom"
		_player.position = Vector2(780, FLOOR_Y["taproom"])
		_start_micro("pizza")
		_peel = 0.46
		_hotspot = 0.52
		_pizza_in_zone = 0.8
		_micro_t = 1.1
	if shot == "sound":
		_floor = "stage"
		_player.position = Vector2(900, FLOOR_Y["stage"])
		_start_micro("sound")
		_sound_seq = ["a", "b", "1"]
		_sound_i = 0
	if shot == "ladder":
		_intro_open = false
		_floor = "taproom"
		_player.position = Vector2(70, 340)
		_grab_ladder("stair_left")
		_dialog_collapsed = true
	if shot == "mash":
		_floor = "cellar"
		_player.position = Vector2(420, FLOOR_Y["cellar"])
		_start_micro("mash")
		_mash_temp = 0.7
		_mash_stir = 6
		_micro_t = 1.2
	if shot == "night" or shot == "keg":
		_order_kind = "beer"
		_order_t = 12.0
		_banner_text = "Pint up! %s" % BREWS[_brew]
		_banner_t = 8.0
		_floor = "taproom"
		_player.position = Vector2(900, FLOOR_Y["taproom"])
		_dialog_collapsed = true
		_order_kind = "beer"
		for keg in _kegs:
			if is_instance_valid(keg) and str(keg.get("floor_id")) == "taproom":
				keg.call("reset_to", 960.0)
		if _rivals.size() > 0 and is_instance_valid(_rivals[0]):
			_rivals[0].position = Vector2(1040, FLOOR_Y["taproom"])
			_bonk_rival(_rivals[0], "KEG!")
			_banner_text = "KEG!"
			_banner_t = 8.0
	if shot == "day" or shot == "mobile" or shot == "mash":
		_floor = "cellar"
		_player.position = Vector2(420, FLOOR_Y["cellar"])
		_dialog_collapsed = shot == "mobile"
		_near = "brew"
		_picked_brew = true
		_keg_stock = 3
		_keg_stars = 2
	_refresh_copy()
	_refresh_dialog()
	_publish_state()


func _phase_name() -> String:
	match _phase:
		Phase.NIGHT:
			return "night"
		Phase.SUMMARY:
			return "summary"
		_:
			return "day"
