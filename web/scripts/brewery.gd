extends Node2D
## Compact walkable brewery + taproom teaser for noble.graffold.com.
## Four cozy rooms: Brew Hall hub, Cellar, Taproom, and Hop Garden.

const ROOM := Vector2(960, 720)
const BOARD := Color("2F5F78")
const BOARD_DARK := Color("24506A")
const WOOD := Color("8B5A3C")
const CHALK := Color("FBF5F0")
const GOLD := Color("F2CF7E")
const PEACH := Color("F5B5A8")
const INK := Color("22303A")
const AMBER_GLOW := Color("E89430")
const UMBER := Color("2A1810")
const EPOXY := Color("5E7A72")
const CELLAR_FLOOR := Color("3E534C")
const MASH_HOLD := 3.4
const BOIL_WAIT := 2.2
const FERMENT_WAIT := 3.6
const POUR_SECONDS := 2.4
const REACH := 118.0
const DOOR_REACH := 108.0
const DOOR_WALK := 64.0
const FADE_TIME := 0.11
const SPAWN_CLEAR := 132.0

const PlayerScript := preload("res://scripts/player.gd")
const TouchScript := preload("res://scripts/touch_pad.gd")
const TeaserScript := preload("res://scripts/teaser_card.gd")
const GlassScript := preload("res://scripts/glass.gd")
const BadgeScript := preload("res://scripts/station_badge.gd")
const FxScript := preload("res://scripts/brew_fx.gd")
const IrisScript := preload("res://scripts/iris.gd")

enum Step { GRAIN, MASH, BOIL, FERMENT, POUR, DONE }

