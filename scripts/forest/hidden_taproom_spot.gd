# hidden_taproom_spot.gd — a secret outdoor "taproom" clearing off a forest trail.
# Trees + bushes frame the clearing; walking behind / through that foliage discovers
# it. Fallen logs + stumps round the middle are the seats. Placement metadata lives
# on HiddenTaproomSpots.SPOTS; what you found and set up is saved in TrailState, and the
# fridge in the middle is a HiddenTaproomStop.
class_name HiddenTaproomSpot
extends Area2D

const FRIDGE_AT := Vector2(0, -46)   # just behind the middle
const FOLIAGE_RANGE := 700.0      # further off than this the foliage can't need fading

var spot_id: String = ""
var discovered: bool = false
var _foliage: Node2D = null
var _label: Label = null
var _trees: Array = []
var stop: HiddenTaproomStop = null

func setup(id: String) -> void:
	spot_id = id
	var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(id, {})
	name = "HiddenTaproom_%s" % id
	position = meta.get("pos", Vector2.ZERO)
	z_index = -1
	var col := CollisionShape2D.new()
	var sh := CircleShape2D.new()
	sh.radius = float(meta.get("clear_r", 150.0))
	col.shape = sh
	add_child(col)
	body_entered.connect(_on_body_entered)
	_build_seats(meta.get("seats", []))
	_foliage = Node2D.new()
	_foliage.name = "ConcealFoliage"
	_foliage.z_index = 2
	add_child(_foliage)
	_foliage.draw.connect(_draw_bushes)
	var kinds: Array = meta.get("tree_art", ["Oak"])
	for t in meta.get("trees", []):
		var tree := TreeArt.new()
		tree.species = kinds[_trees.size() % kinds.size()]
		tree.seed_i = absi(hash("%s:%d" % [id, _trees.size()]))
		tree.position = t
		_foliage.add_child(tree)
		_trees.append(tree)
	add_child(LegalTaproomDecor.make(id, true))
	stop = HiddenTaproomStop.new()
	stop.name = "Stop"
	stop.spot = id
	stop.position = FRIDGE_AT
	add_child(stop)
	add_child(LegalTaproomDecor.make(id, false))
	_label = Label.new()
	_label.name = "SpotMeta"
	_label.visible = false
	_label.text = str(meta.get("name", id))
	add_child(_label)
	set_meta("spot_id", id)
	set_meta("kind", "taproom")
	set_meta("trail", str(meta.get("trail", "")))
	set_meta("placement", meta.duplicate(true))

func _ready() -> void:
	var ts = get_node_or_null("/root/TrailState")
	discovered = ts != null and ts.is_found(spot_id)
	set_meta("discovered", discovered)
	if ts:
		ts.changed.connect(queue_redraw)

## Logs + stumps are solid: you walk round them.
func _build_seats(seats: Array) -> void:
	var body := StaticBody2D.new()
	body.name = "Seats"
	add_child(body)
	for s in seats:
		var key := str(s[0])
		var cs := CollisionShape2D.new()
		cs.position = s[1]
		if key.begins_with("log_"):
			var cap := CapsuleShape2D.new()
			cap.radius = 9.0
			cap.height = 150.0 if key.ends_with("_0") else 130.0
			cs.shape = cap
			# sprite angles turn clockwise from "lying left to right"; a capsule starts upright
			cs.rotation = PI * 0.5 + deg_to_rad(float(key.get_slice("_", 2)))
		else:
			var circle := CircleShape2D.new()
			circle.radius = 12.0
			cs.shape = circle
		body.add_child(cs)

func _on_body_entered(body: Node2D) -> void:
	if not (body is CharacterBody2D):
		return
	if discovered:
		return
	discovered = true
	set_meta("discovered", true)
	_found.call_deferred()   # not inside the physics callback: it opens a menu and the ground listens

func _found() -> void:
	var ts = get_node_or_null("/root/TrailState")
	if ts and ts.mark_found(spot_id):
		stop.show_discovery()

func _process(_delta: float) -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if not (pl is Node2D):
		return
	var at: Vector2 = (pl as Node2D).global_position
	if global_position.distance_to(at) > FOLIAGE_RANGE:
		return
	# only the trees you're behind / under part; the rest keep the clearing closed in
	for t in _trees:
		(t as TreeArt).update_state(at)

func _draw() -> void:
	var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(spot_id, {})
	var r := float(meta.get("clear_r", 150.0))
	# trodden earth, soft at the edge
	draw_texture_rect(_earth(), Rect2(-r, -r * 0.9, r * 2.0, r * 1.8), false)
	var ts = get_node_or_null("/root/TrailState")
	if ts and LegalTaproom.has(ts, spot_id, "stone"):
		TaproomProps.draw(self, "stone_floor", Vector2(0, 6))
	var seats: Array = (meta.get("seats", []) as Array).duplicate()
	seats.sort_custom(func(a, b): return a[1].y < b[1].y)
	TreeArt.art_load()
	for s in seats:
		var key := str(s[0])
		if key.begins_with("log_"):
			ForestGround._sprite(self, key, s[1])
		else:
			_draw_stump(key, s[1])

func _draw_stump(key: String, at: Vector2) -> void:
	var t: Texture2D = TreeArt._tex.get(key)
	if t == null:
		return
	var m: Dictionary = TreeArt._meta[key]
	var an: Array = m.anchor
	draw_texture_rect(t, Rect2(at - Vector2(float(an[0]), float(an[1])) * 0.5, Vector2(float(m.w), float(m.h)) * 0.5), false)

static var _earth_tex: GradientTexture2D = null

static func _earth() -> GradientTexture2D:
	if _earth_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		g.colors = PackedColorArray([Color(0.40, 0.31, 0.19, 0.75), Color(0.38, 0.30, 0.18, 0.6), Color(0.36, 0.29, 0.17, 0.0)])
		_earth_tex = GradientTexture2D.new()
		_earth_tex.gradient = g
		_earth_tex.fill = GradientTexture2D.FILL_RADIAL
		_earth_tex.fill_from = Vector2(0.5, 0.5)
		_earth_tex.fill_to = Vector2(1.0, 0.5)
	return _earth_tex

func _draw_bushes() -> void:
	var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(spot_id, {})
	var art := str(meta.get("bush_art", "bramble"))
	var variants := 4 if art == "rock_b" else 3
	var i := 0
	for b in meta.get("bushes", []):
		ForestGround._sprite(_foliage, "%s_%d" % [art, i % variants], b)
		i += 1
