# fest_day_ui.gd — the FEST DAY panel at an NPC host brewery (user design 12-15).
# Opened by walking up to a place or a person (open_place): the tour on arrival, a
# tent, the judges, the stage and its awards, or someone in the crowd.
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

var mode := "menu"               # tour / menu / pick / trade / quiz / pour / notebook / ceremony / verdict / scores / ready / leave / drunk
var scene = null                 # NpcBreweryScene: the crowd reacts to what you do here
var place: Dictionary = {}       # where you are: a FestGrounds station, or {kind:"guest", guest}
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

## Open at one spot on the grounds.
func open_place(p: Dictionary) -> void:
	place = p
	_last = ""
	open_mode("guest" if p["kind"] == "guest" else "menu")

func _at() -> String:
	return str(place.get("kind", "board"))

func _grounds() -> FestGrounds:
	return scene.grounds if scene else null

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
	return "Buzz %d (%s)" % [fd.buzz, col[fd.buzz_state()]]

func refresh() -> void:
	var fd = _fd()
	if fd == null:
		return
	_clear()
	_head.text = "🏆 %s at %s" % [fd.fest, fd.host_name()] if mode in ["tour", "ceremony", "verdict", "scores", "drunk", "notebook"] or place.is_empty() else str(place["label"])
	if mode == "guest":
		_head.text = str(place["guest"].info["name"])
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
		"guest": _build_guest()
		"notebook": _build_notebook()
		"ceremony": _build_ceremony()
		"verdict": _build_verdict()
		"scores": _build_scores()
		"ready": _build_ready()
		"leave": _build_leave()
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
		var topics := [["style", "🍺 \"What do the judges look for in %s?\"" % " / ".join(CupsFestsDatabase.style_labels(fd.fest, FH.fest_styles(fd.fest)).slice(0, 2)).replace("Any", "any")],
			["technical", "🔧 \"What's the trick to a good %s?\"" % fd.tip_style()],
			["other", "💬 \"How'd you end up running this place?\""]]
		for t in topics:
			var why := ""
			if t[0] in fd.asked:
				why = "asked"
			elif fd.questions_left <= 0:
				why = "no questions left"
			var topic: String = t[0]
			_btn(t[1], func(): _last = str(fd.ask(topic).get("text", "")); refresh(), why)
	_btn("✔ Thanks — on to the fest!", func():
		fd.finish_tour()
		_last = ""
		_close())

# ── Action menu ───────────────────────────────────────────────────────────────

func _act(label: String, action: String, cb: Callable, extra_why := "") -> void:
	var why: String = _fd().can_do(action)
	if why == "" and extra_why != "":
		why = extra_why
	_btn(label, cb, why)

func _do(res: Dictionary) -> void:
	_last = str(res.get("text", ""))
	mode = "menu"
	refresh()

## Awards at 5 PM, or sooner if you're done, or later if you're not.
func _build_ready() -> void:
	var early: bool = _fd().awards_ahead()
	_head.text = "🏅 The awards"
	_text("All done here?" if early else "It's awards time!", COL_HEAD, 20)
	if early:
		_text("The awards are at 5:00 PM. If you've seen it all, time can fly until then.")
	_text("Everyone gathers at the stage and the winners are read out. After that the tents and contests close, but you can still stroll around and chat.")
	if not early:
		_text("Still having fun? No rush. They'll wait for you.", COL_GOOD)
	_btn("‹ Not yet, I'll look around some more" if early else "‹ A little longer", _close)      # first = the default, so a double press starts nothing
	if early:
		_btn("⏩ Fast-forward to the awards", _skip)
	else:
		_btn("🏅 Let's go, start the awards!", _awards)

func _skip() -> void:
	var sc = scene
	_close()
	sc.skip_to_awards()

## On your way out, and the awards haven't happened yet.
func _build_leave() -> void:
	var fd = _fd()
	_head.text = "Leaving already?"
	_text("The awards haven't happened yet!", COL_HEAD, 20)
	_text("Want to see them before you go? If you leave now, the judges carry on without you and you'll hear the results tonight.")
	_btn("‹ Stay at the FEST", _close)      # first = the default, so a stray press neither ends the day nor walks out
	if fd.awards_ahead():
		_btn("⏩ Start the awards now  (time skips to 5:00 PM)", _skip)
	else:
		_btn("🏅 Start the awards", _awards)
	_btn("🚪 Leave without the awards", func():
		if fd.is_drunk() and not fd.hosting():      # (at home you can walk)
			open_mode("drunk")
			return
		leave_requested.emit(false)
		queue_free())

