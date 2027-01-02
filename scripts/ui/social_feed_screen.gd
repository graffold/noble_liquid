# social_feed_screen.gd — the FEED inside the Marketing screen (SocialFeed autoload).
# The platform is Lauter ("pictures speak lauter than words", 12-17); this is its feed.
#
#   LEFT   — what to look at: Everything / Following / Your posts / About you /
#            Breweries / People / Messages.
#   MIDDLE — the posts (or the account list).
#   RIGHT  — the open post (photo, comments, like / comment / reply to nitpicks) or a
#            profile (follow, messages, poach, brewing next).
# Controller: every action is a Button (PadUI focus); "X  Close" is the B button.
extends CanvasLayer

signal closed

# (12-17) Lauter look, palette "Hop Garden" (light): colors that read on it.
const LS = preload("res://scripts/ui/lauter_style.gd")
const COL_HEAD := Color("4E7A2E")
const COL_DIM := Color("6C7A58")
const COL_GOOD := Color("3F8A3A")
const COL_BAD := Color("B8453A")
const COL_NIT := Color("C0692A")
const COL_YOU := Color("2F6FA0")
const COL_CARD := Color("F3F7EA")
const COL_CARD_YOU := Color("E6F0F6")

const MODES := [["all", "🏠  Everything"], ["following", "⭐  Following"], ["you", "📣  Your posts"],
	["about_you", "💬  About you"], ["breweries", "🍺  Breweries"], ["people", "👥  People"], ["messages", "✉  Messages"]]

var _sf
var _mode: String = "all"
var _view: Dictionary = {}          # {"kind": "post"|"person"|"brewery", "id": …}
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _toast_lbl: Label
var _head_info: Label
var _mode_btns: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 95
	_sf = get_node_or_null("/root/SocialFeed")
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	if _sf:
		_sf.ensure_ready()
	_build()
	_set_mode("all")
	var first: Button = _mode_btns.get("all")
	if first:
		first.call_deferred("grab_focus")


