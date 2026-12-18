# Prints "The Heights · <district> · <compass>" for every drivable Heights shop (feeds DeliveryRoutes.HEIGHTS_AREAS).
#   Godot --headless --path . -s res://tools/_heights_areas.gd
extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)
func _process(_d: float) -> bool:
	_f += 1
	if _f < 5:
		return false
	var names := ["The Tap List", "The Rooftop", "The Warehouse", "The Vault", "The Spark Plug", "The Foundry",
		"Campus Pub", "The Bluffside", "Extra Life", "The Millworks", "Mama Rosa's", "Pit Stop BBQ",
		"Main St Market", "Olson's Corner Market", "Rexford Drug", "Stadium Beer Depot",
		"Circle Market", "The Steeple Tavern", "Rowhouse Kitchen", "Parkside Bakehouse", "Bluffside Stadium Concessions",
		"Student Union Dock", "Campus Farmers' Market"]
	var comp := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	for n in names:
		var pairs := [[_s.get("mill"), "Mill District"], [_s.get("main_st"), "Main Street"]]
		for a in _s.plan_areas:
			pairs.append([a, a.area_name])
		for pair in pairs:
			var d = pair[0]
			if d and d.poi.has(n):
				var p: Vector3 = d.poi_curb(n)
				var dir := "central"
				if Vector2(p.x, p.z).length() > 160.0:
					dir = comp[int(round(fposmod(rad_to_deg(atan2(p.x, -p.z)), 360.0) / 45.0)) % 8]
				print("AREA\t\"%s\": \"The Heights · %s · %s\"," % [n, pair[1], dir])
				print("POS\t\"%s\": Vector2(%.0f, %.0f)," % [n, p.x, p.z])   # feeds DeliveryRoutes.HEIGHTS_MAP_POS
	return true
