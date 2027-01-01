# line_sim_test.gd — a line the player laid out (LineSim): does tuning it feel right?
# The bottleneck moves when you fix it, too-sharp railings jam, steep ramps and fast belts
# tip bottles over, a round table holds spares, and a run ends with nothing lost.
#   Godot --headless --path . -s res://scripts/tests/line_sim_test.gd
extends SceneTree

var fail := 0

func _check(ok: bool, msg: String) -> void:
	print("[LINE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _line(lens: Array, lv := {}, opts := {}) -> LineSim:
	var belts: Array = []
	for i in 3:
		var b := LineSim.new_belt([[0, 0], [lens[i], 0]], int(opts.get("across", [3, 1, 1])[i]))
		b["speed"] = float(opts.get("speed", 75.0))
		b["rail"] = float(opts.get("rail", 12.0))
		belts.append(b)
	belts[0]["drop"] = opts.get("drop", "ramp")
	if opts.has("table"):
		belts[1]["pts"] = [[0, 0], [lens[1] / 2.0, 0], [lens[1], 0]]
		belts[1]["table"] = 1
	var hd := {}
	for h: String in LineSim.HEADS:
		if lv.has(h):
			hd[h] = lv[h]
	for b: Dictionary in belts:
		b["eye"] = opts.get("eye", false)
	var s := LineSim.new({"belts": belts, "levels": lv, "heads": hd}, not opts.get("cans", false))
	s.rng.seed = 7
	return s

## Bottles a game minute, once it's been going a while.
func _rate(what: String, s: LineSim, secs := 150.0) -> float:
	_run(s, minf(40.0, secs))
	var from: int = s.live["cases"]
	_run(s, secs)
	var r := s.per_minute((int(s.live["cases"]) - from) / secs)
	print("  %-26s %.1f/min  slowest %s  falls %d  jams %d  | %s" % [what, r, s.slowest(), s.live["falls"], s.live["jams"], s.hint()])
	return r

## With someone taking samples to the lab, so the fill heads stay right.
func _run(s: LineSim, secs: float) -> void:
	while secs > 0.0:
		s.step(minf(secs, 10.0))
		s.live["drift"] = 0
		secs -= 10.0

func _init() -> void:
	# ── The bottleneck moves ──
	var room := {"across": [3, 3, 1]}
	var a := _line([240, 200, 100], {}, room)
	var start := _rate("start", a)
	_check(a.slowest() == "labeler", "the labeler holds a new line back")
	_check(a.share("filler", LineSim.STUCK) > 0.1, "...so the filler stands there with full bottles")
	var b := _line([240, 200, 100], {"labeler": 1}, room)
	var better := _rate("better labeler", b)
	_check(better > start * 1.03, "a better labeler makes the line faster")
	_check(b.slowest() != "labeler", "...and now something else is slowest (%s)" % b.slowest())
	var c := _line([240, 200, 100], {"labeler": 1, "packer": 1}, room)
	var both := _rate("+ better packing", c)
	_check(both > better, "fixing that one helps again")
	_check(c.slowest() == "filler", "...and the filler sets the pace")
	var top := _rate("everything", _line([240, 300, 100], {"labeler": 3, "packer": 2, "purge": 12, "fill": 12, "cap": 4, "unload": 2}, {"across": [3, 3, 1]}))
	_check(top > start * 1.6, "a fully fitted line is much faster than a new one")

	# ── Room after the filler ──
	var short := _rate("short belt after filler", _line([240, 60, 100], {"labeler": 1, "packer": 1}))
	var table := _rate("+ round table", _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"table": true}))
	_check(table > short, "a round table after the filler helps")
	var hold := _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"table": true})
	_check(hold.capacity(1) > _line([240, 200, 100]).capacity(1) + 20, "...because it holds more")
	_check(_line([240, 200, 100], {}, {"across": [3, 3, 1]}).capacity(1) > _line([240, 200, 100], {}, {"across": [3, 2, 1]}).capacity(1), "opening the railings wider holds more")

	# ── The filler's own parts ──
	var fast_ends := {"labeler": 3, "packer": 2, "unload": 2}
	var one := _line([240, 300, 100], fast_ends, room)
	var got_one := _rate("6 purge, 6 fill, 1 crowner", one, 80.0)
	_check(one.slowest() == "filler" and one.slowest_heads() == "fill", "one crowner keeps a full row waiting")
	var two := _line([240, 300, 100], fast_ends.merged({"cap": 3}), room)
	var got_two := _rate("... 3 crowners", two, 80.0)
	_check(got_two > got_one and two.slowest_heads() == "purge", "more crowners help, until purging can't keep up")
	var three := _rate("... 10 purge heads", _line([240, 300, 100], fast_ends.merged({"cap": 3, "purge": 10}), room), 80.0)
	_check(three > got_two, "then more purge heads do")
	var few := _rate("2 fill heads", _line([240, 300, 100], fast_ends.merged({"fill": 2}), room), 80.0)
	_check(few < got_one, "fewer fill heads than it came with is slower, and allowed")
	_check(_line([240, 200, 100], {"labeler": 2}, {"cans": true}).top_speed("labeler") < _line([240, 200, 100], {"labeler": 1}, {"cans": true}).top_speed("labeler") \
		and _line([240, 200, 100], {"labeler": 2}).top_speed("labeler") > _line([240, 200, 100], {"labeler": 1}).top_speed("labeler"), "cold glue is for glass")
	var seen := _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"speed": 150.0, "eye": true})
	_check(_rate("belts at 150 with queue sensors", seen, 80.0) > 18.0 and int(seen.live["falls"]) == 0, "a queue sensor makes fast belts safe")

	# ── Things that go wrong ──
	var sharp := _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"rail": 45.0})
	_check(_rate("railings at 45", sharp) < both and int(sharp.live["jams"]) > 5, "railings closing in too sharply jam")
	_check("railings" in sharp.hint(), "...and it says so")
	var steep := _line([100, 200, 100], {"labeler": 1, "packer": 1})
	_rate("steep ramp", steep)
	_check(int(steep.live["falls"]) > 5 and "steep" in steep.hint(), "a short ramp tips bottles over, and it says so")
	var lift := _line([100, 200, 100], {"labeler": 1, "packer": 1}, {"drop": "grip"})
	_rate("same, grip lowerator", lift)
	_check(int(lift.live["falls"]) == 0, "a grip lowerator gets them down without tipping")
	# ── Every way down has its own strengths ──
	var lv := {"labeler": 1, "packer": 1}
	var got := {}
	for cans: bool in [false, true]:
		for key: String in LineSim.DROPS:
			var w := _line([140, 200, 100], lv, {"drop": key, "cans": cans, "across": [3, 3, 1]})
			got[[key, cans]] = [_rate("%s, %s" % [key, "cans" if cans else "bottles"], w, 60.0), int(w.live["falls"]), w]
	_check(got[["slide", false]][1] > got[["slide", true]][1], "a slide is harder on glass than on cans")
	_check(got[["twist", false]][0] < got[["ramp", false]][0], "a twist rinser is a bad idea for bottles")
	_check(got[["twist", true]][1] < 8 and got[["twist", true]][2].head_takes("purge") < got[["grip", true]][2].head_takes("purge"), "...and good with cans, which come to the filler rinsed")
	_check(got[["vacuum", true]][1] == 0 and got[["vacuum", false]][1] > 0 and got[["ramp", true]][1] > 0, "suction holds cans on a steep ramp, not glass")
	for key: String in ["drum", "grip", "grip_rinse", "switchback", "spiral"]:
		_check(got[[key, false]][1] == 0 and got[[key, true]][1] == 0, "%s never tips them" % key)
	_check(got[["steps", false]][1] == 0, "step drops are steady on a slow belt")
	var hurry := _line([140, 200, 100], lv, {"drop": "steps", "speed": 110.0})
	_rate("steps, belts at 110", hurry)
	_check(int(hurry.live["falls"]) > 5, "...and not on a fast one")
	var quick := {"labeler": 3, "packer": 2, "purge": 12, "fill": 12, "cap": 4, "unload": 2}
	var rinsed := _rate("fast labeler, grip + rinser", _line([240, 300, 100], {"labeler": 3, "packer": 2, "cap": 3, "unload": 2}, {"drop": "grip_rinse", "across": [3, 3, 1]}))
	_check(rinsed > _rate("fast labeler, grip", _line([240, 300, 100], {"labeler": 3, "packer": 2, "cap": 3, "unload": 2}, {"drop": "grip", "across": [3, 3, 1]})), "rinsing on the way down makes purging quicker")
	var held := _line([240, 300, 100], quick, {"drop": "drum", "across": [3, 3, 1]})
	var wound := _line([240, 300, 100], quick, {"drop": "spiral", "across": [3, 3, 1]})
	_check(_rate("fast line, drum", held) < _rate("fast line, spiral", wound) and held.drop_is_slowest() and "drum" in held.hint(), "a drum holds back a fast line, and it says so")
	_check(wound.capacity(0) > held.capacity(0) + 20, "a spiral holds spares")
	held.set_drop("ramp")
	_check(held.on_drop().is_empty(), "swapping it leaves nothing behind")

	var fast := _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"speed": 150.0})
	_check(_rate("belts at 150", fast) < both and "fast" in fast.hint(), "belts too fast knock bottles over")
	_check(_rate("belts at 25", _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"speed": 25.0})) < both, "belts too slow starve the filler")
	_rate("cans, new line", _line([240, 100, 100], {}, {"cans": true}))

	# ── Nothing goes missing ──
	for shape: Dictionary in [{}, {"table": true}, {"across": [3, 3, 2]}, {"rail": 45.0, "speed": 120.0}, {"drop": "slide"}, {"drop": "spiral", "table": true}, {"drop": "drum"}, {"heads": {"purge": 5, "fill": 7, "cap": 4}}]:
		var z := _line([240, 200, 100], shape.get("heads", {}), shape)
		var n := {"empties": 100, "beer": 0, "cases": 0}
		z.take_empty = func() -> bool:
			if n["empties"] <= 0:
				return false
			n["empties"] -= 1
			return true
		z.take_beer = func() -> bool:
			n["beer"] += 1
			return true
		z.give_case = func() -> bool:
			n["cases"] += 1
			return true
		z.step(260.0)
		_check(z.is_finished() and not z.has_beer() and n["beer"] == 100 and n["cases"] == 100, "100 in, 100 out %s %s" % [shape, n])
	var dry := _line([240, 200, 100])
	var beer := {"left": 40, "cases": 0}
	dry.take_beer = func() -> bool:
		beer["left"] -= 1
		return beer["left"] >= 0
	dry.give_case = func() -> bool:
		beer["cases"] += 1
		return true
	dry.step(120.0)
	_check(dry.is_finished() and beer["cases"] == 40, "when the tank runs dry, every full bottle still gets packed")
	# saved half way through and loaded again
	var half := _line([240, 200, 100], {}, {"table": true})
	half.step(40.0)
	var again := LineSim.new(JSON.parse_string(JSON.stringify(half.own)), true)
	again.step(60.0)
	_check(int(again.live["cases"]) > int(half.live["cases"]), "a saved line carries on where it was")

	print("[LINE] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
