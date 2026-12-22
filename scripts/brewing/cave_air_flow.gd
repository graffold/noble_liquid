# cave_air_flow.gd — what you SEE when the cave air line is blowing into the
# Sour Warehouse (child of the AirIntakeManifold).
#
# Cave air is cold and damp, so it's heavier than the warehouse air: it spills
# out of the diffuser bell as a low MIST that rolls across the floor toward the
# coolship and the foeders (the vessels that drink it). Riding in it are faint
# MOTES tinted by the cavern's note — the wild yeast and bacteria themselves —
# and how many there are follows that cavern's activity on today's date
# (CaveSeasons): a dormant strain barely sparkles, a PEAK week is thick with it.
# The blower's fan + lamp are the manifold's sprite (SourEquipmentArt).
extends Node2D
class_name CaveAirFlow

## Diffuser mouth, relative to the manifold (its bell sits ~2.2 m up).
const MOUTH := Vector2(14, -82)
## The mist rolls this way (toward the coolship along the north wall, then south).
@export var drift := Vector2(-1.0, 0.45)

## Testing hook: >= 0 forces the yeast activity (and blowing on); -1 = follow the game.
var activity_override: float = -1.0

var _mist: CPUParticles2D
var _motes: CPUParticles2D
var _mote_bucket := -1
var _poll := 0.0
var _note := ""
var label_text := ""

func _ready() -> void:
	z_as_relative = false
	z_index = -1                       # over the floor, under the equipment
	_mist = _make_mist()
	_motes = _make_motes()
	add_child(_mist)
	add_child(_motes)
	_refresh()

func _make_mist() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "CaveMist"
	p.position = MOUTH
	p.amount = 34
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.texture = _puff()
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 10.0
	p.direction = Vector2(-0.2, 1.0)       # pours down out of the bell…
	p.spread = 35.0
	p.initial_velocity_min = 26.0
	p.initial_velocity_max = 42.0
	p.gravity = drift.normalized() * 7.0   # …then rolls off across the floor
	p.damping_min = 2.0
	p.damping_max = 3.5
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -8.0
	p.angular_velocity_max = 8.0
	p.scale_amount_min = 0.9
	p.scale_amount_max = 1.4
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.5)); sc.add_point(Vector2(1.0, 3.6))
	p.scale_amount_curve = sc
	var base := Color(0.86, 0.93, 0.98)
	var g := Gradient.new()
	g.set_color(0, Color(base, 0.0))
	g.set_color(1, Color(base, 0.0))
	g.add_point(0.1, Color(base, 0.42))
	g.add_point(0.6, Color(base, 0.26))
	p.color_ramp = g
	return p

func _make_motes() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "CaveMotes"
	p.position = MOUTH
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.texture = _dot()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	p.material = add
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 14.0
	p.direction = Vector2(-0.3, 1.0)
	p.spread = 70.0
	p.initial_velocity_min = 14.0
	p.initial_velocity_max = 34.0
	p.gravity = drift.normalized() * 5.0
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.55
	return p

## Note → a soft colour of its own (same note, same colour, every visit).
static func note_color(note_key: String) -> Color:
	var h := float(abs(hash(note_key)) % 1000) / 1000.0
	return Color.from_hsv(h, 0.45, 1.0)

func _activity() -> float:
	if activity_override >= 0.0:
		return activity_override
	var al = get_node_or_null("/root/CaveAirline")
	var sea = get_node_or_null("/root/CaveSeasons")
	var tm = get_node_or_null("/root/TimeManager")
	if al == null or not al.is_active():
		return 0.0
	if sea == null or tm == null:
		return 0.6 * float(al.active_strength())
	# A blend sparkles by each note's activity × its share, and the valves'
	# overall strength thins the whole cloud.
	var act := 0.0
	var mix: Dictionary = al.active_mix()
	for k in mix.keys():
		act += float(mix[k]) * float(sea.note_activity(String(k), tm.total_day_count())[0])
	return act * float(al.active_strength())

func is_blowing() -> bool:
	if activity_override >= 0.0:
		return true
	var al = get_node_or_null("/root/CaveAirline")
	return al != null and al.is_active()

func _refresh() -> void:
	var on := is_blowing()
	_mist.emitting = on
	_motes.emitting = on
	if not on:
		label_text = ""
		return
	var al = get_node_or_null("/root/CaveAirline")
	var mix: Dictionary = al.active_mix() if al and al.is_active() else {"funky_peach": 1.0}
	var key: String = YeastBlend.blend_text(mix)
	var act := _activity()
	# motes: a few when the strain sleeps, a swarm at its peak
	var bucket := int(clampf(act, 0.0, 1.2) * 5.0)
	if bucket != _mote_bucket or key != _note:
		_mote_bucket = bucket
		_note = key
		_motes.amount = 4 + bucket * 9
		var c := blend_color(mix)
		var g := Gradient.new()
		g.set_color(0, Color(c, 0.0))
		g.set_color(1, Color(c, 0.0))
		g.add_point(0.2, Color(c, 0.55 + 0.35 * clampf(act, 0.0, 1.0)))
		g.add_point(0.5, Color(c, 0.2))
		g.add_point(0.75, Color(c, 0.6 * clampf(act, 0.0, 1.0)))   # a late twinkle
		_motes.color_ramp = g
		_motes.restart()
	var sea = get_node_or_null("/root/CaveSeasons")
	var word: String = String(sea.activity_word(act)) if sea and sea.has_method("activity_word") else ""
	var nm := key
	label_text = "%s air · %s" % [nm, word] if word != "" else "%s air" % nm

## The motes' tint for a blend: each note's color weighted by its share.
static func blend_color(mix: Dictionary) -> Color:
	var r := 0.0
	var g := 0.0
	var b := 0.0
	var tot := 0.0
	for k in mix.keys():
		var c := note_color(String(k))
		var w := float(mix[k])
		r += c.r * w
		g += c.g * w
		b += c.b * w
		tot += w
	if tot <= 0.0:
		return note_color("funky_peach")
	return Color(r / tot, g / tot, b / tot)

func _process(dt: float) -> void:
	_poll -= dt
	if _poll <= 0.0:
		_poll = 1.0
		_refresh()

static var _puff_tex: GradientTexture2D
static func _puff() -> GradientTexture2D:
	if _puff_tex:
		return _puff_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.5, Color(1, 1, 1, 0.55))
	_puff_tex = GradientTexture2D.new()
	_puff_tex.gradient = g
	_puff_tex.fill = GradientTexture2D.FILL_RADIAL
	_puff_tex.fill_from = Vector2(0.5, 0.5)
	_puff_tex.fill_to = Vector2(1.0, 0.5)
	_puff_tex.width = 64
	_puff_tex.height = 64
	return _puff_tex

static var _dot_tex: GradientTexture2D
static func _dot() -> GradientTexture2D:
	if _dot_tex:
		return _dot_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.3, Color(1, 1, 1, 0.8))
	_dot_tex = GradientTexture2D.new()
	_dot_tex.gradient = g
	_dot_tex.fill = GradientTexture2D.FILL_RADIAL
	_dot_tex.fill_from = Vector2(0.5, 0.5)
	_dot_tex.fill_to = Vector2(1.0, 0.5)
	_dot_tex.width = 16
	_dot_tex.height = 16
	return _dot_tex
