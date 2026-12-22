extends CanvasLayer
class_name WallDecorEditor
## "Decorate the Back Wall" (user 12-03): hang label posters, the brewery logo sign and
## chalkboards (on-tap list) anywhere on the taproom's back wall that the taps aren't
## in front of — in a tidy row or a hodgepodge (pieces may overlap; later = in front).
## The player picks each piece's SIZE freely and PLACES it themselves: a new piece
## follows the stick / mouse until it's hung (paid for then); posters of beers that
## won cup medals / fests carry their seals + rosettes (TaproomWallDecor).
##
## Opened from the computer's Taproom tab. Shows the wall face-on (the real wall art in
## the current bar style + the real decor renderer, TaproomWallDecor) and edits
## GameManager.taproom_wall_decor live (saved with the game).
##
## Controls (pad / keyboard / mouse):
##   move the piece           left stick · WASD · arrows · drag with the mouse
##   size (smaller / bigger)  LT / RT · - / = · mouse wheel over the piece
##   select previous / next   LB / RB · Q / E · click a piece
##   edit the selected piece  A · Enter      (label, frame, size, medals, light, front, remove)
##   add a piece              X · N          → then place it: A / Enter / click hangs it, B / Esc cancels
##   done                     B · Esc
## Pieces can't cover the taps or the OPEN sign, or leave the wall.

signal closed

const MOVE_X := 120.0          # room px / s at full tilt
const MOVE_H := 85.0
const PAN := 260.0
const RESIZE_RATE := 0.7       # scale / s while a size key / trigger is held

var _wall_view: Control
var _stage: Node2D
var _face: TextureRect
var _blocks: Node2D
var _decor: TaproomWallDecor
var _info: Label
var _money: Label
var _popup: PanelContainer = null
var _sel := -1
var _placing := false          # the selected piece is new and still following the cursor
var _focus_x := 1700.0
var _drag := false
var _drag_off := Vector2.ZERO
var _blocked: Array = []
var _resize_acc := 0.0

static func open(host: Node) -> WallDecorEditor:
	var e := WallDecorEditor.new()
	host.add_child(e)
	return e

func _ready() -> void:
	layer = 96
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_blocked = blocked_rects(get_tree().current_scene)
	_build()
	if not _list().is_empty():
		_select(0)
	_refresh_info()

func _gm() -> Node:
	return get_node_or_null("/root/GameManager")

func _list() -> Array:
	return TaproomWallDecor.items()

func _cur() -> Dictionary:
	var list := _list()
	return list[_sel] if _sel >= 0 and _sel < list.size() else {}

func _changed() -> void:
	var gm := _gm()
	if gm and gm.has_signal("wall_decor_changed"):
		gm.wall_decor_changed.emit()
	_decor.bad = _sel if _placing and _sel >= 0 and not _valid(_cur()) else -1
	_decor.queue_redraw()
	_refresh_info()

# ── where pieces may go ──────────────────────────────────────────────────────
## Rects on the wall (room coords) that decor can't cover: back-wall taps (tile splash
## up to the tap row) and the OPEN/CLOSED sign.
static func blocked_rects(scene: Node) -> Array:
	var out: Array = []
	if scene == null:
		return out
	var room := scene.get_node_or_null("World/Taproom") as Node2D
	if room == null:
		return out
	for t in scene.get_tree().get_nodes_in_group("tap_handles"):
		if t is Node2D and (t as Node2D).get_parent() == room:
			var p := (t as Node2D).position
			if absf(p.y - TaproomBackWall.FLOOR_LINE) < 8.0:
				out.append(Rect2(p.x - 27.0, 18.0, 54.0, TaproomBackWall.FLOOR_LINE - 18.0))
	var sign := room.get_node_or_null("BarSign") as Node2D
	if sign:
		out.append(Rect2(sign.position + Vector2(-25, -22), Vector2(50, 38)))
	return out

func _foot(it: Dictionary) -> Rect2:
	var r := TaproomWallDecor.body_rect(it)
	if bool(it.get("lamp", false)):
		r = r.grow_individual(0, 9.0, 0, 0)
	return r

func _valid(it: Dictionary) -> bool:
	if it.is_empty():
		return false
	var r := _foot(it)
	if r.position.x < TaproomBackWall.X0 + 3.0 or r.end.x > TaproomBackWall.X1 - 3.0:
		return false
	var floor_y := TaproomBackWall.FLOOR_LINE + (26.0 if TaproomWallDecor.is_floor(it) else -3.0)
	if r.position.y < TaproomBackWall.TOP_Y + 4.0 or r.end.y > floor_y:
		return false
	for b in _blocked:
		if r.intersects(b):
			return false
	return true

## Why a piece can't hang where it is ("" = it can).
func _why_not(it: Dictionary) -> String:
	var r := _foot(it)
	for b in _blocked:
		if r.intersects(b):
			return "It can't cover the taps or the OPEN sign."
	if not _valid(it):
		return "It has to fit on the wall."
	return ""

## Move a hung piece by (dx, dh), sliding along whatever stops it. Awards hung on a
## poster (or a sign / board) go along with it.
func _try_move(it: Dictionary, dx: float, dh: float) -> void:
	var riders := _riders(it)
	var from := Vector2(float(it["x"]), float(it["h"]))
	_slide(it, dx, dh)
	for a in riders:
		_slide(a, float(it["x"]) - from.x, float(it["h"]) - from.y)

func _riders(it: Dictionary) -> Array:
	if not str(it.get("kind", "")) in ["poster", "sign", "chalkboard"]:
		return []
	return _list().slice(_list().find(it) + 1).filter(func(a): return a is Dictionary and TaproomWallDecor.is_on(a, it))

func _slide(it: Dictionary, dx: float, dh: float) -> void:
	var x0 := float(it["x"])
	var h0 := float(it["h"])
	if TaproomWallDecor.is_floor(it):
		dh = 0.0                    # pots stay on the floor
	it["x"] = x0 + dx
	it["h"] = h0 + dh
	if _valid(it):
		return
	it["h"] = h0
	if dx != 0.0 and _valid(it):
		return
	it["x"] = x0
	it["h"] = h0 + dh
	if dh != 0.0 and _valid(it):
		return
	it["h"] = h0

## A piece being placed moves freely (it may pass over the taps; it just can't be hung
## there) but stays on the wall.
func _free_move(it: Dictionary, dx: float, dh: float) -> void:
	it["x"] = float(it["x"]) + dx
	it["h"] = 0.0 if TaproomWallDecor.is_floor(it) else float(it["h"]) + dh
	# keep the whole piece (its body need not be centred on x, h) on the wall
	var r := TaproomWallDecor.body_rect(it)
	if r.position.x < TaproomBackWall.X0 + 3.0:
		it["x"] = float(it["x"]) + (TaproomBackWall.X0 + 3.0 - r.position.x)
	elif r.end.x > TaproomBackWall.X1 - 3.0:
		it["x"] = float(it["x"]) - (r.end.x - (TaproomBackWall.X1 - 3.0))
	if TaproomWallDecor.is_floor(it):
		return
	r = TaproomWallDecor.body_rect(it)
	if r.end.y > TaproomBackWall.FLOOR_LINE - 4.0:
		it["h"] = float(it["h"]) + (r.end.y - (TaproomBackWall.FLOOR_LINE - 4.0))
	r = TaproomWallDecor.body_rect(it)
	if r.position.y < TaproomBackWall.TOP_Y + 5.0:
		it["h"] = float(it["h"]) - (TaproomBackWall.TOP_Y + 5.0 - r.position.y)

