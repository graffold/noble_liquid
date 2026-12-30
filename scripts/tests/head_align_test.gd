# head_align_test.gd — lining bottles and cans up under the filler's heads (HeadAlign): what the
# gates, head spacing, railings, settling time, sensors and guides each do, and what missing costs.
#   Godot --headless --path . -s res://scripts/tests/head_align_test.gd
extends SceneTree

var fail := 0

func _check(ok: bool, msg: String) -> void:
	print("[ALIGN] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _line(a: Dictionary, bottle := true, heads := {}) -> LineSim:
	var belts: Array = []
	for i in 3:
		belts.append(LineSim.new_belt([[0, 0], [[240, 200, 100][i], 0]], [3, 3, 1][i]))
		belts[i]["rail"] = 12.0
	var s := LineSim.new({"belts": belts, "levels": {"unload": 2, "labeler": 6, "packer": 2}, "heads": heads, "stacker": true}, bottle)
	if not a.is_empty():
		s.own["align"] = HeadAlign.fresh(bottle).merged({"drive": {}}, true).merged(a, true)
	s.rng.seed = 5
	return s

## Runs it for a while; the share thrown out, the share with air in them, and cases a second.
func _go(what: String, s: LineSim, secs := 90.0) -> Array:
	s.step(secs)
	var all: float = maxf(float(s.live["cases"]) + float(s.live.get("rejects", 0)), 1.0)
	var out := [float(s.live.get("rejects", 0)) / all, float(s.live.get("airy", 0)) / all, s.live["cases"] / secs, float(s.live.get("cap_air", 0.0))]
	print("  %-26s %2d%% thrown out  %2d%% with air  %2d%% off the foam  %.2f a second  | %s" % [what, roundi(out[0] * 100), roundi(out[1] * 100), roundi(out[3] * 100), out[2], s.align_hint(true)])
	return out

func _init() -> void:
	var right := {"pitch": 61.0, "side": 0.0, "settle": 0.5, "gate": 3}
	var none := _go("ready-made", _line({}))
	_check(none[0] == 0.0 and none[1] == 0.0, "a line without any of this never misses")
	var good := _go("all set right", _line(right))
	_check(good[0] < 0.01 and good[1] < 0.01, "set right, nothing's lost")
	_check(good[2] < none[2], "...but standing still takes time")
	var start := _go("as it comes", _line({}.merged({"gate": 1})))
	_check(start[0] + start[1] > 0.01 and start[0] < 0.25 and start[2] > none[2] * 0.6, "as it comes, it runs and loses some")
	var pitch := _line(right.merged({"pitch": 63.0}, true))
	var got := _go("heads 2 mm too far apart", pitch)
	_check(got[0] > 0.3 and got[0] < 0.7 and "add" in pitch.align_hint(), "heads spaced wrong: the far ones miss")
	var off: Array = pitch.row("fill")["off"]
	_check(absf(off[5]) > absf(off[1]) + 5.0, "...by more and more along the row: %.1f, %.1f mm" % [off[1], off[5]])
	_check(_go("...with only 2 heads", _line(right.merged({"pitch": 63.0}, true), true, {"purge": 2, "fill": 2}))[0] < 0.05, "a small filler hardly notices")
	_check(_go("...with guides", _line(right.merged({"pitch": 62.0, "guides": true}, true)))[0] < 0.01, "guides on the heads forgive a small mistake")
	var side := _line(right.merged({"side": 4.0}, true))
	_check(_go("railings 4 mm off", side)[0] > 0.9 and "railings" in side.align_hint(), "railings off the middle: every cap misses")
	var hasty := _go("no time to settle", _line(right.merged({"settle": 0.0}, true)))
	_check(hasty[0] > 0.1, "no time to settle: they wobble")
	var eyes := _go("...with sensors", _line(right.merged({"settle": 0.0, "eyes": 2}, true)))
	_check(eyes[0] < 0.01 and eyes[2] > good[2], "sensors wait just long enough, so it's quicker too")
	var last := _go("...with one on the last", _line(right.merged({"settle": 0.0, "eyes": 1}, true)))
	_check(last[0] < hasty[0] * 0.8 and last[0] > eyes[0], "a sensor on the last one only: better than none, but the others can still wobble")
	var held := _go("...and a star wheel", _line(right.merged({"settle": 0.25, "eyes": 1, "gate": HeadAlign.STAR}, true)))
	_check(held[0] < 0.01, "held steady, the last one is enough")
	var loose := _go("no gate", _line(right.merged({"gate": 0}, true)))
	var loose_eyes := _go("...with sensors", _line(right.merged({"gate": 0, "eyes": 2}, true)))
	_check(loose[0] + loose[1] > 0.12 and loose_eyes[0] + loose_eyes[1] < 0.02, "a miscount spoils whole rows; sensors stop it first")
	var loose_last := _go("...with one on the last", _line(right.merged({"gate": 0, "eyes": 1}, true)))
	_check(loose_last[0] + loose_last[1] < (loose[0] + loose[1]) * 0.5, "the last one shows a miscount too")
	var alone := _line(right.merged({"gate": 0, "eyes": 2}, true))
	alone.own["jobs"]["filler"] = []
	alone.step(60.0)
	_check(float(alone.live["slip"]) > 0.0 and "Whoever" in alone.align_hint() or alone.who_can("filler").is_empty(), "and nobody there: it stands still")
	var blind := _line(right.merged({"pitch": 66.0, "eyes": 2}, true))
	blind.step(30.0)
	_check(int(blind.live["cases"]) == 0 and "won't start" in blind.align_hint(), "a sensor that never sees one: %s" % blind.align_hint())
	blind = _line(right.merged({"pitch": 66.0, "eyes": 1}, true))
	blind.step(30.0)
	_check(int(blind.live["cases"]) == 0 and "won't start" in blind.align_hint(), "heads spaced wrong show most at the last one")
	var can := _line({"pitch": 67.5, "side": 0.0, "settle": 0.6, "gate": 3}, false)
	_check(_go("cans, 1.5 mm out", can)[0] < 0.01, "a can's wide mouth forgives more")
	# foam: the cap has to come down on it
	var foamy := right.merged({"foam": 0.4})
	var six := {"cap": 6}
	var on := _go("a crowner for each head", _line(foamy, true, six))
	_check(on[3] < 0.02, "six crowners close six bottles on foam")
	var two := _go("one for every two", _line(foamy, true, {"cap": 3}))
	var one := _go("one for all six", _line(foamy))
	_check(on[3] < two[3] and two[3] < one[3], "the fewer crowners, the more the last ones' foam drops")
	var jet := _go("...with a foam jet", _line(foamy.merged({"jet": true}, true)))
	_check(jet[3] == 0.0, "the jet makes it foam again")
	# nothing can wait for ever
	_check(HeadAlign.leaked(5.0) == 0.0 and HeadAlign.leaked(9.0) > 0.2 and HeadAlign.leaked(30.0) == 1.0, "a purged one keeps its CO2 for a while, then lets air in")
	_check(HeadAlign.air_in({"jet": true}, 4.0) == 0.0 and HeadAlign.air_in({"jet": true}, 9.0) > 0.2, "a full one left open takes up air, jet or no jet")
	var greedy := _line(foamy, true, {"purge": 12, "fill": 2, "cap": 2})
	_go("12 purge heads, 2 fill heads", greedy, 120.0)
	_check(float(greedy.live["wait_air"]) > 0.08 and "wait too long for beer" in greedy.align_hint(true), "purging far more than you can fill: %s" % greedy.align_hint(true))
	var even := _line(foamy, true, six)
	_go("as many of each", even, 60.0)
	_check(float(even.live.get("wait_air", 0.0)) < 0.03, "as many of each: nobody waits")
	var held_up := _line(foamy.merged({"jet": true}, true), true, six)
	held_up.step(40.0)
	var before: float = held_up.air_share()
	var shut := [true]                                   # the pallet's full, and nobody brings another
	held_up.give_case = func() -> bool: return not shut[0]
	held_up.step(110.0)
	shut[0] = false
	for i in 200:
		held_up.step(0.1)
		if int(held_up.live["cases"]) > 0 and float(held_up.live["foam_t"]) > 20.0:
			break
	held_up.step(3.0)
	_check(before < 0.01 and float(held_up.live["cap_air"]) > 0.05 and float(held_up.live["wait_air"]) > 0.05, "a hold-up at the pallet costs beer at the filler, jet or not: %d%% air" % roundi(held_up.air_share() * 100.0))
	var early := _go("closed right away", _line(foamy.merged({"foam": 0.0}, true), true, six))
	var late := _go("closed late", _line(foamy.merged({"foam": 1.4}, true), true, six))
	_check(early[3] > 0.3 and late[3] > 0.3, "too early or too late, and air gets in")
	var star := _go("star wheel", _line(foamy.merged({"gate": HeadAlign.STAR, "settle": 0.25}, true), true, six))
	_check(star[0] + star[1] < 0.01 and star[2] > on[2], "a star wheel counts, and they need less time to stand still")
	# everything's accounted for
	var n := {"left": 60, "beer": 0, "cases": 0}
	var s := _line({"pitch": 62.5})
	s.take_empty = func() -> bool:
		n["left"] -= 1
		return n["left"] >= 0
	s.take_beer = func() -> bool:
		n["beer"] += 1
		return true
	s.give_case = func() -> bool:
		n["cases"] += 1
		return true
	s.step(120.0)
	_check(s.is_finished() and n["beer"] == 60 and n["cases"] + int(s.live["rejects"]) == 60 and n["cases"] < 60, "60 filled: %d packed, %d thrown out" % [n["cases"], s.live["rejects"]])
	var again := LineSim.new(JSON.parse_string(JSON.stringify(pitch.own)), true)
	again.step(10.0)
	_check(HeadAlign.price(again.align()) == 1600, "saved and loaded")
	print("[ALIGN] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
