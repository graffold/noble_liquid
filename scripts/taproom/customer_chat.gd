extends CanvasLayer
## customer_chat.gd — "Ask how it is": the player chats with a guest who's
## drinking and hears, in their own words, everything that shaped their visit —
## the beer, the style, the pour, the glass, freshness, the tap line, the wait,
## the walk in — plus the points each one added or cost, and what they'd like
## next time. Opened by CustomerBase.ask_experience(), which charges the time
## (clock minutes + patience for everyone else still waiting).
##
## A MenuStack menu: pauses the game, PadUI focuses the Close button, B / Esc close.

const CustLines := preload("res://scripts/taproom/customer_lines.gd")

const W := 640.0
const COL_GOOD := Color(0.55, 0.90, 0.55)
const COL_BAD := Color(1.0, 0.55, 0.45)
const COL_MEH := Color(0.92, 0.85, 0.62)
const COL_TEXT := Color(0.96, 0.93, 0.86)
const COL_DIM := Color(0.70, 0.66, 0.58)

var _cust: WeakRef = null
var _exp: Dictionary = {}
var _type: String = "Guest"
var _borough: String = ""
var _borough_likes: Array = []
var _minutes: float = 0.0
var _others: int = 0
var _close_btn: Button
var _closed := false

## exp = CustomerBase._experience. minutes / others = what the chat cost.
func setup(customer: Node, experience: Dictionary, type_name: String, borough: String,
		borough_likes: Array, minutes: float, others_waiting: int) -> void:
	_cust = weakref(customer)
	_exp = experience
	_type = type_name
	_borough = borough
	_borough_likes = borough_likes
	_minutes = minutes
	_others = others_waiting

func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_build()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if _closed:
		return
	_closed = true
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	queue_free()

# ─── Layout ──────────────────────────────────────────────────────────────────

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(W, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.09, 0.07, 0.97)
	sb.border_color = Color(0.86, 0.70, 0.42)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)

	# ── header: who, how they feel overall, what the chat cost ──
	var sat: float = float(_exp.get("sat", 50.0))
	var title := _label("💬  Chatting with %s from %s" % [CustomerBase.with_article(_type), _borough], 18, COL_TEXT)
	vb.add_child(title)
	var stars := _stars(sat)
	var overall := _label("%s   %d / 100  —  \"%s\"" % [stars, int(round(sat)), _overall_quote(sat)],
			15, _tone(sat >= 70.0, sat < 45.0))
	overall.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(overall)
	var cost := "⏱  That chat took %d minutes." % int(_minutes)
	if _others > 0:
		cost += "  %d guest%s still waiting for a beer got more impatient." % [_others, "" if _others == 1 else "s"]
	vb.add_child(_label(cost, 12, COL_BAD if _others > 0 else COL_DIM))
	vb.add_child(HSeparator.new())

	# ── one row per thing they noticed ──
	for r in _rows():
		vb.add_child(_row(r))

	vb.add_child(HSeparator.new())
	# ── what they'd like next time ──
	var nxt := _label("💡  " + _next_time(sat), 13, COL_MEH)
	nxt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(nxt)

	_close_btn = Button.new()
	_close_btn.text = "Thanks!  Close  [Esc]"
	_close_btn.custom_minimum_size = Vector2(200, 34)
	_close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_close_btn.pressed.connect(_close)
	vb.add_child(_close_btn)
	_close_btn.call_deferred("grab_focus")