## The awards, on the stage, with everyone watching.
func _awards() -> void:
	var fd = _fd()
	fd.run_ceremony()
	_last = ""
	if _grounds():
		_grounds().gather(bool(fd.ceremony.get("fest_winner", false)))
	open_mode("ceremony")
	if AwardWinScreen.celebrate(self) == null:
		AwardWinScreen.show_fest(self, fd.fest)

## Say hello to the brewer at this tent (first meetings and lessons included).
func _hello() -> void:
	var g := _grounds()
	var npc = null
	if g and str(place.get("brewery", "")) == _fd().host:
		npc = scene.brewer_npc
	elif g:
		var i: int = _fd().attendees.filter(func(b): return b != _fd().host).find(place.get("brewery", ""))
		npc = g.brewers[i] if i >= 0 and i < g.brewers.size() else null
	_close()
	if npc:
		npc.interact.call_deferred(scene._player())

func _build_menu() -> void:
	var fd = _fd()
	var who := str(place.get("brewery", fd.host))
	var done: bool = not fd.ceremony.is_empty()
	var no_beer := "you didn't bring one" if fd.my_entry().is_empty() else ""
	match _at():
		"host", "booth":
			var r: Dictionary = fd.row_of(who)
			var brewer := NpcBreweryCatalog.brewer_of(who)
			_text("%s is pouring %s today." % [brewer, str(r.get("style", "their beer"))], COL_HEAD, 17)
			if fd.hosting() and not done:
				_btn("🤝 Welcome them to your FEST", func():
					if fd.host_do("welcome:" + who):
						_last = "\"Thanks for having us! Lovely place you've got here.\""
					refresh(), "welcomed" if fd.host_did("welcome:" + who) else "")
			_btn("👋 Say hello", _hello)
			if not r.is_empty():
				_act("🍺 Drink a sample", "sample", func(): _do(fd.sample(who)))
				_act("⚖ Taste it side by side with yours", "taste_off", func(): _do(fd.taste_off(who)), no_beer)
			_act("💬 Talk shop", "talk", func(): _do(fd.talk(who)))
			if not fd.bottles.is_empty():
				_act("🎁 Talk shop + give a bottle (%d)" % fd.bottles.size(), "talk", func(): _do(fd.talk(who, true)))
			if _at() == "host":
				if fd.questions_left > 0 and not done:
					_btn("🗺 Ask about the brewery  (%d question%s left)" % [fd.questions_left, "" if fd.questions_left == 1 else "s"], func(): open_mode("tour"))
				_act("🍻 Buy the brewers a round ($%d)" % int(FD.ROUND_COST), "round", func(): _do(fd.buy_round()))
				_act("🎓 Ask for a lesson", "lesson", func(): _do(fd.lesson()))
				_act("🤝 Propose a collab", "collab", _open_collab, fd.collab_check() if fd.can_do("collab") == "" else "")
				_act("🌾 Sell malt & hops", "sell", _open_sell)
				_act("🔁 Trade…", "trade", func(): open_mode("trade"))
				_act("🍾 Buy the fest-only bottle ($%d)" % int(FD.BOTTLE_COST), "bottles", func(): _do(fd.buy_bottles()))
				_act("🧑‍🍳 Poach one of their brewers", "poach", func(): _do(fd.poach()))
		"mine":
			var e: Dictionary = fd.my_entry()
			if e.is_empty():
				_text("Your tent is empty. You didn't enter a beer this year, so enjoy the day!", COL_DIM)
			else:
				_text("%s  ·  %s" % [e["brand"], e["style"]], COL_HEAD, 18)
				_text("%d glasses poured so far, and %d people liked it." % [fd.booth["poured"], fd.booth["liked"]])
				_text("People drinking it have a gold 🍺 tag. Go and ask them what they think!", COL_DIM)
				if not fd.feedback.is_empty():
					_text("Drinkers asked: %d" % fd.feedback.size(), COL_GOOD)
				_act("🚰 Pour for the crowd yourself", "work_tent", func():
					var res: Dictionary = fd.work_tent()
					if res["ok"] and _grounds():
						_grounds().rush(6)
					_do(res))
		"desk":
			_build_desk()
		"judges":
			_text("Three judges work through every beer. One of each entry is on the table for you to try, too.", COL_DIM)
			_act("👀 Watch the judges", "watch_judges", func(): _do(fd.watch_judges()))
			_act("🍺 Sample any entry…", "sample", func(): _pick("sample"))
			_act("⚖ Taste any entry against yours…", "taste_off", func(): _pick("taste_off"), no_beer)
		"stage":
			if done:
				_btn("🏅 See the results again", func(): open_mode("ceremony"))
			else:
				if fd.hosting():
					_btn("🎤 Give your welcome speech", func():
						if fd.host_do("speech") and _grounds():
							_grounds().cheer()
						_last = "\"Welcome, everyone, to %s! Glasses up!\"  Everyone cheers." % fd.host_name()
						refresh(), "done, and it was lovely" if fd.host_did("speech") else "")
				_act("🫗 Pouring contest", "pour", _start_pour)
				_act("🎯 Blind style challenge", "quiz", func(): _quiz = fd.quiz_question(); open_mode("quiz"))
		"food":
			_text("Warm pretzels and cold water. Your head will thank you.", COL_DIM)
			if done:
				_btn("🥨 Pretzel + water (−2 buzz)", _sober_free)
			else:
				_act("🥨 Pretzel + water (−2 buzz)", "water", func(): _do(fd.eat_water()))
		"buyer":
			_text("A buyer for bars around town, tasting their way through the day.", COL_DIM)
			_act("📇 Pitch your beer", "pitch", func(): _do(fd.pitch_rep()))
		"bar":
			_text("It's quieter in here. The staff door to the cellar is open a crack…", COL_DIM)
			_act("🧽 Help behind the bar", "help_bar", func(): _do(fd.help_bar()))
			_act("🕵 Sneak into the cellar (risky)", "sneak", func(): _do(fd.sneak()))
		_:
			if fd.hosting():
				_text("It's YOUR %s!" % fd.fest, COL_HEAD, 19)
				for line in ["You're the host, and the money is already coming in. Enjoy it!",
						"❗ Look for the yellow marks: little jobs only the host can sort out.", "🤝 Welcome the visiting brewers at their tents.",
						"🎤 Give a speech at the stage. The awards are at 5:00 PM, or sooner if you skip ahead.",
						"📋 Your host desk shows how it's going, and lets you redesign the tents and banners.",
						"Looking after people earns up to %d%% extra tonight. Nothing you skip costs you anything." % int(FD.HOST_BONUS_MAX * 100)]:
					_text(line)
				_btn("🎪 Let's go!", _close)
				return
			_text("What's on today", COL_HEAD, 17)
			for line in ["🎪 Tents: taste each brewery's beer and talk to the brewer.", "★ Your own tent is at the top, next to the host's.",
					"👥 The crowd: walk up to anyone and talk.", "👀 Judges' table: see what the judges like.",
					"🎤 Stage: contests, and the awards at 5.", "🥨 Pretzels: for when you've had a few.",
					"🍺 Inside the brewery: the host's bar."]:
				_text(line)
			_text("The awards are at 5:00 PM. Done early? You can skip ahead to them. Want longer? They'll wait for you. Or just head home, and hear the results tonight.", COL_GOOD)
	if not done:
		_btn("⏩ I'm done, skip to the awards…" if fd.awards_ahead() else "🏅 Start the awards…", func(): open_mode("ready"))
	_btn("📓 Fest Notebook", func(): open_mode("notebook"))
	_btn("Close", _close)

