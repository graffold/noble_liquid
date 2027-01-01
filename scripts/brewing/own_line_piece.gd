# own_line_piece.gd — the floor one part of a player's own line takes (a machine, a stretch of
# belt or a pallet's place), so other equipment can't be put on it. Machines are solid; belts
# and pallet places aren't, so a line never walls the player in.
class_name OwnLinePiece
extends StaticBody2D

var size := Vector2.ZERO
var solid := false

func _ready() -> void:
	add_to_group(CellarGear.SOLID_GROUP)
	collision_mask = 0
	if not solid:
		collision_layer = 0
	var col := CollisionShape2D.new()
	col.name = "Col"
	var box := RectangleShape2D.new()
	box.size = size
	col.shape = box
	add_child(col)

func reserved_rect() -> Rect2:
	return Rect2(-size * 0.5, size)
