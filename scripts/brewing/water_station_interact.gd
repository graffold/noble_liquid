# water_station_interact.gd — the Water Station's walk-up zone. VesselInteractionManager
# calls interact_from_manager() on the registered Area2D; this hands it to the station.
extends Area2D

func interact_from_manager() -> void:
	var s = get_parent()
	if s and s.has_method("interact_from_manager"):
		s.interact_from_manager()
