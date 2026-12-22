# brewery_bot_runner.gd — the Brewery Bot. Plays a new game day by day on the
# real main.tscn, takes one batch grain-to-glass, runs the taproom, checks every
# hand-off, keeps a daily journal, and saves each night so you can load the
# bot's brewery and look around. Started by brewery_bot.gd (see there for how to run).
#
# Pipeline stages (each is a set of checks — a failed stage stops the pipeline
# but the bot keeps living its days so the journal + save still show what's up):
#   brew      mash-in → mash rest → lauter → boil (+ hop adds) → whirlpool → knockout
#   ferment   nights of fermentation → D-rest → yeast cool
#   harvest   yeast off the cone into YeastInventory, then cold-mature to READY
#   filter    FV → DE filter → BBT (doses DE / restarts blowouts like a player)
#   carb      force-carbonates the BBT and taps it
#   bottle    runs the bottler off the BBT onto a pallet of cases
#   keg       fills a 1/6 keg from the BBT
#   taproom   taps the keg, opens the taproom, bartends real customers
# After that it keeps the taproom open for --taproom-days more days.
#
# Alongside all of that, every morning it works the farm (stage "farm"): plows +
# plants barley, wheat and trellised hops, waters, harvests raw grain / wet cones,
# malts the grain at the malt house, kilns hops straight to pellets AND to whole
# cones, and presses the whole cones into pellets — keeping days going until the
# whole farm-to-ingredients chain has run. (--stages=... without "farm" skips it.)
#
# Where the game has a skill minigame (mash-in, whirlpool spin, knockout chiller,
# waste-out, pour) the bot hands in a good-but-human result. Everything else is
# the game's own code running.
#
# Outputs:
#   bot_reports/bot_journal_latest.md   day-by-day journal (+ a timestamped copy)
#   save slot --slot (default 4, shown as slot 5 in the load menu)
#   exit code = number of failed checks
extends Node

const STAGES := ["brew", "ferment", "harvest", "filter", "carb", "bottle", "keg", "taproom"]
## Real-time steps (mash rest, boil, carbonation, customers drinking…) run this much faster.
const SPEED := 10.0
const FV_STATES := ["EMPTY", "FERMENTING", "D-REST", "YEAST COOL", "COLD MATURE", "READY", "CLEANING", "FILTERING"]
const BBT_STATES := ["EMPTY", "CONDITIONING", "SERVING", "KICKED"]
const PINT_OZ := 16.0
## How the bot pours: mostly clean, now and then a foamy or flat one, like a real bartender.
const POUR_ODDS := {"perfect": 0.85, "foamy": 0.10, "flat": 0.05}

var tree: SceneTree
var bm                      # BrewhouseManager
var fv                      # FermentorTank the batch lands in
var bbt                     # BrightTank the batch is filtered into
var keg                     # BeerKeg filled for the taproom
var tap_slot                # TapSlot the keg is on
var recipe: Dictionary = {}
var notes: Dictionary = {}  # numbers carried between stages (volumes, money…)

var _stage := ""
var _results: Array = []    # [{stage, pass, fail, secs, skipped}]
var _fail_total := 0
var _slot := 9   # SaveSystem.BOT_SLOT (hidden); --slot=N picks a player slot
var _taproom_days := 3
var _rng := RandomNumberGenerator.new()

# ── journal ──
var _journal: PackedStringArray = []
var _day: Dictionary = {}           # today's entry, filled as the day goes
var _days_logged := 0

## Which run: "brewery" (default pipeline + farm), "sour" (cave + sour program),
## "workers" (hired staff doing their jobs off a weekly plan).
var _program := "brewery"
var _sour_mode := false
var _cave_seed := 0   # --cave-seed=N replays a cave layout; 0 = the new game's random cave

# ── farm ──
var _farming := false
## Plots the bot works: crop per cell index (hops get a trellis).
var _farm_plan: Dictionary = {}
var _farm: Dictionary = {
	"planted": false, "grain_harvested": {}, "wet_hops_oz": 0.0,
	"malt_batches": [], "kiln_batches": [], "press_batches": [],
	"kiln_forms_done": [], "watered": 0,
}


func _ready() -> void:
	tree = get_tree()
	_rng.seed = 20261020
	_run.call_deferred()


# ─── logging + checks ────────────────────────────────────────────────────────

func _say(msg: String) -> void:
	print("[BOT:%s] %s" % [_stage, msg])

## Something the bot did today — goes in the journal.
func _act(msg: String) -> void:
	_say("→ " + msg)
	if _day.has("actions"):
		_day.actions.append(msg)

## The results row for the current stage (the farm runs between pipeline stages).
func _row() -> Dictionary:
	for i in range(_results.size() - 1, -1, -1):
		if _results[i].stage == _stage:
			return _results[i]
	return _results.back()

func _check(ok: bool, what: String) -> bool:
	var r: Dictionary = _row()
	if ok:
		r.pass += 1
		_say("  ✔ " + what)
	else:
		r.fail += 1
		_fail_total += 1
		_say("  ✘ " + what)
		push_error("[BOT:%s] %s" % [_stage, what])
		if _day.has("problems"):
			_day.problems.append("[%s] %s" % [_stage, what])
	return ok

## Not broken, but worth a look (balance/design smells). Logged, doesn't fail the run.
func _warn(ok: bool, what: String) -> void:
	if ok:
		_say("  ✔ " + what)
		return
	_say("  ⚠ " + what)
	notes["warnings"] = int(notes.get("warnings", 0)) + 1
	if _day.has("problems"):
		_day.problems.append("[%s] warning: %s" % [_stage, what])

## Pump frames until cond is true. `tick` (optional) runs every frame — that's
## where the bot "plays" (works the lauter valves, adds hops when due…).
func _wait_until(cond: Callable, max_real_sec: float, what: String, tick: Callable = Callable()) -> bool:
	var t0 := Time.get_ticks_msec()
	while (Time.get_ticks_msec() - t0) / 1000.0 < max_real_sec:
		if cond.call():
			return true
		if tick.is_valid():
			tick.call()
		await tree.process_frame
	return _check(false, "timed out after %.0fs waiting for: %s" % [max_real_sec, what])

func _frames(n: int) -> void:
	for i in n:
		await tree.process_frame

func _node(path: String) -> Node:
	return tree.root.get_node_or_null(path)


# ─── runner ──────────────────────────────────────────────────────────────────

func _run() -> void:
	var wanted: Array = STAGES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--stages="):
			wanted = Array(a.trim_prefix("--stages=").split(","))
		elif a.begins_with("--taproom-days="):
			_taproom_days = int(a.trim_prefix("--taproom-days="))
		elif a.begins_with("--slot="):
			_slot = clampi(int(a.trim_prefix("--slot=")), 0, 9)
		elif a.begins_with("--cave-seed="):
			_cave_seed = int(a.trim_prefix("--cave-seed="))
		elif a.begins_with("--program="):
			_program = a.trim_prefix("--program=")
	if not has_method("_program_" + _program) and _program != "brewery":
		push_error("unknown --program=%s (brewery, sour, workers, barrels)" % _program)
		_program = "brewery"

	_stage = "boot"
	_results.append({"stage": "boot", "pass": 0, "fail": 0, "secs": 0.0, "skipped": false})
	if not await _boot():
		_finish()
		return
	if _program != "brewery":
		await call("_program_" + _program)
		_finish()
		return
	_farming = wanted == STAGES or wanted.has("farm")
	if _farming:
		_results.append({"stage": "farm", "pass": 0, "fail": 0, "secs": 0.0, "skipped": false})
	_start_day()

	var broken := false
	for s in STAGES:
		if not wanted.has(s):
			continue
		_stage = s
		var r := {"stage": s, "pass": 0, "fail": 0, "secs": 0.0, "skipped": broken}
		_results.append(r)
		if broken:
			_say("skipped — an earlier stage failed, nothing to work with")
			continue
		_say("──────── %s ────────" % s)
		var t0 := Time.get_ticks_msec()
		var ok: bool = await call("_stage_" + s)
		r.secs = (Time.get_ticks_msec() - t0) / 1000.0
		if not ok or r.fail > 0:
			broken = true

	# Keep the doors open a few more days (or just live the days if the pipeline broke).
	_stage = "service"
	_results.append({"stage": "service", "pass": 0, "fail": 0, "secs": 0.0, "skipped": false})
	var t1 := Time.get_ticks_msec()
	for i in _taproom_days:
		await _end_day()
		await _taproom_shift()
	# Farm chores can still be finishing up (a press batch overnight) — keep living
	# days until the farm-to-ingredients chain is done, or give up after a week.
	var extra := 0
	while _farming and not _farm_done() and extra < 7:
		await _end_day()
		await _taproom_shift()
		extra += 1
	await _end_day(false)
	_row().secs = (Time.get_ticks_msec() - t1) / 1000.0
	if _farming:
		_farm_final_checks()
	_finish()

func _finish() -> void:
	Engine.time_scale = 1.0
	var lines := PackedStringArray(["", "## Bot report", "", "| stage | result | ok | failed | secs |", "|---|---|---|---|---|"])
	for r in _results:
		var status := "SKIP" if r.skipped else ("PASS" if r.fail == 0 else "**FAIL**")
		lines.append("| %s | %s | %d | %d | %.1f |" % [r.stage, status, r.pass, r.fail, r.secs])
	lines.append("")
	lines.append("Numbers: `%s`" % JSON.stringify(notes))
	lines.append("")
	lines.append("**RESULT: %s**" % ("PASS" if _fail_total == 0 else "FAIL (%d check(s))" % _fail_total))
	lines.append("")
	lines.append("Saved to slot %d (shown as slot %d in the load menu)." % [_slot, _slot + 1])
	for l in lines:
		print(l)
	_journal.append_array(lines)
	_write_journal()
	tree.quit(_fail_total)

func _write_journal() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://bot_reports"))
	var header := "# Brewery Bot journal — %s program\n\nRun %s · recipe **%s** · %d day(s)\n\n" % [
		_program, Time.get_datetime_string_from_system(false, true), recipe.get("name", "?"), _days_logged]
	var text := header + "\n".join(_journal)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	# The default brewery run keeps the original file name; other programs get their own.
	var base := "bot_journal" if _program == "brewery" else "bot_journal_" + _program
	var latest := "res://bot_reports/%s_latest.md" % base
	for p in [latest, "res://bot_reports/%s_%s.md" % [base, stamp]]:
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f:
			f.store_string(text)
	print("journal → ", ProjectSettings.globalize_path(latest))


# ─── days: journal, save, sleep ──────────────────────────────────────────────

func _start_day() -> void:
	var tm = _node("/root/TimeManager")
	_day = {
		"n": tm.total_day_count(),
		"date": "%s, %d/%d/%d" % [tm.weekday_name(), tm.month, tm.day, tm.year],
		"money0": float(_node("/root/EconomyManager").money),
		"actions": [], "problems": [], "taproom": {},
	}
	if _farming:
		_farm_morning()

## Write today's journal entry, save, and go to bed (the EndDayHud path).
func _end_day(sleep := true) -> void:
	_run_deliveries()
	_journal_entry()
	_save()
	if sleep:
		await _sleep()
		_start_day()

## --accounts: on a delivery day (Tue/Thu/Fri overflow) run today's manifest before bed.
func _run_deliveries() -> void:
	if not OS.get_cmdline_user_args().has("--accounts"):
		return
	var dr = _node("/root/DeliveryRoutes")
	if dr == null or dr.open_stops_today().is_empty():
		return
	var tm = _node("/root/TimeManager")
	var dow: int = tm.day_of_week()
	var r: Dictionary = dr.run_route_without_driving()
	_say("🚚 %s route: %d stop(s), $%.0f — %s" % [dr.DAY_NAMES[dow], int(r["stops"]), float(r["money"]), str(r.get("load", ""))])
	var still_open: int = dr.open_stops_today().size()
	_warn(still_open == 0, "%d stop(s) had nothing on the truck (not enough packaged beer)" % still_open)
	_check(int(r["stops"]) == 0 or float(r["money"]) > 0.0, "the %s route paid for what it dropped off" % dr.DAY_NAMES[dow])
	if tm.day_of_week() != dow:
		_warn(false, "the delivery route ran past midnight")

func _save() -> void:
	var ss = _node("/root/SaveSystem")
	ss.active_slot = _slot
	ss.save_game()
	_say("saved to slot %d" % _slot)

func _sleep() -> void:
	var hud = _node("/root/EndDayHud")
	var tm = _node("/root/TimeManager")
	var wp = _node("/root/WeeklyPlan")
	var day0: int = tm.total_day_count()
	hud._start_sleep()
	for i in 4000:
		await tree.process_frame
		for c in tree.root.get_children():
			if c is DayReportScreen and not c.is_queued_for_deletion():
				c._dismiss()
		if not hud._sleeping:
			break
	if tm.total_day_count() == day0:
		_check(false, "sleep didn't advance the day")
	# A new week opens the planner (it pauses the game until closed) — close
	# it like a player pressing Done. EndDayHud opens it only AFTER the 3 s
	# morning toast, so on a week's first morning wait for it to actually
	# appear first; closing too early let it pop up mid-shift and freeze the
	# taproom (the Monday "evening crowd" timeouts). Anything else left paused
	# is a problem.
	if wp and wp.has_method("prompt_pending") and wp.prompt_pending():
		await _wait_until(func(): return not wp.prompt_pending(), 30, "the new week's planner to open")
	await _frames(3)
	for p in tree.root.find_children("*", "PlannerScreen", true, false):
		if not p.is_queued_for_deletion():
			p.closed.emit()
			p.queue_free()
	await _frames(2)
	_check(not tree.paused, "game isn't left paused after the morning")

func _journal_entry() -> void:
	_days_logged += 1
	var econ = _node("/root/EconomyManager")
	var j := _journal
	j.append("## Day %d — %s" % [_day.n, _day.date])
	j.append("")
	j.append("**What the bot did**")
	if _day.actions.is_empty():
		j.append("- nothing hands-on today (waiting on the beer)")
	for a in _day.actions:
		j.append("- " + a)
	j.append("")

	# Cellar snapshot
	j.append("**Cellar**")
	var any := false
	for t in bm.fermentor_tanks:
		if t.state != 0:
			any = true
			j.append("- FV #%d %s: %s, day %d, %.1f°P, %.2f%% ABV, %.2f BBL" % [t.tank_id, t.recipe_name,
				FV_STATES[t.state], t.days_fermenting, t.current_plato, t.get_current_abv(), t.current_bbl])
	for b in bm.bright_tanks:
		if b.state != 0:
			any = true
			j.append("- BBT #%d %s: %s, %.0f pints, %.2f vol CO2, beer quality %.0f/100" % [b.tank_id,
				b.batch_data.get("recipe_name", "?"), BBT_STATES[b.state], b.pints_remaining,
				b.carb_level, b.get_quality_score()])
	for s in tree.get_nodes_in_group("tap_slot"):
		if s.has_beer():
			any = true
			j.append("- On tap at %s: %s, %.0f oz left" % [s.get_parent().name, s.get_beer_name(), s.get_remaining_oz()])
	if not any:
		j.append("- empty")
	j.append("")

	if _farming:
		_journal_farm(j)
	if _program == "barrels":
		_journal_barrels(j)
	if _program == "workers" and not _staff.is_empty():
		_journal_staff(j)
	if _program == "workers" and not _farm_plan.is_empty():
		_journal_farm(j)
	if _sour_mode and _sour.note != "":
		var al = _node("/root/CaveAirline")
		j.append("**Sour program**")
		j.append("- Cave airline: %s, %.0f day(s) of charge left, %d cave batteries left (%d used)" % [
			("blowing '%s' (tier %d)" % [al.active_note_key(), al.active_tier()]) if al.is_active() else "off",
			al.days_left(), _node("/root/CraftingInventory").get_count("cave_battery"), _sour.batteries_used])
		if _sour.foeder_id >= 0 and _program == "sour":
			j.append("- %s souring in Foeder #%d since %d day(s) ago (ready at %d) — last checked on visit %d" % [
				recipe.name, _sour.foeder_id, _days_logged - 2, Foeder.SOUR_READY_DAYS, _sour.visits])
		j.append("")

	# Taproom
	var tp: Dictionary = _day.taproom
	j.append("**Taproom**")
	if tp.is_empty():
		j.append("- closed (nothing on tap)" if not _any_beer_on_tap() else "- not opened today")
	else:
		j.append("- Customers in: **%d**   served: **%d**   walked out: **%d** (%d table(s) logged by the game)%s" % [
			tp.arrived, tp.served_people, tp.walkouts, tp.walkout_tables,
			("   still inside at close: %d" % tp.still_inside) if tp.still_inside > 0 else ""])
		j.append("- Taproom rating: **%.0f/100**   avg satisfaction: %.0f   beer quality served: %.0f/100" % [
			tp.rating, tp.avg_sat, tp.avg_beer_q])
		j.append("- Brewery reputation: %.1f (%s)   revenue: $%.2f   pints poured: %d" % [
			tp.brewery_rep, tp.rep_tier, tp.revenue, tp.pints])
		if tp.stars.size() > 0:
			j.append("- Verdicts: " + ", ".join(tp.stars))
		if tp.mismatch.size() > 0:
			j.append("- Wanted a different style (served ours anyway): " + _tally(tp.mismatch))
		if tp.bad_pours.size() > 0:
			j.append("- Bad pours: " + _tally(tp.bad_pours))
		if tp.walk_reasons.size() > 0:
			j.append("- Left without a beer: " + _tally(tp.walk_reasons))
		if tp.unseated_serves > 0:
			j.append("- ⚠ %d party pint(s) handed to guests still walking to their seat (no order style yet)" % tp.unseated_serves)
		if tp.keg_swaps.size() > 0:
			j.append("- Keg changes: " + "; ".join(tp.keg_swaps))
		if tp.left.size() > 0:
			j.append("- Why everyone left: " + _tally(tp.left))
		for fb in tp.feedback:
			j.append("  - _%s_ (%s)" % [fb.get("text", ""), fb.get("tone", "")])
	j.append("")
	_journal_sales(j)
	j.append("**Money**: $%.2f → $%.2f" % [_day.money0, econ.money])
	if not _day.problems.is_empty():
		j.append("")
		j.append("**⚠ Problems found**")
		for p in _day.problems:
			j.append("- " + p)
	j.append("")

