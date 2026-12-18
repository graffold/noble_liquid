# npc_manager.gd
extends Node
class_name NPCManager

var all_npcs: Array = []

func _ready() -> void:
	all_npcs = get_children().filter(func(c): return c is NPCCharacter)

func tick_day() -> void:
	pass  # NPCs refresh dialogue, schedules, etc.

func get_npcs_near(pos: Vector2, radius: float) -> Array:
	return all_npcs.filter(func(n): return n.global_position.distance_to(pos) <= radius)
