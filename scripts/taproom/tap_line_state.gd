# tap_line_state.gd — Autoload "TapLineState".
#
# Beer lines between each keg cooler and its faucet get dirty. This tracks every
# tap's line (keyed by the tap handle's node name, e.g. "TapHandle3") and the
# cleaning keg jobs that clean them.
#
# RULES (design page "Forest & Moonshine Plan" → Tap line cleaning):
#   • Clean every line at least every 14 days. From day 15 every pint from that
#     line loses OVERDUE_PENALTY serve-score points, and the health inspector
#     (future) writes it up — see lines_failing_inspection().
#   • Switch to a beer of a DIFFERENT family without cleaning and the old beer
#     carries over into the first part of the new keg:
#       plain → −5 for the first 1/10 keg · flavored → −10 for 1/4 · sour → −15 for 3/4
#     Same family (IPA → Pale Ale) = no carryover.
#   • Line problems lower the pint's QUALITY score (satisfaction, rating, rep).
#     They NEVER lower the price of the pint.
#   • Cleaning only while the taproom is CLOSED. The cleaning keg is a 5-gallon
#     can with 4 coupler ports: hook it to 1 line, or to 4 lines at once.
#     Each hookup uses one fill of line cleaner chemical (CipSupplies.line_oz,
#     bought on the computer's Supplies tab with the other cleaning chemicals),
#     the lines soak SOAK_MINUTES, then you rinse with water and they're clean.
#   • STAFF: bartenders who can clean lines (Employee.can_clean_lines — they cost
#     more) and are on front-of-house this week clean lines overnight by the
#     PLAYER'S RULES (staff_rules: which nights, lines per bartender, due window,
#     and always / priority-over-X / never after a sour, a flavored beer, or a
#     different style family). One cleaning keg fill per hookup of up to 4 lines;
#     they also finish a soak the player left waiting for its rinse.
#   • Open the taproom before rinsing and those lines still taste of cleaner:
#     the next CLEANER_TASTE_PINTS pints lose CLEANER_TASTE_PENALTY each.
#
# Penalties are on the 0–100 serve-score scale (the design's 0–10 numbers × 10).
class_name TapLines
extends Node

signal changed

const CLEAN_INTERVAL_DAYS: int = 14
const OVERDUE_PENALTY: float = 5.0
## kind → [penalty per pint, fraction of the NEW keg affected]
const CARRYOVER: Dictionary = {
	"plain":    [5.0, 0.10],
	"flavored": [10.0, 0.25],
	"sour":     [15.0, 0.75],
}
## Styles whose flavour clings to a line like a fruited/spiced beer. Add pumpkin /
## spiced styles here when they exist. Names containing these words count too.
const FLAVORED_STYLES: Array = ["Pastry Stout", "Milkshake IPA"]
const FLAVORED_WORDS: Array = ["pumpkin", "pastry", "milkshake", "spiced", "chai", "coffee"]

const SOAK_MINUTES: float = 60.0
const PORTS_PER_KEG: int = 4
const CLEANER_TASTE_PENALTY: float = 50.0
const CLEANER_TASTE_PINTS: int = 3
const RINSE_XP: float = 10.0

## Cleaning kegs owned. The game starts with one.
var cleaning_kegs: int = 1

## tap name → { clean_day, beer, style, carry_kind, carry_pen, carry_oz, cleaner_pints }
var _lines: Dictionary = {}
## Active cleaning jobs: { taps: Array[String], done_gm: float }
## (one job = one cleaning keg; soaking until done_gm, then waiting for a rinse)
var _jobs: Array = []

## What the line-cleaning bartenders did last night: [{ "who": name, "taps": [..] }]
var last_night: Array = []

var _was_soaking: bool = false
var _poll: float = 0.0

func _ready() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("taproom_mode_changed"):
		gm.taproom_mode_changed.connect(_on_taproom_mode_changed)

func _process(delta: float) -> void:
	if _jobs.is_empty():
		return
	_poll += delta
	if _poll < 1.0:
		return
	_poll = 0.0
	# Tell the taps to redraw once a soak finishes (meter turns "rinse").
	var soaking := false
	for j in _jobs:
		if now_gm() < float(j.get("done_gm", 0.0)):
			soaking = true
	if soaking != _was_soaking:
		_was_soaking = soaking
		changed.emit()

# ── Clock ─────────────────────────────────────────────────────────────────────

func today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm else 0

func now_gm() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	return float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)

func taproom_open() -> bool:
	var gm = get_node_or_null("/root/GameManager")
	return gm != null and gm.has_method("is_taproom_mode") and gm.is_taproom_mode()

