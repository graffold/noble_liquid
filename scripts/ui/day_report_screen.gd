# day_report_screen.gd
# End-of-day report shown when the player goes to bed: how the day went —
# pints sold, money made, expenses, profit. Built to grow: a "word on the
# street" section (complaints / reviews / worker tips) renders when the report
# carries feedback entries.
extends CanvasLayer
class_name DayReportScreen

signal closed

func show_report(report: Dictionary) -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 95
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	get_tree().paused = true
	_build(report)

func _build(report: Dictionary) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.06, 0.97)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -320; panel.offset_right = 320
	panel.offset_top = -320;  panel.offset_bottom = 320
	add_child(panel)

	# Title + Sleep button stay fixed; the body between them scrolls, so a long day
	# (reputation, family bars, every beer served) can never push Sleep off-screen.
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	panel.add_child(root)

	var day: int = int(report.get("day", 0))
	var title := Label.new()
	title.text = "🌙  End of Day %d" % day if day > 0 else "🌙  End of Day"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.9, 0.88, 0.7))
	root.add_child(title)

	root.add_child(HSeparator.new())

	var body := ScrollContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.custom_minimum_size = Vector2(600, 0)
	body.add_child(vbox)

	# ── Sales / money ─────────────────────────────────────────────────────────
	var pints: int      = int(report.get("pints_sold", 0))
	var revenue: float  = float(report.get("revenue", 0.0))
	var expenses: float = float(report.get("expenses", 0.0))
	var rent: float     = float(report.get("rent", 0.0))
	var money_now: float = float(report.get("money_now", 0.0))
	var wholesale: float = float(report.get("wholesale", 0.0))
	var fest_income: float = float(report.get("fest_income", 0.0))
	var deliveries: float = float(report.get("deliveries_paid", 0.0))   # shops paid at each drop-off
	var net: float = revenue + deliveries + wholesale + fest_income - expenses - rent

	_stat_row(vbox, "🍺  Pints sold", "%d" % pints, Color(0.85, 0.9, 1.0))
	_stat_row(vbox, "💵  Revenue", "$%.2f" % revenue, Color(0.5, 0.95, 0.5))
	if report.has("pour_waste"):
		var pw: Dictionary = report["pour_waste"]
		var sb: float = float(pw.get("spill_beer_oz", 0.0))
		var sf: float = float(pw.get("spill_foam_oz", 0.0))
		var dm: float = float(pw.get("dumped_oz", 0.0))
		var tot: float = sb + sf + dm
		_stat_row(vbox, "🗑  Beer wasted at the taps", "%.1f oz  (~%.1f pints)" % [tot, tot / 16.0],
			Color(1.0, 0.7, 0.45))
		_stat_row(vbox, "      spilled: beer %.1f · foam %.1f  ·  dumped %.1f" % [sb, sf, dm], "",
			Color(0.8, 0.75, 0.7))
	if deliveries > 0.0:
		var dc: Array = report.get("deliveries_count", [0, 0])
		_stat_row(vbox, "🚚  Shop deliveries (%d case%s · %d keg%s)" % [int(dc[0]), "" if int(dc[0]) == 1 else "s", int(dc[1]), "" if int(dc[1]) == 1 else "s"], "$%.2f" % deliveries, Color(0.5, 0.85, 0.95))
	if wholesale > 0.0:
		_stat_row(vbox, "🏅  Flagship distribution", "$%.2f" % wholesale, Color(0.5, 0.85, 0.95))
	if fest_income > 0.0:
		_stat_row(vbox, "🎪  FEST hosting (tickets, food + beer)", "$%.2f" % fest_income, Color(1.0, 0.85, 0.4))
	if expenses > 0.0:
		_stat_row(vbox, "🧾  Expenses", "-$%.2f" % expenses, Color(1.0, 0.7, 0.4))
	_stat_row(vbox, "🏠  Rent", "-$%.2f" % rent, Color(1.0, 0.7, 0.4))
	vbox.add_child(HSeparator.new())
	_stat_row(vbox, "📊  Net profit", "%s$%.2f" % ["" if net >= 0 else "-", absf(net)],
		Color(0.5, 0.95, 0.5) if net >= 0.0 else Color(1.0, 0.45, 0.4))
	_stat_row(vbox, "🏦  In the bank", "$%.2f" % money_now, Color(0.85, 0.85, 0.9))

	# ── Brewery reputation ─────────────────────────────────────────────────────
	if report.has("reputation"):
		_reputation_section(vbox, report.get("reputation", {}), float(report.get("taproom_rating", 50.0)))

	# ── Flagships ──────────────────────────────────────────────────────────────
	if report.has("flagships"):
		_flagships_section(vbox, report.get("flagships", {}))

	# ── CUP results (medals / Grand Winner) ────────────────────────────────────
	if report.has("cups"):
		_cups_section(vbox, report.get("cups", {}))

	# ── Delivery manifest news (tomorrow's run posted, rolled to Friday, missed) ─
	if report.has("deliveries"):
		vbox.add_child(HSeparator.new())
		var dh := Label.new()
		dh.text = "🚚  Deliveries"
		dh.add_theme_font_size_override("font_size", 16)
		dh.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
		vbox.add_child(dh)
		for n in report.get("deliveries", []):
			var dl := Label.new()
			dl.text = "   " + str(n)
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			dl.custom_minimum_size = Vector2(560, 0)
			dl.add_theme_font_size_override("font_size", 12)
			vbox.add_child(dl)

	# ── SKU lineup: flagship changes, the weekly lineup score, slots won / lost ──
	if report.has("sku"):
		vbox.add_child(HSeparator.new())
		var skh := Label.new()
		skh.text = "🥫  Beer Line Up (cans & bottles)"
		skh.add_theme_font_size_override("font_size", 16)
		skh.add_theme_color_override("font_color", Color(0.95, 0.7, 0.85))
		vbox.add_child(skh)
		for n in report.get("sku", []):
			var sl := Label.new()
			sl.text = "   " + str(n)
			sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			sl.custom_minimum_size = Vector2(560, 0)
			sl.add_theme_font_size_override("font_size", 12)
			vbox.add_child(sl)

	# ── New breweries in town (BreweryOpenings) ──
	if report.has("openings"):
		vbox.add_child(HSeparator.new())
		var oh := Label.new()
		oh.text = "🏗  Breweries in town"
		oh.add_theme_font_size_override("font_size", 16)
		oh.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
		vbox.add_child(oh)
		for n in report.get("openings", []):
			var ol := Label.new()
			ol.text = "   " + str(n)
			ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ol.custom_minimum_size = Vector2(560, 0)
			ol.add_theme_font_size_override("font_size", 12)
			vbox.add_child(ol)

	# ── Venue accounts: this week's orders, new taps, warnings, losses ─────────
	if report.has("accounts_week"):
		_accounts_week_section(vbox, report.get("accounts_week", {}))

	# ── Weekly sales report (Sunday night closes the sell cycle) ───────────────
	if report.has("sales_week"):
		_sales_week_section(vbox, report.get("sales_week", {}))

	# ── Beers served today (quality + customer stars) ──────────────────────────
	var serves: Array = report.get("serves", [])
	if not serves.is_empty():
		_serves_section(vbox, serves)

	# ── Feedback (complaints / reviews / worker tips) — shown if present ───────
	var feedback: Array = report.get("feedback", [])
	if not feedback.is_empty():
		vbox.add_child(HSeparator.new())
		var fb_title := Label.new()
		fb_title.text = "Word on the street"
		fb_title.add_theme_font_size_override("font_size", 14)
		fb_title.add_theme_color_override("font_color", Color(0.9, 0.85, 0.55))
		vbox.add_child(fb_title)

		var fb_box := VBoxContainer.new()
		fb_box.add_theme_constant_override("separation", 4)
		fb_box.custom_minimum_size = Vector2(560, 0)
		vbox.add_child(fb_box)
		for entry in feedback:
			var row := Label.new()
			row.text = str(entry.get("text", ""))
			row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.custom_minimum_size = Vector2(550, 0)
			row.add_theme_font_size_override("font_size", 12)
			var tone := str(entry.get("tone", "neutral"))
			var col := Color(0.8, 0.8, 0.8)
			if tone == "good":
				col = Color(0.55, 0.9, 0.55)
			elif tone == "bad":
				col = Color(1.0, 0.6, 0.45)
			elif tone == "complaint":
				col = Color(1.0, 0.4, 0.35)
			row.add_theme_color_override("font_color", col)
			fb_box.add_child(row)

	root.add_child(HSeparator.new())
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(btn_row)
	var sleep_btn := Button.new()
	sleep_btn.text = "Sleep  😴"
	sleep_btn.custom_minimum_size = Vector2(180, 44)
	sleep_btn.pressed.connect(_dismiss)
	btn_row.add_child(sleep_btn)
	sleep_btn.grab_focus()