## A free spot near room x `near` (rows tried at a few heights), or false.
func _place_free(it: Dictionary, near: float) -> bool:
	for dxi in range(0, 120):
		for sgn in [1.0, -1.0]:
			if dxi == 0 and sgn < 0.0:
				continue
			for h in [72.0, 92.0, 52.0, 104.0, 40.0]:
				it["x"] = near + sgn * dxi * 10.0
				it["h"] = 0.0 if TaproomWallDecor.is_floor(it) else h
				if _valid(it):
					return true
	return false

# ── UI ───────────────────────────────────────────────────────────────────────
func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 30
	root.offset_right = -30
	root.offset_top = 18
	root.offset_bottom = -18
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var title := Label.new()
	title.text = "Decorate the Back Wall"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	root.add_child(title)
	var hint := Label.new()
	hint.text = "Move: stick / WASD / drag  ·  Size: LT RT / - = / wheel  ·  Select: LB RB / Q E  ·  Edit: [A] / Enter  ·  Add: [X] / N  ·  Done: [B] / Esc"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.72, 0.65))
	root.add_child(hint)

	_wall_view = Control.new()
	_wall_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_wall_view.clip_contents = true
	_wall_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_wall_view.gui_input.connect(_on_view_input)
	root.add_child(_wall_view)
	var floor_bg := ColorRect.new()          # the floor in front of the wall
	floor_bg.color = Color(0.16, 0.13, 0.10)
	floor_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	floor_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall_view.add_child(floor_bg)
	_stage = Node2D.new()
	_wall_view.add_child(_stage)
	var gm := _gm()
	_face = TextureRect.new()
	_face.stretch_mode = TextureRect.STRETCH_TILE
	_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_face.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.position = Vector2(TaproomBackWall.X0, TaproomBackWall.TOP_Y)
	_face.scale = Vector2(0.5, 0.5)
	_face.size = Vector2(TaproomBackWall.X1 - TaproomBackWall.X0, TaproomBackWall.WALL_H) * 2.0
	_face.texture = TaproomBackWall.style_tex(str(gm.bar_style) if gm else "industrial")
	_stage.add_child(_face)
	_blocks = Node2D.new()
	_blocks.draw.connect(_draw_blocks)
	_stage.add_child(_blocks)
	_decor = TaproomWallDecor.new()
	_stage.add_child(_decor)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	root.add_child(row)
	_info = Label.new()
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info.add_theme_font_size_override("font_size", 14)
	_info.add_theme_color_override("font_color", Color(0.92, 0.9, 0.84))
	row.add_child(_info)
	_money = Label.new()
	_money.add_theme_font_size_override("font_size", 14)
	_money.add_theme_color_override("font_color", Color(0.6, 0.9, 0.55))
	row.add_child(_money)

	var bar := HBoxContainer.new()            # mouse toolbar (the pad uses the buttons above)
	bar.add_theme_constant_override("separation", 8)
	root.add_child(bar)
	for spec in [["+ Add…", _open_add_menu], ["Edit…", _open_edit_menu], ["◀ Prev", func(): _cycle(-1)],
			["Next ▶", func(): _cycle(1)], ["Smaller", func(): _resize(-1)], ["Bigger", func(): _resize(1)],
			["Hang it", _confirm_place], ["Done", _on_back]]:
		var b := Button.new()
		b.text = str(spec[0])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(86, 34)
		b.pressed.connect(spec[1])
		bar.add_child(b)

func _draw_blocks() -> void:
	var font := ThemeDB.fallback_font
	for b in _blocked:
		var r: Rect2 = b
		_blocks.draw_rect(r, Color(0.0, 0.0, 0.0, 0.45))
		_blocks.draw_rect(r, Color(0.95, 0.45, 0.35, 0.8), false, 0.8)
		var x := r.position.x - r.size.y
		while x < r.end.x:                   # hatching
			var a := Vector2(maxf(x, r.position.x), r.end.y - maxf(r.position.x - x, 0.0))
			var e := Vector2(minf(x + r.size.y, r.end.x), r.position.y + maxf(x + r.size.y - r.end.x, 0.0))
			_blocks.draw_line(a, e, Color(0.95, 0.45, 0.35, 0.35), 0.6)
			x += 7.0
		_blocks.draw_string(font, Vector2(r.position.x + 2, r.position.y + 8), "TAP" if r.size.y > 45.0 else "SIGN",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(1, 0.8, 0.7, 0.9))

func _process(dt: float) -> void:
	_layout_stage(dt)
	_money.text = "Cash $%d" % int(_cash())
	if _popup != null:
		return
	# size: triggers / - = keys, held
	var grow := _trigger(JOY_AXIS_TRIGGER_RIGHT) - _trigger(JOY_AXIS_TRIGGER_LEFT)
	grow += (1.0 if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD) or Input.is_key_pressed(KEY_BRACKETRIGHT) else 0.0)
	grow -= (1.0 if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT) or Input.is_key_pressed(KEY_BRACKETLEFT) else 0.0)
	if absf(grow) > 0.1 and _sel >= 0:
		_resize_acc += grow * RESIZE_RATE * dt
		while absf(_resize_acc) >= TaproomWallDecor.SIZE_STEP:
			var d := 1 if _resize_acc > 0.0 else -1
			_resize_acc -= d * TaproomWallDecor.SIZE_STEP
			_resize(d, true)
	else:
		_resize_acc = 0.0
	var mv := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var arrows := Vector2(
		(1.0 if Input.is_key_pressed(KEY_RIGHT) else 0.0) - (1.0 if Input.is_key_pressed(KEY_LEFT) else 0.0),
		(1.0 if Input.is_key_pressed(KEY_DOWN) else 0.0) - (1.0 if Input.is_key_pressed(KEY_UP) else 0.0))
	var v := (mv + arrows + _pad_dpad()).limit_length(1.0)
	if v.length() < 0.05:
		return
	var it := _cur()
	if not it.is_empty():
		if _placing:
			_free_move(it, v.x * MOVE_X * dt, -v.y * MOVE_H * dt)
		else:
			_try_move(it, v.x * MOVE_X * dt, -v.y * MOVE_H * dt)
		_changed()
	else:
		_focus_x += v.x * PAN * dt

func _trigger(axis: int) -> float:
	var best := 0.0
	for dev in Input.get_connected_joypads():
		best = maxf(best, Input.get_joy_axis(dev, axis))
	return best if best > 0.15 else 0.0

func _pad_dpad() -> Vector2:
	var out := Vector2.ZERO
	for dev in Input.get_connected_joypads():
		out.x += (1.0 if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_RIGHT) else 0.0) - (1.0 if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_LEFT) else 0.0)
		out.y += (1.0 if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_DOWN) else 0.0) - (1.0 if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP) else 0.0)
	return out

## Wall fills the view's height; it pans to follow the selected piece.
func _layout_stage(dt: float) -> void:
	var vs := _wall_view.size
	if vs.x <= 0.0 or vs.y <= 0.0:
		return
	var z := vs.y / (TaproomBackWall.WALL_H + 34.0)
	var it := _cur()
	if not it.is_empty() and not _drag:
		var cx := float(it["x"])
		var half := vs.x / z * 0.32
		_focus_x = clampf(_focus_x, cx - half, cx + half)
	var lo := TaproomBackWall.X0 + vs.x / z * 0.5 - 10.0
	var hi := TaproomBackWall.X1 - vs.x / z * 0.5 + 10.0
	_focus_x = clampf(_focus_x, lo, maxf(lo, hi))
	_stage.scale = Vector2(z, z)
	var want := Vector2(vs.x * 0.5 - _focus_x * z, vs.y - 24.0 - TaproomBackWall.FLOOR_LINE * z)
	_stage.position = want if dt <= 0.0 else _stage.position.lerp(want, minf(1.0, dt * 12.0))

func _view_to_room(p: Vector2) -> Vector2:
	return (p - _stage.position) / _stage.scale.x

