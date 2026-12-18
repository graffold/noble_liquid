class_name NLTapHandle
extends Control
const NLS = preload("res://scripts/ui/nl_style.gd")
## A beer tap drawn in chalk above a menu button (Noble Liquid start page).
## When its button is hovered or has controller focus the handle pulls forward,
## beer runs, and the little glass under the spout fills. Clicking the tap itself
## works like pressing its button.

var button: Button = null
var handle_color: Color = NLS.GOLD

var _active: bool = false
var _pull: float = 0.0     # 0 = upright, 1 = pulled
var _fill: float = 0.15    # glass fill 0..1
var _rounded: StyleBoxFlat = null


func _ready() -> void:
	custom_minimum_size = Vector2(150, 200)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func(): _active = true)
	mouse_exited.connect(func(): _active = button != null and button.has_focus())
	_rounded = StyleBoxFlat.new()
	_rounded.set_corner_radius_all(14)
	_rounded.anti_aliasing = true


## Link this tap to the button it stands for, with the handle's color.
func setup(b: Button, col: Color) -> void:
	button = b
	handle_color = col
	b.mouse_entered.connect(func(): _active = true)
	b.mouse_exited.connect(func(): _active = b.has_focus())
	b.focus_entered.connect(func(): _active = true)
	b.focus_exited.connect(func(): _active = false)


func _gui_input(event: InputEvent) -> void:
	if button == null or button.disabled:
		return
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		button.grab_focus()
		button.pressed.emit()
		accept_event()


func _process(delta: float) -> void:
	var usable := button != null and not button.disabled
	var want := 1.0 if (_active and usable) else 0.0
	_pull = move_toward(_pull, want, delta * 5.0)
	var fill_target := 0.8 if want > 0.5 else 0.15
	_fill = move_toward(_fill, fill_target, delta * (0.5 if want > 0.5 else 1.5))
	queue_redraw()


func _draw() -> void:
	var chalk := NLS.CHALK
	var dim := button != null and button.disabled
	if dim:
		chalk = Color(NLS.CHALK, 0.45)
	var cx := size.x * 0.5
	var pivot := Vector2(cx - 18.0, 108.0)

	# Handle (pulls forward around its base)
	_rounded.bg_color = Color(handle_color, 0.45) if dim else handle_color
	draw_set_transform(pivot, -0.32 * _pull, Vector2.ONE)
	draw_style_box(_rounded, Rect2(-15.0, -100.0, 30.0, 100.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Faucet bar and spout
	_rounded.bg_color = chalk
	draw_style_box(_rounded, Rect2(cx - 52.0, 104.0, 104.0, 18.0))
	var sx := cx + 26.0
	draw_rect(Rect2(sx - 7.0, 120.0, 14.0, 18.0), chalk)

	# Little glass under the spout
	var top := 140.0
	var bot := 196.0
	var half_top := 26.0
	var half_bot := 21.0
	var yf := bot - (bot - top) * _fill
	var t_f := (bot - yf) / (bot - top)
	var hf := lerpf(half_bot, half_top, t_f)
	var beer := PackedVector2Array([
		Vector2(sx - hf, yf), Vector2(sx + hf, yf),
		Vector2(sx + half_bot, bot), Vector2(sx - half_bot, bot)])
	draw_colored_polygon(beer, NLS.GOLD)
	if _fill > 0.25:
		var foam_h := 6.0
		var y2 := yf - foam_h
		var h2 := lerpf(half_bot, half_top, (bot - y2) / (bot - top))
		draw_colored_polygon(PackedVector2Array([
			Vector2(sx - h2, y2), Vector2(sx + h2, y2),
			Vector2(sx + hf, yf), Vector2(sx - hf, yf)]), chalk)

	# Beer running while the tap is pulled
	if _pull > 0.6:
		var a := clampf((_pull - 0.6) / 0.4, 0.0, 1.0)
		draw_line(Vector2(sx, 138.0), Vector2(sx, yf), Color(NLS.GOLD, a), 6.0)

	draw_polyline(PackedVector2Array([
		Vector2(sx - half_top, top), Vector2(sx - half_bot, bot),
		Vector2(sx + half_bot, bot), Vector2(sx + half_top, top)]), chalk, 3.0, true)
