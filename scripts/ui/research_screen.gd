# research_screen.gd — root of scenes/research_screen.tscn (a CanvasLayer).
# Launched from the Brewer's Desk computer's Research tab.
#
# Flow: TOPICS → SOURCE → READ → (deep dive) → QUIZ → RESULT
#
# ⚠ THE RULE THIS SCREEN EXISTS TO ENFORCE:
# The player must be able to SEE the risk before they take it. The UNVERIFIED
# badge is shown before a single word of article body, on the source picker AND
# again at the top of the article. The article is marked, never the individual
# claims — flagging the lie would remove the trap; flagging the source is what
# makes the decision honest.
#
# The result screen NEVER reveals the trap outcome. "2/2 — good work" is what
# a player sees whether or not they just picked up a false belief.
extends CanvasLayer
class_name ResearchScreen

signal closed

## Preloaded script, not the autoload — see ResearchArticle for why.
const LearningScript = preload("res://scripts/progression/learning_system.gd")

enum View { TOPICS, SOURCE, READ, QUIZ, RESULT }

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_BAD    := Color(0.90, 0.35, 0.35)

var _view: int = View.TOPICS
var _topic_id: String = ""
var _article = null
var _depth: int = 0
var _answers: Dictionary = {}
var _dive: Dictionary = {}
var _defer: bool = false
var _result: Dictionary = {}
var _filter_unstudied: bool = false
var _open_category: int = -1

var _body: VBoxContainer
var _header: Label


func _ready() -> void:
	layer = 11
	# MenuStack.push() pauses the tree; without this the screen's own buttons
	# (Close included) and Esc never get input while it's up.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_chrome()
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_refresh()


func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()


func _state():
	return get_node_or_null("/root/ResearchState")


func _learning():
	return get_node_or_null("/root/LearningSystem")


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
	_header.text = "RESEARCH"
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
	_body.add_theme_constant_override("separation", 6)
	scroll.add_child(_body)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _view == View.TOPICS:
			closed.emit()
			queue_free()
		else:
			_view = View.TOPICS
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


func _btn(text: String, cb: Callable, min_w: int = 0) -> Button:
	var b := Button.new()
	b.text = text
	if min_w > 0:
		b.custom_minimum_size = Vector2(min_w, 36)
	b.pressed.connect(cb)
	_body.add_child(b)
	return b


func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	match _view:
		View.TOPICS: _build_topics()
		View.SOURCE: _build_source()
		View.READ:   _build_read()
		View.QUIZ:   _build_quiz()
		View.RESULT: _build_result()


# ─── View: topic tree ────────────────────────────────────────────────────────

func _build_topics() -> void:
	_header.text = "RESEARCH"
	var st = _state()
	var ls = _learning()
	if st == null or ls == null:
		_line("(Research system not loaded)")
		return

	var all: Array = ResearchDatabase.all_topics()
	var done := 0
	for t in all:
		if st.depth_of(t.id) > 0:
			done += 1
	_line("%d of %d topics studied." % [done, all.size()], 14)

	# The standing to-do list: things you have reason to doubt.
	var contested: Array = st.contested.keys()
	if not contested.is_empty():
		_line("")
		_line("OPEN QUESTIONS", 13, COL_WARN)
		for tid in contested:
			var t = ResearchDatabase.get_topic(str(tid))
			if t:
				_line("  ⚠ %s — a claim here is contested and unresolved." % t.title, 12, COL_WARN)

	var filter_row := HBoxContainer.new()
	_body.add_child(filter_row)
	var cb := CheckBox.new()
	cb.text = "Show only what I haven't studied"
	cb.button_pressed = _filter_unstudied
	cb.toggled.connect(func(on):
		_filter_unstudied = on
		_refresh()
	)
	filter_row.add_child(cb)

	# 171 topics needs a tree, not a list — collapse by category.
	for cat in [ResearchDatabase.Category.PROCESS, ResearchDatabase.Category.FAMILY,
			ResearchDatabase.Category.YEAST, ResearchDatabase.Category.ADJUNCT,
			ResearchDatabase.Category.STYLE, ResearchDatabase.Category.MALT,
			ResearchDatabase.Category.HOP]:
		var topics: Array = ResearchDatabase.topics_in_category(cat)
		if _filter_unstudied:
			var filtered := []
			for t in topics:
				if st.depth_of(t.id) == 0:
					filtered.append(t)
			topics = filtered
		if topics.is_empty():
			continue

		var open: bool = _open_category == cat
		var head := Button.new()
		head.text = "%s  %s  (%d)" % ["▾" if open else "▸",
			ResearchDatabase.category_label(cat), topics.size()]
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.add_theme_font_size_override("font_size", 15)
		head.add_theme_color_override("font_color", COL_HEADER)
		head.flat = true
		var this_cat: int = cat
		head.pressed.connect(func():
			_open_category = -1 if _open_category == this_cat else this_cat
			_refresh()
		)
		_body.add_child(head)

		if not open:
			continue
		for t in topics:
			_topic_row(t, st)


