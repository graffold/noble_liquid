# door.gd — reusable scene transition trigger.
# Attach to an Area2D placed in a doorway. When the player walks into it, it
# asks PlayerMover to load `target_scene` and place the player at
# `spawn_position` (in the destination scene's coordinates).
#
# Works for any building (sour warehouse, future malt house, etc.) without
# hardcoding scene names in PlayerMover. The brewery↔outside doors keep using
# PlayerMover's older named-door handlers; this is the general-purpose path.
extends Area2D
class_name SceneDoor

@export_file("*.tscn") var target_scene: String = ""
@export var spawn_position: Vector2 = Vector2.ZERO

func _ready() -> void:
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if not (body is CharacterBody2D):
		return
	var pm = get_node_or_null("/root/PlayerMover")
	if pm == null:
		return
	# Only the player triggers it (ignore other bodies if any exist).
	if pm.get("player") != null and body != pm.player:
		return
	if not pm.has_method("go_to"):
		return
	# A scene can hold the player at the door with a question first (the cave:
	# "all your yeast vent valves are shut", user 12-23). A node in the
	# "leave_guard" group answers leave_warning() with text to ask about, or "".
	# Not while PlayerMover would ignore the door anyway (just arrived, mid-load).
	var busy: bool = bool(pm.get("is_transitioning")) or float(pm.get("_door_cooldown")) > 0.0
	for g in ([] if busy else get_tree().get_nodes_in_group("leave_guard")):
		if g.has_method("leave_warning") and String(g.leave_warning()) != "":
			g.confirm_leave(self, func(): pm.go_to(target_scene, spawn_position))
			return
	pm.go_to(target_scene, spawn_position)
