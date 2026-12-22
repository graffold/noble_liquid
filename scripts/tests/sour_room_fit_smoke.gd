# sour_room_fit_smoke.gd — the biggest coolship fits in the Sour Warehouse
# (user 12-21). With a 250 BBL brewhouse: build the 250 BBL coolship and three
# 250 BBL foeders, and check every one sits inside the walls and nothing on the
# floor overlaps anything else. Then every size in between, one at a time.
# Run:  Godot --headless --path . -s res://scripts/tests/sour_room_fit_smoke.gd
extends SceneTree

const SCENE := "res://scenes/sour_warehouse.tscn"
var fail := 0
var SVS
var BOUNDS: Rect2

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[ROOMFIT] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1
	return ok

func _overlaps() -> Array:
	var rects: Array = SVS.floor_obstacles(self, null)
	var bad: Array = []
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if (rects[i] as Rect2).intersects(rects[j]):
				bad.append("%s × %s" % [rects[i], rects[j]])
	return bad

func _inside(n: Node2D, foot: Vector2) -> bool:
	return BOUNDS.encloses(Rect2(n.global_position - foot / 2.0, foot))

func _run() -> void:
	SVS = load("res://scripts/data/sour_vessel_spec.gd")
	BOUNDS = load("res://scripts/brewing/foeder.gd").SOUR_BOUNDS
	root.get_node("/root/BrewhouseLoadout").size_bbl = 250
	change_scene_to_file(SCENE)
	for i in 8:
		await process_frame
	_check(_overlaps().is_empty(), "the starting layout has no overlaps")
	var cool = get_nodes_in_group("coolships")[0]
	var body: Node2D = cool.get_parent()
	for s in [15, 30, 50, 100, 250]:
		_check(SVS.build(self, "coolship", s) == "", "build a %d BBL coolship" % s)
		var foot: Vector2 = SVS.foot_px("coolship", s)
		_check(_inside(body, foot), "  …%.0f × %.0f ft pan sits inside the walls at %s" % [foot.x / SVS.PX_PER_FT, foot.y / SVS.PX_PER_FT, body.global_position])
		var bad := _overlaps()
		_check(bad.is_empty(), "  …and clears everything else%s" % ("" if bad.is_empty() else ": " + ", ".join(bad)))
	_check(String(body.get_node("SourArt").kind) == "coolship_250", "the 250 BBL pan draws with its own art")
	# under the louvres (the night air comes in there)
	var lx: Vector2 = load("res://scripts/brewing/sour_warehouse_scene.gd").LOUVRE_X
	var half: Vector2 = SVS.foot_px("coolship", 250) / 2.0
	_check(body.global_position.x - half.x >= lx.x - 40.0 and body.global_position.x + half.x <= lx.y + 40.0, "the big pan sits under the louvres")
	for k in 3:
		_check(SVS.build(self, "foeder", 250) == "", "build 250 BBL foeder #%d" % (k + 1))
	var tank = get_nodes_in_group("sour_blend_tanks")[0]
	_check(SVS.build(self, "blend_tank", 250) == "", "build a 250 BBL blending tank")
	_check(absf(tank.capacity_gal() - 7750.0) < 0.01 and _inside(tank, SVS.foot_px("blend_tank", 250)), "  …7750 gal, inside the walls at %s" % tank.global_position)
	var bad2 := _overlaps()
	_check(bad2.is_empty(), "250 BBL coolship + three 250 BBL foeders + a 250 BBL blending tank: nothing overlaps%s" % ("" if bad2.is_empty() else ": " + ", ".join(bad2)))
	for f in get_nodes_in_group("foeders"):
		_check(float(f.capacity_bbl) == 250.0 and _inside(f, SVS.foot_px("foeder", 250)), "%s is 250 BBL and inside the walls at %s" % [f.get_display_name(), f.global_position])
	print("[ROOMFIT] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
