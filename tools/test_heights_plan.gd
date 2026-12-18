# The 2026-11 Heights re-layout in the driving zone: Union Hill, the stadium, the campus stops, the tight edge.
#   Godot --headless --path . -s res://tools/test_heights_plan.gd
# Checks: the three areas load; every new stop has a curb ON a road with solid ground under it; the venue names
# match VenueAccounts.NAMED; the edge walls + new roads are in; Union Hill's houses are placed.
extends SceneTree

const STOPS := ["Circle Market", "The Steeple Tavern", "Rowhouse Kitchen", "Parkside Bakehouse",
	"Bluffside Stadium Concessions", "Student Union Dock", "Campus Farmers' Market"]
var _s = null
var _f := 0
var _fail := 0

func _check(ok: bool, what: String) -> void:
	print(("  PASS " if ok else "  FAIL ") + what)
	if not ok:
		_fail += 1

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)

func _process(_d: float) -> bool:
	_f += 1
	if _f < 4:
		return false
	print("[heights plan test]")
	_check(_s.plan_areas.size() == 3, "3 re-layout areas loaded (%d)" % _s.plan_areas.size())
	var names := {}
	for a in _s.plan_areas:
		for k in a.poi:
			names[k] = a
	var space = _s.get_world_3d().direct_space_state
	var named : Array = []
	var va_named : Dictionary = load("res://scripts/sales/venue_accounts.gd").NAMED["the_heights"]
	for t in va_named:
		named.append_array(va_named[t])
	for st in STOPS:
		_check(names.has(st), "stop exists: %s" % st)
		if not names.has(st):
			continue
		var c : Vector3 = names[st].poi_curb(st)
		_check(_s._on_road(Vector2(c.x, c.z)), "%s curb is on a road (%.0f, %.0f)" % [st, c.x, c.z])
		var q := PhysicsRayQueryParameters3D.create(c + Vector3(0, 40, 0), c + Vector3(0, -40, 0))
		var hit : Dictionary = space.intersect_ray(q)
		_check(not hit.is_empty() and absf(float(hit["position"].y) - _s._hworld(c.x, c.z)) < 1.5,
			"%s has ground under its curb" % st)
		_check(named.has(st), "%s is a Heights venue (VenueAccounts.NAMED)" % st)
	var uh = null
	for a in _s.plan_areas:
		if a.area_name == "Union Hill":
			uh = a
	var houses := 0
	for c in uh.get_children():
		if c is MultiMeshInstance3D and str(c.name).contains("Body"):
			houses += (c as MultiMeshInstance3D).multimesh.instance_count
	_check(houses >= 250, "Union Hill rowhouses placed (%d)" % houses)
	_check(_s._plan.get("edge_walls", []).size() > 100, "tight-edge walls (%d)" % _s._plan.get("edge_walls", []).size())
	var streets := 0
	for r in _s._data["roads"]:
		if str(r["kind"]) in ["street", "ring"]:
			streets += 1
	_check(streets >= 20, "new streets + roundabouts joined the road network (%d)" % streets)
	print("[heights plan test] %s (%d failed)" % ["ALL PASS" if _fail == 0 else "FAILED", _fail])
	quit(_fail)
	return true
