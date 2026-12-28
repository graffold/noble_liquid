# borough_map.gd: reads one borough out of data/boroughs.json, the plan the Town Map is drawn from, so the streets you
# drive are the streets on the map. x is east, z is south, in metres.
extends RefCounted
class_name BoroughMap

const DATA_PATH := "res://data/boroughs.json"
const HALF := {"main": 5.0, "local": 4.0, "shortcut": 3.0}      # half of each kind of road's width
const DELIVERS := ["brewery", "bar", "shop"]                     # the kinds of place that buy beer
static var _drive : Dictionary = {}


static func borough(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))[id]


static func points(raw: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in raw:
		out.append(Vector2(p[0], p[1]))
	return out


## The same soft bends as smooth() in tools/valley_map.py, a point about every 4 m.
static func smooth(pts: PackedVector2Array, closed: bool = false) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in (n if closed else n - 1):
		var near := []
		for k in [i - 1, i, i + 1, i + 2]:
			near.append(pts[posmod(k, n)] if closed else pts[clampi(k, 0, n - 1)])
		var steps := maxi(1, int(ceil(near[1].distance_to(near[2]) / 4.0)))
		for s in steps:
			out.append((near[1] as Vector2).cubic_interpolate(near[2], near[0], near[3], float(s) / steps))
	if not closed:
		out.append(pts[n - 1])
	return out


## Every street: [{name, kind, half, line}].
static func streets(b: Dictionary) -> Array:
	return b["roads"].map(func(r): return {"name": r["name"], "kind": r["kind"], "half": HALF[r["kind"]], "line": smooth(points(r["pts"]))})


## [the nearest point on any of these streets, the street, which way it runs there].
static func nearest(ways: Array, p: Vector2) -> Array:
	var best := []
	var best_d := INF
	for w in ways:
		var line : PackedVector2Array = w["line"]
		for i in line.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
			var d := p.distance_squared_to(q)
			if d < best_d:
				best_d = d
				best = [q, w, (line[i + 1] - line[i]).normalized()]
	return best


## The borough in the shape heights2.json has, which is what the deliveries and the route planner read:
## stops [{name, area, pos, out}], roads {kind: lines} and ring (only its first point, where you start).
## pos + out * 7 is the middle of the road outside the door, where you pull up.
static func drive_map(id: String) -> Dictionary:
	if _drive.has(id):
		return _drive[id]
	var b := borough(id)
	var ways := streets(b)
	var stops := []
	var start := []
	for s in b["spots"]:
		var at := Vector2(s["at"][0], s["at"][1])
		var near := nearest(ways, at)
		var out : Vector2 = (near[0] - at).normalized()
		if s["kind"] == "home":
			var back : Vector2 = near[0] - near[2] * 4.0
			start = [[near[0].x, near[0].y], [back.x, back.y]]
		elif s["kind"] in DELIVERS:
			var pos : Vector2 = near[0] - out * 7.0
			stops.append({"name": s["name"], "area": near[1]["name"], "pos": [pos.x, pos.y], "out": [out.x, out.y]})
	var roads := {}
	for w in ways:
		roads.get_or_add(w["kind"], []).append(Array(w["line"]).map(func(p): return [p.x, p.y]))
	_drive[id] = {"stops": stops, "taprooms": [], "roads": roads, "ring": start}
	return _drive[id]
