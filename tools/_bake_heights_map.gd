# Bakes The Heights' GPS map (the same roads + building footprints the delivery phone draws)
# to res://data/heights_map.json, for the parking-lot route planner (RouteOrderOverlay),
# which runs where the campus scene isn't loaded. Re-run if the map moves.
#   Godot --headless --path . -s res://tools/_bake_heights_map.gd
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
	var roads: Array = []
	for sg in _s.get("_segs"):
		roads.append([snappedf(sg[0].x, 0.1), snappedf(sg[0].y, 0.1), snappedf(sg[1].x, 0.1), snappedf(sg[1].y, 0.1), snappedf(float(sg[2]), 0.1)])
	var blocks: Array = []
	var areas: Array = []      # each district's street grid (its blocks' extent) — drawn as road
	var slabs: Array = []      # sidewalk slabs; the gaps between them are the district streets
	for d in [_s.get("mill"), _s.get("main_st")]:      # same footprints as DeliveryRouteDriver._district_blocks
		if d == null or not (d.get("data") is Dictionary):
			continue
		var r: Rect2 = (d.get("bbox") as Rect2).grow(8.0)
		var area: Array = []
		for v in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			var g: Vector3 = d.to_global(Vector3(v.x, 0.0, v.y))
			area.append_array([snappedf(g.x, 0.1), snappedf(g.z, 0.1)])
		areas.append(area)
		for k in d.data.get("slabs", {}):
			var poly: Array = []
			for p in d.data["slabs"][k]:
				var g: Vector3 = d.to_global(Vector3(float(p[0]), 0.0, float(p[1])))
				poly.append_array([snappedf(g.x, 0.1), snappedf(g.z, 0.1)])
			slabs.append(poly)
		for b in d.data.get("boxes", []):
			var c: Vector3 = d.to_global(Vector3(b["c"][0], b["c"][1], b["c"][2]))
			var hx: float = float(b["half"][0])
			var hz: float = float(b["half"][2])
			var yaw: float = float(b.get("yaw", 0.0))
			var ax := Vector2(cos(yaw), -sin(yaw))
			var az := Vector2(sin(yaw), cos(yaw))
			var cc := Vector2(c.x, c.z)
			var poly: Array = []
			for v in [cc + ax * hx + az * hz, cc - ax * hx + az * hz, cc - ax * hx - az * hz, cc + ax * hx - az * hz]:
				poly.append_array([snappedf(v.x, 0.1), snappedf(v.y, 0.1)])
			blocks.append(poly)
	var st: Vector3 = _s.get("_start") if _s.get("_start") != null else Vector3.ZERO
	var out := { "roads": roads, "blocks": blocks, "areas": areas, "slabs": slabs, "start": [snappedf(st.x, 0.1), snappedf(st.z, 0.1)] }
	DirAccess.make_dir_recursive_absolute("res://data")
	var f := FileAccess.open("res://data/heights_map.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("BAKED roads=%d blocks=%d areas=%d slabs=%d start=%s" % [roads.size(), blocks.size(), areas.size(), slabs.size(), str(out["start"])])
	return true