func _hit(p: Vector2) -> int:
	var list := _list()
	for i in range(list.size() - 1, -1, -1):
		if TaproomWallDecor.body_rect(list[i]).has_point(p):
			return i
	return -1

func _on_view_input(ev: InputEvent) -> void:
	if _popup != null:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		var p := _view_to_room(mb.position)
		if _placing:
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_confirm_place()
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
				_cancel_place()
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_resize(1, true)
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_resize(-1, true)
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var hit := _hit(p)
				_select(hit)
				if hit >= 0:
					_drag = true
					_drag_off = TaproomWallDecor.centre(_list()[hit]) - p
					if mb.double_click:
						_drag = false
						_open_edit_menu()
			else:
				_drag = false
		elif mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var up := mb.button_index == MOUSE_BUTTON_WHEEL_UP
			var hit := _hit(p)
			if hit >= 0:                       # wheel over a piece = size it
				if hit != _sel:
					_select(hit)
				_resize(1 if up else -1, true)
			else:
				_focus_x += -40.0 if up else 40.0
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_LEFT:
			_focus_x -= 40.0
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
			_focus_x += 40.0
	elif ev is InputEventMouseMotion:
		var it := _cur()
		if it.is_empty():
			return
		var want := _view_to_room((ev as InputEventMouseMotion).position)
		if _placing:                            # the new piece sits under the pointer
			var c0 := TaproomWallDecor.centre(it)
			_free_move(it, want.x - c0.x, -(want.y - c0.y))
			_changed()
		elif _drag:
			want += _drag_off
			var c := TaproomWallDecor.centre(it)
			_try_move(it, want.x - c.x, -(want.y - c.y))
			_changed()

func _input(ev: InputEvent) -> void:
	if _popup != null:
		if ev.is_action_pressed("ui_cancel"):
			_close_popup()
			get_viewport().set_input_as_handled()
		return
	var handled := true
	if ev.is_action_pressed("ui_cancel"):
		_on_back()
	elif _placing:
		if _pressed(ev, JOY_BUTTON_A, KEY_ENTER) or _pressed(ev, -1, KEY_SPACE) or _pressed(ev, -1, KEY_KP_ENTER):
			_confirm_place()
		else:
			handled = false
	elif _pressed(ev, JOY_BUTTON_LEFT_SHOULDER, KEY_Q):
		_cycle(-1)
	elif _pressed(ev, JOY_BUTTON_RIGHT_SHOULDER, KEY_E):
		_cycle(1)
	elif _pressed(ev, JOY_BUTTON_X, KEY_N):
		_open_add_menu()
	elif _pressed(ev, JOY_BUTTON_A, KEY_ENTER) or _pressed(ev, -1, KEY_SPACE) or _pressed(ev, -1, KEY_KP_ENTER):
		if _sel >= 0:
			_open_edit_menu()
		else:
			_open_add_menu()
	elif _pressed(ev, -1, KEY_DELETE):
		_remove_selected()
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()

static func _pressed(ev: InputEvent, button: int, key: int) -> bool:
	if ev is InputEventJoypadButton:
		return button >= 0 and (ev as InputEventJoypadButton).pressed and (ev as InputEventJoypadButton).button_index == button
	if ev is InputEventKey:
		var k := ev as InputEventKey
		return k.pressed and not k.echo and k.keycode == key
	return false

func _on_back() -> void:
	if _placing:
		_cancel_place()
	else:
		_close()

func _select(i: int) -> void:
	if _placing:
		return
	var n := _list().size()
	_sel = i if i >= 0 and i < n else -1
	_decor.selected = _sel
	_decor.queue_redraw()
	_refresh_info()

func _cycle(d: int) -> void:
	var n := _list().size()
	if n == 0 or _placing:
		return
	_select(posmod((_sel if _sel >= 0 else (-1 if d > 0 else 0)) + d, n))

func _describe(it: Dictionary) -> String:
	var sz := "%s (%s)" % [_size_str(it), TaproomWallDecor.size_text(it)]
	var lit := " · lit" if bool(it.get("lamp", false)) else ""
	match str(it.get("kind", "")):
		"poster":
			var b := str(it.get("beer", ""))
			var aw := TaproomWallDecor.poster_awards(b)
			var n_aw: int = (aw["seals"] as Array).size() + int(aw["wins"])
			var med := ""
			if n_aw > 0:
				med = " · %s" % ("%d award%s" % [n_aw, "" if n_aw == 1 else "s"] if bool(it.get("medals", true)) else "awards hidden")
			return "Poster — %s · %s frame · %s%s%s" % [b if b != "" else "(blank)", _finish_name(it), sz, med, lit]
		"sign":
			return "Logo sign — %s · %s%s" % [_finish_name(it), sz, lit]
		"plant":
			var hd := str(it.get("holder", "basket"))
			var hn: String = TaproomWallDecor.HOLDER_NAME.get(hd, hd)
			if hd == "pot":
				hn += " (%s)" % ("white glaze" if str(it.get("finish", "")) == "white" else "terracotta")
			var grow := TaproomWallDecor.plant_growth(it)
			return "%s — %s · %s%s%s" % [_plant_name(str(it.get("plant", ""))), hn, sz,
					" · still filling out" if grow < 0.99 else "", lit]
		"greenwall":
			var acc: Array = it.get("accents", [])
			return "Living wall — %s · %d plant%s tucked in · %s%s" % [_plant_name(str(it.get("moss", ""))), acc.size(),
					"" if acc.size() == 1 else "s", sz, lit]
		"mosaic":
			return "Wood mosaic — %s, %s, %s · %s%s" % [MOSAIC_PATTERN_NAME.get(str(it.get("pattern", "")), ""),
					str(it.get("wood", "oak")).capitalize(), str(it.get("shape", "wide")), sz, lit]
		"award":
			return "%s — %s, Yr %d · %s%s" % [AwardArt.display_name(str(it.get("event", "")), str(it.get("medal", ""))),
					str(it.get("beer", "")), int(it.get("year", 1)), sz, lit]
	return "Chalkboard — beers on tap · %s%s" % [sz, lit]

const MOSAIC_PATTERN_NAME := {"rounds": "Log rounds", "endgrain": "End-grain blocks", "chevron": "Chevron planks"}

func _fp():
	return get_node_or_null("/root/ForestPlants")

func _plant_name(pid: String) -> String:
	var fp = _fp()
	return str(fp.call("plant_name", pid)) if fp else pid

func _ci() -> Node:
	return get_node_or_null("/root/CraftingInventory")

func _wood_have(key: String) -> int:
	var ci := _ci()
	return int(ci.call("get_count", key)) if ci else 0

## "" when you have the wood, else what's missing ("4 more cherry wood").
func _wood_short(need: Dictionary) -> String:
	var bits: Array = []
	for k in need:
		var miss := int(need[k]) - _wood_have(str(k))
		if miss > 0:
			bits.append("%d more %s" % [miss, str(k).replace("_", " ")])
	return ", ".join(bits)

func _take_wood(need: Dictionary) -> bool:
	if _wood_short(need) != "":
		return false
	var ci := _ci()
	if ci:
		for k in need:
			if int(need[k]) > 0:
				ci.call("remove", str(k), int(need[k]))
	return true

static func _wood_text(need: Dictionary) -> String:
	var bits: Array = []
	for k in need:
		bits.append("%d %s" % [int(need[k]), str(k).replace("_", " ")])
	return " + ".join(bits)

## Extra wood a hung mosaic needs to grow past the size it was paid for.
static func _wood_extra(it: Dictionary) -> Dictionary:
	var paid := it.duplicate()
	paid["size"] = float(it.get("paid_size", it.get("size", 1.0)))
	var now := TaproomWallDecor.mosaic_wood(it)
	var was := TaproomWallDecor.mosaic_wood(paid)
	var out := {}
	for k in now:
		var d := int(now[k]) - int(was.get(k, 0))
		if d > 0:
			out[k] = d
	return out

