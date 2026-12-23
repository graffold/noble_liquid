# planner_screen.gd — root of scenes/planner_screen.tscn (a CanvasLayer).
# The weekly planner. Opened from the Brewer's Desk Planner tab, and
# auto-opened on the first morning of a new week.
#
# The week as seven rows: date, weather (for farming), what's landing that day,
# and the focus you mean to give it. Obligations are suggestions — one button
# drafts the whole week from them, and you adjust from there.
#
# With staff, a second panel assigns each worker a focus for the week. That
# panel is honestly labelled: delegation isn't built, so the rota is a plan the
# game will follow once workers can actually run stations.
extends CanvasLayer
class_name PlannerScreen

signal closed

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_TODAY  := Color(0.55, 0.75, 1.0)

var _anchor_day: int = -1     # any day in the week being planned
var _body: VBoxContainer
var _header: Label
var _prev_btn: Button


func _ready() -> void:
	layer = 11
	process_mode = Node.PROCESS_MODE_ALWAYS   # it pauses the tree itself (MenuStack)
	var wp = get_node_or_null("/root/WeeklyPlan")
	if wp:
		_anchor_day = wp.current_week_start()
		wp.mark_prompt_seen()
	_build_chrome()
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_refresh()


func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()


func _wp():
	return get_node_or_null("/root/WeeklyPlan")


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 1


# ─── Chrome ──────────────────────────────────────────────────────────────────

func _build_chrome() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06, 0.94)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	for m in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		panel.add_theme_constant_override(m, 24)
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	_header = Label.new()
	_header.text = "THE WEEK AHEAD"
	_header.add_theme_font_size_override("font_size", 22)
	_header.add_theme_color_override("font_color", COL_HEADER)
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_header)

	# Plan ahead: step to next week (and back, never before this week).
	_prev_btn = Button.new()
	_prev_btn.text = "◀ Prev week"
	_prev_btn.custom_minimum_size = Vector2(110, 34)
	_prev_btn.pressed.connect(func(): _shift_week(-1))
	top.add_child(_prev_btn)
	var next_btn := Button.new()
	next_btn.text = "Next week ▶"
	next_btn.custom_minimum_size = Vector2(110, 34)
	next_btn.pressed.connect(func(): _shift_week(1))
	top.add_child(next_btn)

	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(110, 34)
	done.pressed.connect(func():
		closed.emit()
		queue_free()
	)
	top.add_child(done)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 5)
	scroll.add_child(_body)


func _shift_week(dir: int) -> void:
	var wp = _wp()
	if wp == null:
		return
	_anchor_day = maxi(wp.current_week_start(), WeeklyPlan.week_start_of(_anchor_day) + dir * WeeklyPlan.DAYS_PER_WEEK)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		closed.emit()
		queue_free()
		get_viewport().set_input_as_handled()


