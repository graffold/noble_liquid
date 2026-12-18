# staff_screen.gd — root of scenes/staff_screen.tscn (a CanvasLayer).
# Launched from the Brewer's Desk computer's Staff tab, following the same
# pattern as recipe_creation.tscn.
#
# ⚠ THE RULE: this screen NEVER reads Employee or Team directly. Every value
# comes from StaffLens.read(), which decides whether the field is visible at
# all, whether the fact has been discovered, and how wrong it looks at the
# player's current Management skill. If you find yourself reaching for
# StaffRoster.get_employee(x).ego here, stop — add a lens field instead.
#
# Three views:
#   FLOOR  — teams as columns along the production chain. The landing view.
#   TEAM   — lead effects, crew, chemistry web, output attribution.
#   PERSON — skills with three caps, personality, the four-part diagnosis,
#            and the single actionable "what they want" line.
#
# Progressive disclosure is NOT special-cased here. Every panel simply asks
# the lens, and draws nothing when the reading isn't visible. On day one with
# two Casuals, that leaves exactly: name, wage, assignment.
extends CanvasLayer

signal closed

enum View { FLOOR, TEAM, PERSON }

const COL_HEADER   := Color(0.95, 0.75, 0.30)
const COL_DIM      := Color(0.60, 0.58, 0.50)
const COL_GOOD     := Color(0.45, 0.85, 0.50)
const COL_WARN     := Color(0.95, 0.70, 0.25)
const COL_BAD      := Color(0.90, 0.35, 0.35)
const COL_PANEL    := Color(0.12, 0.11, 0.10, 0.96)

const HIRING_SCENE: PackedScene = preload("res://scenes/hiring_screen.tscn")

var _view: int = View.FLOOR
var _focus_team: String = ""
var _focus_person: String = ""
## Click-to-pick-up, click-to-place. Not drag: drag is fragile in a
## procedurally built UI and unusable on a controller.
var _carrying: String = ""

var _root: VBoxContainer
var _body: Control
var _header_label: Label
var _breadcrumb: HBoxContainer


func _ready() -> void:
	layer = 11
	# MenuStack.push() pauses the tree; without this the screen's own buttons
	# (Close included) and Esc never get input while it's up.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_chrome()
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	var r = get_node_or_null("/root/StaffRoster")
	if r:
		r.roster_changed.connect(_refresh)
		r.team_changed.connect(func(_t): _refresh())
	_refresh()


func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()


func _roster():
	return get_node_or_null("/root/StaffRoster")


func _lens():
	return get_node_or_null("/root/StaffLens")


# ─── Chrome ──────────────────────────────────────────────────────────────────

func _build_chrome() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06, 0.92)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_constant_override("margin_left", 28)
	panel.add_theme_constant_override("margin_right", 28)
	panel.add_theme_constant_override("margin_top", 22)
	panel.add_theme_constant_override("margin_bottom", 22)
	add_child(panel)

	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 10)
	panel.add_child(_root)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	_root.add_child(top)

	_header_label = Label.new()
	_header_label.text = "STAFF"
	_header_label.add_theme_font_size_override("font_size", 22)
	_header_label.add_theme_color_override("font_color", COL_HEADER)
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_header_label)

	var close_btn := Button.new()
	close_btn.text = "X  Close"
	close_btn.custom_minimum_size = Vector2(110, 34)
	close_btn.pressed.connect(_on_close)
	top.add_child(close_btn)

	_breadcrumb = HBoxContainer.new()
	_breadcrumb.add_theme_constant_override("separation", 6)
	_root.add_child(_breadcrumb)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)


func _on_close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _carrying != "":
			_carrying = ""
			_refresh()
		elif _view != View.FLOOR:
			_view = View.FLOOR
			_refresh()
		else:
			_on_close()
		get_viewport().set_input_as_handled()


# ─── Refresh ─────────────────────────────────────────────────────────────────

func _refresh() -> void:
	if not is_instance_valid(_body):
		return
	for c in _body.get_children():
		c.queue_free()
	for c in _breadcrumb.get_children():
		c.queue_free()

	match _view:
		View.FLOOR:  _build_floor()
		View.TEAM:   _build_team_detail()
		View.PERSON: _build_person_detail()


