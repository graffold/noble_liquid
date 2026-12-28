# brewers_screen.gd — root of scenes/brewers_screen.tscn (a CanvasLayer).
# The valley's brewers: your standing with each, the favours they need, and the
# collaborations you can propose. Opened from the Brewer's Desk Brewers tab.
#
# LIST → PARTNER → (collab flow)
extends CanvasLayer
class_name BrewersScreen

signal closed

enum View { LIST, PARTNER, COLLAB, BREWERY }

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_BAD    := Color(0.90, 0.35, 0.35)

var _view: int = View.LIST
var _npc: String = ""
## BREWERY view: which catalog brewery (any of the 19). If opened straight
## from an NPC brewery's bar, Cancel closes instead of going to the list.
var _brewery: String = ""
var _brewery_only := false
## Opened straight on one brewer's page (fest day → Propose a collab): Cancel closes.
var _partner_only := false
var _collab_mode: int = 0
var _collab_family: String = ""
var _collab_style: String = ""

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


func _rel():  return get_node_or_null("/root/BrewerRelations")
func _collab(): return get_node_or_null("/root/CollaborationState")

func _palate() -> float:
	var ls = get_node_or_null("/root/LearningSystem")
	return float(ls.skill("palate")) if ls and ls.has_method("skill") else 0.0

## An expert palate reads through a rosy public front (Leslie's tell).
func _see_through() -> bool:
	return _palate() >= 70.0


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
	_header.text = "BREWERS"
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
		if _view == View.LIST or (_view == View.BREWERY and _brewery_only) or (_view == View.PARTNER and _partner_only):
			closed.emit(); queue_free()
		else:
			_view = View.LIST; _refresh()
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
	if w > 0: b.custom_minimum_size = Vector2(w, 32)
	b.pressed.connect(cb)
	_body.add_child(b)
	return b


func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	match _view:
		View.LIST:    _build_list()
		View.PARTNER: _build_partner()
		View.COLLAB:  _build_collab()
		View.BREWERY: _build_brewery()


# ─── List ────────────────────────────────────────────────────────────────────

func _build_list() -> void:
	_header.text = "BREWERS"
	var rel = _rel()
	if rel == null:
		_line("(Brewer relations not loaded)")
		return

	# Open favours first — they're time-sensitive.
	var favors: Array = rel.all_favors()
	if not favors.is_empty():
		_line("SOMEONE NEEDS A HAND", 14, COL_WARN)
		for f in favors:
			_favor_row(f)
		_line("")

	_build_fest_race()

	_line("THE VALLEY", 14, COL_HEADER)
	for npc in NpcDirectory.all_npcs():
		var spec := NpcSpecialty.for_npc(npc.npc_name)
		if spec.families.is_empty():
			continue   # trades NPCs aren't beer-collab partners
		var tier: int = rel.display_tier(npc.npc_name, _see_through())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_body.add_child(row)
		var b := Button.new()
		b.text = "%s — %s" % [npc.npc_name, BrewerRelations.tier_label(tier)]
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(260, 26)
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_color_override("font_color",
			COL_GOOD if tier >= BrewerRelations.Tier.FRIEND else COL_DIM)
		var name: String = npc.npc_name
		b.pressed.connect(func(): _npc = name; _view = View.PARTNER; _refresh())
		row.add_child(b)
		var fams := []
		for fam in spec.families:
			fams.append(NpcSpecialty.family_display(fam))
		var l := Label.new()
		l.text = " · ".join(fams)
		l.add_theme_font_size_override("font_size", 11)
		l.add_theme_color_override("font_color", COL_DIM)
		row.add_child(l)

	# The other breweries — not on the council (they open one by one, see
	# BreweryOpenings), but they enter every fest
	# and buy your malt & hops all the same.
	_line("")
	_line("OTHER BREWERIES", 14, COL_HEADER)
	for e in NpcBreweryCatalog.open_breweries():
		if bool(e.get("council", false)):
			continue
		var bn: String = str(e["name"])
		var ob := Button.new()
		ob.text = "%s — %s (%s)" % [bn, str(e["brewer"]), str(e.get("borough", ""))]
		ob.flat = true
		ob.alignment = HORIZONTAL_ALIGNMENT_LEFT
		ob.custom_minimum_size = Vector2(260, 26)
		ob.add_theme_font_size_override("font_size", 13)
		ob.add_theme_color_override("font_color", COL_DIM)
		ob.pressed.connect(func(): open_brewery(bn, false))
		_body.add_child(ob)
	var bo = get_node_or_null("/root/BreweryOpenings")
	if bo and bo.has_method("coming_soon"):
		var soon: String = bo.coming_soon()
		if soon != "":
			_line(soon, 12, COL_DIM)


