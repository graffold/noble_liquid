class_name HopScaleView
extends Control
## The picture on the hop weighing screen: the hop bag tipping into a tub on the scale.
## Up to 20 lb it is the table scale; above that the same floor scale the malt goes on
## (WeighScaleView's). Pellets pour from a foil bag in a smooth run, whole cones tumble out
## of a burlap sack in clumps and fill the tub far sooner; extract drips from a tin.
## Art: tools/blender/build_hop_weighing.py.

const DIR := "res://assets/brewery/hop_weighing/"
const VIEW := WeighScaleView.VIEW
const TABLE_MAX_LBS := 20.0              # more than this and it's the floor scale
## lbs to the brim [table, floor], and the most the player is asked to weigh in one tub.
## A pound of cones takes about two and a half times the room of a pound of pellets.
const TUBS := {
	"pellet": {"full": [23.0, 30.0], "ask": [20.0, 26.0]},
	"whole_cone": {"full": [9.2, 12.0], "ask": [8.0, 10.0]},
	"extract": {"full": [4.0, 4.0], "ask": [3.5, 3.5]},
}
const FLOOR_LIP := Vector2(146, 108)
const FLOOR_TOP := 137.0                 # how high the hops stand in a full floor bucket
const FLOOR_PX_PER_M := 200.0

static var _meta: Dictionary = {}

var form := "pellet"
var on_floor := false

var _back: TextureRect
var _front: TextureRect
var _inside: Control
var _hops: TextureRect
var _stream: CPUParticles2D
var _bag: Sprite2D
var _mouth: Sprite2D
var _name: Label
var _lcd: Label
var _rise := 0.0
var _top := 0.0
var _shake := 0.0

static func meta() -> Dictionary:
	if _meta.is_empty():
		_meta = JSON.parse_string(FileAccess.get_file_as_string(DIR + "meta.json"))
	return _meta

static func tub(p_form: String, p_floor: bool, what: String) -> float:
	return float(TUBS[p_form][what][1 if p_floor else 0])

func _init() -> void:
	custom_minimum_size = VIEW
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_back = _layer(self)
	_inside = Control.new()
	_inside.clip_contents = true
	_inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_inside)
	_hops = _layer(_inside)
	_stream = CPUParticles2D.new()
	_stream.local_coords = true
	_stream.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_stream.direction = Vector2(-0.35, 1)
	_stream.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_stream.emitting = false
	add_child(_stream)
	_front = _layer(self)
	_bag = Sprite2D.new()
	_mouth = Sprite2D.new()
	for s: Sprite2D in [_bag, _mouth]:
		s.centered = false
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_bag)
	_bag.add_child(_mouth)
	_name = Label.new()
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name.add_theme_constant_override("line_spacing", 0)
	_name.add_theme_color_override("font_color", Color.html("#2c4a28"))
	_bag.add_child(_name)
	_lcd = Label.new()
	_lcd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lcd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_lcd)

static func _layer(parent: Control) -> TextureRect:
	var t := TextureRect.new()
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.size = VIEW
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(t)
	return t

static func _tex(n: String) -> Texture2D:
	return load(DIR + n + ".png")