func _crumb(text: String, target_view: int, team_id: String = "", person_id: String = "") -> void:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.pressed.connect(func():
		_view = target_view
		_focus_team = team_id
		_focus_person = person_id
		_refresh()
	)
	_breadcrumb.add_child(b)


func _hsep() -> void:
	var s := HSeparator.new()
	_body.add_child(s)


func _line(text: String, size: int = 13, color: Color = COL_DIM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(l)
	return l


# ─── View 1: The Floor ───────────────────────────────────────────────────────

func _build_floor() -> void:
	var r = _roster()
	var lens = _lens()
	if r == null or lens == null:
		_line("(Staff system not loaded)")
		return

	var staff: Array = r.all_employees()
	var attention := 0
	for e in staff:
		if (e as Employee).stage() >= Employee.Stage.ASKING:
			attention += 1

	var summary := "Payroll $%d/day     %d on staff  (max %d)" % \
		[int(r.total_daily_wages()), staff.size(), r.max_staff()]
	if attention > 0 and lens.read("mood_word", staff[0].id).visible:
		summary += "     ⚠ %d need attention" % attention
	_line(summary, 14, COL_DIM)
	_hsep()

	# Teams as columns along the production chain. Only drawn once teams
	# actually exist — a two-person brewery sees none of this.
	var team_list: Array = r.all_teams()
	if team_list.is_empty():
		_build_simple_list(staff)
		_build_hire_row()
		return

	var chain := Team.chain()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_body.add_child(row)

	for kind in chain:
		for t in team_list:
			if (t as Team).kind == kind:
				row.add_child(_team_card(t))

	# Handoff friction between adjacent links in the chain.
	if lens.read("handoff_friction", "").visible or true:
		var frictions := []
		for i in range(team_list.size()):
			for j in range(team_list.size()):
				if i == j:
					continue
				var a: Team = team_list[i]
				var b: Team = team_list[j]
				var idx_a := chain.find(a.kind)
				var idx_b := chain.find(b.kind)
				if idx_a >= 0 and idx_b == idx_a + 1:
					var rd = lens.read("handoff_friction", a.id, {"other": b.id})
					if rd.visible and rd.text != "":
						frictions.append("⚡ %s → %s: %s" % [a.team_name, b.team_name, rd.text])
		if not frictions.is_empty():
			_hsep()
			for f in frictions:
				_line(f, 13, COL_WARN)

	_hsep()
	_build_unassigned_row()
	_build_hire_row()


## The day-one view: no teams, no mood, no chemistry. Just people you pay.
func _build_simple_list(staff: Array) -> void:
	if staff.is_empty():
		_line("Nobody on staff yet.", 14)
		return
	var lens = _lens()
	for e in staff:
		var emp: Employee = e
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		_body.add_child(box)

		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 10)
		box.add_child(head)

		var nb := Button.new()
		nb.text = lens.read("name", emp.id).text
		nb.flat = true
		nb.add_theme_font_size_override("font_size", 16)
		nb.pressed.connect(func():
			_view = View.PERSON
			_focus_person = emp.id
			_refresh()
		)
		head.add_child(nb)

		var wage := Label.new()
		wage.text = lens.read("wage", emp.id).text
		wage.add_theme_color_override("font_color", COL_DIM)
		head.add_child(wage)

		var mood = lens.read("mood_word", emp.id)
		if mood.visible:
			var ml := Label.new()
			ml.text = "· " + mood.text
			ml.add_theme_color_override("font_color", _mood_color(str(mood.value)))
			head.add_child(ml)

		var assign := Label.new()
		assign.text = "   Today: " + lens.read("assignment", emp.id).text
		assign.add_theme_font_size_override("font_size", 12)
		assign.add_theme_color_override("font_color", COL_DIM)
		box.add_child(assign)


func _mood_color(word: String) -> Color:
	match word:
		"content":  return COL_GOOD
		"restless": return COL_DIM
		"asking":   return COL_WARN
		"slipping": return COL_BAD
	return COL_BAD