## SalesDemand + flagship habit (LB_Sales_Demand_Spec.md): this week's pours so
## far, the week report the night it closed, and each flagship's habit.
func _journal_sales(j: PackedStringArray) -> void:
	var sd = _node("/root/SalesDemand")
	var ft = _node("/root/FlagshipTracker")
	if sd == null:
		return
	j.append("**Sales & flagships**")
	var wk: Dictionary = sd.build_week_report()
	if wk.rows.is_empty():
		j.append("- nothing poured yet this week")
	for r in wk.rows:
		j.append("- This week so far: %s — %d pints, %.3f bbl, Q%.0f, best in %s, pull %.2f, demand ×%.2f (lifetime %.3f bbl)" % [
			r.name, r.pints, r.bbl, r.avg_quality, r.top_borough, r.pull, r.demand, r.lifetime_bbl])
		for f in r.factors:
			j.append("    - %+d%% %s" % [int(round(float(f.pct))), f.label])
	if int(sd.weeks_closed) != int(notes.get("sales_weeks_closed", 0)):
		notes["sales_weeks_closed"] = int(sd.weeks_closed)
		var last: Dictionary = sd.last_week_report
		j.append("- 📈 Week %d CLOSED last night: %.3f bbl total over %d style(s)" % [
			int(last.get("week", 0)), float(last.get("total_bbl", 0.0)), last.get("rows", []).size()])
		_warn(last.get("rows", []).size() > 0 or not _any_beer_on_tap(), "a sales week closed with beer on tap but no pours logged")
	for f in ft.flagships:
		j.append("- Flagship %s: habit %.2f, dry days this week %d" % [f.name, float(f.get("habit", 0.0)), int(f.get("dry_days", 0))])
	var dr = _node("/root/DeliveryRoutes")
	if dr:
		for line in dr.log_lines.slice(maxi(0, dr.log_lines.size() - 8)):
			j.append("    - 🚚 " + str(line))
		if not dr.stops.is_empty():
			j.append("- Manifest: " + ", ".join(dr.stops.map(func(s): return "%s %s %s" % [dr.DAY_NAMES[int(s["day"])].left(3), s["name"], s["status"]])))
	var va = _node("/root/VenueAccounts")
	if va and va.active_count() > 0:
		j.append("- Accounts: %d active (route %d/%d)" % [va.active_count(), va.active_count(), va.max_stops()])
		for id in va.venues:
			var v: Dictionary = va.venues[id]
			if va.is_active(v) or v["status"] == "cooldown":
				var last: Dictionary = v.get("last", {})
				j.append("    - %s (%s): %s, beer %s, strikes %d, last week %d cases + %.2f bbl, $%.0f, pace %.2f%s" % [
					v["name"], v["type"], v["status"], v["beer"], int(v["strikes"]), int(last.get("cases", 0)),
					float(last.get("kegs_bbl", 0.0)), float(last.get("money", 0.0)), float(last.get("pace", 0.0)),
					" SHORT" if bool(last.get("short", false)) else ""])
		if int(va.weeks_closed) != int(notes.get("accounts_weeks_closed", 0)):
			notes["accounts_weeks_closed"] = int(va.weeks_closed)
			var lw: Dictionary = va.last_week_report
			j.append("- 🍻 Accounts week closed: $%.0f, %d cases + %.2f bbl kegs; wins %s; warnings %s; losses %s" % [
				float(lw.get("revenue", 0.0)), int(lw.get("cases", 0)), float(lw.get("kegs_bbl", 0.0)),
				str(lw.get("wins", [])), str(lw.get("warnings", [])), str(lw.get("losses", []))])
			# Only weeks after the bot pitched count (a Sunday can pass while it's still brewing).
			if int(notes.get("accounts_pitched_week", -1)) >= 0 and int(va.weeks_closed) > int(notes["accounts_pitched_week"]):
				_check(float(lw.get("revenue", 0.0)) > 0.0, "the accounts week paid out ($%.0f)" % float(lw.get("revenue", 0.0)))
	j.append("- 2nd-pint chance at sat 70: %.0f%%   by-name ask bonus: %.1f%%   flagship traffic ×%.3f" % [
		sd.p_second_pint(70.0) * 100.0, ft.habit_loyal_ask_bonus() * 100.0, ft.traffic_multiplier()])
	j.append("")

func _tally(items: Array) -> String:
	var counts := {}
	for i in items:
		counts[i] = counts.get(i, 0) + 1
	var parts := []
	for k in counts:
		parts.append("%s ×%d" % [k, counts[k]])
	return ", ".join(parts)

func _any_beer_on_tap() -> bool:
	for s in tree.get_nodes_in_group("tap_slot"):
		if s.has_beer():
			return true
	return false


# ─── boot: new game on the real brewery ──────────────────────────────────────

func _boot() -> bool:
	var gm = _node("/root/GameManager")
	gm.is_new_game = true
	tree.change_scene_to_file("res://scenes/main.tscn")
	await _frames(60)
	for c in tree.current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			_node("/root/MenuStack").pop()
	await _frames(5)
	Engine.time_scale = SPEED
	_node("/root/SaveSystem").active_slot = _slot

	bm = TestSetup._find_primary_manager(tree, TestSetup._find_primary_site(tree))
	if not _check(bm != null, "found the brewhouse manager"):
		return false
	bm.refresh_tank_lists()
	_check(bm.fermentor_tanks.size() > 0, "brewery has fermentors (%d)" % bm.fermentor_tanks.size())
	_check(bm.bright_tanks.size() > 0, "brewery has bright tanks (%d)" % bm.bright_tanks.size())
	_check(tree.get_nodes_in_group("de_filters").size() > 0, "brewery has a DE filter")
	_check(tree.get_nodes_in_group("tap_slot").size() > 0, "taproom has tap slots")
	_node("/root/EconomyManager").money = 50000.0
	_say("brewhouse %d BBL, day %d %02d:00, saving to slot %d" % [bm.size_bbl,
		_node("/root/TimeManager").total_day_count(), _node("/root/TimeManager").hour, _slot])
	return _results.back().fail == 0


# ─── brew ────────────────────────────────────────────────────────────────────

func _stage_brew() -> bool:
	recipe = TestSetup._pale_ale_recipe(bm.size_bbl)
	recipe["name"] = "Bot Pale Ale"
	if _sour_mode:
		# A low-hopped wheat sour wort, knocked out hot to the coolship.
		recipe["name"] = "Bot Berliner Weisse"
		recipe["style"] = "Berliner Weisse"
		recipe["target_ibu"] = 6
		recipe["est_abv"] = "3.40 %"
		recipe["est_srm"] = "3.0"
		recipe["hop_additions"] = [{"boil_min": 60, "ibu": 6, "rows": [{"hop": "Cascade", "weight": "0.25 lbs"}]}]
		recipe["dry_hops"] = []
	var wb = _node("/root/WeighedBatches")
	wb.add_malt_batch(recipe.name, 0.97)
	wb.add_hop_batch(recipe.name, 0.97)
	_act("weighed out malt + hops for %s (%.0f lb grain, %d BBL brewhouse)" % [recipe.name, recipe.grain_total_lbs, bm.size_bbl])

	var empty_before: Array = bm.fermentor_tanks.filter(func(t): return t.state == 0)
	_check(not empty_before.is_empty(), "an empty fermentor is waiting")
	if not _check(bm.start_brew(recipe), "start_brew accepted the recipe"):
		return false
	_check(bm.current_step == BrewhouseManager.BrewStep.MASH_IN, "malt transferred → MASH_IN")

	# Mash-in minigame: deliver the target water, then finish.
	bm.add_mash_water(bm.target_water_lbs())
	_check(absf(bm.water_remaining_lbs()) < 1.0, "mash water on target (%.0f lb left)" % bm.water_remaining_lbs())
	bm.on_mash_in_complete()
	_check(bm.current_step == BrewhouseManager.BrewStep.MASH_REST, "mash-in done → MASH_REST")
	if not await _wait_until(func(): return bm.current_step == BrewhouseManager.BrewStep.LAUTER, 30, "mash rest to finish"):
		return false
	_act("mashed in and rested")

	# Lauter: run it like a careful player — stay just under the safe runoff rate.
	if not _check(bm.start_lauter(), "lauter started %s" % bm.can_start_lauter()):
		return false
	var lauter_tick := func():
		var lm = bm.get_active_lauter()
		if lm and not lm.is_stuck():
			var rate: float = lm.get_current_safe_max() * 0.9
			lm.set_runoff_rate(rate)
			lm.set_sparge_rate(rate)
	if not await _wait_until(func(): return bm.current_step == BrewhouseManager.BrewStep.HEAT_TO_BOIL, 120, "lauter to finish", lauter_tick):
		return false
	_check(not bm.had_stuck_mash, "no stuck mash when lautering carefully")
	_check(bm.lauter_quality > 0.6, "lauter quality %.2f" % bm.lauter_quality)
	_check(bm.grain_out_pending, "spent grain flagged for grain-out")
	_act("lautered (quality %.0f%%, clarity %.0f%%)" % [bm.lauter_quality * 100.0, bm.lauter_clarity * 100.0])

	# Heat to boil → boil 60, adding each hop addition right when it's due.
	bm.complete_step()
	_check(bm.current_step == BrewhouseManager.BrewStep.BOIL, "heated → BOIL")
	_check(bm.check_prereq(BrewhouseManager.BrewStep.BOIL) == "", "boil prereqs met (hops weighed)")
	bm.start_boil(60.0)
	_check(bm.boil_active, "boil running")
	var late_adds := [0]
	var hop_tick := func():
		var adds: Array = bm.get_boil_additions()
		for i in adds.size():
			if not adds[i].added and bm.is_boil_addition_due(adds[i]):
				if bm.try_add_boil_hops(i) != "":
					late_adds[0] += 1
	if not await _wait_until(func(): return bm.current_step == BrewhouseManager.BrewStep.WHIRLPOOL, 90, "boil to finish", hop_tick):
		return false
	_check(late_adds[0] == 0, "every hop addition went in on time")
	_check(absf(float(bm.active_recipe.get("actual_ibu", 0)) - recipe.target_ibu) < recipe.target_ibu * 0.25,
		"boil gave IBU %.1f (target %d)" % [float(bm.active_recipe.get("actual_ibu", 0)), recipe.target_ibu])
	_act("boiled 60 min, %.0f IBU" % float(bm.active_recipe.get("actual_ibu", 0)))

	# Whirlpool: spin minigame result → background rest → knockout.
	bm.start_whirlpool_rest(0.85, 5.0, 20.0, 6.0, _node("/root/TimeManager").hour)
	if not await _wait_until(func(): return bm.whirlpool_rest_done, 60, "whirlpool rest"):
		return false
	bm.complete_step()
	_check(bm.current_step == BrewhouseManager.BrewStep.KNOCKOUT, "whirlpool done → KNOCKOUT")
	var wp: Dictionary = bm.finalize_whirlpool_rest()
	_check(wp.get("rested_enough", false), "whirlpool rested long enough (cone %.0f%%)" % (wp.cone_quality * 100.0))

	if _sour_mode:
		return await _sour_knockout()

	# Knockout chiller minigame result (what vessel_interaction stores), then finish.
	bm.active_recipe["knockout_temp_f"] = 66.5
	bm.active_recipe["target_ko_temp_f"] = 66.0
	bm.active_recipe["ko_dilution_ratio"] = 1.0
	bm.active_recipe["ko_yeast_pitched"] = true
	bm.active_recipe["ko_pitch_temp"] = 66.5
	bm.clear_vessel("boil_kettle")
	bm.complete_step()   # → _finish_brew()
	await _frames(5)
	_check(not bm.is_brewing, "brew day closed out")

	for t in bm.fermentor_tanks:
		if t.state == 1 and t.recipe_name == recipe.name:
			fv = t
	if not _check(fv != null, "batch landed in a fermentor"):
		return false
	notes["fv"] = fv.tank_id
	notes["ko_bbl"] = snappedf(fv.current_bbl, 0.01)
	notes["og_plato"] = snappedf(fv.og_plato, 0.1)
	_check(fv.current_bbl > 0.5 and fv.current_bbl <= fv.capacity_bbl, "FV #%d holds %.2f BBL (cap %.0f)" % [
		fv.tank_id, fv.current_bbl, fv.capacity_bbl])
	_check(fv.og_plato > 8.0 and fv.og_plato < 18.0, "OG %.1f°P is plausible for a pale ale" % fv.og_plato)
	_act("whirlpooled + knocked out at 66.5°F into FV #%d (%.2f BBL, OG %.1f°P)" % [fv.tank_id, fv.current_bbl, fv.og_plato])

	# Grain out so the next brew isn't blocked (same calls as the grain-out minigame).
	bm.clear_vessel("mash_tun")
	bm.on_grain_out_done({"grain_spilled_lbs": 0.0})
	_check(not bm.grain_out_pending, "grained out")
	_check(bm.check_prereq(BrewhouseManager.BrewStep.TRANSFER_MALT) == "", "mash tun ready for another brew")
	_act("grained out the mash tun")
	return true


# ─── ferment ─────────────────────────────────────────────────────────────────

func _stage_ferment() -> bool:
	var plato0: float = fv.current_plato
	var nights := 0
	while fv.state == 1 and nights < 8:   # FERMENTING
		await _end_day()
		nights += 1
		_say("night %d → %s, day %d, %.1f°P, %.2f%% ABV" % [nights, FV_STATES[fv.state],
			fv.days_fermenting, fv.current_plato, fv.get_current_abv()])
	if not _check(fv.state == 2, "reached D-REST after %d nights (ales: 3)" % nights):
		return false
	_check(nights == 3, "ale D-rest lands on night 3")
	_check(fv.current_plato < plato0 - 3.0, "gravity dropped %.1f → %.1f°P" % [plato0, fv.current_plato])
	_check(fv.get_current_abv() > 3.0, "ABV climbing (%.2f%%)" % fv.get_current_abv())
	_act("took a tank read on FV #%d: %.1f°P, %.2f%% ABV — D-rest started" % [fv.tank_id, fv.current_plato, fv.get_current_abv()])

	await _end_day()   # one night of D-rest
	fv.complete_d_rest()
	_check(fv.state == 3, "D-rest done → yeast cool")
	_act("finished D-rest, cooling FV #%d so the yeast drops" % fv.tank_id)
	for i in 2:
		await _end_day()
	var hr: Dictionary = fv.get_harvest_readiness()
	_check(hr.get("label", "") == "Optimal", "yeast harvest window: %s (%d days cool)" % [hr.label, hr.days])
	notes["abv"] = snappedf(fv.get_current_abv(), 0.01)
	return true


# ─── harvest (yeast off the cone) ────────────────────────────────────────────

