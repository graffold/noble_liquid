# co2_tank.gd — CO2 Tank
# The brewery's bulk CO2 tank — usually placed just outside. This node is a
# thin visual + interactive front end: the actual stock, capacity, and
# delivery-order state all live on the Co2Supply autoload (co2_supply.gd), so
# there's nothing here to save beyond where the tank sits in the world (see
# tank_placed / tank_position on Co2Supply, set from computer_menu.gd on
# purchase and kept in sync by Co2TankInteraction when the player moves it).
extends StaticBody2D
class_name Co2Tank

@export var tank_id: int = 0
var custom_name: String = ""

func _ready() -> void:
	if not is_in_group("co2_tanks"):
		add_to_group("co2_tanks")

func get_display_name() -> String:
	return custom_name if custom_name != "" else "CO2 Tank"

## 0-1 how full the tank is, straight from the shared supply.
func get_fill_frac() -> float:
	var supply = get_node_or_null("/root/Co2Supply")
	if supply == null or supply.CAPACITY_LBS <= 0.0:
		return 0.0
	return clampf(supply.co2_lbs / supply.CAPACITY_LBS, 0.0, 1.0)
