# nursery_exterior.gd — the hop nursery seen from outside (outside.tscn,
# World/Nursery): a Blender-rendered Victorian glasshouse on the old 200 x 160
# footprint (tools/blender/hop_nursery/exterior.py), drawn like the brewery's
# outbuildings — the building at z 6 (over the player: it hides you when you
# walk behind it) and its flagstone path + ground shadow at z 4 (under you).
# Hides the flat placeholder box once the art is in; the collision box and the
# Entrance door stay as they were.
extends Node2D

const PLACEHOLDERS := ["V", "DoorVisual", "Sidewalk", "L", "L2", "EnterLbl"]


func _ready() -> void:
	var house := NurseryArt.make("greenhouse_ext", "GreenhouseArt")
	if house == null:
		return
	var ground := NurseryArt.make("greenhouse_ext_ground", "GreenhouseGround")
	if ground:
		ground.z_index = 4
		add_child(ground)
	house.z_index = 6
	add_child(house)
	var building := get_parent()
	for p in PLACEHOLDERS:
		var n := building.get_node_or_null(p) as CanvasItem
		if n:
			n.visible = false
