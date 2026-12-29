# hot_water_tank_interact.gd — the E-key zone round a water, caustic or acid tank, or a cleaning pathway: opens its set-up menu.
extends Area2D

func _ready() -> void:
	body_entered.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").register(self, get_parent(), ChemTank.tank_name(get_parent().entry[4]).capitalize()))
	body_exited.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").unregister(self))

func interact_from_manager() -> void:
	var entry: Array = get_parent().entry
	if CipPathway.is_path(entry[4]):
		CipPathwayMenu.open(entry)
	elif ChemTank.is_chem(entry[4]):
		ChemTankMenu.open(entry)
	else:
		HotWaterTankMenu.open(entry)
