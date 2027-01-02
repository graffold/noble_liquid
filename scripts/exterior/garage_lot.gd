# garage_lot.gd — the garage in the yard (outside.tscn, World/Garage): the cars you own stand in front
# of it. Walk up and press E to buy, paint and upgrade cars, or pick the one you deliver with
# (CarSelectScreen.open_garage). The delivery car is at the loading dock.
# Art: tools/blender/build_yard.py. This node is the middle of the front wall.
extends Node2D

const SIZE := Vector2(410, 230)
const APRON_BELOW := 142.0
const SHOWN := 3                     # bays out front; the other cars are inside
const BAY := 2.4                     # metres from one bay to the next (build_yard.py)

var _cars: ParkedCars = null
var _more: Label = null
var _bodies: Node2D = null

func _ready() -> void:
	# the ground it stands on, so nobody builds or farms there (watershed_editor.gd)
	var v := ColorRect.new()
	v.name = "V"
	v.position = Vector2(-SIZE.x * 0.5, -SIZE.y)
	v.size = Vector2(SIZE.x, SIZE.y + 268.0)
	v.visible = false
	add_child(v)
	_picture("garage_apron", APRON_BELOW, 1)
	_picture("garage", -71.0, 6)     # over the player, like the other buildings
	var wall := StaticBody2D.new()
	wall.add_child(_box(SIZE, Vector2(0, -SIZE.y * 0.5)))
	add_child(wall)
	_bodies = Node2D.new()
	add_child(_bodies)
	_cars = ParkedCars.new()
	_cars.spacing = BAY
	_cars.position.y = APRON_BELOW + 4.0
	_cars.z_index = 4
	add_child(_cars)
	_more = Label.new()
	_more.position = Vector2(-150, -62)
	_more.size = Vector2(300, 20)
	_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_more.add_theme_font_size_override("font_size", 13)
	_more.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	_more.z_index = 7
	add_child(_more)
	var spot := Area2D.new()
	spot.name = "Spot"
	spot.add_child(_box(Vector2(SIZE.x + 40.0, 330), Vector2(0, 155)))
	spot.body_entered.connect(func(b: Node2D):
		if b is CharacterBody2D:
			VesselInteractionManager.register(self, spot, "Garage"))
	spot.body_exited.connect(func(b: Node2D):
		if b is CharacterBody2D:
			VesselInteractionManager.unregister(self))
	add_child(spot)
	DeliveryRoutes.cars_changed.connect(_park)
	_park.call_deferred()

func interact_from_manager() -> void:
	var screen := CarSelectScreen.new()
	get_tree().current_scene.add_child(screen)
	screen.open_garage()

func _park() -> void:
	var at_dock: String = DeliveryVehicleDatabase.at(DeliveryRoutes.van_vehicle).display_name
	var here: Array = DeliveryRoutes.owned_cars.filter(func(c): return c != at_dock)
	var out_front: Array = here.slice(0, SHOWN)
	_cars.park(out_front)
	_more.text = "" if here.size() <= SHOWN else "+ %d more inside" % (here.size() - SHOWN)
	for c in _bodies.get_children():
		c.queue_free()
	for i in out_front.size():
		var b := StaticBody2D.new()
		b.add_child(_box(Vector2(96, 200), _cars.position + Vector2((i - (out_front.size() - 1) * 0.5) * BAY * ParkedCars.PXM, 0)))
		_bodies.add_child(b)

func _picture(file: String, y: float, z: int) -> void:
	var s := Sprite2D.new()
	s.texture = load("res://assets/exterior/yard/%s.png" % file)
	s.scale = Vector2(0.5, 0.5)
	s.position.y = y
	s.z_index = z
	add_child(s)

func _box(size: Vector2, at: Vector2) -> CollisionShape2D:
	var col := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = size
	col.shape = box
	col.position = at
	return col