## Host desk: how it's going, what it's worth, and the look of the place.
func _build_desk() -> void:
	var fd = _fd()
	var ft = get_node_or_null("/root/FlagshipTracker")
	_text("%s  ·  %d / 100" % [fd.host_mood(), fd.host_score()], COL_HEAD, 19)
	if ft:
		var pay: float = ft.hosting_income()
		_text("Tonight's takings: %s, plus %s for looking after everyone." % [ft.dollars(pay), ft.dollars(roundf(pay * fd.host_bonus() / 10.0) * 10.0)], COL_GOOD, 17)
	var done: Array = fd.hosting_log["done"]
	var welcomed: int = done.filter(func(d): return str(d).begins_with("welcome:")).size()
	var jobs: int = done.filter(func(d): return str(d).begins_with("chore:")).size()
	for row in [[fd.host_did("speech"), "Welcome speech at the stage"], [welcomed >= fd.attendees.size(), "Brewers welcomed: %d / %d" % [welcomed, fd.attendees.size()]],
			[jobs >= FD.CHORES.size(), "❗ Little jobs sorted: %d / %d" % [jobs, FD.CHORES.size()]], [fd.host_did("pour"), "Pour for the crowd at your own tent"]]:
		_text(("✔  " if row[0] else "○  ") + str(row[1]), COL_GOOD if row[0] else COL_DIM)
	_text("Design your FEST", COL_HEAD, 17)
	for piece in FestLook.PIECES:
		var title := str(FestLook.PIECES[piece]["title"])
		_btn("🎨 %s" % title, func():
			var sc = scene
			_close()
			sc.design_look(piece))
		if FestLook.has(piece):
			_btn("      ↺ %s: back to plain colour and logo" % title, func():
				FestLook.reset(piece)
				_close()
				get_node("/root/FestMorning").go_home_fest())

