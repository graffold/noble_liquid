# hiring_screen.gd — root of scenes/hiring_screen.tscn (a CanvasLayer).
# Opened from the Staff board's Hire button.
#
# POSTINGS → POST → APPLICANTS → SCHEDULE → INTERVIEW → decide
#
# The interview screen is the heart of it: each slot you choose a PROBE and a
# LEVEL, and levels are gated by Management. A novice with nine slots still
# learns less than an expert with three — which is the point.
extends CanvasLayer
class_name HiringScreen

signal closed

enum View { POSTINGS, POST, APPLICANTS, SCHEDULE, INTERVIEW, FILE }

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_BAD    := Color(0.90, 0.35, 0.35)

var _view: int = View.POSTINGS
var _posting_id: String = ""
var _cand_index: int = 0
var _pick_title: String = "brewery_help"
var _pick_site: String = "notice_board"
var _pick_day: int = -1
var _pick_hour: int = 9
var _log: Array = []          # interview transcript for the current candidate

var _body: VBoxContainer
var _header: Label


func _ready() -> void:
	layer = 12
	_build_chrome()
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_refresh()


func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()


func _hiring():
	return get_node_or_null("/root/HiringState")


func _mgmt() -> float:
	var ls = get_node_or_null("/root/LearningSystem")
	return ls.skill("management") if ls else 0.0


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0


# ─── Chrome ──────────────────────────────────────────────────────────────────

func _build_chrome() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06, 0.94)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	for m in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		panel.add_theme_constant_override(m, 26)
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	_header = Label.new()
	_header.text = "HIRING"
	_header.add_theme_font_size_override("font_size", 22)
	_header.add_theme_color_override("font_color", COL_HEADER)
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_header)

	var close := Button.new()
	close.text = "X  Close"
	close.custom_minimum_size = Vector2(110, 34)
	close.pressed.connect(func():
		closed.emit()
		queue_free()
	)
	top.add_child(close)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 5)
	scroll.add_child(_body)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _view == View.POSTINGS:
			closed.emit()
			queue_free()
		else:
			_view = View.POSTINGS
			_refresh()
		get_viewport().set_input_as_handled()


