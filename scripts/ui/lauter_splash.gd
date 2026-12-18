extends CanvasLayer
## The short "opening the app" screen for Lauter (about 2 seconds).
## (12-17) The app zooms open on its sage background, the round false bottom
## plate pops in, golden wort rises up through the cut-out "lauter" (like the
## real lauter run), then the tagline writes itself and the screen fades away.
## Any click, key or controller button skips it.
##
## Usage (from the screen being opened, after it builds itself):
##   add_child(preload("res://scripts/ui/lauter_splash.gd").new())

signal finished

const LS = preload("res://scripts/ui/lauter_style.gd")
const NLS = preload("res://scripts/ui/nl_style.gd")
const Logo = preload("res://scripts/ui/lauter_logo.gd")
const Mark = preload("res://scripts/ui/lauter_mark.gd")

var _root: Control
var _plate
var _tag: Label
var _tw: Tween
var _done := false


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	LS.backdrop(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 14)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(col)

	_plate = Logo.new()
	_plate.shape = "disk"
	_plate.custom_minimum_size = Vector2(300, 300)
	_plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_plate.fill = 0.0
	col.add_child(_plate)

	_tag = Label.new()
	_tag.text = LS.TAGLINE
	_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tag.add_theme_font_override("font", NLS.note_font())
	_tag.add_theme_font_size_override("font_size", 38)
	_tag.add_theme_color_override("font_color", LS.TEXT)
	_tag.visible_ratio = 0.0
	col.add_child(_tag)

	# A small typing pint in the corner, like the app's own loading spinner.
	var mark = Mark.new()
	mark.custom_minimum_size = Vector2(54, 54)
	mark.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	mark.offset_left = -84; mark.offset_top = -84
	mark.offset_right = -30; mark.offset_bottom = -30
	_root.add_child(mark)

	call_deferred("_play")


func _play() -> void:
	var vp := get_viewport().get_visible_rect().size
	_root.pivot_offset = vp * 0.5
	_root.scale = Vector2(0.9, 0.9)
	_root.modulate.a = 0.0
	_plate.pivot_offset = _plate.size * 0.5
	_plate.scale = Vector2(0.55, 0.55)

	_tw = create_tween()
	# The app zooms open.
	_tw.tween_property(_root, "modulate:a", 1.0, 0.22)
	_tw.parallel().tween_property(_root, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# The plate pops in.
	_tw.parallel().tween_property(_plate, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.08)
	# Wort rises through the letters.
	_tw.tween_property(_plate, "fill", 1.0, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# The tagline writes itself.
	_tw.tween_property(_tag, "visible_ratio", 1.0, 0.45)
	_tw.tween_interval(0.35)
	_tw.tween_callback(_finish)


func _input(event: InputEvent) -> void:
	if _done:
		return
	var pressed := false
	if event is InputEventMouseButton or event is InputEventKey or event is InputEventJoypadButton:
		pressed = event.is_pressed() and not event.is_echo()
	if pressed:
		get_viewport().set_input_as_handled()
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	if _tw and _tw.is_valid():
		_tw.kill()
	var out := create_tween()
	out.tween_property(_root, "modulate:a", 0.0, 0.25)
	out.tween_callback(func():
		finished.emit()
		queue_free())