func _label(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

## A row: icon · "their words" + the plain fact · points (+/−).
func _row(r: Dictionary) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	var icon := _label(str(r["icon"]), 16, COL_TEXT)
	icon.custom_minimum_size = Vector2(26, 0)
	hb.add_child(icon)
	var txt := VBoxContainer.new()
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.add_theme_constant_override("separation", 0)
	var q := _label("\"%s\"" % str(r["quote"]), 13, r["col"])
	q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.add_child(q)
	if str(r.get("fact", "")) != "":
		var fct := _label(str(r["fact"]), 11, COL_DIM)
		fct.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		txt.add_child(fct)
	hb.add_child(txt)
	var pts := _label(str(r.get("pts", "")), 14, r["col"])
	pts.custom_minimum_size = Vector2(62, 0)
	pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hb.add_child(pts)
	return hb

# ─── What they say ───────────────────────────────────────────────────────────

func _rows() -> Array:
	var out: Array = []
	var p: Dictionary = _exp.get("parts", {})
	var served := CustomerBase.style_label(str(_exp.get("served", "")))
	var wanted := CustomerBase.style_label(str(_exp.get("wanted", "")))

	# The beer itself (its quality is the base the rest adds to / takes from).
	var q: float = float(_exp.get("beer_quality", 60.0))
	var bq: String
	if q >= 80.0:
		bq = _any(["Honestly one of the better %s I've had.", "This %s is excellent. Who brews it?", "Really well made %s."]) % served
	elif q >= 60.0:
		bq = _any(["Good %s. Clean, no complaints.", "Solid %s.", "Nice %s — does what it should."]) % served
	elif q >= 40.0:
		bq = _any(["It's… fine. A bit plain for a %s.", "Drinkable %s, nothing special.", "Average %s, to be honest."]) % served
	else:
		bq = _any(["Something's not right with this %s.", "This %s tastes off to me.", "Not a great %s, sorry."]) % served
	var beer_name := str(_exp.get("beer_name", ""))
	out.append({"icon": "🍺", "quote": bq, "col": _tone(q >= 70.0, q < 45.0),
		"fact": "%sBeer quality %d / 100 — this is the base everything else adds to or takes from." % [
			(beer_name + " · ") if beer_name != "" else "", int(round(q))],
		"pts": "%d" % int(round(q))})

	# Style — did they get what they came for?
	var st: float = float(p.get("style", 0.0))
	var settled := str(_exp.get("settled_for", ""))
	if not bool(_exp.get("style_match", true)):
		out.append(_r("🎯", _any(["I asked for %s — this is %s.", "Wanted %s. Got %s instead.", "Not what I ordered — I was after %s, this is %s."]) % [
			CustomerBase.with_article(wanted), CustomerBase.with_article(served)],
			"Wrong style family for this order. Put more of what your crowd asks for on tap.", st))
	elif settled != "":
		out.append(_r("🎯", _any(["I really wanted %s, but this'll do.", "You didn't have %s, so I went with this.", "Was hoping for %s — this is close enough."]) % CustomerBase.with_article(wanted),
			"They settled for what was on tap — the style they wanted wasn't pouring.", st))
	else:
		out.append(_r("🎯", _any(["Exactly what I came in for.", "Just the style I wanted.", "Spot on — this is what I was after."]),
			"Right style.", st))

	# The pour.
	var pt := str(_exp.get("pour_tag", "perfect"))
	var pq := ""
	var pf := ""
	match pt:
		"perfect":   pq = _any(["Lovely pour — nice finger of head.", "Poured just right.", "Great head on it, looks like a picture."]); pf = "Perfect pour."
		"lively":    pq = _any(["A touch of extra head, no big deal.", "Bit lively on top, still nice."]); pf = "Slightly more head than ideal — still a good pour."
		"foamy":     pq = _any(["So much foam — feels like I got less beer.", "Half this glass is head.", "I had to wait for the foam to settle."]); pf = "Too foamy: keep the glass tilted longer, straighten it late."
		"flat":      pq = _any(["No head at all — it looks tired.", "Bit flat-looking, no foam on top.", "Where's the head?"]); pf = "No head: finish the pour upright for a finger of foam."
		"underpour": pq = _any(["Glass isn't full…", "Feels like a short pour.", "You stopped a bit early there."]); pf = "Underpoured: keep pouring to the line."
		"overpour":  pq = _any(["It was dripping down the side.", "Sticky glass — it overflowed.", "Bit of a spill on this one."]); pf = "Overpoured: beer wasted down the side."
		_:           pq = "Fine pour."
	out.append(_r("🫗", pq, pf, float(p.get("pour", 0.0))))

	# Short measure (volume).
	var vol: float = float(p.get("volume", 0.0))
	if vol < -0.5:
		out.append(_r("📏", _any(["This feels short for the price.", "Not much beer in here.", "I'm sure this glass holds more."]),
			"%.1f oz served in a %.0f oz glass." % [float(_exp.get("delivered_oz", 0.0)), float(_exp.get("nominal_oz", 16.0))], vol))

	# The glass.
	var gq: float = float(_exp.get("glass_q", 0.5))
	var gid := str(_exp.get("glass_id", "shaker_pint"))
	var blown := bool(_exp.get("blown", false))
	var gname := _glass_name(gid)
	var gfelt: float = float(p.get("glass", 0.0))
	if gq >= 1.0:
		out.append(_r("🥂", (_any(["Is this glass hand-blown? It's beautiful.", "Love this glass — did you make it?"]) if blown
			else _any(["Right glass for it — smells great.", "Proper glass, nice touch.", "Love that you use the right glass."])),
			"%s is an ideal glass for %s." % [gname, served], gfelt))
	elif gq <= 0.0:
		out.append(_r("🥂", (_any(["Odd glass for this, but it's a cool one.", "Not the usual glass — still, it's handmade."]) if blown
			else _any(["Odd glass for %s." % CustomerBase.with_article(served), "This doesn't feel like the right glass.", "Funny glass choice for this beer."])),
			"%s doesn't suit %s. Try: %s." % [gname, served, _ideal_glasses(str(_exp.get("served", "")))], gfelt))
	else:
		out.append(_r("🥂", _any(["Glass is fine.", "Standard glass, no problem."]),
			"%s works, but %s would earn a bonus." % [gname, _ideal_glasses(str(_exp.get("served", "")))], gfelt))

	# Sat on the bar before it reached them.
	var age_adj: float = float(p.get("pour_age", 0.0))
	if age_adj <= -0.5:
		out.append(_r("⏳", _any(["Tastes like it sat on the bar a while.", "Head's gone already — was this poured a while ago?", "A bit warm, like it was waiting for me."]),
			"Poured %d s before it was served — serve pints sooner after pouring." % int(_exp.get("pour_age", 0.0)), age_adj))

	# Keg age.
	var keg_adj: float = float(p.get("keg", 0.0))
	var kd: float = float(_exp.get("keg_days", 0.0))
	if keg_adj <= -1.0:
		out.append(_r("🛢", (_any(["Tastes tired — is this an old keg?", "Not as fresh as it should be.", "Flavour's faded a bit."]) if kd >= 21.0
			else _any(["Pretty fresh, maybe just past its best.", "Still tastes fairly fresh."])),
			"Keg is %d days old — fresher kegs score higher." % int(kd), keg_adj))

	# Carbonation.
	if bool(_exp.get("undercarb", false)):
		out.append(_r("🫧", _any(["Not much fizz to it.", "It's a bit flat, honestly.", "Needs more carbonation."]),
			"This batch is under-carbonated — give the next one longer in the bright tank.", 0.0, "low CO₂"))

	# Tap line.
	var notes: Array = _exp.get("line_notes", [])
	var line_adj: float = float(p.get("line", 0.0))
	if not notes.is_empty() or line_adj <= -0.5:
		var lq := CustLines.pick("line_dirty")
		var lf := "The tap line needs a clean."
		if "cleaner" in notes:
			lq = CustLines.pick("line_cleaner"); lf = "Line cleaner wasn't rinsed out — flush with water after cleaning."
		elif "carry" in notes:
			lq = CustLines.pick("line_carry"); lf = "The last beer is still in the line — flush it when you change kegs."
		out.append(_r("🧪", lq, lf, line_adj))

	# The walk in.
	var walk: Array = _exp.get("walkway", [])
	if not walk.is_empty():
		out.append(_r("🚧", CustLines.pick("walkway", str(walk[0])),
			"Heavy gear in the guests' path — keep the taproom floor clear.", float(p.get("walkway", 0.0))))

	# How long they waited for it.
	var wf: float = float(_exp.get("wait_frac", 0.0))
	if wf >= 0.6:
		out.append(_r("⌛", _any(["Took ages to get served.", "I nearly gave up waiting.", "Long wait for a beer."]),
			"They used %d%% of their patience before you served them." % int(wf * 100.0), 0.0, "slow"))
	elif wf <= 0.2:
		out.append(_r("⌛", _any(["Served really fast — nice.", "Barely had to wait.", "Quick service!"]),
			"Served quickly.", 0.0, "quick"))
	return out

## Row helper: tone from the points (± colour), "+3" / "−10" text.
func _r(icon: String, quote: String, fact: String, pts: float, tag: String = "") -> Dictionary:
	var col := COL_MEH
	if pts >= 0.5:
		col = COL_GOOD
	elif pts <= -0.5:
		col = COL_BAD
	if tag != "":
		col = COL_BAD if tag in ["low CO₂", "slow"] else (COL_GOOD if tag == "quick" else COL_MEH)
	var txt := tag
	if txt == "":
		txt = "±0" if absf(pts) < 0.5 else ("%+d" % int(round(pts))).replace("-", "−")
	return {"icon": icon, "quote": quote, "fact": fact, "pts": txt, "col": col}

func _overall_quote(sat: float) -> String:
	if sat >= 85.0:
		return _any(["Best pint I've had in ages.", "Loving it here.", "This is great, honestly."])
	if sat >= 70.0:
		return _any(["Really enjoying this.", "Good beer, good spot.", "I'd come back for this."])
	if sat >= 55.0:
		return _any(["It's alright.", "Not bad.", "Decent enough."])
	if sat >= 40.0:
		return _any(["Bit disappointing, if I'm honest.", "Hm, not quite what I hoped.", "It's okay… I guess."])
	return _any(["Not great, sorry.", "I don't think I'll finish this.", "This isn't for me."])

## What they'd like to see next visit: their borough's favourite styles (and
## whether any is pouring), plus whether they'll be back.
func _next_time(sat: float) -> String:
	var likes: Array = []
	for s in _borough_likes.slice(0, 2):
		likes.append(CustomerBase.style_label(str(s)))
	var back := "I'll definitely be back." if sat >= 70.0 else ("I might be back." if sat >= 50.0 else "Not sure I'll be back.")
	if likes.is_empty():
		return back
	return "\"Around %s we love %s. %s\"  — pour more of what %s drinks to win them over." % [
		_borough, " and ".join(PackedStringArray(likes)), back, _borough]

func _stars(sat: float) -> String:
	var s: float = clampf(sat / 20.0, 0.5, 5.0)
	var out := ""
	for i in 5:
		out += "★" if s >= float(i) + 0.75 else ("⯪" if s >= float(i) + 0.25 else "☆")
	return out

func _tone(good: bool, bad: bool) -> Color:
	return COL_GOOD if good else (COL_BAD if bad else COL_MEH)

func _glass_name(gid: String) -> String:
	var base := gid.trim_prefix("blown:")
	var it = FloorItemsDatabase.get_item(base)
	var n: String = it.display_name if it != null else base.replace("_", " ").capitalize()
	return ("Your hand-blown " + n) if gid.begins_with("blown:") else n

func _ideal_glasses(style: String) -> String:
	var fam := StyleSimilarity.family_of(style)
	var names: Array = []
	for g in GlassMatch.IDEAL.get(fam, []):
		var it = FloorItemsDatabase.get_item(str(g))
		if it != null and not (it.display_name in names):
			names.append(it.display_name)
		if names.size() >= 2:
			break
	return " or ".join(PackedStringArray(names)) if not names.is_empty() else "a style glass"

func _any(a: Array):
	return a[randi() % a.size()]