func _line(text: String, size: int = 13, color: Color = COL_DIM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(l)
	return l


# ─── Refresh ─────────────────────────────────────────────────────────────────

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()

	var wp = _wp()
	if wp == null:
		_line("(Weekly planner not loaded)")
		return

	if _prev_btn:
		_prev_btn.disabled = WeeklyPlan.week_start_of(_anchor_day) <= wp.current_week_start()
	var days: Array = WeeklyPlan.week_days(_anchor_day)
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		var first: Dictionary = _md(days[0])
		var last: Dictionary = _md(days[days.size() - 1])
		_header.text = "WEEK OF %s %d" % [_month_name(int(first["month"])), int(first["day"])]

	# Obligations for the week, bucketed by day.
	var obligs: Array = wp.obligations_for_week(_anchor_day)
	var by_day: Dictionary = {}
	for o in obligs:
		var day: int = o.total_day
		var arr: Array = by_day.get(day, [])
		arr.append(o)
		by_day[day] = arr

	# "Apply suggestions" — draft the whole week from what's landing.
	var suggest_count := 0
	for o in obligs:
		if o.suggested_focus != WeeklyPlan.Focus.UNSET and wp.get_focus(o.total_day) == WeeklyPlan.Focus.UNSET:
			suggest_count += 1
	var apply_btn := Button.new()
	apply_btn.text = "Draft from what's due (%d day%s)" % [suggest_count,
		"" if suggest_count == 1 else "s"]
	apply_btn.disabled = suggest_count == 0
	apply_btn.pressed.connect(func():
		wp.apply_suggestions(_anchor_day)
		_refresh()
	)
	_body.add_child(apply_btn)
	_line("Day sets the rules: how many batches you can brew and whether the taproom opens tonight. Plan is just your note for the crew.", 12, COL_DIM)
	_line("")

	# ── The seven days ──────────────────────────────────────────────────────
	for day in days:
		_day_row(day, by_day.get(day, []), wp)

	# ── Events ──────────────────────────────────────────────────────────────
	_line("")
	_build_events_section()

	# ── Workers ─────────────────────────────────────────────────────────────
	_line("")
	_build_worker_section(wp)


func _day_row(day: int, obligs: Array, wp) -> void:
	var is_today: bool = day == _today()
	var is_past: bool = day < _today()

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.12, 0.11, 0.95) if not is_today \
		else Color(0.14, 0.16, 0.22, 0.97)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	_body.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)

	# Header line: weekday + date + weather.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)

	var md: Dictionary = _md(day)
	var name_lbl := Label.new()
	name_lbl.text = "%s %d%s" % [_weekday(day), int(md["day"]),
		"   · today" if is_today else ("   · past" if is_past else "")]
	name_lbl.add_theme_font_size_override("font_size", 15)
	name_lbl.add_theme_color_override("font_color",
		COL_TODAY if is_today else (COL_DIM if is_past else COL_HEADER))
	name_lbl.custom_minimum_size = Vector2(180, 0)
	head.add_child(name_lbl)

	var wx: Dictionary = wp.forecast_for_day(day)
	if not wx.is_empty():
		var wm = get_node_or_null("/root/WeatherManager")
		var cond: int = int(wx.get("condition", -1))
		var icon: String = wm.condition_icon(cond) if wm and wm.has_method("condition_icon") else ""
		var cname: String = wm.condition_name(cond) if wm and wm.has_method("condition_name") else ""
		var wlbl := Label.new()
		wlbl.text = "%s %s  %.0f°F" % [icon, cname, float(wx.get("air_temp_f", 0.0))]
		wlbl.add_theme_font_size_override("font_size", 12)
		wlbl.add_theme_color_override("font_color", COL_DIM)
		head.add_child(wlbl)

	# What's landing.
	if not obligs.is_empty():
		for o in obligs:
			var ob = o
			var mark := _kind_glyph(ob.kind)
			_row_line(col, "  %s %s — %s" % [mark, ob.title, ob.detail],
				12, _kind_color(ob.kind))

	# Day type (12-13) — this one is BINDING (DayPlan): how many batches you can
	# brew today and whether the taproom opens tonight.
	_build_day_type_row(col, day, is_past)

	# Focus picker.
	var pick := HBoxContainer.new()
	pick.add_theme_constant_override("separation", 4)
	col.add_child(pick)
	var cur: int = wp.get_focus(day)
	var lead := Label.new()
	lead.text = "  Plan:"
	lead.add_theme_font_size_override("font_size", 12)
	lead.add_theme_color_override("font_color", COL_DIM)
	pick.add_child(lead)
	for focus in WeeklyPlan.all_focuses():
		var b := Button.new()
		b.text = WeeklyPlan.focus_label(focus)
		b.custom_minimum_size = Vector2(0, 26)
		b.add_theme_font_size_override("font_size", 11)
		b.toggle_mode = true
		b.button_pressed = cur == focus
		var d: int = day
		var f: int = focus
		b.pressed.connect(func():
			wp.set_focus(d, WeeklyPlan.Focus.UNSET if wp.get_focus(d) == f else f)
			_refresh()
		)
		pick.add_child(b)

	# Which recipe, and who's brewing it — only matters once a day is
	# actually set to Brew. A recipe here + someone's weekly focus set to
	# "brewing" (see the crew section below) is what lets BrewhouseManager
	# auto-brew it that morning without you.
	if cur == WeeklyPlan.Focus.BREW:
		_build_recipe_picker_row(col, wp, day)

	# Which item, and who's building it — only matters once a day is set to
	# Workshop. An item here + someone's weekly focus set to "trades" is what
	# lets CraftingAutomation start that batch off-screen (see
	# CraftingAutomation._try_auto_craft()).
	if cur == WeeklyPlan.Focus.CRAFT:
		_build_craft_picker_row(col, wp, day)


