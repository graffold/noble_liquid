# line_crew_test.gd — the people on a line the player laid out (LineSim): walking between jobs,
# U-turns, sharing jobs, getting ahead before the start, a helper, and what each labeler asks.
#   Godot --headless --path . -s res://scripts/tests/line_crew_test.gd
extends SceneTree

var fail := 0

func _check(ok: bool, msg: String) -> void:
	print("[CREW] %s %s" % ["ok  " if ok else "FAIL", msg])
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
	s.step(minf(40.0, secs))
	var from: int = s.live["cases"]
	s.step(secs)
	var r := s.per_minute((int(s.live["cases"]) - from) / secs)
	print("  %-26s %.1f/min  slowest %s  falls %d  jams %d  | %s" % [what, r, s.slowest(), s.live["falls"], s.live["jams"], s.hint()])
	return r

## The same machines in a straight line, or bent into a U with the two ends together. Two
## people: one does both ends, the other the filler and labeler.
func _shape(u: bool, lv: Dictionary) -> LineSim:
	var s := _line([240, 200, 110], lv, {"across": [3, 3, 1]})
	s.own["unload"] = [-250.0, 0.0, 0]
	s.own["labeler"] = [60.0, 190.0, 2] if u else [300.0, 0.0, 0]
	s.own["packer"] = [-150.0, 190.0, 2] if u else [450.0, 0.0, 0]
	s.own["crew"] = ["", ""]
	s.own["jobs"] = {"unload": [0], "filler": [1], "labeler": [1], "packer": [0]}
	return s

func _people() -> void:
	var lv := {"labeler": 1, "unload": 1}
	var line := _shape(false, lv)
	var bent := _shape(true, lv)
	var got := _rate("two people, straight", line, 80.0)
	var got_u := _rate("two people, U-turn", bent, 80.0)
	_check(got_u > got * 1.2, "a U-turn lets one person do both ends")
	_check(float(line.person(0)["went"]) > float(bent.person(0)["went"]), "...with less walking")
	_check(line.short_of_hands() != "" and "person 1" in line.hint(), "the line runs at the pace of its people, and says who: %s" % line.hint())
	var three := _shape(false, lv)
	three.add_person()
	three.own["jobs"]["packer"] = [2]
	_check(_rate("three people, straight", three, 80.0) > got * 1.2, "a third person does it too")
	var start := _shape(false, {})
	_check(start.work() > 2.0 and start.work() < 3.0, "a new line is %.1f people's work" % start.work())
	_check(_shape(false, {"unload": 2, "labeler": 6, "packer": 2}).work() < 0.7, "better machines need far fewer")
	var none := _shape(true, lv)
	none.own["jobs"]["packer"] = []
	_rate("nobody packing", none, 60.0)
	_check(int(none.live["cases"]) == 0 and "Nobody does the packing" in none.hint(), "with nobody packing it stops, and says so")
	none.give_job("packer", 1)
	none.give_job("packer", 0)
	none.step(20.0)
	_check(int(none.live["cases"]) > 0, "two people can share a job")
	# getting ahead before the start
	var ahead := _shape(true, {})
	ahead.belt(0)["pts"] = [[0, 0], [120, 0], [240, 0]]
	ahead.belt(0)["table"] = 1
	ahead.belt(0)["big"] = true
	ahead.relay()
	_check(ahead.capacity(0) > 100, "a big round table: room for %d before the filler" % ahead.capacity(0))
	ahead.live["prep"] = true
	ahead.step(20.0)
	_check(ahead.held("purge") == 0 and ahead._fullness(0) > 0.3, "the filler waits while the first belt fills up")
	ahead.step(60.0)
	_check(not ahead.live["prep"] and ahead.has_beer(), "...then it starts")
	var from: int = ahead.live["cases"]
	ahead.step(40.0)
	var quick := (int(ahead.live["cases"]) - from) / 40.0
	ahead.step(120.0)
	from = ahead.live["cases"]
	ahead.step(60.0)
	_check(quick > (int(ahead.live["cases"]) - from) / 60.0, "being ahead makes it quicker, until it runs out")
	# a hand for ten minutes
	var help := _shape(false, {})
	help.step(30.0)
	help.call_helper()
	_check(help.people() == 3 and 2 in help.who_does("packer"), "a helper does whatever's needed")
	help.step(LineSim.HELPER_S + 1.0)
	_check(help.people() == 2, "...and goes again")
	# fallen ones wait for someone
	var down := _line([240, 200, 100])
	down.own["crew"] = [""]
	down.own["jobs"] = {"packer": [0]}
	down.on_belt(0).append([100.0, 0.0, LineSim.FALL_S])
	down.step(10.0)
	_check(down._fallen(0), "a fallen bottle lies there with nobody near")
	down.give_job("unload", 0)
	down.step(20.0)
	_check(not down._fallen(0) and int(down.live["since"].get("unload", 0)) > 0, "...until someone picks it up")
	# the last ones come off while someone's out for more
	var out := _line([240, 200, 100])
	var left := [0]
	out.take_empty = func() -> bool:
		left[0] += 1
		return left[0] <= 2
	out.step(10.0)
	out.person(0)["away"] = "empties"
	out.step(150.0)
	_check(not out.has_beer() and int(out.live["cases"]) == 2 and not out.is_finished(), "empty, but it waits for whoever is fetching empties")
	out.back(0, "empties")
	_check(out.is_finished(), "...and with nobody out it's done")
	# labelers
	for n in LineSim.LEVELS["labeler"].size():
		var l := _line([240, 200, 100], {"labeler": n, "unload": 2, "packer": 2}, {"across": [3, 3, 1]})
		_check(_rate(LineSim.LEVELS["labeler"][n]["name"], l, 25.0) > 5.0, "%s works" % LineSim.LEVELS["labeler"][n]["name"])

func _init() -> void:
	_people()
	print("[CREW] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
