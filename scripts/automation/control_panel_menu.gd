# control_panel_menu.gd — write a program on step cards, and run it (ControlPanel).
#   ControlPanelMenu.open(gear_entry)
# Left: the pipes as they are, with every automatic valve and meter and what's in the pipe, and
# what the program has to say. Right: its cards, or the same program as a ladder. While a program
# runs and this is open the clock goes on, so the player can stand and watch it.
class_name ControlPanelMenu
extends CanvasLayer

const WATCH := 4.0             # game minutes a second while a program runs and this is open
const LIQUID := {"water": Color("7FC4E8"), "wort": Color("D98A2B"), "beer": Color("F2C14E"), "caustic": Color("C58BE0"),
		"trub": Color("7A5230"), "yeast": Color("F0E3BE")}
const PIPE := Color("B9C6CC")

var _s: Dictionary
var _map: Control
var _status: Label
var _log: Label
var _hint: Label
var _cards: VBoxContainer
var _scroll: ScrollContainer
var _name: Label
var _start: Button
var _go: Button
var _end: Button
var _view_btn: Button
var _new: OptionButton
var _ladder := false
var _shown := -2               # the running card the list was last drawn for
var _hot := 0                  # the valve or pipe the pointer is choosing, lit on the map
var _clock := 0.0