func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	LS.backdrop(bg)
	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 40; frame.offset_top = 30; frame.offset_right = -40; frame.offset_bottom = -30
	frame.theme = LS.build_theme()
	add_child(frame)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	frame.add_child(root)

	var header := HBoxContainer.new()
	var top_bar := LS.top_bar()   # hop-green bar so the pint's foam stands out
	root.add_child(top_bar)
	top_bar.add_child(header)
	header.add_child(LS.brand())
	var sub := Label.new()
	sub.text = "   the feed: what the town is saying"
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sub.add_theme_color_override("font_color", LS.TOP_SUB)
	header.add_child(sub)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)
	_head_info = Label.new()
	_head_info.add_theme_color_override("font_color", LS.GOLD)
	header.add_child(_head_info)
	var close_btn := Button.new()
	close_btn.text = "X  Close"
	close_btn.pressed.connect(_on_close)
	header.add_child(close_btn)
	# Keep the header pieces their natural height, centred in the green bar.
	for c in header.get_children():
		(c as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	root.add_child(HSeparator.new())

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	root.add_child(cols)

	# Scrolls: the help text is taller than the screen, and unscrolled it stretched the whole card off the bottom.
	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(232, 0)
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_scroll.follow_focus = true
	cols.add_child(left_scroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 4)
	left_scroll.add_child(left)
	for m in MODES:
		var b := Button.new()
		b.text = str(m[1])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		var mid: String = m[0]
		b.pressed.connect(func(): _set_mode(mid))
		left.add_child(b)
		_mode_btns[mid] = b
	var hint := Label.new()
	hint.text = "\nLike and comment on other breweries to make friends — catty comments make rivals. The more catty posts you publish, the cattier the wording gets.\n\nBreweries see who you follow. Leave just one out and they'll take it personally.\n\nAnswer nitpickers catty, mid or polite (~2 min each). Fans love catty, snobs respect polite — but only if the nitpicker was wrong does catty come out clean.\n\nWarm people (60+) come visit; 3 good visits makes a Regular.\n\nMessage real accounts — and poach other breweries' workers."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", COL_DIM)
	left.add_child(hint)

	_list_scroll = ScrollContainer.new()
	_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.custom_minimum_size = Vector2(380, 0)
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.follow_focus = true
	cols.add_child(_list_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	_list_scroll.add_child(_list)

	_detail_scroll = ScrollContainer.new()
	_detail_scroll.custom_minimum_size = Vector2(540, 0)
	_detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_scroll.size_flags_stretch_ratio = 1.1
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail_scroll.follow_focus = true
	cols.add_child(_detail_scroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 6)
	_detail_scroll.add_child(_detail)

	_toast_lbl = Label.new()
	_toast_lbl.add_theme_color_override("font_color", COL_GOOD)
	_toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_toast_lbl)


# ── Modes / list ──────────────────────────────────────────────────────────────

func _set_mode(m: String) -> void:
	_mode = m
	for k in _mode_btns:
		(_mode_btns[k] as Button).button_pressed = (k == m)
	_rebuild_list()
	if _view.is_empty() or m in ["all", "following", "you", "about_you"]:
		_view = {}
	_rebuild_detail()


func _rebuild_list() -> void:
	for c in _list.get_children():
		c.hide()   # hidden now so focus never lands on a dying button
		c.queue_free()
	if _sf == null:
		return
	var nits: int = _sf.open_nits().size()
	_head_info.text = ("⚠ %d nitpick%s waiting  " % [nits, "" if nits == 1 else "s"]) if nits > 0 else ""
	match _mode:
		"breweries": _list_breweries()
		"people": _list_people(false)
		"messages": _list_people(true)
		_:
			var ps: Array = _sf.posts(_mode, 60)
			if ps.is_empty():
				_list.add_child(_dim_label({"following": "Follow breweries and people to fill this list.",
					"you": "Nothing posted yet — make a post on the Marketing screen.",
					"about_you": "Nobody's talking about you yet. Open the taproom!"}.get(_mode, "Quiet day.")))
			for p: Dictionary in ps:
				_list.add_child(_post_card(p))


func _post_card(p: Dictionary) -> Control:
	var ak := str(p.get("author_kind", ""))
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_CARD_YOU if ak == "you" else COL_CARD
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(10)
	sb.border_color = LS.LINE
	sb.set_border_width_all(1)
	if bool(p.get("about_you", false)):
		sb.border_color = COL_HEAD
		sb.set_border_width_all(2)
	card.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	card.add_child(v)
	var top := Label.new()
	top.text = _byline(p)
	top.add_theme_color_override("font_color", COL_YOU if ak == "you" else (COL_HEAD if ak == "brewery" else LS.TEXT))
	top.add_theme_font_size_override("font_size", 13)
	top.clip_text = true
	top.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(top)
	var body := Label.new()
	body.text = str(p.get("text", ""))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if str(p.get("tone", "")) == "bad":
		body.add_theme_color_override("font_color", COL_BAD)
	v.add_child(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var stats := Label.new()
	var cm: Array = p.get("comments", [])
	stats.text = "♥ %d   💬 %d%s" % [int(p.get("likes", 0)), cm.size(), "   📷" if bool(p.get("photo", false)) else ""]
	stats.add_theme_color_override("font_color", COL_DIM)
	stats.add_theme_font_size_override("font_size", 12)
	row.add_child(stats)
	var waiting := 0
	if ak == "you":
		for c: Dictionary in cm:
			if str(c.get("tone", "")) == "nit" and str(c.get("replied", "")) == "" and not bool(c.get("ignored", false)):
				waiting += 1
	if waiting > 0:
		var w := Label.new()
		w.text = "⚠ nitpick waiting"
		w.add_theme_color_override("font_color", COL_NIT)
		w.add_theme_font_size_override("font_size", 12)
		row.add_child(w)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var pid := int(p.get("pid", 0))
	if ak != "you" and ak != "crowd":
		var lk := Button.new()
		lk.text = "♥ Liked" if bool(p.get("liked", false)) else "♡ Like"
		lk.pressed.connect(func(): _act(_sf.like(pid)))
		row.add_child(lk)
	var op := Button.new()
	op.text = "Open ▸"
	op.pressed.connect(func(): _open({"kind": "post", "id": pid}))
	row.add_child(op)
	return card


func _byline(p: Dictionary) -> String:
	var ak := str(p.get("author_kind", ""))
	var age: int = _today() - int(p.get("day", _today()))
	var when := "today" if age <= 0 else ("yesterday" if age == 1 else "%dd ago" % age)
	var badge := ""
	match ak:
		"brewery":
			badge = "🍺 " + str(SocialFeed.TYPE_LABEL.get(SocialFeed.btype(NpcBreweryCatalog.by_id(str(p.get("author_id", "")))), ""))
		"person":
			var pp: Dictionary = _sf.person(str(p.get("author_id", "")))
			badge = str(SocialFeed.KIND_LABEL.get(str(pp.get("kind", "")), ""))
			if bool(pp.get("regular", false)):
				badge += " ⭐ your regular"
		"crowd":
			badge = "🔒 private"
		"you":
			badge = "you"
	var handle := str(p.get("handle", ""))
	return "%s%s  ·  %s  ·  %s" % [str(p.get("name", "")), ("  " + handle) if handle != "" and ak != "you" else "", badge, when]


func _list_breweries() -> void:
	for b: Dictionary in NpcBreweryCatalog.all():
		if not NpcBreweryCatalog.is_open(b):
			continue
		var info: Dictionary = _sf.brewery_info(str(b.get("id", "")))
		var nb: Dictionary = info.get("next", {})
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.text = "%s   —   %s   ·   brewing next: %s" % [info["name"], info["type_label"], str(nb.get("style", "?"))]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(info["id"])
		btn.pressed.connect(func(): _open({"kind": "brewery", "id": id}))
		var fol := Button.new()
		fol.custom_minimum_size = Vector2(112, 0)
		fol.text = _follow_text(bool(info.get("followed", false)))
		# Changed in place, so the list doesn't jump while you go down it following everyone.
		fol.pressed.connect(func():
			fol.text = _follow_text(_sf.toggle_follow_brewery(id))
			_toast(_sf.follow_news(id))
			if str(_view.get("kind", "")) == "brewery":
				_rebuild_detail())
		var row := HBoxContainer.new()
		row.add_child(btn)
		row.add_child(fol)
		_list.add_child(row)


func _follow_text(on: bool) -> String:
	return "✓ Following" if on else "+ Follow"


func _list_people(messages_only: bool) -> void:
	var arr: Array = []
	for p: Dictionary in _sf.people:
		if messages_only and _sf.thread(str(p["id"])).is_empty() and not bool(p.get("regular", false)) \
				and not bool(p.get("followed", false)) and str(p.get("works_at", "")) == "" and str(p.get("kind", "")) != "seeker":
			continue
		arr.append(p)
	arr.sort_custom(func(a, b):
		var fa := (2 if bool(a.get("regular", false)) else 0) + (1 if bool(a.get("followed", false)) else 0)
		var fb := (2 if bool(b.get("regular", false)) else 0) + (1 if bool(b.get("followed", false)) else 0)
		if fa != fb:
			return fa > fb
		return float(a.get("warmth", 0)) > float(b.get("warmth", 0)))
	if messages_only:
		_list.add_child(_dim_label("Your conversations, regulars, people you follow, other breweries' workers and job seekers."))
	for p: Dictionary in arr:
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var tags := ""
		if bool(p.get("regular", false)): tags += "  ⭐ regular"
		if bool(p.get("followed", false)): tags += "  · following"
		if str(p.get("works_at", "")) != "":
			tags += "  · 💼 " + str(NpcBreweryCatalog.by_id(str(p["works_at"])).get("name", ""))
		var th: Array = _sf.thread(str(p["id"]))
		if not th.is_empty():
			tags += "  · ✉ %d" % th.size()
		btn.text = "%s  %s   —   %s  ·  warmth %d%s" % [p["name"], p["handle"], SocialFeed.KIND_LABEL.get(str(p["kind"]), ""),
			int(p.get("warmth", 0)), tags]
		var id := str(p["id"])
		btn.pressed.connect(func(): _open({"kind": "person", "id": id}))
		_list.add_child(btn)


# ── Detail ────────────────────────────────────────────────────────────────────

func _open(v: Dictionary) -> void:
	_view = v
	_rebuild_detail()
	call_deferred("_focus_detail")


func _focus_detail() -> void:
	for c in _all_buttons(_detail):
		if c.is_visible_in_tree() and not c.disabled:
			c.grab_focus()
			break


func _rebuild_detail() -> void:
	for c in _detail.get_children():
		c.hide()
		c.queue_free()
	if _sf == null:
		return
	match str(_view.get("kind", "")):
		"post": _detail_post(_sf.post_by_id(int(_view.get("id", 0))))
		"person": _detail_person(_sf.person(str(_view.get("id", ""))))
		"brewery": _detail_brewery(str(_view.get("id", "")))
		_:
			_detail.add_child(_head("Pick a post"))
			_detail.add_child(_dim_label("Open ▸ a post to see the comments, like it, comment, or answer a nitpicker. Breweries and People list everyone you can follow or message."))


func _detail_post(p: Dictionary) -> void:
	if p.is_empty():
		_detail.add_child(_dim_label("That post scrolled away."))
		return
	var ak := str(p.get("author_kind", ""))
	var pid := int(p.get("pid", 0))
	if ak == "crowd":
		_detail.add_child(_head(str(p.get("name", ""))))
		_detail.add_child(_dim_label("🔒 Private account — you can't see their page."))
	elif ak == "you":
		_detail.add_child(_head("Your post"))
	else:
		var ab := Button.new()
		ab.text = "👤  " + _byline(p)
		ab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		ab.clip_text = true
		ab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var aid := str(p.get("author_id", ""))
		var kind := "brewery" if ak == "brewery" else "person"
		ab.pressed.connect(func(): _open({"kind": kind, "id": aid}))
		_detail.add_child(ab)
	var ph: Dictionary = _sf.photo_for(p)
	if not ph.is_empty():
		var view := PostPhotoView.new()
		view.custom_minimum_size = Vector2(300, 300)
		view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		view.set_render_px(420)
		_detail.add_child(view)
		view.set_photo(ph)
	var body := Label.new()
	body.text = str(p.get("text", ""))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 16)
	_detail.add_child(body)
	var beer: Dictionary = p.get("beer", {})
	if str(beer.get("style", "")) != "":
		_detail.add_child(_dim_label(_beer_line(beer)))
	# Actions on other people's posts.
	if ak in ["brewery", "person"]:
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 6)
		row.add_theme_constant_override("v_separation", 6)
		_detail.add_child(row)
		var lk := Button.new()
		lk.text = "♥ Liked" if bool(p.get("liked", false)) else "♡ Like"
		lk.pressed.connect(func(): _act(_sf.like(pid)))
		row.add_child(lk)
		var fc := Button.new()
		fc.text = "💬 Nice comment (2 min)"
		fc.pressed.connect(func(): _act(_sf.comment(pid, "friendly")))
		row.add_child(fc)
		var cc := Button.new()
		var catty_n: int = int(_sf.catty_count) if _sf.get("catty_count") != null else 0
		var tier_nm := "mild shade"
		if _sf.has_method("cattiness_tier"):
			tier_nm = ["mild shade", "snarky", "spicy drama", "unhinged brewery beef"][clampi(int(_sf.cattiness_tier()), 0, 3)]
		cc.text = "😼 Catty comment (2 min) · %s (%d)" % [tier_nm, catty_n]
		cc.pressed.connect(func(): _act(_sf.comment(pid, "catty")))
		row.add_child(cc)
	_detail.add_child(HSeparator.new())
	var cm: Array = p.get("comments", [])
	_detail.add_child(_head("Comments (%d)" % cm.size()))
	if cm.is_empty():
		_detail.add_child(_dim_label("No comments yet."))
	# Nitpicks still waiting on YOUR post come first (that's what you're here to answer).
	var waiting: Array = []
	var rest: Array = []
	for c: Dictionary in cm:
		if ak == "you" and str(c.get("tone", "")) == "nit" and str(c.get("replied", "")) == "" and not bool(c.get("ignored", false)):
			waiting.append(c)
		else:
			rest.append(c)
	for c: Dictionary in waiting + rest:
		_detail.add_child(_comment_row(p, c))


