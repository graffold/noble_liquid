# ring_filler_test.gd — the ring filler (RingFiller): the time each step gets on the way round,
# the foam between ring and cappers, and what stopping costs.
#   Godot --headless --path . -s res://scripts/tests/ring_filler_test.gd
extends SceneTree

var fail := 0

func _check(ok: bool, msg: String) -> void:
	print("[RING] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _line(ring: Dictionary, levels := {"unload": 2, "labeler": 5, "packer": 2}) -> LineSim:
	var belts: Array = []
	for i in 3:
		belts.append(LineSim.new_belt([[0, 0], [[240, 200, 100][i], 0]], [3, 3, 3][i]))
		belts[i]["rail"] = 12.0
	var s := LineSim.new({"belts": belts, "levels": levels, "heads": {}, "stacker": true, "ring": RingFiller.fresh().merged(ring, true)}, true)
	s.rng.seed = 5
	return s

## Runs it a while: cases a second, the share thrown out, the share of air in them.
func _go(what: String, s: LineSim, secs := 90.0) -> Array:
	s.step(secs)
	var out := [s.live["cases"] / secs, float(s.live.get("rejects", 0)) / maxf(float(s.live["cases"]) + float(s.live.get("rejects", 0)), 1.0), s.air_share()]
	print("  %-26s %.2f a second (can do %.2f)  %2d%% out  %2d%% air  $%d | slowest %s | %s" % [what, out[0], s.top_speed("filler"), roundi(out[1] * 100), roundi(out[2] * 100), RingFiller.price(s.own["ring"]), s.slowest(), s.align_hint(true)])
	return out

func _init() -> void:
	var start := _go("as it comes", _line({"speed": 12.0, "reach": 80.0}))
	_check(start[0] > 0.5, "it runs")
	var full := _go("20 turns a minute", _line({}))
	_check(full[1] < 0.02, "everyone gets full")
	var fast := _go("30 turns", _line({"speed": 30.0}))
	_check(fast[1] > 0.5, "too fast: they come off before they're full")
	var big := _go("24 valves, 10 turns", _line({"valves": 24, "speed": 10.0}))
	_check(big[1] < 0.02, "a bigger ring can turn slower for as many")
	_check(_go("mostly purge", _line({"purge": 0.7}))[1] > 0.5 and _go("hardly any purge", _line({"purge": 0.2}))[2] > 0.3, "one step's time comes off the other's")
	_check(_go("one capper", _line({"caps": 1}))[1] > 0.3, "too few cappers can't press them all on")
	var near := _go("cappers right there", _line({"reach": 125.0}))
	var far := _go("cappers far round", _line({"reach": 280.0}))
	_check(far[2] > 0.3 and near[2] < far[2], "too far to the cappers: the foam has dropped")
	_check(_go("...with a foam jet", _line({"reach": 280.0, "jet": true}))[2] < 0.05, "unless a jet makes it foam again")
	var jam := _go("a slow labeler after it", _line({}, {"unload": 2, "labeler": 0, "packer": 2}))
	_check(jam[2] > 0.1, "stopping for a full belt costs foam")
	var n := {"left": 60, "beer": 0, "cases": 0}
	var s := _line({"purge": 0.52})
	s.take_empty = func() -> bool:
		n["left"] -= 1
		return n["left"] >= 0
	s.take_beer = func() -> bool:
		n["beer"] += 1
		return true
	s.give_case = func() -> bool:
		n["cases"] += 1
		return true
	s.step(150.0)
	_check(s.is_finished() and n["beer"] == 60 and n["cases"] + int(s.live.get("rejects", 0)) == 60, "60 filled: %d packed, %d thrown out" % [n["cases"], s.live.get("rejects", 0)])
	var again := LineSim.new(JSON.parse_string(JSON.stringify(big_own())), true)
	again.step(20.0)
	_check(again.has_beer(), "saved and loaded, still going round")
	print("[RING] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)

func big_own() -> Dictionary:
	var s := _line({"valves": 24, "speed": 12.0})
	s.step(20.0)
	return s.own