func _line(text: String, size: int = 13, color: Color = COL_DIM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(l)
	return l


func _btn(text: String, cb: Callable, w: int = 0, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	if w > 0:
		b.custom_minimum_size = Vector2(w, 34)
	b.pressed.connect(cb)
	_body.add_child(b)
	return b


func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	match _view:
		View.POSTINGS:   _build_postings()
		View.POST:       _build_post()
		View.APPLICANTS: _build_applicants()
		View.SCHEDULE:   _build_schedule()
		View.INTERVIEW:  _build_interview()
		View.FILE:       _build_file()


# ─── Postings ────────────────────────────────────────────────────────────────

func _build_postings() -> void:
	var hs = _hiring()
	_header.text = "HIRING"
	if hs == null:
		_line("(Hiring system not loaded)")
		return

	var today := _today()
	_line("Management %d — question levels up to %d unlocked." %
		[int(_mgmt()), InterviewDatabase.max_level_for(_mgmt())], 13)
	_line("")

	var open: Array = hs.open_postings()
	if open.is_empty():
		_line("No open postings.", 14)
	else:
		_line("OPEN POSTINGS", 13, COL_HEADER)
		for p in open:
			var post = p
			var title = JobBoardDatabase.get_title(post.title_id)
			var site = JobBoardDatabase.get_site(post.site_id)
			var status := ""
			if not post.applicants.is_empty():
				status = "%d applicant%s" % [post.applicants.size(),
					"" if post.applicants.size() == 1 else "s"]
			elif post.is_ready(today):
				status = "closing — nobody applied"
			else:
				status = "listed, %d day%s to go" % [post.ready_day - today,
					"" if post.ready_day - today == 1 else "s"]
			var pid: String = post.id
			var open_posting := func():
				_posting_id = pid
				_view = View.APPLICANTS
				_refresh()
			_btn("%s — %s  (%s)" % [title.display_name, site.display_name, status],
				open_posting, 520, post.applicants.is_empty())
	_line("")

	_btn("Post a job…", func():
		_view = View.POST
		_refresh()
	, 220)

	var filed: int = hs.on_file.size()
	_btn("On file (%d)" % filed, func():
		_view = View.FILE
		_refresh()
	, 220, filed == 0)


# ─── Post a job ──────────────────────────────────────────────────────────────

func _build_post() -> void:
	_header.text = "POST A JOB"
	_btn("‹ Back", func():
		_view = View.POSTINGS
		_refresh()
	, 140)
	_line("")

	_line("JOB TITLE", 13, COL_HEADER)
	_line("A specific title doesn't get you better people — it gets you fewer wrong ones.", 12)
	for t in JobBoardDatabase.all_titles():
		var title = t
		var mark := "●" if _pick_title == title.id else "○"
		var tid: String = title.id
		_btn("%s  %s" % [mark, title.display_name], func():
			_pick_title = tid
			_refresh()
		, 420)
		if _pick_title == title.id:
			_line("      %s" % title.blurb, 12, COL_DIM)

	_line("")
	_line("WHERE TO POST IT", 13, COL_HEADER)
	for s in JobBoardDatabase.all_sites():
		var site = s
		var mark := "●" if _pick_site == site.id else "○"
		var sid: String = site.id
		# Callable extracted: GDScript can't dedent back into an argument list
		# after a multi-line lambda when more arguments follow it.
		var pick_site := func():
			_pick_site = sid
			_refresh()
		_btn("%s  %s — $%d · %d–%d applicants · %d day%s" %
			[mark, site.display_name, int(site.cost), site.pool_min, site.pool_max,
			 site.lead_days, "" if site.lead_days == 1 else "s"], pick_site, 460)
		if _pick_site == site.id:
			_line("      %s" % site.blurb, 12, COL_DIM)
			if site.verifies_claims:
				_line("      ✓ Experience claims arrive already checked.", 12, COL_GOOD)

	_line("")
	var site_obj = JobBoardDatabase.get_site(_pick_site)
	_btn("Post it — $%d" % int(site_obj.cost), func():
		var res: Dictionary = _hiring().post_job(_pick_title, _pick_site)
		if not bool(res.get("ok", false)):
			_toast(str(res.get("reason", "")))
		else:
			_view = View.POSTINGS
		_refresh()
	, 240)


# ─── Applicants ──────────────────────────────────────────────────────────────

func _build_applicants() -> void:
	var hs = _hiring()
	var p = hs.get_posting(_posting_id)
	if p == null:
		_view = View.POSTINGS
		_refresh()
		return

	var title = JobBoardDatabase.get_title(p.title_id)
	_header.text = title.display_name.to_upper()
	_btn("‹ Back", func():
		_view = View.POSTINGS
		_refresh()
	, 140)
	_line("")

	if p.interview_day < 0:
		_line("%d applicant%s. You haven't set an interview yet." %
			[p.applicants.size(), "" if p.applicants.size() == 1 else "s"], 14)
		_btn("Schedule interviews…", func():
			_view = View.SCHEDULE
			_refresh()
		, 240)
		_line("")
	elif not hs.can_interview_today(_posting_id):
		_line("Booked for day %d at %02d:00 — %d slot%s each." %
			[p.interview_day, p.interview_hour, p.interview_slots,
			 "" if p.interview_slots == 1 else "s"], 14, COL_WARN)
		_line("")
	else:
		# They're here. Are you?
		var blocked: String = hs.interview_blocked(_posting_id)
		if blocked != "":
			_line("THEY'RE WAITING", 14, COL_BAD)
			_line("  %s" % blocked, 13, COL_BAD)
			_line("  Finish what you're doing — but don't take too long.", 13, COL_WARN)
			_line("")
			for c in p.applicants:
				var cand: Candidate = c
				var spent: float = cand.patience_spent()
				var bar := ""
				for i in 10:
					bar += "█" if i < int(spent * 10.0) else "░"
				_line("  %-22s %s  %s" % [cand.person.employee_name, bar,
					"about to leave" if spent > 0.7 else "waiting"], 12,
					COL_BAD if spent > 0.7 else COL_DIM)
			_line("")
		elif hs.attention_penalty() > 1.0:
			var avail: Dictionary = PlayerAvailability.current(get_tree())
			_line("You can talk to them, but you're only half here — %s" %
				str(avail.get("reason", "")), 13, COL_WARN)
			_line("Everything you learn today will be vaguer than it should be.",
				12, COL_DIM)
			_line("")

	for i in p.applicants.size():
		_applicant_row(p, i, hs)


func _applicant_row(p, index: int, hs) -> void:
	var c: Candidate = p.applicants[index]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_body.add_child(row)

	var name_lbl := Label.new()
	name_lbl.text = c.person.employee_name
	name_lbl.custom_minimum_size = Vector2(180, 0)
	name_lbl.add_theme_font_size_override("font_size", 14)
	row.add_child(name_lbl)

	var claim := Label.new()
	var track: String = c.headline_track()
	claim.text = "claims %s %d · $%d/day" % [track,
		int(float(c.claimed_talent.get(track, 0.0))), int(c.person.daily_wage)]
	if c.person.can_clean_lines:
		claim.text += " · cleans tap lines"
	claim.add_theme_font_size_override("font_size", 12)
	claim.add_theme_color_override("font_color", COL_DIM)
	row.add_child(claim)

	if c.interviewed:
		var seen := Label.new()
		seen.text = "· %d/%d asked" % [c.slots_used, p.interview_slots]
		seen.add_theme_font_size_override("font_size", 12)
		seen.add_theme_color_override("font_color", COL_DIM)
		row.add_child(seen)

	var idx: int = index
	if hs.can_interview_today(_posting_id):
		var b := Button.new()
		b.text = "Interview"
		b.pressed.connect(func():
			_cand_index = idx
			_log.clear()
			_view = View.INTERVIEW
			_refresh()
		)
		row.add_child(b)

	var hire := Button.new()
	hire.text = "Hire"
	hire.pressed.connect(func():
		var res: Dictionary = hs.hire(_posting_id, idx)
		_toast(str(res.get("reason", "Hired.")))
		_refresh()
	)
	row.add_child(hire)

	var file := Button.new()
	file.text = "Keep on file"
	file.pressed.connect(func():
		hs.keep_on_file(_posting_id, idx)
		_refresh()
	)
	row.add_child(file)


# ─── Schedule ────────────────────────────────────────────────────────────────

func _build_schedule() -> void:
	_header.text = "SCHEDULE INTERVIEWS"
	_btn("‹ Back", func():
		_view = View.APPLICANTS
		_refresh()
	, 140)
	_line("")
	_line("Interviews burn about an hour per question. Pick the day AND the hour — " +
		"if your hands are full when they arrive, they'll sit and wait, and not " +
		"everyone waits long.", 13)
	_line("")

	# ── Who's coming, and how patient they are ──────────────────────────────
	var hs = _hiring()
	var p = hs.get_posting(_posting_id)
	if p:
		_line("WHO'S COMING", 13, COL_HEADER)
		for c in p.applicants:
			var cand: Candidate = c
			var pat: float = cand.patience_hours()
			var col := COL_GOOD if pat >= 1.75 else (COL_WARN if pat >= 1.0 else COL_BAD)
			_line("  %-22s will wait about %s" % [cand.person.employee_name,
				_hours_text(pat)], 12, col)
		_line("")

	# ── Day picker ──────────────────────────────────────────────────────────
	_line("DAY", 13, COL_HEADER)
	var today := _today()
	for offset in range(0, 5):
		var day: int = today + offset
		var when := "today" if offset == 0 else ("tomorrow" if offset == 1
			else "in %d days" % offset)
		var brewing := _brew_day_planned(day)
		var mark := "●" if _pick_day == day else "○"
		var text := "%s  Day %d (%s)%s" % [mark, day, when,
			"   ⚠ brew day planned" if brewing else ""]
		var d: int = day
		var set_day := func():
			_pick_day = d
			_refresh()
		_btn(text, set_day, 380)
	if _pick_day < today:
		_pick_day = today

	# ── Hour picker, with the brew-day forecast attached ────────────────────
	_line("")
	_line("HOUR", 13, COL_HEADER)
	var is_brew_day := _brew_day_planned(_pick_day)
	if is_brew_day:
		_line("You've got a brew day booked. Rough shape of it:", 12, COL_WARN)
	for hour in [7, 9, 11, 13, 15, 17]:
		var mark := "●" if _pick_hour == hour else "○"
		var suffix := ""
		var col := COL_DIM
		if is_brew_day:
			var f: Dictionary = PlayerAvailability.forecast_for_hour(hour)
			var state: int = int(f.get("state", 0))
			suffix = "   — likely %s (%s)" % [
				PlayerAvailability.state_label(state), str(f.get("what", ""))]
			match state:
				PlayerAvailability.State.LOCKED:   col = COL_BAD
				PlayerAvailability.State.TETHERED: col = COL_WARN
				_:                                 col = COL_GOOD
		var h: int = hour
		var set_hour := func():
			_pick_hour = h
			_refresh()
		var b := _btn("%s  %02d:00%s" % [mark, hour, suffix], set_hour, 460)
		b.add_theme_color_override("font_color", col)

	# ── Length ──────────────────────────────────────────────────────────────
	_line("")
	_line("LENGTH", 13, COL_HEADER)
	for slots in [HiringState.LENGTH_SHORT, HiringState.LENGTH_MEDIUM,
			HiringState.LENGTH_LONG]:
		var label := "Short" if slots == 3 else ("Medium" if slots == 6 else "Long")
		var d2: int = _pick_day
		var h2: int = _pick_hour
		var s: int = slots
		var book := func():
			var res: Dictionary = _hiring().schedule_interview(_posting_id, d2, h2, s)
			if not bool(res.get("ok", false)):
				_toast(str(res.get("reason", "")))
			else:
				_view = View.APPLICANTS
			_refresh()
		_btn("%s — %d questions each, %02d:00–%02d:00 on day %d" %
			[label, slots, _pick_hour, mini(23, _pick_hour + slots), _pick_day],
			book, 460)


static func _hours_text(h: float) -> String:
	if h < 0.75:
		return "half an hour"
	if h < 1.25:
		return "an hour"
	if h < 2.25:
		return "a couple of hours"
	return "most of a morning"


## Does the player's own plan say they're brewing that day? This is the
## fairness lever — the risk has to be visible BEFORE they book, not after
## their best candidate has walked out. Checks the soft weekly plan first
## (the player's own intention), then any hard calendar brew-day event.
func _brew_day_planned(day: int) -> bool:
	var wp = get_node_or_null("/root/WeeklyPlan")
	if wp and wp.is_brew_day(day):
		return true
	var cal = get_node_or_null("/root/CalendarEvents")
	if cal == null or not ("events" in cal):
		return false
	for ev in cal.events:
		if int((ev as Dictionary).get("type", -1)) != 0:   # EventType.BREW_DAY
			continue
		var m: int = int((ev as Dictionary).get("month", 0))
		var d: int = int((ev as Dictionary).get("day", 0))
		var y: int = int((ev as Dictionary).get("year", 1))
		var total: int = (y - 1) * 364 + (m - 1) * 28 + d
		if total == day:
			return true
	return false


# ─── Interview ───────────────────────────────────────────────────────────────

func _build_interview() -> void:
	var hs = _hiring()
	var p = hs.get_posting(_posting_id)
	if p == null or _cand_index >= p.applicants.size():
		_view = View.APPLICANTS
		_refresh()
		return
	var c: Candidate = p.applicants[_cand_index]

	_header.text = c.person.employee_name.to_upper()
	_btn("‹ Done with them", func():
		_view = View.APPLICANTS
		_refresh()
	, 200)

	var left: int = p.interview_slots - c.slots_used
	_line("%d question%s left." % [left, "" if left == 1 else "s"], 14,
		COL_WARN if left <= 1 else COL_DIM)
	_line("")

	# ── Transcript so far ───────────────────────────────────────────────────
	if not _log.is_empty():
		for entry in _log:
			_line("Q: %s" % str(entry.get("q", "")), 13, Color(0.82, 0.80, 0.74))
			if bool(entry.get("distracted", false)):
				_line("   (you keep glancing at the kettle)", 11, COL_WARN)
			if bool(entry.get("whiffed", false)):
				_line("   %s" % str(entry.get("note", "")), 12, COL_BAD)
			else:
				for r in (entry.get("reads", []) as Array):
					_line("   → %s" % str((r as Dictionary).get("text", "")), 13,
						COL_GOOD if bool((r as Dictionary).get("verified", false)) else COL_DIM)
				if str(entry.get("note", "")) != "":
					_line("   %s" % str(entry.get("note", "")), 12, COL_DIM)
			_line("")

	if left <= 0:
		_line("Out of time with this one.", 13, COL_WARN)
		_build_decision(hs, c)
		return

	# ── What you can ask ────────────────────────────────────────────────────
	_line("ASK ABOUT", 13, COL_HEADER)
	var max_level: int = InterviewDatabase.max_level_for(_mgmt())
	for probe in InterviewDatabase.all_probes():
		var asked_lvl: int = c.highest_level_asked(probe)
		_line("%s — %s" % [InterviewDatabase.probe_label(probe),
			InterviewDatabase.probe_blurb(probe)], 13, COL_DIM)
		var lrow := HBoxContainer.new()
		lrow.add_theme_constant_override("separation", 6)
		_body.add_child(lrow)
		for level in [1, 2, 3]:
			var q = InterviewDatabase.get_question(probe, level)
			if q == null:
				continue
			var b := Button.new()
			b.text = "L%d" % level
			b.custom_minimum_size = Vector2(44, 28)
			b.tooltip_text = q.text
			if level > max_level:
				b.disabled = true
				b.tooltip_text = InterviewDatabase.level_locked_reason(level)
			elif asked_lvl >= level:
				b.disabled = true
				b.tooltip_text = "Already covered."
			var pr: int = probe
			var lv: int = level
			b.pressed.connect(func():
				var res: Dictionary = hs.ask(_posting_id, _cand_index, pr, lv)
				if not bool(res.get("ok", false)):
					_toast(str(res.get("reason", "")))
				else:
					_log.append(res)
				_refresh()
			)
			lrow.add_child(b)
		var hint := Label.new()
		var q1 = InterviewDatabase.get_question(probe, mini(max_level, 3))
		hint.text = "  \"%s\"" % (q1.text if q1 else "")
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.45, 0.44, 0.40))
		lrow.add_child(hint)

	_line("")
	_build_decision(hs, c)