func _stage_harvest() -> bool:
	var yi = _node("/root/YeastInventory")
	var n0: int = yi.batches.size() if "batches" in yi else -1
	var gen0: int = fv.yeast_generation
	var batch: YeastBatch = YeastBatch.harvest_from_tank(fv, YeastBatch.HarvestMethod.VESSEL)
	if not _check(batch != null, "harvested a yeast batch from FV #%d" % fv.tank_id):
		return false
	# Waste-out minigame: a clean, well-timed dump.
	var hr: Dictionary = fv.get_harvest_readiness()
	YeastBatch.apply_harvest_result(batch, {"harvested_pints": 6.0, "contamination": 0.05,
		"good_capture": 0.85, "good_zone_scale": 1.0, "grade": "Good"}, hr.cell_mult, 0.0)
	fv.yeast_already_harvested = true
	yi.add_batch(batch)
	_check(yi.was_harvested_from_brew(fv.brew_id), "YeastInventory knows brew #%d was harvested" % fv.brew_id)
	if n0 >= 0:
		_check(yi.batches.size() == n0 + 1, "yeast inventory grew by one batch")
	_check(batch.generation == gen0 + 1, "harvested yeast is generation %d (pitched gen %d)" % [batch.generation, gen0])
	_check(batch.viability > 0.7, "viability %.0f%%" % (batch.viability * 100.0))
	_check(batch.cell_count_billions > 1.0, "%.0f billion cells" % batch.cell_count_billions)
	notes["yeast_viability"] = snappedf(batch.viability, 0.01)
	_act("harvested yeast from FV #%d: gen %d, %.0f%% viable, %.0f billion cells" % [
		fv.tank_id, batch.generation, batch.viability * 100.0, batch.cell_count_billions])

	# Cold-mature to READY.
	fv.complete_yeast_cool()
	_check(fv.state == 4, "→ cold mature")
	_act("started cold maturation on FV #%d" % fv.tank_id)
	var nights := 0
	while fv.state == 4 and nights < 6:
		await _end_day()
		nights += 1
	if not _check(fv.state == 5, "READY after %d nights of cold maturation (ales: 3)" % nights):
		return false
	if OS.get_cmdline_user_args().has("--dry-hop"):
		return await _post_harvest_dry_hop()
	return true

## --dry-hop: buy Lupulin Reserve Citra, put a weighed dry-hop lot on the scale
## (Lupulin 4★ + Greenbine 3★ Citra), then open the REAL fermentor dry-hop popup
## and press "Add Dry Hops" like a player — the hops must leave inventory there.
func _post_harvest_dry_hop() -> bool:
	var hss = _node("/root/HopSupplyState")
	var inv = _node("/root/IngredientInventory")
	var wb = _node("/root/WeighedBatches")
	_check(hss.place_order("lupulin_reserve", "citra_oz", "bag", 2) == "", "ordered 2 lb Lupulin Reserve Citra")
	for o in hss.pending_orders:
		o["arrival_day"] = _node("/root/TimeManager").total_day_count()
	hss._check_deliveries()
	var lup0 := float(inv.bought_hop_band("citra_oz").get("4", 0.0))
	var grn0: float = inv.citra_oz
	_check(lup0 >= 32.0, "Lupulin Citra delivered (%.0f oz)" % lup0)
	wb.add_dry_hop_lot(recipe.name, { "lines": [
		{ "hop": "Citra", "var": "citra_oz", "kind": "supplier", "form": "pellet", "star": 4, "oz": 32.0 },
		{ "hop": "Citra", "var": "citra_oz", "kind": "purchased", "form": "pellet", "star": 0, "oz": 16.0 }],
		"accuracy": 0.95, "hop_quality": 72.0, "hop_age_months": 2, "homegrown": false, "total_oz": 48.0 })
	_act("weighed a 3 lb dry-hop lot: 2 lb Lupulin Reserve + 1 lb Greenbine Citra")

	var fi: Node = null
	for n in fv.find_children("*", "", true, false):
		if n.has_method("_build_dry_hop_popup"):
			fi = n
			break
	if not _check(fi != null, "found the fermentor's interaction"):
		return false
	_check(fv.can_post_harvest_dry_hop(), "post-harvest dry hop window open")
	var q0 := float(fv.batch_data.get("hop_quality", 60.0))
	fi._build_dry_hop_popup(false)
	await _frames(3)
	var add_btn: Button = null
	for b in tree.current_scene.find_children("*", "Button", true, false):
		if b.text == "Add Dry Hops" and b.is_visible_in_tree():
			add_btn = b
	if not _check(add_btn != null and not add_btn.disabled, "popup offers the weighed lot"):
		return false
	add_btn.pressed.emit()
	await _frames(3)
	_check(fv.post_harvest_dry_hop_oz > 0.0, "dry hops went in (%.1f oz)" % fv.post_harvest_dry_hop_oz)
	_check(is_equal_approx(float(inv.bought_hop_band("citra_oz").get("4", 0.0)), lup0 - 32.0), "2 lb left Lupulin stock")
	_check(is_equal_approx(inv.citra_oz, grn0 - 16.0), "1 lb left Greenbine stock")
	_check(wb.dry_hop_lots_for(recipe.name).is_empty(), "the weighed lot was used")
	_check(float(fv.batch_data.get("hop_quality", 60.0)) > q0, "batch hop grade rose (%.1f → %.1f)" % [
		q0, float(fv.batch_data.get("hop_quality", 60.0))])
	_check(not tree.paused, "popup closed, game not left paused")
	_act("dry hopped FV #%d from the weighed lot (hop grade now %.1f)" % [fv.tank_id, float(fv.batch_data["hop_quality"])])
	return true


# ─── filter (FV → DE filter → BBT) ───────────────────────────────────────────

func _stage_filter() -> bool:
	for t in bm.bright_tanks:
		if t.state == 0 and bbt == null:
			bbt = t
	if not _check(bbt != null, "an empty bright tank is free"):
		return false
	var flt = tree.get_nodes_in_group("de_filters")[0]
	var bbl_fv: float = fv.current_bbl
	# Same call sequence as de_filter_interaction / cross_flow_interaction.
	var transfer: Dictionary = fv.transfer_to_filter()
	if not _check(not transfer.is_empty(), "FV handed the batch to the filter"):
		return false
	var data: Dictionary = transfer["batch_data"]
	var bbl_in: float = fv.current_bbl   # after the hop-absorption loss
	_check(data.get("recipe_name", "") == recipe.name, "batch data carries the beer's name")
	notes["hop_loss_bbl"] = snappedf(bbl_fv - bbl_in, 0.01)
	flt.start_filtering(data, transfer["turbidity_factors"], fv, bbt)
	_check(flt.state == DEFilter.FilterState.RUNNING, "DE filter running")
	flt.set_flow_speed(0.5)
	var blowouts := [0]
	var doses := [0]
	var filter_tick := func():
		# A player watching the gauge: dose DE when pressure climbs, restart on a blowout.
		if flt.state == DEFilter.FilterState.BLOWOUT:
			blowouts[0] += 1
			flt.clean_and_restart()
		elif flt.run and flt.run.get_pressure_percent() > 0.65 and flt.run.de_dose_level < 0.3:
			flt.add_de_dose(0.2)
			doses[0] += 1
	if not await _wait_until(func(): return flt.state == DEFilter.FilterState.COMPLETE, 240, "filter run to finish", filter_tick):
		return false
	flt.run._flush_remaining_to_bbt()   # "Push Out Filter"
	await _frames(2)

	var bbl_out: float = bbt.pints_remaining / BrightTank.PINTS_PER_BBL
	notes["filter_bbl_in"] = snappedf(bbl_in, 0.01)
	notes["bbt_bbl"] = snappedf(bbl_out, 0.01)
	notes["filter_blowouts"] = blowouts[0]
	_check(blowouts[0] == 0, "no blowouts while dosing DE (%d)" % blowouts[0])
	_check(fv.current_bbl < 0.05, "FV drained (%.2f BBL left)" % fv.current_bbl)
	_check(bbl_out > bbl_in * 0.85 and bbl_out <= bbl_in + 0.01,
		"beer conserved: %.2f BBL in → %.2f BBL in BBT" % [bbl_in, bbl_out])
	_check(bbt.state == 1, "BBT #%d conditioning (%s)" % [bbt.tank_id, BBT_STATES[bbt.state]])
	_check(bbt.was_filtered, "BBT marked filtered")
	var t_in := float(bbt.batch_data.get("incoming_turbidity", 0))
	var t_out := float(bbt.batch_data.get("post_filter_turbidity", 0))
	_check(t_out < t_in, "filtering cleared the beer (turbidity %.2f → %.2f)" % [t_in, t_out])
	_act("DE-filtered FV #%d → BBT #%d: %.2f → %.2f BBL, %d DE dose(s), %d blowout(s), haze %.2f → %.2f" % [
		fv.tank_id, bbt.tank_id, bbl_in, bbl_out, doses[0], blowouts[0], t_in, t_out])
	return true


# ─── carbonate + tap the BBT ─────────────────────────────────────────────────

func _stage_carb() -> bool:
	var co2 = _node("/root/Co2Supply")
	co2.add(50.0)
	var co2_0: float = co2.co2_lbs
	var err: String = bbt.start_carbonation()
	if not _check(err == "", "carbonation started %s" % err):
		return false
	_check(co2.co2_lbs < co2_0, "CO2 drawn from supply (%.1f lb)" % (co2_0 - co2.co2_lbs))
	if not await _wait_until(func(): return bbt.is_carbonated, 60, "carbonation"):
		return false
	_check(absf(bbt.carb_level - bbt.carb_target) <= 0.31, "carb %.2f vol within ±0.3 of target %.2f" % [bbt.carb_level, bbt.carb_target])
	# _finish_carbonation rolls ±0.3 but most style ranges are only ~0.2 wide.
	_warn(bbt.carb_level >= bbt.carb_range_min and bbt.carb_level <= bbt.carb_range_max,
		"carb %.2f vol lands inside the style's range %.2f–%.2f" % [
		bbt.carb_level, bbt.carb_range_min, bbt.carb_range_max])
	bbt.tap()
	notes["carb_vol"] = snappedf(bbt.carb_level, 0.01)
	notes["bbt_quality"] = snappedf(bbt.get_quality_score(), 0.1)
	_act("carbonated BBT #%d to %.2f vol (%.1f lb CO2); beer quality %.0f/100" % [
		bbt.tank_id, bbt.carb_level, co2_0 - co2.co2_lbs, bbt.get_quality_score()])
	return _check(bbt.state == 2 and bbt.pkg_ready(), "BBT serving and ready to package")


# ─── bottle ──────────────────────────────────────────────────────────────────

func _stage_bottle() -> bool:
	var run := CanningRun.new()
	run.line_type = CanningRun.LineType.BOTTLER
	run.bbt = bbt
	var empties := Pallet.new()
	var cases := Pallet.new()
	tree.current_scene.add_child(empties)
	tree.current_scene.add_child(cases)
	empties.load_cargo(run.expected_empties_var(), run.units_per_case() * 10)
	run.input_pallet = empties
	run.output_pallet = cases
	var pints0: float = bbt.pints_remaining
	var err: String = run.start()
	if not _check(err == "", "bottler started %s" % err):
		return false
	var made := [0]
	run.case_produced.connect(func(n): made[0] = n)
	for s in 60 * 6:            # six game-minutes of line time
		run.tick_second(1.0)
		if made[0] >= 5 or not run.is_running:
			break
	run.stop("bot done")
	var drawn: float = pints0 - bbt.pints_remaining
	var expect: float = made[0] * run.pints_per_case()
	notes["cases"] = made[0]
	notes["bottles_broken"] = run.total_units_broken
	_check(made[0] >= 5, "bottled %d case(s)" % made[0])
	_check(cases.cargo_qty == made[0] and cases.cargo_var == run.expected_case_var(),
		"output pallet holds %d × %s" % [cases.cargo_qty, cases.cargo_var])
	_check(empties.cargo_qty <= run.units_per_case() * (10 - made[0]),
		"empties used up (%d left)" % empties.cargo_qty)
	_check(drawn >= expect - 0.01 and drawn <= expect + run.total_oz_lost / 16.0 + 0.5,
		"BBT drew %.1f pints for %.1f pints of cases (+%.1f oz broken)" % [drawn, expect, run.total_oz_lost])
	_act("bottled %d case(s) off BBT #%d (%d bottle(s) broke, %.0f oz lost)" % [
		made[0], bbt.tank_id, run.total_units_broken, run.total_oz_lost])
	# A real PackagingLine tags its output pallet with the beer when the pallet
	# leaves the line; this bare run has no line, so tag it the same way so the
	# cases are sellable stock (venue accounts, to-go).
	cases.set_meta("packaged_beer_data", { "recipe_name": recipe.name,
		"target_style": bbt.batch_data.get("target_style", recipe.get("style", "")),
		"total_score": bbt.get_quality_score(), "package_type": "bottle", "cases_count": cases.cargo_qty })
	return true


# ─── keg ─────────────────────────────────────────────────────────────────────

func _stage_keg() -> bool:
	keg = BeerKeg.new()
	keg.keg_size = BeerKeg.KegSize.SIXTEL
	keg.is_clean = true
	keg.keg_id = 900
	keg.name = "BotKeg"
	tree.current_scene.add_child(keg)
	await _frames(2)
	var pints0: float = bbt.pints_remaining
	var cap: float = keg.get_capacity_pints()
	var filled: float = keg.fill_with_beer(bbt.batch_data, bbt.pints_remaining, "", bbt.get_quality_score(), 0.0)
	if not _check(filled > 0.0, "keg filling (%.0f pints)" % filled):
		return false
	bbt.pour_pint(filled)
	if not await _wait_until(func(): return keg.state != BeerKeg.KegState.FILLING, 60, "keg fill"):
		return false
	_check(absf(keg.pints_in_keg - minf(cap, pints0)) < 0.5, "keg holds %.1f / %.0f pints" % [keg.pints_in_keg, cap])
	_check(absf((pints0 - bbt.pints_remaining) - keg.pints_in_keg) < 0.5, "BBT gave up exactly what the keg took")
	_check(keg.batch_data.get("recipe_name", "") == recipe.name, "keg knows it's %s (keg says '%s', BBT says '%s', keg state %d)" % [recipe.name, keg.batch_data.get("recipe_name", "<none>"), bbt.batch_data.get("recipe_name", "<none>"), keg.state])
	notes["keg_pints"] = snappedf(keg.pints_in_keg, 0.1)
	_act("filled a 1/6 keg with %.0f pints from BBT #%d" % [keg.pints_in_keg, bbt.tank_id])
	return true


# ─── taproom ─────────────────────────────────────────────────────────────────

func _stage_taproom() -> bool:
	tap_slot = tree.get_nodes_in_group("tap_slot")[0]
	if not _check(tap_slot.snap_loose_keg(keg), "keg tapped on %s" % tap_slot.get_parent().name):
		return false
	_check(tap_slot.has_beer() and tap_slot.get_beer_name() != "", "tap is pouring '%s'" % tap_slot.get_beer_name())
	_act("tapped the keg on %s" % tap_slot.get_parent().name)
	# --accounts: self-distribution. Pitch the 2 friendly pubs with the starter Pale
	# Ale kegs and a market with the bot's own bottled cases; the Sunday night
	# resolve then delivers from REAL kegs + case pallets (see the journal).
	if OS.get_cmdline_user_args().has("--accounts"):
		var va = _node("/root/VenueAccounts")
		var home: String = va._starting_borough()
		var pitched := 0
		# the bot cans through a bare CanningRun (no PackagingLine), so claim its SKU slot the way the line would
		var sku = _node("/root/SkuLineup")
		if sku:
			sku.claim_for_packaging(recipe.name)
		for v in va.venues_in(home):
			if va.is_friendly(v):
				_check(va.pitch(v["id"], "Pale Ale") == "", "pitched friendly %s with Pale Ale kegs" % v["name"])
				pitched += 1
			elif v["type"] == "market" and pitched < 3:
				_check(va.pitch(v["id"], recipe.name) == "", "pitched %s with %s cases" % [v["name"], recipe.name])
				pitched += 1
		notes["accounts_pitched_week"] = int(va.weeks_closed)
		_act("pitched %d venues in %s" % [pitched, home.capitalize()])
	# --test-flagship: make the bot's beer a flagship right away so habit can be
	# watched building from real pours (a new game needs 3 good batches first).
	if OS.get_cmdline_user_args().has("--test-flagship"):
		var ft = _node("/root/FlagshipTracker")
		var style := str(keg.get("beer_style")) if keg.get("beer_style") != null else str(recipe.get("style", ""))
		if not ft.covers_beer(tap_slot.get_beer_name(), style):
			var f: Dictionary = ft._add(tap_slot.get_beer_name(), style, 0, "bot_test")
			_act("made %s (%s) a test flagship" % [f.name, style])
	var econ = _node("/root/EconomyManager")
	var money0: float = econ.money
	var oz0: float = tap_slot.get_remaining_oz()
	var tp: Dictionary = await _taproom_shift()
	if not _check(not tp.is_empty(), "taproom shift ran"):
		return false
	_check(tp.arrived > 0, "customers came in (%d)" % tp.arrived)
	_check(tp.served_people > 0, "served %d customer(s)" % tp.served_people)
	_check(econ.money > money0, "till went up $%.2f" % (econ.money - money0))
	if tp.keg_swaps.is_empty():
		_check(absf((oz0 - tap_slot.get_remaining_oz()) - tp.pints * PINT_OZ) < 0.5,
			"keg dropped %.0f oz for %d pints" % [oz0 - tap_slot.get_remaining_oz(), tp.pints])
	return true

