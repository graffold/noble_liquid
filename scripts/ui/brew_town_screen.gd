# brew_town_screen.gd — code-built CanvasLayer. The Brew Town USA hub.
# Opened from the Brewer's Desk "Brew Town USA" tab (year-round scouting) and by
# the Winter competition event (the live summit).
#
#   OVERVIEW ──▶ SCOUT (read-only face-off)
#            └─▶ SUMMIT (vote / expose / finalize, in-season only)
extends CanvasLayer
class_name BrewTownScreen

signal closed

enum View { OVERVIEW, SCOUT, SUMMIT, RESULT }

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_BAD    := Color(0.90, 0.35, 0.35)
const COL_TEXT   := Color(0.90, 0.88, 0.82)

var _view: int = View.OVERVIEW
var _summit = null          # BrewTownSummit for the current slate
var _styles: Array = []
var _player_beers: Dictionary = {}
var _last_result: Dictionary = {}
var _body: VBoxContainer
var _header: Label

const SummitScript := preload("res://scripts/brewtown/brew_town_summit.gd")


func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	_build_chrome()
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_prepare()
	_refresh()


func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()


func _bt():
	return get_node_or_null("/root/BrewTownUSA")


## Open straight into the live summit (used by the Winter event popup).
func open_to_summit() -> void:
	_view = View.SUMMIT
	if is_inside_tree():
		_refresh()


func _prepare() -> void:
	var bt = _bt()
	if bt == null:
		return
	# The slate we're scouting: the announced one if it exists, else a preview.
	if not bt.pending.is_empty():
		_styles = (bt.pending.get("styles", []) as Array)
	else:
		_styles = (bt.preview_draw(bt.comp_number).get("styles", []) as Array)
	_summit = SummitScript.new()
	_player_beers = _summit.gather_player_beers_from_brewlog(_styles)
	_summit.setup(bt, bt.comp_number, _styles, _player_beers)


func _summit_open() -> bool:
	var bt = _bt()
	return bt != null and not bt.pending.is_empty()


# ── Chrome ───────────────────────────────────────────────────────────────────

func _build_chrome() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06, 0.95)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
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
	_header.text = "BREW TOWN USA"
	_header.add_theme_font_size_override("font_size", 22)
	_header.add_theme_color_override("font_color", COL_HEADER)
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_header)
	var close := Button.new()
	close.text = "X  Close"
	close.custom_minimum_size = Vector2(110, 34)
	close.pressed.connect(func(): closed.emit(); queue_free())
	top.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 5)
	scroll.add_child(_body)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _view == View.OVERVIEW:
			closed.emit(); queue_free()
		else:
			_view = View.OVERVIEW; _refresh()
		get_viewport().set_input_as_handled()


