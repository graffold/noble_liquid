# bridge_site.gd — the walking player's spot at the bridge to the cave (outside).
# E (via VesselInteractionManager) → CaveFreight's bridge menu: upgrade the old
# wooden bridge with Manganese Steel so a forklift can cross (user 11-30).
extends Area2D

func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	body_entered.connect(_on_in)
	body_exited.connect(_on_out)

func _on_in(b: Node) -> void:
	if b is CharacterBody2D and b.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		var cf = get_node_or_null("/root/CaveFreight")
		var lbl := "Steel bridge (forklifts can cross)" if cf and cf.bridge_upgraded else "Upgrade the bridge (Manganese Steel)"
		if vim:
			vim.register(self, self, lbl)

func _on_out(b: Node) -> void:
	if b is CharacterBody2D and b.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	var cf = get_node_or_null("/root/CaveFreight")
	if cf:
		cf.open_bridge_menu()
