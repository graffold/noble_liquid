# mash_cover_art.gd — what a souring mash looks like: a cloth roped over the mash tun.
# Art: tools/blender/build_mash_cover.py → assets/brewhouse/mash_cover_*.png. One cloth for
# every brewhouse size, scaled to the tun's lid.
#   the cloth puffs up and sinks as the mash works, faster the more sour it gets
#   the tag is pH paper: green (not sour) → yellow → orange → pink (sour) → purple (vinegar)
#   bubbles slip out from under the cloth
# The Vessel makes it, feeds it the pH and takes it away.
class_name MashCoverArt
extends Node2D

const ART := "res://assets/brewhouse/mash_cover_"
const LID_CENTER := Vector2(220, 165)   # in each picture (build_mash_cover.py ANCHOR, R_PX)
const LID_CENTER_TOP := Vector2(220, 190)   # ... seen as the tanks are (mash_cover_top_*)
const LID_RADIUS := 145.0
const PUFFS := 5
const PAPER := [[5.2, Color(0.45, 0.68, 0.32)], [4.6, Color(0.93, 0.83, 0.30)], [4.0, Color(0.96, 0.58, 0.22)], [3.5, Color(0.93, 0.32, 0.50)]]
const VINEGAR := Color(0.48, 0.25, 0.55)

var _frames: Array = []
var _lid := LID_CENTER
var _cloth: Sprite2D
var _ink: Sprite2D
var _bubbles: CPUParticles2D
var _act := 0.0      # 0 asleep … 1 working hard
var _phase := 0.0

## pH paper: the colour for this pH; vinegar 0–1 turns it purple.
static func paper_color(ph: float, vinegar: float) -> Color:
	var c: Color = PAPER[-1][1]
	for i in PAPER.size():
		if ph >= float(PAPER[i][0]):
			c = PAPER[i][1]
			if i > 0:
				c = c.lerp(PAPER[i - 1][1], inverse_lerp(float(PAPER[i][0]), float(PAPER[i - 1][0]), ph))
			break
	return c.lerp(VINEGAR, clampf(vinegar * 2.0, 0.0, 1.0))

## center + radius: the tun's lid, in the parent's space. mat: the parent's walk-behind
## window (or null), so the cloth opens up with the tun when the player is behind it.
## round_lid: the tun is drawn as the tanks are, so its lid is a circle (TankArtRig vessels).
func setup(center: Vector2, radius: float, mat: Material, round_lid := false) -> void:
	name = "MashCover"
	var art := ART + ("top_" if round_lid else "")
	_lid = LID_CENTER_TOP if round_lid else LID_CENTER
	position = center
	scale = Vector2.ONE * radius / LID_RADIUS
	for i in PUFFS:
		_frames.append(load(art + "%d.png" % i))
	_cloth = _sprite(_frames[0])
	_bubbles = _make_bubbles()
	_sprite(load(art + "tag.png"))
	_ink = _sprite(load(art + "ink.png"))
	for c in get_children():
		(c as CanvasItem).material = mat
	# dropped on from above
	modulate.a = 0.0
	position.y = center.y - radius * 0.6
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "modulate:a", 1.0, 0.2)
	tw.tween_property(self, "position:y", center.y, 0.45).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

func _sprite(tex: Texture2D) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.offset = -_lid
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(s)
	return s

## Sizes here are in the picture's pixels, so they scale with the tun.
func _make_bubbles() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = load("res://assets/brewhouse/sour_bubble.png")
	p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	p.local_coords = true
	p.position = Vector2(0, LID_RADIUS * (0.42 if _lid == LID_CENTER else 0.95))       # the front of the rim
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(LID_RADIUS * 0.85, 14.0)
	p.amount = 8
	p.lifetime = 2.8
	p.randomness = 0.6
	p.direction = Vector2.UP
	p.spread = 14.0
	p.gravity = Vector2(0, -26)
	p.initial_velocity_min = 26.0
	p.initial_velocity_max = 58.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.1
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.3))
	grow.add_point(Vector2(0.3, 1.0))
	grow.add_point(Vector2(1, 1.0))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.8, Color(1, 1, 1, 0.9))
	p.color_ramp = fade
	p.emitting = false
	add_child(p)
	return p

func show_ph(ph: float, vinegar: float) -> void:
	_act = clampf((SourBeer.WORT_PH - ph) / (SourBeer.WORT_PH - SourBeer.TARGET_PH), 0.0, 1.0)
	_ink.modulate = paper_color(ph, vinegar)
	_bubbles.emitting = _act > 0.05
	_bubbles.speed_scale = 0.5 + 0.7 * _act

func _process(delta: float) -> void:
	_phase = fmod(_phase + delta * (0.9 + 1.5 * _act), TAU)
	var puff: float = (0.25 + 0.75 * _act) * (0.5 - 0.5 * cos(_phase))
	_cloth.texture = _frames[roundi(puff * (PUFFS - 1))]

## Whisked off.
func lift_off() -> void:
	name = "MashCoverGone"
	_bubbles.emitting = false
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "position:y", position.y - scale.y * LID_RADIUS, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(self, "modulate:a", 0.0, 0.35)
	tw.chain().tween_callback(queue_free)