## Brewery reputation block: overall score + tier + nightly delta, today's
## taproom rating, what the brewery is "known for", and a bar per beer family.
func _reputation_section(vbox: VBoxContainer, rep: Dictionary, taproom_rating: float) -> void:
	vbox.add_child(HSeparator.new())

	var header := Label.new()
	header.text = "Brewery Reputation"
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color(0.9, 0.85, 0.55))
	vbox.add_child(header)

	var overall: float = float(rep.get("overall", 0.0))
	var tier: String   = str(rep.get("tier", ""))
	var delta: float   = float(rep.get("overall_delta", 0.0))
	_stat_row(vbox, "🏅  %s" % tier, "%d  %s" % [int(round(overall)), _delta_str(delta)],
		_delta_col(delta) if absf(delta) >= 0.05 else Color(0.85, 0.85, 0.9))
	_stat_row(vbox, "🍺  Today's taproom rating", "%d / 100" % int(round(taproom_rating)),
		Color(0.7, 0.85, 1.0))

	var known: String = str(rep.get("known_for", ""))
	var brep = get_node_or_null("/root/BreweryReputation")
	if known != "" and brep:
		_stat_row(vbox, "⭐  Known for", brep.family_display(known) + " beers", Color(0.95, 0.85, 0.45))

	# One slim bar per family, so the player can see their spread at a glance.
	# (families preserves the canonical family order set in apply_day().)
	var families: Dictionary = rep.get("families", {})
	if not families.is_empty() and brep:
		for fam in families:
			_family_bar(vbox, brep.family_display(fam),
				float(families[fam].get("score", 0.0)), float(families[fam].get("delta", 0.0)))