func _comment_row(p: Dictionary, c: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var l := Label.new()
	var tone := str(c.get("tone", ""))
	l.text = "%s:  %s" % [str(c.get("name", "")), str(c.get("text", ""))]
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var col := LS.TEXT
	if tone.begins_with("you"):
		col = COL_YOU
	elif tone == "nit" or tone == "nit_follow":
		col = COL_NIT
	elif tone == "reply":
		col = COL_HEAD
	l.add_theme_color_override("font_color", col)
	v.add_child(l)
	if tone == "nit" and str(p.get("author_kind", "")) == "you":
		if str(c.get("replied", "")) != "":
			v.add_child(_dim_label("   ↳ you answered (%s)" % str(c["replied"])))
		elif bool(c.get("ignored", false)):
			v.add_child(_dim_label("   ↳ you let it sit"))
		else:
			var pid := int(p.get("pid", 0))
			var cid := int(c.get("cid", 0))
			for o: Dictionary in _sf.reply_options(p, c):
				var b := Button.new()
				var t := str(o["tone"])
				b.text = "%s %s:  \"%s\"" % [{"catty": "😼", "mid": "🤷", "polite": "🙂"}.get(t, ""), t.capitalize(), str(o["text"])]
				b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.pressed.connect(func(): _act(_sf.reply(pid, cid, t)))
				v.add_child(b)
			v.add_child(_dim_label("   (or leave it — if they were right, a little cred slips in a couple of days)"))
	return v


func _beer_line(beer: Dictionary) -> String:
	var s := "%s" % str(beer.get("style", ""))
	if float(beer.get("abv", 0)) > 0.0: s += "  ·  %.1f%% ABV" % float(beer.get("abv", 0))
	if int(beer.get("ibu", 0)) > 0: s += "  ·  %d IBU" % int(beer.get("ibu", 0))
	if float(beer.get("srm", 0)) > 0.0: s += "  ·  SRM %d" % int(float(beer.get("srm", 0)))
	var st = BeerStyleDatabase.get_style(str(beer.get("style", "")))
	if st != null:
		s += "\nStyle guide: %.1f–%.1f%% ABV · %d–%d IBU · SRM %d–%d" % [st.abv_min, st.abv_max, st.ibu_min, st.ibu_max, st.srm_min, st.srm_max]
	return s


func _detail_person(p: Dictionary) -> void:
	if p.is_empty():
		return
	var pid := str(p["id"])
	_detail.add_child(_head("%s   %s" % [p["name"], p["handle"]]))
	var kind := str(p.get("kind", ""))
	var lines := "%s  ·  from %s" % [SocialFeed.KIND_LABEL.get(kind, ""), _borough_name(str(p.get("borough", "")))]
	lines += "\n\"%s\"" % str(p.get("bio", ""))
	lines += "\nLoves: %s" % BreweryReputation.family_display(str(p.get("fav", "hoppy")))
	if str(p.get("works_at", "")) != "":
		lines += "\n💼 %s at %s" % [SocialFeed.ROLE_NAME.get(str(p.get("role", "")), "Works"),
			str(NpcBreweryCatalog.by_id(str(p["works_at"])).get("name", ""))]
	elif kind == "seeker" or bool(p.get("poached", false)):
		lines += "\n🔎 Looking for work: %s" % SocialFeed.ROLE_NAME.get(str(p.get("role", "")), "any")
	var info := Label.new()
	info.text = lines
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(info)
	var w := int(p.get("warmth", 0))
	var bar := ProgressBar.new()
	bar.max_value = 100
	bar.value = w
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	_detail.add_child(bar)
	var ws := "Warmth toward you: %d / 100" % w
	if kind == "troll":
		ws += "   (nitpickers don't visit — but a polite answer wins them over)"
	elif w < SocialFeed.VISIT_WARMTH:
		ws += "   — at %d they start visiting" % int(SocialFeed.VISIT_WARMTH)
	else:
		ws += "   — warm enough to visit"
	var st := ""
	if bool(p.get("follows_you", false)): st += "  ·  follows you"
	if bool(p.get("regular", false)): st += "  ·  ⭐ your regular"
	st += "  ·  visits: %d (%d good)" % [int(p.get("visits", 0)), int(p.get("good_visits", 0))]
	_detail.add_child(_dim_label(ws + st))
	var fb := Button.new()
	fb.text = "✓ Following" if bool(p.get("followed", false)) else "+ Follow"
	fb.pressed.connect(func():
		var on: bool = _sf.toggle_follow_person(pid)
		_act({"ok": true, "text": ("Following %s." % p["name"]) if on else "Unfollowed."}))
	_detail.add_child(fb)
	_detail.add_child(HSeparator.new())
	_detail.add_child(_head("✉ Messages"))
	var th: Array = _sf.thread(pid)
	if th.is_empty():
		_detail.add_child(_dim_label("No messages yet."))
	for m: Dictionary in th.slice(maxi(0, th.size() - 8)):
		var l := Label.new()
		var mine := str(m.get("from", "")) == "you"
		l.text = ("You:  " if mine else "%s:  " % str(p["name"]).split(" ")[0]) + str(m.get("text", ""))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_color_override("font_color", COL_YOU if mine else LS.TEXT)
		_detail.add_child(l)
	for o: Dictionary in _sf.dm_options(pid):
		var b := Button.new()
		b.text = "%s  (2 min)  —  %s" % [str(o["label"]), str(o["hint"])] if bool(o["ready"]) else "%s  — wait a few days" % str(o["label"])
		b.disabled = not bool(o["ready"])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var aid := str(o["id"])
		b.pressed.connect(func(): _act(_sf.message(pid, aid)))
		_detail.add_child(b)
	_detail.add_child(HSeparator.new())
	_recent_posts(_sf.posts_by("person", pid, 6))


func _detail_brewery(bid: String) -> void:
	var info: Dictionary = _sf.brewery_info(bid)
	_detail.add_child(_head(str(info.get("name", ""))))
	var br = get_node_or_null("/root/BrewerRelations")
	var rel := ""
	if br and br.has_method("get_tier"):
		rel = "  ·  you & %s: %s" % [info["brewer"], br.tier_label(int(br.get_tier(str(info["brewer"]))))]
	var l := Label.new()
	l.text = "%s  ·  %s  ·  brewer: %s%s\n%s\nPosts about %.0f× a week." % [info["type_label"], info["borough"], info["brewer"], rel,
		info["blurb"], float(info["per_week"])]
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(l)
	var fb := Button.new()
	fb.text = _follow_text(bool(info.get("followed", false)))
	fb.pressed.connect(func():
		_sf.toggle_follow_brewery(bid)
		_act({"ok": true, "text": _sf.follow_news(bid)}))
	_detail.add_child(fb)
	if _sf.left_out() == bid:
		var snub := _plain("You follow every brewery but this one. They know." if bool(info["snubbed"])
			else "You follow every brewery but this one. They're going to notice.")
		snub.add_theme_color_override("font_color", COL_BAD)
		_detail.add_child(snub)
	var nb: Dictionary = info.get("next", {})
	if not nb.is_empty():
		_detail.add_child(_head("🧪 Brewing next"))
		_detail.add_child(_plain("%s — %s   (ready in ~%d days)\n%s" % [nb.get("name", ""), nb.get("style", ""), int(info["next_days"]), _beer_line(nb)]))
	_detail.add_child(_head("🍺 On tap"))
	for t: Dictionary in info.get("taps", []):
		_detail.add_child(_plain("• %s — %s  ·  %.1f%%  ·  %d IBU" % [t.get("name", ""), t.get("style", ""), float(t.get("abv", 0)), int(t.get("ibu", 0))]))
	var ws: Array = info.get("workers", [])
	if not ws.is_empty():
		_detail.add_child(_head("👥 Their crew on the feed"))
		for p: Dictionary in ws:
			var b := Button.new()
			b.text = "%s  %s  —  %s  ·  warmth %d" % [p["name"], p["handle"], SocialFeed.ROLE_NAME.get(str(p.get("role", "")), ""), int(p.get("warmth", 0))]
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.clip_text = true
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			var id := str(p["id"])
			b.pressed.connect(func(): _open({"kind": "person", "id": id}))
			_detail.add_child(b)
	_detail.add_child(HSeparator.new())
	_recent_posts(_sf.posts_by("brewery", bid, 6))


func _recent_posts(ps: Array) -> void:
	_detail.add_child(_head("Recent posts"))
	if ps.is_empty():
		_detail.add_child(_dim_label("Nothing lately."))
	for p: Dictionary in ps:
		_detail.add_child(_post_card(p))


# ── Helpers ───────────────────────────────────────────────────────────────────

func _act(res: Dictionary) -> void:
	var focus_text := ""
	var f := get_viewport().gui_get_focus_owner()
	if f is Button:
		focus_text = (f as Button).text
	_toast(str(res.get("text", "")), bool(res.get("ok", true)))
	_rebuild_list()
	_rebuild_detail()
	call_deferred("_refocus", focus_text)


func _refocus(text: String) -> void:
	for b in _all_buttons(_detail) + _all_buttons(_list):
		if b.is_visible_in_tree() and not b.disabled and b.text == text:
			b.grab_focus()
			return
	_focus_detail()


func _all_buttons(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is Button:
			out.append(c)
		out.append_array(_all_buttons(c))
	return out


func _toast(msg: String, ok: bool = true) -> void:
	_toast_lbl.text = msg
	_toast_lbl.add_theme_color_override("font_color", COL_GOOD if ok else COL_BAD)


func _head(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 17)
	l.add_theme_color_override("font_color", COL_HEAD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _plain(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _dim_label(t: String) -> Label:
	var l := _plain(t)
	l.add_theme_color_override("font_color", COL_DIM)
	l.add_theme_font_size_override("font_size", 13)
	return l


func _borough_name(b: String) -> String:
	var sm = get_node_or_null("/root/SocialMediaState")
	return str(sm.borough_name(b)) if sm and sm.has_method("borough_name") else b


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0


func _on_close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	closed.emit()
	queue_free()