func _line(text: String, size: int = 13, color: Color = COL_DIM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(l)
	return l

func _btn(text: String, cb: Callable, w: int = 0, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	if w > 0: b.custom_minimum_size = Vector2(w, 34)
	b.pressed.connect(cb)
	_body.add_child(b)
	return b


func _refresh() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		c.queue_free()
	match _view:
		View.OVERVIEW: _build_overview()
		View.SCOUT:    _build_scout()
		View.SUMMIT:   _build_summit()
		View.RESULT:   _build_result()


# ── Overview ─────────────────────────────────────────────────────────────────

func _build_overview() -> void:
	_header.text = "BREW TOWN USA"
	var bt = _bt()
	if bt == null:
		_line("(Brew Town USA not loaded)")
		return
	var announced: bool = not bt.pending.is_empty()
	var phase: String = bt.campaign_phase(bt.comp_number)
	_line("Competition #%d — %s phase" % [bt.comp_number, phase], 15, COL_HEADER)
	_line("This year's slate %s:" % ("(announced)" if announced else "(projected)"), 12, COL_DIM)
	for st in _styles:
		var tier: String = _tier_of(bt, st)
		_line("   • %s%s" % [st, tier], 13, COL_TEXT)
	_line("")

	var q: Dictionary = bt.qualification_status()
	if bool(q.get("qualified", false)):
		_line("★ You hold a seat on the brewer council.", 12, COL_GOOD)
	else:
		_line("Not yet invited to the council. %s" % str(q.get("needed", "")), 12, COL_WARN)
	_line("")

	_btn("Scout the local field", func(): _view = View.SCOUT; _refresh(), 260)
	if not bool(q.get("qualified", false)):
		_line("Earn a council seat to compete in the summit.", 12, COL_DIM)
	elif _summit_open():
		_btn("Enter the Selection Summit", func(): _view = View.SUMMIT; _refresh(), 260)
	else:
		_line("The Selection Summit opens when the slate is announced (Summer).", 12, COL_WARN)
	_line("")

	# Past champions.
	if not bt.history.is_empty():
		_line("PAST CHAMPIONS", 14, COL_HEADER)
		var start: int = max(0, bt.history.size() - 6)
		for i in range(start, bt.history.size()):
			var r: Dictionary = bt.history[i]
			var tp := ""
			if str(r.get("player_town", "")) != "":
				tp = "   (you: %s, %d pts)" % [_ordinal(int(r.get("town_place", 0))), int(r.get("town_points", 0))]
			_line("   Yr %d: %s — %s%s" % [int(r.get("year", 0)), str(r.get("champion", "?")), str(r.get("champion_city", "")), tp], 12, COL_DIM)


func _tier_of(bt, style: String) -> String:
	if not bt.catalog.has(style):
		return ""
	var t := str(bt.catalog[style]["tier"])
	if t == "F": return "  (anchor)"
	return "  (tier %s)" % t


# ── Scout: read-only face-off ────────────────────────────────────────────────

func _build_scout() -> void:
	_header.text = "SCOUT — THE LOCAL FIELD"
	_btn("‹ Back", func(): _view = View.OVERVIEW; _refresh(), 120)
	_line("")
	_line("What you can read depends on how well you know each style — learn it, brew it, and taste your own results to sharpen your eye.", 12, COL_DIM)
	_line("")
	if _summit == null:
		_line("(No slate to scout)"); return
	for st in _styles:
		_line(st, 14, COL_HEADER)
		var fav: Dictionary = _summit.local_favorite(st)
		if fav.is_empty():
			_line("   Town's best: (no local brewer enters this)", 12, COL_DIM)
		else:
			var favq: float = float(fav.get("quality", 0.0))
			var fr: Dictionary = BrewTownPalate.read(st, favq, favq, [], str(fav.get("brewer", "")))
			_line("   Town's best: %s — to-style %s" % [str(fav.get("brewer", "?")), BrewTownPalate.to_style_text(fr)], 12, COL_TEXT)
		if _player_beers.has(st):
			var pb: Dictionary = _player_beers[st]
			var yr: Dictionary = BrewTownPalate.read(st, float(pb.get("to_style", 0.0)), float(pb.get("taste", 0.0)), pb.get("diagnostics", []), str(pb.get("name", "")))
			var win := false
			var verdict := "brew it to learn if it's to-style"
			if not bool(yr.get("known", false)):
				verdict = "you can't judge to-style yet"
			elif not fav.is_empty():
				var margin: float = float(yr.get("to_style_est", 0.0)) - float(fav.get("quality", 0.0))
				var band: float = float(yr.get("band", 0))
				if absf(margin) <= band:
					verdict = "too close to call"
				elif margin > 0.0:
					verdict = "you'd take this slot"; win = true
				else:
					verdict = "you'd fall short here"
			_line("   You: %s — taste %d, to-style %s   [%s]" % [str(pb.get("name", "your beer")), int(yr.get("taste", 0)), BrewTownPalate.to_style_text(yr), str(yr.get("tier", ""))], 12, COL_GOOD if win else COL_TEXT)
			_line("      %s · %s" % [verdict, str(yr.get("source", ""))], 11, COL_GOOD if win else COL_WARN)
			for d in (yr.get("diagnostics", []) as Array):
				_line("      • %s" % d, 11, COL_WARN)
		else:
			_line("   You have no beer for this category.", 12, COL_BAD)
		_line("")


# ── Summit: the live selection ───────────────────────────────────────────────

func _build_summit() -> void:
	_header.text = "SELECTION SUMMIT"
	_btn("‹ Back", func(): _view = View.OVERVIEW; _refresh(), 120)
	_line("Pick the town's entry for each style. Vote, or expose a rival's flaw.", 12, COL_DIM)
	_line("")
	if _summit == null:
		_line("(Summit not ready)"); return
	if _summit.brad_motivated:
		_line("Brad's styles are on the docket — he's flipped from flaky to working the room hard for his beers this year.", 12, COL_WARN)
		_line("")
	for slot in _summit.slots:
		_summit_slot_panel(slot)
	_line("")
	_btn("Finalize the town slate  ▶", func(): _finalize(), 300)


func _summit_slot_panel(slot: Dictionary) -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.11, 0.13, 0.96)
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	_body.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	panel.add_child(col)

	var style_name: String = str(slot["style"])
	var head := Label.new()
	head.text = "%s      (your read: %s)" % [style_name, BrewTownPalate.tier_label(BrewTownPalate.confidence(style_name))]
	head.add_theme_font_size_override("font_size", 14)
	head.add_theme_color_override("font_color", COL_HEADER)
	col.add_child(head)

	var voted: String = str(slot.get("player_vote", ""))
	var cands: Array = (slot["candidates"] as Array).duplicate()
	cands.sort_custom(func(a, b): return a["quality"] > b["quality"])
	for c in cands:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		col.add_child(row)
		var is_voted: bool = voted == str(c["id"])
		# Gate the rival's quality read + which flaws you can even perceive.
		var gq: Dictionary = BrewTownPalate.read(style_name, float(c["quality"]), float(c["quality"]), c["diagnostics"], str(c.get("id", "")))
		var perceived: Array = gq.get("diagnostics", [])
		var can_call: bool = not bool(c["exposed"]) and not c["is_player"]
		var name := Label.new()
		var mark := "◆ " if is_voted else ""
		var youtag := "  (YOU)" if c["is_player"] else ""
		var lobbytag: String = "  ↗ lobbying" if (str(c["brewer"]) == "Brad" and _summit.brad_motivated) else ""
		name.text = "%s%s%s%s — to-style %s%s" % [mark, str(c["brewer"]), youtag, lobbytag, BrewTownPalate.to_style_text(gq), "  ⚠ exposed" if bool(c["exposed"]) else ""]
		name.add_theme_font_size_override("font_size", 12)
		name.add_theme_color_override("font_color", COL_GOOD if is_voted else (COL_BAD if bool(c["exposed"]) else COL_TEXT))
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name)
		var cid: String = str(c["id"])
		var vote := Button.new()
		vote.text = "Vote"
		vote.disabled = is_voted
		vote.add_theme_font_size_override("font_size", 11)
		vote.pressed.connect(func(): _summit.player_vote(style_name, cid); _refresh())
		row.add_child(vote)
		if can_call:
			var cb := Button.new()
			cb.text = "Expose flaw" if not perceived.is_empty() else "Cast doubt"
			cb.add_theme_font_size_override("font_size", 11)
			cb.tooltip_text = ("Call out: %s" % ", ".join(perceived)) if not perceived.is_empty() else "Bluff a flaw — risky if a real expert is in the room"
			cb.pressed.connect(func():
				var r: Dictionary = _summit.call_out(style_name, cid)
				_toast(_callout_msg(r))
				_refresh())
			row.add_child(cb)
		# A rival's public accusation against this beer — can you tell if it's real?
		if c.has("accusation"):
			var acc: Dictionary = c["accusation"]
			var can_judge: bool = BrewTownPalate.confidence(style_name) >= 0.60
			var al := Label.new()
			al.add_theme_font_size_override("font_size", 11)
			if can_judge:
				al.text = "     %s claims it's off-style — %s." % [str(acc["by"]), "and they're right" if bool(acc["true"]) else "but it's a smear"]
				al.add_theme_color_override("font_color", COL_BAD if bool(acc["true"]) else COL_GOOD)
			else:
				al.text = "     %s claims this beer is off-style — you can't tell if it's true." % str(acc["by"])
				al.add_theme_color_override("font_color", COL_WARN)
			col.add_child(al)

	# Deals — rally a council brewer to back YOUR entry in this slot.
	var has_you := false
	for c2 in cands:
		if c2["is_player"]:
			has_you = true
	if has_you:
		var deals: Dictionary = slot.get("deals", {})
		if not deals.is_empty():
			var dnames: Array = []
			for brewer in deals:
				dnames.append(str(brewer))
			var dl := Label.new()
			dl.text = "   deals: %s backing you" % ", ".join(dnames)
			dl.add_theme_font_size_override("font_size", 11)
			dl.add_theme_color_override("font_color", COL_GOOD)
			col.add_child(dl)
		var db := Button.new()
		db.text = "Rally support…"
		db.add_theme_font_size_override("font_size", 11)
		db.pressed.connect(func(): _open_deal_picker(style_name))
		col.add_child(db)