# ── Line state ────────────────────────────────────────────────────────────────

func _line(tap: String) -> Dictionary:
	if not _lines.has(tap):
		# A line we've never seen starts clean today (new games, new taps).
		_lines[tap] = {"clean_day": today(), "beer": "", "style": "",
				"carry_kind": "", "carry_pen": 0.0, "carry_oz": 0.0, "cleaner_pints": 0}
	return _lines[tap]

func days_since_clean(tap: String) -> int:
	return maxi(today() - int(_line(tap).get("clean_day", today())), 0)

func is_overdue(tap: String) -> bool:
	return days_since_clean(tap) > CLEAN_INTERVAL_DAYS

## 0 = just cleaned … 1 = due (day 14) … >1 overdue. The meter fills to 1.
func dirt(tap: String) -> float:
	return float(days_since_clean(tap)) / float(CLEAN_INTERVAL_DAYS)

## "", "plain", "flavored" or "sour" — old beer still tainting this line.
func carry_kind(tap: String) -> String:
	var l := _line(tap)
	return str(l.get("carry_kind", "")) if float(l.get("carry_oz", 0.0)) > 0.0 else ""

func cleaner_pints_left(tap: String) -> int:
	return int(_line(tap).get("cleaner_pints", 0))

static func kind_of_style(style: String) -> String:
	if StyleSimilarity.family_of(style) == "sour":
		return "sour"
	if style in FLAVORED_STYLES:
		return "flavored"
	var low := style.to_lower()
	for w in FLAVORED_WORDS:
		if low.find(w) >= 0:
			return "flavored"
	return "plain"

## Called for every pint poured from `tap`. Updates the line and returns
## { "penalty": float (serve-score points to take off), "notes": Array[String] }.
func on_pour(tap: String, beer_name: String, style: String, oz: float, keg_capacity_oz: float) -> Dictionary:
	var l := _line(tap)
	if str(l.get("beer", "")) != beer_name:
		# A different beer is now running through this line.
		var prev_style := str(l.get("style", ""))
		if str(l.get("beer", "")) != "" \
				and StyleSimilarity.family_of(prev_style) != StyleSimilarity.family_of(style):
			var kind := kind_of_style(prev_style)
			l["carry_kind"] = kind
			l["carry_pen"] = float(CARRYOVER[kind][0])
			l["carry_oz"] = float(CARRYOVER[kind][1]) * maxf(keg_capacity_oz, oz)
		else:
			l["carry_kind"] = ""
			l["carry_pen"] = 0.0
			l["carry_oz"] = 0.0
		l["beer"] = beer_name
		l["style"] = style
	var pen := 0.0
	var notes: Array = []
	if int(l.get("cleaner_pints", 0)) > 0:
		pen += CLEANER_TASTE_PENALTY
		l["cleaner_pints"] = int(l["cleaner_pints"]) - 1
		notes.append("cleaner")
	if float(l.get("carry_oz", 0.0)) > 0.0:
		pen += float(l.get("carry_pen", 0.0))
		l["carry_oz"] = maxf(float(l["carry_oz"]) - oz, 0.0)
		notes.append("carry")
	if is_overdue(tap):
		pen += OVERDUE_PENALTY
		notes.append("dirty")
	changed.emit()
	return {"penalty": pen, "notes": notes}

## Lines the health inspector would write up (over 14 days since cleaning).
func lines_failing_inspection(taps: Array) -> Array:
	var out: Array = []
	for t in taps:
		if is_overdue(str(t)):
			out.append(str(t))
	return out

# ── Cleaning ──────────────────────────────────────────────────────────────────

func free_cleaning_kegs() -> int:
	return maxi(cleaning_kegs - _jobs.size(), 0)

func _job_index(tap: String) -> int:
	for i in _jobs.size():
		if tap in (_jobs[i].get("taps", []) as Array):
			return i
	return -1

## "" (not cleaning), "soaking" or "rinse" (soak done, waiting for water rinse).
func stage(tap: String) -> String:
	var i := _job_index(tap)
	if i < 0:
		return ""
	return "soaking" if now_gm() < float(_jobs[i].get("done_gm", 0.0)) else "rinse"

func soak_minutes_left(tap: String) -> int:
	var i := _job_index(tap)
	if i < 0:
		return 0
	return maxi(int(ceil(float(_jobs[i].get("done_gm", 0.0)) - now_gm())), 0)

## True while a line is hooked to a cleaning keg (no pouring from it).
func is_offline(tap: String) -> bool:
	return _job_index(tap) >= 0