## `crop_months`: old hops have gone yellowish-brown, in the bag, the stream and the tub alike.
func set_hop(hop_name: String, p_form: String, p_floor: bool, crop_months: int) -> void:
	form = p_form
	on_floor = p_floor and form != "extract"
	var table: Dictionary = meta()["table"]
	var lip := FLOOR_LIP
	var foot := WeighScaleView.FOOT_Y
	var readout := WeighScaleView.READOUT
	var px_per_m := FLOOR_PX_PER_M
	_rise = WeighScaleView.GRAIN_RISE
	_top = FLOOR_TOP
	if not on_floor:
		lip = Vector2(table["lip"][0], table["lip"][1])
		foot = float(table["foot_y"])
		var r: Array = table["readout"]
		readout = Rect2(r[0], r[1], r[2], r[3])
		px_per_m = float(table["px_per_m"])
		_rise = float(table["rise"])
		_top = float(table["top"])
	_back.texture = MaltStorageArt.tex("weigh_back") if on_floor else _tex("table_back")
	_front.texture = MaltStorageArt.tex("weigh_front") if on_floor else _tex("table_front")
	_hops.texture = _tex(("floor_" if on_floor else "table_") + form)
	_inside.size = Vector2(VIEW.x, foot)
	_lcd.add_theme_font_size_override("font_size", 16 if on_floor else 14)
	_lcd.position = readout.position
	_lcd.size = readout.size

	var mouth_at := Vector2(meta()["bag_lip"][0], meta()["bag_lip"][1])
	var k: float = px_per_m / float(meta()["bag_px_per_m"])
	_bag.texture = _tex("bag_" + form)
	_mouth.texture = _tex("mouth_" + form)
	_bag.offset = -mouth_at
	_mouth.offset = -mouth_at
	_bag.position = lip
	_bag.scale = Vector2.ONE * k
	_name.visible = form != "extract"
	if _name.visible:
		var l: Array = meta()["labels"][form]
		_name.text = hop_name
		# the biggest letters that fit the label, breaking only between words
		var size_px := 34
		var font := _name.get_theme_font("font")
		var words := hop_name.split(" ")
		while size_px > 12:
			var widest := 0.0
			for w in words:
				widest = maxf(widest, font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x)
			var tall: float = font.get_multiline_string_size(hop_name, HORIZONTAL_ALIGNMENT_CENTER, float(l[2]) - 4.0, size_px).y
			if widest <= float(l[2]) - 10.0 and tall <= float(l[3]):
				break
			size_px -= 1
		_name.add_theme_font_size_override("font_size", size_px)
		_name.position = Vector2(l[0], l[1]) - mouth_at
		_name.size = Vector2(l[2], l[3])

	var tint := Color.WHITE
	if form != "extract":
		tint = tint.lerp(Color(1.0, 0.82, 0.55), clampf((crop_months - 5) / 9.0, 0.0, 1.0))
	_hops.modulate = tint
	_mouth.modulate = tint
	_dress_stream(tint, lip, px_per_m)

func _dress_stream(tint: Color, lip: Vector2, px_per_m: float) -> void:
	var cones := form == "whole_cone"
	_stream.position = lip + Vector2(-5, 0)
	_stream.texture = null if form == "extract" else _tex("bit_" + form)
	_stream.color = Color.html("#cf8a1e") if form == "extract" else tint
	# the bits are drawn at 1000 px per metre; pellets a little over life size, or they vanish
	var s: float = px_per_m / 1000.0 * (1.0 if cones else 1.25)
	if form == "extract":
		s = 3.0
	_stream.scale_amount_min = s * 0.85
	_stream.scale_amount_max = s * 1.1
	_stream.amount = 16 if cones else (90 if form == "pellet" else 12)
	_stream.emission_rect_extents = Vector2(6, 5) if cones else Vector2(4, 1)
	_stream.spread = 26.0 if cones else (7.0 if form == "pellet" else 1.0)
	_stream.gravity = Vector2(0, 330 if cones else 560)
	_stream.initial_velocity_min = 12.0 if cones else 28.0
	_stream.initial_velocity_max = 40.0 if cones else 46.0
	_stream.angle_min = -180.0
	_stream.angle_max = 180.0
	_stream.angular_velocity_min = -260.0 if cones else 0.0
	_stream.angular_velocity_max = 260.0 if cones else 0.0

## `surge`: how hard hops are coming out just now (1 = steady; clumps swing around it).
func show_state(lbs: float, tilt_deg: float, pouring: bool, surge: float, readout: Color) -> void:
	var level := clampf(lbs / tub(form, on_floor, "full"), 0.0, 1.03)
	_hops.visible = lbs > 0.005
	_hops.position.y = _rise * (1.0 - level)
	# falling hops stop where the heap is
	var fall := maxf(8.0, _top + _hops.position.y - _stream.position.y)
	var v := (_stream.initial_velocity_min + _stream.initial_velocity_max) * 0.45
	_stream.lifetime = maxf(0.08, (sqrt(v * v + 2.0 * _stream.gravity.y * fall) - v) / _stream.gravity.y)
	_stream.emitting = pouring and surge > 0.35
	# a sack of cones has to be shaken loose
	_shake = lerpf(_shake, (surge - 1.0) * 2.2 if pouring and form == "whole_cone" else 0.0, 0.5)
	_bag.rotation = deg_to_rad(-tilt_deg + _shake)
	_lcd.text = "%.2f" % lbs
	_lcd.add_theme_color_override("font_color", readout)