func _favor_row(f: Dictionary) -> void:
	var rel = _rel()
	var npc: String = f["npc_name"]
	var item: Dictionary = f["item"]
	var qty: float = float(f["qty"])
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.13, 0.10, 0.96)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	_body.add_child(panel)
	var col := VBoxContainer.new()
	panel.add_child(col)
	var head := Label.new()
	head.text = "%s is %s." % [npc, str(f.get("reason", "in a jam"))]
	head.add_theme_font_size_override("font_size", 13)
	head.add_theme_color_override("font_color", COL_WARN)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(head)
	var ask := Label.new()
	ask.text = "Needs %d %s %s.  They'll pay $%d for it." % [
		int(qty), str(item["display"]), str(item["unit"]), int(f["sell_price"])]
	ask.add_theme_font_size_override("font_size", 12)
	ask.add_theme_color_override("font_color", COL_DIM)
	col.add_child(ask)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	col.add_child(btns)
	for how in [["give", "Give it (+goodwill)"], ["trade", "Trade"], ["sell", "Sell ($%d)" % int(f["sell_price"])], ["decline", "Not today"]]:
		var b := Button.new()
		b.text = str(how[1])
		b.add_theme_font_size_override("font_size", 11)
		var h: String = str(how[0])
		var n: String = npc
		b.pressed.connect(func():
			var res: Dictionary = rel.resolve_favor(n, h)
			if not bool(res.get("ok", false)):
				_toast(str(res.get("reason", "")))
			elif res.has("trade_return"):
				_toast("They gave you %s." % str((res["trade_return"] as Dictionary).get("display", "something")))
			_refresh()
		)
		btns.add_child(b)


# ─── Partner ─────────────────────────────────────────────────────────────────

func _build_partner() -> void:
	var rel = _rel()
	var npc = NpcDirectory.get_by_name(_npc)
	if npc == null:
		_view = View.LIST; _refresh(); return
	var spec := NpcSpecialty.for_npc(_npc)
	_header.text = _npc.to_upper()
	_btn("‹ Back", func(): _view = View.LIST; _refresh(), 120)
	_line("")

	# First-meeting fork (Thuban) — a sticky first impression you have to live with.
	if _npc == "Hipster Thuban" and not rel.has_met(_npc):
		_line("Thuban corners you with a pitch — flashy collab, all hype and shortcuts.", 13, COL_WARN)
		_line("\"Trust me — cool label, skip the boring steps, people eat it up.\"", 12, COL_DIM)
		_line("")
		_btn("Vibe with the hustle", func(): rel.thuban_first_impression(true); _refresh(), 260)
		_btn("Call out the shortcuts", func(): rel.thuban_first_impression(false); _refresh(), 260)
		return

	var see: bool = _see_through()
	var tier: int = rel.display_tier(_npc, see)
	_line("%s — %s (%.0f)" % [npc.role, BrewerRelations.tier_label(tier), rel.display_standing(_npc, see)],
		14, COL_GOOD if tier >= BrewerRelations.Tier.FRIEND else COL_DIM)
	if rel.has_tell(_npc):
		if see:
			_line("Your palate reads the truth: %s (%.0f) — not the %s she plays in public." % [
				BrewerRelations.tier_label(rel.get_tier(_npc)), rel.get_standing(_npc),
				BrewerRelations.tier_label(rel.display_tier(_npc, false))], 11, COL_WARN)
		else:
			_line("Everyone loves her — though her warmth feels a touch practiced.", 11, COL_DIM)
	if npc.bio != "":
		_line(npc.bio, 12)
	var fams := []
	for fam in spec.families:
		fams.append("%s (to %d)" % [NpcSpecialty.family_display(fam), int(spec.ceiling_for(fam))])
	_line("Known for: %s" % " · ".join(fams), 12, COL_DIM)
	_line("")

	# An open favour with THIS brewer.
	var favor: Dictionary = rel.active_favor(_npc)
	if not favor.is_empty():
		_favor_row(favor)
		_line("")

	_build_salt_talk(NpcBreweryCatalog.by_name(npc.brewery))
	_build_partner_fests(npc.brewery)
	_build_sell_section(npc.brewery)

	# Rapport-building actions.
	_line("BUILD THE RELATIONSHIP", 13, COL_HEADER)
	_btn("Buy a round at their place ($24)", func():
		var r: Dictionary = rel.buy_beer(_npc)
		_toast(str(r.get("reason", "")) if not r.get("ok", false) else "")
		_refresh()
	, 300)
	_btn("Shout them out on social", func():
		rel.social_boost(_npc); _refresh()
	, 300)
	_btn("Gift them a beer…", func(): _open_gift_picker(), 300)
	_line("")

	# Collaborate.
	_line("COLLABORATE", 13, COL_HEADER)
	if not rel.is_friend(_npc):
		_line("Get to Friend before %s will brew with you." % _npc, 12, COL_WARN)
	else:
		_btn("Propose a collab", func():
			_collab_family = spec.families[0]
			_collab_style = ""
			_collab_mode = CollaborationState.Mode.THEY_COME
			_view = View.COLLAB
			_refresh()
		, 300)


