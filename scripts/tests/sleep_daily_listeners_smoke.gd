# sleep_daily_listeners_smoke.gd — TimeManager.day_changed is never emitted, so
# every daily system has to be driven by hand from
# EndDayHud._advance_offscene_day_systems(). This sleeps through the real
# "Save / Go to Bed" path (EndDayHud._start_sleep()) and checks that the daily
# handlers wired in there ran exactly once:
#   VesselMoveManager   — "moved today" locks cleared
#   TaproomEventsState  — yesterday's hosted-tonight booking dropped
#   AuctionsState       — monthly listings generated on a new month
#   BrewTownUSA         — the Summer slate announced on its reveal day
#   GameManager         — EconomyManager rent/day reset (once), Monday overhead bill
# Run:  Godot --headless --path . -s res://scripts/tests/sleep_daily_listeners_smoke.gd
extends SceneTree

const TEST_SLOT := 9   # SaveSystem.BOT_SLOT — hidden, never a player slot

var fail := 0
var tm
var hud


func _init() -> void:
	_run.call_deferred()


func _err(msg: String) -> void:
	push_error(msg)
	print("[DAILY] !! ", msg)
	fail += 1


func _check(ok: bool, msg: String) -> void:
	print("[DAILY] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		_err(msg)


func _sleep_via_button() -> void:
	hud._start_sleep()
	for i in 4000:
		await process_frame
		for c in root.get_children():
			if c is DayReportScreen and not c.is_queued_for_deletion():
				c._dismiss()
		if not hud._sleeping:
			return
	_err("sleep sequence never finished")


func _run() -> void:
	tm = root.get_node("/root/TimeManager")
	hud = root.get_node("/root/EndDayHud")
	var gm = root.get_node("/root/GameManager")
	var ss = root.get_node("/root/SaveSystem")
	var em = root.get_node("/root/EconomyManager")
	var vmm = root.get_node("/root/VesselMoveManager")
	var tev = root.get_node("/root/TaproomEventsState")
	var auc = root.get_node("/root/AuctionsState")
	var bt = root.get_node("/root/BrewTownUSA")
	var bk = root.get_node("/root/BookkeepingState")

	var slot_path: String = ss._slot_path(TEST_SLOT)
	var backup = null
	if FileAccess.file_exists(slot_path):
		backup = FileAccess.get_file_as_bytes(slot_path)
	ss.active_slot = TEST_SLOT

	gm.is_new_game = true
	change_scene_to_file("res://scenes/main.tscn")
	for i in 60:
		await process_frame
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free(); root.get_node("/root/MenuStack").pop()

	# Last day of month 7, evening — the night rolls into month 8 day 1, which is
	# BrewTownUSA's Summer reveal day, a new auction month, and a Monday.
	tm.month = 7
	tm.day = 28
	tm.hour = 21
	tm._day_timer = (21 / 24.0) * tm.REAL_SECONDS_PER_DAY
	tm._prev_hour = 21
	var today: int = tm.total_day_count()

	vmm.moved_vessel_today = true
	vmm.can_line_moved_today = true
	vmm.bottle_line_moved_today = true
	vmm._tanks_moved_today["fmt:1"] = true
	tev.hosted_tonight = {"kind": "entertainment", "type": "trivia", "day": today, "success": true}
	auc.listings.clear()
	auc._last_refresh_month = -1
	auc._last_refresh_year = -1
	bt.pending = {}
	bk.current_bill = {}
	em.daily_pints_sold = 7
	var day_ticks := [0]
	em.day_profit_calculated.connect(func(_p, _e): day_ticks[0] += 1)

	await _sleep_via_button()
	print("[DAILY] slept → %s (total day %d), weekday %d" % [tm.formatted_date(), tm.total_day_count(), tm.day_of_week()])
	_check(tm.month == 8 and tm.day == 1 and tm.hour == 6, "calendar rolled to month 8 day 1, 6 AM")

	_check(not vmm.moved_vessel_today and not vmm.can_line_moved_today \
		and not vmm.bottle_line_moved_today and vmm._tanks_moved_today.is_empty(),
		"VesselMoveManager move locks cleared")
	_check(tev.hosted_tonight.is_empty(), "TaproomEventsState dropped yesterday's hosted event")
	_check(not auc.listings.is_empty() and auc._last_refresh_month == 8,
		"AuctionsState generated %d listing(s) for the new month" % auc.listings.size())
	_check(not bt.pending.is_empty(), "BrewTownUSA announced the Summer slate (%s)" % str(bt.pending.get("theme", "")))
	_check(day_ticks[0] == 1, "EconomyManager.tick_day ran exactly once (ran %d)" % day_ticks[0])
	_check(em.daily_pints_sold == 0, "EconomyManager daily totals reset")
	_check(not bk.current_bill.is_empty() and int(bk.current_bill.get("generated_day", -1)) == tm.total_day_count(),
		"BookkeepingState generated Monday's overhead bill")

	# A second, ordinary night: no re-announce / re-roll, one tick again.
	var listings_before: Array = auc.listings.duplicate()
	var pending_before: Dictionary = bt.pending.duplicate(true)
	day_ticks[0] = 0
	tm.hour = 21
	tm._day_timer = (21 / 24.0) * tm.REAL_SECONDS_PER_DAY
	tm._prev_hour = 21
	await _sleep_via_button()
	_check(day_ticks[0] == 1, "second night: EconomyManager.tick_day ran exactly once (ran %d)" % day_ticks[0])
	_check(auc.listings == listings_before, "second night: auction listings unchanged mid-month")
	_check(bt.pending == pending_before, "second night: Brew Town slate unchanged")

	if backup != null:
		var f := FileAccess.open(slot_path, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path))

	if fail == 0:
		print("[DAILY] PASS — sleep drives the formerly day_changed-only daily systems once per night")
	else:
		print("[DAILY] FAIL — %d problem(s)" % fail)
	quit(1 if fail else 0)
