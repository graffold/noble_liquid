# livery_vinyls_test.gd — headless: every livery vinyl draws, filled and outlined.
# For each shape in the editor's palette: it has polygons, every polygon can be filled
# (Godot can triangulate it), outline mode gives something to stroke, the shape fits the
# unit box, and it has a display name. Also: the new silhouettes come from the data file,
# old ids that saved designs use still resolve, and every award stamp still draws.
# Run: godot --headless --path <project> --script scripts/tests/livery_vinyls_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	if not cond:
		print("  FAIL " + msg)
		_fails += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var lib: GDScript = load("res://scripts/ui/livery/livery_shape_library.gd")
	var cats: Dictionary = lib.CATEGORIES
	var seen := {}
	var drawn := 0
	for cat: String in cats:
		for id: String in cats[cat]:
			if seen.has(id):
				continue
			seen[id] = true
			var polys: Array = lib.polygons(id)
			_check(not polys.is_empty(), "%s has polygons" % id)
			var box := Rect2()
			var first := true
			for p: PackedVector2Array in polys:
				_check(p.size() >= 3, "%s: polygon has 3+ points" % id)
				_check(not Geometry2D.triangulate_polygon(p).is_empty(), "%s: a polygon of %d points can be filled" % [id, p.size()])
				for v in p:
					box = Rect2(v, Vector2.ZERO) if first else box.expand(v)
					first = false
			_check(box.position.x >= -0.5 and box.position.y >= -0.5 and box.end.x <= 0.5 and box.end.y <= 0.5, "%s fits the unit box (%s)" % [id, box])
			_check(not lib.draw_polygons(id, true).is_empty(), "%s has an outline" % id)
			var name: String = lib.display_name(id)
			_check(name != "" and name != id, "%s has a display name (%s)" % [id, name])
			drawn += 1
	print("  ok   %d palette shapes fill and outline" % drawn)

	# The remade symbols are the drawn silhouettes, not the old code-drawn shapes.
	for id in ["mash_paddle", "fish", "wolf", "pine", "football", "chess_board", "lauter_pint", "dog_lab", "celtic_corner"]:
		_check(lib.has_baked(id), "%s comes from data/livery_vinyls.json" % id)
		_check(seen.has(id), "%s is in the palette" % id)
	# Ids that older saved designs may hold keep resolving.
	for id in ["hop_wide", "bridge", "road", "river", "shield", "lion", "checker", "stripes", "circle"]:
		_check(not lib.polygons(id).is_empty(), "old id %s still draws" % id)

	# Medals, cups and ribbons.
	var awards: GDScript = load("res://scripts/ui/livery/livery_award_stamps.gd")
	var n := 0
	for id: String in awards.all_ids():
		for p: PackedVector2Array in lib.polygons(id):
			_check(not Geometry2D.triangulate_polygon(p).is_empty(), "%s can be filled" % id)
		_check(not lib.draw_polygons(id, true).is_empty(), "%s has an outline" % id)
		n += 1
	print("  ok   %d award stamps fill and outline" % n)

	print("livery_vinyls_test: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(1 if _fails else 0)