func _open_gift_picker() -> void:
	var pbi = get_node_or_null("/root/PackagedBeerInventory")
	var rel = _rel()
	var dlg := AcceptDialog.new()
	dlg.title = "Gift a beer to %s" % _npc
	var v := VBoxContainer.new()
	var lines: Array = pbi.as_lines() if pbi and pbi.has_method("as_lines") else []
	if lines.is_empty():
		var l := Label.new(); l.text = "You've got nothing packaged to give."; v.add_child(l)
	for ln in lines:
		var line: Dictionary = ln
		var b := Button.new()
		b.text = "%s (%s) ×%d" % [str(line.get("recipe", "?")), str(line.get("container", "?")), int(line.get("count", 0))]
		var recipe: String = str(line.get("recipe", ""))
		var container: String = str(line.get("container", ""))
		b.pressed.connect(func():
			var ft = get_node_or_null("/root/FlagshipTracker")
			var fam: String = ft.family_of_style(recipe) if ft and ft.has_method("family_of_style") else ""
			var r: Dictionary = rel.gift_beer(_npc, recipe, container, fam)
			_toast(str(r.get("reason", "")) if not r.get("ok", false) else "They appreciated it.")
			dlg.queue_free(); _refresh()
		)
		v.add_child(b)
	dlg.add_child(v)
	add_child(dlg)
	dlg.popup_centered(Vector2i(420, 300))


# ─── Collab flow ─────────────────────────────────────────────────────────────

func _build_collab() -> void:
	var collab = _collab()
	_header.text = "COLLAB — %s" % _npc
	_btn("‹ Back", func(): _view = View.PARTNER; _refresh(), 120)
	_line("")

	# Mode.
	_line("HOW", 13, COL_HEADER)
	for mode in [CollaborationState.Mode.THEY_COME, CollaborationState.Mode.YOU_GO]:
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = _collab_mode == mode
		b.text = ("● " if _collab_mode == mode else "○ ") + collab.mode_label(mode)
		var m: int = mode
		b.pressed.connect(func(): _collab_mode = m; _refresh())
		_body.add_child(b)
	if _collab_mode == CollaborationState.Mode.YOU_GO:
		var covered: bool = collab.has_taproom_cover()
		_line("  You'll be gone all day. Taproom cover: %s" %
			("a bartender's got it" if covered else "⚠ nobody to run the taproom"),
			12, COL_GOOD if covered else COL_WARN)
	else:
		_line("  They bring themselves; you cover the $%d ingredient bill." % int(CollaborationState.SUPPLY_COST), 12, COL_DIM)
	_line("")

	# Family (only what they're known for).
	_line("WHAT (they only brew what they're known for)", 13, COL_HEADER)
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 6)
	_body.add_child(frow)
	for fam in collab.families_with(_npc):
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = _collab_family == fam
		b.text = NpcSpecialty.family_display(fam)
		var f: String = fam
		b.pressed.connect(func(): _collab_family = f; _collab_style = ""; _refresh())
		frow.add_child(b)

	# Style within the family.
	if _collab_family != "":
		_line("Style:", 12, COL_DIM)
		var styles: Array = collab.styles_in_family(_collab_family)
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 6)
		_body.add_child(srow)
		for st in styles.slice(0, 8):
			var b := Button.new()
			b.toggle_mode = true
			b.button_pressed = _collab_style == st
			b.text = st
			b.add_theme_font_size_override("font_size", 11)
			var s: String = st
			b.pressed.connect(func(): _collab_style = s; _refresh())
			srow.add_child(b)

	# Preview + commit.
	if _collab_family != "" and _collab_style != "":
		var pv: Dictionary = collab.preview(_npc, _collab_mode, _collab_family, _collab_style)
		if bool(pv.get("ok", false)):
			_line("")
			_line("YOU'LL LEARN", 13, COL_HEADER)
			for ln in pv["learn"]:
				var lm: Dictionary = ln
				var txt := "  %s — up to %d%s" % [str(lm["display"]), int(lm["ceiling"]),
					"  ★ unlocks the technique" if bool(lm["unlocks"]) else ""]
				_line(txt, 12, COL_GOOD if bool(lm["unlocks"]) else COL_DIM)
			_line("  + you'll learn to brew %s, and get a co-branded beer." % _collab_style, 12, COL_DIM)
			_line("")
			_btn("Brew it together", func():
				var res: Dictionary = collab.run_collab(_npc, _collab_mode, _collab_family, _collab_style)
				if not bool(res.get("ok", false)):
					_toast(str(res.get("reason", "")))
				else:
					var unlocked: Array = res.get("unlocked", [])
					_toast("Collab done! %s" % ("Unlocked: " + ", ".join(unlocked) if not unlocked.is_empty() else "Knowledge banked."))
					_view = View.PARTNER
				_refresh()
			, 260)


