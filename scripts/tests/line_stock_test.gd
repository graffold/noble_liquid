# line_stock_test.gd — what a player's own line uses up (LineStock): crowns, lids and labels run out,
# and the people top them up, go for more, and (the good ones) see it coming.
#   Godot --headless --path . -s res://scripts/tests/line_stock_test.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[STOCK] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _line(lv := {}, bottle := true) -> LineSim:
	var belts := [LineSim.new_belt([[-260, 0], [-37, 0]], 3), LineSim.new_belt([[37, 0], [237, 0]], 3), LineSim.new_belt([[287, 0], [360, 0]])]
	for i in 2:
		belts[i]["rail"] = 12.0
	var s := LineSim.new({"belts": belts, "levels": lv, "unload": [-260, 0, 0], "labeler": [262, 0, 0], "packer": [385, 0, 0]}, bottle)
	s.rng.seed = 3
	return s

## Cases packed in the next `secs`.
func _made(s: LineSim, secs: float) -> int:
	var was: int = s.live["cases"]
	s.step(secs)
	return int(s.live["cases"]) - was

## Steps on until `done`, `most` seconds at the longest. How long it took, or -1.
func _until(s: LineSim, done: Callable, most: float) -> float:
	var t := 0.0
	while t < most:
		if done.call():
			return t
		s.step(0.1)
		t += 0.1
	return -1.0

func _caps() -> void:
	var s := _line({"labeler": 1})
	var st := LineStock.state(s)
	s.step(30.0)
	var used: int = LineStock.HOPPER[true] - int(st["caps"])
	_check(used > 0 and used % 12 == 0, "a crown for every bottle: %d gone" % used)
	# nobody at the filler: the crowns run out and it stops
	s.own["jobs"]["filler"] = []
	st["caps"] = 60
	s.step(40.0)
	_check(int(st["caps"]) < 12 and _made(s, 20.0) == 0 and "out of crowns" in LineStock.hint(s), "with nobody looking after it, it stops: %s" % LineStock.hint(s))
	s.own["jobs"]["filler"] = [1]
	s.step(20.0)
	_check(int(st["caps"]) > 0 and int(st["box"]) < LineStock.BOX[true], "someone pours more in: %d left in the box" % st["box"])
	# topped up before it's empty
	st["caps"] = int(LineStock.HOPPER[true] * 0.08)
	var low := INF
	for i in 100:
		s.step(0.2)
		low = minf(low, float(st["caps"]))
	_check(low > 0.0 and float(st["caps"]) > LineStock.HOPPER[true] * 0.5, "the hopper can be topped up while it still has some")
	# the box is empty: someone goes for another
	st["box"] = 0
	st["caps"] = int(LineStock.HOPPER[true] * 0.08)
	_check(_until(s, func() -> bool: return str(s.person(1)["away"]) == "caps", 20.0) >= 0.0, "the one who fills goes for more crowns")
	_check(_until(s, func() -> bool: return int(st["box"]) > 0 or float(LineStock.left(s, "filler")) > 0.5, 20.0) > 0.0, "...and is back with a box")
	var cans := _line({"labeler": 1}, false)
	_check(LineStock.state(cans)["box"] == 6864 and LineStock.cap_name(cans) == "lids", "cans take lids")

func _labels() -> void:
	# a roll has to run out, and the labeler stands still while the next goes on
	var out := {}
	for with: bool in [false, true]:
		var s := _line({"labeler": 1})
		s.own["roller"] = with
		s.step(60.0)
		var st := LineStock.state(s)
		if with:
			_check(bool(st["spare"]), "the next roll is put on the spare roller while it runs")
		s.live["roll"] = 24
		var rolls: int = int(st["rolls"])
		var at := _until(s, func() -> bool: return float(s.live["roll_t"]) > 0.0, 30.0)
		_check(at >= 0.0 and int(s.live["roll"]) == 1500, "the roll ran right out first")
		out[with] = _until(s, func() -> bool: return float(s.live["roll_t"]) <= 0.0, 30.0)
		_check(int(st["rolls"]) == (rolls if with else rolls - 1), "one roll fewer")
	_check(out[true] < out[false] * 0.4, "swapped in %.1f s instead of %.1f" % [out[true], out[false]])
	# the last roll's gone
	var s := _line({"labeler": 1})
	var st := LineStock.state(s)
	s.step(30.0)
	st["rolls"] = 0
	s.live["roll"] = 24
	_check(_until(s, func() -> bool: return str(s.person(2)["away"]) == "labels", 30.0) >= 0.0, "the one who labels goes for more")
	_until(s, func() -> bool: return LineStock.roll_ended(s), 10.0)
	_check("labels ran out" in LineStock.hint(s), "and the line says why it waits: %s" % LineStock.hint(s))
	s.step(LineStock.FETCH_S + 8.0)
	_check(int(st["rolls"]) > 0 and int(s.live["roll"]) > 24, "...and it runs again")
	# missed labels
	s.own["jobs"]["labeler"] = []
	s.person(2)["at"] = "packer"
	for i in 300:
		s.step(0.5)
		if int(st["aside"]) > 0:
			break
	_check(int(st["aside"]) > 0, "with nobody watching, some come out without a label")
	s.own["jobs"]["labeler"] = [2]
	_check(_until(s, func() -> bool: return int(st["aside"]) == 0, 30.0) >= 0.0, "...until someone puts one on")

func _workers() -> void:
	# good workers see it coming
	var when := {}
	for good: bool in [false, true]:
		var s := _line({"labeler": 1, "unload": 1})
		s.hands = [1.35, 1.35, 1.35, 1.35] if good else [1.0, 1.0, 1.0, 1.0]
		s.step(40.0)
		LineStock.state(s)["rolls"] = 0
		s.live["roll"] = 1500
		_until(s, func() -> bool: return str(s.person(2)["away"]) == "labels", 90.0)
		when[good] = LineStock.left(s, "labeler")
	_check(when[true] > 0.4 and when[false] < 0.15, "your best staff go with %d%% left, a hired hand with %d%%" % [roundi(when[true] * 100), roundi(when[false] * 100)])
	var s := _line()
	s.hands = [1.35, 1.0, 1.0, 1.0]
	s.step(5.0)
	s.person(0).merge({"at": "unload", "walk": 0.0, "away": ""}, true)
	var calm := s._speed_of("unload")
	s.empties_left = func() -> float: return 0.1
	_check(s._speed_of("unload") > calm * 1.2, "and work quicker when the pallet runs low: %.2f, then %.2f" % [calm, s._speed_of("unload")])
	s.hands[0] = 1.0
	_check(is_equal_approx(s._speed_of("unload"), 1.0), "a hired hand doesn't")
	# the forklift driver
	s.add_person()
	s.toggle_lead(3)
	s.toggle_driver(3)
	_check(s.driver() == 3 and s.lead() == -1 and s.jobs_of(3) == ["empties", "cases"], "a forklift driver only moves pallets")
	s.toggle_driver(3)
	_check(s.driver() == -1 and s.jobs_of(3) == ["packer"], "...and goes back to what they did: %s" % [s.jobs_of(3)])
	# saved and loaded
	var again := LineSim.new(JSON.parse_string(JSON.stringify(s.own)), true)
	_check(LineStock.words(again, "filler") == LineStock.words(s, "filler"), "remembered when saved: %s %s" % [LineStock.words(s, "filler"), LineStock.words(s, "labeler")])
	again.step(5.0)

func _run() -> void:
	await process_frame
	_caps()
	_labels()
	_workers()
	print("[STOCK] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
