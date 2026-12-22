# fest_day_ui.gd — the FEST DAY panel at an NPC host brewery (user design 12-15).
# Tour (free questions) → action menu (15 actions) → awards ceremony.
# Controller-first: every choice is a Button (PadUI focuses the first one).
# The rules live in the FestDay autoload; this only shows them.
class_name FestDayUI
extends CanvasLayer

signal closed
signal leave_requested(paid_ride: bool)

const FH := preload("res://scripts/brewtown/fest_hosts.gd")
const FD := preload("res://scripts/brewtown/fest_day.gd")

const COL_HEAD := Color(1.0, 0.85, 0.45)
const COL_DIM := Color(0.72, 0.70, 0.64)
const COL_GOOD := Color(0.55, 0.9, 0.55)
const COL_BAD := Color(0.95, 0.5, 0.45)
const POUR_TARGET := 0.85

var mode := "menu"               # tour / menu / pick / trade / quiz / pour / notebook / ceremony / drunk
var _pick_action := ""
var _gift := false
var _last := ""                  # result of the last action
var _quiz: Dictionary = {}
var _pour_v := 0.0
var _pour_on := false

var _panel: PanelContainer
var _head: Label
var _status: Label
var _log: Label
var _body: VBoxContainer

func _fh():
	return get_node_or_null("/root/FestHosts")

func _fd():
	return get_node_or_null("/root/FestDay")

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(640, 0)
	add_child(_panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	_panel.add_child(root)
	_head = Label.new()
	_head.add_theme_font_size_override("font_size", 22)
	_head.add_theme_color_override("font_color", COL_HEAD)
	_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_head)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 15)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_status)
	_log = Label.new()
	_log.add_theme_font_size_override("font_size", 15)
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.custom_minimum_size = Vector2(620, 0)
	root.add_child(_log)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(630, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 5)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	var fd = _fd()
	if fd and not fd.tour_done:
		mode = "tour"
	refresh()

func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()

func open_mode(m: String) -> void:
	mode = m
	refresh()

func _close() -> void:
	closed.emit()
	queue_free()

# ── Building ──────────────────────────────────────────────────────────────────

func _clear() -> void:
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()

func _btn(text: String, cb: Callable, why := "") -> Button:
	var b := Button.new()
	b.text = text if why == "" else "%s   — %s" % [text, why]
	b.disabled = why != ""
	b.custom_minimum_size = Vector2(600, 36)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 17)
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	b.pressed.connect(cb)
	_body.add_child(b)
	return b

