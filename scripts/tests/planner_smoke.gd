# planner_smoke.gd — headless smoke test for the weekly planner.
#   godot --headless -s scripts/tests/planner_smoke.gd
extends SceneTree

# Autoload name doesn't resolve as a static-call identifier when a -s script
# compiles — preload the script and call statics on it.
const WeeklyPlan = preload("res://scripts/progression/weekly_plan.gd")


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame

	var wp = root.get_node_or_null("WeeklyPlan")
	var cal = root.get_node_or_null("CalendarEvents")
	var tm = root.get_node_or_null("TimeManager")
	if wp == null or cal == null or tm == null:
		push_error("autoloads missing")
		quit(1)
		return

	print("=== 1. Week math (Monday-first) ===")
	tm.year = 1; tm.month = 1; tm.day = 1     # total day 1 = a Monday
	print("  today %d  week_start %d  is_week_start %s" %
		[tm.total_day_count(), wp.current_week_start(), wp.is_week_start(1)])
	tm.day = 4                                  # Thursday
	print("  on day 4: week_start %d  days %s" %
		[wp.current_week_start(), str(WeeklyPlan.week_days(4))])

	print("\n=== 2. Soft focus ===")
	tm.day = 1
	wp.set_focus(2, WeeklyPlan.Focus.BREW)
	wp.set_focus(3, WeeklyPlan.Focus.FARM)
	print("  day 2 → %s (is_brew_day %s)" %
		[WeeklyPlan.focus_label(wp.get_focus(2)), wp.is_brew_day(2)])
	print("  day 3 → %s" % WeeklyPlan.focus_label(wp.get_focus(3)))
	print("  day 5 → %s (unset)" % WeeklyPlan.focus_label(wp.get_focus(5)))

	print("\n=== 3. Obligations: the yeast-ready ⇒ brew-day rule ===")
	# fermentor_tank auto-adds these; simulate them landing this week.
	cal.add_event(CalendarEvents.EventType.YEAST_HARVEST,
		"Harvest Pacific Hoppy", 1, 4, 1, "Gen 2 cone, cold-crashed")
	cal.add_event(CalendarEvents.EventType.FILTER,
		"Filter the IPA", 1, 6, 1, "")
	var obligs: Array = wp.obligations_for_week(1)
	for o in obligs:
		print("  day %d  [%s→%s]  %s — %s" % [o.total_day, o.kind,
			WeeklyPlan.focus_label(o.suggested_focus), o.title, o.detail])

	print("\n=== 4. FEST detection (day 20) ===")
	var fest_week: Array = WeeklyPlan.week_days(20)
	var fest_obligs: Array = wp.obligations_for_week(20)
	var found_fest := false
	for o in fest_obligs:
		if o.kind == "fest" or o.kind == "cup":
			found_fest = true
			print("  %s on day %d" % [o.title, o.total_day])
	if not found_fest:
		print("  (no fest/cup this month's 3rd Saturday — depends on database)")

	print("\n=== 5. Apply suggestions (drafts only empty days) ===")
	# Day 4 has a yeast obligation → should suggest BREW. Day 4 is currently unset.
	print("  before: day 4 = %s" % WeeklyPlan.focus_label(wp.get_focus(4)))
	var filled: int = wp.apply_suggestions(1)
	print("  applied %d suggestions" % filled)
	print("  after:  day 4 = %s  (yeast ready ⇒ brew)" %
		WeeklyPlan.focus_label(wp.get_focus(4)))
	print("  day 2 still %s (player's choice not overwritten)" %
		WeeklyPlan.focus_label(wp.get_focus(2)))

	print("\n=== 6. Crop projection from FarmState ===")
	var fs = root.get_node_or_null("FarmState")
	if fs and fs.cell_count() > 0:
		# Inject a growing cell directly — plant() has season/economy gating
		# irrelevant to what we're testing (the ready-date projection + scan).
		var c: Dictionary = fs.cells[0]
		c["state"] = FarmPlot.PlotState.GROWING
		c["crop_type"] = FarmPlot.CropType.BARLEY
		c["days_growing"] = 0
		fs.cells[0] = c
		var dr: int = fs.days_remaining(0)
		var ready_day: int = tm.total_day_count() + dr
		print("  barley in cell 0: %d days remaining → ready day %d" % [dr, ready_day])
		var co: Array = wp.obligations_for_week(WeeklyPlan.week_start_of(ready_day))
		var found := false
		for o in co:
			if o.kind == "harvest":
				found = true
				print("  harvest obligation: day %d [%s] — %s" %
					[o.total_day, WeeklyPlan.focus_label(o.suggested_focus), o.detail])
		if not found:
			print("  NO harvest obligation surfaced (dr=%d)" % dr)
	else:
		print("  (no farm cells in headless context)")

	print("\n=== 7. Worker week-assignment ===")
	var roster = root.get_node_or_null("StaffRoster")
	if roster:
		var e: Employee = roster.generate_candidate()
		roster.hire(e)
		wp.set_worker_focus(e.id, "cellar")
		print("  %s → %s" % [e.employee_name, wp.get_worker_focus(e.id)])
		# A new week carries the rota over until it's changed…
		tm.day = 8
		print("  after week rollover: %s (carried over)" %
			("(empty)" if wp.get_worker_focus(e.id) == "" else wp.get_worker_focus(e.id)))
		tm.day = 1
		# …and a future week can be planned ahead without touching this one.
		var next_week: int = wp.current_week_start() + WeeklyPlan.DAYS_PER_WEEK
		wp.set_worker_focus(e.id, "farm", next_week)
		print("  planned ahead: this week %s, next week %s" %
			[wp.get_worker_focus(e.id), wp.get_worker_focus(e.id, next_week)])

	print("\n=== 8. Prompt fires once per week ===")
	wp.last_prompted_week = -1
	tm.day = 1
	print("  week-start day 1, pending: %s" % wp.prompt_pending())
	wp.mark_prompt_seen()
	print("  after seen: %s" % wp.prompt_pending())
	tm.day = 8
	print("  next week (day 8), pending: %s" % wp.prompt_pending())
	tm.day = 3
	print("  mid-week (day 3), pending: %s (only fires on week start)" % wp.prompt_pending())

	print("\n=== 9. Save round-trip ===")
	tm.day = 1
	wp.set_focus(2, WeeklyPlan.Focus.BREW)
	var snap: Dictionary = wp.get_save_data()
	wp.day_focus.clear()
	wp.load_save_data(snap)
	print("  day 2 restored: %s" % WeeklyPlan.focus_label(wp.get_focus(2)))
	print("  focus entries: %d" % wp.day_focus.size())

	print("\nOK")
	quit(0)
