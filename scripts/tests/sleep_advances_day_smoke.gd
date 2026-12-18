# sleep_advances_day_smoke.gd — headless smoke test for the "Save / Go to Bed"
# button. Loads main.tscn as a new game and runs EndDayHud._start_sleep() (what
# the button runs once its warnings are clear), clicking through the day report.
# Checks the calendar moves exactly one day — plain, across a month boundary and
# across the year end — and that the date survives the save the button writes
# (save → cold load → re-enter the brewery, the way the slot picker loads).
# Run: Godot --headless --path . -s res://scripts/tests/sleep_advances_day_smoke.gd
extends SceneTree

## Scratch slot for the save round-trip. Any real save in it is restored at the end.
const TEST_SLOT := 9   # SaveSystem.BOT_SLOT — hidden, never a player slot

var fail := 0
var tm
var lr
var hud


func _init() -> void:
	_run.call_deferred()


func _err(msg: String) -> void:
	push_error(msg)
	print("[SLEEP] !! ", msg)
	fail += 1


func _date() -> Dictionary:
	return {"day": tm.day, "month": tm.month, "year": tm.year,
		"total": tm.total_day_count(), "game_day": lr.game_day()}


func _fmt(d: Dictionary) -> String:
	return "Y%d M%d D%d (total %d, game day %d)" % [d.year, d.month, d.day, d.total, d.game_day]


## Press the bed button's sleep path and click "Sleep" on the day report.
func _sleep_via_button() -> void:
	hud._start_sleep()
	for i in 2000:
		await process_frame
		for c in root.get_children():
			if c is DayReportScreen and not c.is_queued_for_deletion():
				c._dismiss()
		if not hud._sleeping:
			return
	_err("sleep sequence never finished")


func _expect_one_day(before: Dictionary, label: String, want_day: int, want_month: int, want_year: int) -> void:
	var after := _date()
	var ok: bool = after.day == want_day and after.month == want_month and after.year == want_year \
		and after.total == before.total + 1 and after.game_day == before.game_day + 1 \
		and tm.hour == 6
	print("[SLEEP] %s: %s → %s  hour %d  %s" % [label, _fmt(before), _fmt(after), tm.hour, "ok" if ok else "WRONG"])
	if not ok:
		_err("%s: expected Y%d M%d D%d at 6 AM, one day later" % [label, want_year, want_month, want_day])


func _run() -> void:
	tm = root.get_node("/root/TimeManager")
	lr = root.get_node("/root/LessonRunner")
	hud = root.get_node("/root/EndDayHud")
	var gm = root.get_node("/root/GameManager")
	var ss = root.get_node("/root/SaveSystem")

	# Keep any real save in the scratch slot safe.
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

	var start := _date()
	print("[SLEEP] new game: %s, %s" % [_fmt(start), tm.formatted_date()])
	if start.game_day != 1:
		_err("new game should be game day 1, got %d" % start.game_day)

	# 1. Plain night: March 1 → March 2.
	tm.hour = 22
	var b := _date()
	await _sleep_via_button()
	_expect_one_day(b, "plain night", b.day + 1, b.month, b.year)

	# 2. Month boundary: last day of a month → 1st of the next.
	tm.day = tm.DAYS_PER_MONTH
	b = _date()
	await _sleep_via_button()
	_expect_one_day(b, "month boundary", 1, b.month + 1, b.year)

	# 3. Year end: last day of month 13 → Jan 1 of next year.
	var keep := {"day": tm.day, "month": tm.month, "year": tm.year}
	tm.month = tm.MONTHS_PER_YEAR
	tm.day = tm.DAYS_PER_MONTH
	b = _date()
	await _sleep_via_button()
	_expect_one_day(b, "year end", 1, 1, b.year + 1)
	tm.day = keep.day; tm.month = keep.month; tm.year = keep.year

	# 4. Save round-trip: the button saves the new morning; loading it must
	#    restore that exact date (and keep game_day counting from the real start).
	b = _date()
	await _sleep_via_button()
	var saved := _date()
	_expect_one_day(b, "night before save", b.day + 1, b.month, b.year)
	var file_data = JSON.parse_string(FileAccess.get_file_as_string(slot_path))
	if not (file_data is Dictionary) or int(file_data.get("day", -1)) != saved.day \
			or int(file_data.get("month", -1)) != saved.month or int(file_data.get("year", -1)) != saved.year:
		_err("save file date doesn't match the new morning")

	# Cold load: a fresh launch has TimeManager at its defaults (Jan 1, Y1).
	tm.day = 1; tm.month = 1; tm.year = 1; tm.hour = 0
	ss.load_game()
	gm.is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	for i in 60:
		await process_frame
	var loaded := _date()
	print("[SLEEP] after load: %s (saved %s)  hour %d" % [_fmt(loaded), _fmt(saved), tm.hour])
	if loaded.total != saved.total or loaded.game_day != saved.game_day:
		_err("load didn't restore the saved date")

	b = _date()
	await _sleep_via_button()
	_expect_one_day(b, "night after load", b.day + 1, b.month, b.year)

	# Restore the scratch slot.
	if backup != null:
		var f := FileAccess.open(slot_path, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path))

	if fail == 0:
		print("[SLEEP] PASS — every sleep advanced the calendar exactly one day")
	else:
		print("[SLEEP] FAIL — %d problem(s)" % fail)
	quit(1 if fail else 0)