func _team_card(t: Team) -> Control:
	var lens = _lens()
	var r = _roster()
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(190, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_PANEL
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	panel.add_child(col)

	var title := Button.new()
	title.text = t.team_name
	title.flat = true
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", COL_HEADER)
	title.pressed.connect(func():
		_view = View.TEAM
		_focus_team = t.id
		_refresh()
	)
	col.add_child(title)

	# Lead
	var lead_row := _person_chip(t.lead_id, t.id, true)
	col.add_child(lead_row)

	var sep := HSeparator.new()
	col.add_child(sep)

	for cid in t.crew_ids:
		col.add_child(_person_chip(cid, t.id, false))

	# Drop target when carrying someone.
	if _carrying != "" and not t.has_member(_carrying):
		var drop := Button.new()
		drop.text = "▾ place here"
		drop.add_theme_font_size_override("font_size", 12)
		drop.pressed.connect(func(): _place_into(t.id))
		col.add_child(drop)

	var state := Label.new()
	var coh = lens.read("team_cohesion", t.id)
	if coh.visible:
		state.text = coh.text
		state.add_theme_color_override("font_color", _cohesion_color(str(coh.value)))
	elif not t.is_formed():
		state.text = "%d crew — not a team" % t.crew_ids.size()
		state.add_theme_color_override("font_color", COL_DIM)
	else:
		state.text = ""
	state.add_theme_font_size_override("font_size", 12)
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(state)

	# Fission prompt: Filter outgrowing its parent is the moment the org shape
	# forces a new promotion — surface it rather than leaving it invisible.
	if t.crew_ids.size() >= 4 and t.lead_id != "" and r and r.max_lead_slots() > _leads_used():
		var split := Button.new()
		split.text = "Split team…"
		split.add_theme_font_size_override("font_size", 11)
		split.pressed.connect(func(): _do_split(t.id))
		col.add_child(split)

	return panel


func _cohesion_color(word: String) -> Color:
	match word:
		"TIGHT":      return COL_GOOD
		"STEADY":     return COL_GOOD
		"STRAINED":   return COL_WARN
		"FRACTURING": return COL_BAD
	return COL_BAD


func _person_chip(eid: String, tid: String, as_lead: bool) -> Control:
	var lens = _lens()
	var r = _roster()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	if eid == "":
		var none := Label.new()
		none.text = "★ NO LEAD" if as_lead else "—"
		none.add_theme_font_size_override("font_size", 12)
		none.add_theme_color_override("font_color", COL_BAD if as_lead else COL_DIM)
		row.add_child(none)
		if as_lead and _carrying != "":
			var pb := Button.new()
			pb.text = "promote here"
			pb.add_theme_font_size_override("font_size", 11)
			pb.pressed.connect(func(): _promote(tid, _carrying))
			row.add_child(pb)
		return row

	var e = r.get_employee(eid) if r else null
	if e == null:
		return row

	var b := Button.new()
	b.text = ("★ " if as_lead else "  ") + lens.read("name", eid).text
	b.flat = true
	b.add_theme_font_size_override("font_size", 13)
	if as_lead:
		b.add_theme_color_override("font_color", COL_HEADER)
	b.pressed.connect(func():
		if _carrying == eid:
			_carrying = ""
		else:
			_carrying = eid
		_refresh()
	)
	row.add_child(b)

	if _carrying == eid:
		var tag := Label.new()
		tag.text = "◄ moving"
		tag.add_theme_font_size_override("font_size", 10)
		tag.add_theme_color_override("font_color", COL_HEADER)
		row.add_child(tag)

	var mood = lens.read("mood_word", eid)
	if mood.visible and str(mood.value) in ["asking", "slipping", "GIVING NOTICE"]:
		var warn := Label.new()
		warn.text = "⚠"
		warn.add_theme_color_override("font_color", COL_BAD)
		row.add_child(warn)

	return row


func _leads_used() -> int:
	var r = _roster()
	if r == null:
		return 0
	var n := 0
	for t in r.all_teams():
		if (t as Team).lead_id != "":
			n += 1
	return n


func _build_unassigned_row() -> void:
	var r = _roster()
	var lens = _lens()
	var free: Array = r.unassigned()
	if free.is_empty():
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)
	var l := Label.new()
	l.text = "UNASSIGNED"
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", COL_DIM)
	row.add_child(l)
	for e in free:
		var emp: Employee = e
		var b := Button.new()
		b.text = lens.read("name", emp.id).text
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(func():
			_carrying = emp.id if _carrying != emp.id else ""
			_refresh()
		)
		row.add_child(b)


