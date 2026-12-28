# legal_taproom_decor.gd — what you've built at a legal taproom: sign, big solar panel,
# string lights, tables, tap bar, whoever's pouring. Child of HiddenTaproomSpot; the
# stone floor is drawn by the spot itself, under the logs. Two of these: `back` holds
# what stands behind the fridge, the other what stands in front of it.
class_name LegalTaproomDecor
extends Node2D

## [upgrade ("" = comes with the permit), art, offset from the clearing's middle, solid size]
const BACK := [
	["solar", "solar_array", Vector2(46, -66), Vector2(16, 8)],
	["lights", "string_lights", Vector2(0, -52), Vector2.ZERO],
]
const FRONT := [
	["", "permit_sign", Vector2(66, -34), Vector2(10, 6)],
	["tables", "table", Vector2(-74, 18), Vector2(26, 14)],
	["tables", "table", Vector2(74, 18), Vector2(26, 14)],
	["taps", "tap_bar", Vector2(0, 30), Vector2(88, 16)],
]
const GUEST_SIDE := Vector2(0, 62)     # where you stand to order
const WORKER_AT := Vector2(0, -26)     # feet at y+28: between the fridge and the bar
const GLOW := Color(1.0, 0.74, 0.42)

var spot: String = ""
var back := false
var _built := ""                       # what's standing now, so it's only rebuilt when that changes
var _glow: PointLight2D = null

static func make(id: String, behind: bool) -> LegalTaproomDecor:
	var d := LegalTaproomDecor.new()
	d.spot = id
	d.back = behind
	d.name = "DecorBack" if behind else "Decor"
	return d

func _ready() -> void:
	var ts = get_node_or_null("/root/TrailState")
	if ts:
		ts.changed.connect(_sync)
		_sync()

func _sync() -> void:
	var ts = get_node("/root/TrailState")
	var legal := LegalTaproom.is_legal(ts, spot)
	var e := LegalTaproom.worker(ts, spot) if legal and not back else null
	var now := "%s %s %s" % [legal, ts.stop(spot).get("up", {}), e.id if e else ""]
	if now == _built:
		return
	_built = now
	_glow = null
	for c in get_children():
		c.queue_free()
	if not legal:
		return
	if e != null:
		var who := ReleaseGuide.body_for(e)
		who.position = WORKER_AT
		add_child(who)
	for p in (BACK if back else FRONT):
		if p[0] == "" or LegalTaproom.has(ts, spot, p[0]):
			_place(p[1], p[2], p[3])
	if back and LegalTaproom.has(ts, spot, "lights"):
		_glow = PointLight2D.new()
		_glow.texture = _glow_tex()
		_glow.texture_scale = 2.4
		_glow.color = GLOW
		_glow.position = Vector2(0, -40)
		add_child(_glow)
		_process(0.0)

func _place(key: String, at: Vector2, solid: Vector2) -> void:
	var n := Node2D.new()
	n.position = at
	n.draw.connect(func(): TaproomProps.draw(n, key, Vector2.ZERO))
	add_child(n)
	if solid == Vector2.ZERO:
		return
	var body := StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = solid
	cs.shape = sh
	cs.position = Vector2(0, -solid.y * 0.5)
	body.add_child(cs)
	n.add_child(body)

## Standing things cover the player when they walk round the back (like the fridge).
func _process(_dt: float) -> void:
	if _glow:
		var tm = get_node_or_null("/root/TimeManager")
		var h: int = int(tm.hour) if tm else 12
		_glow.energy = 0.9 if h >= 18 or h < 6 else 0.0
	var pl = get_tree().get_first_node_in_group("player")
	if pl is Node2D:
		var feet: float = (pl as Node2D).global_position.y + 28.0
		for c in get_children():
			if c is Node2D and not c is PointLight2D:
				(c as Node2D).z_index = 1 if feet < (c as Node2D).global_position.y + (28.0 if c is AnimatedSprite2D else 0.0) else 0

static var _tex: GradientTexture2D = null

static func _glow_tex() -> GradientTexture2D:
	if _tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 1.0])
		g.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
		_tex = GradientTexture2D.new()
		_tex.width = 256
		_tex.height = 256
		_tex.gradient = g
		_tex.fill = GradientTexture2D.FILL_RADIAL
		_tex.fill_from = Vector2(0.5, 0.5)
		_tex.fill_to = Vector2(1.0, 0.5)
	return _tex
