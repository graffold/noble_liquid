# Lists every road end in The Heights that doesn't join another road (user 2026-11-02: "that road in the campus
# just stops, it should go around the wall and connect with roads"):
#   Godot --headless --path . -s res://tools/_dead_end_probe.gd
extends SceneTree
var _s = null
var _f := 0
func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)
func _process(_d: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	var ends : Array = _s.dead_ends()
	print("[dead ends] %d" % ends.size())
	for e in ends:
		print("  %-6s end at world (%.0f, %.0f)  wall %.0f m  nearest major road %.0f m  near building: %s" % [e["kind"], e["w"].x, e["w"].y, e["wall_d"], e["major_d"], e["building"]])
	quit()
	return true