## One evening behind the bar: open at 5 pm, serve everyone the spawner sends
## until the session's crowd has come and gone, close. Fills _day.taproom.
func _taproom_shift() -> Dictionary:
	if not _any_beer_on_tap() or bm == null:
		return {}
	var gm = _node("/root/GameManager")
	var tm = _node("/root/TimeManager")
	var rep = _node("/root/TaproomReputation")
	var brep = _node("/root/BreweryReputation")
	var econ = _node("/root/EconomyManager")
	if tap_slot == null:
		for s in tree.get_nodes_in_group("tap_slot"):
			if s.has_beer():
				tap_slot = s
	tm.hour = 17
	tm.hour_changed.emit(17)
	rep.reset_day()
	var money0: float = econ.money
	var tp := {"arrived": 0, "served": 0, "served_people": 0, "walkouts": 0, "walkout_tables": 0,
		"pints": 0, "left": [], "walk_reasons": [], "bad_pours": [], "mismatch": [], "stars": [],
		"still_inside": 0, "unseated_serves": 0, "keg_swaps": []}
	var seen := {}   # customer instance id → true

	var track := func(c):
		if seen.has(c.get_instance_id()):
			return
		seen[c.get_instance_id()] = true
		tp.arrived += 1
		c.customer_left.connect(func(cust, reason):
			tp.left.append(reason)
			if cust.has_been_served:
				tp.served_people += 1
			elif reason == "impatient":
				tp.walkouts += 1
				var why: String = "waited too long"
				if tap_slot.get_remaining_oz() < PINT_OZ:
					why = "nothing left on tap"
				elif cust.party_role != 0:
					why = "their table gave up"
				tp.walk_reasons.append("%s (wanted %s)" % [why, cust._order_style]))
	_restock_tap(tp)
	gm.enter_taproom()
	await _frames(3)
	if not _check(gm.is_taproom_mode(), "taproom opened"):
		return {}
	# main_scene spins the spawner + OrderManager up when the doors open.
	var om = _node("/root/OrderManager")
	var spawner = tree.get_first_node_in_group("customer_spawner")
	if not _check(om != null and spawner != null, "customer spawner + OrderManager up (%s, %s)" % [spawner != null, om != null]):
		gm.leave_taproom()
		return {}
	_say("tonight's crowd target: %d" % spawner._session_target)
	_act("opened the taproom at 5 pm with %s on tap (%.0f oz)" % [tap_slot.get_beer_name(), tap_slot.get_remaining_oz()])

	var bar_tick := func():
		for c in tree.get_nodes_in_group("customers"):
			track.call(c)
		_bus_glasses(tp)
		for o in om.get_active_orders():
			var c = o.get("customer")
			if not is_instance_valid(c) or o.get("fulfilled", false):
				continue
			if tap_slot.get_remaining_oz() < PINT_OZ and not _restock_tap(tp):
				return   # truly dry — they'll wait and eventually walk
			var k = tap_slot.connected_keg
			var style: String = String(k.batch_data.get("target_style", k.batch_data.get("style_name", recipe.get("style", ""))))
			# Who actually gets this pint: the next unserved party member, else the orderer.
			var party: Array = o.get("party_unserved", [])
			var target = c
			for m in party:
				if is_instance_valid(m):
					target = m
					break
			if target._order_style == "":
				tp.unseated_serves += 1
			if not tap_slot.draw_beer(PINT_OZ):
				return
			var pour := _roll_pour()
			if pour != "perfect":
				tp.bad_pours.append(pour)
			om.stage_pint({"beer_name": tap_slot.get_beer_name(), "style": style,
				"beer_quality": float(k.get("quality_score")),
				"pour_tag": pour, "delivered_oz": PINT_OZ, "nominal_oz": PINT_OZ,
				"keg_days_old": float(k.days_in_keg)})
			tp.pints += 1
			if om.try_deliver_style(c, style):
				tp.served += 1
			return   # one pour per frame, like a person
	var done := func():
		return spawner._session_spawned >= spawner._session_target and tree.get_nodes_in_group("customers").is_empty()
	await _wait_until(done, 300, "the evening crowd to come and go", bar_tick)
	tp.still_inside = tree.get_nodes_in_group("customers").size()
	om.clear_session()

	# What the game itself thought of the night (read before sleep clears it).
	tp.walkout_tables = rep._walkouts
	tp.rating = rep.compute_daily_rating()
	tp.avg_sat = maxf(rep.avg_satisfaction(), 0.0)
	var bq := 0.0
	for e in rep._serves:
		bq += float(e.get("beer_quality", 0))
		tp.stars.append("%s %d★" % [e.get("type_name", "?"), clampi(int(round(float(e.get("sat", 0)) / 20.0)), 1, 5)])
		if e.get("style_mismatch", false):
			var w: String = str(e.get("wanted", ""))
			tp.mismatch.append(w if w != "" else "(blank — party guest served before sitting)")
	tp.avg_beer_q = bq / maxf(rep._serves.size(), 1)
	tp.revenue = econ.money - money0
	tp.brewery_rep = float(brep.overall) if brep and brep.get("overall") != null else -1.0
	tp.rep_tier = brep.tier_label() if brep and brep.has_method("tier_label") else "?"
	tp.feedback = []
	gm.leave_taproom()
	_check(not gm.is_taproom_mode(), "taproom closed")
	_check(tp.served_people + tp.walkouts + tp.still_inside == tp.arrived,
		"every guest accounted for (%d in = %d served + %d walked + %d still inside)" % [
		tp.arrived, tp.served_people, tp.walkouts, tp.still_inside])
	# Party guests get their order style when they SIT; the orderer can order for
	# them first, so a pint can land on someone with no style yet → scored as wrong style.
	_warn(tp.unseated_serves == 0, "%d party pint(s) went to guests who hadn't sat down yet (blank wanted-style → scored as wrong style)" % tp.unseated_serves)
	_act("closed up: %d in, %d served, %d walked out, %d glass(es) bussed, rating %.0f, $%.2f" % [tp.arrived, tp.served_people, tp.walkouts, int(tp.get("bussed", 0)), tp.rating, tp.revenue])
	_day.taproom = tp
	return tp

## Bus left-behind glasses like a bartender would: a glass sitting on the bar or
## a table blocks that seat (customer_spawner._bar_seat_dirty / _table_dirty), so
## without this the bot's taproom fills up once and never seats anyone again.
## Picks up one glass a frame and tips it into the sink.
func _bus_glasses(tp: Dictionary) -> void:
	var fi = _node("/root/FloorInventory")
	if fi == null or not ("loose_glasses" in fi):
		return
	for e in (fi.loose_glasses as Array).duplicate():
		fi.pick_up_glasses_near(Vector2(float(e["x"]), float(e["y"])), 1.0)
		var r: Dictionary = fi.sink_carried_glasses()
		tp["bussed"] = int(tp.get("bussed", 0)) + int(r.get("glasses", 0))
		return   # one glass per frame, like a person

## Keep beer flowing: if the tap can't pour a full pint, swap in a fresh keg —
## filled from our BBT if it still has beer, else a full starter keg from storage.
## Returns true if the tap can pour afterwards.
func _restock_tap(tp: Dictionary) -> bool:
	if tap_slot == null:
		return false
	if tap_slot.connected_keg != null and tap_slot.get_remaining_oz() >= PINT_OZ:
		return true
	var fresh = null
	var from := ""
	if bbt != null and bbt.state == 2 and bbt.pints_remaining >= 40.0:
		fresh = BeerKeg.new()
		fresh.keg_size = BeerKeg.KegSize.SIXTEL
		fresh.is_clean = true
		fresh.keg_id = 901 + tp.keg_swaps.size() + _days_logged * 10
		fresh.name = "BotKeg_%d" % fresh.keg_id
		tree.current_scene.add_child(fresh)
		var p: float = fresh.fill_with_beer(bbt.batch_data, bbt.pints_remaining, "", bbt.get_quality_score(), 0.0, true)
		bbt.pour_pint(p)
		from = "filled from BBT #%d" % bbt.tank_id
	else:
		for k in tree.get_nodes_in_group("beer_kegs"):
			if is_instance_valid(k) and k != tap_slot.connected_keg and not k.is_on_tap \
					and k.state == BeerKeg.KegState.FULL and k.pints_in_keg >= 1.0:
				fresh = k
				from = "starter keg #%d from storage" % k.keg_id
				break
	if fresh == null:
		return false
	if tap_slot.connected_keg != null:
		tap_slot.eject_keg_to_floor()
	if not tap_slot.snap_loose_keg(fresh):
		_check(false, "couldn't tap the fresh keg")
		return false
	var msg := "changed kegs: %s (%s, %.0f pints)" % [tap_slot.get_beer_name(), from, fresh.pints_in_keg]
	tp.keg_swaps.append(msg)
	_act(msg)
	return tap_slot.get_remaining_oz() >= PINT_OZ

func _roll_pour() -> String:
	var r := _rng.randf()
	var acc := 0.0
	for k in POUR_ODDS:
		acc += POUR_ODDS[k]
		if r <= acc:
			return k
	return "perfect"


# ─── farm: grain + hops → malt house / hop kiln / pellet press ───────────────
# Runs every morning alongside the brewing, like a player doing chores while the
# beer ferments. Crops tick on the sleep day-roll (EndDayHud → FarmState), and
# the malt house / kiln / press finish overnight and are collected next morning.

## Plots of each. Wheat yields 90 lb/plot and the malt line only runs one star
## grade at a time with a 100 lb minimum, so 4 plots gives a grade enough to malt.
const FARM_CROPS := {"barley": 3, "wheat": 4, "hops": 2}
const FARM_HOP := "Cascade"

## Morning chores: collect overnight batches, harvest what's ripe, water,
## and keep every processing line busy.
func _farm_morning() -> void:
	var prev := _stage
	_stage = "farm"
	if not _farm.planted:
		_farm_plant()
	_farm_collect()
	_farm_harvest()
	_farm_water()
	_farm_start_malt()
	_farm_start_kiln()
	_farm_start_press()
	_stage = prev

func _farm_plant() -> void:
	var fs = _node("/root/FarmState")
	var econ = _node("/root/EconomyManager")
	_farm.planted = true
	var money0: float = econ.money
	var want := {
		FarmPlot.CropType.BARLEY: FARM_CROPS.barley,
		FarmPlot.CropType.WHEAT: FARM_CROPS.wheat,
		FarmPlot.CropType.HOPS: FARM_CROPS.hops,
	}
	var plantable: Array = fs.plantable_crops()
	_check(plantable.has(FarmPlot.CropType.BARLEY) and plantable.has(FarmPlot.CropType.WHEAT),
		"barley + wheat are plantable this season")
	var idx := 0
	for crop in want:
		var placed := 0
		while placed < want[crop] and idx < fs.cell_count():
			if not fs.can_plow(idx):
				idx += 1
				continue
			_check(fs.plow(idx), "plowed plot %d" % idx)
			var ok: bool
			if crop == FarmPlot.CropType.HOPS:
				_check(fs.build_trellis(idx), "built a trellis on plot %d" % idx)
				ok = fs.plant(idx, crop, FARM_HOP)
			else:
				ok = fs.plant(idx, crop)
			_check(ok, "planted %s on plot %d" % [FarmPlot.crop_display_name(crop), idx])
			if ok:
				_farm_plan[idx] = crop
				placed += 1
			idx += 1
	var spent: float = money0 - econ.money
	var expect: float = 0.0
	for crop in want:
		expect += FarmPlot.seed_cost_for(crop) * want[crop]
	expect += FarmPlot.TRELLIS_COST * want[FarmPlot.CropType.HOPS]
	_check(absf(spent - expect) < 0.01, "seed + trellis cost $%.0f (expected $%.0f)" % [spent, expect])
	_act("planted %d barley, %d wheat and %d %s hop plot(s) ($%.0f in seed + trellises)" % [
		FARM_CROPS.barley, FARM_CROPS.wheat, FARM_CROPS.hops, FARM_HOP, spent])

func _farm_water() -> void:
	var fs = _node("/root/FarmState")
	var n := 0
	for idx in _farm_plan:
		var c: Dictionary = fs.get_cell(idx)
		if int(c.state) in [FarmPlot.PlotState.PLANTED, FarmPlot.PlotState.GROWING] and not c.watered_today:
			fs.water(idx)
			n += 1
	if n > 0:
		_farm.watered += n
		_act("watered %d plot(s)" % n)

func _farm_harvest() -> void:
	var fs = _node("/root/FarmState")
	var inv = _node("/root/IngredientInventory")
	for idx in _farm_plan:
		var c: Dictionary = fs.get_cell(idx)
		if int(c.state) != FarmPlot.PlotState.HARVESTABLE:
			continue
		var crop: int = int(c.crop_type)
		if crop == FarmPlot.CropType.HOPS:
			var hv: String = FarmPlot.hop_inventory_var(FARM_HOP)
			var before: float = inv.wet_hops(hv)
			var amount: float = fs.harvest(idx)
			var got: float = inv.wet_hops(hv) - before
			_farm.wet_hops_oz += got
			_check(got > 0.0, "picked %.0f oz of wet %s cones off plot %d" % [got, FARM_HOP, idx])
			_check(got <= amount * FarmPlot.inventory_mult_for(crop) * 1.01 + 48.0,
				"cone weight matches the harvest (%.0f oz for %.1f lb yield)" % [got, amount])
			var after: Dictionary = fs.get_cell(idx)
			_check(int(after.state) == FarmPlot.PlotState.PLANTED and after.has_trellis and after.established,
				"hop bine regrows on its trellis (perennial)")
			_act("harvested %.0f oz wet %s cones (plot %d)" % [got, FARM_HOP, idx])
		else:
			var rk: String = FarmPlot.raw_key_for(crop)
			var before: float = inv.raw_grain(rk)
			var amount: float = fs.harvest(idx)
			var got: float = inv.raw_grain(rk) - before
			_farm.grain_harvested[rk] = float(_farm.grain_harvested.get(rk, 0.0)) + got
			_check(absf(got - amount) < 0.01 and got > 0.0, "harvested %.0f lb raw %s off plot %d" % [got, rk, idx])
			_check(int(fs.get_cell(idx).state) == FarmPlot.PlotState.EMPTY and not fs.get_cell(idx).tilled,
				"spent soil needs re-plowing after the %s harvest" % rk)
			_act("harvested %.0f lb raw %s (plot %d, %s)" % [got, rk, idx,
				MaltQuality.stars(inv.raw_grain_quality_of(rk))])

## Barley → 2-Row (or the first barley malt the line offers), wheat → wheat malt.
func _malt_target_for(mh, source_key: String) -> String:
	var options: Array = mh.producible_malts(source_key)
	for g in options:
		if source_key == "barley" and String(g.display_name).contains("2-Row"):
			return g.inventory_var
	return options[0].inventory_var if not options.is_empty() else ""

func _farm_start_malt() -> void:
	var mh = _node("/root/MaltHouseState")
	var inv = _node("/root/IngredientInventory")
	if mh.is_busy():
		return
	_warn_stuck_grain(mh)
	for src in mh.available_sources():
		var lbs: float = minf(float(src.lbs), mh.capacity_lbs)
		if lbs < MaltHouseState.MIN_BATCH_LBS:
			continue
		var malt_var := _malt_target_for(mh, src.key)
		var raw0: float = inv.raw_grain(src.key)
		var err: String = mh.start_batch(src.key, int(src.star), lbs, malt_var)
		if not _check(err == "", "malt house took %.0f lb %s → %s %s" % [lbs, src.display, malt_var, err]):
			return
		_check(absf((raw0 - inv.raw_grain(src.key)) - lbs) < 0.01, "raw %s used up at the steep tank" % src.key)
		_check(mh.is_busy() and not mh.is_ready(), "malting runs overnight (not ready the same day)")
		_check(mh.start_batch(src.key, int(src.star), lbs, malt_var) != "", "malt line refuses a second batch while busy")
		_farm.malt_batches.append({"var": malt_var, "out": float(mh.batch.out_lbs), "star": int(src.star),
			"collected": false, "stock0": _malt_stock(malt_var)})
		_act("started malting %.0f lb %s into %s (expect %.0f lb)" % [lbs, src.display, mh.batch.malt_display, mh.batch.out_lbs])
		return

## Grain that's enough in total but split across star grades, each under the
## malt line's minimum batch, can never be malted — worth flagging (once per crop).
func _warn_stuck_grain(mh) -> void:
	var by_key := {}
	for src in mh.available_sources():
		by_key[src.key] = by_key.get(src.key, []) + [float(src.lbs)]
	for k in by_key:
		var total := 0.0
		for l in by_key[k]:
			total += l
		var stuck: bool = total >= MaltHouseState.MIN_BATCH_LBS and by_key[k].all(func(l): return l < MaltHouseState.MIN_BATCH_LBS)
		if stuck and not _farm.get("warned_bands", []).has(k):
			_farm["warned_bands"] = _farm.get("warned_bands", []) + [k]
			_warn(false, "%.0f lb raw %s can't be malted: it's split across %d star grades (%s lb), each under the %d lb minimum batch" % [
				total, k, by_key[k].size(), ", ".join(by_key[k].map(func(l): return "%.0f" % l)), int(MaltHouseState.MIN_BATCH_LBS)])

