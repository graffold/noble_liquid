class_name WeighScaleView
extends Control
## The picture on the weighing screen: the malt bag tipping grain into a bucket on the
## scale, whose read-out shows the weight. Drawn from tools/blender/build_malt_storage.py's
## weigh_* layers: back, grain (slides up as the bucket fills), see-through bucket front, bag.
## The grain at the bag's mouth, in the stream and in the bucket is all the malt's own colour.

const VIEW := Vector2(320, 240)          # the 1.6 x 1.2 m the layers show
const FOOT_Y := 197.0                    # behind the bucket's solid foot: grain below is hidden
const GRAIN_RISE := 61.6                 # px from an empty bucket to a full one
const FULL_LBS := 30.0
const LIP := Vector2(146, 110)           # where the bag's mouth rests, over the bucket
const READOUT := Rect2(15, 57, 66, 25)
const BAG_SCALE := 0.37
const BAND := Rect2(92, 110, 200, 44)    # the printed band, in the bag picture's pixels

var _grain: TextureRect
var _bag_grain: Sprite2D
var _bag_band: Sprite2D
var _bag_name: Label
var _bag: Sprite2D
var _lcd: Label
var _stream: CPUParticles2D

func _init() -> void:
	custom_minimum_size = VIEW
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_layer(self, "weigh_back")
	var inside := Control.new()
	inside.clip_contents = true
	inside.size = Vector2(VIEW.x, FOOT_Y)
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(inside)
	_grain = _layer(inside, "weigh_grain")
	_stream = CPUParticles2D.new()
	_stream.position = LIP + Vector2(-5, -3)
	_stream.amount = 70
	_stream.lifetime = 0.42
	_stream.local_coords = true
	_stream.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_stream.emission_rect_extents = Vector2(4, 1)
	_stream.direction = Vector2(-0.35, 1)
	_stream.spread = 8.0
	_stream.gravity = Vector2(0, 520)
	_stream.initial_velocity_min = 25.0
	_stream.initial_velocity_max = 45.0
	_stream.scale_amount_min = 2.0
	_stream.scale_amount_max = 3.4
	_stream.emitting = false
	add_child(_stream)
	_layer(self, "weigh_front")
	_bag = _bag_layer(self, "weigh_bag")
	_bag.scale = Vector2.ONE * BAG_SCALE
	_bag.position = LIP
	_bag_grain = _bag_layer(_bag, "weigh_bag_grain")
	_bag_band = _bag_layer(_bag, "weigh_bag_band")
	_bag_name = Label.new()
	_bag_name.position = BAND.position - MaltStorageArt.anchor("weigh_bag")
	_bag_name.size = BAND.size
	_bag_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bag.add_child(_bag_name)
	_lcd = Label.new()
	_lcd.position = READOUT.position
	_lcd.size = READOUT.size
	_lcd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lcd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lcd.add_theme_font_size_override("font_size", 16)
	add_child(_lcd)

static func _bag_layer(parent: Node, n: String) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = MaltStorageArt.tex(n)
	s.centered = false
	s.offset = -MaltStorageArt.anchor(n)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(s)
	return s

static func _layer(parent: Control, n: String) -> TextureRect:
	var t := TextureRect.new()
	t.texture = MaltStorageArt.tex(n)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.size = VIEW
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(t)
	return t

func set_malt(grain_var: String) -> void:
	var c := MaltStorageArt.malt_colour(grain_var)
	_grain.modulate = c
	_stream.color = c
	_bag_grain.modulate = c
	_bag_band.modulate = c
	_bag_name.text = ""
	for g in GrainDatabase.all_grains():
		if g.inventory_var == grain_var:
			_bag_name.text = g.display_name
	var font := _bag_name.get_theme_default_font()
	var px := 32
	while px > 14 and font.get_string_size(_bag_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > BAND.size.x - 12.0:
		px -= 1
	_bag_name.add_theme_font_size_override("font_size", px)
	_bag_name.add_theme_color_override("font_color", Color.html("#2c1c12") if c.get_luminance() > 0.35 else Color.html("#fbf3df"))

func show_state(lbs: float, tilt_deg: float, pouring: bool, readout: Color) -> void:
	_grain.visible = lbs > 0.02
	_grain.position.y = GRAIN_RISE * (1.0 - clampf(lbs / FULL_LBS, 0.0, 1.05))
	_bag.rotation = deg_to_rad(-tilt_deg)
	_stream.emitting = pouring
	_lcd.text = "%.2f" % lbs
	_lcd.add_theme_color_override("font_color", readout)