func _refresh_info() -> void:
	if _info == null:
		return
	var list := _list()
	var it := _cur()
	_info.remove_theme_color_override("font_color")
	_info.add_theme_color_override("font_color", Color(0.92, 0.9, 0.84))
	if _placing and not it.is_empty():
		var why := _why_not(it)
		var extra := ""
		if str(it.get("kind", "")) == "mosaic":
			var need := TaproomWallDecor.mosaic_wood(it)
			extra = " + %s" % _wood_text(need)
			var short := _wood_short(need)
			if why == "" and short != "":
				why = "Not enough wood at this size — %s. Fell some trees, or make it smaller." % short
		_info.text = "Place it:  %s   $%d%s   —  [A] / click hangs it · LT RT / - = / wheel sizes it · [B] / right-click cancels%s" % [
			_describe(it), int(TaproomWallDecor.item_cost(it)), extra, ("   ✖ " + why) if why != "" else ""]
		if why != "":
			_info.add_theme_color_override("font_color", Color(1.0, 0.6, 0.5))
	elif not it.is_empty():
		_info.text = "%d / %d   %s" % [_sel + 1, list.size(), _describe(it)]
	elif list.is_empty():
		_info.text = "The wall is bare. Add a label poster, your logo sign, a chalkboard tap list, plants from the forest, a wood mosaic or a prize you won ([X] / N)."
	else:
		_info.text = "%d pieces on the wall. Pick one with LB / RB or click it." % list.size()

static func _finish_name(it: Dictionary) -> String:
	match str(it.get("finish", "")):
		"black": return "Black"
		"wood": return "Oak"
		"gold": return "Gold" if str(it.get("kind", "")) == "poster" else "Speakeasy gold"
		"tin": return "Tin sign"
		"enamel": return "Enamel"
	return str(it.get("finish", ""))

## Grow / shrink the selected piece one SIZE_STEP (it shifts a little if it has to,
## to stay on the wall + off the taps). `quiet`: no toast when it can't (held keys).
func _resize(dir: int, quiet := false) -> bool:
	var it := _cur()
	if it.is_empty():
		return false
	var rng := TaproomWallDecor.size_range(it)
	var old := float(it.get("size", 1.0))
	var ns := clampf(snappedf(old + dir * TaproomWallDecor.SIZE_STEP, TaproomWallDecor.SIZE_STEP), rng.x, rng.y)
	if is_equal_approx(ns, old):
		return false
	it["size"] = ns
	if _placing:
		_free_move(it, 0.0, 0.0)              # keep it on the wall
		_changed()
		return true
	it["size"] = old
	var riders := _riders(it)
	var from := Vector2(float(it["x"]), float(it["h"]))
	it["size"] = ns
	if _valid(it) or _nudge(it):
		for a in riders:                            # awards on it keep their place on it
			_slide(a, float(it["x"]) + (float(a["x"]) - from.x) * ns / old - float(a["x"]),
					float(it["h"]) + (float(a["h"]) - from.y) * ns / old - float(a["h"]))
		if str(it.get("kind", "")) == "mosaic":     # bigger than it was paid for = more wood
			var extra := _wood_extra(it)
			if not extra.is_empty():
				if not _take_wood(extra):
					it["size"] = old
					if not quiet:
						_toast("A bigger mosaic needs %s." % _wood_short(extra))
					_changed()
					return false
				it["paid_size"] = ns
		_changed()
		return true
	it["size"] = old
	if not quiet:
		_toast("No room for a bigger piece here." if dir > 0 else "Can't shrink it here.")
	return false

## After a resize: find the closest valid spot around where it was.
func _nudge(it: Dictionary) -> bool:
	var x0 := float(it["x"])
	var h0 := float(it["h"])
	for r in range(1, 40):
		for d in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r), Vector2(r, r), Vector2(-r, r), Vector2(r, -r), Vector2(-r, -r)]:
			it["x"] = x0 + d.x * 3.0
			it["h"] = h0 + d.y * 3.0
			if _valid(it):
				return true
	it["x"] = x0
	it["h"] = h0
	return false

# ── placing a new piece ──────────────────────────────────────────────────────
func _start_place(it: Dictionary, at := Vector2.INF) -> void:
	var list := _list()
	it["x"] = _focus_x if at == Vector2.INF else at.x
	it["h"] = 70.0 if at == Vector2.INF else at.y
	_free_move(it, 0.0, 0.0)
	list.append(it)
	_sel = list.size() - 1
	_placing = true
	_decor.selected = _sel
	_changed()

func _confirm_place() -> void:
	if not _placing:
		return
	var it := _cur()
	var why := _why_not(it)
	if why != "":
		_toast(why)
		return
	var kind := str(it.get("kind", ""))
	# what the piece is made of: plants out of the collection, wood off the pile
	var fp = _fp()
	var plants := TaproomWallDecor.plants_in(it)
	if fp:
		for pid in plants:
			if int(fp.call("count", pid)) < int(plants[pid]):
				_toast("You need %d %s for that — dig more in the forest." % [int(plants[pid]), _plant_name(str(pid))])
				return
	var wood: Dictionary = TaproomWallDecor.mosaic_wood(it) if kind == "mosaic" else {}
	if not wood.is_empty() and _wood_short(wood) != "":
		_toast("Not enough wood — %s. Fell some trees, or make it smaller." % _wood_short(wood))
		return
	if not _spend(TaproomWallDecor.item_cost(it)):
		_cancel_place()
		return
	if fp:
		for pid in plants:
			fp.call("take", pid, int(plants[pid]))
	if not wood.is_empty():
		_take_wood(wood)
		it["paid_size"] = float(it.get("size", 1.0))
	if kind == "plant":
		it["day"] = TaproomWallDecor._today()
	_placing = false
	_changed()

func _cancel_place() -> void:
	if not _placing:
		return
	var list := _list()
	if _sel >= 0 and _sel < list.size():
		list.remove_at(_sel)
	_placing = false
	_sel = -1
	_select(list.size() - 1)
	_changed()

# ── popups ───────────────────────────────────────────────────────────────────
func _open_popup(title: String) -> VBoxContainer:
	_close_popup()
	_drag = false
	_popup = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.09, 0.07, 0.98)
	sb.border_color = Color(0.85, 0.68, 0.38)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	_popup.add_theme_stylebox_override("panel", sb)
	_popup.set_anchors_preset(Control.PRESET_CENTER)
	_popup.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_popup.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_popup)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_popup.add_child(v)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 18)
	t.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	v.add_child(t)
	return v

func _btn(v: Container, text: String, cb: Callable, disabled := false, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 36) if v is VBoxContainer else Vector2(146, 36)
	b.disabled = disabled
	b.tooltip_text = tip
	if cb.is_valid():
		b.pressed.connect(cb)
	v.add_child(b)
	return b

func _focus_first(v: VBoxContainer) -> void:
	for c in v.get_children():
		if c is Button and not (c as Button).disabled:
			(c as Button).call_deferred("grab_focus")
			return

func _close_popup() -> void:
	if _popup != null and is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null

func _cash() -> float:
	var eco := get_node_or_null("/root/EconomyManager")
	return float(eco.get("money")) if eco else 0.0

func _spend(amount: float) -> bool:
	var eco := get_node_or_null("/root/EconomyManager")
	if eco == null:
		return true
	if not eco.can_afford(amount):
		_toast("That costs $%d." % int(amount))
		return false
	return eco.spend_money(amount)

func _toast(msg: String) -> void:
	var gm := _gm()
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 3.0)
	if _info:
		_info.text = msg