## Brew + Errand / Double Brew / Errands + Taproom for one day (DayPlan).
func _build_day_type_row(col: VBoxContainer, day: int, is_past: bool) -> void:
	var dp = get_node_or_null("/root/DayPlan")
	if dp == null:
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	col.add_child(row)
	var lead := Label.new()
	lead.text = "  Day:"
	lead.add_theme_font_size_override("font_size", 12)
	lead.add_theme_color_override("font_color", COL_HEADER)
	row.add_child(lead)
	var cur: String = dp.plan_for(day)
	for t in dp.DAY_TYPES:
		var b := Button.new()
		var ty: String = t
		b.text = dp.type_name(ty)
		b.custom_minimum_size = Vector2(0, 28)
		b.add_theme_font_size_override("font_size", 12)
		b.toggle_mode = true
		b.button_pressed = cur == ty
		var why: String = dp.can_set(day, ty)
		b.disabled = is_past or (why != "" and cur != ty)
		b.tooltip_text = dp.type_blurb(ty) + ("" if why == "" else "\n" + why)
		if cur == ty:
			b.add_theme_color_override("font_color", COL_TODAY)
			b.add_theme_color_override("font_pressed_color", COL_TODAY)
		var d: int = day
		b.pressed.connect(func():
			dp.set_plan(d, ty)
			_refresh()
		)
		row.add_child(b)
	# Say what the picked day means — tooltips never show on a controller.
	var info: String = dp.type_blurb(cur)
	if day == _today():
		var left: int = dp.brews_left_today()
		info += "  (%d brew%s left today)" % [left, "" if left == 1 else "s"]
	_row_line(col, "    " + info, 11, COL_DIM)

func _build_recipe_picker_row(col: VBoxContainer, wp, day: int) -> void:
	var lib = get_node_or_null("/root/RecipeLibrary")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	col.add_child(row)
	var lead2 := Label.new()
	lead2.text = "  Recipe:"
	lead2.add_theme_font_size_override("font_size", 12)
	lead2.add_theme_color_override("font_color", COL_DIM)
	row.add_child(lead2)
	if lib == null or lib.recipes.is_empty():
		var none_lbl := Label.new()
		none_lbl.text = "(no saved recipes yet)"
		none_lbl.add_theme_font_size_override("font_size", 12)
		none_lbl.add_theme_color_override("font_color", COL_DIM)
		row.add_child(none_lbl)
		return
	var opt := OptionButton.new()
	opt.add_item("— none —")
	opt.set_item_metadata(0, "")
	var cur_recipe: String = wp.get_day_recipe(day)
	var selected_idx := 0
	for r in lib.recipes:
		var rname: String = String((r as Dictionary).get("name", ""))
		opt.add_item(rname)
		var idx := opt.item_count - 1
		opt.set_item_metadata(idx, rname)
		if rname == cur_recipe:
			selected_idx = idx
	opt.select(selected_idx)
	var d: int = day
	opt.item_selected.connect(func(idx: int):
		wp.set_day_recipe(d, String(opt.get_item_metadata(idx)))
	)
	row.add_child(opt)