## Why these lines can't be cleaned right now ("" = they can).
func can_clean(taps: Array) -> String:
	if taps.is_empty():
		return "No lines picked."
	if taps.size() > PORTS_PER_KEG:
		return "A cleaning keg has only %d ports." % PORTS_PER_KEG
	if taproom_open():
		return "Clean the lines while the taproom is closed."
	if free_cleaning_kegs() <= 0:
		return "Your cleaning keg is already hooked up. Rinse those lines first."
	for t in taps:
		if is_offline(str(t)):
			return "Tap line is already being cleaned."
	if not has_cleaner():
		return "Out of line cleaner. Order more on the computer (Supplies tab)."
	return ""

func _supplies():
	return get_node_or_null("/root/CipSupplies")

## Is there enough line cleaner chemical for one cleaning keg fill?
func has_cleaner() -> bool:
	var cs = _supplies()
	return cs == null or cs.has_line_cleaner(1)

## Cleaning keg fills of line cleaner on hand (-1 = no supplies system).
func cleaner_fills() -> int:
	var cs = _supplies()
	return int(cs.line_cleaner_fills()) if cs else -1

func _use_cleaner() -> void:
	var cs = _supplies()
	if cs:
		cs.consume_line_cleaner(1)

## Hook the cleaning keg up to these lines and pull cleaner through.
## Returns "" on success, or the reason it couldn't.
func start_cleaning(taps: Array) -> String:
	var why := can_clean(taps)
	if why != "":
		return why
	_use_cleaner()
	var names: Array = []
	for t in taps:
		names.append(str(t))
		_line(str(t))
	_jobs.append({"taps": names, "done_gm": now_gm() + SOAK_MINUTES})
	_was_soaking = true
	changed.emit()
	print("[TapLines] Cleaning %s — soaking %d min." % [", ".join(PackedStringArray(names)), int(SOAK_MINUTES)])
	return ""

## Rinse the lines on the same cleaning keg as `tap`. Returns "" on success.
func rinse(tap: String) -> String:
	var i := _job_index(tap)
	if i < 0:
		return "This line isn't being cleaned."
	if now_gm() < float(_jobs[i].get("done_gm", 0.0)):
		return "Still soaking — %d min left." % soak_minutes_left(tap)
	var taps: Array = _jobs[i].get("taps", [])
	for t in taps:
		_mark_clean(str(t), 0)
	_jobs.remove_at(i)
	var xp = get_node_or_null("/root/XPSystem")
	if xp and xp.has_method("add_xp"):
		xp.add_xp(RINSE_XP, "tap_line_clean")
	changed.emit()
	print("[TapLines] Rinsed %s — clean." % ", ".join(PackedStringArray(taps)))
	return ""

func _mark_clean(tap: String, cleaner_pints: int) -> void:
	var l := _line(tap)
	l["clean_day"] = today()
	l["beer"] = ""
	l["style"] = ""
	l["carry_kind"] = ""
	l["carry_pen"] = 0.0
	l["carry_oz"] = 0.0
	l["cleaner_pints"] = cleaner_pints

## Opening the taproom mid-clean: the keg comes off, the lines count as cleaned
## but were never rinsed, so the first few pints taste of cleaner.
func _on_taproom_mode_changed(is_open: bool) -> void:
	if not is_open or _jobs.is_empty():
		return
	for j in _jobs:
		for t in (j.get("taps", []) as Array):
			_mark_clean(str(t), CLEANER_TASTE_PINTS)
	print("[TapLines] Taproom opened before rinsing — %d job(s) cut short." % _jobs.size())
	_jobs.clear()
	changed.emit()

# ── Staff: line-cleaning bartenders, overnight ───────────────────────────────

## Called once per new day by EndDayHud._advance_offscene_day_systems() (the
## day_changed signal never fires on the sleep path).
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	run_staff_cleaning()

## Bartenders on front-of-house this week who can clean lines (lead first).
func line_cleaning_staff() -> Array:
	var out: Array = []
	var sr = get_node_or_null("/root/StaffRoster")
	var wp = get_node_or_null("/root/WeeklyPlan")
	if sr == null:
		return out
	for e in sr.all_employees():
		if e == null or not bool(e.get("can_clean_lines")):
			continue
		if wp != null and str(wp.get_worker_focus(e.id)) != "front":
			continue
		out.append(e)
	out.sort_custom(func(a, b): return sr.is_lead(a.id) and not sr.is_lead(b.id))
	return out

