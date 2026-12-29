# distillery_scene.gd — root of distillery.tscn, the room inside the legal distillery: the still
# (distillery_still.gd), the tanks, the bottling bench and the order board (distillery_spot.gd).
extends Node2D

func _ready() -> void:
	RoomFloor.lay(get_node_or_null("World"), "malt_quarry")