## Every item the Workshop can currently build, across all three stations
## (Wood Shop / Metal Shop / Glass auto-shape line), each labelled so it's
## clear which bench it lands on.
func _craftable_items() -> Array:
	var out: Array = []
	var stations := [
		["/root/WoodworkingState",    "Wood"],
		["/root/MetalShopState",      "Metal"],
		["/root/GlassAutoShapeState", "Glass"],
	]
	for pair in stations:
		var st = get_node_or_null(pair[0])
		if st == null or not st.has_method("available_recipes"):
			continue
		for r in st.available_recipes():
			out.append({"output": r.output, "label": "%s — %s" % [pair[1], r.display_name]})
	return out


func _build_craft_picker_row(col: VBoxContainer, wp, day: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	col.add_child(row)
	var lead2 := Label.new()
	lead2.text = "  Build:"
	lead2.add_theme_font_size_override("font_size", 12)
	lead2.add_theme_color_override("font_color", COL_DIM)
	row.add_child(lead2)
	var items := _craftable_items()
	if items.is_empty():
		var none_lbl := Label.new()
		none_lbl.text = "(nothing craftable yet)"
		none_lbl.add_theme_font_size_override("font_size", 12)
		none_lbl.add_theme_color_override("font_color", COL_DIM)
		row.add_child(none_lbl)
		return
	var opt := OptionButton.new()
	opt.add_item("— none —")
	opt.set_item_metadata(0, "")
	var cur_item: String = wp.get_day_craft_item(day)
	var selected_idx := 0
	for it in items:
		var d: Dictionary = it
		opt.add_item(String(d.get("label", "")))
		var idx := opt.item_count - 1
		opt.set_item_metadata(idx, String(d.get("output", "")))
		if String(d.get("output", "")) == cur_item:
			selected_idx = idx
	opt.select(selected_idx)
	var day2: int = day
	opt.item_selected.connect(func(idx: int):
		wp.set_day_craft_item(day2, String(opt.get_item_metadata(idx)))
	)
	row.add_child(opt)


func _row_line(parent: VBoxContainer, text: String, size: int, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)


func _kind_glyph(kind: String) -> String:
	match kind:
		"yeast":   return "🧫"
		"harvest": return "🌾"
		"fest", "cup": return "🏆"
		"filter":  return "⧖"
		"dry_hop": return "🌿"
	return "•"


func _kind_color(kind: String) -> Color:
	match kind:
		"yeast", "brew": return COL_WARN
		"harvest":       return COL_GOOD
		"fest", "cup":   return COL_HEADER
	return COL_DIM


# ─── Workers ─────────────────────────────────────────────────────────────────

func _build_worker_section(wp) -> void:
	var roster = get_node_or_null("/root/StaffRoster")
	if roster == null:
		return
	var staff: Array = roster.all_employees()
	if staff.is_empty():
		return

	var ws: int = WeeklyPlan.week_start_of(_anchor_day)
	var this_week: bool = ws == wp.current_week_start()
	_line("THIS WEEK'S CREW" if this_week else "CREW FOR THIS WEEK (PLANNED AHEAD)", 14, COL_HEADER)
	var carry: String = "" if wp.week_has_own_rota(ws) else \
		"  Nothing changed for this week yet — it carries over the last rota you set."
	_line("Assign each person a focus for the week. Brewing, farm and trades crews " +
		"do their jobs each morning; a rota stays in place week to week until you change it." + carry, 12, COL_DIM)

	# Choices: the seven skill tracks (a team focus). Kept coarse on purpose.
	var tracks := ["brewing", "cellar", "filter", "packaging", "farm", "trades", "front"]
	for e in staff:
		var emp: Employee = e
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_body.add_child(row)

		var nm := Label.new()
		nm.text = emp.employee_name
		nm.custom_minimum_size = Vector2(150, 0)
		nm.add_theme_font_size_override("font_size", 13)
		row.add_child(nm)

		var cur: String = wp.get_worker_focus(emp.id, ws)
		for track in tracks:
			var b := Button.new()
			b.text = track.capitalize()
			b.custom_minimum_size = Vector2(0, 24)
			b.add_theme_font_size_override("font_size", 10)
			b.toggle_mode = true
			b.button_pressed = cur == track
			var eid: String = emp.id
			var tk: String = track
			b.pressed.connect(func():
				wp.set_worker_focus(eid, "" if wp.get_worker_focus(eid, ws) == tk else tk, ws)
				_refresh()
			)
			row.add_child(b)


# ─── Events (TaproomEvents skill tree) ──────────────────────────────────────

func _te():
	return get_node_or_null("/root/TaproomEventsState")


func _date_label(day: int) -> String:
	var md: Dictionary = _md(day)
	return "%s %s %d" % [_weekday(day), _month_name(int(md["month"])), int(md["day"])]


func _style_label(style: String) -> String:
	return style.replace("_", " ").capitalize()


func _build_events_section() -> void:
	var tes = _te()
	if tes == null:
		return
	_line("EVENTS", 14, COL_HEADER)
	_line("Private bookings, nights you host yourself, and a bottle release.", 12, COL_DIM)

	if tes.pending_offer != null:
		_build_offer_card(tes)
	elif not tes.accepted_events.is_empty():
		pass   # nothing pending — the booked events below say enough
	else:
		_line("No booking requests right now.", 12, COL_DIM)

	for e in tes.accepted_events:
		_build_accepted_event_row(tes, e)

	_build_tonight_card(tes)
	_build_bottle_release_card(tes)


func _build_offer_card(tes) -> void:
	var o = tes.pending_offer
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.20, 0.15, 0.09, 0.95)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	_body.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)

	_row_line(col, "🎉 %s — someone wants to rent the taproom" % o.event_type, 13, COL_HEADER)
	var weekday_note := ""
	if _is_weekday_calc(o.proposed_day):
		weekday_note = "  (a weekday — no brewing that day)"
	_row_line(col, "  Proposed date: %s%s" % [_date_label(o.proposed_day), weekday_note], 12, COL_DIM)
	if o.required_style != "":
		_row_line(col, "  Wants %s on tap" % _style_label(o.required_style), 12, COL_WARN)
	_row_line(col, "  Offer open until day %d" % o.expires_day, 11, COL_DIM)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	col.add_child(btn_row)

	var fee_btn := Button.new()
	fee_btn.text = "Accept — $%.0f upfront" % o.fee_amount
	fee_btn.pressed.connect(func():
		tes.accept_offer("fee")
		_refresh()
	)
	btn_row.add_child(fee_btn)

	var presell_btn := Button.new()
	presell_btn.text = "Accept — pre-sell %d pints" % o.presell_min_pints
	presell_btn.pressed.connect(func():
		tes.accept_offer("presell")
		_refresh()
	)
	btn_row.add_child(presell_btn)

	var decline_btn := Button.new()
	decline_btn.text = "Decline"
	decline_btn.pressed.connect(func():
		tes.decline_offer()
		_refresh()
	)
	btn_row.add_child(decline_btn)


