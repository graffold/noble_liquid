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
	belts[0]["lift"] = opts.get("lift", false)
	if opts.has("table"):
		belts[1]["pts"] = [[0, 0], [lens[1] / 2.0, 0], [lens[1], 0]]
		belts[1]["table"] = 1
	var s := LineSim.new({"belts": belts, "levels": lv}, not opts.get("cans", false))
	s.rng.seed = 7
	return s

## Bottles a game minute, once it's been going a while.
func _rate(what: String, s: LineSim) -> float:
	s.step(40.0)
	var from: int = s.live["cases"]
	s.step(150.0)
	var r := s.per_minute((int(s.live["cases"]) - from) / 150.0)
	print("  %-26s %.1f/min  slowest %s  falls %d  jams %d  | %s" % [what, r, s.slowest(), s.live["falls"], s.live["jams"], s.hint()])
	return r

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
	var top := _rate("everything", _line([240, 300, 100], {"labeler": 2, "packer": 2, "filler": 2, "unload": 2}, {"across": [3, 3, 1]}))
	_check(top > start * 1.6, "a fully fitted line is much faster than a new one")

	# ── Room after the filler ──
	var short := _rate("short belt after filler", _line([240, 60, 100], {"labeler": 1, "packer": 1}))
	var table := _rate("+ round table", _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"table": true}))
	_check(table > short, "a round table after the filler helps")
	var hold := _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"table": true})
	_check(hold.capacity(1) > _line([240, 200, 100]).capacity(1) + 20, "...because it holds more")
	_check(_line([240, 200, 100], {}, {"across": [3, 3, 1]}).capacity(1) > _line([240, 200, 100], {}, {"across": [3, 2, 1]}).capacity(1), "opening the railings wider holds more")

	# ── Things that go wrong ──
	var sharp := _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"rail": 45.0})
	_check(_rate("railings at 45", sharp) < both and int(sharp.live["jams"]) > 5, "railings closing in too sharply jam")
	_check("railings" in sharp.hint(), "...and it says so")
	var steep := _line([100, 200, 100], {"labeler": 1, "packer": 1})
	_rate("steep ramp", steep)
	_check(int(steep.live["falls"]) > 5 and "steep" in steep.hint(), "a short ramp tips bottles over, and it says so")
	var lift := _line([100, 200, 100], {"labeler": 1, "packer": 1}, {"lift": true})
	_rate("same, with a lift", lift)
	_check(int(lift.live["falls"]) == 0, "a lift gets them down without tipping")
	var fast := _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"speed": 150.0})
	_check(_rate("belts at 150", fast) < both and "fast" in fast.hint(), "belts too fast knock bottles over")
	_check(_rate("belts at 25", _line([240, 200, 100], {"labeler": 1, "packer": 1}, {"speed": 25.0})) < both, "belts too slow starve the filler")
	_rate("cans, new line", _line([240, 100, 100], {}, {"cans": true}))

	# ── Nothing goes missing ──
	for shape: Dictionary in [{}, {"table": true}, {"across": [3, 3, 2]}, {"rail": 45.0, "speed": 120.0}]:
		var z := _line([240, 200, 100], {}, shape)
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
