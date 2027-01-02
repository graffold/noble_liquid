# brewhouse_moving.gd — what moves on a brewhouse vessel's picture (TankArtRig):
#   the top of the rake motor turns while there's mash in the tun
#   steam comes out of the vent: a lot from a boil, a wisp from a mash or a whirlpool
# Frames and places come from tools/blender/build_brewhouse.py ("spin" and "vent" in tank_meta.json).
class_name BrewhouseMoving
extends Node2D

const TURNS_PER_SEC := 0.35
const MARKS := 3                      # the frames turn it from one yellow mark to the next

var raking := false
var covered := false                  # a cloth is tied over it (MashCoverArt)
var steam := 0.0:                     # 0 none … 1 a rolling boil
	set(v):
		steam = v
		if _steam:
			_steam.emitting = v > 0.0 and not covered
			_steam.speed_scale = 0.6 + 0.4 * v
			_steam.modulate.a = 0.35 + 0.65 * v

var _rig: TankArtRig
var _frames: Array = []
var _top: Sprite2D
var _steam: CPUParticles2D
var _turn := 0.0

func setup(rig: TankArtRig) -> void:
	_rig = rig
	if get_parent() == null:
		rig.art.add_child(self)
	position = rig.art.offset         # so a child's place is in picture pixels
	for c in get_children():
		c.queue_free()
	_frames.clear()
	_top = null
	_steam = null
	var spin: Dictionary = rig.meta.get("spin", {})
	if not spin.is_empty():
		for i in int(spin.n):
			_frames.append(load(TankArtRig.ART_DIR + "%s_spin_%d.png" % [rig.key, i]))
		_top = Sprite2D.new()
		_top.centered = false
		_top.position = Vector2(spin.at[0], spin.at[1])
		_top.texture = _frames[0]
		_top.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(_top)
	if rig.meta.has("vent"):
		_steam = _make_steam(Vector2(rig.meta.vent[0], rig.meta.vent[1]), float(rig.meta.lid[2]))
		steam = steam

## Sizes are in the picture's pixels, so a big kettle steams bigger.
func _make_steam(at: Vector2, radius: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	var puff := GradientTexture2D.new()
	puff.width = 64
	puff.height = 64
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(1.0, 0.5)
	var soft := Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 0.5))
	soft.set_color(1, Color(1, 1, 1, 0))
	puff.gradient = soft
	p.texture = puff
	p.position = at
	p.amount = 14
	p.lifetime = 2.6
	p.direction = Vector2(0.25, -1)
	p.spread = 12.0
	p.gravity = Vector2(10, -14)
	p.initial_velocity_min = radius * 0.45
	p.initial_velocity_max = radius * 0.75
	p.scale_amount_min = radius / 64.0 * 0.5
	p.scale_amount_max = radius / 64.0 * 0.9
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(1, 1.0))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.15, Color(1, 1, 1, 0.9))
	p.color_ramp = fade
	p.emitting = false
	add_child(p)
	return p

func _process(delta: float) -> void:
	if _top == null:
		return
	_top.visible = not covered
	_top.modulate.a = 1.0 - 0.78 * _rig.see          # fades with the tank (tank_paint.gdshader)
	if raking:
		_turn = fmod(_turn + delta * TURNS_PER_SEC * MARKS, 1.0)
		_top.texture = _frames[int(_turn * _frames.size()) % _frames.size()]