func _build_hire_row() -> void:
	var r = _roster()
	_hsep()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)

	var hire := Button.new()
	hire.text = "Hire…"
	hire.custom_minimum_size = Vector2(120, 32)
	hire.disabled = r.all_employees().size() >= r.max_staff()
	hire.pressed.connect(_open_hiring)
	row.add_child(hire)

	if hire.disabled:
		var cap := Label.new()
		cap.text = "At capacity — raise Management to hire more."
		cap.add_theme_font_size_override("font_size", 12)
		cap.add_theme_color_override("font_color", COL_DIM)
		row.add_child(cap)

	# Teams only become available once there are enough people to need them.
	if r.all_employees().size() >= 4:
		var mk := Button.new()
		mk.text = "New team…"
		mk.custom_minimum_size = Vector2(120, 32)
		mk.pressed.connect(_open_new_team)
		row.add_child(mk)


# ─── View 2: Team detail ─────────────────────────────────────────────────────

func _build_team_detail() -> void:
	var r = _roster()
	var lens = _lens()
	var t = r.get_team(_focus_team) if r else null
	if t == null:
		_view = View.FLOOR
		_refresh()
		return

	_crumb("‹ Floor", View.FLOOR)
	_header_label.text = t.team_name.to_upper() + " TEAM"

	var coh = lens.read("team_cohesion", t.id)
	if coh.visible:
		_line(coh.text, 15, _cohesion_color(str(coh.value)))
	_hsep()

	# ── Lead: consequences, not personality numbers ──────────────────────────
	_line("LEAD", 13, COL_HEADER)
	if t.lead_id == "":
		_line("No lead. The crew improvise — quality floor stays low.", 13, COL_BAD)
	else:
		var lead = r.get_employee(t.lead_id)
		var nb := Button.new()
		nb.text = "★ " + lens.read("name", t.lead_id).text
		nb.flat = true
		nb.add_theme_font_size_override("font_size", 16)
		nb.pressed.connect(func():
			_view = View.PERSON
			_focus_person = t.lead_id
			_refresh()
		)
		_body.add_child(nb)

		var arch = lens.read("archetype", t.lead_id)
		if arch.visible:
			_line("%s · %s" % [Employee.tier_label(lead.tier), arch.text], 12)

		var eff = lens.read("lead_effect", t.id)
		if eff.visible:
			for l in (eff.value as Array):
				_line("  ▸ " + str(l), 13,
					COL_BAD if str(l).begins_with("⚠") else COL_DIM)

	_hsep()

	# ── Crew ────────────────────────────────────────────────────────────────
	_line("CREW", 13, COL_HEADER)
	for cid in t.crew_ids:
		_crew_row(cid)

	_hsep()

	# ── Chemistry web (text form — edges only where notable) ────────────────
	var edges := []
	var ids: Array = t.member_ids()
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var rd = lens.read("chemistry_edge", ids[i], {"other": ids[j]})
			if rd.visible and rd.text != "neutral":
				var a = r.get_employee(ids[i])
				var b = r.get_employee(ids[j])
				if a and b:
					edges.append({"text": "%s  %s  %s" %
						[a.employee_name, _edge_glyph(rd.text), b.employee_name],
						"good": float(rd.value) > 0.0})
	if not edges.is_empty():
		_line("CHEMISTRY", 13, COL_HEADER)
		for ed in edges:
			_line("  " + str(ed["text"]), 13, COL_GOOD if ed["good"] else COL_BAD)
		_hsep()

	# ── Output attribution ──────────────────────────────────────────────────
	var qb = lens.read("quality_band", t.id)
	if qb.visible:
		_line("OUTPUT", 13, COL_HEADER)
		_line("  Quality band  %s      (floor = lead · ceiling = crew)" % qb.text, 13)
		_hsep()

	# ── Actions ─────────────────────────────────────────────────────────────
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	_body.add_child(actions)

	for cid in t.crew_ids:
		var e = r.get_employee(cid)
		if e == null:
			continue
		var pb := Button.new()
		pb.text = "Promote %s" % e.employee_name
		pb.pressed.connect(func(): _confirm_promotion(t.id, cid))
		actions.add_child(pb)


