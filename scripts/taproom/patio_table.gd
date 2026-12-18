extends Node2D
class_name PatioTable
## One patio picnic table as the taproom sees a table (group "taproom_tables": table
## lights, glass spots, bussing). Room-local position = the table centre. The art +
## collision are drawn by PatioArea; this node only answers "where does my glass go".

var slot := 0

## Picnic top: 0.76 m high (26.6 px up on screen), 0.76 m deep (±20.8 px).
const TOP_DY := -26.6
const TOP_HALF_D := 20.8

func _ready() -> void:
	add_to_group("taproom_tables")
	add_to_group("patio_tables")

## Where a guest's glass stands: on their side of the top, in front of their seat.
## `seat_world` / the result are WORLD positions (customer_base works in world).
func glass_spot(seat_world: Vector2) -> Vector2:
	var room := get_parent()
	while room != null and not (room is Node2D and room.name == "Taproom"):
		room = room.get_parent()
	if room == null:
		return seat_world
	var r := room as Node2D
	var seat_l: Vector2 = r.to_local(seat_world)
	var c: Vector2 = r.to_local(global_position)
	var off := seat_l - c
	var side := signf(off.y)
	return r.to_global(Vector2(c.x + off.x * 0.85, c.y + TOP_DY + side * TOP_HALF_D * 0.55))