func _open_add_menu() -> void:
	if _placing:
		return
	var v := _open_popup("Add to the wall")
	var beers := TaproomWallDecor.label_recipes()
	var gm := _gm()
	var logo: Dictionary = gm.get("brewery_logo") if gm else {}
	_btn(v, "Label poster   $%d" % int(TaproomWallDecor.COST["poster"]), _open_beer_menu.bind(-1), beers.is_empty(),
			"Design a label in the livery editor first" if beers.is_empty() else "Print one of your beer labels as a poster")
	_btn(v, "Logo sign   $%d" % int(TaproomWallDecor.COST["sign"]), _add.bind("sign", ""),
			(logo.get("elements", []) as Array).is_empty(), "Your brewery logo on a round plaque")
	_btn(v, "Chalkboard — beers on tap   $%d" % int(TaproomWallDecor.COST["chalkboard"]), _add.bind("chalkboard", ""))
	var fp = _fp()
	var n_pl: int = int(fp.call("total")) if fp else 0
	_btn(v, "Plant…   (%d in your collection)" % n_pl, _open_plant_menu.bind(-1), n_pl == 0,
			"Dig wild plants in the forest first" if n_pl == 0 else "Hang a plant in a basket or planter, or stand it in a pot")
	_btn(v, "Living wall…   $%d + %d moss" % [int(TaproomWallDecor.GREENWALL_COST), TaproomWallDecor.GREENWALL_MOSS], _open_greenwall_menu,
			n_pl == 0, "A framed moss panel; tuck more plants into it after")
	var n_won := TaproomWallDecor.awards_to_hang().size()
	_btn(v, "Trophy or medal…   (%d to put up)" % n_won, _open_award_menu.bind({}), n_won == 0,
			"Win a CUP medal or a FEST first" if AwardArt.won().is_empty() else ("They're all on the wall" if n_won == 0 else "Show off a prize one of your beers won"))
	_btn(v, "Wood mosaic…   (paid in wood)", _open_mosaic_menu, false, "Log rounds, end grain or chevron, from the trees you cut")
	_btn(v, "Table & bar plants…   (small pots)", _open_spot_menu.bind(false), false,
			"Small pots in the middle of the tables and on the bar between the seats")
	_btn(v, "Hanging baskets…   (from the ceiling)", _open_spot_menu.bind(true), false,
			"Baskets hung above the tables and over the bar")
	_btn(v, "Cancel", _close_popup)
	_focus_first(v)

# ── table & bar plants (TablePlants) ─────────────────────────────────────────
func _taproom() -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null("World/Taproom") if sc else null

func _tp_set(id: String, e: Dictionary) -> void:
	var gm := _gm()
	if gm == null:
		return
	if e.is_empty():
		gm.taproom_table_plants.erase(id)
	else:
		gm.taproom_table_plants[id] = e
	gm.table_plants_changed.emit()

func _open_spot_menu(hang := false) -> void:
	var v := _open_popup("Hanging baskets" if hang else "Plants on the tables & bar")
	var hint := Label.new()
	hint.text = "A basket hung from the ceiling above a table, or over the bar between two seats." if hang else "A small pot in the middle of a table, or on the bar between two seats."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.72, 0.65))
	v.add_child(hint)
	var room := _taproom()
	var spots := TablePlants.spots(room, hang)
	var box := _list_box(v, spots.size())
	for s in spots:
		var id := str(s["id"])
		var cur := TablePlants.at(get_tree(), id)
		var b := _btn(box, "%s — %s" % [str(s["label"]), _plant_name(str(cur["plant"])) if not cur.is_empty() else "empty"],
				_open_spot.bind(id, str(s["label"])))
		var fp = _fp()
		if not cur.is_empty() and fp:
			b.add_theme_color_override("font_color", fp.call("rarity_color", str(cur["plant"])))
	if spots.is_empty():
		var l := Label.new()
		l.text = "No tables or bar seats in the taproom yet."
		v.add_child(l)
	var orph := TablePlants.orphans(room) if room else []
	if not orph.is_empty():
		_btn(v, "Take back %d plant(s) from seats that are gone" % orph.size(), _take_back_orphans.bind(orph))
	_btn(v, "Back", _open_add_menu)
	_focus_any(v)

func _open_spot(id: String, label: String) -> void:
	var cur := TablePlants.at(get_tree(), id)
	if cur.is_empty():
		_open_spot_plants(id, label, "")
		return
	var v := _open_popup("%s — %s" % [label, _plant_name(str(cur["plant"]))])
	_btn(v, "Swap the plant", _open_spot_plants.bind(id, label, str(cur.get("pot", TablePlants.holders(id)[0]))),
			_owned_plants().is_empty(), "No other plants in your collection" if _owned_plants().is_empty() else "")
	for h in TablePlants.holders(id):
		if str(h) != str(cur.get("pot", "")):
			_btn(v, ("Change to: %s   $%d" if TablePlants.is_hang(id) else "Change to a %s pot   $%d")
					% [TablePlants.holder_name(id, str(h)).to_lower() if not TablePlants.is_hang(id) else TablePlants.holder_name(id, str(h)),
					int(TablePlants.holder_cost(id, str(h)))], _spot_change_pot.bind(id, str(h)))
	_btn(v, "Take it off (the plant goes back to your collection)", _spot_take_off.bind(id))
	_btn(v, "Back", _open_spot_menu.bind(TablePlants.is_hang(id)))
	_focus_first(v)

## Pick the plant for a spot (pot "" = new: pick the pot after; else a swap, same pot).
func _open_spot_plants(id: String, label: String, pot: String) -> void:
	var v := _open_popup("%s — which plant?" % label)
	var owned := _owned_plants()
	var box := _list_box(v, owned.size())
	for pid in owned:
		if pot == "":
			_plant_btn(box, pid, _open_spot_pots.bind(id, label, pid))
		else:
			_plant_btn(box, pid, _spot_put.bind(id, pid, pot, 0.0))
	if owned.is_empty():
		var l := Label.new()
		l.text = "No plants yet — dig some up in the forest."
		v.add_child(l)
	_btn(v, "Back", _open_spot_menu.bind(TablePlants.is_hang(id)))
	_focus_any(v)

func _open_spot_pots(id: String, label: String, pid: String) -> void:
	var hang := TablePlants.is_hang(id)
	var v := _open_popup("%s — %s, %s" % [label, _plant_name(pid), "hung in what?" if hang else "in what pot?"])
	for pot in TablePlants.holders(id):
		_btn(v, ("%s   $%d" if hang else "%s pot   $%d") % [TablePlants.holder_name(id, str(pot)), int(TablePlants.holder_cost(id, str(pot)))],
				_spot_put.bind(id, pid, str(pot), TablePlants.holder_cost(id, str(pot))))
	_btn(v, "Back", _open_spot_plants.bind(id, label, ""))
	_focus_first(v)

## Pot `pid` at spot `id` (paying `cost`); a plant already there goes back to the collection.
func _spot_put(id: String, pid: String, pot: String, cost: float) -> void:
	var fp = _fp()
	if fp == null or int(fp.call("count", pid)) <= 0:
		_toast("You don't have a %s." % _plant_name(pid))
		return
	if cost > 0.0 and not _spend(cost):
		return
	fp.call("take", pid, 1)
	var old := TablePlants.at(get_tree(), id)
	if not old.is_empty():
		fp.call("give", str(old["plant"]), 1)
	_tp_set(id, {"plant": pid, "pot": pot})
	_toast(("Hung a %s." if TablePlants.is_hang(id) else "Potted a %s.") % _plant_name(pid))
	_open_spot_menu(TablePlants.is_hang(id))

func _spot_change_pot(id: String, pot: String) -> void:
	var cur := TablePlants.at(get_tree(), id)
	if cur.is_empty() or not _spend(TablePlants.holder_cost(id, pot)):
		return
	var e := cur.duplicate()
	e["pot"] = pot
	_tp_set(id, e)
	_open_spot_menu(TablePlants.is_hang(id))

