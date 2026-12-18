# Ground heights under the 2026-11 Heights re-layout (stadium, Union Hill, campus stops):
#   Godot --headless --path . -s res://tools/_plan_ground_probe.gd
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
	var plan : Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campus/heights_plan.json"))
	var st : Dictionary = plan["stadium"]
	var c := Vector2(st["c"][0], st["c"][1])
	var lo := INF
	var hi := -INF
	for x in range(-300, 160, 20):
		for z in range(-130, 131, 20):
			var h : float = _s._hworld(c.x + x, c.y + z)
			lo = minf(lo, h); hi = maxf(hi, h)
	print("[probe] stadium area heights %.2f .. %.2f" % [lo, hi])
	lo = INF; hi = -INF
	for hs in plan["union_hill"]["houses"]:
		var h : float = _s._hworld(float(hs["c"][0]), float(hs["c"][1]))
		lo = minf(lo, h); hi = maxf(hi, h)
	print("[probe] union hill heights %.2f .. %.2f" % [lo, hi])
	for k in plan["campus"]["pois"]:
		var p : Array = plan["campus"]["pois"][k]["pos"]
		print("[probe] %s ground %.2f" % [k, _s._hworld(float(p[0]), float(p[1]))])
	quit()
	return true
