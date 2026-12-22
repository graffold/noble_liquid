# award_spin_test.gd — the 3D prizes (Award3D): every one has a model, and the back says
# the metal and the beer. Also: it never rains on a FEST day.
#   godot --headless --path . -s res://scripts/tests/award_spin_test.gd
extends SceneTree

var ok := 0
var fail := 0

func _check(c: bool, what: String) -> void:
	if c:
		ok += 1
	else:
		fail += 1
		print("[SPIN] FAIL ", what)

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var jobs: Array = []
	for f in LiveryAwardStamps.FESTS:
		jobs.append([f, "Won", "GOLD"])
	for c in LiveryAwardStamps.CUPS:
		for m in ["Gold", "Silver", "Bronze"]:
			jobs.append([c, m, m.to_upper()])
	for j in jobs:
		for beer in ["IPA", "Czeck is in the Mail", "Grandpa's Extraordinarily Long-Winded Barrel Aged Imperial Stout", "Supercalifragilisticexpialidocious"]:
			var a := Award3D.make(j[0], j[1], beer, 12)
			_check(a != null, "%s has a model" % j[0])
			if a == null:
				continue
			var said := " ".join(a.lines.map(func(l): return l["text"]))
			_check(said.contains(j[2]) and said.contains(beer), "%s %s back: '%s'" % [j[0], j[1], said])
			_check(a.lines.all(func(l): return l["size"] > 0.03), "%s: '%s' is big enough to read" % [j[0], beer])
			a.free()
	_check(Award3D.make("Czech FEST", "", "IPA", 1) == null, "no medal, no model")
	_check(Award3D.wrap_name("Czeck is in the Mail", 2) == ["Czeck is", "in the Mail"], "names split evenly")

	var wm = root.get_node("WeatherManager")
	var tm = root.get_node("TimeManager")
	var rain := 0
	var fests := 0
	for s in 6:
		wm.world_seed = 1000 + s
		for d in range(1, tm.MONTHS_PER_YEAR * tm.DAYS_PER_MONTH * 2 + 1):
			var m: int = ((d - 1) / tm.DAYS_PER_MONTH) % tm.MONTHS_PER_YEAR + 1
			var wet: bool = wm._condition_for_day(d, wm._season_for_month(m)) == 0
			if CupsFestsDatabase.fest_on(m, (d - 1) % tm.DAYS_PER_MONTH + 1):
				fests += 1
				_check(not wet, "no rain on the FEST of month %d" % m)
			elif wet:
				rain += 1
	_check(fests == 6 * 2 * LiveryAwardStamps.FESTS.size(), "every FEST was looked at (%d)" % fests)
	_check(rain > 100, "it still rains on other days")
	print("[SPIN] ok=%d fails=%d %s" % [ok, fail, "ALL PASS" if fail == 0 else ""])
	quit(1 if fail else 0)