func _build_accepted_event_row(tes, e) -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.15, 0.11, 0.95)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	_body.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)

	var pay_label: String = ("$%.0f upfront" % e.fee_amount) if e.payment_model == "fee" \
		else ("pre-sold %d pints" % e.presell_min_pints)
	_row_line(col, "✅ %s booked — %s (%s)" % [e.event_type, _date_label(e.day), pay_label],
		13, COL_GOOD)
	if e.required_style != "":
		_row_line(col, "  Wants %s on tap" % _style_label(e.required_style), 11, COL_WARN)
	if e.payment_model == "presell":
		_row_line(col, "  Pints sold so far today: %d / %d" % [e.pints_sold, e.presell_min_pints],
			11, COL_DIM)

	if tes.can_reschedule():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		col.add_child(row)
		var back_btn := Button.new()
		back_btn.text = "◀ A day earlier"
		back_btn.pressed.connect(func():
			tes.reschedule_event(e, -1)
			_refresh()
		)
		row.add_child(back_btn)
		var fwd_btn := Button.new()
		fwd_btn.text = "A day later ▶"
		fwd_btn.pressed.connect(func():
			tes.reschedule_event(e, 1)
			_refresh()
		)
		row.add_child(fwd_btn)


## Tonight's self-hosted entertainment or tap takeover — either what's already
## on, or the options to start one (both share ONE slot per night — see
## TaproomEventsState.can_host_tonight()).
func _build_tonight_card(tes) -> void:
	if not tes.hosted_tonight.is_empty() and int(tes.hosted_tonight.get("day", -1)) == _today():
		_build_hosted_tonight_row(tes)
		return

	var types: Array = tes.available_entertainment_types()
	var partners: Array = tes.available_tap_takeover_partners()
	if types.is_empty() and partners.is_empty():
		return   # nothing unlocked yet
	if not tes.can_host_tonight():
		_line("Tonight's already spoken for.", 12, COL_DIM)
		return

	_line("HOST SOMETHING TONIGHT", 13, COL_HEADER)
	if not types.is_empty():
		_build_entertainment_row(tes, types)
	if not partners.is_empty():
		_build_tap_takeover_row(tes, partners)