# ── Staff cleaning RULES (set by the player in the Tap Lines menu) ───────────
#   days        : 7 bools, Mon..Sun — clean on the night AFTER that day's shift
#   lines_each  : how many lines each bartender cleans a night (the queue cap)
#   due_within  : clean a line once it's this many days (or fewer) from due
#   sour / flavored / family : what to do when that old beer is still in a line
#       mode "always"   → cleaned that night, even past the lines_each cap
#       mode "priority" → jumps ahead of any tap `over` or more days from due
#       mode "never"    → that flavour alone never gets a line cleaned
#     (family = a plain beer of a different style family)
const RULE_MODES: Array = ["always", "priority", "never"]
const DEFAULT_RULES: Dictionary = {
	"days": [true, true, true, true, true, true, true],
	"lines_each": 2,
	"due_within": 2,
	"sour":     {"mode": "always", "over": 3},
	"flavored": {"mode": "priority", "over": 3},
	"family":   {"mode": "priority", "over": 3},
}
## carry kind (TapLineState.carry_kind) → rule key
const CARRY_RULE: Dictionary = {"sour": "sour", "flavored": "flavored", "plain": "family"}

var staff_rules: Dictionary = DEFAULT_RULES.duplicate(true)

func rule(key: String):
	return staff_rules.get(key, DEFAULT_RULES.get(key))

func set_rule(key: String, value) -> void:
	staff_rules[key] = value.duplicate(true) if (value is Dictionary or value is Array) else value
	changed.emit()

func set_carry_rule(kind_key: String, mode: String, over_days: int = -1) -> void:
	var r: Dictionary = (rule(kind_key) as Dictionary).duplicate()
	if mode in RULE_MODES:
		r["mode"] = mode
	if over_days >= 0:
		r["over"] = over_days
	set_rule(kind_key, r)

func set_clean_day(weekday: int, on: bool) -> void:
	var d: Array = (rule("days") as Array).duplicate()
	if weekday >= 0 and weekday < d.size():
		d[weekday] = on
	set_rule("days", d)

## Do the bartenders clean tonight? (tonight = after the shift that just ended:
## the run happens on the morning of the new day, so it's YESTERDAY's weekday)
func cleans_tonight() -> bool:
	var wd: int = posmod(today() - 2, 7)   # TimeManager.day_of_week() of yesterday
	var d: Array = rule("days")
	return wd < d.size() and bool(d[wd])

## Days until a line is due (negative = overdue by that many days).
func days_to_due(tap: String) -> int:
	return CLEAN_INTERVAL_DAYS - days_since_clean(tap)

## Tonight's staff work under the rules: { "must": [...], "queue": [...] }.
## `must` ignores the per-bartender cap (always-rules + lines that taste of
## cleaner); `queue` is sorted most urgent first and gets cut at the cap.
func plan_staff_cleaning(taps: Array) -> Dictionary:
	var must: Array = []
	var scored: Array = []   # [sort key, tap] — lower key = sooner
	var due_within: int = int(rule("due_within"))
	for t in taps:
		var tap := str(t)
		if is_offline(tap):
			continue
		if cleaner_pints_left(tap) > 0:
			must.append(tap)
			continue
		var key := INF
		var dtd := days_to_due(tap)
		if dtd <= due_within:
			key = float(dtd)
		var kind := carry_kind(tap)
		if kind != "":
			var r: Dictionary = rule(CARRY_RULE.get(kind, "family"))
			match str(r.get("mode", "priority")):
				"always":
					must.append(tap)
					continue
				"priority":
					# beats any tap `over` or more days from due
					key = minf(key, float(int(r.get("over", 3))) - 0.5)
		if key < INF:
			scored.append([key, tap])
	scored.sort_custom(func(a, b): return a[0] < b[0])
	var queue: Array = []
	for s in scored:
		queue.append(s[1])
	return {"must": must, "queue": queue}

## Lines the staff would clean tonight, in order (must first, then the queue
## cut to bartenders × lines_each). Empty on a night off.
func lines_needing_clean(taps: Array, bartenders: int = 1) -> Array:
	var plan := plan_staff_cleaning(taps)
	var cap: int = maxi(bartenders, 0) * int(rule("lines_each"))
	return (plan["must"] as Array) + (plan["queue"] as Array).slice(0, cap)

## Every tap line we know about (seen on a tap, poured, or cleaned) + taps in the scene.
func known_taps() -> Array:
	var out: Array = _lines.keys()
	var tree := get_tree()
	if tree:
		for n in tree.get_nodes_in_group("tap_handles"):
			if n.get("back_bar") == true and not (String(n.name) in out):
				out.append(String(n.name))
	return out