func _build_decision(hs, c: Candidate) -> void:
	_line("")
	_line("WHAT YOU KNOW", 13, COL_HEADER)
	var any := false
	for trait_id in ["drive", "ego", "rigor", "sociability", "ambition", "reliability"]:
		if c.has_read(trait_id):
			any = true
			_line("  %-12s %s" % [HiringState._trait_label(trait_id),
				c.read_text(trait_id)], 13)
	for key in c.known:
		if str(key).begins_with("talent_"):
			any = true
			var verified: bool = bool((c.known[key] as Dictionary).get("verified", false))
			_line("  %-12s %s %s" % [str(key).replace("talent_", ""),
				c.read_text(str(key)), "✓ tested" if verified else "(their word)"],
				13, COL_GOOD if verified else COL_DIM)
	if not any:
		_line("  Nothing yet.", 13, COL_DIM)

	_line("")
	var idx: int = _cand_index
	_btn("Hire %s" % c.person.employee_name, func():
		var res: Dictionary = hs.hire(_posting_id, idx)
		_toast(str(res.get("reason", "Hired.")))
		_view = View.APPLICANTS
		_refresh()
	, 260)
	_btn("Keep on file (6 months)", func():
		hs.keep_on_file(_posting_id, idx)
		_view = View.APPLICANTS
		_refresh()
	, 260)
	_btn("Pass", func():
		hs.pass_on(_posting_id, idx)
		_view = View.APPLICANTS
		_refresh()
	, 260)