func _finalize() -> void:
	var bt = _bt()
	if bt == null or _summit == null:
		return
	var res: Dictionary = _summit.resolve()
	_summit.apply_standing()
	var te: Dictionary = bt.town_entries_from_winners(res.get("winners", {}))
	if _summit_open():
		_last_result = bt.resolve_pending(te)
	else:
		_last_result = bt.resolve_year(bt.comp_number, _styles, te)
	_last_result["slate_strength"] = res.get("slate_strength", 0.0)
	_last_result["deals_honored"] = res.get("deals_honored", [])
	_last_result["deals_reneged"] = res.get("deals_reneged", [])
	_view = View.RESULT
	_refresh()


# ── Deals ────────────────────────────────────────────────────────────────────

func _slot_of(style_name: String) -> Dictionary:
	for s in _summit.slots:
		if str(s["style"]) == style_name:
			return s
	return {}

## Ask a council brewer to vote for YOUR entry. Willingness reads your TRUE
## standing (so a sneaky "Friend" like Leslie only offers a traded favor, not a
## free backing) — the relationship tell bites here too.
func _open_deal_picker(style_name: String) -> void:
	var rel = get_node_or_null("/root/BrewerRelations")
	var slot := _slot_of(style_name)
	var deals: Dictionary = slot.get("deals", {}) if not slot.is_empty() else {}
	var dlg := AcceptDialog.new()
	dlg.title = "Rally support — %s" % style_name
	var v := VBoxContainer.new()
	var intro := Label.new()
	intro.text = "Ask a council brewer to back your beer in this slot:"
	v.add_child(intro)
	var reneger: bool = rel != null and rel.reliability < 0
	for brewer in _summit.council:
		if deals.has(brewer):
			continue
		var friend: bool = rel != null and rel.is_friend(brewer)
		var willing: bool = rel.will_deal(brewer) if rel != null else true
		var b := Button.new()
		if not willing:
			b.text = "%s — won't deal with you%s" % [brewer, " (you've reneged before)" if reneger else ""]
		elif friend:
			b.text = "%s — glad to back you (friend)" % brewer
		else:
			b.text = "%s — will trade votes with you" % brewer
		b.disabled = not willing
		var bn: String = brewer
		var is_friend_deal: bool = friend
		b.pressed.connect(func():
			var r: Dictionary = _summit.make_deal(bn, style_name, "You")
			if rel != null and not is_friend_deal and rel.has_method("adjust_standing"):
				rel.adjust_standing(bn, -3.0)   # calling in a favor with a non-friend costs a little
			_toast(_deal_msg(r))
			dlg.queue_free()
			_refresh())
		v.add_child(b)
	dlg.add_child(v)
	add_child(dlg)
	dlg.popup_centered(Vector2i(480, 360))