# ─── Fests: who hosts, who's favoured, and your malt & hops ─────────────────

func _fh(): return get_node_or_null("/root/FestHosts")

func _days_text(n: int) -> String:
	return "TODAY" if n == 0 else ("tomorrow" if n == 1 else "in %d days" % n)

## List view: the next fest, where it's held, and the field's form.
func _build_fest_race() -> void:
	var fh = _fh()
	var tm = get_node_or_null("/root/TimeManager")
	if fh == null or tm == null:
		return
	var nxt: Dictionary = fh.next_fest(int(tm.month), int(tm.day))
	if nxt.is_empty():
		return
	var fest: String = str(nxt["name"])
	_line("FEST RACE — %s %s, at %s" % [fest, _days_text(int(nxt["days_until"])), fh.host_label(fest)], 14, COL_HEADER)
	_line(fh.last_winner_line(fest), 11, COL_DIM)
	var rows: Array = fh.forecast(fest)
	var i := 0
	var hidden := 0
	for r in rows:
		var boost := float(r["boost"])
		# Top 5, plus anyone your stock is moving; the rest are summed up.
		if i >= 5 and absf(boost) < 0.05:
			hidden += 1
			i += 1
			continue
		var tag := "Favourite" if i == 0 else ("Contender" if i < 3 else "#%d" % (i + 1))
		var boost_txt := ""
		if absf(boost) >= 0.05:
			boost_txt = "  (your stock %+.1f)" % boost
		var w := float(r.get("water_adj", 0.0))
		var water_txt := "  💧+" if w > 0.0 else ("  💧−" if w < 0.0 else "")
		_line("  %s — %s ~%.0f%s%s%s" % [tag, str(r["brewery"]), float(r["est"]),
			"  ★host" if bool(r["host"]) else "", water_txt, boost_txt], 12,
			COL_GOOD if boost >= 0.05 else (COL_BAD if boost <= -0.05 else COL_DIM))
		i += 1
	if hidden > 0:
		_line("  …and %d more breweries. All %d enter — you make %d." % [hidden, rows.size(), rows.size() + 1], 11, COL_DIM)
	_line("  💧 = their water suits (+) or fights (−) the style. Yours you can switch; most of theirs can't.", 11, COL_DIM)
	_line("  Sell your malt & hops to a brewery to swing the race — open a brewer below.", 11, COL_DIM)
	_line("")