func _family_bar(parent: VBoxContainer, label: String, score: float, delta: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var l := Label.new()
	l.text = label
	l.add_theme_font_size_override("font_size", 12)
	l.custom_minimum_size = Vector2(110, 0)
	row.add_child(l)

	var bar := ProgressBar.new()
	bar.min_value = 0; bar.max_value = 100; bar.value = score
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(300, 14)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fill := Color(0.45, 0.8, 0.5) if score >= 60.0 else (Color(0.9, 0.8, 0.4) if score >= 35.0 else Color(0.85, 0.45, 0.4))
	bar.add_theme_color_override("font_color", fill)
	var sb := StyleBoxFlat.new(); sb.bg_color = fill; sb.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", sb)
	row.add_child(bar)

	var v := Label.new()
	v.text = "%d %s" % [int(round(score)), _delta_str(delta)]
	v.add_theme_font_size_override("font_size", 12)
	v.add_theme_color_override("font_color", _delta_col(delta) if absf(delta) >= 0.05 else Color(0.8, 0.8, 0.8))
	v.custom_minimum_size = Vector2(54, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)

	parent.add_child(row)

## Flagship block: each flagship (name + scope), slot usage, today's distribution
## income, and any milestone notes (fest wins, scope promotions, new flagships).
func _flagships_section(vbox: VBoxContainer, f: Dictionary) -> void:
	var list: Array = f.get("list", [])
	var notes: Array = f.get("notes", [])
	if list.is_empty() and notes.is_empty():
		return
	vbox.add_child(HSeparator.new())

	var header := Label.new()
	header.text = "🏅  Flagships  (%d / %d)" % [int(f.get("slots_used", list.size())), int(f.get("slots_max", 1))]
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	vbox.add_child(header)

	for fl in list:
		_stat_row(vbox, "   %s" % str(fl.get("name", "")), "%s · habit %d" % [str(fl.get("scope", "Brand")),
			int(fl.get("habit", 0))], Color(0.9, 0.82, 0.55))

	var wholesale: float = float(f.get("wholesale", 0.0))
	if wholesale > 0.0:
		_stat_row(vbox, "   🚚  Distribution income / day", "$%.2f" % wholesale, Color(0.5, 0.85, 0.95))

	# Milestone notes (fest wins, promotions) — highlighted so the player notices.
	for n in notes:
		var row := Label.new()
		row.text = str(n)
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size = Vector2(560, 0)
		row.add_theme_font_size_override("font_size", 12)
		row.add_theme_color_override("font_color", Color(0.95, 0.9, 0.6))
		vbox.add_child(row)

## CUP award-show results: each entry's medal + score, the combined total, and a
## Grand Winner banner if the brewery took the whole show.
func _cups_section(vbox: VBoxContainer, cup: Dictionary) -> void:
	var medals: Array = cup.get("medals", [])
	if medals.is_empty():
		return
	vbox.add_child(HSeparator.new())

	var header := Label.new()
	header.text = "🏆  %s — Results" % str(cup.get("cup", "CUP"))
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color(0.85, 0.7, 0.95))
	vbox.add_child(header)

	if bool(cup.get("grand", false)):
		var grand := Label.new()
		grand.text = "🏆 GRAND WINNER — best combined entries of the show!"
		grand.add_theme_font_size_override("font_size", 14)
		grand.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		grand.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grand.custom_minimum_size = Vector2(560, 0)
		vbox.add_child(grand)

	for m in medals:
		var medal := str(m.get("medal", ""))
		var icon := "🥇" if medal == "Gold" else ("🥈" if medal == "Silver" else ("🥉" if medal == "Bronze" else "•"))
		var label := "%s  %s" % [icon, str(m.get("brand", ""))]
		var val := ("%s (Q%d)" % [medal, int(round(float(m.get("score", 0.0))))]) if medal != "" \
			else "no medal (Q%d)" % int(round(float(m.get("score", 0.0))))
		var col := Color(0.95, 0.85, 0.45) if medal != "" else Color(0.7, 0.7, 0.7)
		_stat_row(vbox, "   %s" % label, val, col)

	var combined := float(cup.get("combined", 0.0))
	_stat_row(vbox, "   Combined score (for Grand Winner)", "%d" % int(round(combined)), Color(0.8, 0.75, 0.9))