## Overnight: the line-cleaning bartenders first finish any soak left waiting
## for its rinse, then (on a cleaning night, per the player's rules) clean the
## must-lines plus the queue up to lines_each each. A bartender hooks up to 4
## lines per cleaning keg fill. Fills `last_night` with who cleaned what.
func run_staff_cleaning() -> Array:
	last_night = []
	var staff := line_cleaning_staff()
	if staff.is_empty() or not cleans_tonight():
		return last_night
	# Finish the player's waiting soaks (the keg comes free again).
	var rinsed: Array = []
	for i in range(_jobs.size() - 1, -1, -1):
		if now_gm() >= float(_jobs[i].get("done_gm", 0.0)):
			var taps: Array = _jobs[i].get("taps", [])
			for t in taps:
				_mark_clean(str(t), 0)
				rinsed.append(str(t))
			_jobs.remove_at(i)
	if not rinsed.is_empty():
		last_night.append({"who": str(staff[0].employee_name), "taps": rinsed, "rinse_only": true})
	var ls = get_node_or_null("/root/LearningSystem")
	var todo := lines_needing_clean(known_taps(), staff.size())
	# Share tonight's lines out evenly (always-lines can push past lines_each).
	var per: int = maxi(int(rule("lines_each")), int(ceil(float(todo.size()) / float(staff.size()))))
	var at := 0
	for e in staff:
		if at >= todo.size():
			break
		var mine: Array = []
		while at < todo.size() and mine.size() < per:
			# one cleaning keg fill per hookup of up to PORTS_PER_KEG lines
			if mine.size() % PORTS_PER_KEG == 0:
				if free_cleaning_kegs() <= 0 or not has_cleaner():
					break
				_use_cleaner()
			mine.append(todo[at])
			at += 1
		if mine.is_empty():
			break
		for t in mine:
			_mark_clean(str(t), 0)   # hooked up, soaked AND rinsed overnight
		last_night.append({"who": str(e.employee_name), "taps": mine})
		if ls and ls.has_method("add_practice"):
			ls.add_practice("draft_service", 1.0, e.id, 0.8)
	if not last_night.is_empty():
		changed.emit()
		print("[TapLines] Overnight: %s" % night_report())
	return last_night

## "1", "1 and 2", "1, 2 and 3"
static func _and_list(items: PackedStringArray) -> String:
	if items.size() <= 1:
		return "".join(items)
	return ", ".join(items.slice(0, items.size() - 1)) + " and " + items[items.size() - 1]

static func tap_label(tap: String) -> String:
	var digits := ""
	for ch in tap:
		if ch >= "0" and ch <= "9":
			digits += ch
	return ("Tap " + digits) if digits != "" else tap

## "Bex cleaned Taps 2 and 3." etc. ("" if nobody cleaned last night)
func night_report() -> String:
	var parts: PackedStringArray = []
	for r in last_night:
		var nums: Array = []
		for t in (r.get("taps", []) as Array):
			nums.append(tap_label(str(t)).replace("Tap ", ""))
		nums.sort_custom(func(a, b): return a.to_int() < b.to_int())
		var labels := PackedStringArray(nums)
		var verb := "rinsed" if bool(r.get("rinse_only", false)) else "cleaned"
		parts.append("%s %s Tap%s %s" % [r.get("who", "Staff"), verb,
				"s" if labels.size() > 1 else "", _and_list(labels)])
	return ". ".join(parts) + ("." if not parts.is_empty() else "")

# ── Save ──────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"cleaning_kegs": cleaning_kegs, "lines": _lines.duplicate(true),
			"jobs": _jobs.duplicate(true), "last_night": last_night.duplicate(true),
			"staff_rules": staff_rules.duplicate(true)}

func load_save_data(data: Dictionary) -> void:
	cleaning_kegs = int(data.get("cleaning_kegs", 1))
	staff_rules = DEFAULT_RULES.duplicate(true)
	var sr = data.get("staff_rules", {})
	if sr is Dictionary:
		for k in sr:
			if DEFAULT_RULES.has(str(k)):
				staff_rules[str(k)] = sr[k]
	var ln = data.get("last_night", [])
	last_night = (ln as Array).duplicate(true) if ln is Array else []
	_lines = {}
	var ls = data.get("lines", {})
	if ls is Dictionary:
		for k in ls:
			if ls[k] is Dictionary:
				_lines[str(k)] = (ls[k] as Dictionary).duplicate(true)
	_jobs = []
	var js = data.get("jobs", [])
	if js is Array:
		for j in js:
			if j is Dictionary:
				_jobs.append((j as Dictionary).duplicate(true))
	changed.emit()

func reset() -> void:
	cleaning_kegs = 1
	_lines.clear()
	_jobs.clear()
	last_night.clear()
	staff_rules = DEFAULT_RULES.duplicate(true)
	changed.emit()