## Partner view: fests this brewery hosts / enters next.
func _build_partner_fests(brewery: String) -> void:
	var fh = _fh()
	if fh == null or brewery == "":
		return
	_line("FESTS — %s" % brewery, 13, COL_HEADER)
	var hosts: Array = fh.hosted_by(brewery)
	_line("Hosting this year: %s" % (", ".join(hosts) if not hosts.is_empty() else "none"), 12,
		COL_GOOD if not hosts.is_empty() else COL_DIM)
	var nf: Dictionary = fh.next_fest_for(brewery)
	if not nf.is_empty():
		var fest: String = str(nf["name"])
		var rows: Array = fh.forecast(fest)
		var place := 0
		for k in rows.size():
			if str(rows[k]["brewery"]) == brewery:
				place = k + 1
		_line("Next up: %s %s (at %s) — ranked #%d of %d going in." % [
			fest, _days_text(int(nf["days_until"])), fh.host_label(fest), place, rows.size()], 12, COL_DIM)
		var b: float = fh.boost_for(brewery, fest)
		if absf(b) >= 0.05:
			_line("Your stock in their kettle: %+.1f to that beer." % b, 12, COL_GOOD if b > 0.0 else COL_BAD)
	_line("")

## Ask what they put in their water: a button per beer they're known for. The better they like
## you, the more exact the answer (SaltTalk).
func _build_salt_talk(e: Dictionary) -> void:
	if e.is_empty():
		return
	_line("ASK ABOUT SALTS AND SOURNESS", 13, COL_HEADER)
	var styles: Array = SaltTalk.styles_for(e)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	_body.add_child(row)
	var answer := _line("", 12, COL_GOOD)
	for s in (styles if not styles.is_empty() else [""]):
		var b := Button.new()
		b.text = str(s) if s != "" else "Do you use salts?"
		b.pressed.connect(func(): answer.text = SaltTalk.ask(e, str(s)))
		row.add_child(b)
	_line("")

## Partner view: sell them your own malt (by star band) and home-grown hops.
func _build_sell_section(brewery: String) -> void:
	var fh = _fh()
	var inv = get_node_or_null("/root/IngredientInventory")
	if fh == null or inv == null or brewery == "":
		return
	_line("SELL THEM MALT & HOPS", 13, COL_HEADER)
	var h: Dictionary = fh.holding(brewery)
	if float(h["malt_lbs"]) > 0.0 or float(h["hop_oz"]) > 0.0:
		_line("Holding from you: %.0f lb malt (%s) · %.0f oz hops (%s) — goes into their next fest beer." % [
			float(h["malt_lbs"]), MaltQuality.stars(float(h["malt_q"])) if float(h["malt_lbs"]) > 0.0 else "—",
			float(h["hop_oz"]), MaltQuality.stars(float(h["hop_q"])) if float(h["hop_oz"]) > 0.0 else "—"], 12)
	_line("Good stock (4-5★) lifts their fest beer and warms them up. 1-2★ drags it down — and they notice.", 11, COL_DIM)

	var any := false
	# Farm malt, one row per star band.
	var malt_room: float = fh.malt_room(brewery)
	for mvar in inv.farm_malt_bands:
		var bands: Dictionary = inv.farm_malt_bands[mvar]
		for sk in bands:
			var lbs := float(bands[sk])
			if lbs < 1.0:
				continue
			any = true
			var star := int(sk)
			var price: float = fh.malt_price_per_lb(star)
			var label := "%s %s — %.0f lb ($%.2f/lb)" % [MaltQuality.stars(MaltQuality.quality_for_star(star)), _malt_name(str(mvar)), lbs, price]
			var mv: String = str(mvar)
			_sell_row(label, [
				["50 lb", func(): _do_sell(fh.sell_malt(brewery, mv, star, 50.0))],
				["All they'll take", func(): _do_sell(fh.sell_malt(brewery, mv, star, lbs))],
			], malt_room <= 0.0)
	# Home-grown hops, one row per form + star.
	var hop_room: float = fh.hop_room(brewery)
	for hvar in inv.home_hops:
		var grades: Dictionary = inv.home_hops[hvar]
		for gk in grades:
			var oz := float(grades[gk])
			if oz < 1.0:
				continue
			any = true
			var parts: PackedStringArray = str(gk).split("|")
			var form: String = parts[0]
			var star: int = int(parts[1]) if parts.size() > 1 else 3
			var hv: String = str(hvar)
			var price: float = fh.hop_price_per_oz(hv, star)
			var label := "%s %s %s — %.0f oz ($%.2f/oz)" % [MaltQuality.stars(MaltQuality.quality_for_star(star)), _hop_name(hv), form, oz, price]
			_sell_row(label, [
				["1 lb", func(): _do_sell(fh.sell_hops(brewery, hv, form, star, 16.0))],
				["All they'll take", func(): _do_sell(fh.sell_hops(brewery, hv, form, star, oz))],
			], hop_room <= 0.0)
	if not any:
		_line("Nothing to sell — malt your own grain or pick and dry your own hops first.", 12, COL_WARN)
	elif malt_room <= 0.0 or hop_room <= 0.0:
		_line("They're full up on %s from you until their next fest batch." % ("malt" if malt_room <= 0.0 else "hops"), 11, COL_WARN)
	_line("")