const ROOM_LABEL := {
	"hall": "Brew Hall",
	"cellar": "Cellar",
	"taproom": "Taproom",
	"garden": "Hop Garden",
}
const DOORS := {
	"hall_cellar": {"room": "hall", "to": "cellar", "back": "cellar_hall", "pos": Vector2(300, 590), "face": Vector2.DOWN, "caption": "↓ CELLAR"},
	"hall_tap": {"room": "hall", "to": "taproom", "back": "tap_hall", "pos": Vector2(868, 360), "face": Vector2.RIGHT, "caption": "→ TAPROOM"},
	"cellar_hall": {"room": "cellar", "to": "hall", "back": "hall_cellar", "pos": Vector2(300, 156), "face": Vector2.UP, "caption": "↑ BREW HALL"},
	"cellar_tap": {"room": "cellar", "to": "taproom", "back": "tap_cellar", "pos": Vector2(868, 360), "face": Vector2.RIGHT, "caption": "→ TAPROOM"},
	"tap_hall": {"room": "taproom", "to": "hall", "back": "hall_tap", "pos": Vector2(92, 360), "face": Vector2.LEFT, "caption": "← BREW HALL"},
	"tap_cellar": {"room": "taproom", "to": "cellar", "back": "cellar_tap", "pos": Vector2(92, 560), "face": Vector2.LEFT, "caption": "← CELLAR"},
	"tap_garden": {"room": "taproom", "to": "garden", "back": "garden_tap", "pos": Vector2(500, 640), "face": Vector2.DOWN, "caption": "↓ HOP GARDEN"},
	"garden_tap": {"room": "garden", "to": "taproom", "back": "tap_garden", "pos": Vector2(480, 150), "face": Vector2.UP, "caption": "↑ TAPROOM"},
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
var _mash_panel: PanelContainer
var _heat_label: Label
var _pour_panel: Control
var _glass: Control
var _cool: Button
var _heat_btn: Button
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
var _fade: Control
var _room_bits: Array = []
var _anim_sprites: Array = []
var _fx_t := 0.0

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
var _badges: Dictionary = {}
var _publish_t := 0.0
var _mash_open := false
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
var _room := "hall"
var _transitioning := false
var _fade_t := 0.0
var _fade_phase := 0
var _pending_door := ""
var _door_grace := 0.0
var _must_leave_door := ""
var _banner_t := 0.0
var _banner_text := ""
var _door_dialog_armed := false
var _hops_picked := false
var _dialog_full := ""
var _typed := 0
var _type_t := 0.0
var _chevron_bits: Array = []


func _ready() -> void:
	_overlay_owns_ui = OS.has_feature("web")
	_title_font = _load_font("res://fonts/ZillaSlab-Bold.ttf")
	_ui_font = _load_ui_font(520.0)
	_ui_bold = _load_ui_font(680.0)
	_world = Node2D.new()
	_world.y_sort_enabled = true
	add_child(_world)
	_build_player()
	_load_room("hall", Vector2(480, 390), Vector2.DOWN)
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


func _load_ui_font(weight: float) -> Font:
	var base := _load_font("res://fonts/Outfit.ttf")
	var varied := FontVariation.new()
	varied.base_font = base
	varied.variation_opentype = {"wght": weight}
	return varied


func _clear_room() -> void:
	_stations.clear()
	for badge in _badges.values():
		if is_instance_valid(badge):
			badge.free()
	_badges.clear()
	for bit in _room_bits:
		if is_instance_valid(bit):
			bit.free()
	_room_bits.clear()
	_anim_sprites.clear()
	_chevron_bits.clear()
	if _world:
		for child in _world.get_children():
			if child != _player:
				child.free()


func _keep(node: Node) -> Node:
	_room_bits.append(node)
	return node


func _load_room(room_id: String, spawn: Vector2, face: Vector2) -> void:
	_clear_room()
	_room = room_id
	match room_id:
		"cellar":
			_build_cellar()
		"taproom":
			_build_taproom()
		"garden":
			_build_garden()
		_:
			_build_hall()
	_player.position = spawn
	_player.call("halt")
	_player.call("face", face)
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = int(ROOM.x)
	_camera.limit_bottom = int(ROOM.y)
	_door_grace = 0.28
	_fit_camera()
	_refresh_copy()
	_sync_openings()


func _build_hall() -> void:
	_paint_room("hall")
	_add_sprite("res://assets/sprites/props/desk.png", Vector2(150, 150), 2.0)
	_add_sprite("res://assets/sprites/props/crate.png", Vector2(210, 210), 2.0)
	_add_sprite("res://assets/sprites/props/hops.png", Vector2(120, 250), 2.0)
	var mash := _add_station("mash", "res://assets/sprites/props/mash_0.png", Vector2(320, 250), Vector2(70, 70), "Mash / Boil", 2.0, Vector2(0, -90))
	_anim_sprites.append({"sprite": mash, "kind": "mash"})
	_add_fx("steam", Vector2(320, 168), CHALK)
	_add_fx("glow", Vector2(320, 230), AMBER_GLOW)
	_add_sprite("res://assets/sprites/props/sack.png", Vector2(600, 220), 2.0)
	_add_sprite("res://assets/sprites/props/sack.png", Vector2(648, 236), 2.0)
	_add_station("grain", "res://assets/sprites/props/scale.png", Vector2(730, 268), Vector2(40, 40), "Grain Scale", 2.0, Vector2(0, -56))
	_add_station("board", "res://assets/sprites/props/board.png", Vector2(820, 150), Vector2(50, 36), "Chalkboard", 2.0, Vector2(0, -64))
	_add_lantern(Vector2(120, 78))
	_add_lantern(Vector2(840, 78))
	_add_fx("motes", Vector2(480, 360), GOLD)
	_solid(Vector2(150, 150), Vector2(48, 22))
	_solid(Vector2(210, 210), Vector2(28, 22))
	_solid(Vector2(320, 250), Vector2(62, 58))
	_solid(Vector2(624, 228), Vector2(56, 28))
	_solid(Vector2(730, 268), Vector2(28, 24))
	_solid(Vector2(820, 150), Vector2(48, 28))
	_add_room_doors()
	_block_room_walls("hall")


func _build_cellar() -> void:
	_paint_room("cellar")
	var ferment := _add_station("ferment", "res://assets/sprites/props/fermenter.png", Vector2(240, 300), Vector2(36, 60), "Fermentor", 2.0, Vector2(0, -84))
	_anim_sprites.append({"sprite": ferment, "kind": "ferment"})
	_add_fx("steam", Vector2(240, 220), Color("E7C98A"))
	_add_sprite("res://assets/sprites/props/keg.png", Vector2(360, 320), 2.0)
	_add_station("bright", "res://assets/sprites/props/fermenter.png", Vector2(500, 318), Vector2(36, 60), "Bright Tank", 2.0, Vector2(0, -84))
	_add_sprite("res://assets/sprites/props/barrel.png", Vector2(680, 250), 2.0)
	_add_sprite("res://assets/sprites/props/barrel_h.png", Vector2(750, 286), 2.0)
	_add_sprite("res://assets/sprites/props/barrel.png", Vector2(690, 340), 2.0)
	_add_sprite("res://assets/sprites/props/crate.png", Vector2(780, 360), 2.0)
	_add_station("barrels", "res://assets/sprites/props/barrel.png", Vector2(730, 430), Vector2(30, 36), "Barrels", 2.0, Vector2(0, -56))
	_add_lantern(Vector2(140, 78))
	_add_lantern(Vector2(820, 78))
	_add_fx("motes", Vector2(480, 360), Color("C9B6FF"))
	_add_fx("glow", Vector2(240, 300), AMBER_GLOW)
	_solid(Vector2(240, 300), Vector2(32, 52))
	_solid(Vector2(360, 320), Vector2(24, 28))
	_solid(Vector2(500, 318), Vector2(32, 52))
	_solid(Vector2(680, 250), Vector2(28, 32))
	_solid(Vector2(750, 286), Vector2(32, 22))
	_solid(Vector2(690, 340), Vector2(28, 32))
	_solid(Vector2(780, 360), Vector2(28, 22))
	_solid(Vector2(730, 430), Vector2(28, 32))
	_add_room_doors()
	_block_room_walls("cellar")


func _build_taproom() -> void:
	_paint_room("taproom")
	_add_sprite("res://assets/sprites/props/window.png", Vector2(220, 92), 2.0)
	_add_sprite("res://assets/sprites/props/window.png", Vector2(760, 92), 2.0)
	_add_sprite("res://assets/sprites/props/rug.png", Vector2(520, 470), 2.0)
	_add_station("tap", "res://assets/sprites/props/bar.png", Vector2(520, 250), Vector2(140, 40), "Taps", 2.0, Vector2(0, -70))
	_add_fx("glow", Vector2(520, 230), GOLD)
	_add_sprite("res://assets/sprites/props/keg.png", Vector2(400, 210), 2.0)
	_add_sprite("res://assets/sprites/props/keg.png", Vector2(640, 210), 2.0)
	_add_sprite("res://assets/sprites/props/table.png", Vector2(300, 430), 2.0)
	_add_sprite("res://assets/sprites/props/stool.png", Vector2(400, 360), 2.0)
	_add_sprite("res://assets/sprites/props/stool.png", Vector2(470, 360), 2.0)
	_add_sprite("res://assets/sprites/props/stool.png", Vector2(540, 360), 2.0)
	_add_sprite("res://assets/sprites/props/stool.png", Vector2(610, 360), 2.0)
	_add_candle(Vector2(470, 228))
	_add_candle(Vector2(570, 228))
	_add_npc("npc_mara", "res://assets/sprites/props/npc_mara.png", Vector2(300, 400), "Mara")
	_add_npc("npc_owen", "res://assets/sprites/props/npc_owen.png", Vector2(640, 430), "Owen")
	_add_lantern(Vector2(150, 78))
	_add_lantern(Vector2(810, 78))
	_add_fx("motes", Vector2(480, 360), Color("F5B5A8"))
	_solid(Vector2(520, 250), Vector2(130, 36))
	_solid(Vector2(400, 210), Vector2(24, 28))
	_solid(Vector2(640, 210), Vector2(24, 28))
	_solid(Vector2(300, 430), Vector2(42, 22))
	_add_room_doors()
	_block_room_walls("taproom")


func _build_garden() -> void:
	_paint_room("garden")
	var trellis_a := _add_sprite("res://assets/sprites/props/trellis_0.png", Vector2(220, 280), 2.0)
	_anim_sprites.append({"sprite": trellis_a, "kind": "trellis"})
	var trellis_b := _add_sprite("res://assets/sprites/props/trellis_0.png", Vector2(740, 300), 2.0)
	_anim_sprites.append({"sprite": trellis_b, "kind": "trellis"})
	var trellis_c := _add_sprite("res://assets/sprites/props/trellis_0.png", Vector2(250, 500), 2.0)
	_anim_sprites.append({"sprite": trellis_c, "kind": "trellis"})
	_add_sprite("res://assets/sprites/props/hops.png", Vector2(700, 500), 2.0)
	_add_station("hops", "res://assets/sprites/props/hops.png", Vector2(620, 430), Vector2(28, 36), "Hop Bines", 2.0, Vector2(0, -64))
	_add_npc("npc_aris", "res://assets/sprites/props/npc_aris.png", Vector2(560, 300), "Dr. Aris Thorne")
	_add_lantern(Vector2(160, 120))
	_add_lantern(Vector2(800, 120))
	_add_fx("motes", Vector2(480, 360), Color("C6E08A"))
	_solid(Vector2(220, 280), Vector2(36, 48))
	_solid(Vector2(740, 300), Vector2(36, 48))
	_solid(Vector2(250, 500), Vector2(36, 48))
	_solid(Vector2(620, 430), Vector2(24, 28))
	_add_room_doors()
	_block_room_walls("garden")


func _paint_room(kind: String) -> void:
	var sprite := Sprite2D.new()
	sprite.texture = load("res://assets/sprites/rooms/%s.png" % kind)
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.z_index = -20
	add_child(sprite)
	_keep(sprite)


func _block_room_walls(kind: String) -> void:
	if kind == "garden":
		_block(Rect2(0, 0, 400, 78))
		_block(Rect2(560, 0, ROOM.x - 560, 78))
		_block(Rect2(0, 0, 36, ROOM.y))
		_block(Rect2(ROOM.x - 36, 0, 36, ROOM.y))
		_block(Rect2(0, ROOM.y - 36, ROOM.x, 36))
		return
	_block(Rect2(0, 0, ROOM.x, 78))
	_block(Rect2(0, 0, 36, ROOM.y))
	_block(Rect2(ROOM.x - 36, 0, 36, ROOM.y))
	if kind == "hall":
		_block(Rect2(0, ROOM.y - 36, 220, 36))
		_block(Rect2(380, ROOM.y - 36, ROOM.x - 380, 36))
		_block(Rect2(ROOM.x - 36, 0, 36, 280))
		_block(Rect2(ROOM.x - 36, 440, 36, ROOM.y - 440))
	elif kind == "cellar":
		_block(Rect2(0, ROOM.y - 36, ROOM.x, 36))
		_block(Rect2(0, 0, 220, 78))
		_block(Rect2(380, 0, ROOM.x - 380, 78))
		_block(Rect2(ROOM.x - 36, 0, 36, 280))
		_block(Rect2(ROOM.x - 36, 440, 36, ROOM.y - 440))
	else:
		_block(Rect2(0, ROOM.y - 36, 420, 36))
		_block(Rect2(580, ROOM.y - 36, ROOM.x - 580, 36))
		_block(Rect2(0, 0, 36, 280))
		_block(Rect2(0, 440, 36, 80))
		_block(Rect2(0, 620, 36, ROOM.y - 620))


func _add_room_doors() -> void:
	for door_id in DOORS.keys():
		var info: Dictionary = DOORS[door_id]
		if str(info["room"]) != _room:
			continue
		var pos: Vector2 = info["pos"]
		var door_tex := "res://assets/sprites/props/door_hall.png"
		if _room == "cellar":
			door_tex = "res://assets/sprites/props/door_cellar.png"
		elif _room == "taproom":
			door_tex = "res://assets/sprites/props/door_tap.png"
		elif _room == "garden":
			door_tex = "res://assets/sprites/props/door_garden.png"
		_add_sprite(door_tex, pos + Vector2(0, -28), 2.0)
		_add_sprite("res://assets/sprites/props/mat.png", pos + Vector2(0, 28), 2.0)
		_add_fx("glow", pos, GOLD)
		var chevron := Node2D.new()
		chevron.set_script(FxScript)
		chevron.position = pos + Vector2(0, 8)
		chevron.z_index = 14
		add_child(chevron)
		_keep(chevron)
		chevron.call("setup", "chevron", GOLD)
		_chevron_bits.append({"node": chevron, "pos": pos})
		var sign := Node2D.new()
		sign.set_script(FxScript)
		var inward := Vector2.ZERO
		if pos.x > ROOM.x - 120.0:
			inward.x = -70.0
		elif pos.x < 120.0:
			inward.x = 70.0
		sign.position = pos + Vector2(0, -92) + inward
		sign.z_index = 16
		add_child(sign)
		_keep(sign)
		sign.call("setup", "sign", GOLD, str(info["caption"]), _ui_bold)
		_stations[str(door_id)] = pos
		var badge := Node2D.new()
		badge.set_script(BadgeScript)
		badge.position = pos + Vector2(52, -20)
		add_child(badge)
		badge.call("setup", str(info["caption"]), _ui_bold)
		_badges[str(door_id)] = badge


func _add_sprite(path: String, pos: Vector2, scale: float) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load(path)
	sprite.position = pos
	sprite.scale = Vector2(scale, scale)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_world.add_child(sprite)
	return sprite


func _add_lantern(pos: Vector2) -> void:
	var sprite := _add_sprite("res://assets/sprites/props/lantern_0.png", pos, 2.0)
	_anim_sprites.append({"sprite": sprite, "kind": "lantern"})
	_add_fx("glow", pos + Vector2(0, 8), GOLD)


func _add_candle(pos: Vector2) -> void:
	var sprite := _add_sprite("res://assets/sprites/props/candle_0.png", pos, 2.0)
	_anim_sprites.append({"sprite": sprite, "kind": "candle"})
	_add_fx("glow", pos, GOLD)


func _add_fx(kind: String, pos: Vector2, color: Color) -> void:
	var fx := Node2D.new()
	fx.set_script(FxScript)
	fx.position = pos
	add_child(fx)
	_keep(fx)
	fx.call("setup", kind, color)


func _burst(pos: Vector2, color: Color) -> void:
	var fx := Node2D.new()
	fx.set_script(FxScript)
	fx.position = pos
	add_child(fx)
	fx.call("setup", "burst", color)


func _add_station(id: String, path: String, pos: Vector2, body: Vector2, caption: String, scale: float = 1.0, badge_offset: Vector2 = Vector2(0, 72)) -> Sprite2D:
	var sprite := _add_sprite(path, pos, scale)
	_stations[id] = pos + Vector2(0, body.y + 42.0)
	var badge := Node2D.new()
	badge.set_script(BadgeScript)
	badge.position = pos + badge_offset
	add_child(badge)
	badge.call("setup", caption, _ui_bold)
	_badges[id] = badge
	sprite.z_index = 0
	return sprite


func _solid(pos: Vector2, size: Vector2) -> void:
	_block(Rect2(pos - size * 0.5, size))


func _add_npc(id: String, path: String, pos: Vector2, caption: String) -> void:
	_add_sprite(path, pos, 2.0)
	_stations[id] = pos + Vector2(0, 36)
	var badge := Node2D.new()
	badge.set_script(BadgeScript)
	badge.position = pos + Vector2(0, -58)
	add_child(badge)
	badge.call("setup", caption, _ui_bold)
	_badges[id] = badge
	_solid(pos, Vector2(22, 18))


func _sync_openings() -> void:
	if _player == null:
		return
	var points: Array = []
	for door_id in DOORS.keys():
		var info: Dictionary = DOORS[door_id]
		if str(info["room"]) == _room:
			points.append(info["pos"])
	_player.call("set_openings", points)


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
	_keep(body)


func _build_player() -> void:
	_player = CharacterBody2D.new()
	_player.set_script(PlayerScript)
	_player.position = Vector2(480, 390)
	_world.add_child(_player)
	_player.connect("stepped", _on_player_step)
	_camera = Camera2D.new()
	_camera.enabled = true
	_camera.position_smoothing_enabled = true
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = int(ROOM.x)
	_camera.limit_bottom = int(ROOM.y)
	_camera.offset = Vector2(0, -40)
	_player.add_child(_camera)
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()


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

	_objective_pill = _hud_label("", _ui_bold, 28, INK)
	_objective_pill.position = Vector2(16, 16)
	_objective_pill.size = Vector2(320, 52)
	_hud.add_child(_objective_pill)

	_room_pill = _hud_label("Brew Hall", _ui_bold, 22, INK)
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

	_dialog_action = _hud_button("Let's brew", GOLD)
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

	_mash_panel = PanelContainer.new()
	_mash_panel.visible = false
	_mash_panel.set_anchors_preset(Control.PRESET_CENTER)
	_mash_panel.offset_left = -220
	_mash_panel.offset_right = 220
	_mash_panel.offset_top = -110
	_mash_panel.offset_bottom = 130
	var mash_style := StyleBoxFlat.new()
	mash_style.bg_color = BOARD_DARK
	mash_style.border_color = GOLD
	mash_style.set_border_width_all(6)
	mash_style.set_corner_radius_all(16)
	mash_style.set_content_margin_all(16)
	_mash_panel.add_theme_stylebox_override("panel", mash_style)
	var mash_box := VBoxContainer.new()
	mash_box.add_theme_constant_override("separation", 12)
	_mash_panel.add_child(mash_box)
	_heat_label = _hud_label("Hold the mash in the band", _ui_bold, 26, CHALK)
	mash_box.add_child(_heat_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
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
	_pour_panel.offset_top = -180
	_pour_panel.offset_bottom = 80
	_pour_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glass = Control.new()
	_glass.set_script(GlassScript)
	_glass.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pour_panel.add_child(_glass)
	_hud.add_child(_pour_panel)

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
		_mash_panel.visible = false
		_teaser.visible = false
		_banner.visible = false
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


func _process(delta: float) -> void:
	_door_grace = maxf(0.0, _door_grace - delta)
	_tick_leave_door()
	_fx_t += delta
	_tick_room_anim()
	_tick_transition(delta)
	_near = _nearest_station()
	_sync_openings()
	_tick_chevrons()
	_maybe_collapse_for_door()
	_try_walk_door()
	_refresh_station_cues()
	_tick_mash(delta)
	_tick_boil(delta)
	_tick_ferment(delta)
	_tick_pour(delta)
	_refresh_dialog()
	_arrow_t += delta * 5.0
	if _dialog_arrow and not _overlay_owns_ui:
		_dialog_arrow.position.y = 196.0 + sin(_arrow_t) * 4.0
	if _banner_t > 0.0:
		_banner_t -= delta
		if not _overlay_owns_ui:
			_banner.visible = _banner_t > 0.0
			_banner.text = _banner_text
	_publish_t += delta
	if _publish_t >= 0.08:
		_publish_t = 0.0
		_publish_state()
	_poll_web_commands()
	if _stick_from_overlay.length() > 0.18:
		_player.call("set_touch_dir", _stick_from_overlay)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		_try_interact()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ENTER:
		_try_interact()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _teaser.visible or _mash_open or _transitioning:
			return
		_player.call("walk_to", get_global_mouse_position())


func _on_stick(dir: Vector2) -> void:
	_player.call("set_touch_dir", dir)


func _on_tap_world(screen_pos: Vector2) -> void:
	if _teaser.visible or _mash_open or _intro_open or _transitioning:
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
		var d: float = world.distance_to(_stations[id])
		if d < best_d:
			best_d = d
			best = str(id)
	return best


func _nearest_station() -> String:
	var best := ""
	var best_d := REACH
	for id in _stations.keys():
		var reach := DOOR_REACH if DOORS.has(str(id)) else REACH
		var d: float = _player.global_position.distance_to(_stations[id])
		if d < reach and d < best_d:
			best_d = d
			best = str(id)
	return best


func _tick_room_anim() -> void:
	var frame := int(_fx_t * 6.0) % 4
	for item in _anim_sprites:
		var sprite: Sprite2D = item["sprite"]
		if not is_instance_valid(sprite):
			continue
		match str(item["kind"]):
			"mash":
				sprite.texture = load("res://assets/sprites/props/mash_%d.png" % frame)
			"lantern":
				sprite.texture = load("res://assets/sprites/props/lantern_%d.png" % frame)
			"candle":
				sprite.texture = load("res://assets/sprites/props/candle_%d.png" % frame)
			"trellis":
				sprite.texture = load("res://assets/sprites/props/trellis_%d.png" % frame)
			_:
				pass


func _fit_camera() -> void:
	if _camera == null:
		return
	var view := get_viewport_rect().size
	if view.x < 2.0 or view.y < 2.0:
		return
	var zx := view.x / (ROOM.x + 16.0)
	var zy := view.y / (ROOM.y + 16.0)
	var z := clampf(minf(zx, zy), 0.62, 1.45)
	_camera.zoom = Vector2(z, z)


func _maybe_collapse_for_door() -> void:
	if _mash_open or _intro_open or _transitioning:
		return
	if DOORS.has(_near):
		if not _door_dialog_armed:
			_dialog_collapsed = true
			_door_dialog_armed = true
	else:
		_door_dialog_armed = false


func _tick_leave_door() -> void:
	if _must_leave_door == "" or not DOORS.has(_must_leave_door):
		return
	var door: Dictionary = DOORS[_must_leave_door]
	if _player.global_position.distance_to(door["pos"]) > DOOR_WALK + 28.0:
		_must_leave_door = ""


func _tick_chevrons() -> void:
	for item in _chevron_bits:
		var node: Node2D = item["node"]
		if not is_instance_valid(node):
			continue
		var pos: Vector2 = item["pos"]
		var dist := _player.global_position.distance_to(pos)
		node.visible = not _transitioning
		node.modulate = Color(1, 1, 1, 0.45 + 0.55 * clampf(1.0 - dist / 180.0, 0.0, 1.0))


func _try_walk_door() -> void:
	if _transitioning or _door_grace > 0.0 or _must_leave_door != "" or _mash_open or _teaser_open() or _intro_open:
		return
	if not DOORS.has(_near):
		return
	var door: Dictionary = DOORS[_near]
	if _player.global_position.distance_to(door["pos"]) <= DOOR_WALK:
		_begin_transition(_near)


func _try_interact() -> void:
	if _transitioning:
		return
	if _teaser.visible and not _overlay_owns_ui:
		return
	if _overlay_owns_ui and _teaser_open():
		return
	if _intro_open:
		_intro_open = false
		_refresh_dialog()
		_publish_state()
		return
	if _mash_open:
		_heat = clampf(_heat + 0.08, 0.0, 1.0)
		return
	if _near == "":
		_dialog_mode = "hint"
		_refresh_dialog()
		return
	if DOORS.has(_near):
		_begin_transition(_near)
		return
	if _dialog_full != "" and _typed < _dialog_full.length():
		_typed = _dialog_full.length()
		_refresh_dialog()
		return
	if _dialog_collapsed and _near != "":
		_dialog_collapsed = false
	_player.call("react")
	match _near:
		"grain":
			_use_grain()
		"mash":
			_use_brewhouse()
		"ferment", "bright":
			_use_ferment()
		"tap":
			_use_tap()
		"board":
			_open_teaser()
		"barrels", "hops", "npc_mara", "npc_owen", "npc_aris":
			_dialog_mode = "station"
			if _near == "hops":
				_hops_picked = true
				_burst(_stations.get("hops", _player.global_position), Color("C6E08A"))
		_:
			pass
	_refresh_copy()
	_refresh_dialog()
	_publish_state()


func _begin_transition(door_id: String) -> void:
	if _transitioning or not DOORS.has(door_id):
		return
	var door: Dictionary = DOORS[door_id]
	if str(door["room"]) != _room:
		return
	_pending_door = door_id
	_transitioning = true
	_fade_phase = 1
	_fade_t = 0.0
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
			_sync_input_lock()


func _finish_transition_swap() -> void:
	var door: Dictionary = DOORS[_pending_door]
	var dest := str(door["to"])
	var back := str(door["back"])
	var arrival: Dictionary = DOORS[back]
	var face: Vector2 = arrival["face"] * -1.0
	var spawn: Vector2 = arrival["pos"] + face * SPAWN_CLEAR
	_must_leave_door = back
	_load_room(dest, spawn, face)
	_banner_text = str(ROOM_LABEL[dest])
	_banner_t = 1.35
	_near = back
	_refresh_copy()
	_publish_state()


func _teaser_open() -> bool:
	if _overlay_owns_ui:
		return _teaser_wanted
	return _teaser.visible


func _use_grain() -> void:
	if _step != Step.GRAIN:
		return
	_grain = minf(1.0, _grain + 0.18)
	_burst(_stations.get("grain", _player.global_position), GOLD)
	if _grain >= 0.62:
		_step = Step.MASH


func _use_brewhouse() -> void:
	if _step == Step.MASH:
		_mash_open = true
		_dialog_collapsed = false
		if not _overlay_owns_ui:
			_mash_panel.visible = true
		_sync_input_lock()
		return
	if _step == Step.BOIL:
		if _boil_t >= BOIL_WAIT and not _hopped:
			_hopped = true
			_burst(_stations.get("mash", _player.global_position), PEACH)
		return
	if _step == Step.GRAIN:
		return


func _use_ferment() -> void:
	if _step != Step.FERMENT:
		return
	_fermenting = true
	_burst(_player.global_position, GOLD)


func _use_tap() -> void:
	if _step != Step.POUR and _step != Step.DONE:
		return
	if _step == Step.DONE:
		_fill = 0.0
		_glass.set("fill", 0.0)
	_step = Step.POUR
	_pouring = true
	_pour_panel.visible = true
	_burst(_stations.get("tap", _player.global_position), CHALK)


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
			_step = Step.BOIL
			_boil_t = 0.0
			_sync_input_lock()
	else:
		_heat_label.text = "Keep the mash in the band  heat %d%%" % int(_heat * 100.0)


func _tick_boil(delta: float) -> void:
	if _step != Step.BOIL:
		return
	_boil_t += delta
	if _hopped and _boil_t >= BOIL_WAIT + 2.4:
		_step = Step.FERMENT
	elif not _hopped and _boil_t >= BOIL_WAIT:
		pass


func _tick_ferment(delta: float) -> void:
	if not _fermenting:
		return
	_ferment_t += delta
	if _ferment_t >= FERMENT_WAIT:
		_fermenting = false
		_step = Step.POUR


func _tick_pour(delta: float) -> void:
	if not _pouring:
		return
	_fill = minf(1.0, _fill + delta / POUR_SECONDS)
	_glass.set("fill", _fill)
	if _fill >= 1.0:
		_pouring = false
		_pour_panel.visible = false
		_step = Step.DONE
		_open_teaser()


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
	# Mash, the full-game card, and room fades all own movement.
	_player.set("input_locked", _mash_open or _teaser_open() or _transitioning)


func _open_teaser() -> void:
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
	if _mash_open:
		return
	_dialog_collapsed = not _dialog_collapsed
	_refresh_dialog()
	_publish_state()


func _refresh_copy() -> void:
	if _objective_pill:
		_objective_pill.text = _objective_text()
	if _room_pill:
		_room_pill.text = str(ROOM_LABEL.get(_room, "Brew Hall"))


func _objective_text() -> String:
	match _step:
		Step.GRAIN:
			return "1/4 · Grain Scale"
		Step.MASH, Step.BOIL:
			return "2/4 · Mash & Boil"
		Step.FERMENT:
			return "3/4 · Fermentor"
		Step.POUR:
			return "4/4 · Taproom"
		_:
			return "Done · Full Game"


func _target_station() -> String:
	match _step:
		Step.GRAIN:
			return "grain" if _room == "hall" else _door_toward("hall")
		Step.MASH, Step.BOIL:
			return "mash" if _room == "hall" else _door_toward("hall")
		Step.FERMENT:
			return "ferment" if _room == "cellar" else _door_toward("cellar")
		Step.POUR:
			return "tap" if _room == "taproom" else _door_toward("taproom")
		_:
			return "board" if _room == "hall" else _door_toward("hall")


func _door_toward(dest: String) -> String:
	for door_id in DOORS.keys():
		var info: Dictionary = DOORS[door_id]
		if str(info["room"]) == _room and str(info["to"]) == dest:
			return str(door_id)
	for door_id in DOORS.keys():
		var info: Dictionary = DOORS[door_id]
		if str(info["room"]) == _room:
			return str(door_id)
	return ""


func _refresh_station_cues() -> void:
	var target := _target_station()
	for id in _badges.keys():
		_badges[id].call("set_state", str(id) == target, str(id) == _near)
	if _touch:
		_touch.call("set_ready", _near != "" and not _teaser_open() and not _mash_open and not _transitioning)


func _speaker_for(id: String) -> String:
	match id:
		"grain":
			return "GRAIN SCALE"
		"mash":
			return "MASH & BOIL"
		"ferment", "bright":
			return "FERMENTOR"
		"tap":
			return "TAPROOM"
		"board":
			return "BREWERY"
		"barrels":
			return "CELLAR"
		"hops":
			return "HOP BINE"
		"npc_mara":
			return "MARA"
		"npc_owen":
			return "OWEN"
		"npc_aris":
			return "DR. ARIS THORNE"
		_:
			if DOORS.has(id):
				return str(DOORS[id]["caption"])
			return "BREWERY"


func _refresh_dialog() -> void:
	if _teaser_open() and not _overlay_owns_ui:
		_dialog_open = false
		_dialog_root.visible = false
		return
	if _mash_open:
		_dialog_open = true
		_dialog_collapsed = false
		_dialog_mode = "mash"
		_dialog_speaker = "MASH & BOIL"
		_dialog_text = _heat_label.text
		_dialog_action_label = "Heat"
	elif _pouring:
		_dialog_open = true
		_dialog_mode = "pour"
		_dialog_speaker = "TAPROOM"
		_dialog_text = "The pint is filling. Let the head settle."
		_dialog_action_label = ""
	elif _intro_open:
		_dialog_open = true
		_dialog_mode = "intro"
		_dialog_speaker = "BREWERY"
		_dialog_text = "Walk the Brew Hall, visit the Cellar, Taproom, and Hop Garden, and brew a pint."
		_dialog_action_label = "Let's brew"
	elif _near != "":
		_dialog_open = true
		_dialog_mode = "station"
		_dialog_speaker = _speaker_for(_near)
		_fill_station_dialog(_near)
	elif _dialog_mode == "hint":
		_dialog_open = true
		_dialog_speaker = "BREWERY"
		_dialog_text = "Walk up to a station or a doorway, then tap or press E."
		_dialog_action_label = "Got it"
	else:
		_dialog_open = false
		_dialog_mode = "idle"
		_dialog_speaker = "BREWERY"
		_dialog_text = ""
		_dialog_action_label = ""

	if _dialog_text != _dialog_full:
		_dialog_full = _dialog_text
		_typed = 0
		_type_t = 0.0
	if _typed < _dialog_full.length():
		_type_t += get_process_delta_time()
		while _type_t >= 0.028 and _typed < _dialog_full.length():
			_type_t -= 0.028
			_typed += 1
	if _overlay_owns_ui:
		return
	_dialog_root.visible = _dialog_open
	_dialog_name.text = _dialog_speaker
	_dialog_body.text = _dialog_full.substr(0, _typed)
	_dialog_action.text = _dialog_action_label if _dialog_action_label != "" else "Continue"
	_dialog_action.visible = (not _dialog_collapsed) and (_dialog_action_label != "" or _dialog_mode == "hint" or _dialog_mode == "intro")
	_dialog_body.visible = not _dialog_collapsed
	_dialog_hint.visible = not _dialog_collapsed
	_dialog_arrow.visible = not _dialog_collapsed
	_dialog_toggle.text = "Show" if _dialog_collapsed else "Hide"
	_dialog_toggle.visible = _dialog_open and not _mash_open
	_mash_panel.visible = _mash_open


func _fill_station_dialog(id: String) -> void:
	if DOORS.has(id):
		_dialog_text = "The doorway is open. Walk through, or tap to enter."
		_dialog_action_label = "Enter"
		return
	match id:
		"grain":
			if _step != Step.GRAIN:
				_dialog_text = "The grain is already weighed. The mash tun is next."
				_dialog_action_label = ""
			elif _grain <= 0.0:
				_dialog_text = "Pale malt, still in the sack. Weigh it until the needle sits in the band."
				_dialog_action_label = "Weigh Grain"
			else:
				_dialog_text = "A little more. Keep adding malt until the needle settles in the band."
				_dialog_action_label = "Weigh Grain"
		"mash":
			if _step == Step.GRAIN:
				_dialog_text = "Weigh the malt at the grain scale before you mash in."
				_dialog_action_label = ""
			elif _step == Step.MASH:
				_dialog_text = "The mash tun is warm. Hold the heat in the band until the mash is done."
				_dialog_action_label = "Mash & Boil"
			elif _step == Step.BOIL and _boil_t < BOIL_WAIT:
				_dialog_text = "The kettle is climbing toward a rolling boil."
				_dialog_action_label = ""
			elif _step == Step.BOIL and not _hopped:
				if _hops_picked:
					_dialog_text = "The wort is rolling. Tip in the garden hops and let the boil finish."
				else:
					_dialog_text = "The wort is rolling. Add the hops and let the boil finish."
				_dialog_action_label = "Add Hops"
			elif _step == Step.BOIL:
				_dialog_text = "Hops are in. Stay close while the boil finishes."
				_dialog_action_label = ""
			else:
				_dialog_text = "The brewhouse is quiet. The pint is waiting at the taps."
				_dialog_action_label = ""
		"ferment", "bright":
			if _step == Step.FERMENT and not _fermenting:
				_dialog_text = "The fermentor is clean and cold. Rest the batch overnight."
				_dialog_action_label = "Ferment"
			elif _fermenting:
				_dialog_text = "The beer is resting. Give it a moment."
				_dialog_action_label = ""
			elif _step == Step.POUR or _step == Step.DONE:
				_dialog_text = "The batch is already bright. Pour it at the taps."
				_dialog_action_label = ""
			else:
				_dialog_text = "Finish the boil before you walk the beer to the cellar."
				_dialog_action_label = ""
		"tap":
			if _step == Step.POUR or _step == Step.DONE:
				_dialog_text = "Pull a pint from the tap. Let it settle with a good head."
				_dialog_action_label = "Pour Pint"
			else:
				_dialog_text = "Brew the batch before you pour a pint."
				_dialog_action_label = ""
		"barrels":
			_dialog_text = "Oak barrels rest in the cool dark. The full cellar lives in the desktop brewery."
			_dialog_action_label = ""
		"board":
			_dialog_text = "The full brewery is on Mac, Windows, and Linux."
			_dialog_action_label = "Get Full Game"
		"hops":
			if _hops_picked:
				_dialog_text = "Fresh cones, still sticky with lupulin. The kettle will smell like the garden."
				_dialog_action_label = ""
			else:
				_dialog_text = "Cascade bines climb the trellis. Pick a handful of ripe cones."
				_dialog_action_label = "Pick Hops"
		"npc_mara":
			_dialog_text = "Save me a stool by the window. I came for the house pale, not the weather."
			_dialog_action_label = ""
		"npc_owen":
			_dialog_text = "If the mash sings, the pint will too. Take your time at the tun."
			_dialog_action_label = ""
		"npc_aris":
			_dialog_text = "These bines like a warm afternoon. Pick what you need, and leave the rest to climb."
			_dialog_action_label = ""
		_:
			_dialog_text = "The floor is quiet."
			_dialog_action_label = ""


func _publish_state() -> void:
	if not OS.has_feature("web"):
		return
	var payload := {
		"ready": true,
		"x": _player.global_position.x,
		"y": _player.global_position.y,
		"step": _step_name(),
		"near": _near,
		"teaser": _teaser_open(),
		"pint": _fill,
		"grain": _grain,
		"mash": _mash_held,
		"heat": _heat,
		"mash_open": _mash_open,
		"hopped": _hopped,
		"fermenting": _fermenting,
		"pouring": _pouring,
		"objective": _objective_text(),
		"dialog_open": _dialog_open and not _teaser_open(),
		"dialog_collapsed": _dialog_collapsed,
		"speaker": _dialog_speaker,
		"text": _dialog_text,
		"portrait": _dialog_speaker.substr(0, 1),
		"action": _dialog_action_label,
		"dialog_mode": _dialog_mode,
		"intro": _intro_open,
		"room": _room,
		"room_name": str(ROOM_LABEL.get(_room, "Brew Hall")),
		"banner": _banner_text if _banner_t > 0.0 else "",
		"transitioning": _transitioning,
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
	if cmd.has("interact") and bool(cmd["interact"]):
		_try_interact()
	if cmd.has("confirm") and bool(cmd["confirm"]):
		if _dialog_full != "" and _typed < _dialog_full.length():
			_typed = _dialog_full.length()
			_refresh_dialog()
		elif _near != "":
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
		if not _mash_open:
			_dialog_collapsed = true
			_refresh_dialog()
	if cmd.has("expand") and bool(cmd["expand"]):
		_dialog_collapsed = false
		_refresh_dialog()
	if cmd.has("heat") and bool(cmd["heat"]):
		_heat = clampf(_heat + 0.08, 0.0, 1.0)
	if cmd.has("cool") and bool(cmd["cool"]):
		_heat = clampf(_heat - 0.08, 0.0, 1.0)
	if cmd.has("teaser") and bool(cmd["teaser"]):
		_open_teaser()
	if cmd.has("dismiss") and bool(cmd["dismiss"]):
		_teaser_wanted = false
		_teaser.call("_dismiss")
		_sync_input_lock()
	return true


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