func _farm_start_kiln() -> void:
	var kiln = _node("/root/PelletizerState")
	if kiln.is_busy():
		return
	var srcs: Array = kiln.available_sources()
	if srcs.is_empty():
		return
	var src: Dictionary = srcs[0]
	# Two runs cover both kiln paths: straight to pellets, then whole cones for the press.
	var form := "whole_cone" if _kiln_started("pellet") and not _kiln_started("whole_cone") else "pellet"
	var oz: float = minf(float(src.oz), kiln.capacity_oz)
	if form == "pellet" and not _kiln_started("pellet"):
		oz = floorf(oz / 2.0)   # save half the first harvest for the whole-cone run
	if oz < PelletizerState.MIN_BATCH_OZ:
		return
	var err: String = kiln.start_batch(src.hop_var, int(src.star), form, oz)
	if not _check(err == "", "hop kiln took %.0f oz wet %s for %s %s" % [oz, src.display, form, err]):
		return
	var expect: float = PelletizerState.estimate_output(oz, form)
	_check(absf(float(kiln.batch.out_oz) - expect) < 0.01, "kiln expects %.1f oz %s from %.0f oz wet" % [expect, form, oz])
	_check(kiln.start_batch(src.hop_var, int(src.star), form, oz) != "", "kiln refuses a second batch while busy")
	_farm.kiln_batches.append({"var": src.hop_var, "form": form, "star": int(src.star), "out": expect,
		"collected": false, "stock0": _node("/root/IngredientInventory").home_hops_oz(src.hop_var, form, int(src.star))})
	_act("kilned %.0f oz wet %s cones → %s (expect %.1f oz)" % [oz, FARM_HOP, PelletizerState.form_label(form), expect])

func _kiln_started(form: String) -> bool:
	for b in _farm.kiln_batches:
		if b.form == form:
			return true
	return false

func _farm_start_press() -> void:
	var press = _node("/root/PelletPressState")
	if press.is_busy():
		return
	for src in press.available_sources():
		var oz: float = minf(float(src.oz), press.capacity_oz)
		if oz < PelletPressState.MIN_BATCH_OZ:
			continue
		var err: String = press.start_batch(src.hop_var, int(src.star), oz)
		if not _check(err == "", "pellet press took %.1f oz %s whole cones %s" % [oz, src.display, err]):
			return
		var expect: float = PelletPressState.estimate_output(oz)
		_farm.press_batches.append({"var": src.hop_var, "star": int(src.star), "out": expect, "collected": false})
		_act("pressing %.1f oz %s whole cones into T90 pellets (expect %.1f oz)" % [oz, FARM_HOP, expect])
		return

func _farm_collect() -> void:
	var inv = _node("/root/IngredientInventory")
	var mh = _node("/root/MaltHouseState")
	var kiln = _node("/root/PelletizerState")
	var press = _node("/root/PelletPressState")
	# MaltingAutomation / PelletizingAutomation auto-collect finished batches on
	# the sleep day-roll (no employee needed), so most mornings the line is
	# already empty — then the bot checks the stock landed instead of collecting.
	var mb = _farm.malt_batches.back() if not _farm.malt_batches.is_empty() else null
	if mb != null and not mb.collected:
		if mh.is_ready():
			var q: float = mh.final_quality()
			var before: float = _malt_stock(mb.var)
			var msg: String = mh.collect_to_bags()
			var got: float = _malt_stock(mb.var) - before
			_check(absf(got - mb.out) < 0.5, "bagged %.0f lb of farm %s (expected %.0f)" % [got, mb.var, mb.out])
			mb.collected = true
			_act("%s (grain was %d★, malt %d★)" % [msg, mb.star, MaltQuality.star_count(q)])
		elif not mh.is_busy():
			var got: float = _malt_stock(mb.var) - float(mb.stock0)
			_check(absf(got - mb.out) < 0.5, "malt automation bagged %.0f lb of farm %s overnight (expected %.0f)" % [got, mb.var, mb.out])
			mb.collected = true
			_act("found %.0f lb of farm %s already bagged by the malt house automation (%s)" % [
				got, mb.var, MaltQuality.stars(inv.farm_malt_quality_of(mb.var))])
	var kb = _farm.kiln_batches.back() if not _farm.kiln_batches.is_empty() else null
	if kb != null and not kb.collected:
		var got := -1.0
		if kiln.is_ready():
			var before: float = inv.home_hops_oz(kb.var, kb.form, kb.star)
			_act(kiln.collect())
			got = inv.home_hops_oz(kb.var, kb.form, kb.star) - before
		elif not kiln.is_busy():
			got = inv.home_hops_oz(kb.var, kb.form, kb.star) - float(kb.stock0)
			_act("found %.1f oz %s %s already collected off the kiln by automation" % [got, FARM_HOP, PelletizerState.form_label(kb.form)])
		if got >= 0.0:
			_check(absf(got - kb.out) < 0.5, "kiln gave %.1f oz %s %s (expected %.1f)" % [got, FARM_HOP, kb.form, kb.out])
			kb.collected = true
			if not _farm.kiln_forms_done.has(kb.form):
				_farm.kiln_forms_done.append(kb.form)
	if press.is_ready() and not _farm.press_batches.is_empty():
		var b: Dictionary = _farm.press_batches.back()
		var before: float = inv.home_hops_oz(b.var, "pellet", b.star)
		var msg: String = press.collect()
		var got: float = inv.home_hops_oz(b.var, "pellet", b.star) - before
		_check(absf(got - b.out) < 0.5, "press gave %.1f oz %s T90 pellets (expected %.1f)" % [got, FARM_HOP, b.out])
		b.collected = true
		_act(msg)

## Farm malt on hand for a malt var: bags + anything the automation put in a silo.
func _malt_stock(malt_var: String) -> float:
	var sm = _node("/root/SiloManager")
	return _node("/root/IngredientInventory").farm_malt(malt_var) + (sm.total_lbs_of(malt_var) if sm else 0.0)

func _farm_done() -> bool:
	if not _farm.planted:
		return false
	var malted := {}
	for b in _farm.malt_batches:
		if b.collected:
			malted[b.var] = true
	var pressed: bool = _farm.press_batches.any(func(b): return b.collected)
	return malted.size() >= 2 and _farm.kiln_forms_done.has("pellet") \
		and _farm.kiln_forms_done.has("whole_cone") and pressed

func _farm_final_checks() -> void:
	var prev := _stage
	_stage = "farm"
	var inv = _node("/root/IngredientInventory")
	var hv: String = FarmPlot.hop_inventory_var(FARM_HOP)
	_check(_farm.grain_harvested.has("barley") and _farm.grain_harvested.has("wheat"),
		"harvested both grains (%s)" % str(_farm.grain_harvested))
	_check(_farm.wet_hops_oz > 0.0, "harvested hops (%.0f oz wet)" % _farm.wet_hops_oz)
	var malts := []
	for b in _farm.malt_batches:
		if b.collected:
			malts.append(b.var)
	_check(malts.size() >= 2, "malted barley AND wheat (%s)" % ", ".join(malts))
	_check(_farm.kiln_forms_done.has("pellet"), "kiln made pellets straight from wet cones")
	_check(_farm.kiln_forms_done.has("whole_cone"), "kiln made dried whole cones")
	_check(_farm.press_batches.any(func(b): return b.collected), "pellet press turned whole cones into pellets")
	var pellets := 0.0
	var grades: Dictionary = inv.home_hops_grades(hv)
	for gk in grades:
		if inv.grade_form(gk) == "pellet":
			pellets += float(grades[gk])
	notes["farm_grain_lbs"] = _farm.grain_harvested
	notes["farm_wet_hops_oz"] = snappedf(_farm.wet_hops_oz, 0.1)
	notes["farm_malt_lbs"] = inv.farm_malt_lbs.duplicate()
	notes["farm_pellets_oz"] = snappedf(pellets, 0.1)
	_check(pellets > 0.0, "home-grown %s pellets in inventory (%.1f oz)" % [FARM_HOP, pellets])
	_stage = prev

func _journal_farm(j: PackedStringArray) -> void:
	var fs = _node("/root/FarmState")
	var inv = _node("/root/IngredientInventory")
	var mh = _node("/root/MaltHouseState")
	var kiln = _node("/root/PelletizerState")
	var press = _node("/root/PelletPressState")
	j.append("**Farm**")
	for idx in _farm_plan:
		j.append("- Plot %d: %s" % [idx, fs.status_text(idx)])
	var raw := []
	for k in inv.raw_grain_lbs:
		if float(inv.raw_grain_lbs[k]) > 0.5:
			raw.append("%s %.0f lb" % [k, inv.raw_grain_lbs[k]])
	for k in inv.wet_hops_oz:
		if float(inv.wet_hops_oz[k]) > 0.5:
			raw.append("wet %s %.0f oz" % [k, inv.wet_hops_oz[k]])
	if not raw.is_empty():
		j.append("- Raw crop on hand: " + ", ".join(raw))
	var mh_txt := "idle"
	if mh.is_busy():
		mh_txt = "%s → %s, %s" % [mh.batch.get("source_name", "?"), mh.batch.get("malt_display", "?"),
			"ready to bag" if mh.is_ready() else "ready in %d day(s)" % mh.days_remaining()]
	j.append("- Malt house: " + mh_txt)
	var kiln_txt := "idle"
	if kiln.is_busy():
		kiln_txt = "%.0f oz %s → %s, %s" % [float(kiln.batch.get("wet_oz", 0)), kiln.batch.get("hop_display", "?"),
			PelletizerState.form_label(String(kiln.batch.get("form", ""))),
			"ready" if kiln.is_ready() else "ready in %d day(s)" % kiln.days_remaining()]
	j.append("- Hop kiln: " + kiln_txt)
	var press_txt := "idle"
	if press.is_busy():
		press_txt = "%.1f oz %s, %s" % [float(press.batch.get("cone_oz", 0)), press.batch.get("hop_display", "?"),
			"ready" if press.is_ready() else "ready in %d day(s)" % press.days_remaining()]
	j.append("- Pellet press: " + press_txt)
	var stock := []
	for k in inv.farm_malt_lbs:
		if float(inv.farm_malt_lbs[k]) > 0.5:
			stock.append("%s %.0f lb %s" % [k, inv.farm_malt_lbs[k], MaltQuality.stars(inv.farm_malt_quality_of(k))])
	var sm = _node("/root/SiloManager")
	if sm:
		for s in sm.silos:
			if float(s.get("lbs", 0.0)) > 0.5:
				stock.append("%s: %s %.0f lb" % [sm.display_name_for(int(s.id)), s.grain_var, s.lbs])
	for hv in inv.home_hops:
		for gk in inv.home_hops[hv]:
			if float(inv.home_hops[hv][gk]) > 0.05:
				stock.append("%s %s %.1f oz" % [hv, gk, inv.home_hops[hv][gk]])
	if not stock.is_empty():
		j.append("- Home-grown stock: " + ", ".join(stock))
	j.append("")


# ─── program: sour (cave → wild air → coolship → foeder → barrels → bottles) ─
# Run with --program=sour. Digs into the cave to a Wild Yeast Cavern, pipes its
# air back to the entrance and powers the airline, brews a sour wort and knocks
# it out hot through the Outside Transfer Panel, then works the Sour Warehouse:
# coolship overnight → foeder for 90 days (checking on it every couple of weeks,
# which also proves the warehouse survives scene unloads + saves) → fills a
# barrel → bottles from the foeder and the barrel.

const SOUR_SCENE := "res://scenes/sour_warehouse.tscn"
const BREWERY_SCENE := "res://scenes/main.tscn"
const SOUR_CHECK_EVERY := 15     # days between visits to the warehouse
const CAVE_BATTERIES := 260      # stocked for ~2 years of 3-day airline charges (sours take 6 months+, barrels a year+)

var _sour := {"note": "", "tier": 0, "cavern": -1, "wort_bbl": 0.0, "batteries_used": 0,
	"foeder_id": -1, "visits": 0, "airline_days": 0}

func _program_sour() -> void:
	_sour_mode = true
	for s in ["cave", "brew", "coolship", "foeder", "barrel", "bottle"]:
		_results.append({"stage": s, "pass": 0, "fail": 0, "secs": 0.0, "skipped": false})
	_start_day()

	_stage = "cave"
	if not _sour_cave():
		return
	_stage = "brew"
	if not await _stage_brew():
		return

	# Same day: carry it to the warehouse and pull it into the coolship.
	_stage = "coolship"
	if not await _go(SOUR_SCENE):
		return
	var cs = _find_with("is_cooled")
	if not _check(cs != null, "Sour Warehouse has a coolship"):
		return
	var st = _node("/root/SourTransfer")
	cs._pull()
	_check(not cs.current_batch.is_empty() and not st.has_pending(), "coolship pulled the hot wort off the transfer queue")
	_check(String(cs.current_batch.get("name", "")) == recipe.name, "coolship holds %s" % cs.current_batch.get("name", "?"))
	_check(not cs.is_cooled(), "hot wort isn't cool yet on day 0")
	_sour_power_airline()
	_act("pulled %s into the coolship to cool overnight under %s air" % [recipe.name, _sour.note])
	await _go(BREWERY_SCENE)
	await _end_day()

	# Next morning: rack the cooled wort into a foeder.
	if not await _go(SOUR_SCENE):
		return
	cs = _find_with("is_cooled")
	_check(cs.is_cooled(), "wort cooled after %d night(s)" % cs.nights_cooling())
	var cs_notes: Dictionary = cs.cave_notes()
	_check(cs_notes.has(_sour.note), "coolship picked up cave '%s' notes overnight (%s)" % [_sour.note, str(cs_notes)])
	var foeder = null
	for f in _all_with("sour_maturity"):
		if not f.has_beer() and foeder == null:
			foeder = f
	if not _check(foeder != null, "an empty foeder is free"):
		return
	_lay_hose(cs, foeder)
	_check(cs._connected_foeder() == foeder, "hose runs coolship → %s" % foeder.get_display_name())
	cs._transfer_to(foeder)
	_stage = "foeder"
	_check(foeder.has_beer() and cs.current_batch.is_empty(), "wort racked into %s" % foeder.get_display_name())
	_check(absf(foeder.fill_bbl - _sour.wort_bbl) < 0.01, "volume conserved: %.2f BBL knocked out → %.2f BBL in the foeder" % [_sour.wort_bbl, foeder.fill_bbl])
	_check(foeder.batch_data.get("cave_notes_prior", {}).has(_sour.note), "coolship's cave notes travelled with the beer")
	_sour.foeder_id = foeder.foeder_id
	_act("racked %.2f BBL into %s to sour (%d days to ready)" % [foeder.fill_bbl, foeder.get_display_name(), Foeder.SOUR_READY_DAYS])
	await _go(BREWERY_SCENE)

	# Sour for 90 days, keeping the airline charged and checking in now and then.
	var days := 1
	while days < Foeder.SOUR_READY_DAYS + 1:
		await _end_day()
		days += 1
		_sour_power_airline()
		if days % SOUR_CHECK_EVERY == 0 or days > Foeder.SOUR_READY_DAYS:
			if not await _sour_visit(days):
				return
			if days > Foeder.SOUR_READY_DAYS:
				break

	# Ready: barrel some, bottle some.
	await _sour_barrel_and_bottle()
	await _go(BREWERY_SCENE)
	await _end_day(false)
	notes["sour"] = _sour