# ── Talking to someone in the crowd ───────────────────────────────────────────

func _build_guest() -> void:
	var fd = _fd()
	var g: FestGuest = place["guest"]
	var mine: Dictionary = fd.my_entry()
	var had: bool = g.tried.has("You")
	var pic := TextureRect.new()
	pic.texture = CharacterBuilder.preview_texture(g.look)
	pic.custom_minimum_size = Vector2(0, 112)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_body.add_child(pic)
	if g.cup_from == "You":
		_text("They're drinking your %s." % mine["brand"], COL_HEAD, 17)
	elif g.cup_from != "":
		_text("They're drinking %s's %s." % [g.cup_from, g.cup_style], COL_DIM, 16)
	elif g.booth != "":
		_text("They're waiting in line for %s." % ("your beer" if g.booth == "You" else g.booth), COL_DIM, 16)
	else:
		_text("They're enjoying the day.", COL_DIM, 16)
	var asked: Array = g.get_meta("asked", [])
	var topic := func(label: String, id: String, cb: Callable):
		_btn(label, func():
			asked.append(id)
			g.set_meta("asked", asked)
			_last = str(cb.call())
			refresh(), "asked" if id in asked else "")
	if had:
		topic.call("🍺 \"What do you think of my beer?\"", "beer", func(): return fd.ask_guest(g.info, "beer"))
		topic.call("🔧 \"What would you change?\"", "change", func(): return fd.ask_guest(g.info, "change"))
		if g.tried["You"] >= 7.0:
			topic.call("🏠 \"Come back to our taproom sometime!\"" if fd.hosting() else "🏠 \"Come and see us at the brewery!\"", "visit", func(): return fd.ask_guest(g.info, "visit"))
	elif not mine.is_empty() and g.booth != "You" and not _grounds().gathered:
		topic.call("🍺 \"Try mine! It's the tent with the stars.\"", "invite", func():
			_grounds().invite(g)
			return "\"%s? Sure, why not!\"  They head for your tent." % mine["brand"])
	topic.call("⭐ \"What's the best beer here today?\"", "best", func(): return fd.ask_guest(g.info, "best"))
	_btn("Enjoy the fest!", _close)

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
	_act("🧫 Their house yeast (a keg of slurry)", "trade:yeast", func(): _do(fd.trade("yeast")))
	_act("🍾 Swap bottles", "trade:bottles", func(): _do(fd.trade("bottles")))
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
	_btn("‹ Back", func(): open_mode("menu"))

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

