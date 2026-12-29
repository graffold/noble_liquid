extends SceneTree
# Weighing hops: 20 lb and under pours on the table scale, more goes to the floor scale with
# full 44 lb boxes carried over first; whole cones fill the tub sooner and pour in clumps.
var fails := 0
var inv: Node

func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1

func _open(lbs: float, src: Dictionary, mode := 0) -> Node:
	var m = load("res://scripts/brewing/weigh_hops_minigame.gd").new()
	current_scene.add_child(m)
	m.start([{"hop": "Cascade", "oz": lbs * 16.0, "timing": "60 min boil"}], "", mode)
	m._start_weighing(0)
	m._close_source_dialog()
	m._pick_source(src)
	return m

## Pour exactly the target into each tub until the hop is done; returns how many tubs it took.
func _pour_all(m: Node) -> int:
	var tubs := 0
	while m._phase == m.Phase.SCALE_POUR and tubs < 40:
		m._current_lbs = m._current_target_lbs
		m._finish_paused_fill()
		tubs += 1
	return tubs

func _init() -> void:
	await process_frame
	inv = root.get_node("/root/IngredientInventory")
	var s := Node.new(); root.add_child(s); current_scene = s
	var pellets := {"kind": "purchased", "form": "pellet", "star": 0}
	var cones := {"kind": "home", "form": "whole_cone", "star": 4}
	var View = load("res://scripts/brewing/hop_scale_view.gd")

	print("=== which scale")
	for c in [[1.0, false], [11.5, false], [20.0, false], [20.5, true], [40.0, true]]:
		var m = _open(c[0], pellets)
		_ok("%.1f lb goes on the %s scale" % [c[0], "floor" if c[1] else "table"],
			m._on_floor == c[1] and m._view.on_floor == c[1] and m._view.visible)
		m._on_close(); await process_frame
	var x = _open(100.0, {"kind": "extract", "form": "extract", "star": 0})
	_ok("extract stays on the table", not x._on_floor)
	x._pour_button_held = true
	for i in 90: await process_frame
	_ok("extract runs in one ribbon, not in bits", x._view._strand.visible and x._view._fold.visible and not x._view._stream.emitting)
	_ok("and slower than pellets", x._speed_max() < x.POUR_SPEED_MAX * 0.5)
	x._pour_button_held = false
	for i in 90: await process_frame
	_ok("the ribbon runs out after letting go", not x._view._strand.visible)
	x._on_close(); await process_frame

	print("=== the right amount leaves the stock")
	inv.cascade_oz = 200.0 * 16.0
	var t = _open(20.0, pellets)
	_ok("20 lb of pellets is one tub", _pour_all(t) == 1)
	_ok("20 lb used (%.2f)" % (200.0 - inv.cascade_oz / 16.0), is_equal_approx(inv.cascade_oz, 180.0 * 16.0))
	_ok("scored perfect", t._status[0]["weighed"] and is_equal_approx(t._status[0]["accuracy"], 1.0))
	t._on_close(); await process_frame
	inv.cascade_oz = 200.0 * 16.0
	var b = _open(98.0, pellets)
	_ok("98 lb: two unopened 44 lb boxes first", b._phase == b.Phase.BAGS and b._bags_needed == 2)
	b._move_one_bag(); b._move_one_bag()
	_ok("...then the last 10 lb on the floor scale", b._phase == b.Phase.SCALE_POUR and b._on_floor and is_equal_approx(b._current_target_lbs, 10.0))
	_pour_all(b)
	_ok("98 lb used (%.2f)" % (200.0 - inv.cascade_oz / 16.0), absf(inv.cascade_oz - 102.0 * 16.0) < 0.01)
	b._on_close(); await process_frame

	print("=== whole cones are not pellets")
	inv.home_hops.clear()
	inv.add_home_hops("cascade_oz", "whole_cone", 4, 100.0 * 16.0)
	var w = _open(10.0, cones)
	var need: float = 10.0 * (1.0 + w._whole_cone_penalty())
	_ok("cones: 10 lb of pellets becomes %.2f lb" % need, is_equal_approx(w._remaining_to_weigh, need))
	_ok("the sack and the cones are shown", w._view.form == "whole_cone" and w._view._stream.amount < 30)
	_ok("they pour slower than pellets", w._speed_max() < w.POUR_SPEED_MAX and w._current_pour_speed < w.POUR_SPEED_BASE)
	_ok("they need more than one tub", _pour_all(w) == 2)
	_ok("and all of it leaves the stock", absf(inv.home_hops_oz("cascade_oz", "whole_cone", 4) - (100.0 - need) * 16.0) < 0.01)
	w._on_close(); await process_frame
	_ok("the same pounds fill the tub over twice as high",
		View.tub("pellet", false, "full") / View.tub("whole_cone", false, "full") > 2.0)
	var sum := 0.0
	var lo := 9.0
	var hi := 0.0
	for i in 6000:
		var c: float = load("res://scripts/brewing/weigh_hops_minigame.gd").clump(i / 60.0)
		sum += c; lo = minf(lo, c); hi = maxf(hi, c)
	_ok("clumps: stick (%.2f), drop (%.2f), and even out (%.2f)" % [lo, hi, sum / 6000.0], lo < 0.05 and hi > 1.8 and absf(sum / 6000.0 - 1.0) < 0.06)

	print("=== nothing scores itself")
	for form in ["pellet", "whole_cone"]:
		for lbs in [18.0, 20.0, 30.0]:
			var m = _open(lbs, {"kind": "home", "form": form, "star": 4})
			for i in 1200:
				m._pour_button_held = true
				m._do_pour(1.0 / 60.0)
			_ok("%s, %.0f lb: holding Pour too long overshoots (%.2f over)" % [form, lbs, m._current_lbs - m._current_target_lbs],
				m._current_lbs - m._current_target_lbs > m._good())
			m._on_close(); await process_frame

	print("=== old hops look old")
	var o = _open(2.0, {"kind": "supplier", "form": "pellet", "star": 2})
	_ok("Back-Shelf hops are browner, the same in bag, stream and tub",
		o._view._hops.modulate.b < 0.7 and o._view._mouth.modulate == o._view._hops.modulate and o._view._stream.color == o._view._hops.modulate)
	o._on_close(); await process_frame
	print("=== hop weighing: %d fail(s)" % fails)
	quit(fails)
