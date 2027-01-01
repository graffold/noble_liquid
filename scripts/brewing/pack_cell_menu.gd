# pack_cell_menu.gd — build a packing table out of small parts (PackCell).
#   PackCellMenu.open(line)
# Pick a part on the left and click a square to put it there; click one that's there to set it up;
# drag it to move it. The control box's rules are on the right. While the line runs this shows the
# real thing. Stopped, it tries the table out with a belt full of spare ones, which cost nothing.
class_name PackCellMenu
extends CanvasLayer

const SQ := 66.0
const LEAD := 56.0                 # the belt they come in on
const DIR := "res://assets/brewery/pack_cell/"
const NONE := Vector2i(-9, -9)
const TURNS := ["right", "down", "left", "up"]

var line: PackagingLine
var sim: LineSim
var test: PackCell                 # the same table, tried out with spare ones
var tool_ := ""                    # the part being put down
var picked := -1                   # the part being set up
var cursor := PackCell.ENTRY
var slow := false
var _sees := false                 # show the cursor
var _drag := -1
var _left := 0.0
var _board: Control
var _tools: Dictionary = {}
var _side: VBoxContainer
var _rate: Label
var _hint: Label
var _msg: Label
var _slow_btn: Button
var _under: CanvasLayer
static var _pics: Dictionary = {}

static func open(pl: PackagingLine, under: CanvasLayer = null) -> PackCellMenu:
	var scene := pl.get_tree().current_scene
	if not pl.is_own() or scene == null or scene.get_node_or_null("PackCellMenu") != null:
		return null
	var m := PackCellMenu.new()
	m.name = "PackCellMenu"
	m.line = pl
	m._under = under
	scene.add_child(m)
	return m