func _spot_take_off(id: String) -> void:
	var cur := TablePlants.at(get_tree(), id)
	var fp = _fp()
	if not cur.is_empty() and fp:
		fp.call("give", str(cur["plant"]), 1)
		_toast("%s back in your collection." % _plant_name(str(cur["plant"])))
	_tp_set(id, {})
	_open_spot_menu(TablePlants.is_hang(id))

func _take_back_orphans(ids: Array) -> void:
	var fp = _fp()
	for id in ids:
		var cur := TablePlants.at(get_tree(), str(id))
		if not cur.is_empty() and fp:
			fp.call("give", str(cur["plant"]), 1)
		_tp_set(str(id), {})
	_open_spot_menu()

## Buttons into a 2-column grid when the list is long (so it fits on screen).
func _list_box(v: VBoxContainer, n: int) -> Container:
	if n <= 7:
		return v
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	v.add_child(g)
	return g

func _focus_any(n: Node) -> void:
	for c in n.get_children():
		if c is Button and not (c as Button).disabled:
			(c as Button).call_deferred("grab_focus")
			return
		if c is Container and c.get_child_count() > 0:
			for cc in c.get_children():
				if cc is Button and not (cc as Button).disabled:
					(cc as Button).call_deferred("grab_focus")
					return

func _owned_plants(filter: Callable = Callable()) -> Array:
	var fp = _fp()
	var out: Array = []
	if fp == null:
		return out
	for pid in fp.ORDER:
		if int(fp.call("count", pid)) > 0 and (not filter.is_valid() or filter.call(pid)):
			out.append(str(pid))
	return out

func _plant_label(pid: String) -> String:
	var fp = _fp()
	return "%s  ×%d   · %s" % [_plant_name(pid), int(fp.call("count", pid)) if fp else 0, str(fp.call("rarity_name", pid)) if fp else ""]

func _plant_btn(box: Container, pid: String, cb: Callable) -> void:
	var b := _btn(box, _plant_label(pid), cb)
	b.custom_minimum_size = Vector2(300, 34)
	var fp = _fp()
	if fp:
		b.add_theme_color_override("font_color", fp.call("rarity_color", pid))

## Pick a plant: for a new piece (idx −1 → then its holder), to swap into a plant piece,
## or to tuck into a living wall (greenwall idx).
func _open_plant_menu(idx: int, tuck := false) -> void:
	var fp = _fp()
	var title := "Which plant?" if idx < 0 else ("Tuck which plant in?" if tuck else "Swap in which plant?")
	var v := _open_popup(title)
	if fp:
		var hint := Label.new()
		hint.text = "Found %d of %d kinds in the forest. The rarer the colour, the harder to find." % [int(fp.call("found_count")), (fp.ORDER as Array).size()]
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", Color(0.75, 0.72, 0.65))
		v.add_child(hint)
	var owned := _owned_plants()
	var box := _list_box(v, owned.size())
	for pid in owned:
		if idx < 0:
			_plant_btn(box, pid, _open_holder_menu.bind(pid))
		elif tuck:
			_plant_btn(box, pid, func():
				var list := _list()
				if idx < list.size() and fp.call("take", pid, 1):
					((list[idx] as Dictionary)["accents"] as Array).append(pid)
				_close_popup()
				_changed())
		else:
			_plant_btn(box, pid, func():
				var list := _list()
				if idx < list.size() and fp.call("take", pid, 1):
					var it: Dictionary = list[idx]
					fp.call("give", str(it.get("plant", "")), 1)
					it["plant"] = pid
					it["day"] = TaproomWallDecor._today()
				_close_popup()
				_changed())
	if owned.is_empty():
		var l := Label.new()
		l.text = "No plants yet — dig some up in the forest."
		v.add_child(l)
	_btn(v, "Cancel", _close_popup)
	_focus_any(v)

func _open_holder_menu(pid: String) -> void:
	var v := _open_popup("%s — in what?" % _plant_name(pid))
	var hc: Dictionary = TaproomWallDecor.HOLDER_COST
	_btn(v, "Hanging basket (wall bracket)   $%d" % int(hc["basket"]), _add_plant.bind(pid, "basket", "terracotta"))
	_btn(v, "Wall planter box   $%d" % int(hc["planter"]), _add_plant.bind(pid, "planter", "terracotta"))
	_btn(v, "Floor pot — terracotta   $%d" % int(hc["pot_terracotta"]), _add_plant.bind(pid, "pot", "terracotta"))
	_btn(v, "Floor pot — white glaze   $%d" % int(hc["pot_white"]), _add_plant.bind(pid, "pot", "white"))
	_btn(v, "Back", _open_plant_menu.bind(-1))
	_focus_first(v)

func _add_plant(pid: String, holder: String, finish: String) -> void:
	_close_popup()
	var it := TaproomWallDecor.new_item("plant")
	it["plant"] = pid
	it["holder"] = holder
	it["finish"] = finish
	var eco := get_node_or_null("/root/EconomyManager")
	if eco and not eco.can_afford(TaproomWallDecor.item_cost(it)):
		_toast("That costs $%d." % int(TaproomWallDecor.item_cost(it)))
		return
	_start_place(it)

func _open_greenwall_menu() -> void:
	var v := _open_popup("Living wall — which moss?")
	var hint := Label.new()
	hint.text = "A framed panel planted with %d mosses. Tuck ferns and trailers into it after (Edit)." % TaproomWallDecor.GREENWALL_MOSS
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.72, 0.65))
	v.add_child(hint)
	var fp = _fp()
	var any := false
	for pid in ["cushion_moss", "rust_moss", "ghost_moss"]:
		var have: int = int(fp.call("count", pid)) if fp else 0
		if have <= 0 and not (fp and (fp.get("found") as Dictionary).has(pid)):
			continue
		any = true
		var b := _btn(v, "%s   (you have %d of %d)" % [_plant_name(pid), have, TaproomWallDecor.GREENWALL_MOSS],
				_add_greenwall.bind(pid), have < TaproomWallDecor.GREENWALL_MOSS)
		if fp:
			b.add_theme_color_override("font_color", fp.call("rarity_color", pid))
	if not any:
		var l := Label.new()
		l.text = "You need moss — it grows on damp rock by the water in the forest."
		v.add_child(l)
	_btn(v, "Cancel", _close_popup)
	_focus_first(v)

func _untuck(idx: int) -> void:
	var list := _list()
	var fp = _fp()
	if idx >= 0 and idx < list.size() and fp:
		var acc: Array = (list[idx] as Dictionary).get("accents", [])
		if not acc.is_empty():
			fp.call("give", str(acc.pop_back()), 1)
	_close_popup()
	_changed()

func _add_greenwall(moss: String) -> void:
	_close_popup()
	var it := TaproomWallDecor.new_item("greenwall")
	it["moss"] = moss
	var eco := get_node_or_null("/root/EconomyManager")
	if eco and not eco.can_afford(TaproomWallDecor.item_cost(it)):
		_toast("That costs $%d." % int(TaproomWallDecor.item_cost(it)))
		return
	_start_place(it)