func _edge_glyph(text: String) -> String:
	match text:
		"open conflict": return "══✖══"
		"grates on":     return "──✖──"
		"works well with": return "══✓══"
	return "─────"


func _crew_row(cid: String) -> void:
	var r = _roster()
	var lens = _lens()
	var e = r.get_employee(cid)
	if e == null:
		return

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_body.add_child(row)

	var nb := Button.new()
	nb.text = lens.read("name", cid).text
	nb.flat = true
	nb.add_theme_font_size_override("font_size", 14)
	nb.pressed.connect(func():
		_view = View.PERSON
		_focus_person = cid
		_refresh()
	)
	row.add_child(nb)

	var mood = lens.read("mood_word", cid)
	if mood.visible:
		var ml := Label.new()
		ml.text = mood.text
		ml.add_theme_font_size_override("font_size", 12)
		ml.add_theme_color_override("font_color", _mood_color(str(mood.value)))
		row.add_child(ml)

	var wants = lens.read("wants_line", cid)
	if wants.visible and e.stage() >= Employee.Stage.RESTLESS:
		_line("     \"%s\"" % wants.text, 12, COL_DIM)


# ─── View 3: Person detail ───────────────────────────────────────────────────

func _build_person_detail() -> void:
	var r = _roster()
	var lens = _lens()
	var e = r.get_employee(_focus_person) if r else null
	if e == null:
		_view = View.FLOOR
		_refresh()
		return

	_crumb("‹ Floor", View.FLOOR)
	if e.team_id != "":
		_crumb("‹ Team", View.TEAM, e.team_id)

	_header_label.text = lens.read("name", e.id).text.to_upper()

	var sub := "%s · %s" % [Employee.tier_label(e.tier), lens.read("wage", e.id).text]
	if e.can_clean_lines:
		sub += " · cleans tap lines"
	var arch = lens.read("archetype", e.id)
	if arch.visible:
		sub += " · %s" % arch.text
	_line(sub, 13)
	_hsep()

	# ── Skills: three marks at once — current, self-taught cap, talent cap.
	# The entire learning system readable in one row.
	_line("SKILLS", 13, COL_HEADER)
	var ls = get_node_or_null("/root/LearningSystem")
	if ls:
		var seen := {}
		for sid in e.assigned_stations:
			var skill_id: String = StationDatabase.skill_for(sid)
			if skill_id == "" or seen.has(skill_id):
				continue
			seen[skill_id] = true
			_skill_row(e, skill_id)
		# Also show anything they're notably good at outside their assignment —
		# this is how the player SEES wasted potential.
		for track in ls.TRACKS:
			if float(e.talent.get(track, 0.0)) < 70.0:
				continue
			for skill_id in ls.skills_in_track(track):
				if seen.has(skill_id):
					continue
				var cur = lens.read("skill_current", e.id, {"skill": skill_id})
				if cur.visible and float(ls.skill(skill_id, e.id)) > 1.0:
					seen[skill_id] = true
					_skill_row(e, skill_id)
	_hsep()

	# ── Personality ─────────────────────────────────────────────────────────
	var any_axis := false
	for axis in ["drive", "ego", "rigor", "sociability", "reliability"]:
		var rd = lens.read("personality", e.id, {"axis": axis})
		if not rd.visible:
			continue
		if not any_axis:
			_line("PERSONALITY", 13, COL_HEADER)
			any_axis = true
		var poles: Array = StaffLens.AXIS_POLES[axis]
		var pos: int = clampi(int(float(rd.value) / 10.0), 0, 9)
		var bar := ""
		for i in 10:
			bar += "●" if i == pos else "─"
		_line("  %-16s %s %s %s" % [axis.capitalize(), poles[0], bar, poles[1]], 12)
	if any_axis:
		_hsep()

	# ── The diagnosis ───────────────────────────────────────────────────────
	var shown_any := false
	for key in ["growth", "utilization", "variety", "chemistry"]:
		var rd = lens.read("fulfil_" + key, e.id)
		if not rd.visible:
			continue
		if not shown_any:
			_line("WHY", 13, COL_HEADER)
			shown_any = true
		var col := COL_GOOD
		if str(rd.value) == "⚠": col = COL_WARN
		elif str(rd.value) == "✖": col = COL_BAD
		_line("  %-14s %s" % [key.capitalize(), rd.text], 13, col)

	var wants = lens.read("wants_line", e.id)
	if wants.visible:
		_line("  ▸ THEY WANT: %s" % wants.text, 14, COL_HEADER)
	elif shown_any:
		_line("  (Learn more about managing people to read what they need.)", 12, COL_DIM)
	_hsep()

	_build_person_actions(e)