func _sell_row(label: String, buttons: Array, disabled: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(320, 0)
	l.add_theme_font_size_override("font_size", 12)
	row.add_child(l)
	for bd in buttons:
		var b := Button.new()
		b.text = str(bd[0])
		b.disabled = disabled
		b.pressed.connect(bd[1])
		row.add_child(b)

func _do_sell(r: Dictionary) -> void:
	if bool(r.get("ok", false)):
		_toast("Sold %.0f for $%.0f." % [float(r.get("sold", 0.0)), float(r.get("paid", 0.0))])
	else:
		_toast(str(r.get("reason", "Couldn't sell.")))
	_refresh()

func _malt_name(mvar: String) -> String:
	for g in GrainDatabase.all_grains():
		if g.inventory_var == mvar:
			return g.display_name
	return mvar.replace("_lbs", "").replace("_", " ").capitalize()

func _hop_name(hvar: String) -> String:
	var hss = get_node_or_null("/root/HopSupplyState")
	return str(hss.hop_display(hvar)) if hss else hvar.replace("_oz", "").capitalize()


func _toast(msg: String) -> void:
	if msg == "":
		return
	var dlg := AcceptDialog.new()
	dlg.dialog_text = msg
	add_child(dlg)
	dlg.popup_centered()

# ─── One brewery (any of the 19) ─────────────────────────────────────────────

## Open the BREWERY page. only=true when opened from an NPC brewery's bar
## (Cancel closes the screen instead of falling back to the list).
func open_brewery(brewery: String, only: bool = true) -> void:
	_brewery = brewery
	_brewery_only = only
	_view = View.BREWERY
	if _body != null:
		_refresh()

func _build_brewery() -> void:
	var e: Dictionary = NpcBreweryCatalog.by_name(_brewery)
	if e.is_empty():
		_header.text = "BREWERY"
		_line("(Unknown brewery: %s)" % _brewery)
		return
	_header.text = str(e["name"]).to_upper()
	var role := str(e.get("brewer_role", "Head Brewer"))
	_line("%s · %s — %s" % [str(e["brewer"]), role if not bool(e.get("council", false)) else "on the Brew Town council",
		str(e.get("borough", ""))], 13, COL_HEADER)
	_line(str(e.get("blurb", "")), 12, COL_DIM)
	var tap: Array = e.get("taproom", [0, 0])
	var brw: Array = e.get("brewery", [0, 0])
	_line("%d BBL brewhouse · brewery %d×%d · taproom %d×%d · %d taps · %d seats" % [
		int(e["bh"]), int(brw[0]), int(brw[1]), int(tap[0]), int(tap[1]), int(e.get("taps", 0)), int(e.get("seats", 0))], 12)
	_line("Water: %s, %s." % [NpcBreweryCatalog.water_name(e), "with salts added to suit each beer" if SaltTalk.uses_salts(e) else "and no salts"], 12, COL_DIM)
	var fams: Array = []
	var aff: Dictionary = e.get("aff", {})
	for fam in aff:
		if float(aff[fam]) >= 3.0:
			fams.append({"hoppy": "hoppy beers", "crisp": "lagers & crisp ales", "dark": "dark beers", "strong": "big strong beers", "farmhouse": "farmhouse & Belgian", "sour": "sours", "other": "specialty & seasonal"}.get(str(fam), str(fam)))
	if not fams.is_empty():
		_line("Known for: %s" % ", ".join(fams), 12, COL_GOOD)
	_line("")
	_build_salt_talk(e)
	_build_partner_fests(_brewery)
	_build_sell_section(_brewery)
	if not _brewery_only:
		_btn("← Back to the list", func(): _view = View.LIST; _refresh(), 200)

## Open straight on one brewer's page (collabs, gifts) — Cancel closes the screen.
func open_partner(npc_name: String) -> void:
	_npc = npc_name
	_partner_only = true
	_view = View.PARTNER
	if _body != null:
		_refresh()