func _ready() -> void:
	layer = 93
	process_mode = Node.PROCESS_MODE_ALWAYS
	sim = line.own_art().sim
	if _under != null:
		_under.visible = false
	get_node("/root/MenuStack").push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -626; panel.offset_right = 626
	panel.offset_top = -350; panel.offset_bottom = 350
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var h := _row(v)
	_label(h, "Your packing table", 22, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_rate = _label(h, "", 15)
	_rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h = _row(v)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	_build_tools(h)
	_board = Control.new()
	_board.custom_minimum_size = Vector2(LEAD + PackCell.W * SQ, PackCell.H * SQ)
	_board.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_board.focus_mode = Control.FOCUS_ALL
	_board.clip_contents = true
	_board.draw.connect(_draw_board)
	_board.gui_input.connect(_on_board)
	_board.mouse_exited.connect(func() -> void: _sees = _board.has_focus())
	_board.focus_entered.connect(func() -> void: _sees = true)
	h.add_child(_board)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	h.add_child(scroll)
	_side = VBoxContainer.new()
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side.add_theme_constant_override("separation", 6)
	scroll.add_child(_side)
	_msg = _label(v, "", 13, NLStyle.GOLD)
	_hint = _label(v, "", 14, NLStyle.PEACH)
	_hint.custom_minimum_size.y = 40
	h = _row(v)
	_button(h, "Show me one that works", _example)
	_slow_btn = _button(h, "", func() -> void: slow = not slow)
	_button(h, "Take everything off", _clear)
	_button(h, "Back to the line", _close)
	_restart()
	_fill_side()
	(_tools["plate"] as Button).grab_focus.call_deferred()

func _build_tools(h: Control) -> void:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 176
	col.add_theme_constant_override("separation", 5)
	h.add_child(col)
	for k: String in PackCell.PARTS:
		var d: Dictionary = PackCell.PARTS[k]
		var b := _button(col, "%s  %s" % [d["name"], "$%d" % d["price"] if d["price"] > 0 else "free"], _pick_tool.bind(k))
		b.custom_minimum_size.y = 44
		b.icon = pic(k + "_up" if k == "rod" else ("push_body" if k == "pusher" else k))
		b.expand_icon = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = d["about"]
		_tools[k] = b
	_label(col, "Pick a part and click a square. Click one on the table to set it up, or drag it somewhere else.", 12, NLStyle.CHALK_SOFT)

static func pic(key: String) -> Texture2D:
	if not _pics.has(key):
		_pics[key] = load(DIR + key + ".png")
	return _pics[key]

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
	b.custom_minimum_size = Vector2(0, 30)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(func() -> void:
		_msg.text = ""
		action.call())
	to.add_child(b)
	return b

# ── Changing it ───────────────────────────────────────────────────

func cell() -> PackCell:
	return sim.cell

## Do it if it can be paid for. Anything standing on the table is packed by hand first.
func _pay(change: Callable) -> bool:
	var parts: Array = cell().cell["parts"].duplicate(true)
	var rules: Array = cell().cell["rules"].duplicate(true)
	sim.clear_cell()
	change.call()
	var ok := OwnLineBuilder.settle(line.own, get_node("/root/EconomyManager"))
	if not ok:
		cell().cell["parts"] = parts
		cell().cell["rules"] = rules
		_msg.text = "You can't afford that yet."
	if cell().part(picked).is_empty():
		picked = -1
	cell().reset()
	_restart()
	_fill_side()
	return ok

## Start trying it out from an empty table.
func _restart() -> void:
	test = PackCell.new({"parts": cell().cell["parts"], "rules": cell().cell["rules"], "next": 0})

func _pick_tool(k: String) -> void:
	tool_ = "" if tool_ == k else k
	picked = -1
	if tool_ != "":
		_msg.text = str(PackCell.PARTS[k]["about"]) + " Now click a square."
		if get_node("/root/PadUI").using_pad:
			_board.grab_focus()
	_fill_side()

## The one on top in a square.
func _top(c: Vector2i) -> int:
	var all := cell().here(c)
	for p: Dictionary in all:
		if PackCell.sits_on(p["k"]):
			return int(p["id"])
	return int(all[0]["id"]) if not all.is_empty() else -1

func press(c: Vector2i) -> void:
	_msg.text = ""
	if tool_ != "":
		put(tool_, c)
		return
	var all := cell().here(c)
	var n := all.map(func(p: Dictionary) -> int: return int(p["id"])).find(picked)
	picked = int(all[(n + 1) % all.size()]["id"]) if n >= 0 else _top(c)       # again = what's under it
	_drag = picked
	_fill_side()

func put(k: String, c: Vector2i) -> void:
	var ids := {"new": -1}
	var why := cell().problem(cell().fresh(k, c))
	if why != "":
		_msg.text = why
	elif _pay(func() -> void: ids["new"] = cell().add(k, c)) and k != "plate":
		picked = ids["new"]
		_fill_side()

func move(id: int, by: Vector2i) -> void:
	var p := cell().part(id)
	if p.is_empty() or by == Vector2i.ZERO:
		return
	var to := p.duplicate()
	to["x"] = int(p["x"]) + by.x
	to["y"] = int(p["y"]) + by.y
	_change(to)

## Swap a part for `to`, the same one with something different, if there's room.
func _change(to: Dictionary) -> void:
	var why := cell().problem(to)
	if why != "":
		_msg.text = why
	else:
		_pay(func() -> void: cell().part(int(to["id"])).merge(to, true))

func _set_opt(key: String, v: Variant) -> void:
	var to := cell().part(picked).duplicate()
	to[key] = v
	_change(to)

func turn() -> void:
	var p := cell().part(picked)
	if p.has("d"):
		_set_opt("d", (int(p["d"]) + 1) % (4 if p["k"] == "pusher" else 2))

func take_off(id: int) -> void:
	if id >= 0:
		_pay(cell().remove.bind(id))

func _example() -> void:
	tool_ = ""
	if _pay(cell().example):
		_msg.text = "The beam sees the third one: the rod holds the rest back while the pusher moves three into the carrier."

func _clear() -> void:
	_pay(func() -> void:
		cell().cell["parts"] = []
		cell().cell["rules"] = [])

# ── What's picked, and the rules ──────────────────────────────────

func _fill_side() -> void:
	for c in _side.get_children():
		_side.remove_child(c)
		c.queue_free()
	var p := cell().part(picked)
	if not p.is_empty():
		_label(_side, cell().name_of(picked), 17, NLStyle.GOLD)
		_label(_side, PackCell.PARTS[p["k"]]["about"], 13, NLStyle.CHALK_SOFT)
		var r := _row(_side)
		if p["k"] == "pusher":
			_button(r, "Turn it (pushes %s)" % TURNS[int(p["d"])], turn)
		elif p["k"] == "carrier":
			_button(r, "Turn it", turn)
		elif p["k"] == "rod":
			_button(r, "Starts %s" % ("up" if p["up"] else "down"), func() -> void: _set_opt("up", not cell().part(picked)["up"]))
		_button(r, "Take it off", func() -> void: take_off(picked))
		if p.has("n"):
			r = _row(_side)
			var n := int(p["n"])
			_label(r, {"pusher": "%d squares wide", "divider": "%d to each lane in turn", "counter": "Counts to %d"}[p["k"]] % n, 14)
			_button(r, "–", _set_opt.bind("n", maxi(n - 1, 1)))
			_button(r, "+", _set_opt.bind("n", mini(n + 1, 6 if p["k"] == "pusher" else 24)))
	_label(_side, "The control box", 17, NLStyle.GOLD)
	var most := cell().most_rules()
	if most == 0:
		_label(_side, "Put a control box on the table to give the parts rules: when this happens, do that.", 13, NLStyle.CHALK_SOFT)
		return
	var says := cell().can_say()
	var does := cell().can_do()
	var rules: Array = cell().cell["rules"]
	if not rules.is_empty():
		var top := _row(_side)
		_label(top, "When this happens", 13, NLStyle.CHALK_SOFT)
		_label(top, "do this", 13, NLStyle.CHALK_SOFT)
	for i in rules.size():
		var r := _row(_side)
		_choice(r, says, rules[i], "when", PackCell.SAYS)
		_choice(r, does, rules[i], "do", PackCell.TOLD)
		var x := _button(r, "×", func() -> void:
			rules.remove_at(i)
			_restart()
			_fill_side())
		x.size_flags_horizontal = Control.SIZE_SHRINK_END
		x.tooltip_text = "Rub this rule out"
	if says.is_empty() or does.is_empty():
		_label(_side, "Rules need something that notices (a light beam or a counter) and something that acts (a pusher or a stop rod).", 13, NLStyle.CHALK_SOFT)
	elif rules.size() < most:
		_button(_side, "Add a rule  (%d of %d)" % [rules.size(), most], func() -> void:
			cell().rule(says[0][0], says[0][1], does[0][0], does[0][1])
			_restart()
			_fill_side())
	else:
		_label(_side, "That's all it holds. Another control box has room for four more.", 13, NLStyle.CHALK_SOFT)

func _choice(to: Control, from: Array, rule: Dictionary, key: String, table: Dictionary) -> void:
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.custom_minimum_size = Vector2(0, 32)
	o.clip_text = true
	o.fit_to_longest_item = false
	o.add_theme_font_size_override("font_size", 12)
	for n in from.size():
		o.add_item(cell().words(from[n], table))
		if int(rule[key][0]) == from[n][0] and rule[key][1] == from[n][1]:
			o.select(n)
	o.tooltip_text = o.text
	o.item_selected.connect(func(n: int) -> void:
		rule[key] = from[n].duplicate()
		o.tooltip_text = o.text
		_restart())
	to.add_child(o)

# ── The table ─────────────────────────────────────────────────────

func square_at(p: Vector2) -> Vector2i:
	var c := Vector2i(floori((p.x - LEAD) / SQ), floori(p.y / SQ))
	return c if PackCell.inside(c) else NONE

func _on_board(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var c := square_at(e.position)
		_sees = c != NONE
		if c != NONE:
			cursor = c
	elif e is InputEventMouseButton:
		var c := square_at(e.position)
		if e.button_index == MOUSE_BUTTON_LEFT and e.pressed and c != NONE:
			cursor = c
			_from = c
			press(c)
		elif e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
			if c != NONE and _drag >= 0:
				move(_drag, c - _from)
			_drag = -1
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed and c != NONE:
			_msg.text = ""
			if tool_ != "":
				_pick_tool(tool_)
			else:
				take_off(_top(c))
	elif e.is_action_pressed("ui_accept"):
		press(cursor)
		_drag = -1
		_board.accept_event()
	else:
		for n in 4:
			if e.is_action_pressed(["ui_right", "ui_down", "ui_left", "ui_up"][n], true) and PackCell.inside(cursor + PackCell.DIRS[n]):
				cursor += PackCell.DIRS[n]                       # off the edge: on to the next button
				_board.accept_event()
				return

var _from := NONE

func _at(c: Vector2) -> Vector2:
	return Vector2(LEAD, 0) + (c + Vector2(0.5, 0.5)) * SQ

## A picture `size` squares big with its middle at `mid`, turned.
func _pic(key: String, mid: Vector2, size := Vector2.ONE, angle := 0.0, tint := Color.WHITE, off := Vector2.ZERO) -> void:
	_board.draw_set_transform(mid, angle)
	_board.draw_texture_rect(pic(key), Rect2((off - size * 0.5) * SQ, size * SQ), false, tint)
	_board.draw_set_transform(Vector2.ZERO)

func shown() -> PackCell:
	return cell() if line._run.is_running else test

func _draw_board() -> void:
	var t := shown()
	for y in PackCell.H:
		for x in PackCell.W:
			_pic("floor", _at(Vector2(x, y)))
	_board.draw_rect(Rect2(0, 0, LEAD, PackCell.H * SQ), Color("2a1d11"))
	_pic("belt", Vector2(LEAD - SQ * 0.5, _at(Vector2(PackCell.ENTRY)).y))
	for p: Dictionary in t.cell["parts"]:
		if p["k"] in ["plate", "divider", "carrier"]:
			_part(t, p)
	for p: Dictionary in t.parts("rod"):
		if not t.now(p)["up"]:
			_part(t, p)
	for it: Array in t.live["items"]:
		var u: float = 1.0 - float(it[4]) / maxf(float(it[5]), 0.001)
		var at := Vector2(it[2], it[3]).lerp(Vector2(it[0], it[1]), u)
		_pic("bottle" if sim.is_bottle else "can", _at(at))
	for p: Dictionary in t.cell["parts"]:
		if not p["k"] in ["plate", "divider", "carrier"] and not (p["k"] == "rod" and not t.now(p)["up"]):
			_part(t, p)
	for p: Dictionary in t.parts("divider"):
		_pic("blade", _at(Vector2(PackCell.at(p))) - Vector2(0.3, 0) * SQ, Vector2.ONE, 0.42 * int(t.now(p)["side"]), Color.WHITE, Vector2(0.3, 0))
	for p: Dictionary in t.cell["parts"]:                  # which is which, when there are two
		var name_ := t.name_of(int(p["id"]))
		if p["k"] != "plate" and name_.right(1).is_valid_int():
			_text(name_.get_slice(" ", name_.get_slice_count(" ") - 1), _at(Vector2(PackCell.at(p))) + Vector2(-SQ * 0.46, -SQ * 0.22), 13, NLStyle.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	var sel := t.part(picked)
	if not sel.is_empty():
		_box_round(PackCell.squares(sel), NLStyle.GOLD)
	if _sees and tool_ != "":
		var p := cell().fresh(tool_, cursor)
		_box_round(PackCell.squares(p), Color("7fd36b") if cell().problem(p) == "" else Color("e2584a"))
	elif _sees:
		_box_round([cursor], Color(1, 1, 1, 0.6))

func _box_round(squares: Array, col: Color) -> void:
	var r := Rect2(Vector2(squares[0]), Vector2.ONE)
	for c: Vector2i in squares:
		r = r.merge(Rect2(Vector2(c), Vector2.ONE))
	r = Rect2(Vector2(LEAD, 0) + r.position * SQ, r.size * SQ)
	_board.draw_rect(r.grow(-2), Color(col, 0.15))
	_board.draw_rect(r.grow(-2), col, false, 3.0)

func _text(s: String, at: Vector2, size: int, col: Color, side := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var f := ThemeDB.fallback_font
	_board.draw_string_outline(f, at, s, side, SQ if side == HORIZONTAL_ALIGNMENT_CENTER else -1.0, size, 4, Color(0, 0, 0, 0.8))
	_board.draw_string(f, at, s, side, SQ if side == HORIZONTAL_ALIGNMENT_CENTER else -1.0, size, col)

func _part(t: PackCell, p: Dictionary) -> void:
	var s := t.now(p)
	var at := _at(Vector2(PackCell.at(p)))
	match str(p["k"]):
		"rod":
			_pic("rod_up" if s["up"] else "rod_down", at)
		"carrier":
			var tall := int(p["d"]) % 2 == 1
			var mid := at + (Vector2(0.5, 1.0) if tall else Vector2(1.0, 0.5)) * SQ
			var gone := clampf(float(s["t"]) / PackCell.SWAP_S, 0.0, 1.0) if s["state"] == "away" else 0.0
			_pic("carrier", mid, Vector2(3, 2) * (1.0 - 0.12 * gone), PI * 0.5 if tall else 0.0, Color(1, 1, 1, 1.0 - gone * 0.85))
		"pusher":
			_pusher(p, s)
		"beam":
			_pic("beam", at)
			_board.draw_line(at - Vector2(0, 0.32) * SQ, at + Vector2(0, 0.32) * SQ, Color(1.0, 0.25, 0.2, 0.9 if s["seen"] else 0.45), 3.0 if s["seen"] else 1.5)
		"counter":
			_pic("counter", at)
			_text(str(int(s["n"])), at + Vector2(-SQ * 0.5, -SQ * 0.29), 12, Color("7dff9a"))
		_:
			_pic(p["k"], at)

func _pusher(p: Dictionary, s: Dictionary) -> void:
	var n := int(p["n"])
	var all := PackCell.squares(p)
	var mid := _at((Vector2(all[0]) + Vector2(all[n - 1])) * 0.5)
	var angle := (int(p["d"]) + 1) * PI * 0.5
	var out := 0.0
	match str(s["state"]):
		"out": out = 1.0 - float(s["t"]) / PackCell.OUT_S
		"back": out = float(s["t"]) / PackCell.BACK_S
		"jam": out = 0.6
	_pic("push_arm", mid, Vector2(0.3, 0.2 + out), angle, Color.WHITE, Vector2(0, -0.28 - out * 0.5))
	_pic("push_body", mid, Vector2.ONE, angle)
	for k in n:
		_pic("push_bar", mid, Vector2(1, 0.3), angle, Color(1, 0.6, 0.55) if s["state"] == "jam" else Color.WHITE, Vector2(k - (n - 1) * 0.5, -0.42 - out))

# ── Each frame ────────────────────────────────────────────────────

func _process(d: float) -> void:
	if not is_instance_valid(line) or not line.is_own():
		return
	var on: bool = line._run.is_running
	if not on:
		_left = minf(_left + d * (0.25 if slow else 1.0), 0.25)
		while _left >= LineSim.STEP:
			_left -= LineSim.STEP
			test.step(LineSim.STEP, func() -> bool: return true, sim.belt_gap(2), true)
	for k: String in _tools:
		_tools[k].modulate.a = 1.0 if tool_ == k else 0.75
	_slow_btn.text = "Full speed" if slow else "Slow it down to watch"
	_slow_btn.disabled = on
	var can := sim.per_minute(sim.cell.best(sim.belt_gap(2)))
	_rate.text = "%s Up to %.0f %s a minute." % ["The real thing, running." if on else "Trying it out with spare %s." % sim.thing(), can, sim.thing()]
	_hint.text = shown().hint()
	if _hint.text == "":
		var most := sim.per_minute(minf(sim.top_speed("filler"), sim.top_speed("labeler")))
		_hint.text = "It works, and keeps up with the rest of the line, which can send it %.0f a minute." % most
		if can < most:
			_hint.text = "It works, but the rest of the line can send it %.0f a minute. Look for what has to wait. A lane divider can fill one row while another is being pushed." % most
	_board.queue_redraw()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if tool_ != "":
			_pick_tool(tool_)
		else:
			_close()
	elif picked >= 0 and ((e is InputEventKey and e.pressed and e.keycode == KEY_R) or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_RIGHT_SHOULDER)):
		get_viewport().set_input_as_handled()
		turn()
	elif picked >= 0 and e is InputEventKey and e.pressed and e.keycode == KEY_DELETE:
		get_viewport().set_input_as_handled()
		take_off(picked)

func _close() -> void:
	if is_queued_for_deletion():
		return
	set_process(false)
	line._store_tier_state()
	get_node("/root/MenuStack").pop()
	if is_instance_valid(_under):
		_under.visible = true
		_under.call("back_from_table")
	queue_free()