func _skill_row(e: Employee, skill_id: String) -> void:
	var lens = _lens()
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return
	var cur = lens.read("skill_current", e.id, {"skill": skill_id})
	if not cur.visible:
		return
	var cap = lens.read("talent_cap", e.id, {"skill": skill_id})

	var v: float = ls.skill(skill_id, e.id)
	var filled: int = clampi(int(v / 8.33), 0, 12)
	var bar := ""
	for i in 12:
		bar += "▓" if i < filled else "░"

	var txt := "  %-22s %s  %-8s" % [ls.display_name(skill_id), bar, cur.text]
	if cap.visible:
		txt += "  ┊self %d   ┊talent %s" % [int(ls.PRACTICE_CEILING), cap.text]
	else:
		txt += "  ┊self %d" % int(ls.PRACTICE_CEILING)
	_line(txt, 12)


func _build_person_actions(e: Employee) -> void:
	var r = _roster()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)

	var teach := Button.new()
	teach.text = "Instruct…"
	teach.pressed.connect(func(): _open_instruct(e.id))
	row.add_child(teach)

	var transfer := Button.new()
	transfer.text = "Transfer…"
	transfer.pressed.connect(func():
		_carrying = e.id
		_view = View.FLOOR
		_refresh()
	)
	row.add_child(transfer)

	var raise_btn := Button.new()
	raise_btn.text = "Raise ($%d)" % int(e.daily_wage * 0.15)
	raise_btn.pressed.connect(func():
		e.bonus(e.daily_wage * 0.15)
		e.daily_wage = round(e.daily_wage * 1.15)
		_refresh()
	)
	row.add_child(raise_btn)

	var fire := Button.new()
	fire.text = "Let go"
	fire.pressed.connect(func():
		r.fire(e.id)
		_view = View.FLOOR
		_refresh()
	)
	row.add_child(fire)


# ─── Actions ─────────────────────────────────────────────────────────────────

func _place_into(tid: String) -> void:
	var r = _roster()
	var lens = _lens()
	if _carrying == "":
		return
	# Preview before commit — but ONLY once the player has earned it. Early
	# game you make the move and find out over the next three weeks.
	if lens.can_preview():
		var lines: Array = lens.preview_transfer(_carrying, tid)
		if not lines.is_empty():
			_show_preview("Move %s?" % r.get_employee(_carrying).employee_name,
				lines, func():
					r.assign_to_team(_carrying, tid)
					_carrying = ""
					_refresh())
			return
	r.assign_to_team(_carrying, tid)
	_carrying = ""
	_refresh()


func _confirm_promotion(tid: String, eid: String) -> void:
	var r = _roster()
	var lens = _lens()
	if lens.can_preview():
		var lines: Array = lens.preview_promotion(tid, eid)
		if not lines.is_empty():
			_show_preview("Promote %s to lead?" % r.get_employee(eid).employee_name,
				lines, func(): _promote(tid, eid))
			return
	_promote(tid, eid)


func _promote(tid: String, eid: String) -> void:
	var r = _roster()
	if not r.promote_lead(tid, eid):
		_toast("No lead slots left — raise Management to run more teams.")
	_carrying = ""
	_refresh()