# ── Result ───────────────────────────────────────────────────────────────────

func _build_result() -> void:
	_header.text = "NATIONAL RESULTS"
	if _last_result.is_empty():
		_line("(No result)")
		_btn("‹ Back", func(): _view = View.OVERVIEW; _refresh(), 120)
		return
	_line("Champion: %s (%s)" % [str(_last_result.get("champion", "?")), str(_last_result.get("champion_city", ""))], 15, COL_HEADER)
	var bis: Dictionary = _last_result.get("best_in_show", {})
	_line("Best in Show: %s — %s" % [str(bis.get("city", "?")), str(bis.get("style", ""))], 12, COL_DIM)
	_line("Your town slate strength: %.0f" % float(_last_result.get("slate_strength", 0.0)), 12, COL_DIM)
	var honored: Array = _last_result.get("deals_honored", [])
	var reneged_list: Array = _last_result.get("deals_reneged", [])
	if not honored.is_empty():
		_line("Kept your word with: %s" % ", ".join(honored), 12, COL_GOOD)
	if not reneged_list.is_empty():
		_line("You RENEGED on: %s — word will spread." % ", ".join(reneged_list), 12, COL_BAD)
	_line("")
	_line("STANDINGS", 14, COL_HEADER)
	for i in (_last_result.get("board", []) as Array).size():
		var b: Dictionary = _last_result["board"][i]
		var mine: bool = str(b.get("region", "")) == str(_last_result.get("player_town", ""))
		_line("   %2d. %-16s %2d pts" % [i + 1, str(b.get("region", "?")), int(b.get("points", 0))], 13, COL_GOOD if mine else COL_TEXT)
	_line("")
	_btn("Done", func(): closed.emit(); queue_free(), 160)


func _ordinal(n: int) -> String:
	match n:
		1: return "1st"
		2: return "2nd"
		3: return "3rd"
	return "%dth" % n


func _deal_msg(r: Dictionary) -> String:
	if not bool(r.get("ok", false)):
		return ""
	var b: String = str(r.get("brewer", ""))
	var p: String = str(r.get("promise_style", ""))
	if p != "":
		return "%s backs you — in return you've promised to vote for their %s. Break it and you renege." % [b, p]
	return "%s backs you — a pure favor you'll owe later." % b


func _callout_msg(r: Dictionary) -> String:
	match str(r.get("outcome", "")):
		"exposed": return "You called out %s's real flaw — it sticks." % str(r.get("brewer", ""))
		"bluff_stuck": return "Nobody caught it — %s's beer takes the hit." % str(r.get("brewer", ""))
		"debunked": return "%s's beer was clean — %s called your bluff. Your word carries less now." % [str(r.get("brewer", "")), str(r.get("by", ""))]
	return ""


func _toast(msg: String) -> void:
	if msg == "": return
	var dlg := AcceptDialog.new()
	dlg.dialog_text = msg
	add_child(dlg)
	dlg.popup_centered()
