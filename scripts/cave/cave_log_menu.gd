# cave_log_menu.gd — the Cave Log (cave seasons, CaveSeasons). One entry per
# Wild Yeast Cavern you've found: how its walls looked when you were last there,
# plates still developing, plates ready to read (opens the dish: count the
# colonies), and every plate you've read — with the date — so over a year or
# two you learn when each strain wakes, peaks and sleeps.
class_name CaveLogMenu
extends CanvasLayer

var _body: VBoxContainer
var _dish: Control = null

func _sea():
	return get_node_or_null("/root/CaveSeasons")

func _ready() -> void:
	layer = 95
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -380; panel.offset_right = 380; panel.offset_top = -320; panel.offset_bottom = 320
	add_child(panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	panel.add_child(h)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	scroll.add_child(v)
	v.add_child(_lbl("Cave Log — wild yeast", 20, Color(0.8, 0.95, 0.6)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 5)
	v.add_child(_body)
	v.add_child(_btn("Close", _close))
	_dish = PlateDish.new()
	_dish.custom_minimum_size = Vector2(230, 260)
	h.add_child(_dish)
	_refresh()

func _date(total_day: int) -> String:
	var sea = _sea()
	var m: int = sea.month_of(total_day)
	var d: int = (sea.day_of_year(total_day) - 1) % sea.DAYS_PER_MONTH + 1
	var y: int = (total_day - 1) / sea.DAYS_PER_YEAR + 1
	var this_y: int = (int(sea._today()) - 1) / sea.DAYS_PER_YEAR + 1
	if y != this_y:
		return "%s %d, Year %d" % [TimeManager.MONTH_NAMES[m - 1], d, y]
	return "%s %d" % [TimeManager.MONTH_NAMES[m - 1], d]

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var sea = _sea()
	var cs = get_node_or_null("/root/CaveState")
	if sea == null or cs == null:
		return
	var today: int = sea._today()
	var any := false
	for c in cs._cavern_defs():
		var cid: int = int(c["id"])
		if not cs._cavern_discovered.has(cid):
			continue
		any = true
		var title := "%s — %s%s" % [String(c.note_key).replace("_", " ").capitalize(), cs.floor_name(int(c["row"])),
				"  (ice grotto)" if bool(c.get("grotto", false)) else ""]
		_body.add_child(_lbl(title, 15, Color(0.95, 0.85, 0.55)))
		var seen: Dictionary = sea.sightings.get(cid, {})
		if seen.is_empty():
			_body.add_child(_lbl("Not checked since you found it.", 11, Color(0.7, 0.7, 0.65)))
		else:
			var ago: int = today - int(seen.day)
			_body.add_child(_lbl("Walls looked %s — %s (%s)." % [sea.activity_word(float(seen.activity)).to_lower(),
					_date(int(seen.day)), "today" if ago == 0 else "%d days ago" % ago], 11, Color(0.8, 0.8, 0.72)))
		var tr: Dictionary = sea.trend(cid)
		if not (tr.points as Array).is_empty():
			var arrow_txt := {"up": "↑ rising — the yeast is waking up", "down": "↓ falling — it's settling down",
					"steady": "→ about steady", "": "one plate so far — set more to see which way it's going"}
			var col := {"up": Color(0.6, 0.95, 0.5), "down": Color(0.95, 0.65, 0.45), "steady": Color(0.85, 0.85, 0.7), "": Color(0.7, 0.7, 0.65)}
			_body.add_child(_lbl("Plates: %s" % arrow_txt[tr.arrow], 12, col[tr.arrow]))
			var chart := TrendChart.new()
			chart.points = tr.points
			chart.today = today
			chart.custom_minimum_size = Vector2(340, 96)
			_body.add_child(chart)
		var history: Array = []
		for p in sea.plates_for(cid):
			if not sea.plate_ready(p):
				_body.add_child(_lbl("Plate set %s — developing, ready in %d day(s)." % [_date(int(p.day_set)), int(p.ready_day) - today],
						11, Color(0.75, 0.75, 0.9)))
			elif not bool(p.read):
				_body.add_child(_btn("Read the plate set %s" % _date(int(p.day_set)), _read.bind(p)))
			else:
				history.append(p)
		history.sort_custom(func(a, b): return int(a.day_set) > int(b.day_set))   # newest first
		for p in history.slice(0, 6):
			var r: Dictionary = sea.plate_reading(p)
			_body.add_child(_btn("%s: %s" % [_date(int(p.day_set)), String(r.text)], _show.bind(p)))
	if not any:
		_body.add_child(_lbl("No yeast caverns found yet.", 12, Color(0.75, 0.75, 0.7)))

func _read(p: Dictionary) -> void:
	_sea().mark_read(int(p.id))
	_show(p)
	_refresh()

func _show(p: Dictionary) -> void:
	_dish.set("plate", p)
	_dish.set("reading", _sea().plate_reading(p))
	_dish.queue_redraw()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 28)
	b.disabled = disabled
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b


## The petri dish: creamy round yeast colonies, small glossy bacteria, fuzzy
## grey-green mold — placed the same way every time for a given plate.
class PlateDish extends Control:
	var plate: Dictionary = {}
	var reading: Dictionary = {}

	func _draw() -> void:
		var c := Vector2(size.x / 2.0, 120.0)
		var r := 100.0
		draw_circle(c, r + 4.0, Color(0.85, 0.88, 0.9, 0.6))                  # the glass rim
		var clean: bool = bool(reading.get("clean", false))
		draw_circle(c, r, Color(0.35, 0.55, 0.6) if clean else Color(0.85, 0.75, 0.45))   # copper agar is blue-green
		var font := ThemeDB.fallback_font
		if plate.is_empty():
			draw_string(font, Vector2(10, 250), "Pick a plate to look at it.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.8, 0.8, 0.75))
			return
		var seed_i: int = int(plate.get("id", 1))
		var kinds := [["yeast", Color(0.98, 0.95, 0.85), 4.5], ["bacteria", Color(0.95, 0.9, 0.7), 2.0], ["mold", Color(0.55, 0.65, 0.5), 6.0]]
		for k in kinds:
			var n: int = int(reading.get(k[0], 0))
			for i in n:
				var h: int = abs(hash([seed_i, k[0], i]))
				var ang: float = float(h % 6283) / 1000.0
				var dist: float = sqrt(float((h / 6283) % 1000) / 1000.0) * (r - 10.0)
				var p: Vector2 = c + Vector2(cos(ang), sin(ang)) * dist
				var rad: float = float(k[2]) * (0.7 + float(h % 7) / 10.0)
				draw_circle(p, rad, k[1])
				if k[0] == "mold":
					draw_arc(p, rad + 1.5, 0.0, TAU, 10, Color(0.75, 0.8, 0.7, 0.6), 1.0)
				elif k[0] == "bacteria":
					draw_circle(p + Vector2(-0.6, -0.6), 0.7, Color(1, 1, 1, 0.8))   # glossy
		draw_multiline_string(font, Vector2(6, 245), String(reading.get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, size.x - 8, 10, -1, Color(0.9, 0.9, 0.85))


## Wild-yeast count per plate (scaled to 30 min) across the 13-month year: this
## year bright, earlier years faint behind it — so you can see "it's waking up
## early this year" once you've plated a cavern for a while.
class TrendChart extends Control:
	var points: Array = []
	var today: int = 1

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var r := Rect2(Vector2(26, 4), size - Vector2(32, 22))
		draw_rect(r, Color(0.1, 0.12, 0.1, 0.8))
		var top := 1.0
		for p in points:
			top = maxf(top, float(p.value))
		top = ceilf(top / 10.0) * 10.0
		# month ticks (13 months × 28 days)
		for m in 13:
			var x: float = r.position.x + r.size.x * float(m * 28) / 364.0
			draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(1, 1, 1, 0.06), 1.0)
			draw_string(font, Vector2(x + 2, r.end.y + 12), TimeManager.MONTH_NAMES[m].substr(0, 3), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.7, 0.7, 0.65))
		draw_string(font, Vector2(2, r.position.y + 9), str(int(top)), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.7, 0.7, 0.65))
		draw_string(font, Vector2(2, r.end.y), "0", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.7, 0.7, 0.65))
		# today
		var tx: float = r.position.x + r.size.x * float(posmod(today - 1, 364)) / 364.0
		draw_line(Vector2(tx, r.position.y), Vector2(tx, r.end.y), Color(0.95, 0.85, 0.4, 0.5), 1.0)
		# one line per year
		var this_year: int = (today - 1) / 364
		var by_year := {}
		for p in points:
			var y: int = (int(p.day) - 1) / 364
			var arr: Array = by_year.get(y, [])
			arr.append(p)
			by_year[y] = arr
		for y in by_year:
			var current: bool = int(y) == this_year
			var col := Color(0.75, 0.95, 0.5) if current else Color(0.6, 0.7, 0.6, 0.35)
			var prev := Vector2.ZERO
			var first := true
			for p in by_year[y]:
				var px: float = r.position.x + r.size.x * float(posmod(int(p.day) - 1, 364)) / 364.0
				var py: float = r.end.y - r.size.y * float(p.value) / top
				var pt := Vector2(px, py)
				if not first:
					draw_line(prev, pt, col, 2.0 if current else 1.5)
				draw_circle(pt, 3.0 if current else 2.0, col)
				prev = pt
				first = false
