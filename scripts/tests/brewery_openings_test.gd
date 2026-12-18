# brewery_openings_test.gd — the 9 non-council breweries open one by one
# (user design 12-15): none at the first FEST, smallest first, each founded by a
# worker — often one of YOURS, who gives notice and leaves. Simulates ~2 years
# of nights.
# Run: godot --headless --path <project> --script scripts/tests/brewery_openings_test.gd
extends SceneTree

const BO := preload("res://scripts/brewtown/brewery_openings.gd")
const FH := preload("res://scripts/brewtown/fest_hosts.gd")

var _fails := 0
var tm

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _set_day(n: int) -> void:
	var r := n - 1
	tm.year = r / 364 + 1
	r = r % 364
	tm.month = r / 28 + 1
	tm.day = r % 28 + 1

## Keep one eligible brewer on staff (hired long enough ago to found a brewery).
## Keep a FULL crew of eligible brewers (a big staff = the likeliest to lose one).
func _keep_candidate(sr, bo, n: int) -> void:
	while sr.all_employees().size() < sr.max_staff():
		var e = sr.generate_candidate(-1, 1000 + n * 10 + sr.all_employees().size())
		e.role = Employee.Role.BREWER
		e.tier = Employee.Tier.SPECIALIST
		if not sr.hire(e):
			return
		e.hired_on_day = n - 100              # (hire() stamps today)

