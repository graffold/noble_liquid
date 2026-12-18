# brewery_openings.gd — autoload BreweryOpenings (user design 12-15).
# The 9 non-council breweries don't exist when the game starts: none is at the
# first FEST. After it, they open ONE BY ONE, smallest first, so the world
# grows: Small Batch (5 BBL) → the 15 BBL houses → the 50s → Somebody Else's
# (100) → Mostly Water (250).
#
# Each is FOUNDED BY A WORKER:
#   • sometimes one of YOURS — the bigger your staff, the likelier (founder_chance):
#     a small crew rarely loses anyone, a big one often does. An eligible brewer/manager
#     gives notice NOTICE_DAYS before the opening, then leaves to run it;
#   • otherwise a brewer from one of the council breweries.
# The big production houses (100+ BBL) are investor-backed, so they're
# always founded by a council brewery's veteran, never your worker.
#
# A new brewery is still finding its feet: its fest scores start ROOKIE_START
# down and recover over ROOKIE_DAYS ("rookie" on the catalog entry).
extends Node

signal opened(brewery: String)

const NOTICE_DAYS := 14
const FIRST_GAP := [21, 35]          # days after the first FEST to the first opening
const GAP := [42, 70]                # days between openings
# Chance one of YOUR workers founds it, by staff size (user 12-15: "small amount
# of workers less likely to leave, lots of workers more likely"):
#   1 → 13%   2 → 21%   3 → 29%   5 → 45%   8 → 69%   9+ → 75% cap
const FOUNDER_CHANCE_BASE := 0.05
const FOUNDER_CHANCE_PER_WORKER := 0.08
const FOUNDER_CHANCE_CAP := 0.75
const POACHED_BONUS := 0.25           # + this if you have a worker you poached (FestDay)
const POACHED_CAP := 0.90
const PLAYER_FOUNDER_MAX_BBL := 50   # bigger houses are investor-backed
const MIN_DAYS_EMPLOYED := 56        # two months on your staff first
const ROOKIE_START := 8.0
const ROOKIE_DAYS := 364.0
const COUNCIL_FROM_ROLES := ["head brewer", "cellar lead", "assistant brewer", "packaging lead"]

# ── Persisted ────────────────────────────────────────────────────────────────
var order: Array = []          # ids still closed, in opening order
var opened_info: Dictionary = {}   # id → {day, founder, from, ex_player, eid}
var next_day := -1             # game day (total_day_count) of the next opening
var notice: Dictionary = {}    # the founder lined up for order[0] (given notice)
var seed_val := 0
var poached: Dictionary = {}   # eid → {name, from}: workers you stole at a FEST

func _ready() -> void:
	reset()

## A new game: every non-council brewery closed, a fresh schedule.
func reset() -> void:
	seed_val = randi()
	poached = {}
	opened_info = {}
	next_day = -1
	notice = {}
	order = _initial_order()
	apply()

## Open everything now (tests, old saves that predate openings).
func open_all() -> void:
	for id in order:
		opened_info[id] = {"day": 0, "founder": "", "from": "", "ex_player": false, "eid": ""}
	order = []
	notice = {}
	next_day = -1
	apply()

func _initial_order() -> Array:
	var ids: Array = []
	for b in NpcBreweryCatalog.all():
		if not bool(b.get("council", false)):
			ids.append(b)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	# smallest first; houses of the same size open in a shuffled order
	var keyed: Array = []
	for b in ids:
		keyed.append([int(b["bh"]), rng.randf(), str(b["id"])])
	keyed.sort_custom(func(a, c): return a[0] < c[0] or (a[0] == c[0] and a[1] < c[1]))
	return keyed.map(func(k): return k[2])

# ── Catalog sync ─────────────────────────────────────────────────────────────

## Write open / founder / rookie onto the catalog entries.
func apply() -> void:
	var today := _today()
	var fh = get_node_or_null("/root/FestHosts")
	for b in NpcBreweryCatalog.all():
		if bool(b.get("council", false)):
			continue
		var id := str(b["id"])
		if not b.has("brewer_orig"):
			b["brewer_orig"] = str(b.get("brewer", ""))
			b["brewer_role_orig"] = str(b.get("brewer_role", ""))
		# A brewery already hosting a fest (older saves) must exist.
		if not opened_info.has(id) and fh and fh.get("host") is Dictionary \
				and str(b["name"]) in (fh.host as Dictionary).values():
			opened_info[id] = {"day": 0, "founder": "", "from": "", "ex_player": false, "eid": ""}
			order.erase(id)
		var info: Dictionary = opened_info.get(id, {})
		b["opened"] = not info.is_empty()
		var founder := str(info.get("founder", ""))
		if founder != "":
			b["brewer"] = founder
			b["brewer_role"] = "Founder · ex-%s" % str(info.get("from", ""))
		else:
			b["brewer"] = b["brewer_orig"]
			b["brewer_role"] = b["brewer_role_orig"]
		var age := float(today - int(info.get("day", 0))) if not info.is_empty() and int(info.get("day", 0)) > 0 else ROOKIE_DAYS
		var r := ROOKIE_START * clampf(1.0 - age / ROOKIE_DAYS, 0.0, 1.0)
		if bool(info.get("ex_player", false)):
			r *= 0.5                # they learned the trade on your floor
		b["rookie"] = snappedf(r, 0.1)