static func open(entry: Array) -> void:
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	if scene == null or scene.get_node_or_null("ControlPanelMenu") != null:
		return
	var m := ControlPanelMenu.new()
	m.name = "ControlPanelMenu"
	m._s = entry[4]
	scene.add_child(m)

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuStack").push()
	PanelKnockout.forget()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -620; panel.offset_right = 620
	panel.offset_top = -345; panel.offset_bottom = 345
	add_child(panel)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	panel.add_child(cols)

	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 500
	left.add_theme_constant_override("separation", 6)
	cols.add_child(left)
	_label(left, "Control panel", 24, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_map = Control.new()
	_map.custom_minimum_size = Vector2(500, 300)
	_map.clip_contents = true
	_map.draw.connect(_draw_map)
	left.add_child(_map)
	_status = _label(left, "", 15)
	_hint = _label(left, "", 14, NLStyle.PEACH)
	var log_box := ScrollContainer.new()
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(log_box)
	_log = _label(log_box, "", 13, NLStyle.CHALK_SOFT)
	var run := _row(left)
	_start = _button(run, "", _on_start)
	_go = _button(run, "Go on", func() -> void: _s["run"]["go"] = true)
	_end = _button(run, "End the knockout", func() -> void: PanelKnockout.finish(_s))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	cols.add_child(right)
	var top := _row(right)
	_button(top, "<", _pick.bind(-1)).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_name = _label(top, "", 17, NLStyle.GOLD)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(top, ">", _pick.bind(1)).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_choice(top, [[null, "New program"]] + ControlPanel.STARTERS, null, func(kind: Variant) -> void:
		if kind != null:
			_new_program(kind))
	_new = top.get_child(-1)
	_button(top, "Delete", _delete_program)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	right.add_child(_scroll)
	_cards = VBoxContainer.new()
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("separation", 8)
	_scroll.add_child(_cards)
	var foot := _row(right)
	_button(foot, "Add a card", _add_card)
	_view_btn = _button(foot, "", func() -> void:
		_ladder = not _ladder
		_fill())
	_button(foot, "Close", _close)
	_fill()
	_start.grab_focus.call_deferred()

func _close() -> void:
	get_node("/root/MenuStack").pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _process(delta: float) -> void:
	if ControlPanel.running(_s):
		_clock += delta * WATCH
		if _clock >= ControlPanel.SLICE:
			get_node("/root/TimeManager").spend_minutes(_clock)
			_clock = 0.0
			get_node("/root/TankAutomation").run_panels()
	_refresh()

## The step a running program is at, -3 if it has only "whenever" cards, -1 = not running.
func _card_now() -> int:
	if not ControlPanel.running(_s):
		return -1
	return int(_s["run"]["card"]) if int(_s["run"]["card"]) >= 0 else -3

func _refresh() -> void:
	var on := ControlPanel.running(_s)
	var card := _card_now()
	if card != _shown:
		_fill()
	var bm := PanelKnockout.brewhouse()
	_status.text = ControlPanel.status(_s) + ("" if bm == null else "  Kettle: %d gal." % int(PanelKnockout.kettle_gal()))
	_hint.text = "" if on else ControlPanel.hint(_s)
	_hint.visible = _hint.text != ""
	_log.text = "\n".join(_s["log"])
	_start.text = "Stop" if on else "Start"
	_go.visible = card >= 0 and ControlPanel.program(_s)["cards"][card]["until"]["is"] == "button"
	_end.visible = not on and PanelKnockout.started(bm)
	_end.tooltip_text = "What's still in the kettle is lost."
	_map.queue_redraw()

func _on_start() -> void:
	if ControlPanel.running(_s):
		ControlPanel.stop(_s)
	else:
		ControlPanel.start(_s)

# ─── Programs and cards ──────────────────────────────────────────────────────

func _pick(by: int) -> void:
	if not ControlPanel.running(_s):
		_s["picked"] = posmod(int(_s["picked"]) + by, _s["programs"].size())
		_fill()

func _new_program(kind: String) -> void:
	_new.select(0)
	if ControlPanel.running(_s):
		return
	var p := ControlPanel.starter(kind)
	var base: String = p["name"]
	var n := 1
	while (_s["programs"] as Array).any(func(q: Dictionary) -> bool: return q["name"] == p["name"]):
		n += 1
		p["name"] = "%s %d" % [base, n]
	_s["programs"].append(p)
	_s["picked"] = _s["programs"].size() - 1
	_fill()

func _delete_program() -> void:
	if ControlPanel.running(_s):
		return
	_s["programs"].remove_at(int(_s["picked"]))
	if _s["programs"].is_empty():
		_s["programs"].append({"name": "Program", "cards": [ControlPanel.new_card()]})
	_s["picked"] = mini(int(_s["picked"]), _s["programs"].size() - 1)
	_fill()

func _add_card() -> void:
	if not ControlPanel.running(_s):
		ControlPanel.program(_s)["cards"].append(ControlPanel.new_card())
		_fill()
		await get_tree().process_frame
		if is_inside_tree():
			_scroll.scroll_vertical = 100000

func _fill() -> void:
	for c in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()
	_hot = 0
	var on := ControlPanel.running(_s)
	_shown = _card_now()
	var p := ControlPanel.program(_s)
	_name.text = p["name"]
	_view_btn.text = "Show the cards" if _ladder else "Show as a ladder"
	if _ladder:
		var l := Control.new()
		l.custom_minimum_size = Vector2(680, _ladder_height(p))
		l.draw.connect(_draw_ladder.bind(l, p))
		_cards.add_child(l)
		return
	for i: int in p["cards"].size():
		_card(p["cards"], i, on)

func _card(cards: Array, i: int, on: bool) -> void:
	var card: Dictionary = cards[i]
	var box := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = NLStyle.BOARD_DARK
	st.set_corner_radius_all(8)
	st.set_content_margin_all(8)
	if i == _shown:
		st.set_border_width_all(3)
		st.border_color = NLStyle.GOLD
	box.add_theme_stylebox_override("panel", st)
	_cards.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	box.add_child(v)
	var head := _row(v)
	var always: bool = card.get("always", false)
	_label(head, "Card %d%s" % [i + 1, ", whenever" if always else ""], 16, NLStyle.GOLD)
	if on and always:
		_label(v, "Each time " + ControlPanel.until_words(card["until"]), 15, NLStyle.MINT)
	if on:                                     # a running program can't be changed
		for act: Array in card["do"]:
			_label(v, ControlPanel.do_words(act), 15)
		if always:
			return
		_label(v, "then go straight on" if card["until"]["is"] == "now" else "then wait until " + ControlPanel.until_words(card["until"]), 15, NLStyle.MINT)
		return
	_small(head, "Make it a step" if always else "Make it a whenever", func() -> void:
		card["always"] = not always
		if not always and card["until"]["is"] in ControlPanel.STEPS_ONLY:
			card["until"]["is"] = "above"
		_fill())
	_small(head, "Up", func() -> void: _swap(cards, i, i - 1), i > 0)
	_small(head, "Down", func() -> void: _swap(cards, i, i + 1), i < cards.size() - 1)
	_small(head, "Remove", func() -> void:
		cards.remove_at(i)
		_fill(), cards.size() > 1)
	for act: Array in card["do"]:
		_act_row(v, card, act)
	var add := _row(v)
	_choice(add, [["", "+ do something"]] + ControlPanel.DO.keys().map(func(k: String) -> Array: return [k, ControlPanel.DO[k]["name"]]), "",
			func(k: String) -> void:
				if k != "":
					card["do"].append([k, ControlPanel.DO[k].get("start", 0)])
				_fill())
	_until_row(v, card["until"], always)

func _swap(cards: Array, a: int, b: int) -> void:
	var c: Dictionary = cards[a]
	cards[a] = cards[b]
	cards[b] = c
	_fill()

func _act_row(v: Control, card: Dictionary, act: Array) -> void:
	var h := _row(v)
	var d: Dictionary = ControlPanel.DO[act[0]]
	_label(h, d["name"], 15)
	match d["with"]:
		"valve":
			var all := ControlPanel.valves().map(func(p: ConnectablePart) -> Array: return [p.part_id, ControlPanel.valve_name(p)])
			_choice(h, [[0, ControlPanel.FILL_IN]] + all, int(act[1]), func(id: int) -> void: act[1] = id, true)
		"pump":
			var all := PipePump.all().map(func(p: ConnectablePart) -> Array: return [p.part_id, PipePump.title(p)])
			_choice(h, [[0, ControlPanel.FILL_IN]] + all, int(act[1]), func(id: int) -> void: act[1] = id, true)
		"tank", "filter":
			var all := ControlPanel.cones() if d["with"] == "tank" else PanelFilter.refs()
			_choice(h, [["", ControlPanel.FILL_IN]] + all.map(func(r: String) -> Array: return [r, ControlPanel.thing_name(r)]), act[1],
					func(r: String) -> void: act[1] = r)
		"pct", "temp":
			_stepper(h, func() -> String: return "%d%s" % [int(act[1]), "%" if d["with"] == "pct" else "°F"],
					func(by: int) -> void: act[1] = clampi(int(act[1]) + by * int(d["step"]), d["low"], d["high"]))
	_small(h, "x", func() -> void:
		card["do"].remove_at(card["do"].find_custom(func(a: Array) -> bool: return is_same(a, act)))
		_fill())

func _until_row(v: Control, u: Dictionary, always: bool) -> void:
	var h := _row(v)
	var l := _label(h, "Each time" if always else "Wait until", 15, NLStyle.MINT)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.custom_minimum_size.x = 76
	var k: Dictionary = ControlPanel.UNTIL[u["is"]]
	if k.get("meter", false):
		var all := ControlPanel.meters().filter(func(r: String) -> bool: return not k.has("only") or r.ends_with(":" + k["only"]))
		_choice(h, [["", ControlPanel.FILL_IN]] + all.map(func(r: String) -> Array: return [r, ControlPanel.meter_name(r)]), u["meter"],
				func(r: String) -> void:
					if u["is"] != "gal" and r != "" and r.get_slice(":", 1) != str(u["meter"]).get_slice(":", 1) and u["meter"] != "":
						u["n"] = ControlPanel.METER_N[r.get_slice(":", 1)][0]
					u["meter"] = r
					_fill(), true)
	_choice(h, ControlPanel.UNTIL.keys().filter(func(w: String) -> bool: return not always or not w in ControlPanel.STEPS_ONLY).map(func(w: String) -> Array: return [w, ControlPanel.UNTIL[w]["name"]]), u["is"],
			func(w: String) -> void:
				u["is"] = w
				u["n"] = float(ControlPanel.UNTIL[w].get("start", u["n"]))
				_fill())
	if k.get("meter", false) or k.has("start"):
		_stepper(h, func() -> String: return "%s%s" % [String.num(u["n"], 1), ControlPanel.unit(u["meter"]) if k.get("meter", false) and u["meter"] != "" else ""],
				func(way: int) -> void: u["n"] = maxf(snappedf(float(u["n"]) + way * ControlPanel.step_of(u), 0.1), 0.0))

# ─── Small controls ──────────────────────────────────────────────────────────

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _row(to: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	to.add_child(h)
	return h

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(34, 32)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(action)
	to.add_child(b)
	return b

func _small(to: Control, text: String, action: Callable, on := true) -> void:
	var b := _button(to, text, action)
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.disabled = not on

func _stepper(to: Control, words: Callable, move: Callable) -> void:
	var l := Label.new()
	var turn := func(by: int) -> void:
		move.call(by)
		l.text = words.call()
	_small(to, "-", turn.bind(-1))
	l.text = words.call()
	l.custom_minimum_size.x = 64
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 15)
	to.add_child(l)
	_small(to, "+", turn.bind(1))

## A drop-down of [value, words]. With `lit`, the valve or pipe it's on lights up on the map.
func _choice(to: Control, all: Array, now: Variant, picked: Callable, lit := false) -> void:
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.clip_text = true
	o.custom_minimum_size = Vector2(90, 32)
	o.add_theme_font_size_override("font_size", 14)
	for i: int in all.size():
		o.add_item(all[i][1])
		if all[i][0] == now:
			o.select(i)
	o.item_selected.connect(func(i: int) -> void:
		if lit:
			_hot = _part_of(all[i][0])
		picked.call(all[i][0]))
	if lit:
		for sig: Signal in [o.focus_entered, o.mouse_entered]:
			sig.connect(func() -> void: _hot = _part_of(all[maxi(o.selected, 0)][0]))
		o.get_popup().id_focused.connect(func(i: int) -> void: _hot = _part_of(all[i][0]))
	to.add_child(o)

static func _part_of(what: Variant) -> int:
	if what is int:
		return what
	var at := str(what).get_slice(":", 0)
	return int(at.trim_prefix("p")) if at.begins_with("p") else 0

# ─── The map ─────────────────────────────────────────────────────────────────

func _draw_map() -> void:
	_map.draw_style_box(_box(Color(0.07, 0.13, 0.17)), Rect2(Vector2.ZERO, _map.size))
	var all := ControlPanel.parts()
	if all.is_empty():
		_words(_map, Vector2(20, 40), "No pipe laid yet. Lay it in plumbing mode.", NLStyle.CHALK_SOFT)
		return
	var area := Rect2(all[0].global_position, Vector2.ZERO)
	var tanks := HardPipe.tanks_on(all)
	# hoses from the pipe to a tank or the kettle
	var hoses: Array[PackedVector2Array] = []
	for h: Node in get_tree().get_nodes_in_group("ground_hoses"):
		for end: Array in [[h.get("source_owner"), h.get("target_owner")], [h.get("target_owner"), h.get("source_owner")]]:
			if is_instance_valid(end[0]) and (end[0] is ConnectablePart or PanelFilter._kind(end[0]) != "") and is_instance_valid(end[1]) and end[1] is Node2D:
				hoses.append(h.path_points)
				if not end[1] is ConnectablePart and not tanks.has(end[1]):
					tanks.append(end[1])
	for p in all:
		for q: Vector2 in p._get_port_positions():
			area = area.expand(p.to_global(q))
	for t in tanks:
		area = area.expand((t as Node2D).global_position + Vector2(0, -20))
	area = area.grow(24.0)
	var z := minf(minf(_map.size.x / area.size.x, _map.size.y / area.size.y), 2.6)
	var at := func(w: Vector2) -> Vector2: return (w - area.get_center()) * z + _map.size * 0.5
	for t in tanks:
		var c: Vector2 = at.call((t as Node2D).global_position)
		_map.draw_style_box(_box(Color(0.24, 0.36, 0.43)), Rect2(c - Vector2(17, 24) * z, Vector2(34, 44) * z))
		_words(_map, c + Vector2(-15 * z, -6 * z), ControlPanel.name_of(t), NLStyle.CHALK)
	for h in hoses:
		for i: int in h.size() - 1:
			_map.draw_line(at.call(h[i]), at.call(h[i + 1]), Color(PIPE, 0.45), 3.0)
	for p in all:
		var held := PipeMeters.inside(p)
		var col: Color = LIQUID.get(held.get("what", ""), PIPE)
		for q: Vector2 in p._get_port_positions():
			_map.draw_line(at.call(p.global_position), at.call(p.to_global(q)), NLStyle.GOLD if p.part_id == _hot else col, 8.0 if p.part_id == _hot else 5.0)
	for p in all:
		var c: Vector2 = at.call(p.global_position)
		if p._is_valve_part():
			_map.draw_circle(c, 9.0 if p.part_id == _hot else 7.0, NLStyle.GOLD if p.part_id == _hot else NLStyle.INK)
			_map.draw_circle(c, 5.0, Color("5FD07A") if p.is_open else Color("E0604C"))
			if p.auto:
				_words(_map, c + Vector2(9, -7), "V%d" % p.part_id, NLStyle.CHALK)
		elif p.pump != "":
			var on: bool = _s["run"].get("pumps", {}).has(str(p.part_id))
			_map.draw_circle(c, 9.0, NLStyle.GOLD if on or p.part_id == _hot else PIPE)
			_map.draw_colored_polygon(PackedVector2Array([c + Vector2(-4, -5), c + Vector2(6, 0), c + Vector2(-4, 5)]), NLStyle.INK)
			_words(_map, c + Vector2(-8, 24), "P%d" % p.part_id, NLStyle.GOLD)
		elif not p.meters.is_empty():
			_words(_map, c + Vector2(-14, 20), "P%d" % p.part_id, NLStyle.GOLD)
			for i: int in p.meters.size():
				_words(_map, c + Vector2(-14, 35 + i * 15), PipeMeters.text(p, p.meters[i]["type"]), NLStyle.CHALK)

static func _box(col: Color) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = col
	st.set_corner_radius_all(8)
	return st

static func _words(on: Control, at: Vector2, text: String, col: Color, size := 13) -> void:
	on.draw_string_outline(on.get_theme_default_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0.07, 0.13, 0.17, 0.9))
	on.draw_string(on.get_theme_default_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

# ─── The ladder ──────────────────────────────────────────────────────────────
# The same program the way a real one is written. Each card is a step that stays on: its rung
# switches the card's outputs, and a second rung moves on to the next step when the contact for
# what it waits for closes.

const RUNG := 30.0

static func _ladder_height(p: Dictionary) -> float:
	var n := 0
	for c: Dictionary in p["cards"]:
		n += maxi(c["do"].size(), 1) + (0 if c.get("always", false) else 1)
	return n * RUNG + p["cards"].size() * 14.0 + 20.0

func _draw_ladder(on: Control, p: Dictionary) -> void:
	var right := on.size.x - 8.0
	var y := 20.0
	on.draw_line(Vector2(8, 4), Vector2(8, on.size.y - 4), NLStyle.CHALK, 3.0)
	on.draw_line(Vector2(right, 4), Vector2(right, on.size.y - 4), NLStyle.CHALK, 3.0)
	for i: int in p["cards"].size():
		var card: Dictionary = p["cards"][i]
		var col := NLStyle.GOLD if i == _shown else NLStyle.CHALK_SOFT
		var outs: Array = card["do"].map(func(a: Array) -> String: return ControlPanel.do_words(a))
		if outs.is_empty():
			outs = ["(nothing)"]
		var always: bool = card.get("always", false)
		var next: int = range(i + 1, p["cards"].size() + 1).filter(func(j: int) -> bool: return j == p["cards"].size() or not p["cards"][j].get("always", false))[0]
		var first := y
		for o: String in outs:
			if y == first:
				on.draw_line(Vector2(8, y), Vector2(60, y), col, 2.0)
				_contact(on, Vector2(60, y), ControlPanel.until_words(card["until"]) if always else "Step %d" % (i + 1), col)
				on.draw_line(Vector2(72, y), Vector2(360, y), col, 2.0)
			else:
				on.draw_line(Vector2(340, y - RUNG), Vector2(340, y), col, 2.0)
				on.draw_line(Vector2(340, y), Vector2(360, y), col, 2.0)
			_coil(on, Vector2(360, y), right, o, col)
			y += RUNG
		if always:
			y += 14.0
			continue
		on.draw_line(Vector2(8, y), Vector2(60, y), col, 2.0)
		_contact(on, Vector2(60, y), "Step %d" % (i + 1), col)
		on.draw_line(Vector2(72, y), Vector2(130, y), col, 2.0)
		_contact(on, Vector2(130, y), ControlPanel.until_words(card["until"]), col)
		on.draw_line(Vector2(142, y), Vector2(520, y), col, 2.0)
		_coil(on, Vector2(520, y), right, "Step %d" % (next + 1) if next < p["cards"].size() else "Done", col)
		y += RUNG + 14.0

static func _contact(on: Control, at: Vector2, text: String, col: Color) -> void:
	for x: float in [0.0, 12.0]:
		on.draw_line(at + Vector2(x, -8), at + Vector2(x, 8), col, 2.0)
	_words(on, at + Vector2(16, -4), text, NLStyle.CHALK, 12)

static func _coil(on: Control, at: Vector2, right: float, text: String, col: Color) -> void:
	on.draw_arc(at + Vector2(9, 0), 9.0, 0, TAU, 20, col, 2.0)
	on.draw_line(at + Vector2(18, 0), Vector2(right, at.y), col, 2.0)
	_words(on, at + Vector2(24, -4), text, NLStyle.CHALK, 12)
