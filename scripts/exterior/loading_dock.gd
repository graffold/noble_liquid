# loading_dock.gd — the brewery's loading dock (outside.tscn, World/LoadingDock), with your delivery
# car backed up to it. The dock belongs to the loading door, so when the brewery grows south in front
# of that door, the dock and the car move out with it (SiteGrid.outside_dock_pos).
# Art: tools/blender/build_yard.py.
extends Node2D

const PIC_BELOW := 186.0             # the picture's middle is this far below the wall (3.4 m)
const CAR_BELOW := 212.0             # and the car's middle
const PLATFORM := Vector2(252, 69)

var _cars: ParkedCars = null

func _ready() -> void:
	# the ground it stands on, so nobody builds or farms there (watershed_editor.gd)
	var v := ColorRect.new()
	v.name = "V"
	v.position = Vector2(-164, 0)
	v.size = Vector2(312, 334)
	v.visible = false
	add_child(v)
	var pic := Sprite2D.new()
	pic.texture = load("res://assets/exterior/yard/dock.png")
	pic.scale = Vector2(0.5, 0.5)
	pic.position.y = PIC_BELOW
	pic.z_index = 3
	add_child(pic)
	var body := StaticBody2D.new()
	var col := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = PLATFORM
	col.shape = box
	col.position.y = PLATFORM.y * 0.5
	body.add_child(col)
	add_child(body)
	var van := get_node_or_null("../DeliveryVan")
	if van:
		_cars = ParkedCars.new()
		_cars.name = "Car"
		van.add_child(_cars)
	SiteGrid.changed.connect(_place)
	DeliveryRoutes.cars_changed.connect(_park)
	_place()
	_park.call_deferred()

func _place() -> void:
	position = SiteGrid.outside_dock_pos("brewery")
	var van := get_node_or_null("../DeliveryVan") as Node2D
	if van:
		van.position = position + Vector2(0, CAR_BELOW)

func _park() -> void:
	if _cars:
		_cars.park([DeliveryVehicleDatabase.at(DeliveryRoutes.van_vehicle).display_name])