## The forecast panel. This is the payoff of the Management line: the
## transition from deciding blind to seeing three moves ahead.
func _show_preview(title: String, lines: Array, on_confirm: Callable) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = title
	dlg.dialog_hide_on_ok = true
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	for l in lines:
		var lb := Label.new()
		var good: bool = bool((l as Dictionary).get("good", true))
		lb.text = "  %s %s" % ["✓" if good else "✖", str((l as Dictionary).get("text", ""))]
		lb.add_theme_color_override("font_color", COL_GOOD if good else COL_BAD)
		lb.add_theme_font_size_override("font_size", 13)
		v.add_child(lb)
	dlg.add_child(v)
	dlg.add_cancel_button("Cancel")
	dlg.confirmed.connect(func():
		on_confirm.call()
		dlg.queue_free()
	)
	add_child(dlg)
	dlg.popup_centered(Vector2i(520, 260))


func _do_split(tid: String) -> void:
	var r = _roster()
	var t = r.get_team(tid)
	if t == null or t.crew_ids.size() < 2:
		return
	# Move the lead's loudest detractor and their faction out — splitting is
	# the CORRECT answer to two strong headstrong workers.
	var move: Array = []
	if not t.factions.is_empty() and (t.factions[1] as Array).size() > 0:
		move = (t.factions[1] as Array).duplicate()
	else:
		move = [t.crew_ids[t.crew_ids.size() - 1]]
	r.split_team(tid, move, t.kind, t.team_name + " B")
	_refresh()


## Hiring is its own screen now — post a job, wait out the lead time, then
## interview. You no longer conjure three strangers out of nowhere.
func _open_hiring() -> void:
	var page = HIRING_SCENE.instantiate()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
			_refresh()
	)
	get_tree().current_scene.add_child(page)


func _mgmt_skill() -> float:
	var ls = get_node_or_null("/root/LearningSystem")
	return ls.skill("management") if ls else 0.0


func _open_new_team() -> void:
	var r = _roster()
	var dlg := AcceptDialog.new()
	dlg.title = "New team"
	var v := VBoxContainer.new()
	for kind in Team.chain():
		var exists := false
		for t in r.all_teams():
			if (t as Team).kind == kind:
				exists = true
		if exists:
			continue
		var b := Button.new()
		b.text = Team.kind_label(kind)
		b.pressed.connect(func():
			r.create_team(kind)
			dlg.queue_free()
			_refresh()
		)
		v.add_child(b)
	dlg.add_child(v)
	add_child(dlg)
	dlg.popup_centered(Vector2i(360, 300))


func _open_instruct(eid: String) -> void:
	var r = _roster()
	var ls = get_node_or_null("/root/LearningSystem")
	var e = r.get_employee(eid)
	if ls == null or e == null:
		return
	var dlg := AcceptDialog.new()
	dlg.title = "Teach %s" % e.employee_name
	var v := VBoxContainer.new()

	var seen := {}
	for sid in e.assigned_stations:
		var skill_id: String = StationDatabase.skill_for(sid)
		if skill_id == "" or seen.has(skill_id):
			continue
		seen[skill_id] = true
		var mine: float = ls.skill(skill_id)
		var b := Button.new()
		b.text = "%s  (you: %d)" % [ls.display_name(skill_id), int(mine)]
		b.disabled = mine < 50.0
		b.pressed.connect(func():
			var res: Dictionary = r.instruct(eid, skill_id)
			if not bool(res.get("ok", false)):
				_toast(str(res.get("reason", "")))
			dlg.queue_free()
			_refresh()
		)
		v.add_child(b)

	if seen.is_empty():
		var l := Label.new()
		l.text = "Assign them to a station first."
		v.add_child(l)

	dlg.add_child(v)
	add_child(dlg)
	dlg.popup_centered(Vector2i(400, 300))


func _toast(msg: String) -> void:
	if msg == "":
		return
	var dlg := AcceptDialog.new()
	dlg.dialog_text = msg
	add_child(dlg)
	dlg.popup_centered()