func _run() -> void:
	tm = root.get_node("TimeManager")
	var bo = root.get_node("BreweryOpenings")
	var sr = root.get_node("StaffRoster")
	_set_day(1)
	bo.reset()
	bo.seed_val = 12345
	bo.order = bo._initial_order()
	bo.apply()

	print("— a new game —")
	_check(bo.open_count() == 0 and bo.order.size() == 9, "all 9 new breweries closed")
	_check(NpcBreweryCatalog.open_breweries().size() == 10, "10 council breweries open")
	_check(FH.field_for("Big FEST").size() == 10, "the first FEST has 10 NPC entries (+ you)")
	_check(bo.order[0] == "small_batch_big_talk" and bo.order[8] == "mostly_water", "smallest opens first, Mostly Water last (%s)" % ", ".join(bo.order))
	var ff: int = BO.first_fest_day()
	for n in range(1, ff + 1):
		_set_day(n)
		bo.process_day()
	_check(bo.next_day < 0 and bo.open_count() == 0, "nothing scheduled until the first FEST (day %d) is over" % ff)

	print("— two years of nights —")
	var open_days: Array = []
	var ex_player := 0
	var ex_player_big := 0
	var notice_seen := 0
	var founders: Dictionary = {}
	var gone_ok := true
	var rookie_ok := true
	for n in range(ff + 1, 800):
		_set_day(n)
		_keep_candidate(sr, bo, n)
		var before: int = bo.open_count()
		var pending: Dictionary = bo.notice.duplicate()
		var res: Dictionary = bo.process_day()
		for note in res["notes"]:
			if str(note).contains("gave notice"):
				notice_seen += 1
				_check(bo.next_day - n == BO.NOTICE_DAYS, "notice given %d days ahead: %s" % [bo.next_day - n, note])
		if bo.open_count() > before:
			open_days.append(n)
			var id: String = str(pending.get("id", ""))
			var info: Dictionary = bo.opened_info.get(id, {})
			var e := NpcBreweryCatalog.by_id(id)
			founders[id] = str(info.get("founder", ""))
			if bool(info.get("ex_player", false)):
				ex_player += 1
				if int(e["bh"]) > BO.PLAYER_FOUNDER_MAX_BBL:
					ex_player_big += 1
				if sr.get_employee(str(info["eid"])) != null:
					gone_ok = false
				if not str(e["brewer_role"]).begins_with("Founder"):
					gone_ok = false
			if str(e["brewer"]) != str(info.get("founder", "")):
				gone_ok = false
			var want_r: float = BO.ROOKIE_START * (0.5 if bool(info.get("ex_player", false)) else 1.0)
			if absf(float(e["rookie"]) - want_r) > 0.05:
				rookie_ok = false
			print("    day %d  %s" % [n, res["notes"][-1]])
	_check(bo.open_count() == 9 and bo.order.is_empty(), "all 9 open by day 800 (%d)" % bo.open_count())
	_check(not open_days.is_empty() and open_days[0] > ff + BO.FIRST_GAP[0] - 1 and open_days[0] <= ff + BO.FIRST_GAP[1] + 1, "first opening %d days after the first FEST" % (open_days[0] - ff if not open_days.is_empty() else -1))
	var gaps_ok := true
	for i in range(1, open_days.size()):
		var g: int = open_days[i] - open_days[i - 1]
		if g < BO.GAP[0] or g > BO.GAP[1]:
			gaps_ok = false
	_check(gaps_ok, "openings %d–%d days apart" % [BO.GAP[0], BO.GAP[1]])
	_check(ex_player >= 1, "%d of 7 small houses founded by YOUR workers (full 5-person crew ≈ 45%% each)" % ex_player)
	_check(ex_player_big == 0, "the 100+ BBL houses are never your worker's (investor-backed)")
	_check(notice_seen == ex_player, "each of your founders gave notice first (%d)" % notice_seen)
	_check(gone_ok, "your founders left the roster; catalog shows them as the brewer")
	_check(rookie_ok, "new breweries start rookie (−8, −4 if they trained with you)")
	var alum_ok := false
	for a in sr.alumni:
		if str(a.get("reason", "")) == "founded":
			alum_ok = true
	_check(alum_ok or ex_player == 0, "alumni remember why they left ('founded')")
	_check(FH.field_for("Big FEST").size() == 19, "every FEST now has all 19 breweries")

	print("— rookie fades —")
	var first_id: String = "small_batch_big_talk"
	var r0 := float(NpcBreweryCatalog.by_id(first_id)["rookie"])
	_check(r0 == 0.0, "a brewery open over a year has no rookie penalty (%.1f)" % r0)

	print("— the founder type —")
	sr.alumni.append({"id": "x1", "employee_name": "Quinn Alder", "reason": "growth", "founds_brewery": true})
	_check(bo.alumni_founders().size() == 1, "a former worker with the founder profile is first in line")
	var a = sr.generate_candidate(-1, 77)
	a.role = Employee.Role.BREWER
	a.tier = Employee.Tier.JOURNEYMAN
	a.hired_on_day = 0
	a.ambition = 80.0
	a.ego = 70.0
	if sr.all_employees().size() >= sr.max_staff():
		sr.fire(str(sr.all_employees()[0].id))      # make room
	sr.hire(a)
	a.hired_on_day = 0                      # on staff for years
	var c: Array = bo.player_candidates()
	_check(not c.is_empty() and c[0] == a, "on staff, the ambitious + headstrong one leaves first")

	print("— save / load —")
	var data: Dictionary = bo.get_save_data()
	bo.reset()
	_check(NpcBreweryCatalog.open_breweries().size() == 10 and str(NpcBreweryCatalog.by_id(first_id)["brewer"]) == str(NpcBreweryCatalog.by_id(first_id)["brewer_orig"]), "reset closes them and restores the catalog brewer")
	bo.load_save_data(data)
	_check(bo.open_count() == 9 and str(NpcBreweryCatalog.by_id(first_id)["brewer"]) == founders[first_id], "load restores openings + founders (%s)" % founders[first_id])


	print("— poached workers —")
	bo.reset()
	bo.seed_val = 999
	bo.order = bo._initial_order()
	bo.apply()
	while sr.all_employees().size() > 0:
		sr.fire(str(sr.all_employees()[0].id))
	sr.alumni.clear()
	# A plain brewer and an ambitious one…
	for k in 2:
		var w = sr.generate_candidate(-1, 500 + k)
		w.role = Employee.Role.BREWER
		w.tier = Employee.Tier.VETERAN
		w.ambition = 95.0 if k == 1 else 20.0
		w.ego = 90.0 if k == 1 else 20.0
		sr.hire(w)
		w.hired_on_day = 0
	# …and one you POACHED at a fest (via the real FestDay action).
	var fd = root.get_node("FestDay")
	_set_day(BO.first_fest_day())
	fd._clear_today()
	fd.active = true
	fd.fest = "Big FEST"
	fd.host = "Neon Bee Brewing"
	fd.year = 1
	fd.day_key = fd._today_key()
	fd.tour_done = true
	var pr: Dictionary = fd.poach()
	_check(pr["ok"] and bo.poached.size() == 1, "poaching at a fest marks the worker (%s)" % pr["text"].split("\n")[0])
	var pe = sr.get_employee(str(bo.poached.keys()[0]))
	_check(pe != null and pe.role == Employee.Role.BREWER and pe.tier >= Employee.Tier.JOURNEYMAN, "a poached hire is a working brewer")
	pe.hired_on_day = 0
	_set_day(120)                        # everyone has 56+ days on staff now
	var pc: Array = bo.player_candidates()
	_check(not pc.is_empty() and pc[0] == pe, "the poached one leaves before even the ambitious one")
	# Founder chance across many openings: poached vs not.
	var hits_p := 0
	var hits_n := 0
	var trials := 0
	for id in ["small_batch_big_talk", "barn_again", "tap_and_copy", "velvet_rope", "quiet_hours", "dock_dunkel", "shift_change"]:
		for d in range(100, 140):
			_set_day(d)
			trials += 1
			if bool(bo._pick_founder(id)["ex_player"]):
				hits_p += 1
	var saved: Dictionary = bo.poached.duplicate()
	bo.poached.clear()
	for id in ["small_batch_big_talk", "barn_again", "tap_and_copy", "velvet_rope", "quiet_hours", "dock_dunkel", "shift_change"]:
		for d in range(100, 140):
			_set_day(d)
			if bool(bo._pick_founder(id)["ex_player"]):
				hits_n += 1
	bo.poached = saved
	var rp := float(hits_p) / trials
	var rn := float(hits_n) / trials
	_check(rp > rn + 0.15 and absf(rp - bo.founder_chance(true)) < 0.12 and absf(rn - bo.founder_chance(false)) < 0.12, "with a poached worker your people found %.0f%% (vs %.0f%% without)" % [rp * 100.0, rn * 100.0])
	_set_day(120)
	var pick: Dictionary = {}
	for d in range(100, 200):
		_set_day(d)
		pick = bo._pick_founder("barn_again")
		if bool(pick["ex_player"]):
			break
	_check(str(pick.get("note", "")).contains("poached from Neon Bee"), "the notice says who you poached them from: %s" % pick.get("note", ""))
	sr.depart(str(pe.id), "growth")
	var al: Array = bo.alumni_founders()
	_check(not al.is_empty() and str(al[0]["id"]) == str(pe.id), "even after they quit, the poached one is first to found")
	var sd: Dictionary = bo.get_save_data()
	bo.poached.clear()
	bo.load_save_data(sd)
	_check(bo.poached.size() == 1, "poached list saves")

	print("— staff size sets the odds —")
	bo.poached.clear()
	while sr.all_employees().size() > 0:
		sr.fire(str(sr.all_employees()[0].id))
	sr.alumni.clear()
	_check(bo.founder_chance() == 0.0, "no staff → none of yours can leave")
	var rates: Array = []
	for size in [1, sr.max_staff()]:
		while sr.all_employees().size() < size:
			var w2 = sr.generate_candidate(-1, 900 + sr.all_employees().size())
			w2.role = Employee.Role.BREWER
			w2.tier = Employee.Tier.SPECIALIST
			sr.hire(w2)
			w2.hired_on_day = 0
		var hits := 0
		var n_t := 0
		for id in ["small_batch_big_talk", "barn_again", "tap_and_copy", "velvet_rope", "quiet_hours", "dock_dunkel", "shift_change"]:
			for d in range(200, 260):
				_set_day(d)
				n_t += 1
				if bool(bo._pick_founder(id)["ex_player"]):
					hits += 1
		rates.append(float(hits) / n_t)
		print("    %d worker%s: chance %.0f%%, observed %.0f%%" % [size, "" if size == 1 else "s", bo.founder_chance() * 100.0, rates[-1] * 100.0])
	_check(rates[0] < 0.22 and rates[1] > rates[0] + 0.2, "a small crew rarely loses anyone (%.0f%%), a full one often (%.0f%%)" % [rates[0] * 100.0, rates[1] * 100.0])
	_check(absf(bo.founder_chance() - (BO.FOUNDER_CHANCE_BASE + BO.FOUNDER_CHANCE_PER_WORKER * sr.max_staff())) < 0.001, "chance = 5% + 8% per worker")
	print("\nBREWERY OPENINGS TEST: %s (%d failure%s)" % ["PASS" if _fails == 0 else "FAIL", _fails, "" if _fails == 1 else "s"])
	quit(1 if _fails > 0 else 0)
