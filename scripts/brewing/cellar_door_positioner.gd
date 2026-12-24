# cellar_door_positioner.gd — drops one under World in main.tscn. It hides the
# brewery-side "TANK CELLAR" door until a tank-farm wing has been placed outside,
# then moves the door + its label to the interior spot matching the edge the wing
# was attached to (SiteGrid.tank_farms).
extends Node

func _ready() -> void:
	await get_tree().process_frame
	var scene := get_tree().current_scene
	if scene == null:
		return
	var door := scene.get_node_or_null("World/CellarDoor") as Node2D
	var lbl := scene.get_node_or_null("World/CellarDoorLbl") as Control
	var farms: Array = SiteGrid.tank_farms
	if farms.is_empty():
		if door != null:
			door.visible = false
			door.set_deferred("monitoring", false)
		if lbl != null:
			lbl.visible = false
		return
	var pos: Vector2 = farms[0].door
	if door != null:
		door.position = pos
		door.visible = true
		door.set_deferred("monitoring", true)
	if lbl != null:
		lbl.position = pos + Vector2(-70.0, -36.0)
		lbl.visible = true