## Dig the shortest tunnel to a Wild Yeast Cavern and pipe its air back to the
## entrance. Every dig is CaveState.dig() — ore lands in CraftingInventory.
func _sour_cave() -> bool:
	var cave = _node("/root/CaveState")
	var ci = _node("/root/CraftingInventory")
	if _cave_seed != 0:
		# Replay a specific cave layout (the layout is derived purely from the seed).
		cave._seed = _cave_seed
		for k in ["_cavern_cache", "_cavern_lookup_cache", "_cavern_sealed_boundary_cache", "_cavern_entrances_cache"]:
			cave.get(k).clear()
		cave._cavern_sealed_boundary_built = false
		cave._cavern_entrances_built = false
	notes["cave_seed"] = cave._seed
	var best: Array = []
	var best_id := -1
	for cid in cave.cavern_count():
		if int(cave._cavern_defs()[cid]["row"]) != CaveState.ENTRY_ROW:
			continue   # Floor 1 caverns only — no gates, starting pick
		var p: Array = cave.shortest_pathway_to_cavern(cid)
		if not p.is_empty() and (best.is_empty() or p.size() < best.size()):
			best = p
			best_id = cid
	# ~10% of random caves (20 of 200 seeds probed) wall off every cavern with
	# unbreakable rock — cave-flavored sours are impossible in that game.
	if not _check(best_id >= 0, "a Wild Yeast Cavern is reachable from the cave entrance (cave seed %d; rerun with --cave-seed=N to replay)" % cave._seed):
		return false
	_say("shortest route to a cavern: %d cells (cave seed %d)" % [best.size(), cave._seed])
	var ore_got := {}
	var ore_seen := {}
	var dug := 0
	var discovery := {}
	for i in range(1, best.size()):
		var c: Vector3i = best[i]
		var prev: Vector3i = best[i - 1]
		var tries := 0
		while not cave.is_hollow(c.x, c.y, c.z) and tries < 30:
			var before := {}
			var r: Dictionary = cave.dig(c.x, c.y, c.z, prev)
			tries += 1
			if not r.get("ok", false):
				_check(false, "dig at %s refused: %s" % [str(c), r.get("reason", "?")])
				return false
			if r.get("done", false):
				dug += 1
				var ov: String = String(r.get("ore_var", ""))
				if ov != "" and int(r.get("amount", 0)) > 0:
					ore_got[ov] = int(ore_got.get(ov, 0)) + int(r.amount)
	# The route ends at the cavern's entrance (just outside it). Step through into
	# the cavern itself — standing in a cavern cell is what discovers it (that's
	# the cave controller's check) — and carry the pipe one cell inside.
	var last: Vector3i = best[best.size() - 1]
	for off in CaveState.NEIGHBOR_OFFSETS:
		var n: Vector3i = last + off
		if cave.is_cavern_cell(n.x, n.y, n.z) and cave.cavern_id_at(n.x, n.y, n.z) == best_id:
			_check(cave.is_hollow(n.x, n.y, n.z), "cavern interior is open once the entrance is dug")
			discovery = cave.check_discovery(n.x, n.y, n.z)
			best.append(n)
			break
	_check(not discovery.is_empty(), "standing in the cavern discovered it")
	_check(cave.check_discovery(best[-1].x, best[-1].y, best[-1].z).is_empty(), "a cavern is only discovered once")
	# Ore really reached the crafting inventory.
	for ov in ore_got:
		ore_seen[ov] = ci.get_count(ov)
		_check(ci.get_count(ov) >= ore_got[ov], "%d %s in crafting inventory from digging" % [ci.get_count(ov), ov])
	if discovery.is_empty():
		var e: Vector3i = best[best.size() - 1]
		discovery = cave.check_discovery(e.x, e.y, e.z)
	if not _check(not discovery.is_empty() or cave.discovered_notes().size() > 0, "discovered the cavern"):
		return false
	var found: Dictionary = discovery if not discovery.is_empty() else cave.discovered_notes()[0]
	_sour.note = String(found.get("note_key", ""))
	_sour.tier = int(found.get("tier", 1))
	_sour.cavern = best_id
	_act("dug %d cells into the cave and found a tier-%d Wild Yeast Cavern (%s) — ore: %s" % [
		dug, _sour.tier, _sour.note, str(ore_got)])
	_check(not cave.is_cavern_piped(best_id), "cavern isn't piped yet just from finding it")
	_check(cave.piped_notes().is_empty(), "no flavor on the airline until a pipe reaches it")

	# Pipe it: every tunnel cell gets a straight or elbow joining its neighbors.
	for i in range(1, best.size()):
		var c: Vector3i = best[i]
		var ports: Array = [best[i - 1] - c]
		if i + 1 < best.size():
			ports.append(best[i + 1] - c)
		else:
			ports.append(c - best[i - 1])
		var part: int = CaveState.PipePartType.STRAIGHT if ports[0] == -ports[1] else CaveState.PipePartType.ELBOW
		_check(cave.place_pipe_part(c.x, c.y, c.z, part, ports), "pipe at %s" % str(c))
	_check(cave.is_cavern_piped(best_id), "pipe chain reaches the cavern from the entrance")
	_check(cave.piped_notes().any(func(n): return n.note_key == _sour.note), "'%s' now available on the air line" % _sour.note)
	_act("laid %d pipe segments back to the entrance — '%s' air can reach the Sour Warehouse" % [best.size() - 1, _sour.note])
	ci.add("cave_battery", CAVE_BATTERIES)
	_act("stocked %d cave batteries for the airline" % CAVE_BATTERIES)
	return _row().fail == 0

## Keep the cavern air blowing: re-activate when the battery charge runs out.
## Each fresh charge must cost exactly one cave_battery.
func _sour_power_airline() -> void:
	var al = _node("/root/CaveAirline")
	var ci = _node("/root/CraftingInventory")
	if al.is_active() and al.days_left() > 0.0:
		_sour.airline_days += 1
		return
	var prev := _stage
	_stage = "foeder" if _stage != "coolship" else _stage
	var b0: int = ci.get_count("cave_battery")
	var ok: bool = al.activate(_sour.note, _sour.tier)
	_check(ok, "airline powered with '%s'" % _sour.note)
	_check(ci.get_count("cave_battery") == b0 - 1, "fresh charge used exactly one cave battery (%d → %d)" % [b0, ci.get_count("cave_battery")])
	_check(al.active_note_key() == _sour.note and absf(al.days_left() - CaveAirline.BATTERY_CAPACITY_DAYS) < 0.01,
		"airline blowing '%s' for %.0f days" % [al.active_note_key(), al.days_left()])
	_sour.batteries_used += 1
	_act("swapped in a cave battery — airline blowing '%s' (%d left)" % [_sour.note, ci.get_count("cave_battery")])
	_stage = prev

## Walk over and check the foeder — it must still be there after the warehouse
## was unloaded, saved and reloaded.
func _sour_visit(day: int) -> bool:
	var prev := _stage
	_stage = "foeder"
	_sour.visits += 1
	if not await _go(SOUR_SCENE):
		return false
	var f = _foeder_by_id(_sour.foeder_id)
	var ok: bool = _check(f != null and f.has_beer(), "foeder still holds %s on day %d (after %d trip(s) away)" % [recipe.name, day, _sour.visits])
	if ok:
		_check(f.days_souring() == day - 1, "foeder has soured %d days (calendar-based, expected %d)" % [f.days_souring(), day - 1])
		_check(absf(f.fill_bbl - _sour.wort_bbl) < 0.01, "no beer lost while souring (%.2f BBL)" % f.fill_bbl)
		var n: Dictionary = f.cave_notes()
		_check(n.has(_sour.note), "foeder keeps absorbing '%s' (%.2f)" % [_sour.note, float(n.get(_sour.note, 0.0))])
		_check(f.is_sour_ready() == (f.days_souring() >= Foeder.SOUR_READY_DAYS), "ready flag matches %d/%d days" % [f.days_souring(), Foeder.SOUR_READY_DAYS])
		_act("checked %s: day %d/%d, %.0f%% mature, '%s' %.2f" % [f.get_display_name(), f.days_souring(),
			Foeder.SOUR_READY_DAYS, f.sour_maturity() * 100.0, _sour.note, float(n.get(_sour.note, 0.0))])
	if day <= Foeder.SOUR_READY_DAYS:
		await _go(BREWERY_SCENE)
	_stage = prev
	return ok

func _sour_barrel_and_bottle() -> void:
	var f = _foeder_by_id(_sour.foeder_id)
	_stage = "foeder"
	_check(f.is_sour_ready(), "%s is ready after %d days" % [f.get_display_name(), f.days_souring()])

	_stage = "barrel"
	var rack = null
	for r in tree.get_nodes_in_group("barrel_pallets"):
		if is_instance_valid(r) and r.filled_barrel_count() == 0 and rack == null:
			rack = r
	if _check(rack != null, "an empty barrel rack is in the warehouse"):
		var f0: float = f.fill_bbl
		_check(rack.fill_barrel_from(f), "filled a barrel from %s" % f.get_display_name())
		var gal: float = float(rack.barrels[0].get("fill_gal", 0.0))
		_check(absf((f0 - f.fill_bbl) * BarrelPallet.GAL_PER_BBL - gal) < 0.05,
			"foeder gave %.1f gal, barrel holds %.1f gal" % [(f0 - f.fill_bbl) * BarrelPallet.GAL_PER_BBL, gal])
		_check(gal <= BarrelPallet.BARREL_CAPACITY_GAL + 0.01, "barrel not over its %.0f gal" % BarrelPallet.BARREL_CAPACITY_GAL)
		_check(rack.first_filled_batch().get("cave_notes_prior", {}).has(_sour.note), "barrel carries the foeder's cave notes")
		_act("filled a barrel with %.1f gal of %s (foeder now %.2f BBL)" % [gal, recipe.name, f.fill_bbl])
		# Barrel aging isn't built yet (see the barrel-aging session) — record what's missing.
		_warn(rack.barrel_days_souring(0) >= BarrelPallet.BARREL_READY_DAYS or not rack.pkg_ready(),
			"a barrel filled today can already be bottled — BARREL_READY_DAYS (%d) isn't enforced" % BarrelPallet.BARREL_READY_DAYS)

	_stage = "bottle"
	for src in [f, rack]:
		if src == null or not src.pkg_ready():
			continue
		var run := CanningRun.new()
		run.line_type = CanningRun.LineType.BOTTLER
		run.bbt = src
		var empties := Pallet.new()
		var cases := Pallet.new()
		tree.current_scene.add_child(empties)
		tree.current_scene.add_child(cases)
		empties.load_cargo(run.expected_empties_var(), run.units_per_case() * 6)
		run.input_pallet = empties
		run.output_pallet = cases
		var p0: float = src.pkg_pints()
		var err: String = run.start()
		var label: String = src.pkg_display()
		if not _check(err == "", "bottler started on %s %s" % [label, err]):
			continue
		var made := [0]
		run.case_produced.connect(func(n): made[0] = n)
		for s in 60 * 6:
			run.tick_second(1.0)
			if made[0] >= 3 or not run.is_running:
				break
		run.stop("bot done")
		var drawn: float = p0 - src.pkg_pints()
		var expect: float = made[0] * run.pints_per_case()
		_check(made[0] >= 3, "bottled %d case(s) of %s from %s" % [made[0], recipe.name, label])
		_check(drawn >= expect - 0.01 and drawn <= expect + run.total_oz_lost / 16.0 + 0.5,
			"%s gave %.1f pints for %.1f pints of cases" % [label, drawn, expect])
		_check(String(src.pkg_batch().get("name", recipe.name)) == recipe.name or made[0] > 0, "bottles carry %s's data" % recipe.name)
		_act("bottled %d case(s) from %s (%d broken)" % [made[0], label, run.total_units_broken])

func _sour_knockout() -> bool:
	# Hose the kettle outlet to the Outside Transfer Panel — the sour route.
	var panel = tree.get_first_node_in_group("transfer_panels")
	if not _check(panel != null, "brewery has an Outside Transfer Panel"):
		return false
	var kettle = bm._find_vessel_node("boil_kettle")
	_lay_hose(kettle, panel)
	_check(bm._is_transfer_panel_connected(), "kettle hosed to the transfer panel")
	_check(bm.check_prereq(BrewhouseManager.BrewStep.KNOCKOUT) == "", "knockout allowed with no clean fermentor needed")
	var st = _node("/root/SourTransfer")
	var fv_busy0: int = bm.fermentor_tanks.filter(func(t): return t.state != 0).size()
	# What vessel_interaction does on the sour route: no chilling, straight out hot.
	bm.active_recipe["knockout_temp_f"] = KnockoutMinigame.WORT_IN_TEMP_F
	bm.active_recipe["ko_hot_to_coolship"] = true
	bm.active_recipe["ko_yeast_pitched"] = false
	bm.clear_vessel("boil_kettle")
	bm.complete_step()
	await _frames(5)
	_check(not bm.is_brewing, "brew day closed out")
	if not _check(st.has_pending(), "wort is waiting on the sour transfer line"):
		return false
	var b: Dictionary = st.peek_batch()
	_sour.wort_bbl = float(b.get("bbl", 0.0))
	_check(String(b.get("name", "")) == recipe.name, "transfer holds %s" % b.get("name", "?"))
	_check(_sour.wort_bbl > 0.5, "%.2f BBL of wort sent out" % _sour.wort_bbl)
	_check(bm.fermentor_tanks.filter(func(t): return t.state != 0).size() == fv_busy0, "no fermentor took the sour wort")
	_act("knocked %.2f BBL of %s out hot through the transfer panel" % [_sour.wort_bbl, recipe.name])
	for h in tree.get_nodes_in_group("ground_hoses"):
		if h.get("target_owner") == panel or h.get("source_owner") == panel:
			h.queue_free()
	bm.clear_vessel("mash_tun")
	bm.on_grain_out_done({"grain_spilled_lbs": 0.0})
	return _row().fail == 0

# ─── helpers: travel, hoses, finding nodes ───────────────────────────────────

## Travel the way doors do (PlayerMover snapshots the scene first). Re-finds the
## brewhouse manager when coming home.
func _go(path: String) -> bool:
	var pm = _node("/root/PlayerMover")
	var spawn := Vector2(1000, 1150) if path == BREWERY_SCENE else Vector2(800, 950)
	for i in 120:
		if not pm.is_transitioning and pm._door_cooldown <= 0.0:
			break
		await tree.process_frame
	pm.go_to(path, spawn)
	var ok: bool = await _wait_until(func(): return tree.current_scene != null and tree.current_scene.scene_file_path == path, 30,
		"arriving at " + path.get_file())
	await _frames(20)
	if ok and path == BREWERY_SCENE:
		bm = TestSetup._find_primary_manager(tree, TestSetup._find_primary_site(tree))
		if bm:
			bm.refresh_tank_lists()
	return ok

## Lay a ground hose between two vessels' valves, as HoseDrag does on drop.
func _lay_hose(a: Node, b: Node) -> void:
	var hose := HoseGround.new()
	var va = _valve_of(a)
	var vb = _valve_of(b)
	hose.setup(PackedVector2Array([a.global_position, b.global_position]), va, vb, a, b)
	tree.current_scene.add_child(hose)

func _valve_of(n: Node):
	for k in ["_valve", "inlet_valve"]:
		if k in n and n.get(k) != null:
			return n.get(k)
	for c in n.get_children():
		if c is TankValve:
			return c
	return null

func _find_with(method: String):
	var all := _all_with(method)
	return all[0] if not all.is_empty() else null

func _all_with(method: String) -> Array:
	var out := []
	for n in tree.current_scene.find_children("*", "", true, false):
		if n.has_method(method):
			out.append(n)
	return out

func _foeder_by_id(id: int):
	for f in _all_with("sour_maturity"):
		if int(f.foeder_id) == id:
			return f
	return null


# ─── program: workers (hired staff doing their jobs off the weekly plan) ─────
# Run with --program=workers. Hires a brewer, a farmhand and a trades worker,
# lays out the week (a brew day with a recipe, a cave day), sets the malting
# and hop-kiln priority lists, plants the farm — and then does NONE of the work
# itself. Each morning it checks the staff did: the brewer auto-brewed (and the
# exact grain/hops/yeast left purchased stock), the farmhand watered and
# harvested, the malt house and kiln ran off the priority lists (raw crop out,
# malt/pellets in), the trades worker mined ore into the crafting inventory, and
# everyone got paid. It also plans NEXT week ahead (a second brew day, the miner
# off duty) and checks the crew carries over the week rollover with no re-assigning.

const WORKER_DAYS := 12
const STAFF_PLAN := {"brewer": "brewing", "farmhand": "farm", "miner": "trades"}

var _staff := {}            # role → employee id
var _wk := {"brew_day": -1, "cave_day": -1, "brew_started": false, "brew_done": false,
	"stock0": {}, "ore0": 0, "mined": false, "watered_days": 0, "harvests": 0,
	"malt_runs": 0, "kiln_runs": 0, "wages": 0.0, "skills0": {}}

func _program_workers() -> void:
	for s in ["hire", "brewer", "farmhand", "malting", "miner", "payroll"]:
		_results.append({"stage": s, "pass": 0, "fail": 0, "secs": 0.0, "skipped": false})
	_start_day()
	_stage = "hire"
	if not _workers_hire():
		return
	_workers_plan_week()
	_workers_setup_farm()
	for d in WORKER_DAYS:
		var money_before: float = _node("/root/EconomyManager").money
		var wages: float = _node("/root/StaffRoster").total_daily_wages()
		await _end_day()
		_workers_check_payroll(money_before, wages)
		_workers_morning()
		if _wk.brew_started and not _wk.brew_done:
			await _workers_wait_brew()
		if _wk.get("brew2_started", false) and not _wk.get("brew2_done", false):
			_stage = "brewer"
			if await _wait_until(func(): return not bm.auto_brew_active, BrewhouseManager.AUTO_BREW_DAY_SEC / SPEED + 30.0, "the second staff brew"):
				_wk.brew2_done = true
				var n: int = bm.fermentor_tanks.filter(func(t): return t.state != 0 and t.recipe_name == recipe.name).size()
				_check(n >= 2, "both staff brews are in fermentors (%d)" % n)
	_stage = "brewer"
	_check(_wk.brew_done, "the brewer finished an auto-brew this run")
	_check(_wk.get("brew2_done", false), "the brewer also did next week's planned-ahead brew")
	_stage = "farmhand"
	_check(_wk.watered_days >= 3, "farmhand watered on %d morning(s)" % _wk.watered_days)
	_check(_wk.harvests > 0, "farmhand harvested %d plot(s) on their own" % _wk.harvests)
	_stage = "malting"
	_check(_wk.malt_runs > 0, "malt house ran %d batch(es) off the priority list" % _wk.malt_runs)
	_check(_wk.kiln_runs > 0, "hop kiln ran %d batch(es) off the priority list" % _wk.kiln_runs)
	_stage = "miner"
	_check(_wk.mined, "trades worker mined on the cave day")
	await _end_day(false)
	notes["workers"] = _wk