## VenueAccounts weekly orders: money in, what went out, and the ladder news —
## warnings first (strikes the player can still fix), then losses and wins.
func _accounts_week_section(vbox: VBoxContainer, wk: Dictionary) -> void:
	var lines: Array = []
	for key in ["warnings", "losses", "wins", "notes"]:
		for l in wk.get(key, []):
			lines.append([key, str(l)])
	if float(wk.get("revenue", 0.0)) <= 0.0 and lines.is_empty():
		return
	vbox.add_child(HSeparator.new())
	var header := Label.new()
	header.text = "🍻  Accounts — this week's orders"
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color(0.9, 0.75, 0.5))
	vbox.add_child(header)
	_stat_row(vbox, "   Delivered", "%d cases + %.1f bbl in kegs" % [int(wk.get("cases", 0)), float(wk.get("kegs_bbl", 0.0))],
		Color(0.85, 0.85, 0.9))
	_stat_row(vbox, "   Paid by bars & shops", "$%.2f" % float(wk.get("revenue", 0.0)), Color(0.5, 0.95, 0.5))
	var icon := { "warnings": "⚠", "losses": "✖", "wins": "✔", "notes": "•" }
	var col := { "warnings": Color(1.0, 0.8, 0.4), "losses": Color(1.0, 0.5, 0.45),
		"wins": Color(0.55, 0.9, 0.6), "notes": Color(0.75, 0.75, 0.8) }
	for e in lines:
		var row := Label.new()
		row.text = "   %s %s" % [icon[e[0]], e[1]]
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size = Vector2(560, 0)
		row.add_theme_font_size_override("font_size", 12)
		row.add_theme_color_override("font_color", col[e[0]])
		vbox.add_child(row)