## One screen of cyclers (pad-friendly): pattern ▸ wood ▸ shape, then place it.
func _open_mosaic_menu() -> void:
	var v := _open_popup("Wood mosaic")
	var it := TaproomWallDecor.new_item("mosaic")
	# (user 12-08) "be able to see an example of what it looks like before adding":
	# the real mosaic art, face-on, at its true shape + wood, redrawn on every change
	var pv := MosaicPreview.new()
	pv.it = it
	v.add_child(pv)
	var info := Label.new()
	info.add_theme_font_size_override("font_size", 12)
	var refresh := func():
		var need := TaproomWallDecor.mosaic_wood(it)
		var short := _wood_short(need)
		var have: Array = []
		for k in TaproomWallDecor.WOOD_ITEM.values():
			have.append("%d %s" % [_wood_have(str(k)), str(k).replace("_wood", "")])
		info.text = "At %s it takes %s (+ $%d glue & board).\nYou have %s.%s" % [TaproomWallDecor.size_text(it), _wood_text(need),
				int(TaproomWallDecor.MOSAIC_COST), ", ".join(have), ("\nShort " + short + " — fell some trees, or size it down.") if short != "" else ""]
		info.add_theme_color_override("font_color", Color(1.0, 0.65, 0.5) if short != "" else Color(0.75, 0.9, 0.7))
		pv.queue_redraw()
	var cyc := func(label: String, key: String, opts: Array, names: Callable) -> Button:
		var b := _btn(v, "", Callable())
		var upd := func(): b.text = "%s: %s  ▸" % [label, names.call(str(it[key]))]
		upd.call()
		b.pressed.connect(func():
			it[key] = opts[(opts.find(str(it[key])) + 1) % opts.size()]
			upd.call()
			refresh.call())
		return b
	cyc.call("Pattern", "pattern", TaproomWallDecor.MOSAIC_PATTERNS, func(s): return MOSAIC_PATTERN_NAME.get(s, s))
	cyc.call("Wood", "wood", TaproomWallDecor.MOSAIC_WOODS, func(s): return "Mixed (oak, cherry + cork)" if s == "mixed" else str(s).capitalize())
	cyc.call("Shape", "shape", TaproomWallDecor.MOSAIC_SHAPE_ORDER, func(s): return str(s).capitalize())
	v.add_child(info)
	refresh.call()
	_btn(v, "Place it (size it with LT / RT)", func():
		_close_popup()
		var eco := get_node_or_null("/root/EconomyManager")
		if eco and not eco.can_afford(TaproomWallDecor.item_cost(it)):
			_toast("That costs $%d." % int(TaproomWallDecor.item_cost(it)))
			return
		_start_place(it))
	_btn(v, "Cancel", _close_popup)
	_focus_first(v)

## Pick a prize to put up. `poster` = start it on that poster (only its beer's prizes).
func _open_award_menu(poster: Dictionary, page := 0) -> void:
	var v := _open_popup("Which prize?")
	var rows := TaproomWallDecor.awards_to_hang(str(poster.get("beer", "")))
	const PER := 10
	var show_rows := rows.slice(page * PER, (page + 1) * PER)
	var box := _list_box(v, show_rows.size())
	for a in show_rows:
		var b := _btn(box, "%s\n%s, Yr %d" % [AwardArt.display_name(a["event"], a["medal"]), a["beer"], a["year"]], func():
			_close_popup()
			var it := TaproomWallDecor.award_item(a)
			if poster.is_empty():
				_start_place(it)
				return
			it["shelf"] = false                    # it leans on the frame
			var r := TaproomWallDecor.body_rect(poster)
			_start_place(it, Vector2(r.end.x - r.size.x * 0.2, TaproomBackWall.FLOOR_LINE - (r.end.y - r.size.y * 0.25))))
		b.custom_minimum_size = Vector2(300, 48)
		b.icon = AwardArt.texture(a["art"])
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		b.expand_icon = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if rows.size() > PER:
		_btn(v, "More…  (%d of %d)" % [page + 1, ceili(rows.size() / float(PER))], _open_award_menu.bind(poster, (page + 1) % ceili(rows.size() / float(PER))))
	_btn(v, "Cancel", _close_popup)
	_focus_any(v)

## Pick the beer for a new poster (idx -1) or reprint an existing one. Award-winners
## say so (their posters carry the medals).
func _open_beer_menu(idx: int) -> void:
	var v := _open_popup("Which label?" if idx < 0 else "Reprint with which label?")
	for b in TaproomWallDecor.label_recipes():
		var aw := TaproomWallDecor.poster_awards(str(b))
		var tag := ""
		var seals: Array = aw["seals"]
		if not seals.is_empty() or int(aw["wins"]) > 0:
			var bits: Array = []
			for s in seals:
				bits.append(str(s))
			if int(aw["wins"]) > 0:
				bits.append("%d fest win%s" % [int(aw["wins"]), "" if int(aw["wins"]) == 1 else "s"])
			tag = "   🏅 " + ", ".join(bits)
		if idx < 0:
			_btn(v, str(b) + tag, _add.bind("poster", str(b)))
		else:
			_btn(v, str(b) + tag, func():
				var list := _list()
				if idx < list.size():
					(list[idx] as Dictionary)["beer"] = str(b)
				_close_popup()
				_changed())
	_btn(v, "Cancel", _close_popup)
	_focus_first(v)

## New piece → it follows the stick / mouse until the player hangs it.
func _add(kind: String, beer: String) -> void:
	_close_popup()
	var it := TaproomWallDecor.new_item(kind)
	if kind == "poster":
		it["beer"] = beer
		it["medals"] = true
	var eco := get_node_or_null("/root/EconomyManager")
	if eco and not eco.can_afford(TaproomWallDecor.item_cost(it)):
		_toast("That costs $%d." % int(TaproomWallDecor.item_cost(it)))
		return
	_start_place(it)

