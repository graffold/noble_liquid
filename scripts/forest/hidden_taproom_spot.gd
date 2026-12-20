# hidden_taproom_spot.gd — a secret outdoor "taproom" clearing off a forest trail.
# Trees + bushes frame the nook; walking behind / through that foliage discovers
# it. Placement metadata lives on HiddenTaproomSpots.SPOTS.
class_name HiddenTaproomSpot
extends Area2D

var spot_id: String = ""
var discovered: bool = false
var _foliage: Node2D = null
var _label: Label = null

func setup(id: String) -> void:
	spot_id = id
	var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(id, {})
	name = "HiddenTaproom_%s" % id
	position = meta.get("pos", Vector2.ZERO)
	z_index = -1
	var col := CollisionShape2D.new()
	var sh := CircleShape2D.new()
	sh.radius = float(meta.get("clear_r", 54.0))
	col.shape = sh
	add_child(col)
	body_entered.connect(_on_body_entered)
	_foliage = Node2D.new()
	_foliage.name = "ConcealFoliage"
	_foliage.z_index = 2
	add_child(_foliage)
	_foliage.draw.connect(_draw_foliage)
	_label = Label.new()
	_label.name = "SpotMeta"
	_label.visible = false
	_label.text = str(meta.get("name", id))
	add_child(_label)
	set_meta("spot_id", id)
	set_meta("kind", "taproom")
	set_meta("trail", str(meta.get("trail", "")))
	set_meta("placement", meta.duplicate(true))

func _on_body_entered(body: Node2D) -> void:
	if not (body is CharacterBody2D):
		return
	if discovered:
		return
	discovered = true
	set_meta("discovered", true)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(spot_id, {})
		gm.show_toast("A hidden clearing behind the trees — %s." % str(meta.get("name", "a quiet taproom spot")), 2.8)
	queue_redraw()
	if _foliage:
		_foliage.queue_redraw()

func _process(_delta: float) -> void:
	if _foliage == null:
		return
	var pl = get_tree().get_first_node_in_group("player")
	if pl is Node2D:
		var d: float = global_position.distance_to((pl as Node2D).global_position)
		var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(spot_id, {})
		# walking through the concealing ring parts the foliage
		var conceal_r := float(meta.get("conceal_r", 92.0))
		_foliage.modulate.a = 0.38 if d < conceal_r else 1.0
		if d < conceal_r * 0.72 and not discovered:
			_on_body_entered(pl as Node2D)

func _draw() -> void:
	var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(spot_id, {})
	var r := float(meta.get("clear_r", 54.0))
	draw_circle(Vector2.ZERO, r, Color(0.34, 0.30, 0.18, 0.42 if discovered else 0.18))
	if discovered:
		draw_arc(Vector2.ZERO, r - 4.0, 0.0, TAU, 24, Color(0.72, 0.58, 0.28, 0.55), 2.0, true)

func _draw_foliage() -> void:
	var meta: Dictionary = HiddenTaproomSpots.SPOTS.get(spot_id, {})
	var trees: Array = meta.get("trees", [])
	var bushes: Array = meta.get("bushes", [])
	for t in trees:
		var p: Vector2 = t if t is Vector2 else Vector2(float(t[0]), float(t[1]))
		_foliage.draw_circle(p + Vector2(4, 8), 16.0, Color(0, 0, 0, 0.22))
		_foliage.draw_rect(Rect2(p + Vector2(-3, 2), Vector2(6, 16)), Color(0.34, 0.24, 0.14))
		_foliage.draw_circle(p + Vector2(0, -10), 18.0, Color(0.18, 0.36, 0.16))
		_foliage.draw_circle(p + Vector2(-8, -4), 12.0, Color(0.16, 0.32, 0.14))
		_foliage.draw_circle(p + Vector2(9, -5), 11.0, Color(0.2, 0.38, 0.17))
	for b in bushes:
		var q: Vector2 = b if b is Vector2 else Vector2(float(b[0]), float(b[1]))
		_foliage.draw_circle(q + Vector2(2, 4), 11.0, Color(0, 0, 0, 0.18))
		for k in 6:
			var a := TAU * float(k) / 6.0
			_foliage.draw_circle(q + Vector2.from_angle(a) * 7.0, 7.5, Color(0.17, 0.34, 0.15))
		_foliage.draw_circle(q, 8.0, Color(0.22, 0.4, 0.18))
