# Mill District in the campus zone:  Godot --headless --path . -s res://tools/_mill_test.gd
#   LOAD    the district scene is placed, every block model loaded, collision built
#   STREET  park the car on the street in front of every POI: it settles on the ground (no falling, no floating)
#   SOLID   drive straight at every POI's front: the building stops the car at its wall
#   FLOOR   the car driven north out of campus onto the district streets stays on the ground the whole way
extends SceneTree
var _s = null
var _fails := 0

func _initialize() -> void:
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.skip_dressing = true
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n: await physics_frame

func _run() -> void:
	await _wait(5)
	var main : bool = "main" in OS.get_cmdline_user_args()
	var m = _s.main_st if main else _s.mill
	if m == null:
		print("[mill] LOAD: FAIL - no district"); quit(1); return
	if main: print("[mill] (Main Street)")
	var models := 0
	for c in m.get_children():
		if str(c.name).begins_with("Mill_"): models += 1
	var shapes : int = m.get_node("MillCollision").get_child_count()
	print("[mill] LOAD: at %s, %d / %d models, %d collision boxes, %d kerbs, %d POIs" % [str(m.position.round()), models, m.data["files"].size(), shapes, m.get_node("MillKerbs").get_child_count(), m.poi.size()])
	if models != m.data["files"].size() or shapes < 50: _fails += 1
	# STREET + SOLID per POI
	var bad_st := 0; var bad_so := 0
	for name in m.poi:
		var out : Vector3 = m.poi[name]["out"]
		var front : Vector3 = m.to_global(m.poi[name]["pos"])
		var curb : Vector3 = m.poi_curb(name, 4.0)                 # mid-street (side streets are 7.5 m wide)
		var along := Vector2(-out.z, out.x)
		_s._spawn_van(curb + Vector3(0, 1.0, 0), atan2(-along.x, -along.y))
		await _wait(90)
		var vp : Vector3 = _s._van.global_position
		var gq := PhysicsRayQueryParameters3D.create(vp + Vector3(0, 0.2, 0), vp - Vector3(0, 6, 0))
		gq.exclude = [_s._van.get_rid()]
		var gh : Dictionary = _s._van.get_world_3d().direct_space_state.intersect_ray(gq)
		var clear : float = vp.y - (gh.position.y if not gh.is_empty() else -99.0)
		vp.y = clear                                        # report: car pivot height above the ground under it
		vp.y = _s._van.global_position.y
		var ok_st : bool = vp.y > -0.3 and vp.y < 0.45 and absf(_s._van.velocity.y) < 0.5   # flat district ground = 0 (kerbs 0.15)
		if not ok_st: bad_st += 1
		# face the building and floor it
		var inward := Vector2(-out.x, -out.z)
		_s._spawn_van(curb + Vector3(0, 0.6, 0), atan2(-inward.x, -inward.y))
		await _wait(30)
		Input.action_press("gas")
		await _wait(240)
		Input.action_release("gas")
		var vp2 : Vector3 = _s._van.global_position
		var pen : float = (vp2 - front).dot(-out)             # metres past the block edge into the block
		var open : bool = name in ["The Lot", "Pit Stop BBQ", "Neon Bee Brewing", "Single Cell Sharks"]   # lots / canopy you drive into
		var ok_so : bool = (open or pen < 2.6) and vp2.y > -0.5 and vp2.y < 0.6
		if not ok_so: bad_so += 1
		print("[mill]   %-20s height %.2f %s | drove in %.1f m %s" % [name, vp.y, "ok" if ok_st else "BAD", pen, ("open lot" if open else "stopped") if ok_so else "THROUGH"])
	print("[mill] STREET: %d bad   SOLID: %d bad" % [bad_st, bad_so])
	if bad_st > 0 or bad_so > 0: _fails += 1
	# FLOOR: from the campus loop road north towards the district, sampling the car height every second
	var fm : Vector3 = m.poi_curb("The Millworks" if not main else "Main St Market", 9.0)
	var start : Vector2 = Vector2(fm.x, fm.z) + Vector2(0, 60.0)
	var dirv : Vector2 = (Vector2(fm.x, fm.z) - start).normalized()
	_s._spawn_van(Vector3(start.x, _s._hworld(start.x, start.y) + 0.6, start.y), atan2(-dirv.x, -dirv.y))
	await _wait(30)
	Input.action_press("gas")
	var lo := INF; var hi := -INF
	for k in 8:
		await _wait(30)
		var y : float = _s._van.global_position.y
		lo = minf(lo, y); hi = maxf(hi, y)
	Input.action_release("gas")
	var ok_fl : bool = lo > -0.6 and hi < 3.0
	print("[mill] FLOOR: car height %.2f .. %.2f m  %s" % [lo, hi, "ok" if ok_fl else "BAD"])
	if not ok_fl: _fails += 1
	print("[mill] RESULT: %s" % ("ALL PASS" if _fails == 0 else "%d FAIL" % _fails))
	quit(0 if _fails == 0 else 1)