func _open_edit_menu() -> void:
	if _placing:
		return
	var it := _cur()
	if it.is_empty():
		_open_add_menu()
		return
	var list := _list()
	var kind := str(it.get("kind", ""))
	var v := _open_popup(_describe(it))
	if kind == "poster":
		_btn(v, "Change label…", _open_beer_menu.bind(_sel))
		var n_aw := TaproomWallDecor.awards_to_hang(str(it.get("beer", ""))).size() if str(it.get("beer", "")) != "" else 0
		_btn(v, "Put its trophy or medal on it…  (%d)" % n_aw, _open_award_menu.bind(it), n_aw == 0,
				"This beer has no prizes waiting to go up" if n_aw == 0 else "It moves along with the poster")
	if kind == "award" and AwardArt.is_cup(str(it.get("event", ""))):
		var shb := _btn(v, "", Callable())
		var shu := func(): shb.text = "Shelf: %s  ▸" % ("oak" if bool(it.get("shelf", true)) else "none (stands on a frame)")
		shu.call()
		shb.pressed.connect(func():
			it["shelf"] = not bool(it.get("shelf", true))
			if not _valid(it) and not _nudge(it):
				it["shelf"] = not bool(it["shelf"])
				_toast("No room for a shelf here.")
			shu.call()
			_changed())
	if kind == "plant":
		_btn(v, "Swap the plant…", _open_plant_menu.bind(_sel), _owned_plants().is_empty(), "Your other plants")
		if str(it.get("holder", "")) == "pot":
			var pb := _btn(v, "", Callable())
			var pupd := func(): pb.text = "Pot: %s  ▸" % ("white glaze" if str(it.get("finish", "")) == "white" else "terracotta")
			pupd.call()
			pb.pressed.connect(func():
				it["finish"] = "terracotta" if str(it.get("finish", "")) == "white" else "white"
				pupd.call()
				_changed())
	elif kind == "greenwall":
		var acc: Array = it.get("accents", [])
		_btn(v, "Tuck a plant in…  (%d / %d)" % [acc.size(), TaproomWallDecor.GREENWALL_MAX_ACCENTS], _open_plant_menu.bind(_sel, true),
				acc.size() >= TaproomWallDecor.GREENWALL_MAX_ACCENTS or _owned_plants().is_empty())
		_btn(v, "Take the last plant out", _untuck.bind(_sel), acc.is_empty())
	elif kind == "mosaic":
		var wl := Label.new()
		wl.add_theme_font_size_override("font_size", 12)
		wl.add_theme_color_override("font_color", Color(0.8, 0.75, 0.62))
		wl.text = "Made of %s. Sizing it up takes more wood; sizing down gives none back." % _wood_text(TaproomWallDecor.mosaic_wood(it))
		wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wl.custom_minimum_size = Vector2(300, 0)
		v.add_child(wl)
	if kind in ["poster", "sign"]:
		var fb := _btn(v, "Finish: %s  ▸" % _finish_name(it), Callable())
		fb.pressed.connect(func():
			var arr: Array = TaproomWallDecor.POSTER_FINISHES if kind == "poster" else TaproomWallDecor.SIGN_FINISHES
			it["finish"] = arr[(arr.find(str(it.get("finish", arr[0]))) + 1) % arr.size()]
			fb.text = "Finish: %s  ▸" % _finish_name(it)
			_changed())
	var size_lbl := Label.new()
	size_lbl.add_theme_font_size_override("font_size", 13)
	size_lbl.text = "Size: %s  (%s)" % [_size_str(it), TaproomWallDecor.size_text(it)]
	v.add_child(size_lbl)
	var sz_row := HBoxContainer.new()
	sz_row.add_theme_constant_override("separation", 8)
	v.add_child(sz_row)
	for d in [-1, 1]:
		var sb := _btn(sz_row, "– Smaller" if d < 0 else "+ Bigger", Callable())
		sb.pressed.connect(func():
			_resize(d)
			size_lbl.text = "Size: %s  (%s)" % [_size_str(it), TaproomWallDecor.size_text(it)])
	if kind == "poster":
		var mb := _btn(v, _medals_text(it), Callable())
		mb.pressed.connect(func():
			it["medals"] = not bool(it.get("medals", true))
			mb.text = _medals_text(it)
			_changed())
		var lines: Array = TaproomWallDecor.poster_awards(str(it.get("beer", "")))["lines"]
		if not lines.is_empty():
			var al := Label.new()
			al.text = "\n".join(lines.slice(0, 4)) + ("\n…" if lines.size() > 4 else "")
			al.add_theme_font_size_override("font_size", 12)
			al.add_theme_color_override("font_color", Color(0.95, 0.8, 0.45))
			v.add_child(al)
	var lb := _btn(v, _lamp_text(it), Callable())
	lb.visible = not TaproomWallDecor.is_floor(it)
	lb.pressed.connect(func():
		if not bool(it.get("lamp", false)):
			it["lamp"] = true
			if not _valid(it) and not _nudge(it):
				it["lamp"] = false
				_toast("No room for a light above it here.")
				return
			if not _spend(TaproomWallDecor.LAMP_COST):
				it["lamp"] = false
				return
		else:
			it["lamp"] = false
		lb.text = _lamp_text(it)
		_changed())
	_btn(v, "Bring to front", func():
		list.erase(it)
		list.append(it)
		_select(list.size() - 1)
		_close_popup()
		_changed())
	_btn(v, "Take it down", func():
		_close_popup()
		_remove_selected())
	_btn(v, "Back", _close_popup)
	_focus_first(v)

static func _medals_text(it: Dictionary) -> String:
	var aw := TaproomWallDecor.poster_awards(str(it.get("beer", "")))
	if (aw["seals"] as Array).is_empty() and int(aw["wins"]) == 0:
		return "Medals: none won yet"
	return "Medals: shown on the poster" if bool(it.get("medals", true)) else "Medals: hidden"

static func _lamp_text(it: Dictionary) -> String:
	return "Picture light: ON" if bool(it.get("lamp", false)) else "Picture light: off  (add $%d)" % int(TaproomWallDecor.LAMP_COST)

func _remove_selected() -> void:
	if _placing:
		_cancel_place()
		return
	var list := _list()
	if _sel < 0 or _sel >= list.size():
		return
	var it: Dictionary = list[_sel]
	var plants := TaproomWallDecor.plants_in(it)       # plants go back on the shelf
	var fp = _fp()
	if fp and not plants.is_empty():
		for pid in plants:
			fp.call("give", pid, int(plants[pid]))
		_toast("The plants go back in your collection.")
	elif str(it.get("kind", "")) == "mosaic":
		_toast("Taken down. The wood was glued — it's scrap now.")
	list.remove_at(_sel)
	_select(mini(_sel, list.size() - 1))
	_changed()

func _close() -> void:
	_cancel_place()
	_close_popup()
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	_changed()
	closed.emit()
	queue_free()

static func _size_str(it: Dictionary) -> String:
	return "%s×" % str(snappedf(float(it.get("size", 1.0)), 0.01))

## A face-on look at a wood mosaic before you make it (user 12-08): the same seamless
## Blender tile the wall uses, clipped to the chosen shape, on a strip of back wall,
## with a 1 m bar so the size reads.
class MosaicPreview extends Control:
	var it: Dictionary = {}
	const K := 100.0                    # preview px per metre
	func _init() -> void:
		custom_minimum_size = Vector2(300, 190)
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var area := Rect2(Vector2.ZERO, size)
		draw_rect(area, Color(0.33, 0.27, 0.22))                       # back wall
		for i in range(1, 8):                                          # board seams
			var y := area.size.y * i / 8.0
			draw_line(Vector2(0, y), Vector2(area.size.x, y), Color(0.27, 0.22, 0.18), 1.0)
		var dm: Vector2 = TaproomWallDecor.MOSAIC_SHAPES.get(str(it.get("shape", "wide")), Vector2(1.6, 0.9))
		var half := dm * K * 0.5
		var c := Vector2(area.size.x * 0.5, area.size.y * 0.5 - 8.0)
		var poly := PackedVector2Array()
		if str(it.get("shape", "")) == "round":
			for i in 48:
				var a := TAU * i / 48.0
				poly.append(c + Vector2(cos(a) * half.x, sin(a) * half.y))
		else:
			poly.append_array([c - half, c + Vector2(half.x, -half.y), c + half, c + Vector2(-half.x, half.y)])
		var sh := PackedVector2Array()
		for p in poly:
			sh.append(p + Vector2(4, 5))
		draw_colored_polygon(sh, Color(0, 0, 0, 0.35))
		var nm := TaproomWallDecor.sprite_name(it)
		var m: Dictionary = TaproomWallDecor.meta().get(nm, {})
		var tex := TaproomWallDecor.sprite(nm)
		if tex != null and not m.is_empty():
			# one tile = (w / scale) game px on the wall = that / 54.7 m
			var tile := Vector2(float(m["w"]), float(m["h"])) / float(m.get("scale", 3)) / TaproomWallDecor.S * K
			var uvs := PackedVector2Array()
			for p in poly:
				uvs.append((p - c) / tile)
			draw_polygon(poly, PackedColorArray([Color.WHITE]), uvs, tex)
		else:
			draw_colored_polygon(poly, Color(0.55, 0.4, 0.25))
		var edge := poly.duplicate()
		edge.append(poly[0])
		draw_polyline(edge, Color(0.09, 0.06, 0.04, 0.95), 2.0, true)
		# 1 m scale bar
		var y0 := area.size.y - 12.0
		var x0 := 10.0
		draw_line(Vector2(x0, y0), Vector2(x0 + K, y0), Color(0.95, 0.88, 0.7), 2.0)
		for x in [x0, x0 + K]:
			draw_line(Vector2(x, y0 - 4), Vector2(x, y0 + 4), Color(0.95, 0.88, 0.7), 2.0)
		draw_string(ThemeDB.fallback_font, Vector2(x0 + K + 6.0, y0 + 4.0), "1 m", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.88, 0.7))
		draw_string(ThemeDB.fallback_font, Vector2(0, 14), "Preview", HORIZONTAL_ALIGNMENT_RIGHT, area.size.x - 6.0, 11, Color(0.85, 0.8, 0.7, 0.8))