func is_open(id: String) -> bool:
	return opened_info.has(id)

func open_count() -> int:
	return opened_info.size()

# ── Daily ────────────────────────────────────────────────────────────────────

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

## Game day of the first FEST of year 1 (nothing opens before it's been held).
static func first_fest_day() -> int:
	var best := 99999
	for f in CupsFestsDatabase.all_fests():
		best = mini(best, (int(f.month) - 1) * 28 + int(f.day))
	return best

func _rng(tag: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d|%d|%s" % [seed_val, _today(), tag])
	return rng

## Called every night (EndDayHUD). Returns { notes: [...] }.
func process_day() -> Dictionary:
	var notes: Array = []
	var today := _today()
	if order.is_empty():
		apply()
		return {"notes": notes}
	if next_day < 0:
		if today <= first_fest_day():
			return {"notes": notes}
		next_day = today + _rng("first").randi_range(FIRST_GAP[0], FIRST_GAP[1])
	if notice.is_empty() and today >= next_day - NOTICE_DAYS:
		notice = _pick_founder(str(order[0]))
		notes.append(str(notice["note"]))
	if today >= next_day:
		notes.append(_open_next())
	apply()
	return {"notes": notes}

## Your brewers/managers who could leave to found a brewery, keenest first.
func player_candidates() -> Array:
	var sr = get_node_or_null("/root/StaffRoster")
	if sr == null:
		return []
	var today := _today()
	var out: Array = []
	for e in sr.all_employees():
		if not int(e.role) in [Employee.Role.BREWER, Employee.Role.MANAGER]:
			continue
		if int(e.tier) < Employee.Tier.JOURNEYMAN:
			continue
		if today - int(e.hired_on_day) < MIN_DAYS_EMPLOYED:
			continue
		out.append(e)
	# Anyone you POACHED first, then the founder profile (ambitious + headstrong — StaffRoster's
	# "founds_brewery" rule), then keenest + most senior.
	out.sort_custom(func(a, b):
		var qa := poached.has(str(a.id))
		var qb := poached.has(str(b.id))
		if qa != qb:
			return qa
		var pa := _founder_type(a)
		var pb := _founder_type(b)
		if pa != pb:
			return pa
		return float(a.ambition) + float(a.tier) * 10.0 > float(b.ambition) + float(b.tier) * 10.0)
	return out

static func _founder_type(e) -> bool:
	return float(e.ambition) >= 60.0 and float(e.ego) >= 55.0

## Former staff who left with the founder profile (StaffRoster alumni
## "founds_brewery") and haven't founded anything yet.
func alumni_founders() -> Array:
	var sr = get_node_or_null("/root/StaffRoster")
	if sr == null:
		return []
	var used: Array = []
	for id in opened_info:
		used.append(str(opened_info[id].get("founder", "")))
	var out: Array = sr.alumni.filter(func(a): return (bool(a.get("founds_brewery", false)) or poached.has(str(a.get("id", "")))) \
		and str(a.get("reason", "")) != "founded" and not str(a.get("employee_name", "")) in used)
	out.sort_custom(func(a, c): return poached.has(str(a.get("id", ""))) and not poached.has(str(c.get("id", ""))))
	return out

func _pick_founder(id: String) -> Dictionary:
	var b := NpcBreweryCatalog.by_id(id)
	var rng := _rng("founder|" + id)
	var bname := str(b["name"])
	var bor := str(b.get("borough", ""))
	# A worker you POACHED (on staff or since left) makes it far likelier.
	var alum := alumni_founders()
	var cands := player_candidates()
	var has_poached := alum.any(func(a): return poached.has(str(a.get("id", "")))) \
		or cands.any(func(e): return poached.has(str(e.id)))
	var chance := founder_chance(has_poached)
	if int(b["bh"]) <= PLAYER_FOUNDER_MAX_BBL and rng.randf() < chance:
		# Someone who already left you to "do their own thing" — no notice needed.
		# (A poached worker still on staff outranks a non-poached alumnus.)
		var cand_poached: bool = not cands.is_empty() and poached.has(str(cands[0].id))
		var alum_poached: bool = not alum.is_empty() and poached.has(str(alum[0].get("id", "")))
		if not alum.is_empty() and (alum_poached or not cand_poached):
			var a: Dictionary = alum[0]
			return {"id": id, "founder": str(a["employee_name"]), "from": _your_brewery(), "ex_player": true, "eid": "",
				"poached": poached.has(str(a.get("id", ""))),
				"note": "🗞 %s — who used to brew for you%s — is opening %s in %s." % [
					a["employee_name"], _poached_tag(str(a.get("id", ""))), bname, bor]}
		if not cands.is_empty():
			var e = cands[0]
			return {"id": id, "founder": str(e.employee_name), "from": _your_brewery(), "ex_player": true, "eid": str(e.id),
				"poached": poached.has(str(e.id)),
				"note": "📦 %s%s gave notice — in %d days they're leaving to open %s in %s." % [
					e.employee_name, _poached_tag(str(e.id)), NOTICE_DAYS, bname, bor]}
	# A brewer from one of the council breweries.
	var council: Array = NpcBreweryCatalog.all().filter(func(x): return bool(x.get("council", false)))
	var src: Dictionary = council[rng.randi_range(0, council.size() - 1)]
	var role: String = COUNCIL_FROM_ROLES[rng.randi_range(0, COUNCIL_FROM_ROLES.size() - 1)]
	var nm := _made_up_name(rng)
	var backed := " with investor money" if int(b["bh"]) > PLAYER_FOUNDER_MAX_BBL else ""
	return {"id": id, "founder": nm, "from": str(src["name"]), "ex_player": false, "eid": "",
		"note": "🗞 Word around town: %s, %s at %s, is opening %s in %s%s." % [
			nm, role, src["name"], bname, bor, backed]}

func _made_up_name(rng: RandomNumberGenerator) -> String:
	var sr = get_node_or_null("/root/StaffRoster")
	if sr and sr.has_method("generate_candidate"):
		var e = sr.generate_candidate(-1, rng.randi() & 0x7fffffff)
		if e and str(e.employee_name) != "":
			return str(e.employee_name)
	var first := ["Rae", "Theo", "Marisol", "Dev", "Ingrid", "Kofi", "Lena", "Cal", "Priya", "Jonah"]
	var last := ["Okafor", "Lindqvist", "Reyes", "Hart", "Nakamura", "Doyle", "Bauer", "Mensah", "Quill", "Ferro"]
	return "%s %s" % [first[rng.randi_range(0, 9)], last[rng.randi_range(0, 9)]]

func _your_brewery() -> String:
	var gm = get_node_or_null("/root/GameManager")
	var n = gm.get("brewery_name") if gm else null
	return str(n) if n != null and str(n) != "" else "your brewery"

func _open_next() -> String:
	var id := str(order[0])
	var b := NpcBreweryCatalog.by_id(id)
	if notice.is_empty() or str(notice.get("id", "")) != id:
		notice = _pick_founder(id)
	var info := {"day": _today(), "founder": str(notice["founder"]), "from": str(notice["from"]),
		"ex_player": bool(notice["ex_player"]), "eid": str(notice["eid"])}
	if info["ex_player"]:
		var sr = get_node_or_null("/root/StaffRoster")
		if sr and sr.get_employee(info["eid"]) != null:
			sr.depart(info["eid"], "founded")
	opened_info[id] = info
	order.pop_front()
	notice = {}
	next_day = _today() + _rng("gap").randi_range(GAP[0], GAP[1]) if not order.is_empty() else -1
	apply()
	opened.emit(str(b["name"]))
	var who := "%s (%s)" % [info["founder"], "your former brewer" if info["ex_player"] else "ex-" + info["from"]]
	return "🎉 %s is open in %s — %d BBL, founded by %s. They enter every FEST from now on." % [
		b["name"], b.get("borough", ""), int(b["bh"]), who]

## One line for the brewers list: who's opening next, and when.
func coming_soon() -> String:
	if order.is_empty() or next_day < 0:
		return ""
	var b := NpcBreweryCatalog.by_id(str(order[0]))
	var days := next_day - _today()
	if notice.is_empty():
		return "Coming soon: someone's fitting out a %d BBL brewhouse in %s." % [int(b["bh"]), b.get("borough", "")]
	return "Opening in %d day%s: %s — %s." % [days, "" if days == 1 else "s", b["name"], notice["founder"]]

# ── Save ─────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"order": order.duplicate(), "opened": opened_info.duplicate(true), "next_day": next_day,
		"notice": notice.duplicate(true), "seed": seed_val, "poached": poached.duplicate(true)}