func _build_hosted_tonight_row(tes) -> void:
	var kind: String = str(tes.hosted_tonight.get("kind", ""))
	if kind == "entertainment":
		var t: String = str(tes.hosted_tonight.get("type", ""))
		var success: bool = bool(tes.hosted_tonight.get("success", false))
		var verdict: String = "packed the place out" if success else "was a quiet night"
		_line("🎤 %s tonight — %s" % [t, verdict], 13, COL_HEADER if success else COL_DIM)
	elif kind == "tap_takeover":
		var npc_name: String = str(tes.hosted_tonight.get("npc_name", ""))
		_line("🍻 Tap takeover tonight — pouring %s's beer" % npc_name, 13, COL_HEADER)


func _build_entertainment_row(tes, types: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_body.add_child(row)
	for t in types:
		var event_type: String = str(t.get("type", ""))
		var cost: float = float(t.get("cost", 0.0))
		var chance: float = float(t.get("chance", 0.0))
		var btn := Button.new()
		btn.text = "%s — $%.0f (%.0f%% it draws a crowd)" % [event_type, cost, chance * 100.0]
		var et: String = event_type
		btn.pressed.connect(func():
			tes.host_entertainment_night(et)
			_refresh()
		)
		row.add_child(btn)


func _build_tap_takeover_row(tes, partners: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_body.add_child(row)

	var picker := OptionButton.new()
	for npc_name in partners:
		picker.add_item(str(npc_name))
	row.add_child(picker)

	var btn := Button.new()
	btn.text = "Tap takeover — $%.0f" % tes.TAP_TAKEOVER_COST
	btn.pressed.connect(func():
		if picker.selected >= 0 and picker.selected < partners.size():
			tes.host_tap_takeover(partners[picker.selected])
			_refresh()
	)
	row.add_child(btn)


## How keen people are, and so how big a line to plan for.
## Only a suggestion: you can run the table and the taps yourself, just not comfortably.
func _bartender_tip() -> void:
	var sr = get_node_or_null("/root/StaffRoster")
	if sr and sr.bartenders().is_empty():
		_line("Tip: hire a bartender first (Staff > Hire). They pour pints in the taproom while you sell bottles at the table.", 12, COL_WARN)
	elif sr and sr.employees.size() == 1:
		_line("Tip: %s will have the taproom. Hire one more person to give tours or pour pints for the line." % sr.employees.values()[0].employee_name, 12, COL_WARN)


func _hype_line(tes) -> void:
	_line("Release hype: %d of 100. %s." % [roundi(tes.release_hype), ReleaseHype.word(tes.release_hype)], 12, COL_DIM)


func _last_release_line(tes) -> void:
	var st: Dictionary = tes.last_release
	if st.is_empty():
		return
	_line("Last release: %d %s of %s for $%.0f%s. Tip: %s" % [int(st.get("sold", 0)), str(st.get("units", "bottles")),
		str(st.get("beer", "beer")), float(st.get("revenue", 0.0)), ", sold out" if bool(st.get("sold_out", false)) else "",
		ReleaseHype.tip(st)], 12, COL_DIM)


func _build_bottle_release_card(tes) -> void:
	if not tes.bottle_release.is_empty():
		var day: int = int(tes.bottle_release.get("day", 0))
		var style: String = str(tes.bottle_release.get("style", ""))
		_line("🍾 Bottle release: %s on %s" % [_style_label(style), _date_label(day)],
			13, COL_HEADER)
		_hype_line(tes)
		_bartender_tip()
		if bool(tes.bottle_release.get("done", false)):
			_last_release_line(tes)
		else:
			_line("The folding table and serving station are out in the brewery. Put it in front of a pallet of full cases (bottles or cans), and set your price. Opening the taproom starts the release.", 12, COL_DIM)
		return

	if not tes.can_schedule_bottle_release():
		return   # Beer Release Party not unlocked yet

	_line("🍾 Plan a bottle release — needs to be booked well in advance.", 13, COL_HEADER)
	_hype_line(tes)
	_bartender_tip()
	_last_release_line(tes)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_body.add_child(row)

	var picker := OptionButton.new()
	for style in tes.available_styles():
		picker.add_item(_style_label(style))
	row.add_child(picker)

	var styles: Array = tes.available_styles()
	# Recipes marked "Bottle release" when they were written: start on the newest one.
	var lib = get_node_or_null("/root/RecipeLibrary")
	var marked: Array = lib.recipes.filter(func(r): return bool(r.get("bottle_release", false))) if lib else []
	if not marked.is_empty():
		_line("Your release recipes: %s" % ", ".join(PackedStringArray(marked.map(func(r): return str(r.get("name", ""))))), 12, COL_DIM)
		picker.select(ReleaseDay.closest_style(str(marked[-1].get("style", "")), styles))
	var lead_days: int = tes.BOTTLE_RELEASE_LEAD_DAYS
	var release_day: int = _today() + lead_days
	var schedule_btn := Button.new()
	schedule_btn.text = "Schedule for %s" % _date_label(release_day)
	schedule_btn.pressed.connect(func():
		if picker.selected >= 0 and picker.selected < styles.size():
			tes.schedule_bottle_release(styles[picker.selected], release_day)
			_refresh()
	)
	row.add_child(schedule_btn)


## Same weekday math as TimeManager.is_weekend(), for an arbitrary future day.
func _is_weekday_calc(total_day: int) -> bool:
	return (total_day - 1) % 7 < 5


# ─── Date helpers ────────────────────────────────────────────────────────────

func _md(total_day: int) -> Dictionary:
	var day_in_year: int = ((total_day - 1) % 364)
	return {"month": day_in_year / 28 + 1, "day": day_in_year % 28 + 1}


func _weekday(total_day: int) -> String:
	var names := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
	return names[(total_day - 1) % 7]


func _month_name(m: int) -> String:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and "MONTH_NAMES" in tm:
		var arr: Array = tm.MONTH_NAMES
		if m >= 1 and m <= arr.size():
			return str(arr[m - 1])
	return "Month %d" % m
