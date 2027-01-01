# head_drive_test.gd — the motors that move the filler's heads (HeadDrive): power for the cappers,
# rows that share one, and mending them.
#   Godot --headless --path . -s res://scripts/tests/head_drive_test.gd
extends SceneTree

var fail := 0

func _check(ok: bool, msg: String) -> void:
	print("[DRIVE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _line(drive: Dictionary, caps := 1) -> LineSim:
	var belts: Array = []
	for i in 3:
		belts.append(LineSim.new_belt([[0, 0], [[240, 200, 100][i], 0]], [3, 3, 1][i]))
		belts[i]["rail"] = 12.0
	var s := LineSim.new({"belts": belts, "levels": {"unload": 2, "labeler": 6, "packer": 2}, "heads": {"cap": caps}, "stacker": true,
		"align": HeadAlign.fresh(true).merged({"pitch": 61.0, "side": 0.0, "settle": 0.5, "foam": 0.35, "gate": 3, "drive": drive}, true)}, true)
	s.rng.seed = 5
	return s

## Runs it a while: cases a second, the share thrown out, how often a motor gave out.
func _go(what: String, s: LineSim, secs := 300.0) -> Array:
	s.step(secs)
	var out := [s.live["cases"] / secs, float(s.live.get("rejects", 0)) / maxf(float(s.live["cases"]) + float(s.live.get("rejects", 0)), 1.0), int(s.live.get("broken", 0))]
	print("  %-30s %.2f a second (says %.2f)  %2d%% out  gave out %d times  %2d%% air  $%d | %s" % [what, out[0], s.top_speed("filler"), roundi(out[1] * 100), out[2], roundi(s.air_share() * 100), HeadDrive.price(s.drive()), s.align_hint(true)])
	return out

func _init() -> void:
	var none := _go("always works", _line({}, 6))
	var fresh := _go("as it comes, 1 capper", _line(HeadDrive.fresh()))
	_check(fresh[1] < 0.01, "an air cylinder is enough for one capper")
	var weak := _go("6 cappers on an air cylinder", _line(HeadDrive.fresh(), 6))
	_check(weak[1] > 0.5 and weak[2] > fresh[2], "six need real power: most leak")
	var three := _go("...on a big motor", _line({"purge": 0, "fill": 1, "cap": 2, "kinds": [0, 0, 2]}, 6))
	_check(three[1] < 0.01 and three[0] > none[0] * 0.8, "with it, they close tight")
	var pair := _go("purge and fill share one", _line({"purge": 0, "fill": 0, "cap": 2, "kinds": [0, 0, 2]}, 6))
	_check(pair[1] < 0.01 and pair[2] < three[2], "sharing one means less to mend")
	var all := _go("one big motor for all", _line({"purge": 2, "fill": 2, "cap": 2, "kinds": [0, 0, 2]}, 6))
	_check(all[1] < 0.01 and all[0] < three[0] and all[2] <= pair[2], "one for everything: nearly nothing to mend, but they wait for each other")
	var lone := _line(HeadDrive.fresh(), 6)
	lone.own["crew"] = []
	lone.own["jobs"] = {"unload": [], "filler": [], "labeler": [], "packer": []}
	lone.step(200.0)
	_check(lone.broken() >= 0 and "mend" in lone.align_hint(), "nobody there: it stays broken")
	var again := LineSim.new(JSON.parse_string(JSON.stringify(lone.own)), true)
	again.step(5.0)
	_check(again.broken() >= 0 and HeadDrive.price({"purge": 2, "fill": 2, "cap": 2, "kinds": [1, 1, 2]}) == 2600, "saved and loaded; only motors in use cost money")
	print("[DRIVE] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