## SalesDemand weekly report: each style's barrels poured this week, where it
## sold best, and the top reasons its demand moved (+/- % vs neutral).
func _sales_week_section(vbox: VBoxContainer, wk: Dictionary) -> void:
	var rows: Array = wk.get("rows", [])
	if rows.is_empty():
		return
	vbox.add_child(HSeparator.new())

	var header := Label.new()
	header.text = "📈  Week %d sales — %.2f bbl poured" % [int(wk.get("week", 1)), float(wk.get("total_bbl", 0.0))]
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color(0.55, 0.9, 0.75))
	vbox.add_child(header)

	for r in rows:
		_stat_row(vbox, "   %s  (%d pints, Q%d)" % [str(r.get("name", "")), int(r.get("pints", 0)),
			int(round(float(r.get("avg_quality", 0.0))))],
			"%.2f bbl · best in %s" % [float(r.get("bbl", 0.0)), str(r.get("top_borough", ""))],
			Color(0.75, 0.92, 0.8))
		for f in r.get("factors", []):
			var pct := float(f.get("pct", 0.0))
			var line := Label.new()
			line.text = "        %s%d%%  %s" % ["+" if pct >= 0.0 else "", int(round(pct)), str(f.get("label", ""))]
			line.add_theme_font_size_override("font_size", 12)
			line.add_theme_color_override("font_color", Color(0.5, 0.9, 0.5) if pct >= 0.0 else Color(1.0, 0.6, 0.5))
			vbox.add_child(line)

## Per-beer recap: each pint served today with its objective quality and the
## customer's 1–5★ verdict.
func _serves_section(vbox: VBoxContainer, serves: Array) -> void:
	vbox.add_child(HSeparator.new())
	var header := Label.new()
	header.text = "Beers served today"
	header.add_theme_font_size_override("font_size", 14)
	header.add_theme_color_override("font_color", Color(0.9, 0.85, 0.55))
	vbox.add_child(header)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.custom_minimum_size = Vector2(600, 0)
	vbox.add_child(box)

	for s in serves:
		var sat: float = float(s.get("sat", 0.0))
		var row := HBoxContainer.new()
		var name_l := Label.new()
		name_l.text = str(s.get("style", "")).replace("_", " ").capitalize()
		name_l.add_theme_font_size_override("font_size", 12)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_l)

		var q := Label.new()
		q.text = "Q%d" % int(round(float(s.get("beer_quality", 0.0))))
		q.add_theme_font_size_override("font_size", 12)
		q.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
		q.custom_minimum_size = Vector2(48, 0)
		row.add_child(q)

		var stars := Label.new()
		stars.text = _stars_string(float(s.get("stars", 0.0)))
		stars.add_theme_font_size_override("font_size", 12)
		stars.add_theme_color_override("font_color",
			Color(0.55, 0.9, 0.55) if sat >= 70.0 else (Color(1.0, 0.6, 0.45) if sat < 45.0 else Color(0.95, 0.9, 0.6)))
		stars.custom_minimum_size = Vector2(78, 0)
		stars.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(stars)
		box.add_child(row)

func _stars_string(stars: float) -> String:
	var out := ""
	for i in range(1, 6):
		if stars >= float(i):
			out += "★"
		elif stars >= float(i) - 0.5:
			out += "⯪"
		else:
			out += "☆"
	return out

func _delta_str(delta: float) -> String:
	if delta >= 0.05:
		return "▲+%.1f" % delta
	if delta <= -0.05:
		return "▼%.1f" % delta
	return "•"

func _delta_col(delta: float) -> Color:
	return Color(0.5, 0.9, 0.5) if delta >= 0.0 else Color(1.0, 0.5, 0.45)

func _stat_row(parent: VBoxContainer, label: String, value: String, value_col: Color) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.add_theme_font_size_override("font_size", 15)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var v := Label.new()
	v.text = value
	v.add_theme_font_size_override("font_size", 16)
	v.add_theme_color_override("font_color", value_col)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	parent.add_child(row)

func _dismiss() -> void:
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	closed.emit()
	queue_free()
