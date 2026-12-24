extends Control
class_name HudGrip
## hud_grip.gd — makes a HUD panel movable + resizable (user 12-08: "during service
## have players to be able to move the HUDs, and make them bigger or smaller").
##
## A see-through Control laid over `panel` on the same CanvasLayer. The panel itself is
## never touched: the WHOLE layer is moved / scaled (CanvasLayer offset + scale, scaled
## about the panel's centre), so its own layout code keeps working.
##   mouse: drag the panel to move it · drag the ◢ corner or scroll over it to resize
##          · right-click or double-click to put it back
##   pad:   PadUI's cursor (right stick) + hold R3 = the same drag; R3 on the corner sizes
## Layout is a player preference, not save data: user://hud_layout.cfg, per `key`.

const CFG := "user://hud_layout.cfg"
const MIN_S := 0.6
const MAX_S := 2.0
const CORNER := 18.0

var layer: CanvasLayer = null
var panel: Control = null
var key := ""
var frac := Vector2(0.5, 0.5)
var click_area: Control = null        # part of the panel that keeps its own clicks + wheel
var s := 1.0
var off := Vector2.ZERO               # drag offset, screen px
var _hover := false
var _mode := ""                       # "", "move", "size"
var _m0 := Vector2.ZERO
var _off0 := Vector2.ZERO
var _s0 := 1.0
var _d0 := 1.0

## `anchor_frac`: the point of the panel that stays put while it grows or is sized
## (0,0 = top-left for a list that grows down; 0.5,1 = bottom-centre for one that grows up).
static func attach(p_layer: CanvasLayer, p_panel: Control, p_key: String, anchor_frac := Vector2(0.5, 0.5)) -> HudGrip:
	var g := HudGrip.new()
	g.frac = anchor_frac
	g.name = "HudGrip"
	g.layer = p_layer
	g.panel = p_panel
	g.key = p_key
	p_layer.add_child(g)
	return g

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func(): _hover = true; queue_redraw())
	mouse_exited.connect(func(): _hover = false; queue_redraw())
	var cf := ConfigFile.new()
	if cf.load(CFG) == OK:
		s = clampf(float(cf.get_value(key, "scale", 1.0)), MIN_S, MAX_S)
		off = cf.get_value(key, "offset", Vector2.ZERO)
	_apply.call_deferred()

## Let the mouse through to `click_area` (while it's shown), except on the resize corner.
func _has_point(p: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return false
	if _mode != "" or click_area == null or not click_area.is_visible_in_tree():
		return true
	if p.x > size.x - CORNER and p.y > size.y - CORNER:
		return true
	return not Rect2(click_area.global_position - global_position, click_area.size).has_point(p)

func _process(_d: float) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var r := panel.get_rect()
	if r.position != position or r.size != size:
		position = r.position
		size = r.size
		_apply()

## The panel's centre before the layer moves it (the point it scales about).
func _pivot() -> Vector2:
	if panel == null:
		return Vector2.ZERO
	var r := panel.get_rect()
	return r.position + r.size * frac

func _apply() -> void:
	if layer == null or panel == null:
		return
	# keep at least a corner of it on screen
	var vs := get_viewport_rect().size
	var r := panel.get_rect()
	var pv := _pivot()
	var lo := pv * (1.0 - s)                         # where scaling alone puts the origin
	var tl := lo + r.position * s + off
	var br := tl + r.size * s
	var keep := (r.size * s).min(Vector2(40, 40))      # all of it, if it is slimmer than that
	if br.x < keep.x: off.x += keep.x - br.x
	if br.y < keep.y: off.y += keep.y - br.y
	if tl.x > vs.x - keep.x: off.x -= tl.x - (vs.x - keep.x)
	if tl.y > vs.y - keep.y: off.y -= tl.y - (vs.y - keep.y)
	layer.scale = Vector2(s, s)
	layer.offset = lo + off
	queue_redraw()

func _save() -> void:
	var cf := ConfigFile.new()
	cf.load(CFG)
	cf.set_value(key, "scale", s)
	cf.set_value(key, "offset", off)
	cf.save(CFG)

func reset() -> void:
	s = 1.0
	off = Vector2.ZERO
	_apply()
	_save()

func set_scale_factor(v: float) -> void:
	s = clampf(v, MIN_S, MAX_S)
	_apply()
	_save()

## The event on screen (viewport px). Measured: in _gui_input under a moved/scaled
## CanvasLayer, global_position is still the screen point (only `position` is local).
func _screen(e: InputEventMouse) -> Vector2:
	return e.global_position

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			set_scale_factor(s * (1.08 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.08))
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			reset()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and mb.double_click:
				reset()
			elif mb.pressed:
				_m0 = _screen(mb)
				_off0 = off
				_s0 = s
				var in_corner: bool = mb.position.x > size.x - CORNER and mb.position.y > size.y - CORNER
				_mode = "size" if in_corner else "move"
				var c := layer.offset + _pivot() * s           # pivot on screen (fixed while sizing)
				_d0 = maxf(_m0.distance_to(c), 1.0)
			else:
				if _mode != "":
					_save()
				_mode = ""
			accept_event()
	elif e is InputEventMouseMotion and _mode != "":
		var m := _screen(e as InputEventMouse)
		if _mode == "move":
			off = _off0 + (m - _m0)
		else:
			var c := layer.offset + _pivot() * s
			s = clampf(_s0 * m.distance_to(c) / _d0, MIN_S, MAX_S)
		_apply()
		accept_event()

func _draw() -> void:
	if not (_hover or _mode != ""):
		return
	var col := Color(0.95, 0.8, 0.35, 0.9)
	draw_rect(Rect2(Vector2.ZERO, size).grow(2.0), col, false, 2.0)
	var c := size
	draw_colored_polygon(PackedVector2Array([c, c - Vector2(CORNER, 0), c - Vector2(0, CORNER)]), col)
	var f := ThemeDB.fallback_font
	var tip := "drag: move  ·  corner / wheel: size  ·  right-click: reset   (%d%%)" % int(round(s * 100.0))
	var w := f.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 10.0
	var at := Vector2(0, -18) if position.y > 24.0 else Vector2(0, size.y + 4)
	draw_rect(Rect2(at, Vector2(w, 15)), Color(0, 0, 0, 0.75))
	draw_string(f, at + Vector2(5, 11), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