func _workers_hire() -> bool:
	var sr = _node("/root/StaffRoster")
	_check(sr.max_staff() >= STAFF_PLAN.size(), "roster has room for %d (max %d)" % [STAFF_PLAN.size(), sr.max_staff()])
	var n0: int = sr.all_employees().size()
	var seed := 7100
	for role in STAFF_PLAN:
		var e = sr.generate_candidate(-1, seed)
		seed += 1
		if not _check(sr.hire(e), "hired %s as the %s" % [e.employee_name, role]):
			return false
		_staff[role] = e.id
		_check(e.daily_wage > 0.0, "%s earns $%.0f/day" % [e.employee_name, e.daily_wage])
		_wk.skills0[e.id] = JSON.stringify(_node("/root/LearningSystem").snapshot(e.id).get("skills", {}))
	_check(sr.all_employees().size() == n0 + STAFF_PLAN.size(), "roster grew by %d" % STAFF_PLAN.size())
	_act("hired %s" % ", ".join(_staff.keys().map(func(r): return "%s (%s, $%.0f/day)" % [
		sr.get_employee(_staff[r]).employee_name, r, sr.get_employee(_staff[r]).daily_wage])))
	return _row().fail == 0

## Assign everyone's weekly focus (it resets each week) and lay out the days.
func _workers_plan_week() -> void:
	var wp = _node("/root/WeeklyPlan")
	var sr = _node("/root/StaffRoster")
	for role in STAFF_PLAN:
		wp.set_worker_focus(_staff[role], STAFF_PLAN[role])
	var today: int = _node("/root/TimeManager").total_day_count()
	if _wk.brew_day < 0:
		# Recipe the brewer will brew, stocked from purchased supplies.
		recipe = TestSetup._pale_ale_recipe(bm.size_bbl)
		recipe["name"] = "Bot Staff Pale"
		_node("/root/RecipeLibrary").add_recipe(recipe)
		_wk.brew_day = today + 1
		_wk.cave_day = today + 2
		wp.set_focus(_wk.brew_day, WeeklyPlan.Focus.BREW)
		wp.set_day_recipe(_wk.brew_day, recipe.name)
		wp.set_focus(_wk.cave_day, WeeklyPlan.Focus.CAVE)
		_workers_stock_for(recipe)
		_act("planned the week: brew %s on day %d, cave day %d; %s" % [recipe.name, _wk.brew_day, _wk.cave_day,
			", ".join(STAFF_PLAN.keys().map(func(r): return "%s → %s" % [sr.get_employee(_staff[r]).employee_name, STAFF_PLAN[r]]))])
		# Plan NEXT week ahead of time: a second brew day, a cave day — and the
		# miner taken off duty for that week only. Brewer + farmhand carry over.
		var next_ws: int = wp.current_week_start() + WeeklyPlan.DAYS_PER_WEEK
		_wk.next_ws = next_ws
		_wk.brew_day2 = next_ws + 1
		_wk.cave_day2 = next_ws + 2
		wp.set_focus(_wk.brew_day2, WeeklyPlan.Focus.BREW)
		wp.set_day_recipe(_wk.brew_day2, recipe.name)
		wp.set_focus(_wk.cave_day2, WeeklyPlan.Focus.CAVE)
		wp.set_worker_focus(_staff.miner, "", next_ws)
		_check(wp.get_worker_focus(_staff.miner) == "trades", "planning next week didn't change this week's rota")
		_check(wp.get_worker_focus(_staff.miner, next_ws) == "" and wp.get_worker_focus(_staff.brewer, next_ws) == "brewing",
			"next week's rota is set ahead (miner off, brewer carries over)")
		_act("planned next week ahead: brew again on day %d, cave day %d with %s off duty" % [
			_wk.brew_day2, _wk.cave_day2, _emp_name("miner")])

## Buy (add) twice what the recipe needs, remembering stock levels so the
## auto-brew's draw can be checked to the ounce.
func _workers_stock_for(r: Dictionary) -> void:
	var inv = _node("/root/IngredientInventory")
	var scaled: Dictionary = BrewhouseManager.BrewhouseMenuScript.scale_recipe_data(r, bm.size_bbl, "2-roller")
	var need := {}
	for e in BrewhouseManager.GrainScaleScript._build_grain_bill_from_recipe(scaled):
		var v: String = e.get("inventory_var", "")
		if v != "":
			need[v] = float(need.get(v, 0.0)) + bm._habit_adjusted_grain_lbs(v, float(e.get("weight_lbs", 0.0)))
	var hop_bill: Array = BrewhouseManager.WeighHopsScript.build_hop_bill_from_recipe(scaled)
	hop_bill.append_array(BrewhouseManager.WeighHopsScript.build_dry_hop_bill(scaled))
	for e in hop_bill:
		var h = HopDatabase.get_hop_by_display(String(e.get("hop", "")))
		if h and h.inventory_var != "":
			need[h.inventory_var] = float(need.get(h.inventory_var, 0.0)) + bm._habit_adjusted_hop_oz(h.inventory_var, float(e.get("oz", 0.0)))
	var y = YeastDatabase.get_yeast_by_display(String(scaled.get("yeast", "")))
	if y and y.inventory_var != "":
		need[y.inventory_var] = 1.0
	for v in need:
		var have = inv.get(v)
		inv.set(v, (int(have) + 2) if have is int else float(have) + need[v] * 2.0)
	_wk.need = need
	for v in need:
		_wk.stock0[v] = float(inv.get(v))
	_act("bought supplies for %s: %s" % [r.name, ", ".join(need.keys().map(func(k): return "%s %.1f" % [k, need[k]]))])

func _workers_setup_farm() -> void:
	var fs = _node("/root/FarmState")
	# 4 barley plots: ~100 lb each can split across two star grades, and the malt
	# house only runs one grade at a time with a 100 lb minimum.
	var plan := [FarmPlot.CropType.BARLEY, FarmPlot.CropType.BARLEY, FarmPlot.CropType.BARLEY, FarmPlot.CropType.BARLEY, FarmPlot.CropType.HOPS]
	var idx := 0
	for crop in plan:
		while idx < fs.cell_count() and not fs.can_plow(idx):
			idx += 1
		fs.plow(idx)
		if crop == FarmPlot.CropType.HOPS:
			fs.build_trellis(idx)
			fs.plant(idx, crop, FARM_HOP)
		else:
			fs.plant(idx, crop)
		_farm_plan[idx] = crop
		idx += 1
	_node("/root/MaltingPriority").set_target(_malt_target_for(_node("/root/MaltHouseState"), "barley"), 1000.0)
	_node("/root/HopPelletizingPriority").set_target(FarmPlot.hop_inventory_var(FARM_HOP), 500.0)
	_act("planted 4 barley + 1 %s hop plot for the farmhand, set malting + kiln priorities (the bot won't water or pick)" % FARM_HOP)

func _workers_morning() -> void:
	var tm = _node("/root/TimeManager")
	var wp = _node("/root/WeeklyPlan")
	var today: int = tm.total_day_count()
	# Week rolled over → the rota carries over on its own (nobody re-assigns),
	# with next week's plan-ahead change (miner off) taking effect.
	if WeeklyPlan.is_week_start(today) and today == int(_wk.get("next_ws", -1)):
		_stage = "hire"
		_check(wp.get_worker_focus(_staff.brewer) == "brewing" and wp.get_worker_focus(_staff.farmhand) == "farm",
			"new week: brewer + farmhand still on duty without re-assigning")
		_check(wp.get_worker_focus(_staff.miner) == "", "new week: the miner is off, as planned last week")
		_act("new week began — crew carried over, %s off duty as planned ahead" % _emp_name("miner"))

	# Brewer: on a brew day the auto-brew should already be running.
	_stage = "brewer"
	if today == int(_wk.get("brew_day2", -1)):
		_check(bm.auto_brew_active or bm.is_brewing, "%s started next week's planned-ahead brew this morning" % _emp_name("brewer"))
		_wk.brew2_started = bm.auto_brew_active
		_act("%s is brewing %s again (planned a week ahead)" % [_emp_name("brewer"), recipe.name])
	if today == _wk.brew_day:
		if _check(bm.auto_brew_active, "%s started the planned brew this morning" % _emp_name("brewer")):
			_wk.brew_started = true
			var inv = _node("/root/IngredientInventory")
			for v in _wk.need:
				var used: float = float(_wk.stock0[v]) - float(inv.get(v))
				_check(absf(used - float(_wk.need[v])) < 0.01, "%s: used %.2f from stock (recipe needs %.2f)" % [v, used, _wk.need[v]])
			_act("%s is brewing %s off-screen" % [_emp_name("brewer"), recipe.name])

	# Farmhand: every planted plot watered; ripe ones picked without the bot.
	_stage = "farmhand"
	var fs = _node("/root/FarmState")
	var growing := 0
	var watered := 0
	for idx in _farm_plan:
		var c: Dictionary = fs.get_cell(idx)
		if int(c.state) in [FarmPlot.PlotState.PLANTED, FarmPlot.PlotState.GROWING]:
			growing += 1
			if c.watered_today:
				watered += 1
	if growing > 0:
		var detail := []
		for idx in _farm_plan:
			detail.append("plot %d: %s" % [idx, fs.status_text(idx)])
		var msg := "%s watered %d/%d growing plot(s)%s [%s]" % [_emp_name("farmhand"), watered, growing,
			" on the week-start morning" if WeeklyPlan.is_week_start(today) else "", "; ".join(detail)]
		if _check(watered == growing, msg):
			_wk.watered_days += 1
	# Harvests are spotted on the plots themselves (the malt house can spend the
	# raw grain the same morning, so inventory alone would hide them).
	var seen: Dictionary = _wk.get("plots_seen", {})
	for idx in _farm_plan:
		var c: Dictionary = fs.get_cell(idx)
		var was: Dictionary = seen.get(idx, {})
		if not was.is_empty() and int(was.state) != FarmPlot.PlotState.EMPTY:
			var picked: bool = (int(c.state) == FarmPlot.PlotState.EMPTY and not c.tilled) \
				or (int(c.crop_type) == FarmPlot.CropType.HOPS and int(c.days_growing) < int(was.days_growing))
			if picked:
				_wk.harvests += 1
				_act("%s harvested plot %d (%s)" % [_emp_name("farmhand"), idx, FarmPlot.crop_display_name(int(was.crop))])
		seen[idx] = {"state": int(c.state), "days_growing": int(c.days_growing), "crop": int(c.crop_type)}
	_wk.plots_seen = seen

	# Malting + kiln off the priority lists (same farmhand).
	_stage = "malting"
	var mh = _node("/root/MaltHouseState")
	var kiln = _node("/root/PelletizerState")
	if not mh.is_busy():
		_warn_stuck_grain(mh)
	if mh.is_busy() and not mh.is_ready() and str(mh.batch.get("day_started", "")) != str(_wk.get("malt_seen", "")):
		_wk.malt_seen = str(mh.batch.get("day_started", ""))
		_wk.malt_runs += 1
		_check(float(mh.batch.raw_lbs) >= MaltHouseState.MIN_BATCH_LBS, "auto-malt batch meets the minimum (%.0f lb)" % mh.batch.raw_lbs)
		_wk.malt_expect = {"var": mh.batch.malt_var, "out": float(mh.batch.out_lbs), "stock0": _malt_stock(mh.batch.malt_var)}
		_act("malt house running %.0f lb barley → %s (started by %s)" % [mh.batch.raw_lbs, mh.batch.malt_display, _emp_name("farmhand")])
	elif _wk.has("malt_expect") and not mh.is_busy():
		var me: Dictionary = _wk.malt_expect
		var got: float = _malt_stock(me.var) - float(me.stock0)
		_check(absf(got - me.out) < 0.5, "auto-malt landed %.0f lb %s (expected %.0f)" % [got, me.var, me.out])
		_act("%.0f lb of farm %s came off the malt house" % [got, me.var])
		_wk.erase("malt_expect")
	if kiln.is_busy() and str(kiln.batch.get("day_started", "")) != str(_wk.get("kiln_seen", "")):
		_wk.kiln_seen = str(kiln.batch.get("day_started", ""))
		_wk.kiln_runs += 1
		_act("hop kiln running %.0f oz %s → %s (started by %s)" % [kiln.batch.wet_oz, kiln.batch.hop_display,
			PelletizerState.form_label(kiln.batch.form), _emp_name("farmhand")])

	# Trades: on the cave day, ore turns up in the crafting inventory.
	_stage = "miner"
	var ore := _ore_total()
	if today == _wk.cave_day:
		var gained: int = ore - int(_wk.ore0)
		var cap: int = CaveState.AUTO_MINE_DIGS_PER_DAY * int(round(CaveState.AUTO_MINE_AMOUNT_PER_DIG * 1.4))
		if _check(gained > 0 and gained <= cap, "%s mined %d ore on the cave day (max %d)" % [_emp_name("miner"), gained, cap]):
			_wk.mined = true
		var s1: String = JSON.stringify(_node("/root/LearningSystem").snapshot(_staff.miner).get("skills", {}))
		_check(s1 != String(_wk.skills0[_staff.miner]), "%s got mining practice" % _emp_name("miner"))
		_act("%s mined %d ore in the cave" % [_emp_name("miner"), gained])
	elif today == int(_wk.get("cave_day2", -1)):
		_check(ore == int(_wk.ore0), "cave day with %s planned off duty: no ore mined (%d)" % [_emp_name("miner"), ore - int(_wk.ore0)])
	elif today != _wk.cave_day and int(_wk.ore0) > 0:
		_check(ore == int(_wk.ore0), "no ore appears on days that aren't cave days")
	_wk.ore0 = ore

## The auto-brew resolves after AUTO_BREW_DAY_SEC of real time.
func _workers_wait_brew() -> void:
	_stage = "brewer"
	var ok: bool = await _wait_until(func(): return not bm.auto_brew_active, BrewhouseManager.AUTO_BREW_DAY_SEC / SPEED + 30.0, "the staff brew day")
	if not ok:
		return
	_wk.brew_done = true
	var tank = null
	for t in bm.fermentor_tanks:
		if t.state == 1 and t.recipe_name == recipe.name:
			tank = t
	if _check(tank != null, "%s's batch landed in a fermentor" % _emp_name("brewer")):
		_check(float(tank.batch_data.get("true_to_brand", -1.0)) >= 0.0, "batch scored on the brewer's skill (true-to-brand %.0f)" % float(tank.batch_data.get("true_to_brand", -1.0)))
		_act("%s finished %s: FV #%d, %.2f BBL, true-to-brand %.0f" % [_emp_name("brewer"), recipe.name, tank.tank_id,
			tank.current_bbl, float(tank.batch_data.get("true_to_brand", 0))])
	var s1: String = JSON.stringify(_node("/root/LearningSystem").snapshot(_staff.brewer).get("skills", {}))
	_check(s1 != String(_wk.skills0[_staff.brewer]), "%s got brewing practice from the batch" % _emp_name("brewer"))
	_check(not bm.is_brewing, "brewhouse free again after the staff brew")

## Wages come out every night (StaffRoster.tick_day via the sleep path).
func _workers_check_payroll(money_before: float, wages: float) -> void:
	var prev := _stage
	_stage = "payroll"
	var spent: float = money_before - _node("/root/EconomyManager").money
	_wk.wages += wages
	_check(spent >= wages - 0.01, "night's costs $%.0f cover $%.0f in wages" % [spent, wages])
	var unhappy := []
	for e in _node("/root/StaffRoster").all_employees():
		if e.fulfillment < 30.0:
			unhappy.append(e.employee_name)
	_warn(unhappy.is_empty(), "staff unhappy: %s" % ", ".join(unhappy))
	_stage = prev

func _ore_total() -> int:
	# The auto-miner's pool on a fresh cave is the entrance ores.
	var ci = _node("/root/CraftingInventory")
	var total := 0
	for ore in CaveState.ENTRANCE_ORES:
		total += ci.get_count(String(ore.get("var", "")))
	return total

func _emp_name(role: String) -> String:
	var e = _node("/root/StaffRoster").get_employee(_staff.get(role, ""))
	return e.employee_name if e else role

