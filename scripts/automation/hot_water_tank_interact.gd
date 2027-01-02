# hot_water_tank_interact.gd — the E-key zone round a water, caustic or acid tank, a cleaning pathway, a control panel or a yeast prop tank: opens its set-up menu.
extends Area2D

func _ready() -> void:
	body_entered.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").register(self, get_parent(), _name()))
	body_exited.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").unregister(self))

func _name() -> String:
	var s: Dictionary = get_parent().entry[4]
	if get_parent() is PropTank:
		return get_parent().get_display_name()
	return "Control panel" if ControlPanel.is_panel(s) else ChemTank.tank_name(s).capitalize()

func interact_from_manager() -> void:
	var entry: Array = get_parent().entry
	if ControlPanel.is_panel(entry[4]):
		ControlPanelMenu.open(entry)
	elif get_parent() is PropTank:
		PropTankMenu.open(get_parent())
	elif CipPathway.is_path(entry[4]):
		CipPathwayMenu.open(entry)
	elif ChemTank.is_chem(entry[4]):
		ChemTankMenu.open(entry)
	else:
		HotWaterTankMenu.open(entry)