func _topic_row(t, st) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)

	var b := Button.new()
	b.text = "   " + t.title
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(280, 26)
	b.add_theme_font_size_override("font_size", 13)
	var tid: String = t.id
	b.pressed.connect(func():
		_topic_id = tid
		_view = View.SOURCE
		_refresh()
	)
	row.add_child(b)

	var depth: int = st.depth_of(t.id)
	var status := Label.new()
	if st.is_contested(t.id):
		status.text = "⚠ contested"
		status.add_theme_color_override("font_color", COL_WARN)
	elif depth > 0:
		status.text = "%s · %d/2" % [ResearchState.depth_label(depth), st.score_of(t.id)]
		status.add_theme_color_override("font_color",
			COL_GOOD if depth >= ResearchState.Depth.DEEP else COL_DIM)
	else:
		status.text = "—"
		status.add_theme_color_override("font_color", COL_DIM)
	status.add_theme_font_size_override("font_size", 12)
	row.add_child(status)


# ─── View: source picker ─────────────────────────────────────────────────────

func _build_source() -> void:
	var t = ResearchDatabase.get_topic(_topic_id)
	var st = _state()
	if t == null or st == null:
		_view = View.TOPICS
		_refresh()
		return

	_header.text = t.title.to_upper()
	_btn("‹ Back to topics", func():
		_view = View.TOPICS
		_refresh()
	)
	_line("")
	if t.blurb != "":
		_line(t.blurb, 13)
	_line("")
	_line("HOW DO YOU WANT TO LEARN THIS?", 14, COL_HEADER)
	_line("")

	# ── Free source ─────────────────────────────────────────────────────────
	_line("Search online — free", 14, COL_DIM)
	_line("  ⚠ UNVERIFIED SOURCE — claims not independently checked", 13, COL_WARN)
	_line("  Skim: about %d hours · raises your ceiling to %d" %
		[int(ResearchState.SKIM_HOURS), int(ResearchState.SKIM_CEILING)], 12)
	_btn("Skim it", func(): _begin(ResearchState.Depth.SKIM), 220)

	_line("  Deep dive: about %d hours · ceiling %d · cross-references other sources" %
		[int(ResearchState.DEEP_HOURS), int(ResearchState.DEEP_CEILING)], 12)
	# Deep dive gives a HIGHER ceiling than a skim on purpose — the careful
	# option must have upside, not just protection, or it reads as a tax.
	if st.can_adjudicate(_topic_id):
		_line("  You know enough here to judge a disputed claim yourself.", 12, COL_GOOD)
	else:
		_line("  You may not know enough to settle a disagreement between sources.", 12, COL_DIM)
	_btn("Deep dive", func(): _begin(ResearchState.Depth.DEEP), 220)

	_line("")
	# ── Institute ───────────────────────────────────────────────────────────
	var cost: float = st.institute_cost(_topic_id)
	_line("Meridian Institute of Brewing", 14, COL_DIM)
	_line("  ✓ VERIFIED — everything here is correct", 13, COL_GOOD)
	_line("  About %d hours · $%d · ceiling %d · clears anything you had wrong" %
		[int(ResearchState.INSTITUTE_HOURS), int(cost), int(ResearchState.INSTITUTE_CEILING)], 12)
	var em = get_node_or_null("/root/EconomyManager")
	var afford: bool = em == null or em.can_afford(cost)
	var ib := _btn("Take the course — $%d" % int(cost),
		func(): _begin(ResearchState.Depth.INSTITUTE), 220)
	ib.disabled = not afford
	if not afford:
		_line("  Not enough money.", 12, COL_BAD)


