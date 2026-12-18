# greenhouse_beds.gd — lays out the greenhouse beds along the hop nursery's
# glass side walls (user 11-26). One greenhouse_bed.gd spot per
# GreenhouseState bed: three down the left wall, three down the right.
extends Node2D

const POSITIONS := [Vector2(150, 130), Vector2(150, 260), Vector2(150, 390),
		Vector2(630, 130), Vector2(630, 260), Vector2(630, 390)]

func _ready() -> void:
	var gs = get_node_or_null("/root/GreenhouseState")
	var n: int = gs.BED_COUNT if gs else POSITIONS.size()
	for i in mini(n, POSITIONS.size()):
		var b := Area2D.new()
		b.name = "Bed%d" % i
		b.set_script(load("res://scripts/farming/greenhouse_bed.gd"))
		b.set("bed_i", i)
		b.position = POSITIONS[i]
		add_child(b)
