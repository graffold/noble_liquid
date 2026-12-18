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
	if pm.has_method("go_to"):
		pm.go_to(target_scene, spawn_position)