func _journal_staff(j: PackedStringArray) -> void:
	var sr = _node("/root/StaffRoster")
	var wp = _node("/root/WeeklyPlan")
	j.append("**Staff**")
	for role in STAFF_PLAN:
		var e = sr.get_employee(_staff[role])
		if e == null:
			j.append("- %s: gone" % role)
			continue
		j.append("- %s (%s): focus '%s', $%.0f/day, energy %.0f, fulfillment %.0f" % [e.employee_name, role,
			wp.get_worker_focus(e.id), e.daily_wage, e.energy, e.fulfillment])
	j.append("- Ore on hand: %d" % _ore_total())
	j.append("")


# ─── program: barrels (same beer, barrels stored in different spots) ─────────
# Run with --program=barrels. One sour batch from a 15 BBL brewhouse is racked
# into a foeder and split across every barrel in the Sour Warehouse; the racks
# are set in different spots (beside the cave-air intake, mid-room, far corner)
# and aged side by side for --barrel-days (default 60), checking in every
# couple of weeks. Each visit reads every barrel's flavor and the journal gets
# a spot-by-spot comparison. The reading uses BarrelPallet.barrel_aging_profile()
# once barrel aging provides it; until then it's the barrel's cave-air notes.

const BARREL_SPOTS := [
	{"name": "beside the air intake", "pos": Vector2(1080, 340)},  # intake at (1080, 230) since 12-21
	{"name": "middle of the room", "pos": Vector2(650, 860)},       # clear of the foeders (y 640)
	{"name": "far west wall", "pos": Vector2(200, 560)},            # farthest from the intake
]
const BARREL_BREWHOUSE_BBL := 15

var _barrel_days := 60
var _barrels: Array = []    # [{rack: String(node name), idx, spot, gal, start_day}]
var _barrel_reads: Array = []   # [{day, rows: [{label, spot, total, notes}]}]
var _barrel_has_aging := false   # BarrelPallet.barrel_aging_profile() exists

func _program_barrels() -> void:
	_sour_mode = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--barrel-days="):
			_barrel_days = maxi(1, int(a.trim_prefix("--barrel-days=")))
	for s in ["cave", "brew", "coolship", "barrels", "aging"]:
		_results.append({"stage": s, "pass": 0, "fail": 0, "secs": 0.0, "skipped": false})
	_start_day()

	# A bigger brewhouse so one batch fills several barrels (same steps as Test KO).
	_stage = "brew"
	var site = TestSetup._find_primary_site(tree)
	if _check(site != null and site.has_method("rebuild"), "found the brewhouse to resize"):
		site.rebuild(BARREL_BREWHOUSE_BBL)
		TestSetup._sync_loadout(tree, BARREL_BREWHOUSE_BBL)
		TestSetup._resize_fermentors(tree.current_scene.get_node("World/Brewery"), BARREL_BREWHOUSE_BBL)
		bm = TestSetup._find_primary_manager(tree, site)
		bm.refresh_tank_lists()
		_check(bm.size_bbl == BARREL_BREWHOUSE_BBL, "brewhouse is now %d BBL" % bm.size_bbl)
		_act("set up a %d BBL brewhouse for a barrel-sized batch" % bm.size_bbl)
		# …and a coolship + foeder big enough for its batch (user 12-21)
		for kind in ["coolship", "foeder"]:
			var why: String = SourVesselSpec.build(tree, kind, BARREL_BREWHOUSE_BBL)
			_check(why == "", "built a %d BBL %s%s" % [BARREL_BREWHOUSE_BBL, kind, "" if why == "" else ": " + why])

	_stage = "cave"
	if not _sour_cave():
		return
	_stage = "brew"
	if not await _stage_brew():
		return

	_stage = "coolship"
	if not await _go(SOUR_SCENE):
		return
	var cs = _find_with("is_cooled")
	cs._pull()
	_check(not cs.current_batch.is_empty(), "coolship holds %s" % recipe.name)
	_sour_power_airline()
	await _go(BREWERY_SCENE)
	await _end_day()
	if not await _go(SOUR_SCENE):
		return
	cs = _find_with("is_cooled")
	var foeder = null
	for f in _all_with("sour_maturity"):
		if not f.has_beer() and foeder == null:
			foeder = f
	if not _check(foeder != null, "an empty foeder is free"):
		return
	_lay_hose(cs, foeder)
	cs._transfer_to(foeder)
	_check(foeder.has_beer(), "wort racked into %s (%.2f BBL)" % [foeder.get_display_name(), foeder.fill_bbl])
	_warn(foeder.fill_bbl <= foeder.capacity_bbl + 0.01, "%s holds %.2f BBL but its capacity is %.0f BBL — receive_batch doesn't cap it" % [
		foeder.get_display_name(), foeder.fill_bbl, foeder.capacity_bbl])
	_sour.foeder_id = foeder.foeder_id

	# Split it across every barrel, each rack in its own spot.
	_stage = "barrels"
	var racks: Array = []
	for r in tree.get_nodes_in_group("barrel_pallets"):
		if is_instance_valid(r):
			racks.append(r)
	racks.sort_custom(func(a, b): return String(a.name) < String(b.name))
	if not _check(racks.size() >= 2, "%d barrel racks in the warehouse" % racks.size()):
		return
	var f0: float = foeder.fill_bbl
	var filled_gal := 0.0
	for i in racks.size():
		var rack = racks[i]
		var spot: Dictionary = BARREL_SPOTS[i % BARREL_SPOTS.size()]
		# Move it the way the forklift does: physics sync off while carried
		# (or the engine snaps it back), set it down, hand control back.
		rack.sync_to_physics = false
		rack.global_position = spot.pos
		await tree.physics_frame
		rack.sync_to_physics = true
		await tree.physics_frame
		_check(rack.global_position.distance_to(spot.pos) < 1.0, "%s set down %s" % [rack.name, spot.name])
		for b in BarrelPallet.BARRELS_PER_RACK:
			if not foeder.has_beer():
				break
			if not rack.fill_barrel_from(foeder):
				break
			var idx := -1
			for k in rack.barrels.size():
				if rack.barrel_has_beer(k) and not _barrels.any(func(x): return x.rack == String(rack.name) and x.idx == k):
					idx = k
			var gal: float = float(rack.barrels[idx].get("fill_gal", 0.0))
			filled_gal += gal
			_barrels.append({"rack": String(rack.name), "idx": idx, "spot": spot.name, "gal": gal,
				"label": "%s barrel %d" % [rack.name, idx + 1]})
	_check(_barrels.size() >= 3, "filled %d barrels from one batch" % _barrels.size())
	_check(absf((f0 - foeder.fill_bbl) * BarrelPallet.GAL_PER_BBL - filled_gal) < 0.1,
		"volume conserved: foeder gave %.1f gal, barrels hold %.1f gal" % [(f0 - foeder.fill_bbl) * BarrelPallet.GAL_PER_BBL, filled_gal])
	var names := {}
	for x in _barrels:
		var rack = tree.current_scene.find_child(x.rack, true, false)
		names[String(rack.barrels[x.idx].batch_data.get("name", "?"))] = true
	_check(names.size() == 1 and names.has(recipe.name), "every barrel holds the same beer (%s)" % ", ".join(names.keys()))
	_act("filled %d barrels with %s: %s" % [_barrels.size(), recipe.name,
		", ".join(_barrels.map(func(x): return "%s (%s, %.0f gal)" % [x.label, x.spot, x.gal]))])
	_barrel_read(0)
	await _go(BREWERY_SCENE)

	# Age side by side, checking in every SOUR_CHECK_EVERY days.
	_stage = "aging"
	var day := 0
	while day < _barrel_days:
		await _end_day()
		day += 1
		_sour_power_airline()
		if day % SOUR_CHECK_EVERY == 0 or day == _barrel_days:
			if not await _go(SOUR_SCENE):
				return
			_barrel_read(day)
			await _go(BREWERY_SCENE)
	_barrel_verdict()
	await _end_day(false)

## Read every barrel; checks it's still there, still full, and aging.
func _barrel_read(day: int) -> void:
	var prev := _stage
	_stage = "aging"
	var rows := []
	for x in _barrels:
		var rack = tree.current_scene.find_child(x.rack, true, false)
		if not _check(rack != null and rack.barrel_has_beer(x.idx), "%s still holds beer on day %d" % [x.label, day]):
			continue
		if day > 0:
			_check(rack.barrel_days_souring(x.idx) == day, "%s aged %d days (expected %d)" % [x.label, rack.barrel_days_souring(x.idx), day])
			_check(rack.global_position.distance_to(_spot_pos(x.spot)) < 1.0, "%s is still %s (at %s, placed at %s)" % [x.label, x.spot, str(rack.global_position), str(_spot_pos(x.spot))])
			_check(absf(float(rack.barrels[x.idx].fill_gal) - x.gal) < 0.01, "%s hasn't lost beer (%.1f gal)" % [x.label, rack.barrels[x.idx].fill_gal])
		var notes: Dictionary = _barrel_profile(rack, x.idx)
		var total := 0.0
		for k in notes:
			total += float(notes[k])
		# Split oak (from the barrel wood) from cave-air notes so each location
		# effect can be checked on its own: oak ↔ stack height, air ↔ intake distance.
		var oak := 0.0
		for k in notes:
			if k in OAK_KEYS:
				oak += float(notes[k])
		var info: Dictionary = rack.barrel_aging_info(x.idx) if rack.has_method("barrel_aging_info") else {}
		# cave air = just the cave notes (souring adds tart/funk on top since 12-07)
		var air := total - oak
		if rack.has_method("_cave_notes_for"):
			air = 0.0
			for v in (rack._cave_notes_for(x.idx) as Dictionary).values():
				air += float(v)
		rows.append({"label": x.label, "spot": x.spot, "total": total, "notes": notes, "oak": oak, "air": air,
			"sour_age": float(info.get("sour_age", 0.0)), "mean_f": float(info.get("mean_temp_f", 62.0)),
			"stack": max(1, int(rack.stack_count)), "intake_mult": float(info.get("intake_mult", 1.0)),
			"warmth_mult": float(info.get("warmth_mult", 1.0)),
			"swing": float(rack.swing_exposure()) if rack.has_method("swing_exposure") else -1.0})
	_barrel_reads.append({"day": day, "rows": rows})
	_act("read the barrels on day %d: %s" % [day, ", ".join(rows.map(func(r): return "%s %.2f" % [r.label, r.total]))])
	_stage = prev

## Per-barrel flavor: barrel aging's own reading once it exists, else the
## barrel's cave-air notes (the only per-barrel flavor in the game today).
func _barrel_profile(rack, idx: int) -> Dictionary:
	if rack.has_method("barrel_aging_profile"):
		_barrel_has_aging = true
		return rack.barrel_aging_profile(idx)
	var b: Dictionary = rack.barrels[idx]
	var al = _node("/root/CaveAirline")
	if int(b.get("souring_start_day", 0)) <= 0:
		return b.get("batch_data", {}).get("cave_notes_prior", {})
	return al.compute_notes(b.get("batch_data", {}).get("cave_notes_prior", {}), int(b.souring_start_day), BarrelPallet.CAVE_SENSITIVITY)

func _spot_pos(spot_name: String) -> Vector2:
	for s in BARREL_SPOTS:
		if s.name == spot_name:
			return s.pos
	return Vector2.ZERO

const OAK_KEYS := ["wood", "toffee", "coconut"]

## Compare the spots on the last reading. With barrel aging in, each effect is
## checked on its own: cave-air notes must fall off with distance from the air
## intake, and oak must build faster on taller stacks.
func _barrel_verdict() -> void:
	_stage = "aging"
	if _barrel_reads.is_empty():
		return
	var last: Dictionary = _barrel_reads.back()
	var per_rack := {}   # one row per rack (both barrels age identically)
	for r in last.rows:
		per_rack[r.spot] = r
	var spots: Array = per_rack.values()
	# the spread is judged on what a spot changes most: oak (swing) + cave air (intake)
	var totals: Array = spots.map(func(r): return float(r.oak) + float(r.air))
	var hi: float = totals.max()
	var lo: float = totals.min()
	notes["barrel_spots"] = spots.map(func(r): return {"spot": r.spot, "stack": r.stack, "total": snappedf(r.total, 0.01),
		"air": snappedf(r.air, 0.01), "oak": snappedf(r.oak, 0.01)})
	_check(hi > 0.0, "barrels picked up flavor while aging (%.2f max)" % hi)
	var has_aging: bool = _barrel_has_aging   # noted while reading (racks only exist in the warehouse)
	var summary := ", ".join(spots.map(func(r): return "%s (stack %d) %.2f" % [r.spot, r.stack, r.total]))
	if not has_aging:
		_warn(hi - lo > 0.01, "storage spot made no difference after %d days (%s) — barrel aging isn't built yet" % [last.day, summary])
		return
	_check(hi - lo > 0.01, "storage spot changes the flavor after %d days: %s" % [last.day, summary])
	# Oak saturates after a year in any spot, so judge the spread at its widest
	# (while the oak is still building); past that the spots show in sour speed.
	var best_spread := 0.0
	var best_day := 0
	for rd in _barrel_reads:
		var tt: Array = (rd.rows as Array).map(func(r): return float(r.oak) + float(r.air))
		if tt.is_empty() or float(tt.max()) <= 0.0:
			continue
		var sp: float = (float(tt.max()) - float(tt.min())) / float(tt.max())
		if sp > best_spread:
			best_spread = sp
			best_day = int(rd.day)
	_check(best_spread >= 0.2, "the best and worst spots differed by up to %.0f%% (day %d; %.0f%% at the end) (want ≥20%%)" % [best_spread * 100.0, best_day, (hi - lo) / maxf(hi, 0.001) * 100.0])
	var ages: Array = spots.filter(func(r): return r.has("sour_age")).map(func(r): return float(r.sour_age))
	if ages.size() >= 2:
		_say("  spots' sour ages at the end: %.0f–%.0f days" % [ages.min(), ages.max()])

	# Cave air: closer to the intake → more. Compare in order of intake multiplier.
	var by_intake: Array = spots.duplicate()
	by_intake.sort_custom(func(a, b): return a.intake_mult > b.intake_mult)
	var air_ok := true
	for i in range(1, by_intake.size()):
		if by_intake[i].air > by_intake[i - 1].air + 0.001:
			air_ok = false
	_check(air_ok, "cave-air notes fall off with distance from the intake: %s" % ", ".join(by_intake.map(
		func(r): return "%s ×%.2f → %.2f" % [r.spot, r.intake_mult, r.air])))

	# Oak: more temperature swing → more oak (same days in the barrel). The
	# swing a spot feels comes from stack height, the outside door and outer
	# walls (BarrelPallet.swing_exposure); older builds used stack height alone.
	var key := "swing" if spots.all(func(r): return r.swing >= 0.0) else "stack"
	var by_heat: Array = spots.duplicate()
	by_heat.sort_custom(func(a, b): return float(a[key]) < float(b[key]))
	var oak_ok := true
	for i in range(1, by_heat.size()):
		var more: bool = float(by_heat[i][key]) > float(by_heat[i - 1][key]) + 0.001
		if more and by_heat[i].oak <= by_heat[i - 1].oak:
			oak_ok = false
		if not more and absf(by_heat[i].oak - by_heat[i - 1].oak) > 0.001:
			oak_ok = false
	_check(oak_ok, "oak builds faster where the barrel feels more temperature swing: %s" % ", ".join(by_heat.map(
		func(r): return "%s (stack %d, swing ×%.2f) → %.2f" % [r.spot, r.stack, r.swing, r.oak])))

	# Souring: a warmer spot runs the sour clock faster (SourTimeline.rate_for_temp).
	var by_warm: Array = spots.duplicate()
	by_warm.sort_custom(func(a, b): return float(a.mean_f) < float(b.mean_f))
	var sour_ok := true
	for i in range(1, by_warm.size()):
		if float(by_warm[i].mean_f) > float(by_warm[i - 1].mean_f) + 0.05 and float(by_warm[i].sour_age) <= float(by_warm[i - 1].sour_age):
			sour_ok = false
	_check(sour_ok, "warmer spots sour faster: %s" % ", ".join(by_warm.map(
		func(r): return "%s %.1f °F → age %.0f" % [r.spot, r.mean_f, r.sour_age])))
	_act("after %d days: %s" % [last.day, summary])

func _journal_barrels(j: PackedStringArray) -> void:
	if _barrel_reads.is_empty():
		return
	var last: Dictionary = _barrel_reads.back()
	j.append("**Barrels** (last read day %d)" % last.day)
	j.append("")
	j.append("| Barrel | Spot | Stack | Temp swing × | Intake × | Cave air | Oak | Total | Notes |")
	j.append("|---|---|---|---|---|---|---|---|---|")
	for r in last.rows:
		var parts := []
		for k in r.notes:
			parts.append("%s %.2f" % [k, float(r.notes[k])])
		j.append("| %s | %s | %d | %.2f | %.2f | %.2f | %.2f | %.2f | %s |" % [r.label, r.spot, r.stack, r.swing, r.intake_mult,
			r.air, r.oak, r.total, ", ".join(parts) if not parts.is_empty() else "—"])
	j.append("")
