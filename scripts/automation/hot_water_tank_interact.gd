# hot_water_tank_interact.gd — the E-key zone round a hot water tank: opens its set-up menu.
extends Area2D

func _ready() -> void:
	body_entered.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").register(self, get_parent(), "Hot Water Tank"))
	body_exited.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").unregister(self))

func interact_from_manager() -> void:
	HotWaterTankMenu.open(get_parent().entry)
