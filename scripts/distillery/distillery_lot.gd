# distillery_lot.gd — the distillery's lot in the yard (outside.tscn, World/Distillery; Distillery.LOT).
# Empty: a sign to walk up to (the permit, then the builders). Once it's open: the building and its door.
extends Node2D

const SPOT := preload("res://scripts/distillery/distillery_spot.gd")
const DOOR_X := 115.0                     # from the lot's left edge
var _shown := ""

func _ready() -> void:
	position = Distillery.LOT.position
	# the ground it stands on, so nobody builds or farms there (watershed_editor.gd)
	var v := ColorRect.new()
	v.name = "V"
	v.size = Distillery.LOT.size
	v.visible = false
	add_child(v)
	var ds = get_node_or_null("/root/DistilleryState")
	if ds:
		ds.changed.connect(_sync)
	_sync()

func _sync() -> void:
	var ds = get_node_or_null("/root/DistilleryState")
	if ds == null:
		return
	var now := "open" if ds.still_fixed else ("building" if ds.open_day >= 0 else "empty")
	if now == _shown:
		return
	_shown = now
	for c in get_children():
		if c.name != "V":
			remove_child(c)
			c.queue_free()
	if now == "open":
		_building()
	else:
		_sign(now)

func _sign(now: String) -> void:
	var s := Sprite2D.new()
	s.texture = load("res://assets/distillery/lot_%s.png" % now)
	s.scale = Vector2(0.5, 0.5)
	s.position = Distillery.LOT.size * 0.5
	add_child(s)
	var spot: Area2D = SPOT.new()
	spot.page = "lot"
	spot.prompt = "The distillery lot"
	spot.reach = Distillery.LOT.size
	spot.position = Distillery.LOT.size * 0.5
	add_child(spot)

func _building() -> void:
	var size := Distillery.LOT.size
	var body := StaticBody2D.new()
	body.add_child(_shape(size, size * 0.5))
	add_child(body)
	var walk := ColorRect.new()
	walk.name = "Sidewalk"
	walk.position = Vector2(DOOR_X - 70.0, size.y + 2.0)
	walk.size = Vector2(140, 28)
	walk.color = Color(0.52, 0.52, 0.5)
	add_child(walk)
	var ext := BreweryExterior.new()
	ext.name = "Exterior"
	ext.kind = "distillery"
	ext.footprint = Distillery.LOT
	ext.id_flags = {"roof": true, "color": true, "props": true}
	add_child(ext)
	var door := SceneDoor.new()
	door.name = "Entrance"
	door.position = Vector2(DOOR_X, size.y)
	door.target_scene = "res://scenes/distillery.tscn"
	door.spawn_position = Vector2(590, 660)
	door.add_child(_shape(Vector2(140, 30)))
	add_child(door)

func _shape(size: Vector2, at: Vector2 = Vector2.ZERO) -> CollisionShape2D:
	var c := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = size
	c.shape = r
	c.position = at
	return c