func load_save_data(data: Dictionary) -> void:
	order = data.get("order", [])
	opened_info = data.get("opened", {})
	next_day = int(data.get("next_day", -1))
	notice = data.get("notice", {})
	seed_val = int(data.get("seed", 0))
	poached = data.get("poached", {})
	apply()

# ── Poached workers (FestDay "Poach staff") ──────────────────────────────────

## You stole this worker from another brewery — they're the type to leave.
func note_poached(eid: String, name: String, from: String) -> void:
	poached[eid] = {"name": name, "from": from}

func _poached_tag(eid: String) -> String:
	return " (who you poached from %s)" % poached[eid]["from"] if poached.has(eid) else ""

## Chance the next (≤50 BBL) brewery is founded by one of YOUR people: scales
## with how many workers you have; a poached worker on the books adds more.
func founder_chance(with_poached := false) -> float:
	var sr = get_node_or_null("/root/StaffRoster")
	var n: int = sr.all_employees().size() if sr else 0
	if n <= 0 and not with_poached:
		return 0.0
	var c := minf(FOUNDER_CHANCE_CAP, FOUNDER_CHANCE_BASE + FOUNDER_CHANCE_PER_WORKER * n)
	if with_poached:
		c = minf(POACHED_CAP, c + POACHED_BONUS)
	return c