## The podium, with the medal itself on show whoever won it, and how your beer did.
func _build_ceremony() -> void:
	var fd = _fd()
	var c: Dictionary = fd.ceremony
	if c.is_empty():
		_text("🏅 AWARDS CEREMONY — %s" % fd.fest, COL_HEAD, 22)
		_text("The judges are still tasting. The hall goes quiet.", COL_DIM)
		_btn("Done", func(): open_mode("menu"))
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_body.add_child(row)
	var pic := TextureRect.new()
	pic.texture = AwardArt.texture(AwardArt.art_id(fd.fest, "Won"))
	pic.custom_minimum_size = Vector2(150, 170)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	row.add_child(pic)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var side := func(t: String, color: Color, size: int):
		var l := _text(t, color, size)
		l.custom_minimum_size.x = 430
		l.reparent(col, false)
	var w := str(c["winner"])
	var mine: bool = w == FH.PLAYER or bool(c.get("fest_winner", false))
	side.call("🏆 Fest Winner: %s" % ("YOUR BREWERY" if mine else w), COL_HEAD, 20)
	if mine:
		side.call("The crowd goes wild. Next year the fest stays right here!" if fd.hosting() else "The room stands. Next year the fest comes home.", COL_GOOD, 15)
	var icons := ["🥇", "🥈", "🥉"]
	var names := ["Gold", "Silver", "Bronze"]
	for m in c["medals"]:
		var you := str(m[1]) == "You"
		var idx := int(m[0]) - 1
		side.call("%s  %s  ·  %s  —  %.1f" % [icons[idx], names[idx], "YOU" if you else str(m[1]), float(m[2])], COL_GOOD if you else Color(0.92, 0.9, 0.84), 16)
	side.call("Next year's %s will be held at %s." % [fd.fest, "YOUR brewery" if w == FH.PLAYER else w], COL_DIM, 14)
	var r: Dictionary = fd.result_for(fd.fest, fd.year)
	if float(c["you_score"]) < 0.0:
		_text("You had no entry this year.", COL_DIM)
	else:
		var ym := str(c.get("your_medal", ""))
		_text("Your %s" % (str(r["brand"]) if not r.is_empty() else "beer") + (" takes %s!" % ym if ym != "" else ""), COL_GOOD if ym != "" else COL_HEAD, 18)
		_text("Judges:  %.1f  ·  %s of %d" % [float(c["you_score"]), FH.ordinal(int(c["place"])), int(c["field_n"])], Color(0.92, 0.9, 0.84), 16)
		if not r.is_empty():
			_text("Drinkers:  %.1f  ·  %s of %d" % [float(r["crowd"]), FH.ordinal(int(r["crowd_place"])), int(c["field_n"])], Color(0.92, 0.9, 0.84), 16)
	if not r.is_empty():
		_btn("💬 What the judges and drinkers said", func(): open_mode("verdict"))
		_btn("📋 Everyone's scores", func(): open_mode("scores"))
	_btn("Done", func(): open_mode("menu"))

## Three judges, three different notes, and a couple of drinkers.
func _build_verdict() -> void:
	var fd = _fd()
	var r: Dictionary = fd.result_for(fd.fest, fd.year)
	_text("What they said about %s" % r["brand"], COL_HEAD, 18)
	for j in r["judges"]:
		_text("Judge %s %s  ·  %.1f" % [j["who"], j["trait"], float(j["score"])], COL_GOOD if float(j["score"]) >= float(r["score"]) else COL_HEAD, 16)
		_text(str(j["text"]))
	for d in r["drinkers"]:
		_text("%s, a drinker  ·  %d:  %s" % [d["who"], int(d["score"]), d["text"]], COL_DIM)
	_text("Open this recipe on your computer to try their ideas.", COL_GOOD)
	_btn("‹ Back to the results", func(): open_mode("ceremony"))

## The whole field, best first: what the judges gave and what drinkers gave.
func _build_scores() -> void:
	var fd = _fd()
	var r: Dictionary = fd.result_for(fd.fest, fd.year)
	var rows: Array = r["rows"]
	_text("Judges decide the medals. Drinkers have their own favorites.", COL_DIM)
	var two := HBoxContainer.new()
	two.add_theme_constant_override("separation", 18)
	_body.add_child(two)
	var half := ceili(rows.size() / 2.0)
	for part in 2:
		var g := GridContainer.new()
		g.columns = 4
		g.add_theme_constant_override("h_separation", 6)
		two.add_child(g)
		for h in ["", "", "Judges", "Drinkers"]:
			_cell(g, h, COL_DIM)
		for i in range(part * half, mini((part + 1) * half, rows.size())):
			var you: bool = rows[i]["name"] == "You"
			var tint := COL_GOOD if you else Color(0.92, 0.9, 0.84)
			_cell(g, "%d." % (i + 1), tint)
			_cell(g, "YOU" if you else str(rows[i]["name"]), tint, 152)
			_cell(g, "%.1f" % float(rows[i]["score"]), tint)
			_cell(g, "%.1f" % float(rows[i]["crowd"]), tint)
	_btn("‹ Back to the results", func(): open_mode("ceremony"))

func _cell(g: GridContainer, t: String, col: Color, wide := 0) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", col)
	if wide > 0:
		l.custom_minimum_size.x = wide
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	g.add_child(l)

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
			"menu", "tour", "drunk", "ceremony", "guest", "ready", "leave":
				if mode == "tour":
					return       # finish the tour with its button
				_close()
			"pour":
				_stop_pour()
			"verdict", "scores":
				open_mode("ceremony")
			_:
				open_mode("menu")
