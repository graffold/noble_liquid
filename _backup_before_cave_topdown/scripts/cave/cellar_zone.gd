# cellar_zone.gd — Phase 1 placeholder for the barrel-aging cellar chamber.
#
# Aging-only (no brewing here — see design notes). Real temperature/flavor
# effects wait on the barrel/sour-aging system, which doesn't exist elsewhere
# in the project yet; this just marks the space and confirms the mined-out
# chamber concept end to end.
extends Area2D

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Cellar")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.show_toast("Cellar — cool, still air. Good for aging barrels (coming soon).", 3.0)