func _begin(depth: int) -> void:
	var st = _state()
	_depth = depth
	_answers.clear()
	_dive.clear()
	_defer = false

	var source: int = ResearchArticle.Source.INSTITUTE if depth == ResearchState.Depth.INSTITUTE \
		else ResearchArticle.Source.FREE_WEB
	_article = ResearchArticle.build(_topic_id, source)

	if depth == ResearchState.Depth.INSTITUTE:
		var em = get_node_or_null("/root/EconomyManager")
		var cost: float = st.institute_cost(_topic_id)
		if em and em.has_method("spend_money") and not em.spend_money(cost):
			return

	_advance_clock(st.hours_for(depth))
	_view = View.READ
	_refresh()


## Studying burns the clock — that's the real currency. Five extra hours is
## most of a working day you could have spent brewing.
func _advance_clock(hours: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	if "minute_of_day" in tm:
		tm.minute_of_day = minf(tm.minute_of_day + hours * 60.0, 24.0 * 60.0 - 1.0)
	if "hour" in tm:
		tm.hour = clampi(tm.hour + int(hours), 0, 23)


# ─── View: the article ───────────────────────────────────────────────────────

func _build_read() -> void:
	if _article == null:
		_view = View.TOPICS
		_refresh()
		return

	_header.text = _article.title
	_line(_article.source_name, 13, COL_DIM)

	# The badge, before a word of body.
	if _article.source == ResearchArticle.Source.FREE_WEB:
		_line("⚠ UNVERIFIED SOURCE — claims not independently checked", 13, COL_WARN)
	else:
		_line("✓ VERIFIED — %s course materials" % ResearchArticle.INSTITUTE_NAME, 13, COL_GOOD)
	_line("%d claims in this article." % _article.claims.size(), 12, COL_DIM)
	_line("")

	for i in _article.claims.size():
		var mark := "  •  "
		# Only mark the contested claim AFTER a deep dive has found it. Before
		# that the article is flagged, not the individual claims — flagging the
		# lie up front would remove the trap entirely.
		if _dive.get("contested", false) and int(_dive.get("claim_index", -1)) == i:
			mark = "  ⚠  "
		_line(mark + str(_article.claims[i]), 13,
			COL_WARN if mark.contains("⚠") else Color(0.82, 0.80, 0.74))
		_line("")

	# ── Deep dive result ────────────────────────────────────────────────────
	if _depth == ResearchState.Depth.DEEP and _dive.is_empty():
		_btn("Cross-reference other sources", func():
			_dive = _state().deep_dive(_article)
			_refresh()
		, 260)
		return

	if not _dive.is_empty():
		_line("─────────────────────────────", 13, COL_DIM)
		if bool(_dive.get("contested", false)):
			_line("You cross-reference three other sources. Two claims check out.", 13)
			_line("The third is CONTESTED.", 13, COL_WARN)
			_line(str(_dive.get("reason", "")), 13,
				COL_GOOD if bool(_dive.get("can_adjudicate", false)) else COL_WARN)
			_line("")
			if not bool(_dive.get("can_adjudicate", false)):
				# The cautious player's out: knowing that you don't know is a
				# legitimate state, and it guarantees no false belief.
				_line("You can take the claim anyway, or set it aside unresolved.", 12, COL_DIM)
				_btn("Set it aside — form no view on this", func():
					_defer = true
					_view = View.QUIZ
					_refresh()
				, 300)
		else:
			_line(str(_dive.get("reason", "")), 13, COL_GOOD)
		_line("")

	_btn("Take the quiz", func():
		_view = View.QUIZ
		_refresh()
	, 220)


# ─── View: quiz ──────────────────────────────────────────────────────────────

func _build_quiz() -> void:
	_header.text = "QUIZ — " + str(ResearchDatabase.get_topic(_topic_id).title)
	_line("Two scored questions. Answer what you think is right.", 13, COL_DIM)
	_line("")

	for q in _article.questions:
		var question = q
		# A deferred claim means the player declined to form a view — don't
		# make them answer the contested question at all.
		if _defer and question.slot == ResearchArticle.Slot.TRAP:
			continue
		_line(question.prompt, 14, COL_HEADER)
		var group := ButtonGroup.new()
		for i in question.options.size():
			var opt := CheckBox.new()
			opt.text = str(question.options[i])
			opt.button_group = group
			opt.add_theme_font_size_override("font_size", 13)
			var slot: int = question.slot
			var idx: int = i
			opt.toggled.connect(func(on):
				if on:
					_answers[slot] = idx
			)
			_body.add_child(opt)
		_line("")

	_btn("Submit", func():
		_result = _state().complete_study(_article, _depth, _answers, _defer)
		_apply_notebook()
		_view = View.RESULT
		_refresh()
	, 220)


## Write what was learned into the notebook WITH ITS SOURCE. This is the
## fairness lever: an unverified claim never enters the player's own trusted
## record looking like a verified one.
func _apply_notebook() -> void:
	var nb = get_node_or_null("/root/BrewersNotebook")
	var t = ResearchDatabase.get_topic(_topic_id)
	if nb == null or t == null or int(_result.get("score", 0)) <= 0:
		return

	var prov: int = BrewersNotebook.Provenance.UNVERIFIED
	if _depth == ResearchState.Depth.INSTITUTE:
		prov = BrewersNotebook.Provenance.VERIFIED
	elif bool(_result.get("deferred", false)):
		prov = BrewersNotebook.Provenance.CONTESTED

	nb.record_from_research("research_" + _topic_id, t.title,
		ResearchDatabase.category_label(t.category),
		"\n\n".join(_article.claims), prov, _article.source_name)


# ─── View: result ────────────────────────────────────────────────────────────

func _build_result() -> void:
	var t = ResearchDatabase.get_topic(_topic_id)
	_header.text = "RESULT"
	var score: int = int(_result.get("score", 0))

	# ⚠ The trap outcome is NEVER shown here. A player who just picked up a
	# false belief sees exactly what a player who didn't sees.
	var verdict := "%d/2" % score
	match score:
		2: verdict += " — good work."
		1: verdict += " — you got the gist."
		_: verdict += " — that didn't stick. You can study it again."
	_line(verdict, 18, COL_GOOD if score > 0 else COL_WARN)
	_line("")
	_line("%s · %s" % [t.title, ResearchState.depth_label(_depth)], 13)

	if score > 0:
		_line("Ceiling for %s raised to %d." %
			[LearningScript.display_name(t.skill), int(_result.get("ceiling", 70))], 13, COL_GOOD)
		_line("+%.0f knowledge." % float(_result.get("gained", 0.0)), 13, COL_GOOD)

	if bool(_result.get("deferred", false)):
		_line("")
		_line("You've left one claim unresolved. It's noted in your notebook.", 13, COL_WARN)

	_line("")
	_btn("Back to topics", func():
		_view = View.TOPICS
		_article = null
		_refresh()
	, 220)


# ─── First-trap teaching popup ───────────────────────────────────────────────

## Shown ONCE, the first time the player picks up any misconception. It
## establishes the RULE without naming which fact is wrong — that's the
## difference between a system and a gotcha. After this they're playing
## informed. Called from the computer menu on the ResearchState signal.
static func first_trap_message() -> String:
	return "Not everything you read online is right.\n\n" + \
		"Entries from unverified sources are marked in your notebook. " + \
		"Worth double-checking one before you commit a batch to it — a deep " + \
		"dive costs you hours, and a course costs money, but either beats " + \
		"finding out from a judge."