func _text(t: String, col := Color(0.92, 0.9, 0.84), size := 15) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(600, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	_body.add_child(l)
	return l

func _status_text() -> String:
	var fd = _fd()
	var col := {"clear": "clear", "tipsy": "tipsy — notes show ranges", "drunk": "DRUNK — talks can go wrong, no driving"}
	return "Actions %d / %d   ·   Buzz %d (%s)" % [fd.actions_left, FD.ACTIONS_PER_DAY, fd.buzz, col[fd.buzz_state()]]

func refresh() -> void:
	var fd = _fd()
	if fd == null:
		return
	_clear()
	_head.text = "🏆 %s at %s" % [fd.fest, fd.host]
	_status.text = _status_text()
	var st: String = fd.buzz_state()
	_status.add_theme_color_override("font_color", COL_GOOD if st == "clear" else (COL_HEAD if st == "tipsy" else COL_BAD))
	_log.text = _last
	_log.visible = _last != ""
	match mode:
		"tour": _build_tour()
		"pick": _build_pick()
		"trade": _build_trade()
		"quiz": _build_quiz()
		"pour": _build_pour()
		"notebook": _build_notebook()
		"ceremony": _build_ceremony()
		"drunk": _build_drunk()
		_: _build_menu()
	_recenter.call_deferred()
	_focus_first.call_deferred()

func _recenter() -> void:
	var vp := get_viewport().get_visible_rect().size
	var ms := _panel.get_combined_minimum_size()
	_panel.size = ms
	_panel.position = ((vp - ms) * 0.5).max(Vector2(0, 8))

func _focus_first() -> void:
	for c in _body.get_children():
		if c is Button and not (c as Button).disabled:
			(c as Button).grab_focus()
			return

# ── Tour ──────────────────────────────────────────────────────────────────────

func _build_tour() -> void:
	var fd = _fd()
	if fd.is_barred(fd.host):
		_text("%s meets you at the door. \"After last year? No tour for you.\"" % NpcBreweryCatalog.brewer_of(fd.host), COL_BAD)
	else:
		_text("TOUR — %s shows you round." % NpcBreweryCatalog.brewer_of(fd.host), COL_HEAD, 17)
		for l in fd.tour_lines():
			_text(l)
		_text("Questions left: %d" % fd.questions_left, COL_DIM)
		var topics := [["style", "🍺 \"What do the judges look for in %s?\"" % " / ".join(FH.fest_styles(fd.fest).slice(0, 2))],
			["technical", "🔧 \"How do you get your beer like this?\""],
			["other", "💬 \"How'd you end up running this place?\""]]
		for t in topics:
			var why := ""
			if t[0] in fd.asked:
				why = "asked"
			elif fd.questions_left <= 0:
				why = "no questions left"
			var topic: String = t[0]
			_btn(t[1], func(): _last = str(fd.ask(topic).get("text", "")); refresh(), why)
	_btn("✔ Thanks for the tour — on to the fest", func():
		fd.finish_tour()
		_last = "The fest is on. You have %d actions before the awards." % fd.actions_left
		open_mode("menu"))

# ── Action menu ───────────────────────────────────────────────────────────────

func _cost(a: String) -> String:
	var n := int(FD.COST.get(a, 1))
	return "%d action%s" % [n, "" if n == 1 else "s"]

func _act(label: String, action: String, cb: Callable, extra_why := "") -> void:
	var why: String = _fd().can_do(action)
	if why == "" and extra_why != "":
		why = extra_why
	_btn("%s  (%s)" % [label, _cost(action)], cb, why)

func _do(res: Dictionary) -> void:
	_last = str(res.get("text", ""))
	if bool(res.get("ok", false)) and _fd().actions_left <= 0:
		mode = "ceremony"
		_fd().run_ceremony()
	else:
		mode = "menu"
	refresh()
	if mode == "ceremony":
		AwardWinScreen.celebrate(self)

func _build_menu() -> void:
	var fd = _fd()
	if not fd.ceremony.is_empty():
		_text("The awards are done. Head home when you're ready.", COL_DIM)
		_btn("🏅 See the results again", func(): open_mode("ceremony"))
		_btn("📓 Fest Notebook", func(): open_mode("notebook"))
		_btn("Close", _close)
		return
	_act("🍺 Drink a sample…", "sample", func(): _pick("sample"))
	_act("⚖ Side-by-side taste-off with yours…", "taste_off", func(): _pick("taste_off"))
	_act("👀 Watch the judges", "watch_judges", func(): _do(fd.watch_judges()))
	_act("💬 Talk to…", "talk", func(): _gift = false; _pick("talk"))
	if not fd.bottles.is_empty():
		_act("🎁 Talk + give a bottle (%d)…" % fd.bottles.size(), "talk", func(): _gift = true; _pick("talk"))
	_act("🍻 Buy the table a round ($%d)" % int(FD.ROUND_COST), "round", func(): _do(fd.buy_round()))
	_act("🧽 Help behind the bar", "help_bar", func(): _do(fd.help_bar()))
	_act("🎓 Ask for a lesson", "lesson", func(): _do(fd.lesson()))
	_act("🤝 Propose a collab", "collab", _open_collab, fd.collab_check() if fd.can_do("collab") == "" else "")
	_act("📇 Pitch a venue rep", "pitch", func(): _do(fd.pitch_rep()))
	_act("🌾 Sell malt & hops", "sell", _open_sell)
	_act("🔁 Trade…", "trade", func(): open_mode("trade"))
	_act("🍾 Buy the fest-only bottle ($%d)" % int(FD.BOTTLE_COST), "bottles", func(): _do(fd.buy_bottles()))
	_act("🧑‍🍳 Poach one of their brewers", "poach", func(): _do(fd.poach()))
	_act("🕵 Sneak into the cellar (risky)", "sneak", func(): _do(fd.sneak()))
	_act("🫗 Pouring contest", "pour", _start_pour)
	_act("🎯 Blind style challenge", "quiz", func(): _quiz = fd.quiz_question(); open_mode("quiz"))
	_act("🥨 Eat something + drink water (−2 buzz)", "water", func(): _do(fd.eat_water()))
	_btn("📓 Fest Notebook  (free)", func(): open_mode("notebook"))
	_btn("🏅 Go to the awards now  (ends your actions)", func():
		fd.run_ceremony()
		open_mode("ceremony")
		AwardWinScreen.celebrate(self))
	_btn("Close  (walk around — E at the bar to come back)", _close)

func _pick(action: String) -> void:
	_pick_action = action
	open_mode("pick")

func _build_pick() -> void:
	var fd = _fd()
	var titles := {"sample": "Whose entry do you taste?", "taste_off": "Taste whose entry against yours?", "talk": "Who do you talk to?"}
	_text(str(titles.get(_pick_action, "")), COL_HEAD, 17)
	if _pick_action == "talk":
		for b in fd.attendees:
			var nm: String = b
			var who := NpcBreweryCatalog.brewer_of(nm)
			var tag := "  (host)" if nm == fd.host else ""
			_btn("%s — %s%s" % [who, nm, tag], func(): _do(fd.talk(nm, _gift)))
	else:
		for r in _fh().forecast(fd.fest):
			var nm: String = r["brewery"]
			_btn("%s — %s" % [nm, r["style"]], func():
				_do(fd.sample(nm) if _pick_action == "sample" else fd.taste_off(nm)))
	_btn("‹ Back", func(): open_mode("menu"))

func _build_trade() -> void:
	var fd = _fd()
	_text("Trade with %s:" % NpcBreweryCatalog.brewer_of(fd.host), COL_HEAD, 17)
	_btn("🧫 Their house yeast (a keg of slurry)", func(): _do(fd.trade("yeast")))
	_btn("🍾 Swap bottles", func(): _do(fd.trade("bottles")))
	_btn("‹ Back", func(): open_mode("menu"))

func _build_quiz() -> void:
	var fd = _fd()
	if _quiz.is_empty():
		open_mode("menu")
		return
	_text("BLIND STYLE CHALLENGE — a taster, no label.", COL_HEAD, 17)
	_text(str(_quiz["notes"]))
	for c in _quiz["choices"]:
		var ch: String = c
		_btn(ch, func():
			var ok: bool = ch == str(_quiz["answer"])
			var res: Dictionary = fd.quiz_result(ok)
			if not ok:
				res["text"] = "%s It was %s." % [res["text"], _quiz["answer"]]
			_do(res))
	_btn("‹ Back (no action spent)", func(): open_mode("menu"))

# ── Pouring contest: hold the tap, stop at the line ────────────────────────────

func _start_pour() -> void:
	_pour_v = 0.0
	_pour_on = true
	open_mode("pour")

func _build_pour() -> void:
	_text("POURING CONTEST — stop the pour on the line (%d%%). Overfill = foam everywhere." % int(POUR_TARGET * 100.0), COL_HEAD, 17)
	var bar := ProgressBar.new()
	bar.name = "PourBar"
	bar.max_value = 1.1
	bar.value = _pour_v
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(600, 34)
	_body.add_child(bar)
	_text("▲ line at %d%%" % int(POUR_TARGET * 100.0), COL_DIM, 13)
	_btn("✋ Stop the pour!", _stop_pour)

func _process(delta: float) -> void:
	if mode != "pour" or not _pour_on:
		return
	_pour_v += delta * 0.42
	var bar := _body.get_node_or_null("PourBar") as ProgressBar
	if bar:
		bar.value = _pour_v
	if _pour_v >= 1.1:
		_stop_pour()

func _stop_pour() -> void:
	if not _pour_on:
		return
	_pour_on = false
	var score := 0.0 if _pour_v >= 1.0 else clampf(1.0 - absf(_pour_v - POUR_TARGET) * 5.0, 0.0, 1.0)
	_do(_fd().pour_result(score))

# ── Hand-offs to the existing screens ────────────────────────────────────────

func _open_business(setup: Callable) -> void:
	var ps: PackedScene = load("res://scenes/brewers_screen.tscn")
	if ps == null:
		return
	var scr = ps.instantiate()
	setup.call(scr)
	get_parent().add_child(scr)
	visible = false
	scr.tree_exited.connect(func():
		if is_inside_tree():
			visible = true
			refresh())

func _open_sell() -> void:
	var fd = _fd()
	fd.spend_sell()
	_last = "You find a quiet table to talk supply."
	_open_business(func(scr): scr.open_brewery(fd.host, true))

func _open_collab() -> void:
	var fd = _fd()
	fd.spend_collab()
	_last = "You and %s sketch out a collab." % NpcBreweryCatalog.brewer_of(fd.host)
	_open_business(func(scr): scr.open_partner(NpcBreweryCatalog.brewer_of(fd.host)))

# ── Notebook + ceremony + leaving drunk ───────────────────────────────────────

func _build_notebook() -> void:
	var fd = _fd()
	_text("📓 FEST NOTEBOOK — %s" % fd.fest, COL_HEAD, 17)
	var notes: Array = fd.notes_for(fd.fest)
	if notes.is_empty():
		_text("Nothing yet. Ask questions, taste, watch the judges.", COL_DIM)
	for n in notes:
		_text("Y%d · %s: %s" % [int(n["year"]), n["kind"], n["text"]])
	var p: float = fd.prep_for(fd.fest)
	_text("Next year's %s: +%.1f from what you've learned (max %.0f)." % [fd.fest, p, FD.PREP_CAP], COL_GOOD)
	_btn("‹ Back", func(): open_mode("menu"))

func _build_ceremony() -> void:
	var fd = _fd()
	var c: Dictionary = fd.ceremony
	_text("🏅 AWARDS CEREMONY — %s" % fd.fest, COL_HEAD, 22)
	if c.is_empty():
		_text("The judges are still tasting. The hall goes quiet.", COL_DIM)
	else:
		_text("The envelopes are open. Category medals, then the Fest Winner.", COL_DIM, 15)
		var icons := ["🥇", "🥈", "🥉"]
		var names := ["Gold", "Silver", "Bronze"]
		for m in c["medals"]:
			var nm := str(m[1])
			var you := nm == "You"
			var idx := int(m[0]) - 1
			_text("%s  %s  ·  %s  —  %.1f" % [icons[idx], names[idx], "YOU" if you else nm, float(m[2])],
				COL_GOOD if you else Color(0.92, 0.9, 0.84), 18)
		if float(c["you_score"]) < 0.0:
			_text("You had no entry this year.", COL_DIM)
		else:
			_text("You placed %s of %d (%.1f)." % [FH.ordinal(int(c["place"])), int(c["field_n"]), float(c["you_score"])])
			var ym := str(c.get("your_medal", ""))
			if ym != "":
				_text("Your beer takes %s." % ym, COL_GOOD, 18)
		var w := str(c["winner"])
		if w == FH.PLAYER or bool(c.get("fest_winner", false)):
			_text("🏆 FEST WINNER — YOUR BREWERY", COL_HEAD, 22)
			_text("The room stands. Next year the fest comes home.", COL_GOOD, 16)
		else:
			_text("🏆 FEST WINNER — %s" % w, COL_HEAD, 20)
		_text("Next year's %s will be held at %s." % [fd.fest, "YOUR brewery" if w == FH.PLAYER else w], COL_HEAD)
	_btn("Done", func(): open_mode("menu"))

func _build_drunk() -> void:
	var fd = _fd()
	_text("You're in no state to drive.", COL_BAD, 18)
	_btn("🚕 Pay for a ride home ($%d)" % int(FD.RIDE_COST), func():
		if fd.pay_ride():
			leave_requested.emit(true)
			queue_free()
		else:
			_last = "You can't cover the fare."
			refresh())
	_btn("🥨 Stay and sober up (eat + water)", func():
		if fd.can_do("water") == "":
			_last = str(fd.eat_water().get("text", ""))
			mode = "drunk" if fd.is_drunk() else "menu"
			refresh()
		else:
			_sober_free())
	_btn("‹ Stay a while", _close)

## After the awards you can still sit with water and a pretzel, free.
func _sober_free() -> void:
	var fd = _fd()
	fd.buzz = maxi(0, fd.buzz - 2)
	_last = "Water and a pretzel. Buzz %d." % fd.buzz
	mode = "drunk" if fd.is_drunk() else "menu"
	refresh()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		match mode:
			"menu", "tour", "drunk", "ceremony":
				if mode == "tour":
					return       # finish the tour with its button
				_close()
			"pour":
				_stop_pour()
			_:
				open_mode("menu")