# ─── On file ─────────────────────────────────────────────────────────────────

func _build_file() -> void:
	var hs = _hiring()
	_header.text = "ON FILE"
	_btn("‹ Back", func():
		_view = View.POSTINGS
		_refresh()
	, 140)
	_line("")
	_line("People you liked but had no opening for. Everything you learned " +
		"about them is kept — a filed candidate you interviewed properly is " +
		"worth more than a fresh stranger.", 13)
	_line("")

	var today := _today()
	for i in hs.on_file.size():
		var c: Candidate = hs.on_file[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_body.add_child(row)

		var l := Label.new()
		l.text = "%s — %s · $%d/day · %d days left" % [c.person.employee_name,
			Employee.tier_label(c.person.tier), int(c.person.daily_wage),
			c.days_left_on_file(today)]
		if c.person.can_clean_lines:
			l.text += " · cleans tap lines"
		l.add_theme_font_size_override("font_size", 13)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)

		var idx: int = i
		var b := Button.new()
		b.text = "Hire"
		b.pressed.connect(func():
			var res: Dictionary = hs.hire_from_file(idx)
			_toast(str(res.get("reason", "Hired.")))
			_refresh()
		)
		row.add_child(b)


func _toast(msg: String) -> void:
	if msg == "" or msg == "Hired.":
		return
	var dlg := AcceptDialog.new()
	dlg.dialog_text = msg
	add_child(dlg)
	dlg.popup_centered()
