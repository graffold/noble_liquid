# fest_hosting_income_test.gd — hosting a FEST pays 5× a good taproom Saturday.
# Run: godot --headless --path <project> --script scripts/tests/fest_hosting_income_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _run() -> void:
	var tm = root.get_node("TimeManager")
	var em = root.get_node("EconomyManager")
	var ft = root.get_node("FlagshipTracker")
	var fest = CupsFestsDatabase.all_fests()[3]
	tm.year = 2
	tm.month = fest.month
	tm.day = 6
	em.saturday_sales = {}
	var plain: float = ft.hosting_income()
	_check(plain >= 5.0 * 70.0 * 8.5 - 50.0, "no Saturday on record: a busy one is assumed (%s)" % ft.dollars(plain))
	em.note_taproom_income(1200.0)
	em.note_taproom_income(800.0)
	tm.day = 8
	em.note_taproom_income(9000.0)
	_check(em.good_saturday() == 2000.0, "only Saturday money counts (%.0f)" % em.good_saturday())
	_check(ft.hosting_income() == 10000.0, "$2,000 Saturday → %s for hosting" % ft.dollars(ft.hosting_income()))
	tm.day = 13
	em.note_taproom_income(300.0)
	tm.day = 15
	_check(em.good_saturday() == 2000.0, "one slow Saturday doesn't spoil it")
	tm.day = fest.day
	_check(int(tm.day_of_week()) == 5, "FESTs are on a Saturday")
	em.note_taproom_income(5000.0)
	_check(ft.hosting_income() == 10000.0, "FEST day's own sales don't change the promise")
	ft.host_year[fest.event_name] = 2
	var notes: Array = []
	_check(ft._check_fests_today(notes) == 10000.0, "paid on the night: %s" % str(notes[0]))
	ft.host_year.erase(fest.event_name)
	_check(ft._check_fests_today([]) == 0.0, "someone else hosts: nothing for you")
	for i in 20:
		tm.month = 1 + i / 4
		tm.day = 6 + 7 * (i % 4)
		tm.year = 3
		em.note_taproom_income(100.0)
	_check(em.saturday_sales.size() <= em.SATURDAYS_KEPT + 1, "old Saturdays are forgotten (%d kept)" % em.saturday_sales.size())
	print("DONE fails=%d" % _fails)
	quit(1 if _fails else 0)
