class_name WeighScaleView
extends Control
## The picture on the weighing screen: the malt bag tipping grain into a bucket on the
## scale, whose read-out shows the weight. Drawn from tools/blender/build_malt_storage.py's
## weigh_* layers: back, grain (slides up as the bucket fills), see-through bucket front, bag.

const VIEW := Vector2(320, 240)          # the 1.6 x 1.2 m the layers show
const FOOT_Y := 197.0                    # behind the bucket's solid foot: grain below is hidden
const GRAIN_RISE := 61.6                 # px from an empty bucket to a full one
const FULL_LBS := 30.0
const LIP := Vector2(146, 104)           # where the bag's mouth rests, over the bucket
const READOUT := Rect2(15, 57, 66, 25)

var _grain: TextureRect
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
	_bag = Sprite2D.new()
	_bag.texture = MaltStorageArt.tex("weigh_bag")
	_bag.centered = false
	_bag.offset = -MaltStorageArt.anchor("weigh_bag")
	_bag.scale = Vector2.ONE * 0.5
	_bag.position = LIP
	_bag.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_bag)
	_lcd = Label.new()
	_lcd.position = READOUT.position
	_lcd.size = READOUT.size
	_lcd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lcd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lcd.add_theme_font_size_override("font_size", 16)
	add_child(_lcd)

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
	var c := MaltStorageArt.malt_colour(grain_var).lightened(0.12)
	_grain.modulate = c
	_stream.color = c

func show_state(lbs: float, tilt_deg: float, pouring: bool, readout: Color) -> void:
	_grain.visible = lbs > 0.02
	_grain.position.y = GRAIN_RISE * (1.0 - clampf(lbs / FULL_LBS, 0.0, 1.05))
	_bag.rotation = deg_to_rad(-tilt_deg)
	_stream.emitting = pouring
	_lcd.text = "%.2f" % lbs
	_lcd.add_theme_color_override("font_color", readout)
